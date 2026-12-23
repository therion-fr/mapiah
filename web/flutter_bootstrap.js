// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
{{flutter_js}}
{{flutter_build_config}}

// A server with a content security policy writes its nonce in the script tag of index.html. Flutter
// puts it on the style sheets it adds. The browser hides the attribute, but the property gives it.
const bootstrapScript = document.getElementById('flutter-bootstrap');
const config = {
  // Fonts for the characters that Mapiah's own fonts lack: never from another origin.
  fontFallbackBaseUrl: new URL('fonts/', document.baseURI).href,
};

if (bootstrapScript !== null && bootstrapScript.nonce) {
  config.nonce = bootstrapScript.nonce;
}

_flutter.loader.load({ config });
