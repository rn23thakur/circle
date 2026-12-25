// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher_string.dart';

class LoginScaffold extends StatelessWidget {
  static const double contentWidth = 420;

  final Widget body;
  final AppBar? appBar;
  final Widget? bottomNavigationBar;

  const LoginScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.bottomNavigationBar,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = FluffyThemes.isColumnModeByWidth(constraints.maxWidth);
        final bottomNavigationBar = this.bottomNavigationBar;

        return Scaffold(
          key: const Key('LoginScaffold'),
          appBar: appBar,
          body: SafeArea(child: _Narrow(child: body)),
          bottomNavigationBar: isWide
              ? Column(
                  mainAxisSize: .min,
                  children: [
                    if (bottomNavigationBar != null)
                      _Narrow(heightFactor: 1, child: bottomNavigationBar),
                    const _PrivacyButtons(mainAxisAlignment: .center),
                  ],
                )
              : bottomNavigationBar,
        );
      },
    );
  }
}

/// Keeps content in a readable column on wide screens.
class _Narrow extends StatelessWidget {
  final Widget child;
  final double? heightFactor;

  const _Narrow({required this.child, this.heightFactor});

  @override
  Widget build(BuildContext context) => Center(
    heightFactor: heightFactor,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: LoginScaffold.contentWidth),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

class _PrivacyButtons extends StatelessWidget {
  final MainAxisAlignment mainAxisAlignment;
  const _PrivacyButtons({required this.mainAxisAlignment});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shadowTextStyle = TextStyle(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Row(
          mainAxisAlignment: mainAxisAlignment,
          children: [
            TextButton(
              onPressed: () => launchUrlString(
                AppSettings.website.value,
                webOnlyWindowName: '_self',
              ),
              child: Text(L10n.of(context).website, style: shadowTextStyle),
            ),
            TextButton(
              onPressed: () => launchUrlString(AppConfig.supportUrl),
              child: Text(L10n.of(context).help, style: shadowTextStyle),
            ),
            TextButton(
              onPressed: () => launchUrlString(AppSettings.privacyPolicy.value),
              child: Text(L10n.of(context).privacy, style: shadowTextStyle),
            ),
            TextButton(
              onPressed: () => PlatformInfos.showDialog(context),
              child: Text(L10n.of(context).about, style: shadowTextStyle),
            ),
          ],
        ),
      ),
    );
  }
}
