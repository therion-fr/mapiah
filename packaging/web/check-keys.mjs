// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
// Checks that Shift+Down and Shift+Up extend the selection of the text editor by one line for each
// press, with real keys: the X server sends them to the window of the browser. The keys of Playwright
// can't tell. In Firefox it sends them from a script, so the answer of Flutter, a microtask, comes
// after the browser has acted: Flutter and the browser then both move the selection.
// It runs only in a container, `keys.Dockerfile`: a browser also reaches the desktop of the person
// through D-Bus, which opens the dialogs to print or to choose a file there, whatever its screen is.
// Each browser runs on a virtual screen of its own.
// Usage: node packaging/web/check-keys.mjs <folder of the build> [chromium|firefox…]
//
// With --browser_keys, it instead tells which keys of Mapiah each browser keeps for itself, and which
// ones it acts on when the page lets them through. It then checks that no command of the web version
// has a key that a browser keeps.
// Usage: node packaging/web/check-keys.mjs --browser_keys [chromium|chrome|firefox…]
import assert from 'node:assert/strict';
import { execFile, spawn } from 'node:child_process';
import { existsSync } from 'node:fs';
import { mkdtemp, rm } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { promisify } from 'node:util';
import * as playwright from 'playwright';
import { serve } from './serve.mjs';

const START_TIMEOUT_MS = 60_000;
// Longer than the time the test shell gives the focus back at the start.
const START_SETTLE_MS = 1_500;
const SELECTION_TIMEOUT_MS = 5_000;
// A second move of the selection would come within this time.
const SETTLE_MS = 300;
const POLL_MS = 50;
const XDOTOOL_TIMEOUT_MS = 10_000;
const FILE = 'a.th';
// Short lines, all different, none wrapped on the screen.
const LINES = [
  'encoding utf-8', '# one', '# two 2', '# three 33', '# four 444', '# five 5555', '# six 66666',
  '# seven 777777', '# eight 8888888', '# nine 99999999', '# ten',
];
// The line, counted from 0, where each selection starts.
const START_LINE = 5;
const CASES = [
  { key: 'Down', presses: 1 }, { key: 'Down', presses: 2 },
  { key: 'Up', presses: 1 }, { key: 'Up', presses: 2 },
];

// The keys tried with --browser_keys: those of `MPShortcut` on Linux with Ctrl, the function keys and
// the letters with Alt, in the words of xdotool. The zoom keys and F11 are left to the browser.
const TRIED_KEYS = [
  ...['w', 'F4', 'n', 't', 'Tab', 'q', 'e', 'k', 'j', 'h', 'd', 'p', 's', 'o', 'f', 'l', 'g', 'i',
    'm', 'a', 'c', 'v', 'x', 'y', 'z', 'bracketleft', 'bracketright', 'comma', 'slash', 'space',
  ].map((key) => `ctrl+${key}`),
  ...['n', 'Tab', 'p', 'c', 'i', 'j', 'k', 'e', 'r', 'a', 'b', 'o', 's', 'f', 'y', 'x', 'd', 'l', 'z',
    'bracketleft', 'bracketright', 'question',
  ].map((key) => `ctrl+shift+${key}`),
  'F1', 'F2', 'F3', 'shift+F3', 'F10', 'shift+F10', 'alt+i', 'alt+k', 'alt+m', 'alt+shift+k',
];
// The keys that `MPShortcut` leaves out on the web. Ctrl+F4 closes a tab on Windows only.
const LEFT_KEYS = [
  'ctrl+w', 'ctrl+F4', 'ctrl+n', 'ctrl+t', 'ctrl+Tab', 'ctrl+shift+Tab', 'ctrl+q', 'ctrl+shift+n',
  'ctrl+shift+p',
];
// xdotool adds Alt to the names of the function keys on a virtual screen, so it gets their key codes.
const F1_CODE = 67;
// How many browsers run at once with --browser_keys.
const BROWSER_COUNT = 6;
// The time a browser gets to act on a key.
const ACTION_MS = 1_500;
// How long the screen must stay the same before a key.
const STILL_MS = 400;
const STILL_TIMEOUT_MS = 15_000;

