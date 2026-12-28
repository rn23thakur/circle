// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/circle/vault/document_scanner_stub.dart'
    if (dart.library.js_interop) 'package:fluffychat/circle/vault/document_scanner_web.dart'
    as platform;
import 'package:fluffychat/circle/vault/vault_document.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_file_extension.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// A scan or a file from the user's computer. Scans have an empty name.
typedef ScannedDocument = ({String name, String mimeType, Uint8List bytes});

const Set<String> _viewable = {'application/pdf', 'image/jpeg', 'image/png'};

/// Opens the scanner, see `web/scanner.js`. Returns null if the user closes it.
Future<ScannedDocument?> scanDocument(BuildContext context) {
  final l10n = L10n.of(context);
  return platform.scan(
    _options(context, {
      'title': l10n.vaultAdd,
      'close': l10n.close,
      'takePhoto': l10n.vaultTakePhoto,
      'chooseFile': l10n.vaultChooseFile,
      'startingCamera': l10n.vaultStartingCamera,
      'cameraHint': l10n.vaultCameraHint,
      'noCamera': l10n.vaultNoCamera,
      'cornersHint': l10n.vaultCornersHint,
      'corner': l10n.vaultCorner,
      'cleaner': l10n.vaultCleaner,
      'rotate': l10n.vaultRotate,
      'retake': l10n.vaultStartOver,
      'anotherPage': l10n.vaultAnotherPage,
      'removePage': l10n.vaultRemovePage,
      'save': l10n.save,
      'tooBig': l10n.vaultTooBig,
      'unreadable': l10n.vaultUnreadable,
    }),
  );
}

/// Shows a document over the whole window, with a download button.
Future<void> viewDocument(
  BuildContext context,
  VaultDocument document,
  Uint8List bytes,
) async {
  // Group members could upload anything. Other files, such as web pages, must
  // not open inside the app.
  if (!kIsWeb || !_viewable.contains(document.mimeType)) {
    return MatrixFile(
      bytes: bytes,
      name: document.fileName,
      mimeType: document.mimeType,
    ).save(context);
  }
  final l10n = L10n.of(context);
  return platform.view(
    _options(
      context,
      {'close': l10n.close, 'download': l10n.download},
      name: document.name,
      fileName: document.fileName,
    ),
    document.mimeType,
    bytes,
  );
}

String _options(
  BuildContext context,
  Map<String, String> texts, {
  String? name,
  String? fileName,
}) {
  final colors = Theme.of(context).colorScheme;
  String css(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  return jsonEncode({
    'texts': texts,
    'colours': {
      'background': css(colors.surface),
      'text': css(colors.onSurface),
      'surface': css(colors.surfaceContainerHigh),
      'muted': css(colors.onSurfaceVariant),
    },
    'name': name,
    'fileName': fileName,
  });
}
