// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
// Opens a web build of Mapiah in a browser, under the content security policy of Underock (its
// ADR-0019), and fails on a violation, on an error or on a request to another origin.
// Usage: node packaging/web/check.mjs <folder of the build> [chromium|firefox…]
import * as playwright from 'playwright';
import { BASE, serve } from './serve.mjs';

const START_TIMEOUT_MS = 30_000;
// The app reports a drawing error just after its first frame.
const SETTLE_MS = 3_000;

const [folder, ...names] = process.argv.slice(2);
if (folder === undefined) {
  console.error('usage: node packaging/web/check.mjs <folder of the build> [chromium|firefox…]');
  process.exit(2);
}

const { server, origin } = await serve(folder);

async function check(name) {
  const problems = [];
  const browser = await playwright[name].launch();
  try {
    const page = await browser.newPage();
    page.on('request', (request) => {
      const url = new URL(request.url());
      if (url.protocol.startsWith('http') && url.origin !== origin) problems.push(`request to ${url}`);
    });
    page.on('pageerror', (error) => problems.push(`error: ${error}`));
    page.on('console', (message) => {
      if (message.type() === 'error') problems.push(`console: ${message.text()}`);
    });
    await page.exposeFunction('reportViolation', (text) => problems.push(`policy: ${text}`));
    await page.addInitScript(() => document.addEventListener('securitypolicyviolation', (event) =>
      window.reportViolation(`${event.violatedDirective} blocked ${event.blockedURI}`)));
    // Without a draft in its address, the app shows its failure page: it needs no server API.
    await page.goto(origin + BASE);
    await page.waitForSelector('flutter-view', { state: 'attached', timeout: START_TIMEOUT_MS });
    await page.waitForTimeout(SETTLE_MS);
  } catch (error) {
    problems.push(String(error));
  } finally {
    await browser.close();
  }
  console.log(`${name}: ${problems.length === 0 ? 'ok' : 'FAILED'}`);
  for (const problem of problems) console.log(`  ${problem.slice(0, 400)}`);
  return problems.length === 0;
}

const results = await Promise.all((names.length > 0 ? names : ['chromium']).map(check));
server.close();
process.exit(results.every(Boolean) ? 0 : 1);
