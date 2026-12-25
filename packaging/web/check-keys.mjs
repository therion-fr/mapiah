// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
// Checks that Shift+Down and Shift+Up extend the selection of the text editor by one line for each
// press, with real keys: the X server sends them to the window of the browser. The keys of Playwright
// can't tell. In Firefox it sends them from a script, so the answer of Flutter, a microtask, comes
// after the browser has acted: Flutter and the browser then both move the selection.
// Each browser runs on a virtual screen of its own, never on the screen of the person.
// Needs Xvfb and xdotool.
// Usage: node packaging/web/check-keys.mjs <folder of the build> [chromium|firefox…]
import assert from 'node:assert/strict';
import { execFile, spawn } from 'node:child_process';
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

const [folder, ...names] = process.argv.slice(2);
if (folder === undefined) {
  console.error('usage: node packaging/web/check-keys.mjs <folder of the build> [chromium|firefox…]');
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
  const { WAYLAND_DISPLAY, ...others } = process.env;
  const env = { ...others, DISPLAY: `:${number}`, GDK_BACKEND: 'x11', MOZ_ENABLE_WAYLAND: '0' };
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
