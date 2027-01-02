// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
// Drives a web build of Mapiah in the frame of a test shell, `shell.html`, on an invented draft:
// the link, the files, the saves, the focus of the keyboard, the lines, the errors, the files that
// change on the server, the read-only state, the settings of the account, the images added to a
// drawing or a scrap, the menus and the keys shared with the browser. No server of Underock is needed.
// Usage: node packaging/web/check-shell.mjs <folder of the build> [chromium|firefox…]
// CAPTURES=<folder> also writes images of the window there. STEP=<text> runs only the steps that have
// this text in their title.
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { crc32, deflateSync } from 'node:zlib';
import * as playwright from 'playwright';
import { BASE, serve } from './serve.mjs';

const START_TIMEOUT_MS = 60_000;
// The focus settles after the time Mapiah holds the control the shell names.
const SETTLE_MS = 300;
// Longer than the time the test shell gives the focus back at the start.
const START_SETTLE_MS = 1_500;
// How long a slow computer may need to give the focus to the control that is waited for.
const FOCUS_TIMEOUT_MS = 15_000;
const SLOW_FRAME_MS = 130;
// Longer than the time the changes of the settings gather.
const SETTINGS_SETTLE_MS = 2_000;
// A text long enough for its layouts to show in the memory, and keys that are each drawn.
const LONG_TEXT_LINES = 3_000;
const LONG_TEXT_KEYS = 30;
const KEY_PAUSE_MS = 100;
const DRAFT = {
  thconfig: 'encoding utf-8\nsource a.th\n',
  'a.th': 'encoding utf-8\nsurvey a\n  input plan.th2\nendsurvey\n',
  'plan.th2': 'encoding utf-8\nscrap s1 -projection plan\n  point 100 100 station -name 1\n'
    + '  line wall\n    0 0\n    200 50\n    300 200\n  endline\nendscrap\n',
};

// The encoding of this drawing lacks characters.
const LATIN_DRAWING = DRAFT['plan.th2'].replace('utf-8', 'iso8859-1');

const [folder, ...names] = process.argv.slice(2);
if (folder === undefined) {
  console.error('usage: node packaging/web/check-shell.mjs <folder of the build> [chromium|firefox…]');
  process.exit(2);
}

// A PNG image of one colour, [red, green, blue].
function pngOf(width, height, colour, { corner } = {}) {
  const chunk = (type, data) => {
    const body = Buffer.concat([Buffer.from(type), data]);
    const length = Buffer.alloc(4);
    const sum = Buffer.alloc(4);
    length.writeUInt32BE(data.length);
    sum.writeUInt32BE(crc32(body));
    return Buffer.concat([length, body, sum]);
  };
  const header = Buffer.alloc(13);
  header.writeUInt32BE(width, 0);
  header.writeUInt32BE(height, 4);
  header.set([8, 2], 8);
  const row = Buffer.concat([Buffer.alloc(1), Buffer.alloc(width * 3, Buffer.from(colour))]);
  // With `corner`, the quarter at the bottom right has this colour.
  const lastRow = Buffer.from(row);
  if (corner) lastRow.fill(Buffer.from(corner), 1 + Math.floor(width / 2) * 3);
  const half = Math.floor(height / 2);
  const rows = [...Array(half).fill(row), ...Array(height - half).fill(lastRow)];
  return Buffer.concat([
    Buffer.from('89504e470d0a1a0a', 'hex'), chunk('IHDR', header),
    chunk('IDAT', deflateSync(Buffer.concat(rows))), chunk('IEND', Buffer.alloc(0)),
  ]);
}

// How many points of the window have a colour near `colour`.
async function countPoints(page, colour) {
  const url = `data:image/png;base64,${(await page.screenshot()).toString('base64')}`;
  return page.evaluate(async ([source, [red, green, blue]]) => {
    const image = new Image();
    image.src = source;
    await image.decode();
    const canvas = document.createElement('canvas');
    canvas.width = image.width;
    canvas.height = image.height;
    const context = canvas.getContext('2d');
    context.drawImage(image, 0, 0);
    const { data } = context.getImageData(0, 0, canvas.width, canvas.height);
    let count = 0;
    for (let i = 0; i < data.length; i += 4) {
      if (Math.abs(data[i] - red) + Math.abs(data[i + 1] - green)
        + Math.abs(data[i + 2] - blue) < 60) count += 1;
    }
    return count;
  }, [url, colour]);
}

async function capture(page, name) {
  if (process.env.CAPTURES) {
    await page.screenshot({ path: join(process.env.CAPTURES, `${name}.png`) });
  }
}

// Waits until the window no longer changes: the icons of the buttons grow over a few frames.
async function staysStill(page) {
  const deadline = Date.now() + FOCUS_TIMEOUT_MS;
  let before = await page.screenshot();
  for (;;) {
    await page.waitForTimeout(SETTLE_MS);
    const now = await page.screenshot();
    if (now.equals(before)) return;
    assert.ok(Date.now() < deadline, 'the window keeps changing');
    before = now;
  }
}

// A browser window on the test shell, or on Mapiah alone, with a draft of its own.
// With `frameDelay`, each frame of the pages comes that many milliseconds late. With `isMac`, the
// pages take the system for macOS. With `isMacFirefox` too, a click with the Control key has the
// events of Firefox there: `button` tells the right button and `buttons` the left one, so that the
// press comes as a move (`mouseDown` of its `nsCocoaWindow.mm`, then `ToPointerEventMessage` of its
// `PointerEventHandler.cpp`), and no `click` follows. Else they are those of Chrome.
// `files` adds files to the draft, by path.
async function openWindow(browser, problems, path = '/', {
  frameDelay = 0, isMac = false, isMacFirefox = false, files = {},
} = {}) {
  const draft = {
    files: { ...DRAFT, ...files }, images: {}, settings: {}, settingsChanges: [], isSessionOpen: true, gate: undefined,
  };
  const { server, origin } = await serve(folder, draft);
  const context = await browser.newContext({ viewport: { width: 1200, height: 850 } });
  const page = await context.newPage();
  page.on('pageerror', (error) => problems.push(`error: ${error}`));
  page.on('request', (request) => {
    const url = new URL(request.url());
    if (url.protocol.startsWith('http') && url.origin !== origin) problems.push(`request to ${url}`);
  });
  page.on('response', (response) => {
    const { pathname } = new URL(response.url());
    if (response.status() === 404 && pathname.startsWith(BASE)) problems.push(`no ${pathname}`);
  });
  await page.exposeFunction('reportViolation', (text) => problems.push(`policy: ${text}`));
  await page.addInitScript(() => document.addEventListener('securitypolicyviolation', (event) =>
    window.reportViolation(`${event.violatedDirective} blocked ${event.blockedURI}`)));
  // The menu of the browser opens after an event that nobody stopped.
  await page.addInitScript(() => {
    window.browserMenus = 0;
    window.rightClicks = 0;
    window.addEventListener('contextmenu', (event) => {
      window.rightClicks += 1;
      setTimeout(() => { if (!event.defaultPrevented) window.browserMenus += 1; });
    }, true);
  });
  if (isMac) {
    await page.addInitScript(() => {
      Object.defineProperty(navigator, 'platform', { get: () => 'MacIntel' });
      window.addEventListener('pointerup', (event) => {
        if (window.losesRelease) event.stopImmediatePropagation();
      }, true);
    });
  }
  if (isMacFirefox) {
    await page.addInitScript(() => {
      const change = (event) => {
        if (!event.isTrusted || !event.ctrlKey) return;
        event.stopImmediatePropagation();
        event.preventDefault();
        if (event.type === 'click') return;
        const { clientX, clientY, screenX, screenY, pointerId, pointerType, buttons } = event;
        const type = event.type === 'pointerdown' ? 'pointermove' : event.type;
        event.target.dispatchEvent(new PointerEvent(type, {
          bubbles: true, cancelable: true, composed: true, isPrimary: true, ctrlKey: true,
          clientX, clientY, screenX, screenY, pointerId, pointerType, buttons, button: 2,
        }));
      };
      for (const type of ['pointerdown', 'pointerup', 'click']) {
        window.addEventListener(type, change, true);
      }
    });
  }
  if (frameDelay > 0) {
    await page.addInitScript((delay) => {
      window.requestAnimationFrame = (draw) => setTimeout(() => draw(performance.now()), delay);
    }, frameDelay);
  }
  await page.goto(origin + path);
  const mapiah = () => page.frames().find((frame) => frame.url().includes(BASE));
  const shell = (method, ...values) =>
    page.evaluate(([name, list]) => window.shell[name](...list), [method, values]);
  const received = (method) => page.evaluate((name) =>
    window.shell.received.filter((message) => message.method === name)
      .map((message) => message.params), method);
  const waitFor = async (method, count = 1) => {
    await page.waitForFunction(([name, expected]) =>
      window.shell.received.filter((message) => message.method === name).length >= expected,
    [method, count], { timeout: START_TIMEOUT_MS });
  };
  // `before` or `after` in the shell, or the role of the element that has the focus in Mapiah.
  const where = async () => {
    await page.waitForTimeout(SETTLE_MS);
    const id = await page.evaluate(() => document.activeElement.id || document.activeElement.tagName);
    if (id !== 'frame') return id;
    return mapiah().evaluate(() => {
      const element = document.activeElement;
      const name = element.getAttribute('aria-label') ?? element.textContent;
      return `mapiah ${element.getAttribute('role') ?? element.tagName.toLowerCase()} ${name}`.trim();
    });
  };
  // Waits until the focus is at a place that matches `pattern`, then checks that it stays there.
  const arrives = async (pattern, label) => {
    const deadline = Date.now() + FOCUS_TIMEOUT_MS;
    let place = await where();
    while (!pattern.test(place) && Date.now() < deadline) place = await where();
    assert.match(place, pattern, `${label}: the focus is at ${place.slice(0, 60)}`);
    await page.waitForTimeout(START_SETTLE_MS);
    place = await where();
    assert.match(place, pattern, `${label}: the focus went to ${place.slice(0, 60)}`);
  };
  const press = async (key) => {
    await page.keyboard.press(key);
    return where();
  };
  // Closes the window as the person does. Returns whether the browser asked first.
  const closes = async () => {
    const asked = page.waitForEvent('dialog', { timeout: 2_000 }).then(
      async (dialog) => {
        await dialog.dismiss();
        return true;
      },
      () => false,
    );
    await page.close({ runBeforeUnload: true });
    return asked;
  };
  const end = async () => {
    await context.close();
    server.close();
  };
  return {
    draft, origin, context, page, mapiah, shell, received, waitFor, where, arrives, press, closes,
    end,
  };
}

