// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/languages/circle_language.dart';
import 'package:fluffychat/circle/languages/message_translator.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The words of a message, without formatting. Empty if it has none, for
/// example because it is a photo.
String textToTranslate(Event? event) {
  const types = {MessageTypes.Text, MessageTypes.Notice, MessageTypes.Emote};
  if (event == null || !types.contains(event.messageType)) return '';
  return event.calcUnlocalizedBody(hideReply: true, plaintextBody: true);
}

/// Builds with the translation of an incoming message to the user's language.
/// It is null while there is none, and when the message doesn't need one.
class TranslationBuilder extends StatefulWidget {
  final Event? event;
  final Widget Function(BuildContext context, String? translation) builder;

  const TranslationBuilder(this.event, {required this.builder, super.key});

  @override
  State<TranslationBuilder> createState() => _TranslationBuilderState();
}

class _TranslationBuilderState extends State<TranslationBuilder> {
  late String _text;
  String? _translation;

  @override
  void initState() {
    super.initState();
    CircleLanguage.chosen.addListener(_onLanguage);
    CircleLanguage.translates.addListener(_onLanguage);
    _text = textToTranslate(widget.event);
    _translate();
  }

  @override
  void didUpdateWidget(TranslationBuilder old) {
    super.didUpdateWidget(old);
    final text = textToTranslate(widget.event);
    // Another message, edited, or just sent
    if (text != _text || old.event?.status != widget.event?.status) {
      _text = text;
      _translate();
    }
  }

  @override
  void dispose() {
    CircleLanguage.chosen.removeListener(_onLanguage);
    CircleLanguage.translates.removeListener(_onLanguage);
    super.dispose();
  }

  void _onLanguage() => setState(() {
    _translate();
  });

  Future<void> _translate() async {
    final event = widget.event;
    final text = _text;
    final language = MessageTranslator.language;
    if (event == null || language == null || !MessageTranslator.isFor(event)) {
      _translation = null;
      return;
    }
    // Without waiting if possible, so that nothing jumps when scrolling
    _translation = MessageTranslator.instance.known(text, language);
    if (_translation != null) return;
    final translation = await MessageTranslator.instance.translate(
      event.room.client,
      text,
      language,
    );
    if (!mounted || translation == null) return;
    if (text != _text || language != MessageTranslator.language) return;
    setState(() => _translation = translation);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _translation);
}

/// An incoming message in the user's language, with a button that shows the
/// original. Messages in that language already stay as they are.
class TranslatedMessage extends StatefulWidget {
  final Event event;
  final Color textColor;

  /// Builds the message. Gets null when the original should be shown.
  final Widget Function(String? translation) builder;

  const TranslatedMessage(
    this.event, {
    required this.textColor,
    required this.builder,
    super.key,
  });

  @override
  State<TranslatedMessage> createState() => _TranslatedMessageState();
}

class _TranslatedMessageState extends State<TranslatedMessage> {
  bool _showsOriginal = false;

  @override
  void didUpdateWidget(TranslatedMessage old) {
    super.didUpdateWidget(old);
    if (old.event.eventId != widget.event.eventId) _showsOriginal = false;
  }

  @override
  Widget build(BuildContext context) => TranslationBuilder(
    widget.event,
    builder: (context, translation) {
      if (translation == null) return widget.builder(null);
      final l10n = L10n.of(context);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          widget.builder(_showsOriginal ? null : translation),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: widget.textColor,
                iconColor: widget.textColor,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: const TextStyle(fontSize: 13),
              ),
              onPressed: () => setState(() => _showsOriginal = !_showsOriginal),
              icon: const Icon(Icons.translate_outlined, size: 16),
              label: Text(
                _showsOriginal ? l10n.viewTranslation : l10n.viewOriginal,
              ),
            ),
          ),
        ],
      );
    },
  );
}
