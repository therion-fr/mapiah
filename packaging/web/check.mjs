// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
// Opens a web build of Mapiah in a browser, under the content security policy of Underock (its
// ADR-0019), and fails on a violation, on an error or on a request to another origin.
// Usage: node packaging/web/check.mjs <folder of the build> [chromium|firefox…]
import { randomBytes } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { extname, join, normalize } from 'node:path';
import * as playwright from 'playwright';

const BASE = '/mapiah/';
const START_TIMEOUT_MS = 30_000;
// The app reports a drawing error just after its first frame.
const SETTLE_MS = 3_000;
const TYPES = {
  '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.png': 'image/png',
};
// The hash of an empty style sheet: Flutter's SelectionArea adds one without the nonce, then fills
// it by script.
const EMPTY_STYLE = "'sha256-47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU='";

const policy = (nonce) => [
  "default-src 'self'", "script-src 'self' 'wasm-unsafe-eval'",
  `style-src 'self' 'nonce-${nonce}' ${EMPTY_STYLE}`, "img-src 'self' data: blob:",
  "object-src 'none'", "base-uri 'self'", "frame-ancestors 'self'", "form-action 'none'",
].join('; ');

const [folder, ...names] = process.argv.slice(2);
if (folder === undefined) {
  console.error('usage: node packaging/web/check.mjs <folder of the build> [chromium|firefox…]');
  process.exit(2);
}

const server = createServer(async (request, response) => {
  const { pathname } = new URL(request.url, 'http://localhost');
  try {
    if (!pathname.startsWith(BASE)) throw new Error('outside the app');
    const path = normalize(pathname.slice(BASE.length));
    const name = path === '.' ? 'index.html' : path;
    let body = await readFile(join(folder, name));
    const headers = { 'Content-Type': TYPES[extname(name)] ?? 'application/octet-stream' };
    if (name === 'index.html') {
      const nonce = randomBytes(16).toString('base64');
      if (!body.includes('__CSP_NONCE__')) throw new Error('index.html has no place for the nonce');
      body = body.toString().replaceAll('__CSP_NONCE__', nonce);
      headers['Content-Security-Policy'] = policy(nonce);
    }
    response.writeHead(200, headers).end(body);
  } catch {
    response.writeHead(404).end();
  }
});
await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const origin = `http://127.0.0.1:${server.address().port}`;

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