async function writesNothingUnderVeil(opened, name) {
  const { draft, page, mapiah, shell, waitFor, where, arrives, press } = opened;
  await waitFor('document/shown');
  await page.waitForTimeout(START_SETTLE_MS);
  await shell('notify', 'appearance/changed', { textScale: 2, theme: 'light' });
  await shell('request', 'document/open', { file: 'a.th', focus: true });
  await arrives(/^mapiah textarea/, 'text opened by the shell');
  const reason = 'Une mise à jour du brouillon est en cours.';
  await shell('notify', 'access/changed', { readOnly: true, reason });
  await page.waitForTimeout(START_SETTLE_MS);
  assert.match(await where(), /^mapiah/, 'focus under the veil');
  assert.equal(await mapiah().getByText(reason).count(), 1, 'reason of the veil');
  assert.equal(await mapiah().evaluate(() =>
    document.querySelectorAll('flt-semantics[role=button], textarea').length), 0, 'controls under the veil');
  await capture(page, `${name}-veil-200`);
  await page.keyboard.type('# no');
  await page.mouse.click(600, 400);
  await page.keyboard.type('# no');
  assert.equal(await press('Tab'), 'after', 'Tab under the veil');
  assert.match(await press('F6'), /^mapiah/, 'F6 under the veil');
  await page.waitForTimeout(START_SETTLE_MS);
  assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] },
    'texts that wait under the veil');
  assert.equal(draft.files['a.th'], DRAFT['a.th'], 'text under the veil');
  await shell('notify', 'access/changed', { readOnly: false });
  await arrives(/^mapiah textarea/, 'text after the veil');
  await page.keyboard.type('# yes');
  assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] },
    'texts that wait after the veil');
  assert.match(draft.files['a.th'], /# yes/, 'text typed after the veil');
}

// The shell has the files read again while the person is in the shell: the focus stays there, and
// what the person types changes no file.
async function leavesFocusInShell({ draft, page, shell, received, waitFor, where, arrives, press }) {
  await waitFor('document/shown');
  await page.waitForTimeout(START_SETTLE_MS);
  await shell('request', 'document/open', { file: 'a.th', focus: true });
  await arrives(/^mapiah textarea/, 'text opened by the shell');

  // The person is on a button of the shell, then `change` happens. Mapiah gets the focus back with
  // F6 only, at a place that matches `place`.
  const stays = async (label, change, place) => {
    await page.click('#before');
    assert.equal(await where(), 'before', `${label}: click in the shell`);
    await change();
    await arrives(/^before$/, label);
    const text = draft.files['a.th'];
    await page.keyboard.type('# no');
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] }, label);
    assert.equal(draft.files['a.th'], text, `${label}: text typed in the shell`);
    await page.keyboard.press('F6');
    await arrives(place, `${label}: F6`);
  };
  // As the shell does to give up the changes: it does not wait for the answer to `document/reload`.
  const discard = async (change) => {
    await shell('notify', 'access/changed', { readOnly: true, reason: 'Retour à une version.' });
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    await page.waitForTimeout(SETTLE_MS);
    change();
    await page.evaluate(() => {
      window.shell.request('document/reload', { discard: true });
      window.shell.notify('access/changed', { readOnly: false });
    });
  };

  await stays('changes given up', () => discard(() => {
    draft.files['a.th'] = `# version\n${DRAFT['a.th']}`;
  }), /^mapiah textarea/);
  await page.keyboard.type('# yes');
  assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
  assert.match(draft.files['a.th'], /# yes/, 'text typed after F6');

  await stays('files read again', async () => {
    draft.files['a.th'] = `# other tab\n${DRAFT['a.th']}`;
    assert.deepEqual(await shell('request', 'document/reload', { files: ['a.th'] }), {});
  }, /^mapiah textarea/);

  await stays('open file deleted', () => discard(() => { delete draft.files['a.th']; }), /^mapiah/);
  assert.deepEqual((await received('document/shown')).at(-1), { file: null });
  assert.match(await press('Shift+F6'), /^before$/, 'Shift+F6 from the box of the closed files');
}

async function opensMenusWithControl(open, name, options) {
  const { page, mapiah, shell, waitFor } = await open('/', options);
  await waitFor('document/shown');
  await page.waitForTimeout(START_SETTLE_MS);
  await mapiah().locator('flt-semantics[aria-label="a.th"]').first()
    .click({ modifiers: ['Control'] });
  const manage = mapiah().getByText('Déplacer ou supprimer…');
  await manage.waitFor({ timeout: FOCUS_TIMEOUT_MS });
  await capture(page, `${name}-mac-tree`);
  await manage.click();
  await waitFor('file/manage');

  await shell('request', 'document/open', { file: 'a.th', focus: true });
  await page.waitForTimeout(START_SETTLE_MS);
  await mapiah().locator('textarea').first()
    .click({ modifiers: ['Control'], position: { x: 12, y: 12 } });
  await mapiah().getByRole('button', { name: /^Paste.*Command\+V/ }).first()
    .waitFor({ timeout: FOCUS_TIMEOUT_MS });
  await capture(page, `${name}-mac-text`);
  await page.keyboard.press('Escape');

  // The menu of a line of the drawing names the keys: the fonts of the app don't have their symbols.
  await shell('request', 'document/open', { file: 'plan.th2', focus: true });
  await mapiah().locator('flt-semantics[aria-label="Scrap s1"]').first()
    .locator('flt-semantics[role=button]').first().click();
  await mapiah().getByText('Line Wall').first().click({ modifiers: ['Control'] });
  for (const keys of ['Command+]', 'Command+[', 'Command+Shift+]', 'Command+Shift+[']) {
    await mapiah().getByText(keys).first().waitFor({ timeout: FOCUS_TIMEOUT_MS });
  }
  await capture(page, `${name}-mac-drawing`);
  await page.keyboard.press('Escape');

  // A release that never comes: the next move ends the press, and the mouse goes on as usual.
  await mapiah().evaluate(() => { window.losesRelease = true; });
  const row = mapiah().locator('flt-semantics[aria-label="a.th"]').first();
  await row.click({ modifiers: ['Control'] });
  await mapiah().evaluate(() => { window.losesRelease = false; });
  const { x, y, width, height } = await row.boundingBox();
  await page.mouse.move(x + width / 2 + 2, y + height / 2);
  await manage.waitFor({ timeout: FOCUS_TIMEOUT_MS });
  await manage.click();
  await waitFor('file/manage', 2);
}

