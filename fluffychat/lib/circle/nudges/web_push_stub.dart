// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Web Push is only for the web app. Phones get notifications their own way.

bool isOn(String device) => false;

bool covers(String device) => false;

Future<String> subscribe(String device) async => '';

Future<String> unsubscribe() async => '';
