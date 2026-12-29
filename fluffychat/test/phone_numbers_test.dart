// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/phone/phone_numbers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Tells phone numbers from names', () {
    expect(looksLikePhoneNumber('98765 43210'), isTrue);
    expect(looksLikePhoneNumber('+91 (98765) 43210'), isTrue);
    expect(looksLikePhoneNumber('98765-43210'), isTrue);
    expect(looksLikePhoneNumber('९८७६५ ४३२१०'), isTrue);
    expect(looksLikePhoneNumber('+65 6123 4567'), isTrue);
    expect(looksLikePhoneNumber('987654321'), isFalse);
    expect(looksLikePhoneNumber('Priya 9876543210'), isFalse);
    expect(looksLikePhoneNumber('Priya'), isFalse);
    expect(looksLikePhoneNumber(''), isFalse);
  });
}