const steps = {
  'opens the link, then the files, without taking the focus': async (open) => {
    const { page, mapiah, shell, received, waitFor, where } = await open();
    await waitFor('document/shown');
    assert.deepEqual((await received('initialize')).length, 1);
    assert.deepEqual(await received('document/shown'), [{ file: null }]);
    await page.waitForTimeout(START_SETTLE_MS);
    assert.equal(await where(), 'before');
    for (const file of ['thconfig', 'a.th', 'plan.th2']) {
      assert.deepEqual(await shell('request', 'document/open', { file }), { ok: true });
      await page.waitForTimeout(START_SETTLE_MS);
      assert.equal(await where(), 'before', file);
      assert.deepEqual((await received('document/shown')).at(-1), { file });
    }
    assert.deepEqual(await shell('request', 'document/open', { file: 'absent.th' }), {
      ok: false, error: 'not_found',
    });
    assert.deepEqual(await mapiah().evaluate(() => [
      document.querySelectorAll('flt-semantics[role=button]').length > 0,
      document.querySelectorAll('flt-semantics-placeholder').length,
    ]), [true, 0]);
  },

  'takes a port from the shell only, and only one': async (open) => {
    const { origin, context, page, shell, waitFor } = await open('/?mute');
    await page.waitForFunction(() => window.shell.isGreeted(), null, { timeout: START_TIMEOUT_MS });
    const [stranger] = await Promise.all([
      context.waitForEvent('page'),
      page.evaluate((url) => { window.open(url); },
        `${origin.replace('127.0.0.1', 'localhost')}/shell.mjs`),
    ]);
    await stranger.waitForLoadState();
    const forge = (from, target) => from.evaluate(async (name) => {
      const channel = new MessageChannel();
      let count = 0;
      channel.port1.onmessage = () => { count += 1; };
      (name === 'opener' ? window.opener : window).frames[0]
        .postMessage('mapiah/port', '*', [channel.port2]);
      await new Promise((resolve) => setTimeout(resolve, 1_000));
      return count;
    }, target);
    assert.equal(await forge(stranger, 'opener'), 0, 'port of another origin');
    await stranger.close();
    await shell('openLink');
    await waitFor('document/shown');
    assert.equal(await forge(page, 'self'), 0, 'second port');
  },

  'enters and leaves with Tab and F6': async (open) => {
    const { page, mapiah, shell, waitFor, where, press } = await open();
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await page.focus('#before');
    const first = await press('Tab');
    assert.match(first, /^mapiah button/);
    assert.equal(await press('Shift+Tab'), 'before');
    await page.focus('#after');
    const last = await press('Shift+Tab');
    assert.match(last, /^mapiah /);
    assert.notEqual(last, first);
    assert.equal(await press('Tab'), 'after');
    // F6 gives the focus back to the control that had it.
    assert.equal(await press('F6'), last);
    assert.equal(await press('Shift+F6'), 'before');

    for (const file of ['a.th', 'plan.th2']) {
      await shell('request', 'document/open', { file, focus: true });
      await page.waitForTimeout(START_SETTLE_MS);
      const tab = await where();
      assert.match(tab, /^mapiah/, file);
      assert.equal(await press('F6'), 'after', file);
      assert.equal(await press('F6'), tab, file);
      // The project tree is before the tab.
      const tree = await press('Shift+F6');
      assert.match(tree, /^mapiah/, file);
      assert.notEqual(tree, tab, file);
      assert.equal(await press('Shift+F6'), 'before', file);
      assert.equal(await press('F6'), tree, file);
      assert.equal(await press('F6'), tab, file);
    }

    // The window of the options is after the drawing.
    const drawing = await where();
    const options = await press('Shift+F10');
    assert.match(options, /^mapiah/, 'options of the drawing');
    const pane = await press('F6');
    assert.match(pane, /^mapiah/, 'window of the options');
    assert.notEqual(pane, drawing, 'window of the options');
    assert.equal(await press('F6'), 'after', 'window of the options');
    assert.equal(await press('F6'), pane, 'window of the options');
    assert.equal(await press('Shift+F6'), drawing, 'window of the options');
    await press('Escape');
    await press('Shift+F6');
    await press('Shift+F6');

    await press('F6');
    await mapiah().getByRole('button', { name: 'Keyboard Shortcuts' }).click();
    await page.waitForTimeout(1_000);
    assert.match(await press('Tab'), /^mapiah/, 'dialog');
    assert.equal(await press('F6'), 'after', 'dialog');
    assert.match(await press('F6'), /^mapiah/, 'dialog');
    assert.equal(await press('Shift+F6'), 'before', 'dialog');
  },

  'leaves the zoom of the page and the full screen to the browser': async (open) => {
    const { page, mapiah, shell, waitFor, where } = await open();
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'plan.th2', focus: true });
    await page.waitForTimeout(START_SETTLE_MS);
    assert.match(await where(), /^mapiah/);
    // Mapiah is asked last: the event tells then whether the browser acts.
    await mapiah().evaluate(() => {
      window.leftKeys = [];
      window.addEventListener('keydown', (event) => {
        setTimeout(() => { if (!event.defaultPrevented) window.leftKeys.push(event.key); });
      }, true);
    });
    const zoom = () => mapiah().evaluate(() =>
      /\d[\d.,]*\s?%/.exec(document.querySelector('flt-semantics-host').textContent
        + [...document.querySelectorAll('[aria-label]')]
          .map((element) => element.getAttribute('aria-label')).join(' '))?.[0]);
    const before = await zoom();
    assert.ok(before, 'the zoom shows');
    for (const key of ['Control++', 'Control+-', 'Control+0', 'F11']) {
      await page.keyboard.press(key);
      await page.waitForTimeout(SETTLE_MS);
      assert.equal(await zoom(), before, `zoom of the drawing after ${key}`);
    }
    const left = await mapiah().evaluate(() => window.leftKeys);
    for (const key of ['+', '-', '0', 'F11']) assert.ok(left.includes(key), `${key} for the browser`);
    await page.keyboard.press('+');
    await page.waitForTimeout(SETTLE_MS);
    assert.notEqual(await zoom(), before, 'zoom of the drawing after +');
  },

  'keeps the unused keys of the drawing from the browser': async (open) => {
    const { page, mapiah, shell, waitFor, where, arrives } = await open();
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await mapiah().evaluate(() => {
      window.keys = {};
      window.addEventListener('keydown', (event) => {
        setTimeout(() => { window.keys[event.code] = event.defaultPrevented; });
      }, true);
    });
    const isStopped = async (keys, code) => {
      await page.keyboard.press(keys);
      await page.waitForTimeout(SETTLE_MS);
      return mapiah().evaluate((name) => {
        const answer = window.keys[name];
        delete window.keys[name];
        return answer;
      }, code);
    };
    await shell('request', 'document/open', { file: 'plan.th2', focus: true });
    await page.waitForTimeout(START_SETTLE_MS);
    assert.match(await where(), /^mapiah/);
    // Nothing is selected: these commands have nothing to act on.
    for (const [keys, code] of [['Control+j', 'KeyJ'], ['Control+d', 'KeyD'], ['Control+m', 'KeyM']]) {
      assert.equal(await isStopped(keys, code), true, `${keys} in the drawing`);
    }
    for (const [keys, code] of [
      ['Control+w', 'KeyW'], ['Control+q', 'KeyQ'], ['Control+Shift+P', 'KeyP'], ['Control+u', 'KeyU'],
    ]) {
      assert.equal(await isStopped(keys, code), false, `${keys} in the drawing`);
    }
    await shell('request', 'document/open', { file: 'a.th', focus: true });
    await arrives(/^mapiah textarea/, 'text');
    assert.equal(await isStopped('Control+j', 'KeyJ'), false, 'Control+j in a text');
  },

  'shows no key that a browser keeps': async (open, name) => {
    const { page, mapiah, shell, waitFor } = await open();
    const text = () => mapiah().evaluate(() =>
      document.querySelector('flt-semantics-host').textContent
        + [...document.querySelectorAll('[aria-label]')]
          .map((element) => element.getAttribute('aria-label')).join(' '));
    const kept = /Ctrl\+(W|N|T|Q|Tab|F4|Shift\+(N|P|Tab))(?!\w)/;
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'plan.th2', focus: true });
    await page.waitForTimeout(START_SETTLE_MS);
    assert.doesNotMatch(await text(), kept, 'window');

    // The menu of the scrap still renames it, without keys.
    await mapiah().locator('flt-semantics[aria-label="Scrap s1"]').first().click({ button: 'right' });
    await mapiah().getByText('Rename scrap…').first().waitFor({ timeout: FOCUS_TIMEOUT_MS });
    await capture(page, `${name}-menu-scrap`);
    assert.doesNotMatch(await text(), kept, 'menu of the scrap');
    await page.keyboard.press('Escape');
    await page.waitForTimeout(SETTLE_MS);

    await page.keyboard.press('Control+k');
    // The table is below: only what shows is in the page.
    await mapiah().getByText('Files, help and undo').first().click();
    await mapiah().getByText('Close the active tab').first().waitFor({ timeout: FOCUS_TIMEOUT_MS });
    await page.waitForTimeout(START_SETTLE_MS);
    await capture(page, `${name}-shortcuts`);
    const help = await text();
    assert.match(help, /Ctrl\+K/, 'keys of the help');
    assert.doesNotMatch(help, kept, 'help');
  },

  'undoes on the drawing what was typed in its text': async (open) => {
    const { draft, page, shell, waitFor, where, arrives, press } = await open();
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'plan.th2', focus: true });
    await page.waitForTimeout(START_SETTLE_MS);
    await press('F2');
    await arrives(/^mapiah textarea/, 'text of the drawing');
    await page.keyboard.press('Control+End');
    await page.keyboard.type('# mine');
    await page.waitForTimeout(START_SETTLE_MS);
    await press('F2');
    assert.doesNotMatch(await where(), /textarea/, 'drawing');
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    assert.match(draft.files['plan.th2'], /# mine/, 'text applied to the drawing');
    await page.keyboard.press('Control+z');
    await page.waitForTimeout(START_SETTLE_MS);
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    assert.equal(draft.files['plan.th2'], DRAFT['plan.th2'], 'drawing after an undo');
  },

  'leaves the focus in the drawing or the text after a click on a button': async (open) => {
    const { draft, page, mapiah, shell, waitFor, arrives } = await open();
    const saved = async (file) => {
      assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
      return draft.files[file];
    };
    const press = async (key) => {
      await page.keyboard.press(key);
      await page.waitForTimeout(SETTLE_MS);
    };
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'plan.th2', focus: true });
    await arrives(/^mapiah flt-semantics$/, 'drawing');
    // Two changes: Undo stays enabled after a click. A disabled button gives the focus back anyway.
    await press('Control+a');
    await press('Control+d');
    const doubled = await saved('plan.th2');
    assert.notEqual(doubled, DRAFT['plan.th2'], 'elements duplicated');
    await press('Delete');
    const deleted = await saved('plan.th2');
    assert.notEqual(deleted, doubled, 'elements deleted');

    const staysAfter = async (label, place) => {
      await mapiah().getByRole('button', { name: label }).first().click();
      await arrives(place, `click on ${label}`);
    };
    const drawing = /^mapiah flt-semantics$/;
    await staysAfter(/^Undo '/, drawing);
    assert.equal(await saved('plan.th2'), doubled, 'click on Undo');
    await press('Control+y');
    assert.equal(await saved('plan.th2'), deleted, 'Ctrl+Y after a click on Undo');
    await press('Control+z');
    await press('Control+z');
    assert.equal(await saved('plan.th2'), DRAFT['plan.th2'], 'Ctrl+Z twice');
    await staysAfter(/^Redo '/, drawing);
    assert.equal(await saved('plan.th2'), doubled, 'click on Redo');
    await press('Control+z');
    assert.equal(await saved('plan.th2'), DRAFT['plan.th2'], 'Ctrl+Z after a click on Redo');
    for (const label of [/^Toggle loupe/, /^Zoom options/]) await staysAfter(label, drawing);
    await press('Control+y');
    assert.equal(await saved('plan.th2'), doubled, 'Ctrl+Y after the other buttons');

    // The web engine of Flutter takes some places of a click for those of a screen reader. Chromium
    // and Firefox round the place of every click, made here or not: it is written over.
    const clicksAt = async (x, y, detail, place) => {
      await shell('request', 'document/open', { file: 'plan.th2', focus: true });
      await arrives(drawing, 'drawing');
      await mapiah().getByRole('button', { name: /^Toggle loupe/ }).first()
        .evaluate((element, [clientX, clientY, count]) => {
          const event = new PointerEvent('click', { bubbles: true, cancelable: true, detail: count });
          Object.defineProperty(event, 'clientX', { value: clientX, configurable: true });
          Object.defineProperty(event, 'clientY', { value: clientY, configurable: true });
          element.dispatchEvent(event);
        }, [x, y, detail]);
      await arrives(place, `click at ${x}, ${y} with detail ${detail}`);
    };
    for (const [x, y] of [[900.5, 180], [900, 180.5], [900, 180], [1, 1], [1.5, 1]]) {
      await clicksAt(x, y, 1, drawing);
    }
    await clicksAt(900, 180, 0, /^mapiah button Toggle loupe/);

    await shell('request', 'document/open', { file: 'a.th', focus: true });
    await arrives(/^mapiah textarea/, 'text');
    await page.keyboard.type('# one');
    const typed = await saved('a.th');
    assert.match(typed, /# one/);
    await staysAfter(/^Undo/, /^mapiah textarea/);
    assert.notEqual(await saved('a.th'), typed, 'click on Undo in a text');
    await page.keyboard.type('# two');
    assert.match(await saved('a.th'), /# two/, 'text typed after a click on Undo');
  },

  'gives the focus to the fields, the menus and the dialogs, and to a button with the keys': async (open) => {
    const { draft, page, mapiah, shell, waitFor, where, arrives, press } = await open();
    const button = (label) => mapiah().getByRole('button', { name: label }).first();
    const drawing = /^mapiah flt-semantics$/;
    const openDrawing = async () => {
      await shell('request', 'document/open', { file: 'plan.th2', focus: true });
      await arrives(drawing, 'drawing');
    };
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await openDrawing();
    await mapiah().getByLabel('Filter tree').first().click();
    await arrives(/^mapiah input/, 'field');
    await openDrawing();
    // The percentage is a button that becomes a field.
    await button(/^Click to type a zoom/).click();
    await arrives(/^mapiah input/, 'field in place of a button');
    await press('Escape');

    await openDrawing();
    await button(/^Keyboard shortcuts/).click();
    await arrives(/^mapiah group Keyboard shortcuts/, 'dialog');
    assert.match(await press('Tab'), /^mapiah button Find/, 'Tab in the dialog');
    await press('Escape');
    await arrives(drawing, 'dialog closed');

    await button(/^Settings/).click();
    await button(/^Language/).click();
    await arrives(/^mapiah menuitem System/, 'menu of a field');
    assert.match(await press('ArrowDown'), /^mapiah menuitem English/, 'arrow in the menu');
    await press('ArrowUp');
    await press('Enter');
    await button('Cancel').click();

    // The keys reach the button, and leave the focus there.
    await openDrawing();
    await press('Control+a');
    await press('Control+d');
    await press('Delete');
    await shell('request', 'document/flush');
    const deleted = draft.files['plan.th2'];
    let place = await where();
    for (let i = 0; i < 20 && !place.startsWith('mapiah button Undo'); i += 1) place = await press('Tab');
    assert.match(place, /^mapiah button Undo/, 'Tab to Undo');
    await press('Enter');
    await arrives(/^mapiah button Undo/, 'Enter on Undo');
    await shell('request', 'document/flush');
    assert.notEqual(draft.files['plan.th2'], deleted, 'Enter on Undo');
  },

  'leaves its failure page with F6 and Tab': async (open) => {
    const { page, shell, where, press } = await open('/?draft=absent');
    await page.waitForFunction(() => window.shell.received.length > 0, null,
      { timeout: START_TIMEOUT_MS });
    await page.waitForTimeout(START_SETTLE_MS * 2);
    assert.deepEqual(await shell('request', 'document/open', { file: 'a.th' }), {
      ok: false, error: 'unreadable',
    });
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    for (const [key, side] of [['F6', 'after'], ['Shift+F6', 'before']]) {
      await page.evaluate(() => window.shell.enter('previous'));
      assert.match(await where(), /^mapiah/);
      assert.equal(await press(key), side);
    }
  },

  'saves on demand, and asks before a text is lost': async (open) => {
    const { draft, page, mapiah, shell, received, waitFor, where, closes } = await open();
    const lastState = async () => (await received('document/saveState')).at(-1);
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'a.th', focus: true });
    assert.match(await where(), /^mapiah textarea/);
    await page.keyboard.type('# one');
    await waitFor('document/saveState');
    assert.deepEqual(await lastState(), { file: 'a.th', state: 'pending' });
    assert.equal(await closes(), true, 'asks after a key');

    draft.isSessionOpen = false;
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: ['a.th'] });
    assert.deepEqual(await lastState(), {
      file: 'a.th', state: 'refused', code: 'session_expiree',
    });
    assert.equal((await received('session/expired')).length, 1);
    draft.isSessionOpen = true;
    await shell('notify', 'session/renewed');
    await page.waitForTimeout(1_000);
    assert.deepEqual(await lastState(), { file: 'a.th', state: 'saved' });
    assert.match(draft.files['a.th'], /# one/);

    await page.keyboard.type('# two');
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    assert.match(draft.files['a.th'], /# two/);

    // The frame loads again: the link opens again.
    await mapiah().evaluate(() => window.location.reload());
    await waitFor('initialize', 2);
    assert.equal(await shell('portCount'), 2);
    assert.deepEqual(await shell('request', 'document/open', { file: 'thconfig' }), { ok: true });
    assert.equal(await closes(), false, 'does not ask once saved');
  },

  'says why a text is not saved, without stopping the person': async (open, name) => {
    const { draft, page, mapiah, shell, received, waitFor, where } = await open();
    const states = async () => (await received('document/saveState')).map(({ state }) => state);
    const text = 'encoding iso8859-1\nsurvey a # 3 €\nendsurvey\n# ';
    const goToLine = mapiah().getByRole('button', { name: 'Go to the line' });
    // Not the copy that a screen reader gets for a moment, which has the same text.
    const message = mapiah().locator('span', { hasText: 'The character "€", on line 2, ' });
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'a.th', focus: true });
    assert.match(await where(), /^mapiah textarea/);
    await page.keyboard.press('Control+a');
    await page.keyboard.insertText(text);

    // The keys go on in the text while Mapiah tries to save by itself and the message comes.
    const words = 'one two three four five six seven eight nine ten';
    for (const word of words.split(' ')) {
      await page.keyboard.type(`${word} `);
      await page.waitForTimeout(SETTLE_MS * 2);
    }
    await message.waitFor({ timeout: FOCUS_TIMEOUT_MS });
    assert.match(await where(), /^mapiah textarea/);
    assert.equal((await states()).at(-1), 'stopped');
    assert.equal(draft.files['a.th'], DRAFT['a.th'], 'nothing is written');
    await capture(page, `${name}-not-saved`);
    await shell('notify', 'appearance/changed', { textScale: 2, theme: 'light' });
    await page.evaluate(() => { document.getElementById('frame').style.width = '480px'; });
    await page.waitForTimeout(START_SETTLE_MS);
    await capture(page, `${name}-not-saved-200`);
    await shell('notify', 'appearance/changed', { textScale: 1, theme: 'light' });
    await page.evaluate(() => { document.getElementById('frame').style.width = ''; });
    await page.waitForTimeout(START_SETTLE_MS);

    // The button selects the character, and the next key replaces it.
    await goToLine.click();
    assert.match(await where(), /^mapiah textarea/);
    await page.keyboard.type('e');
    await message.waitFor({ state: 'detached', timeout: FOCUS_TIMEOUT_MS });
    await page.waitForTimeout(START_SETTLE_MS);
    assert.equal((await states()).at(-1), 'saved');
    assert.equal(draft.files['a.th'], `${text.replace('€', 'e')}${words} `);
  },

  'says why a drawing is not saved, without stopping the person': async (open, name) => {
    const { draft, page, mapiah, shell, received, waitFor, where, arrives } = await open('/', {
      files: { 'latin.th2': LATIN_DRAWING },
    });
    const states = async () => (await received('document/saveState'))
      .filter(({ file }) => file === 'latin.th2').map(({ state, code }) => code ?? state);
    const goToLine = mapiah().getByRole('button', { name: 'Go to the line' });
    // Not the copy that a screen reader gets for a moment, which has the same text.
    const message = mapiah().locator('span', { hasText: 'The character "€", on line 2, ' });
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'latin.th2', focus: true });
    await page.waitForTimeout(START_SETTLE_MS);

    // The title of the scrap, from its row in the project tree.
    await mapiah().locator('flt-semantics[aria-label="Scrap s1"]').first().click({ button: 'right' });
    await mapiah().getByText('Options…').click({ timeout: FOCUS_TIMEOUT_MS });
    await mapiah().getByText('Title', { exact: true }).click({ timeout: FOCUS_TIMEOUT_MS });
    await mapiah().getByRole('radio', { name: 'Set', exact: true }).click();
    await arrives(/^mapiah input/, 'field of the title');
    await page.keyboard.insertText('3 €');
    await mapiah().getByRole('button', { name: 'OK' }).click();

    // Mapiah tries to save by itself: the drawing stays under the message.
    await message.waitFor({ timeout: FOCUS_TIMEOUT_MS });
    assert.equal((await states()).at(-1), 'texte_invalide');
    assert.equal(draft.files['latin.th2'], LATIN_DRAWING, 'nothing is written');
    assert.match(await where(), /^mapiah/);
    assert.equal(await mapiah().locator('textarea').count(), 0, 'the drawing is shown');
    // The window of the options, still open, stays below the message: a click on the drawing closes it.
    await page.mouse.click(700, 480);
    await page.waitForTimeout(SETTLE_MS);
    await capture(page, `${name}-drawing-not-saved`);
    await mapiah().getByRole('button', { name: 'Collapse project tree' }).click();
    await shell('notify', 'appearance/changed', { textScale: 2, theme: 'light' });
    await page.evaluate(() => { document.getElementById('frame').style.width = '480px'; });
    await page.waitForTimeout(START_SETTLE_MS);
    await capture(page, `${name}-drawing-not-saved-200`);
    await shell('notify', 'appearance/changed', { textScale: 1, theme: 'light' });
    await page.evaluate(() => { document.getElementById('frame').style.width = ''; });
    await page.waitForTimeout(START_SETTLE_MS);

    // The button opens the text at the character: the next key replaces it.
    await goToLine.click();
    await arrives(/^mapiah textarea/, 'text at the character');
    await page.keyboard.type('e');
    await message.waitFor({ state: 'detached', timeout: FOCUS_TIMEOUT_MS });
    await page.waitForTimeout(START_SETTLE_MS);
    assert.equal((await states()).at(-1), 'saved');
    assert.match(draft.files['latin.th2'], /3 e/);
  },

  'asks before a text is lost without a frame': async (open) => {
    const { page, closes } = await open(`${BASE}?depot=club/exemple&brouillon=essai&topo=thconfig`);
    await page.locator('flt-semantics[aria-label="a.th"]').first().click({ timeout: START_TIMEOUT_MS });
    await page.waitForTimeout(START_SETTLE_MS);
    await page.keyboard.type('# one');
    await page.waitForTimeout(SETTLE_MS);
    assert.equal(await closes(), true);
  },

  'shows the line that the shell names': async (open, name) => {
    const { page, mapiah, shell, received, waitFor, where } = await open();
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    const reveal = async (file, firstLine, focus) => {
      await shell('notify', 'reveal', { targets: [{ file, firstLine }], open: true, focus });
      await page.waitForTimeout(START_SETTLE_MS);
      assert.equal((await received('document/shown')).at(-1).file, file);
    };
    await reveal('a.th', 3, true);
    assert.match(await where(), /^mapiah textarea/);
    assert.equal(await mapiah().evaluate(() => {
      const { value, selectionStart } = document.activeElement;
      return value.slice(0, selectionStart).split('\n').length;
    }), 3);
    await reveal('plan.th2', 3, false);
    await capture(page, `${name}-reveal`);
  },

  'shows the errors of a compilation': async (open, name) => {
    const { page, mapiah, shell, waitFor } = await open();
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'a.th' });
    const text = '<b>unknown station</b>';
    await shell('notify', 'diagnostics/set', { items: [
      { severity: 'error', file: 'a.th', line: 3, message: text, advice: null },
      { severity: 'warning', file: 'plan.th2', line: 3, message: 'far away', advice: 'Move it.' },
    ] });
    await page.waitForTimeout(START_SETTLE_MS);
    await capture(page, `${name}-errors`);
    assert.equal(await mapiah().evaluate(() => document.querySelectorAll('b').length), 0);
    await shell('notify', 'diagnostics/set', { items: [] });
  },

  'reads the files again without a false conflict': async (open) => {
    const { draft, page, shell, received, waitFor, where } = await open();
    const lastState = async () => (await received('document/saveState')).at(-1);
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'a.th', focus: true });
    assert.match(await where(), /^mapiah textarea/);

    // Another tab writes: Mapiah reads its text, then writes on.
    draft.files['a.th'] = `# other tab\n${draft.files['a.th']}`;
    assert.deepEqual(await shell('request', 'document/reload', { files: ['a.th'] }), {});
    await page.waitForTimeout(START_SETTLE_MS);
    await page.keyboard.type('# mine');
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    assert.match(draft.files['a.th'], /# other tab/);
    assert.match(draft.files['a.th'], /# mine/);

    // The shell goes back to a version while a text waits.
    draft.gate = new Promise(() => {});
    await page.keyboard.type('# lost');
    draft.gate = undefined;
    draft.files['a.th'] = DRAFT['a.th'];
    assert.deepEqual(await shell('request', 'document/reload', { discard: true }), {});
    assert.deepEqual(await lastState(), { file: 'a.th', state: 'saved' });
    await page.waitForTimeout(START_SETTLE_MS * 2);
    assert.equal(draft.files['a.th'], DRAFT['a.th']);
    await page.keyboard.type('# again');
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    assert.match(draft.files['a.th'], /# again/);
    assert.doesNotMatch(draft.files['a.th'], /# (mine|lost)/);

    // The shell deletes a file that is open.
    delete draft.files['a.th'];
    assert.deepEqual(await shell('request', 'document/reload', { discard: true }), {});
    await page.waitForTimeout(START_SETTLE_MS);
    assert.deepEqual((await received('document/shown')).at(-1), { file: null });
    assert.equal(draft.files['a.th'], undefined);
  },

  'lets nobody write under the veil': async (open, name) =>
    writesNothingUnderVeil(await open(), name),

  // The browser then moves the focus long after Mapiah gave it.
  'gives the text its focus again on a slow computer': async (open, name) =>
    writesNothingUnderVeil(await open('/', { frameDelay: SLOW_FRAME_MS }), `${name}-slow`),

  'leaves the focus in the shell while the files are read again': async (open) =>
    leavesFocusInShell(await open()),

  'leaves the focus in the shell on a slow computer': async (open) =>
    leavesFocusInShell(await open('/', { frameDelay: SLOW_FRAME_MS })),

  'keeps the settings in the account': async (open, name) => {
    const { draft, page, mapiah, waitFor } = await open();
    const loupe = () => mapiah().getByRole('switch', { name: 'Show loupe' });
    const openSettings = async () => {
      await mapiah().getByRole('button', { name: 'Settings' }).first().click();
      await loupe().waitFor();
    };
    const apply = async () => {
      await mapiah().getByRole('button', { name: 'Apply', exact: true }).click();
      await page.waitForTimeout(SETTINGS_SETTLE_MS);
    };
    await page.setViewportSize({ width: 1200, height: 3000 });
    await page.evaluate(() => { window.shell.frame.height = 2800; });
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await openSettings();
    await apply();
    assert.deepEqual(draft.settingsChanges, [], 'nothing changed');
    await loupe().click();
    await apply();
    assert.deepEqual(draft.settingsChanges, [{ TH2Edit_ShowLoupe: false }]);

    await mapiah().evaluate(() => window.location.reload());
    await waitFor('document/shown', 2);
    await page.waitForTimeout(START_SETTLE_MS);
    await openSettings();
    assert.equal(await loupe().getAttribute('aria-checked'), 'false');
    await apply();
    assert.equal(draft.settingsChanges.length, 1);

    // The settings can't be read: the draft opens, and nothing is sent.
    draft.settings = undefined;
    await mapiah().evaluate(() => window.location.reload());
    await waitFor('document/shown', 3);
    await page.waitForTimeout(START_SETTLE_MS);
    assert.equal(await mapiah().getByText('Vos réglages de Mapiah').count(), 1);
    await capture(page, `${name}-settings`);
    const close = mapiah().getByRole('button', { name: 'Fermer' });
    assert.ok((await close.boundingBox()).height >= 44);
    await close.click();
    draft.settings = {};
    await openSettings();
    await loupe().click();
    await apply();
    assert.equal(draft.settingsChanges.length, 1);
  },

  'writes the text of an editor at 16 px, or at the size of the account': async (open) => {
    const { draft, page, mapiah, shell, waitFor } = await open();
    const size = async () => {
      await page.waitForTimeout(START_SETTLE_MS);
      await shell('request', 'document/open', { file: 'a.th', focus: true });
      await page.waitForTimeout(START_SETTLE_MS);
      return mapiah().evaluate(() => getComputedStyle(document.querySelector('textarea')).fontSize);
    };
    await waitFor('document/shown');
    assert.equal(await size(), '16px');
    draft.settings = { TextEditor_FontSize: 13 };
    // The start and the opened file: a request sent before the reload is over gets no answer.
    await waitFor('document/shown', 2);
    await mapiah().evaluate(() => window.location.reload());
    await waitFor('document/shown', 3);
    assert.equal(await size(), '13px');
    assert.deepEqual(draft.settingsChanges, []);
  },

  'asks nobody about a newer version': async (open) => {
    const { page, mapiah, waitFor } = await open();
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await mapiah().getByRole('button', { name: 'About Mapiah' }).click();
    await page.waitForTimeout(START_SETTLE_MS);
    assert.ok(await mapiah().getByText('mapiah-').or(mapiah().getByText('Web')).count() > 0);
  },

  'sends the image added to a drawing': async (open, name) => {
    const { draft, page, mapiah, shell, waitFor, where, closes } = await open();
    const colour = [230, 0, 200];
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'plan.th2', focus: true });
    await page.waitForTimeout(START_SETTLE_MS);
    assert.match(await where(), /^mapiah/);
    // Always there: Playwright then holds the picker of every click. Firefox tells such a held picker as
    // a cancelled one, which the person did not do.
    page.on('filechooser', () => {});
    await mapiah().evaluate(() => window.addEventListener('cancel', (event) =>
      event.stopImmediatePropagation(), true));
    const add = async (file) => {
      const [chooser] = await Promise.all([
        page.waitForEvent('filechooser'), page.keyboard.press('i'),
      ]);
      await chooser.setFiles(file);
    };
    const image = { name: 'Relevé 1.png', mimeType: 'image/png', buffer: pngOf(300, 200, colour) };
    const button = (label) => mapiah().getByRole('button', { name: label });

    // A cut: no line, then another try.
    await page.route('**/image?*', (route) => route.abort());
    await add(image);
    await button('Réessayer').waitFor();
    assert.ok((await button('Réessayer').boundingBox()).height >= 44);
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    assert.equal(draft.files['plan.th2'], DRAFT['plan.th2'], 'drawing after a cut');
    await capture(page, `${name}-image-cut`);
    await page.unroute('**/image?*');

    // A slow server: the person knows, and the page asks before it closes.
    let release;
    draft.gate = new Promise((resolve) => { release = resolve; });
    await button('Réessayer').click();
    await button("Annuler l'envoi").waitFor();
    await capture(page, `${name}-image-sending`);
    assert.equal(await closes(), true, 'asks while an image is on its way');
    release();
    await button("Annuler l'envoi").waitFor({ state: 'detached' });
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    assert.ok(draft.images['img/Releve-1.png'].equals(image.buffer), 'image of the draft');
    assert.match(draft.files['plan.th2'], /img\/Releve-1\.png/, 'line of the image');
    await page.waitForTimeout(START_SETTLE_MS);
    assert.ok(await countPoints(page, colour) > 2_000, 'the image shows');
    await capture(page, `${name}-image`);

    // Undone, the line goes and the image stays.
    await page.keyboard.press('Control+z');
    await page.waitForTimeout(START_SETTLE_MS);
    assert.equal(await countPoints(page, colour), 0, 'the image is gone');
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    assert.equal(draft.files['plan.th2'], DRAFT['plan.th2'], 'drawing after an undo');
    assert.deepEqual(Object.keys(draft.images), ['img/Releve-1.png']);

    // Another image has the name.
    await add({ ...image, buffer: pngOf(300, 200, [0, 0, 255]) });
    await button('Ajouter sous un autre nom').click();
    await button('Ajouter sous un autre nom').waitFor({ state: 'detached' });
    await shell('request', 'document/flush');
    assert.match(draft.files['plan.th2'], /img\/Releve-1-2\.png/);

    await add({ name: 'plan.svg', mimeType: 'image/svg+xml', buffer: Buffer.from('<svg/>') });
    await button('Fermer').click();
    assert.equal(Object.keys(draft.images).length, 2);

    // The page reads the image again from the server.
    await mapiah().evaluate(() => window.location.reload());
    await waitFor('initialize', 2);
    await shell('request', 'document/open', { file: 'plan.th2' });
    await page.waitForTimeout(START_SETTLE_MS * 2);
    assert.ok(await countPoints(page, [0, 0, 255]) > 2_000, 'the image shows after a reload');
  },

  'sends the sketch of a scrap': async (open, name) => {
    const { draft, page, mapiah, shell, waitFor, arrives, press } = await open();
    const button = (label) => mapiah().getByRole('button', { name: label, exact: true });
    const openSketches = async () => {
      await mapiah().locator('flt-semantics[aria-label="Scrap s1"]').first().click({ button: 'right' });
      await mapiah().getByText('Options…').click({ timeout: FOCUS_TIMEOUT_MS });
      await mapiah().getByText('Sketch', { exact: true }).click({ timeout: FOCUS_TIMEOUT_MS });
    };
    await waitFor('document/shown');
    await shell('request', 'document/open', { file: 'plan.th2', focus: true });
    await page.waitForTimeout(START_SETTLE_MS);
    page.on('filechooser', () => {});
    await mapiah().evaluate(() => window.addEventListener('cancel', (event) =>
      event.stopImmediatePropagation(), true));
    await openSketches();
    await mapiah().getByRole('radio', { name: 'Set', exact: true }).click();
    const add = async (file) => {
      const [chooser] = await Promise.all([
        page.waitForEvent('filechooser'), button('Add from file…').click(),
      ]);
      await chooser.setFiles(file);
    };

    // Therion does not draw its own sketches there.
    await add({ name: 'plan.xvi', mimeType: 'text/plain', buffer: Buffer.from('set XVIgrids {1.0 m}') });
    await mapiah().getByText('Therion ne dessine pas un croquis XVI').first().waitFor();
    await button('Fermer').click();
    await button('Fermer').waitFor({ state: 'detached' });
    assert.deepEqual([Object.keys(draft.images), draft.files['img/plan.xvi']], [[], undefined]);

    // The dialog is above the windows of the options, which get no click, even with a large text.
    const image = { name: 'Relevé 1.png', mimeType: 'image/png', buffer: pngOf(300, 200, [230, 0, 200]) };
    await shell('notify', 'appearance/changed', { textScale: 2, theme: 'light' });
    await page.waitForTimeout(START_SETTLE_MS);
    const cancel = await button('Cancel').boundingBox();
    let release;
    draft.gate = new Promise((resolve) => { release = resolve; });
    await add(image);
    await button("Annuler l'envoi").waitFor();
    await page.waitForTimeout(START_SETTLE_MS);
    await capture(page, `${name}-sketch-sending-200`);
    await page.mouse.click(cancel.x + cancel.width / 2, cancel.y + cancel.height / 2);
    release();
    await button("Annuler l'envoi").waitFor({ state: 'detached' });
    await shell('notify', 'appearance/changed', { textScale: 1, theme: 'light' });
    assert.ok(draft.images['img/Releve-1.png'].equals(image.buffer), 'image of the draft');

    // The first coordinate has the focus.
    await arrives(/^mapiah input X/, 'focus after the sending');
    await page.keyboard.type('10');
    await press('Tab');
    await page.keyboard.type('20');
    // The option has grown, but stays in the frame with its buttons.
    const frame = await page.locator('#frame').boundingBox();
    for (const textScale of [2, 1]) {
      await shell('notify', 'appearance/changed', { textScale, theme: 'light' });
      await page.waitForTimeout(START_SETTLE_MS);
      await capture(page, `${name}-sketch-${textScale * 100}`);
      const ok = await button('OK').boundingBox();
      assert.ok(ok.x >= frame.x && ok.x + ok.width <= frame.x + frame.width
        && ok.y >= frame.y && ok.y + ok.height <= frame.y + frame.height, `OK in the frame at ${textScale * 100} %`);
    }
    await button('OK').click();
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    assert.match(draft.files['plan.th2'], /^scrap s1 .*-sketch \.\/img\/Releve-1\.png 10 20$/m);

    // The page reads the sketch again from the server.
    await mapiah().evaluate(() => window.location.reload());
    await waitFor('initialize', 2);
    await shell('request', 'document/open', { file: 'plan.th2' });
    await page.waitForTimeout(START_SETTLE_MS * 2);
    await openSketches();
    await button('Remove sketch').waitFor();
  },

  'shows an image much bigger than the drawing': async (open, name) => {
    const { page, mapiah, shell, waitFor } = await open();
    const colour = [230, 0, 200];
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'plan.th2', focus: true });
    await page.waitForTimeout(START_SETTLE_MS);
    page.on('filechooser', () => {});
    await mapiah().evaluate(() => window.addEventListener('cancel', (event) =>
      event.stopImmediatePropagation(), true));
    const [chooser] = await Promise.all([
      page.waitForEvent('filechooser'), page.keyboard.press('i'),
    ]);
    // Only its bottom right corner has a colour: at the zoom of the drawing, it would be far away.
    await chooser.setFiles({ name: 'plan.png', mimeType: 'image/png',
      buffer: pngOf(8000, 4500, [255, 255, 255], { corner: colour }) });
    await mapiah().getByRole('button', { name: "Annuler l'envoi" }).waitFor({ state: 'detached' });
    const deadline = Date.now() + START_TIMEOUT_MS;
    while (await countPoints(page, colour) < 2_000 && Date.now() < deadline) {
      await page.waitForTimeout(SETTLE_MS);
    }
    await capture(page, `${name}-big-image`);
    assert.ok(await countPoints(page, colour) >= 2_000, 'the far corner of the image shows');
  },

  'opens its menus with Control and a click on a Mac': (open, name) =>
    opensMenusWithControl(open, name, { isMac: true }),

  'opens its menus with Control and a click in Firefox on a Mac': (open, name) =>
    opensMenusWithControl(open, `${name}-firefox`, { isMac: true, isMacFirefox: true }),

  'renames a file in the tree': async (open, name) => {
    const { draft, page, mapiah, shell, received, waitFor, where } = await open();
    const row = (label) => mapiah().locator(`flt-semantics[aria-label="${label}"]`).first();
    const field = mapiah().getByLabel('Nouveau nom').first();
    const rename = async (label) => {
      await row(label).waitFor({ timeout: FOCUS_TIMEOUT_MS });
      await row(label).click({ button: 'right' });
      await mapiah().getByText('Renommer…').click({ timeout: FOCUS_TIMEOUT_MS });
      await field.waitFor({ timeout: FOCUS_TIMEOUT_MS });
      await page.waitForTimeout(SETTLE_MS);
    };
    const shown = async (file) => {
      const end = Date.now() + FOCUS_TIMEOUT_MS;
      while ((await received('document/shown')).at(-1)?.file !== file) {
        assert.ok(Date.now() < end, `${file} is not shown`);
        await page.waitForTimeout(100);
      }
    };
    await waitFor('document/shown');
    await shell('request', 'document/open', { file: 'plan.th2' });
    await shown('plan.th2');

    // Escape gives up. The menu gave the focus to the field.
    await rename('plan.th2');
    assert.match(await where(), /^mapiah input/, 'focus in the field');
    await page.keyboard.type('perdu');
    await capture(page, `${name}-rename-field`);
    await page.keyboard.press('Escape');
    await row('plan.th2').waitFor({ timeout: FOCUS_TIMEOUT_MS });

    // A name that is taken stays in the field, then another one is accepted with Enter.
    draft.files['pris.th2'] = DRAFT['plan.th2'];
    await rename('plan.th2');
    await page.keyboard.type('pris');
    await page.keyboard.press('Enter');
    await mapiah().getByText('porte déjà le nom').first().waitFor({ timeout: FOCUS_TIMEOUT_MS });
    await page.waitForTimeout(SETTLE_MS);
    await capture(page, `${name}-rename-taken`);
    assert.match(await where(), /^mapiah input/, 'focus after a refusal');
    await page.keyboard.press('Control+a');
    await page.keyboard.type('galerie');
    await page.keyboard.press('Enter');
    await shown('galerie.th2');
    assert.equal(draft.files['plan.th2'], undefined);
    assert.equal(draft.files['galerie.th2'], DRAFT['plan.th2']);
    assert.match(draft.files['a.th'], /input galerie\.th2/);
    await row('galerie.th2').waitFor({ timeout: FOCUS_TIMEOUT_MS });
    await page.waitForTimeout(SETTLE_MS);
    await capture(page, `${name}-renamed`);

    // The message undoes it.
    await mapiah().getByRole('button', { name: 'Annuler' }).click();
    await shown('plan.th2');
    assert.deepEqual(draft.files['a.th'], DRAFT['a.th']);
    await row('plan.th2').waitFor({ timeout: FOCUS_TIMEOUT_MS });

    // The buttons do the same as the keys, and the project file keeps its name.
    await rename('a.th');
    await page.keyboard.type('b');
    await mapiah().getByRole('button', { name: 'Renommer' }).click();
    await row('b.th').waitFor({ timeout: FOCUS_TIMEOUT_MS });
    assert.match(draft.files.thconfig, /source b\.th/);
    await row('thconfig').click({ button: 'right' });
    await mapiah().getByText('Déplacer ou supprimer…').waitFor({ timeout: FOCUS_TIMEOUT_MS });
    assert.equal(await mapiah().getByText('Renommer…').count(), 0, 'thconfig keeps its name');
  },

  'closes the menu of a row with a short click': async (open) => {
    const { page, mapiah, waitFor } = await open();
    await waitFor('document/shown');
    const row = (label) => mapiah().locator(`flt-semantics[aria-label="${label}"]`).first();
    const entry = mapiah().getByText('Remove from project').first();
    await row('a.th').waitFor({ timeout: START_TIMEOUT_MS });
    // The menu opens to the right of the pointer: the start of the rows stays free.
    for (const label of ['a.th', 'thconfig', 'plan.th2']) {
      const from = await row('a.th').boundingBox();
      await page.mouse.click(from.x + from.width - 20, from.y + from.height / 2, { button: 'right' });
      await entry.waitFor({ timeout: FOCUS_TIMEOUT_MS });
      const to = await row(label).boundingBox();
      await page.mouse.click(to.x + 100, to.y + to.height / 2);
      await entry.waitFor({ state: 'hidden', timeout: FOCUS_TIMEOUT_MS });
      await page.waitForTimeout(SETTLE_MS);
    }
  },

  'tells its exact version': async (open, name) => {
    const { page, mapiah, waitFor } = await open();
    await waitFor('document/shown');
    await mapiah().getByRole('button', { name: 'About Mapiah' }).first().click();
    const revision = (await readFile(join(folder, 'REVISION'), 'utf8')).trim();
    await mapiah().getByText('Development build').waitFor({ timeout: FOCUS_TIMEOUT_MS });
    // Flutter tells the text of a line that can be selected only once it has the focus, and with a
    // later frame: a slow browser may need longer than SETTLE_MS.
    const line = mapiah().locator('input, textarea').first();
    const deadline = Date.now() + FOCUS_TIMEOUT_MS;
    let text = '';
    while (text === '' && Date.now() < deadline) {
      await line.click({ force: true });
      await page.waitForTimeout(SETTLE_MS);
      text = await line.inputValue();
    }
    assert.ok(text.includes(revision.slice(0, 7)), `the commit line is "${text}"`);
    await capture(page, `${name}-about`);
  },

  'shows only the menu of Mapiah': async (open, name) => {
    const { draft, context, page, mapiah, shell, received, waitFor, where } = await open();
    const menus = () => mapiah().evaluate(() => [window.rightClicks, window.browserMenus]);
    const flush = () => shell('request', 'document/flush');
    const button = (label) => mapiah().getByRole('button', { name: label });
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);

    // The tree.
    // The pointer first: in Firefox, its arrival on the row may make Playwright click twice.
    const row = mapiah().locator('flt-semantics[aria-label="a.th"]').first();
    await row.hover();
    await page.waitForTimeout(SETTLE_MS);
    await row.click({ button: 'right' });
    await page.waitForTimeout(START_SETTLE_MS);
    await capture(page, `${name}-menu-tree`);
    await mapiah().getByText('Déplacer ou supprimer…').click();
    await waitFor('file/manage');
    assert.deepEqual(await received('file/manage'), [{ file: 'a.th' }]);
    assert.deepEqual(await menus(), [1, 0], 'menu of the tree');

    // The drawing.
    await shell('request', 'document/open', { file: 'plan.th2', focus: true });
    await page.waitForTimeout(START_SETTLE_MS);
    await page.mouse.click(800, 400, { button: 'right' });
    await page.waitForTimeout(START_SETTLE_MS);
    assert.deepEqual(await menus(), [2, 0], 'menu of the drawing');

    // A text: the keys, which need no permission of the browser, then the menu.
    await shell('request', 'document/open', { file: 'a.th', focus: true });
    await page.waitForTimeout(START_SETTLE_MS);
    assert.match(await where(), /^mapiah textarea/);
    const write = async (text) => {
      await page.keyboard.press('Control+a');
      await page.keyboard.type(text);
      await page.waitForTimeout(SETTLE_MS);
    };
    const reads = async (text, label) => {
      await page.waitForTimeout(START_SETTLE_MS);
      await flush();
      assert.equal(draft.files['a.th'].trimEnd(), text, label);
    };
    await write('# one ');
    await page.keyboard.press('Control+a');
    await page.keyboard.press('Control+c');
    await page.keyboard.press('End');
    await page.keyboard.press('Control+v');
    await reads('# one # one', 'copied and pasted with the keys');
    await page.keyboard.press('Control+a');
    await page.keyboard.press('Control+x');
    await reads('', 'cut with the keys');
    await page.keyboard.press('Control+v');
    await reads('# one # one', 'pasted after the cut');

    const area = await mapiah().locator('textarea').first().boundingBox();
    const choose = async (label) => {
      await page.waitForTimeout(SETTLE_MS);
      await page.mouse.click(area.x + 12, area.y + 12, { button: 'right' });
      await page.waitForTimeout(SETTLE_MS * 2);
      await capture(page, `${name}-menu-${label}`);
      await button(new RegExp(`^${label}`)).click();
      await page.waitForTimeout(START_SETTLE_MS);
    };
    await write('# two');
    await page.keyboard.press('Control+a');
    // Chromium asks the person, and answers no here until it is told otherwise.
    if (name === 'chromium') {
      await choose('Copy');
      assert.equal(await mapiah().getByText('Ctrl+C').count(), 1, 'copy refused by the browser');
      await capture(page, `${name}-copy-refused`);
      await button('Fermer').click();
      await context.grantPermissions(['clipboard-read', 'clipboard-write']);
      await page.mouse.click(area.x + 200, area.y + 12);
      await page.waitForTimeout(START_SETTLE_MS);
      await page.keyboard.press('Control+a');
    }
    await choose('Copy');
    await page.keyboard.press('Control+a');
    await choose('Cut');
    await reads('', 'cut with the menu');
    await choose('Paste');
    await page.keyboard.type(' three');
    await reads('# two three', 'pasted with the menu, then typed');
    assert.equal((await menus())[1], 0, 'menu of a text');
  },

  'lets the person copy the text of its failure page': async (open, name) => {
    const { page, mapiah } = await open('/?draft=absent');
    // Without it, Chromium refuses the copy in a check, even after a click.
    if (name === 'chromium') {
      await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
    }
    await page.waitForFunction(() => window.shell.received.length > 0, null,
      { timeout: START_TIMEOUT_MS });
    await page.waitForTimeout(START_SETTLE_MS * 2);
    await capture(page, `${name}-failure`);
    const text = mapiah().getByText('Revenez').first();
    const box = await text.boundingBox();
    await page.mouse.dblclick(box.x + 30, box.y + 12);
    await page.mouse.click(box.x + 30, box.y + 12, { button: 'right' });
    await page.waitForTimeout(START_SETTLE_MS);
    await capture(page, `${name}-failure-menu`);
    assert.deepEqual(await mapiah().evaluate(() => [window.rightClicks, window.browserMenus]), [1, 0]);
    await mapiah().getByRole('button', { name: 'Copy' }).click();
    // Firefox would ask before it gives the text.
    if (name === 'chromium') {
      await page.waitForTimeout(START_SETTLE_MS);
      assert.equal(await mapiah().evaluate(() => navigator.clipboard.readText()), 'Revenez');
    }
  },

  'follows the size of the text': async (open, name) => {
    const { page, mapiah, shell, waitFor } = await open();
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    // The project tree then has the rows of a drawing.
    await shell('request', 'document/open', { file: 'plan.th2' });
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'a.th' });
    // The height of the tab of the file follows its text.
    const height = () => mapiah().evaluate(() =>
      document.querySelector('flt-semantics[aria-label*="/a.th"]').getBoundingClientRect().height);
    await page.waitForTimeout(START_SETTLE_MS);
    const before = await height();
    await capture(page, `${name}-100`);
    await shell('notify', 'appearance/changed', { textScale: 2, theme: 'dark' });
    await page.waitForTimeout(START_SETTLE_MS);
    assert.equal(await mapiah().evaluate(() =>
      getComputedStyle(document.documentElement).fontSize), '32px');
    await capture(page, `${name}-200`);
    assert.ok(await height() > before);

    // The bars around a drawing: as Underock does, the frame has the width of the window.
    await shell('request', 'document/open', { file: 'plan.th2' });
    // Waits until the buttons of the bar at the top have a height in this range, inside the frame.
    const showsButtons = async (width, minHeight, maxHeight) => {
      await page.evaluate((value) => { window.shell.frame.width = value; }, width);
      await page.setViewportSize({ width: width + 20, height: 850 });
      await mapiah().waitForFunction(([frameWidth, min, max]) => {
        const found = ['save', 'settings', 'keyboard shortcuts', 'help', 'about mapiah'].map((label) =>
          [...document.querySelectorAll('flt-semantics[role=button]')].find((element) =>
            (element.getAttribute('aria-label') ?? element.textContent).toLowerCase().startsWith(label)
              && element.getBoundingClientRect().top < min));
        return window.innerWidth === frameWidth && !found.includes(undefined)
          && found.map((element) => element.getBoundingClientRect())
            .every(({ height: value, left, right, top }) =>
              value >= min && value <= max && left >= 0 && right <= frameWidth && top >= 0);
      }, [width, minHeight, maxHeight], { timeout: FOCUS_TIMEOUT_MS });
      await staysStill(page);
    };
    for (const width of [1200, 600]) {
      await showsButtons(width, 48, 64);
      await capture(page, `${name}-drawing-200-${width}`);
    }
    await shell('notify', 'appearance/changed', { textScale: 1, theme: 'light' });
    await showsButtons(1200, 40, 40);
    await capture(page, `${name}-drawing-100-1200`);
  },

  // The graphics engine kept the layout of the whole text at each key: about 90 bytes for each
  // character. Its memory never gets smaller, and it stops at 2 GiB.
  'types in a long text without filling the memory': async (open) => {
    const shots = Array.from({ length: LONG_TEXT_LINES }, (_, line) =>
      `  ${line} ${line + 1} 3.45 120 -5 # a shot of a cave\n`);
    const { draft, page, mapiah, shell, waitFor, arrives } = await open('/', {
      files: { 'long.th': `encoding utf-8\n${shots.join('')}` },
    });
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'long.th', focus: true });
    // In the middle, where no line is like the first or the last one: when the lines on the screen
    // start or end as the whole text does, the engine takes one for the other and keeps nothing.
    await shell('notify', 'reveal', {
      targets: [{ file: 'long.th', firstLine: LONG_TEXT_LINES / 2 }], open: true, focus: true,
    });
    await arrives(/^mapiah textarea/, 'long text');
    const memory = () => mapiah().evaluate(() => window.flutterCanvasKit.HEAPU8.length);
    const type = async (keys) => {
      for (let key = 0; key < keys; key += 1) {
        await page.keyboard.press('a');
        await page.waitForTimeout(KEY_PAUSE_MS);
      }
    };
    await type(LONG_TEXT_KEYS);
    const before = await memory();
    await type(LONG_TEXT_KEYS);
    const grown = await memory() - before;
    const kept = LONG_TEXT_KEYS * draft.files['long.th'].length * 90;
    assert.ok(grown < kept / 2, `the memory grew by ${Math.round(grown / 2 ** 20)} MiB in ${LONG_TEXT_KEYS} keys`);
    assert.deepEqual(await shell('request', 'document/flush'), { unsaved: [] });
    assert.ok(draft.files['long.th'].includes('a'.repeat(2 * LONG_TEXT_KEYS)), 'text typed');
  },
};

