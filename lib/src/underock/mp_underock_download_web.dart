// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:js_interop';

extension type _Document(JSObject _) implements JSObject {
  external _Element get body;

  external _Anchor createElement(String tagName);
}

extension type _Element(JSObject _) implements JSObject {
  external void append(_Element child);

  external void remove();
}

extension type _Anchor(JSObject _) implements _Element {
  external set href(String href);

  external set download(String fileName);

  external void click();
}

@JS('document')
external _Document get _document;

/// Downloads [url], a file of the origin of the page, as [fileName]. The
/// page keeps its address. Returns whether the browser was asked: it tells
/// the person itself what becomes of the download.
bool mpUnderockDownload(Uri url, {required String fileName}) {
  final _Anchor anchor = _document.createElement('a')
    ..href = url.toString()
    ..download = fileName;

  /// Some browsers ignore a click on a link that is not in the page.
  _document.body.append(anchor);
  anchor
    ..click()
    ..remove();

  return true;
}
