// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:fluffychat/circle/vault/document_scanner.dart';

@JS('circleVault.scan')
external JSPromise<_JsDocument?> _scan(String options);

@JS('circleVault.view')
external JSPromise<JSAny?> _view(
  String options,
  String type,
  JSUint8Array bytes,
);

extension type _JsDocument(JSObject _) implements JSObject {
  external String get name;
  external String get type;
  external JSUint8Array get bytes;
}

Future<ScannedDocument?> scan(String options) async {
  final document = await _scan(options).toDart;
  if (document == null) return null;
  return (
    name: document.name,
    mimeType: document.type,
    bytes: document.bytes.toDart,
  );
}

Future<void> view(String options, String mimeType, Uint8List bytes) async {
  await _view(options, mimeType, bytes.toJS).toDart;
}
