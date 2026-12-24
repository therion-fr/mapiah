// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
// Serves a web build of Mapiah under the content security policy of Underock (its ADR-0019), and,
// for `check-shell.mjs`, a small invented draft, the settings of its person and a page that stands for the shell.
import { createHash, randomBytes } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { extname, join, normalize } from 'node:path';

export const BASE = '/mapiah/';
const SHELL_FILES = { '/': 'shell.html', '/shell.mjs': 'shell.mjs' };
const DRAFT = '/api/projets/club/exemple/brouillons/essai/';
const SETTINGS = '/api/mapiah/reglages';
const TYPES = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png',
};
// The hash of an empty style sheet: Flutter's SelectionArea adds one without the nonce, then fills
// it by script.
const EMPTY_STYLE = "'sha256-47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU='";
const SHELL_POLICY = "default-src 'self'; img-src 'self' data:; object-src 'none'; base-uri 'none'; "
  + "frame-ancestors 'none'; form-action 'self'";

const policy = (nonce) => [
  "default-src 'self'", "script-src 'self' 'wasm-unsafe-eval'",
  `style-src 'self' 'nonce-${nonce}' ${EMPTY_STYLE}`, "img-src 'self' data: blob:",
  "object-src 'none'", "base-uri 'self'", "frame-ancestors 'self'", "form-action 'none'",
].join('; ');

async function sendBuild(folder, pathname, response) {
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
}

async function sendShell(name, response) {
  response.writeHead(200, {
    'Content-Type': TYPES[extname(name)], 'Content-Security-Policy': SHELL_POLICY,
  }).end(await readFile(join(import.meta.dirname, name)));
}

// The file routes of the server of Underock, on `files`: the texts of a draft by path, and on `images`:
// the bytes of its images by path.
async function answerDraft(draft, request, url, response) {
  const fingerprint = (text) => createHash('sha256').update(text).digest('hex');
  const send = (status, body) =>
    response.writeHead(status, { 'Content-Type': 'application/json' }).end(JSON.stringify(body));
  const path = url.searchParams.get('chemin');
  const route = `${request.method} ${url.pathname.slice(DRAFT.length)}`;
  if (!draft.isSessionOpen) return send(401, { code: 'non_connecte' });
  if (route === 'GET fichiers') {
    return send(200, {
      commit: 'c0',
      fichiers: [
        ...Object.entries(draft.files).map(([chemin, text]) => ({
          chemin, taille: Buffer.byteLength(text), modifie_le: 1_700_000_000, modifiable: true,
          empreinte: fingerprint(text), octets: Buffer.from(text).toString('base64'),
        })),
        ...Object.entries(draft.images).map(([chemin, bytes]) => ({
          chemin, taille: bytes.length, modifie_le: 1_700_000_000, modifiable: false,
          empreinte: null, octets: null,
        })),
      ],
    });
  }
  if (route === 'GET image' && draft.images[path] !== undefined) {
    return response.writeHead(200, { 'Content-Type': 'image/png' }).end(draft.images[path]);
  }
  if (route === 'POST deplacement') {
    const parts = [];
    for await (const part of request) parts.push(part);
    const { de, vers, base, corriger } = JSON.parse(Buffer.concat(parts).toString());
    if (draft.files[de] === undefined) return send(404, { code: 'introuvable' });
    if (base !== fingerprint(draft.files[de])) return send(409, { code: 'fichier_change' });
    if (draft.files[vers] !== undefined) return send(409, { code: 'fichier_existe' });
    draft.files[vers] = draft.files[de];
    delete draft.files[de];
    let corriges = 0;
    for (const [file, text] of corriger ? Object.entries(draft.files) : []) {
      draft.files[file] = text.split('\n').map((line) => {
        const words = line.split(' ');
        if (!words.includes(de)) return line;
        corriges += 1;
        return words.map((word) => (word === de ? vers : word)).join(' ');
      }).join('\n');
    }
    return send(200, { empreinte: fingerprint(draft.files[vers]), corriges });
  }
  if (route !== 'PUT octets' && route !== 'PUT image') return send(404, { code: 'introuvable' });
  const parts = [];
  for await (const part of request) parts.push(part);
  await draft.gate;
  if (route === 'PUT image') {
    const bytes = Buffer.concat(parts);
    const image = draft.images[path];
    if (image !== undefined && !image.equals(bytes)) return send(409, { code: 'image_existe' });
    draft.images[path] = bytes;
    return send(image === undefined ? 201 : 200, {
      chemin: path, largeur: bytes.readUInt32BE(16), hauteur: bytes.readUInt32BE(20), lfs: false,
    });
  }
  const known = draft.files[path];
  if (known === undefined) return send(404, { code: 'introuvable' });
  if (request.headers['if-match'] !== `"${fingerprint(known)}"`) {
    return send(409, { code: 'fichier_change' });
  }
  const text = Buffer.concat(parts).toString();
  draft.files[path] = text;
  return send(200, { modifie: text !== known, empreinte: fingerprint(text) });
}

// The settings of the account, on `settings`: their values by key. The changes received are kept in
// `settingsChanges`. While `settings` is undefined, the server doesn't have the route.
async function answerSettings(draft, request, response) {
  const send = (status, body) =>
    response.writeHead(status, { 'Content-Type': 'application/json' }).end(JSON.stringify(body));
  if (draft.settings === undefined) return send(404, { code: 'introuvable' });
  if (!draft.isSessionOpen) return response.writeHead(401).end();
  if (request.method === 'GET') return send(200, { reglages: draft.settings });
  const parts = [];
  for await (const part of request) parts.push(part);
  const { reglages } = JSON.parse(Buffer.concat(parts).toString());
  draft.settingsChanges.push(reglages);
  draft.settings = Object.fromEntries(Object.entries({ ...draft.settings, ...reglages })
    .filter(([, value]) => value !== null));
  return response.writeHead(204).end();
}

// Listens on a free port of this machine. `draft` holds `files`, `images`, `settings`,
// `settingsChanges`, `isSessionOpen` and `gate`, a promise each writing of a file waits for. Without it, there is no shell and no server API.
export async function serve(folder, draft) {
  const server = createServer(async (request, response) => {
    const url = new URL(request.url, 'http://localhost');
    const shellFile = draft && SHELL_FILES[url.pathname];
    try {
      if (url.pathname.startsWith(BASE)) await sendBuild(folder, url.pathname, response);
      else if (shellFile) await sendShell(shellFile, response);
      else if (draft && url.pathname.startsWith(DRAFT)) await answerDraft(draft, request, url, response);
      else if (draft && url.pathname === SETTINGS) await answerSettings(draft, request, response);
      else response.writeHead(404).end();
    } catch {
      response.writeHead(404).end();
    }
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  return { server, origin: `http://127.0.0.1:${server.address().port}` };
}
