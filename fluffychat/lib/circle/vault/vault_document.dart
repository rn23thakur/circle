// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The folders of every vault, as in `circle-backend/vault.py`.
enum VaultFolder {
  identity(Icons.badge_outlined),
  money(Icons.account_balance_outlined),
  bills(Icons.receipt_long_outlined),
  insurance(Icons.shield_outlined),
  health(Icons.medical_information_outlined),
  education(Icons.school_outlined),
  home(Icons.home_outlined),
  vehicle(Icons.directions_car_outlined),
  travel(Icons.luggage_outlined),
  work(Icons.work_outlined),
  other(Icons.folder_outlined);

  final IconData icon;

  const VaultFolder(this.icon);

  static VaultFolder parse(Object? name) =>
      values.where((folder) => folder.name == name).firstOrNull ?? other;

  String localized(L10n l10n) => switch (this) {
    identity => l10n.vaultIdentity,
    money => l10n.vaultMoney,
    bills => l10n.vaultBills,
    insurance => l10n.vaultInsurance,
    health => l10n.vaultHealth,
    education => l10n.vaultEducation,
    home => l10n.vaultHome,
    vehicle => l10n.vaultVehicle,
    travel => l10n.vaultTravel,
    work => l10n.vaultWork,
    other => l10n.vaultOther,
  };
}

class VaultDocument {
  static const int maxNameLength = 100;

  final String id;
  final String name;
  final VaultFolder folder;

  /// The file, always an mxc uri.
  final Uri url;
  final String mimeType;
  final int size;
  final UserId addedBy;
  final DateTime addedAt;

  /// The group whose vault it is in, or null for the user's own vault.
  final RoomId? group;

  const VaultDocument({
    required this.id,
    required this.name,
    required this.folder,
    required this.url,
    required this.mimeType,
    required this.size,
    required this.addedBy,
    required this.addedAt,
    this.group,
  });

  /// Returns null if this isn't a valid document. Any group member can write it.
  static VaultDocument? fromJson(
    Map<String, Object?> json, {
    required String id,
    required UserId addedBy,
    required DateTime addedAt,
    RoomId? group,
  }) {
    final name = cleanName(json.tryGet<String>('name') ?? '');
    final url = Uri.tryParse(json.tryGet<String>('url') ?? '');
    if (name.isEmpty || url == null || !url.isScheme('mxc')) return null;
    return VaultDocument(
      id: id,
      name: name,
      folder: VaultFolder.parse(json['folder']),
      url: url,
      mimeType: json.tryGet<String>('mimetype') ?? '',
      size: json.tryGet<int>('size') ?? 0,
      addedBy: addedBy,
      addedAt: addedAt,
      group: group,
    );
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'folder': folder.name,
    'url': url.toString(),
    'mimetype': mimeType,
    'size': size,
  };

  VaultDocument copyWith({String? name, VaultFolder? folder}) => VaultDocument(
    id: id,
    name: name ?? this.name,
    folder: folder ?? this.folder,
    url: url,
    mimeType: mimeType,
    size: size,
    addedBy: addedBy,
    addedAt: addedAt,
    group: group,
  );

  /// What the file is called when it is downloaded.
  String get fileName {
    final extension = switch (mimeType) {
      'application/pdf' => '.pdf',
      'image/jpeg' => '.jpg',
      'image/png' => '.png',
      _ => '',
    };
    final base = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
    return base.toLowerCase().endsWith(extension) ? base : '$base$extension';
  }

  static String cleanName(String name) {
    final clean = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= maxNameLength
        ? clean
        : clean.substring(0, maxNameLength);
  }
}
