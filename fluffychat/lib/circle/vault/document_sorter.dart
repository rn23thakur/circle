// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/circle/vault/vault_document.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

/// The folder and a name for a document, for example "Aadhaar card".
typedef SortedDocument = ({VaultFolder folder, String? name});

/// Asks `circle-backend/vault.py`, which asks Sarvam, what a document is.
/// Returns null when that isn't possible, so that it can still be saved.
Future<SortedDocument?> sortDocument(
  Client client,
  Uint8List bytes,
  String mimeType,
) async {
  if (!kIsWeb) return null; // the service has the same address as the web app
  try {
    // Proves who the user is, without giving access to their account
    final token = await client.requestOpenIdToken(client.userID!, {});
    final response = await http
        .post(
          Uri.base.resolve('/vault/classify'),
          headers: {
            'Authorization': 'Bearer ${token.accessToken}',
            'Content-Type': mimeType,
          },
          body: bytes,
        )
        .timeout(const Duration(seconds: 100));
    if (response.statusCode != 200) {
      Logs().w('Unable to sort a document: ${response.statusCode}');
      return null;
    }
    final json = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    final name = json['name'];
    return (
      folder: VaultFolder.parse(json['folder']),
      name: name is String && name.isNotEmpty ? name : null,
    );
  } catch (e, s) {
    Logs().w('Unable to sort a document', e, s);
    return null;
  }
}