// What went wrong, and at which line of this file: a message may be as long as a page.
function describe(error) {
  const lines = error.stack.split('\n').filter((line) => line.includes('check-shell.mjs:'));
  return [String(error.message).slice(0, 600), ...lines].join('\n');
}

async function check(name) {
  const browser = await playwright[name].launch();
  let isGood = true;
  for (const [title, step] of Object.entries(steps)
    .filter(([title]) => title.includes(process.env.STEP ?? ''))) {
    const problems = [];
    const windows = [];
    try {
      await step(async (path, options) => {
        const opened = await openWindow(browser, problems, path, options);
        windows.push(opened);
        return opened;
      }, name);
    } catch (error) {
      problems.push(describe(error));
      if (windows.length > 0) await capture(windows.at(-1).page, `${name}-failed`);
    }
    for (const opened of windows) await opened.end();
    console.log(`${name}: ${title}: ${problems.length === 0 ? 'ok' : 'FAILED'}`);
    for (const problem of problems) console.log(`  ${problem.slice(0, 1_500)}`);
    isGood &&= problems.length === 0;
  }
  await browser.close();
  return isGood;
}

const results = await Promise.all((names.length > 0 ? names : ['chromium', 'firefox']).map(check));
process.exit(results.every(Boolean) ? 0 : 1);
