// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:js_interop';

@JS('circlePush.isOn')
external bool _isOn(String device);

@JS('circlePush.covers')
external bool _covers(String device);

@JS('circlePush.subscribe')
external JSPromise<JSString> _subscribe(String device);

@JS('circlePush.unsubscribe')
external JSPromise<JSString> _unsubscribe();

bool isOn(String device) => _isOn(device);

bool covers(String device) => _covers(device);

Future<String> subscribe(String device) async =>
    (await _subscribe(device).toDart).toDart;

Future<String> unsubscribe() async => (await _unsubscribe().toDart).toDart;
