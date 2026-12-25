// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

/// Circle brand colours, mirroring design/tokens.json.
abstract class CircleColors {
  static const ink = Color(0xFF000000);
  static const graphite = Color(0xFF3D3D3D);
  static const stone = Color(0xFF6B6B6B);
  static const mist = Color(0xFFD9D9D9);
  static const fog = Color(0xFFF2F2F2);
  static const paper = Color(0xFFFFFFFF);
  static const error = Color(0xFFC62828);
  static const answer = Color(0xFF1B7F3B);

  static ColorScheme scheme(Brightness brightness) {
    final light = brightness == Brightness.light;
    final text = light ? ink : paper;
    final background = light ? paper : ink;
    final surface = light ? fog : const Color(0xFF1A1A1A);
    final secondaryText = light ? graphite : mist;
    final mutedText = light ? stone : const Color(0xFFA3A3A3);
    final border = light ? mist : graphite;

    return ColorScheme.fromSeed(
      brightness: brightness,
      seedColor: ink,
      dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
    ).copyWith(
      primary: text,
      onPrimary: background,
      primaryContainer: light ? mist : graphite,
      onPrimaryContainer: text,
      secondary: secondaryText,
      onSecondary: background,
      secondaryContainer: surface,
      onSecondaryContainer: text,
      tertiary: light ? graphite : mist,
      onTertiary: background,
      tertiaryContainer: light ? mist : graphite,
      onTertiaryContainer: text,
      error: error,
      onError: paper,
      surface: background,
      onSurface: text,
      onSurfaceVariant: mutedText,
      surfaceContainerLowest: background,
      surfaceContainerLow: light
          ? const Color(0xFFF8F8F8)
          : const Color(0xFF0F0F0F),
      surfaceContainer: surface,
      surfaceContainerHigh: light
          ? const Color(0xFFEBEBEB)
          : const Color(0xFF242424),
      surfaceContainerHighest: light
          ? const Color(0xFFE4E4E4)
          : const Color(0xFF2E2E2E),
      outline: mutedText,
      outlineVariant: border,
      surfaceTint: Colors.transparent,
    );
  }
}
