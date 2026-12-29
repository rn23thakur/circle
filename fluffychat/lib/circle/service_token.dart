// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

({UserId user, String token, DateTime expires})? _current;

/// A token for Circle's own services, such as `circle-backend/translate.py`.
/// It proves who the user is, without giving access to their account.
Future<String> getServiceToken(Client client) async {
  final user = client.userID!;
  final old = _current;
  if (old != null && old.user == user && old.expires.isAfter(DateTime.now())) {
    return old.token;
  }
  final token = await client.requestOpenIdToken(user, {});
  _current = (
    user: user,
    token: token.accessToken,
    expires: DateTime.now().add(Duration(seconds: token.expiresIn ~/ 2)),
  );
  return token.accessToken;
}

/// After a service has refused it.
void forgetServiceToken() => _current = null;
