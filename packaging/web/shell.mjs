// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
// Stands for the shell of Underock around the frame of Mapiah, for `check-shell.mjs`. As the shell,
// it gives the focus back when Flutter takes it at the start, but not later: the check sees it then.
const zone = document.getElementById('zone');
const options = new URLSearchParams(window.location.search);
const received = [];
const waiting = new Map();
const START_MS = 500;
let nextId = 1;
let portCount = 0;
let port;
let frame;
let isStarting = true;
let greeted = false;

const send = (message) => port.postMessage(JSON.stringify({ jsonrpc: '2.0', ...message }));
const notify = (method, params = {}) => send({ method, params });

function request(method, params = {}) {
  const id = nextId++;
  send({ id, method, params });
  return new Promise((resolve) => waiting.set(id, resolve));
}

function enter(target) {
  isStarting = false;
  frame.focus();
  notify('focus/enter', { target });
}

function receive(text) {
  const message = JSON.parse(text);
  received.push(message);
  if (message.method === undefined) {
    waiting.get(message.id)?.(message.result ?? message.error);
    waiting.delete(message.id);
  } else if (message.method === 'initialize') {
    send({
      id: message.id,
      result: {
        protocolVersion: 1,
        server: { name: 'Test shell', version: '0' },
        capabilities: [
          'open', 'reveal', 'reload', 'save', 'diagnostics', 'access', 'textScale', 'focus',
          'session', 'compilation', 'files',
        ],
        project: { repository: 'club/exemple', draft: options.get('draft') ?? 'essai', topo: 'thconfig' },
        readOnly: false,
        appearance: { textScale: 1, theme: 'light' },
      },
    });
  } else if (message.method === 'document/shown') {
    setTimeout(() => { isStarting = false; }, START_MS);
  } else if (message.method === 'focus/leave') {
    document.getElementById(message.params.direction === 'backward' ? 'before' : 'after').focus();
  }
}

// With `mute`, the check opens the link itself.
const isMute = options.has('mute');

function openLink() {
  port?.close();
  const channel = new MessageChannel();
  port = channel.port1;
  port.onmessage = ({ data }) => receive(data);
  portCount += 1;
  frame.contentWindow.postMessage('mapiah/port', window.location.origin, [channel.port2]);
}

window.addEventListener('message', (event) => {
  if (event.origin !== window.location.origin || event.source !== frame.contentWindow
    || event.data !== 'mapiah/hello') return;
  greeted = true;
  if (!isMute) openLink();
});

window.addEventListener('blur', () => setTimeout(() => {
  if (isStarting && document.activeElement === frame) document.getElementById('before').focus();
}));

window.addEventListener('keydown', (event) => {
  if (event.key !== 'F6') return;
  event.preventDefault();
  enter('previous');
});

// Tab reaches an edge, never the frame itself: the shell then names the control.
function edge(target) {
  const element = document.createElement('span');
  element.tabIndex = 0;
  element.addEventListener('focus', () => enter(target));
  return element;
}

frame = document.createElement('iframe');
frame.id = 'frame';
frame.title = 'Mapiah';
frame.src = '/mapiah/';
frame.tabIndex = -1;
// A click in the frame asks for the focus, also during the start.
frame.addEventListener('load', () => {
  frame.contentWindow.addEventListener('pointerdown', () => { isStarting = false; }, true);
});
frame.width = 1100;
frame.height = 700;
document.getElementById('before').focus();
zone.append(edge('first'), frame, edge('last'));

window.shell = {
  received, notify, request, enter, openLink, frame,
  isGreeted: () => greeted, portCount: () => portCount,
};