if (!existsSync('/.dockerenv')) {
  console.error('Run this check in its container only: see docs/saas/README.md. Outside of it, the '
    + 'browsers open dialogs on your screen.');
  process.exit(2);
}

const isBrowserKeys = process.argv[2] === '--browser_keys';
const [folder, ...names] = isBrowserKeys ? [null, ...process.argv.slice(3)] : process.argv.slice(2);
if (folder === undefined) {
  console.error('usage: node packaging/web/check-keys.mjs <folder of the build> [chromium|firefox…]\n'
    + '       node packaging/web/check-keys.mjs --browser_keys [chromium|chrome|firefox…]');
  process.exit(2);
}

// Starts a virtual screen on the first free display number.
async function startScreen() {
  const server = spawn('Xvfb', ['-displayfd', '3', '-screen', '0', '1280x960x24', '-nolisten', 'tcp'],
    { stdio: ['ignore', 'ignore', 'ignore', 'pipe'] });
  const number = await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.once('exit', (code) => reject(new Error(`Xvfb stopped with code ${code}`)));
    server.stdio[3].once('data', (data) => resolve(data.toString().trim()));
  });
  // Without WAYLAND_DISPLAY, a browser can't open its window on the screen of the person.
  // Without the session bus, it can't ask the desktop to show its file and print dialogs there.
  const { WAYLAND_DISPLAY, ...others } = process.env;
  const env = { ...others, DISPLAY: `:${number}`, GDK_BACKEND: 'x11', MOZ_ENABLE_WAYLAND: '0',
    DBUS_SESSION_BUS_ADDRESS: 'disabled:' };
  return { env, stop: () => server.kill() };
}

async function check(name) {
  const draft = {
    files: { thconfig: `source ${FILE}\n`, [FILE]: `${LINES.join('\n')}\n` },
    images: {}, settings: {}, settingsChanges: [], isSessionOpen: true, gate: undefined,
  };
  const screen = await startScreen();
  let server;
  let browser;
  try {
    const xdotool = async (...values) => (await promisify(execFile)('xdotool', values,
      { env: screen.env, timeout: XDOTOOL_TIMEOUT_MS })).stdout.trim();
    const served = await serve(folder, draft);
    server = served.server;
    browser = await playwright[name].launch({ headless: false, env: screen.env });
    const page = await browser.newPage({ viewport: { width: 1200, height: 850 } });
    await page.goto(served.origin);
    await page.waitForFunction(() =>
      window.shell.received.some((message) => message.method === 'document/shown'),
    undefined, { timeout: START_TIMEOUT_MS });
    await page.waitForTimeout(START_SETTLE_MS);
    // No window manager runs on this screen: nothing else gives the keyboard to the window.
    const [target] = (await xdotool('search', '--sync', '--onlyvisible', '--name', 'Test shell'))
      .split('\n');
    await xdotool('windowfocus', '--sync', target);
    await page.evaluate((file) =>
      window.shell.request('document/open', { file, focus: true }), FILE);

    // The bounds of the selection, or nothing when the text doesn't have the focus.
    const selection = () => page.evaluate(() => {
      const element = window.shell.frame.contentDocument.activeElement;
      return element?.tagName === 'TEXTAREA' && element.value.startsWith('encoding')
        ? [element.selectionStart, element.selectionEnd] : null;
    });
    // Waits for these bounds, then checks that nothing moves them again.
    const selects = async (expected, label) => {
      const deadline = Date.now() + SELECTION_TIMEOUT_MS;
      while (String(await selection()) !== String(expected) && Date.now() < deadline) {
        await page.waitForTimeout(POLL_MS);
      }
      await page.waitForTimeout(SETTLE_MS);
      assert.deepEqual(await selection(), expected, label);
    };
    await page.waitForFunction(() =>
      window.shell.frame.contentDocument.activeElement?.tagName === 'TEXTAREA',
    undefined, { timeout: START_TIMEOUT_MS });

    let lines = [...LINES];
    const startOf = (line) => lines.slice(0, line).reduce((sum, text) => sum + text.length + 1, 0);
    for (const { key, presses } of CASES) {
      const label = `Shift+${key} x${presses}`;
      await xdotool('key', 'ctrl+Home');
      await selects([0, 0], `${label}: start of the text`);
      for (let line = 1; line <= START_LINE; line += 1) {
        await xdotool('key', 'Down');
      }
      const start = startOf(START_LINE);
      await selects([start, start], `${label}: start of the selection`);
      for (let press = 1; press <= presses; press += 1) {
        await xdotool('key', `shift+${key}`);
        await selects(key === 'Down' ? [start, startOf(START_LINE + press)]
          : [startOf(START_LINE - press), start], `${label}: press ${press}`);
      }
      // What the person would lose.
      await xdotool('key', 'Delete');
      lines = lines.toSpliced(key === 'Down' ? START_LINE : START_LINE - presses, presses);
      await page.waitForTimeout(SETTLE_MS);
      assert.deepEqual(await page.evaluate(() => window.shell.request('document/flush')),
        { unsaved: [] }, `${label}: texts that wait`);
      assert.equal(draft.files[FILE], `${lines.join('\n')}\n`, `${label}: saved text`);
    }
    return browser.version();
  } finally {
    await browser?.close();
    server?.close();
    screen.stop();
  }
}

