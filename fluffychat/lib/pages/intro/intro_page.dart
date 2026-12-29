// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/languages/circle_language.dart';
import 'package:fluffychat/circle/languages/language_dialog.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/intro/flows/restore_backup_flow.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/circle_mark.dart';
import 'package:fluffychat/widgets/layouts/login_scaffold.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher_string.dart';

class IntroPage extends StatelessWidget {
  final bool isLoading, hasPresetHomeserver;
  final String? loggingInToHomeserver, welcomeText;
  final VoidCallback login, signUp;

  const IntroPage({
    required this.isLoading,
    required this.loggingInToHomeserver,
    super.key,
    required this.hasPresetHomeserver,
    required this.welcomeText,
    required this.login,
    required this.signUp,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final addMultiAccount = Matrix.of(
      context,
    ).widget.clients.any((client) => client.isLogged());
    final loggingInToHomeserver = this.loggingInToHomeserver;
    const buttonTextStyle = TextStyle(
      fontFamily: 'Outfit',
      fontSize: 18,
      fontWeight: FontWeight.w500,
    );

    final isWide = FluffyThemes.isColumnMode(context);

    return LoginScaffold(
      appBar: AppBar(
        centerTitle: true,
        title: addMultiAccount ? Text(L10n.of(context).addAccount) : null,
        actions: [
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.onSurface,
              iconColor: theme.colorScheme.onSurface,
            ),
            onPressed: () => showLanguageDialog(context),
            icon: const Icon(Icons.language_outlined),
            label: Text(circleLanguages[CircleLanguage.current]!),
          ),
          PopupMenuButton(
            useRootNavigator: true,
            itemBuilder: (_) => [
              // Accounts with a password, such as those of scripts/demo.sh.
              // The buttons below go to the sign-in provider instead
              if (hasPresetHomeserver)
                PopupMenuItem(
                  onTap: isLoading
                      ? null
                      : () async {
                          final path = GoRouterState.of(context).uri.path;
                          final client = await Matrix.of(
                            context,
                          ).getLoginClient();
                          await client.checkHomeserver(
                            Uri.parse(AppSettings.presetHomeserver.value),
                          );
                          if (!context.mounted) return;
                          context.go('$path/login', extra: client);
                        },
                  child: Row(
                    mainAxisSize: .min,
                    spacing: 12,
                    children: [
                      const Icon(Icons.password_outlined),
                      Text(L10n.of(context).loginWithMatrixId),
                    ],
                  ),
                ),
              PopupMenuItem(
                onTap: isLoading ? null : () => restoreBackupFlow(context),
                child: Row(
                  mainAxisSize: .min,
                  spacing: 12,
                  children: [
                    const Icon(Icons.import_export_outlined),
                    Expanded(
                      child: Text(
                        L10n.of(context).hydrate,
                        maxLines: 1,
                        overflow: .ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isWide) ...[
                PopupMenuItem(
                  onTap: () => launchUrlString(AppSettings.privacyPolicy.value),
                  child: Row(
                    mainAxisSize: .min,
                    spacing: 12,
                    children: [
                      const Icon(Icons.privacy_tip_outlined),
                      Text(L10n.of(context).privacy),
                    ],
                  ),
                ),
                PopupMenuItem(
                  onTap: () => PlatformInfos.showDialog(context),
                  child: Row(
                    mainAxisSize: .min,
                    spacing: 12,
                    children: [
                      const Icon(Icons.info_outlined),
                      Text(L10n.of(context).about),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
      body: isLoading
          ? Center(
              child: Column(
                mainAxisAlignment: .center,
                children: [
                  CircularProgressIndicator.adaptive(),
                  if (loggingInToHomeserver != null)
                    Text(L10n.of(context).logInTo(loggingInToHomeserver)),
                ],
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                      child: Column(
                        mainAxisAlignment: isWide
                            ? MainAxisAlignment.center
                            : MainAxisAlignment.spaceBetween,
                        children: [
                          // balances spaceBetween so the intro sits centred
                          const SizedBox.shrink(),
                          Column(
                            mainAxisSize: .min,
                            children: [
                              Hero(
                                tag: 'info-logo',
                                child: CircleMark(
                                  size: (constraints.maxHeight * 0.22).clamp(
                                    104,
                                    184,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                AppSettings.applicationName.value,
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w300,
                                ),
                              ),
                              const SizedBox(height: 32),
                              Text(
                                L10n.of(context).circleHeadline,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 44,
                                  height: 1.12,
                                  fontWeight: FontWeight.w300,
                                ),
                              ),
                              const SizedBox(height: 16),
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 300,
                                ),
                                child: Text(
                                  welcomeText ??
                                      L10n.of(context).circleSubtitle,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 18,
                                    height: 1.5,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (isWide) const SizedBox(height: 40),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 360),
                            child: Column(
                              mainAxisSize: .min,
                              crossAxisAlignment: .stretch,
                              children: [
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size.fromHeight(56),
                                    textStyle: buttonTextStyle,
                                  ),
                                  onPressed: signUp,
                                  child: Text(L10n.of(context).getStarted),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(56),
                                    textStyle: buttonTextStyle,
                                    shape: const StadiumBorder(),
                                    side: BorderSide(
                                      color: theme.colorScheme.outlineVariant,
                                      width: 1.5,
                                    ),
                                  ),
                                  onPressed: login,
                                  child: Text(L10n.of(context).signIn),
                                ),
                                if (!hasPresetHomeserver)
                                  TextButton(
                                    onPressed: () async {
                                      final client = await Matrix.of(
                                        context,
                                      ).getLoginClient();
                                      if (!context.mounted) return;
                                      context.go(
                                        '${GoRouterState.of(context).uri.path}/login',
                                        extra: client,
                                      );
                                    },
                                    child: Text(
                                      L10n.of(context).loginWithMatrixId,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
