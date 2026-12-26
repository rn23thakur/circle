// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

/// A photo or document on a wish, stored in Synapse's media store.
class WishAttachment {
  final Uri url;
  final String name;
  final String mimeType;
  final int size;

  const WishAttachment({
    required this.url,
    required this.name,
    required this.mimeType,
    required this.size,
  });

  static WishAttachment? fromJson(Map<String, Object?>? json) {
    final url = Uri.tryParse(json?.tryGet<String>('url') ?? '');
    if (json == null || url == null || !url.isScheme('mxc')) return null;
    return WishAttachment(
      url: url,
      name: json.tryGet<String>('name') ?? 'file',
      mimeType:
          json.tryGet<String>('mimetype') ?? 'application/octet-stream',
      size: json.tryGet<int>('size') ?? 0,
    );
  }

  Map<String, Object?> toJson() => {
    'url': url.toString(),
    'name': name,
    'mimetype': mimeType,
    'size': size,
  };
}

class Wish {
  static const int maxTitleLength = 300;

  final String id;
  final String title;
  final Uri? link;
  final WishAttachment? image;
  final WishAttachment? document;
  final UserId addedBy;
  final DateTime addedAt;

  const Wish({
    required this.id,
    required this.title,
    required this.link,
    required this.image,
    required this.document,
    required this.addedBy,
    required this.addedAt,
  });

  /// Returns null when [json] is not a valid wish, e.g. because it was deleted.
  static Wish? fromJson(
    Map<String, Object?> json, {
    required String id,
    required UserId addedBy,
    required DateTime addedAt,
  }) {
    final title = json.tryGet<String>('title')?.trim() ?? '';
    if (title.isEmpty) return null;
    return Wish(
      id: id,
      title: title,
      link: parseLink(json.tryGet<String>('link') ?? ''),
      image: WishAttachment.fromJson(
        json.tryGetMap<String, Object?>('image'),
      ),
      document: WishAttachment.fromJson(
        json.tryGetMap<String, Object?>('document'),
      ),
      addedBy: addedBy,
      addedAt: addedAt,
    );
  }

  Map<String, Object?> toJson() => {
    'title': title,
    if (link != null) 'link': link.toString(),
    if (image != null) 'image': image?.toJson(),
    if (document != null) 'document': document?.toJson(),
  };

  /// Accepts web links only, with or without `https://`.
  static Uri? parseLink(String input) {
    final text = input.trim();
    if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
    final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
    if (uri == null || !uri.host.contains('.')) return null;
    return uri.isScheme('https') || uri.isScheme('http') ? uri : null;
  }
}
