// SPDX-FileCopyrightText: 2026 Circle
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/circle/events/circle_event.dart';
import 'package:fluffychat/circle/events/contact_picker.dart';
import 'package:fluffychat/circle/events/event_store.dart';
import 'package:fluffychat/circle/widgets/circle_motion.dart';
import 'package:fluffychat/circle/widgets/desktop_columns.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Adds an event, or changes the one with [eventId].
class EventFormPage extends StatefulWidget {
  final String? eventId;

  /// Asks for the user's own birthday instead of any event.
  final bool birthday;

  /// Makes an event for a whole group instead of the user's own.
  final bool forGroup;

  const EventFormPage({
    this.eventId,
    this.birthday = false,
    this.forGroup = false,
    super.key,
  });

  @override
  State<EventFormPage> createState() => _EventFormPageState();
}

class _EventFormPageState extends State<EventFormPage> {
  late final Client _client = Matrix.of(context).client;
  late final EventStore _store = EventStore(_client);
  late final Future<EventContacts> _contacts;

  final TextEditingController _title = TextEditingController();
  final TextEditingController _description = TextEditingController();
  bool _forGroup = false;
  RoomId? _group;
  String? _groupError;
  CircleEvent? _saved;
  DateTime? _date;
  bool _yearly = false;
  bool _birthday = false;
  Set<String> _withPeople = {};
  Set<String> _groups = {};
  Set<String> _people = {};
  String? _titleError;
  String? _dateError;
  bool _filled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_filled) return;
    _filled = true;
    final locals = MatrixLocals(L10n.of(context));
    _contacts = _store.loadContacts(
      (group) => group.getLocalizedDisplayname(locals),
    );
    final saved = _saved = widget.eventId == null
        ? null
        : _store.events
              .where((event) => event.key == widget.eventId)
              .firstOrNull;
    if (saved != null) {
      _title.text = saved.title;
      _description.text = saved.description;
      _group = saved.group;
      _forGroup = saved.group != null;
      _date = saved.date;
      _yearly = saved.yearly;
      _birthday = saved.birthday;
      _withPeople = {
        ...saved.withPeople,
        saved.owner,
      }..remove(_client.userID);
      _groups = {...saved.groups};
      _people = {...saved.people};
    } else if (widget.birthday) {
      _yearly = _birthday = true;
    } else if (widget.forGroup) {
      _forGroup = true;
      final groups = _store.ownGroups;
      if (groups.length == 1) _group = groups.single.id;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year + 50),
    );
    if (date == null || !mounted) return;
    setState(() {
      _date = date;
      _dateError = null;
    });
  }

  Future<void> _save() async {
    final l10n = L10n.of(context);
    final title = _birthday ? l10n.birthday : _title.text.trim();
    final date = _date;
    final now = DateTime.now();
    final isOver =
        date != null &&
        !_yearly &&
        date.isBefore(DateTime(now.year, now.month, now.day));
    setState(() {
      _titleError = title.isEmpty ? l10n.eventNeedsName : null;
      _dateError = date == null
          ? l10n.eventNeedsDate
          : isOver
          ? l10n.eventIsOver
          : null;
      _groupError = _forGroup && _group == null ? l10n.eventNeedsGroup : null;
    });
    if (title.isEmpty || date == null || isOver || _groupError != null) return;

    final owner = _saved?.owner ?? _client.userID!;
    final event = CircleEvent(
      id: _saved?.id ?? 'e${now.microsecondsSinceEpoch}',
      title: title,
      description: _description.text.trim(),
      date: date,
      yearly: _yearly,
      birthday: _birthday,
      owner: owner,
      withPeople: {
        ..._withPeople.map(UserId.new),
        _client.userID!,
      }..remove(owner),
      accepted: _saved?.accepted ?? const {},
      declined: _saved?.declined ?? const {},
      groups: _groups.map(RoomId.new).toSet(),
      people: _people.map(UserId.new).toSet(),
      group: _group,
    );
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => _store.save(event),
    );
    if (result.error != null || !mounted) return;
    context.go('/rooms/events');
  }

  Future<void> _remove(CircleEvent event) async {
    final l10n = L10n.of(context);
    final consent = await showOkCancelAlertDialog(
      context: context,
      title: l10n.removeEventQuestion,
      message: event.withPeople.isEmpty ? null : l10n.removeEventDescription,
      okLabel: l10n.remove,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (consent != OkCancelResult.ok || !mounted) return;
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => _store.remove(event),
    );
    if (result.error != null || !mounted) return;
    context.go('/rooms/events');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final saved = _saved;
    final title = _birthday
        ? (saved == null ? l10n.addYourBirthday : l10n.yourBirthday)
        : saved != null
        ? l10n.editEvent
        : _forGroup
        ? l10n.addGroupEvent
        : l10n.addEvent;
    return Scaffold(
      appBar: AppBar(
        leading: Center(
          child: BackButton(onPressed: () => context.go('/rooms/events')),
        ),
        title: Text(title),
        actions: [
          if (saved != null)
            IconButton(
              tooltip: l10n.remove,
              icon: const Icon(Icons.delete_outlined),
              onPressed: () => _remove(saved),
            ),
        ],
      ),
      body: FutureBuilder<EventContacts>(
        future: _contacts,
        builder: (context, snapshot) {
          final contacts = snapshot.data;
          if (contacts == null) {
            return Center(
              child: snapshot.hasError
                  ? Text(l10n.oopsSomethingWentWrong)
                  : const CircleLoader(),
            );
          }
          return MaxWidthBody(
            innerPadding: const EdgeInsets.all(16),
            child: SideBySide(
              left: _details(context),
              right: _forGroup
                  ? _groupChoice(context)
                  : _audience(context, contacts),
            ),
          );
        },
      ),
    );
  }

  Widget _details(BuildContext context) {
    final l10n = L10n.of(context);
    final date = _date;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        if (!_birthday) ...[
          TextField(
            controller: _title,
            autofocus: true,
            maxLength: CircleEvent.maxTitleLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: l10n.eventName,
              hintText: l10n.eventNameHint,
              errorText: _titleError,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _description,
            minLines: 2,
            maxLines: 5,
            maxLength: CircleEvent.maxDescriptionLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: l10n.eventDescription,
              hintText: l10n.eventDescriptionHint,
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 16),
        ],
        InkWell(
          onTap: _pickDate,
          borderRadius: BorderRadius.circular(8),
          child: InputDecorator(
            isEmpty: date == null,
            decoration: InputDecoration(
              labelText: _birthday ? l10n.whenIsYourBirthday : l10n.eventDate,
              errorText: _dateError,
              suffixIcon: const Icon(Icons.calendar_today_outlined),
            ),
            child: Text(
              date == null
                  ? ''
                  : DateFormat.yMMMMd(
                      Localizations.localeOf(context).languageCode,
                    ).format(date),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (!_birthday)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.repeatEveryYear),
            value: _yearly,
            onChanged: (yearly) => setState(() => _yearly = yearly),
          ),
        const SizedBox(height: 16),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(onPressed: _save, child: Text(l10n.save)),
        ),
        const SizedBox(height: 32),
      ],
    );
  }

  /// The group can't change later, because the event is kept in it.
  Widget _groupChoice(BuildContext context) {
    final l10n = L10n.of(context);
    final locals = MatrixLocals(l10n);
    final group = _group;
    final groups = _saved == null
        ? _store.ownGroups
        : [?(group == null ? null : _client.getRoomById(group))];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        const SizedBox.shrink(),
        InputDecorator(
          isEmpty: group == null,
          decoration: InputDecoration(
            labelText: l10n.eventGroup,
            errorText: _groupError,
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<RoomId>(
              value: group,
              isDense: true,
              isExpanded: true,
              items: [
                for (final room in groups)
                  DropdownMenuItem(
                    value: room.id,
                    child: Text(
                      room.getLocalizedDisplayname(locals),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _saved != null
                  ? null
                  : (group) => setState(() {
                      _group = group;
                      _groupError = null;
                    }),
            ),
          ),
        ),
        Text(l10n.eventGroupDescription),
      ],
    );
  }

  Widget _audience(BuildContext context, EventContacts contacts) {
    final l10n = L10n.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 32,
      children: [
        if (!_birthday)
          ContactField(
            title: l10n.eventWith,
            description: l10n.eventWithDescription,
            contacts: contacts.people,
            selected: _withPeople,
            onChanged: (ids) => setState(() => _withPeople = ids),
          ),
        ContactField(
          title: l10n.remindGroups,
          description: l10n.remindGroupsDescription,
          contacts: contacts.groups,
          selected: _groups,
          onChanged: (ids) => setState(() => _groups = ids),
        ),
        ContactField(
          title: l10n.remindPeople,
          description: l10n.remindPeopleDescription,
          contacts: contacts.people,
          selected: _people,
          onChanged: (ids) => setState(() => _people = ids),
        ),
      ],
    );
  }
}
