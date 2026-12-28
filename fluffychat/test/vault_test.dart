// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/vault/vault_document.dart';
import 'package:fluffychat/circle/vault/vault_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

const ram = UserId('@ram:circle.local');
const group = RoomId('!family:circle.local');

MatrixEvent event(String id, String type, Map<String, Object?> content) =>
    MatrixEvent(
      type: type,
      content: content,
      senderId: ram,
      eventId: EventId(id),
      originServerTs: DateTime(2026),
    );

Map<String, Object?> details({
  String name = 'Aadhaar card',
  String url = 'mxc://circle.local/abc',
  String folder = 'identity',
}) => {
  'name': name,
  'folder': folder,
  'url': url,
  'mimetype': 'application/pdf',
  'size': 5,
};

VaultDocument? parse(Map<String, Object?> json) => VaultDocument.fromJson(
  json,
  id: '1',
  addedBy: ram,
  addedAt: DateTime(2026),
);

void main() {
  test('survives a round trip', () {
    final document = parse(details())!;
    expect(document.toJson(), details());
    expect(document.fileName, 'Aadhaar card.pdf');
  });

  test('leaves out what is not a document', () {
    expect(parse(details(name: ' ')), isNull);
    expect(parse(details(url: 'https://example.com/a')), isNull);
    expect(parse({}), isNull);
    expect(parse(details(folder: 'unknown'))!.folder, VaultFolder.other);
  });

  test('makes safe file names', () {
    expect(parse(details(name: 'a/b: c.PDF'))!.fileName, 'a-b- c.PDF');
  });

  test('the newest change to a group document counts', () {
    final documents = GroupVault.readDocuments([
      event('4', GroupVault.editType, {
        'document': '1',
        'name': 'Ram Aadhaar',
        'folder': 'home',
      }),
      event('3', GroupVault.editType, {
        'document': '1',
        'name': 'Old',
        'folder': 'work',
      }),
      // Removed documents have no content
      event('2', GroupVault.documentType, {}),
      event('1', GroupVault.documentType, details()),
    ], group);
    expect(documents.single.name, 'Ram Aadhaar');
    expect(documents.single.folder, VaultFolder.home);
    expect(documents.single.url.toString(), 'mxc://circle.local/abc');
  });
}
