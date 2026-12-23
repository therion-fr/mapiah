// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
// Drives a web build of Mapiah in the frame of a test shell, `shell.html`, on an invented draft:
// the link, the files, the saves, the focus of the keyboard, the lines, the errors, the files that
// change on the server, the read-only state and the settings of the account. No server of Underock is needed.
// Usage: node packaging/web/check-shell.mjs <folder of the build> [chromium|firefox…]
// CAPTURES=<folder> also writes images of the window there.
import assert from 'node:assert/strict';
import { join } from 'node:path';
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
const DRAFT = {
  thconfig: 'encoding utf-8\nsource a.th\n',
  'a.th': 'encoding utf-8\nsurvey a\n  input plan.th2\nendsurvey\n',
  'plan.th2': 'encoding utf-8\nscrap s1 -projection plan\n  point 100 100 station -name 1\n'
    + '  line wall\n    0 0\n    200 50\n    300 200\n  endline\nendscrap\n',
};

const [folder, ...names] = process.argv.slice(2);
if (folder === undefined) {
  console.error('usage: node packaging/web/check-shell.mjs <folder of the build> [chromium|firefox…]');
  process.exit(2);
}

async function capture(page, name) {
  if (process.env.CAPTURES) {
    await page.screenshot({ path: join(process.env.CAPTURES, `${name}.png`) });
  }
}

// A browser window on the test shell, or on Mapiah alone, with a draft of its own.
// With `frameDelay`, each frame of the pages comes that many milliseconds late.
async function openWindow(browser, problems, path = '/', { frameDelay = 0 } = {}) {
  const draft = {
    files: { ...DRAFT }, settings: {}, settingsChanges: [], isSessionOpen: true, gate: undefined,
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
      assert.match(await where(), /^mapiah/, file);
      assert.equal(await press('F6'), 'after', file);
      assert.match(await press('F6'), /^mapiah/, file);
      assert.equal(await press('Shift+F6'), 'before', file);
    }

    await press('F6');
    await mapiah().getByRole('button', { name: 'Keyboard Shortcuts' }).click();
    await page.waitForTimeout(1_000);
    assert.match(await press('Tab'), /^mapiah/, 'dialog');
    assert.equal(await press('F6'), 'after', 'dialog');
    assert.match(await press('F6'), /^mapiah/, 'dialog');
    assert.equal(await press('Shift+F6'), 'before', 'dialog');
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

  'asks nobody about a newer version': async (open) => {
    const { page, mapiah, waitFor } = await open();
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await mapiah().getByRole('button', { name: 'About Mapiah' }).click();
    await page.waitForTimeout(START_SETTLE_MS);
    assert.ok(await mapiah().getByText('mapiah-').or(mapiah().getByText('Web')).count() > 0);
  },

  'follows the size of the text': async (open, name) => {
    const { page, mapiah, shell, waitFor } = await open();
    await waitFor('document/shown');
    await page.waitForTimeout(START_SETTLE_MS);
    await shell('request', 'document/open', { file: 'a.th' });
    // The height of the tab of the file follows its text.
    const height = () => mapiah().evaluate(() =>
      document.querySelector('flt-semantics[aria-label*="/a.th"]').getBoundingClientRect().height);
    await page.waitForTimeout(START_SETTLE_MS);
    const before = await height();
    await shell('notify', 'appearance/changed', { textScale: 2, theme: 'dark' });
    await page.waitForTimeout(START_SETTLE_MS);
    assert.equal(await mapiah().evaluate(() =>
      getComputedStyle(document.documentElement).fontSize), '32px');
    await capture(page, `${name}-200`);
    assert.ok(await height() > before);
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
  for (const [title, step] of Object.entries(steps)) {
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