// A page with a frame, as the shell has for Mapiah. The frame tells each key it receives. With
// `cancels`, it stops the browser as Flutter does for a key that Mapiah uses: in a microtask. It then
// stops the menu of the browser too, as Mapiah does.
const framePage = (cancels) => `<!doctype html><title>Keys</title><script>
  if (${cancels}) window.addEventListener('contextmenu', (event) => event.preventDefault());
  window.addEventListener('keydown', (event) => {
    if (['Control', 'Shift', 'Alt'].includes(event.key)) return;
    if (${cancels}) queueMicrotask(() => event.preventDefault());
    queueMicrotask(() => window.told({ hasAlt: event.altKey, isPrevented: event.defaultPrevented }));
  });
</script><p tabindex="0" id="target">Keys</p>`;

// The key as xdotool takes it.
const sentKey = (key) =>
  key.replace(/F(\d+)$/, (_, number) => String(F1_CODE + Number(number) - 1));

// Sends one key to a new browser with a profile of its own, and two tabs. Tells whether the frame
// received it, whether it could stop the browser, and what the browser did.
async function tryKey(name, key, cancels) {
  const isChrome = name === 'chrome';
  const profile = await mkdtemp(join(tmpdir(), 'mapiah-keys-'));
  const server = createServer((request, response) => {
    response.writeHead(200, { 'Content-Type': 'text/html' }).end(request.url === '/frame'
      ? framePage(cancels)
      : '<!doctype html><title>Test keys</title><iframe src="/frame"></iframe>');
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const screen = await startScreen();
  const run = (command, values, options) =>
    promisify(execFile)(command, values, { env: screen.env, timeout: XDOTOOL_TIMEOUT_MS, ...options });
  // The windows shown and the points of the screen.
  const look = async () => ({
    windows: (await run('xdotool', ['search', '--onlyvisible', '--name', '.']).catch(() => ({ stdout: '' })))
      .stdout.trim().split('\n').length,
    points: (await run('import', ['-window', 'root', '-depth', '8', 'rgb:-'],
      { encoding: 'buffer', maxBuffer: 1 << 26 })).stdout,
  });
  let context;
  try {
    context = await playwright[isChrome ? 'chromium' : name].launchPersistentContext(profile, {
      headless: false, env: screen.env, viewport: null, ...(isChrome && { channel: 'chrome' }),
    });
    const received = [];
    await context.exposeBinding('told', (_, value) => { received.push(value); });
    const origin = `http://127.0.0.1:${server.address().port}`;
    const [other] = context.pages();
    await other.goto('about:blank');
    const page = await context.newPage();
    await page.goto(origin);
    await page.bringToFront();
    const [target] = (await run('xdotool',
      ['search', '--sync', '--onlyvisible', '--name', 'Test keys'])).stdout.trim().split('\n');
    await run('xdotool', ['windowfocus', '--sync', target]);
    if (name === 'firefox') {
      // Playwright opened a window instead of a tab: a new tab, then back to the first one.
      await new Promise((resolve) => { setTimeout(resolve, ACTION_MS); });
      await run('xdotool', ['key', 'ctrl+t']);
      await new Promise((resolve) => { setTimeout(resolve, ACTION_MS); });
      await run('xdotool', ['key', 'ctrl+Tab']);
      await page.waitForFunction(() => document.visibilityState === 'visible');
    }
    await page.frames()[1].locator('#target').focus();
    // Waits until nothing moves on the screen.
    const deadline = Date.now() + STILL_TIMEOUT_MS;
    let before = await look();
    for (;;) {
      await new Promise((resolve) => { setTimeout(resolve, STILL_MS); });
      const now = await look();
      const isStill = now.points.equals(before.points);
      before = now;
      if (isStill) break;
      assert.ok(Date.now() < deadline, `${name}, ${key}: the screen never stays the same`);
    }
    const pageCount = context.pages().length;
    let isStopped = false;
    context.on('close', () => { isStopped = true; });

    await run('xdotool', ['key', '--clearmodifiers', sentKey(key)]);
    await new Promise((resolve) => { setTimeout(resolve, ACTION_MS); });

    assert.ok(received.every(({ hasAlt }) => hasAlt === key.includes('alt')), `${key}: other key sent`);

    const after = await look();
    const actions = [
      [isStopped, 'quits'],
      [!isStopped && page.isClosed(), 'closes the tab'],
      [after.windows > before.windows, 'opens a window'],
      [context.pages().length > pageCount, 'opens a tab'],
      [!after.points.equals(before.points), 'changes the screen'],
    ].filter(([isTrue]) => isTrue).map(([, action]) => action);
    return {
      isReceived: received.length > 0, isPrevented: received.some((told) => told.isPrevented),
      action: actions[0] ?? '',
    };
  } finally {
    await context?.close().catch(() => {});
    server.close();
    screen.stop();
    await rm(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  }
}

// Tries each key twice in each browser, and fails if a key that Mapiah has on the web is kept.
async function checkBrowserKeys(browsers) {
  const tries = browsers.flatMap((name) => TRIED_KEYS.map((key) => ({ name, key })));
  const results = new Map();
  const queue = [...tries];
  await Promise.all(Array.from({ length: BROWSER_COUNT }, async () => {
    for (let next = queue.shift(); next !== undefined; next = queue.shift()) {
      const { name, key } = next;
      results.set(`${name} ${key}`, {
        cancelled: await tryKey(name, key, true), left: await tryKey(name, key, false),
      });
    }
  }));
  const wrong = [];
  console.log('| Key | Browser | Received | Cancelled | Acts although cancelled | Acts when left |');
  console.log('|---|---|---|---|---|---|');
  for (const key of TRIED_KEYS) {
    for (const name of browsers) {
      const { cancelled, left } = results.get(`${name} ${key}`);
      const yes = (value) => (value ? 'yes' : 'no');
      console.log(`| ${key} | ${name} | ${yes(cancelled.isReceived)} | ${yes(cancelled.isPrevented)} | `
        + `${cancelled.action || '-'} | ${left.action || '-'} |`);
      const isKept = !cancelled.isReceived || cancelled.action !== '';
      if (isKept && !LEFT_KEYS.includes(key)) wrong.push(`${key} in ${name}`);
    }
  }
  assert.deepEqual(wrong, [], 'keys of Mapiah that a browser keeps');
}

if (isBrowserKeys) {
  await checkBrowserKeys(names.length > 0 ? names : ['chromium', 'firefox']);
  process.exit();
}

const browsers = names.length > 0 ? names : ['chromium', 'firefox'];
const results = await Promise.allSettled(browsers.map(check));
results.forEach(({ status, value, reason }, index) => {
  if (status === 'fulfilled') {
    console.log(`${browsers[index]} ${value}: Shift+Down and Shift+Up take one line for each press`);
  } else if (reason.code === 'ENOENT') {
    console.error(`${browsers[index]}: ${reason.path} is not installed`);
  } else {
    console.error(`${browsers[index]}: ${reason.stack}`);
  }
});
process.exitCode = results.every(({ status }) => status === 'fulfilled') ? 0 : 1;
