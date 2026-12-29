// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fluffychat/circle/phone/phone_number_dialog.dart';
import 'package:fluffychat/circle/phone/phone_numbers.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/new_group/new_group_view.dart';
import 'package:fluffychat/utils/file_selector.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call_member.dart';
import 'package:fluffychat/utils/relationships/room_relationships.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/relationship_dialog.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' as sdk;
import 'package:matrix/matrix.dart';

class NewGroup extends StatefulWidget {
  const NewGroup({super.key});

  @override
  NewGroupController createState() => NewGroupController();
}

class NewGroupController extends State<NewGroup> {
  TextEditingController nameController = TextEditingController();

  sdk.CreateRoomPreset createRoomPreset = sdk.CreateRoomPreset.privateChat;

  Uint8List? avatar;

  Uri? avatarUrl;

  bool loading = false;

  bool isSearching = false;

  List<Profile> selectedUsers = [];

  final TextEditingController searchController = TextEditingController();

  List<Profile> foundUsers = [];

  Future<void> selectPhoto() async {
    final photo = await selectFiles(
      context,
      type: FileType.image,
      allowMultiple: false,
    );
    final bytes = await photo.singleOrNull?.readAsBytes();

    setState(() {
      avatarUrl = null;
      avatar = bytes;
    });
  }

  Future<void> _createGroup() async {
    if (!mounted) return;
    final client = Matrix.of(context).client;

    final roomId = await client.createGroupChat(
      visibility: createRoomPreset == sdk.CreateRoomPreset.publicChat
          ? sdk.Visibility.public
          : sdk.Visibility.private,
      preset: createRoomPreset,
      enableEncryption: false,
      invite: selectedUsers.isEmpty
          ? null
          : selectedUsers.map((profile) => profile.userId).toList(),
      groupName: nameController.text.isNotEmpty ? nameController.text : null,
      powerLevelContentOverride:
          createRoomPreset == sdk.CreateRoomPreset.publicChat
          ? null
          : {
              'events': {
                MatrixRtcCallMember.eventType: 0,
                relationshipEventType: 0,
                relationshipTypeEventType: 0,
              },
            },
      initialState: [
        if (avatar != null)
          sdk.StateEvent(
            type: sdk.EventTypes.RoomAvatar,
            content: {'url': avatarUrl.toString()},
          ),
      ],
    );
    if (!mounted) return;
    if (selectedUsers.isNotEmpty) {
      if (client.getRoomById(RoomId(roomId)) == null) {
        await client.waitForRoomInSync(RoomId(roomId), join: true);
      }
      final room = client.getRoomById(RoomId(roomId));
      if (room != null && mounted) {
        await askRelationships(
          context,
          room,
          selectedUsers.map<String>((profile) => profile.userId).toList(),
        );
      }
      if (!mounted) return;
    }

    context.go('/rooms/$roomId');
  }

  Future<void> searchUsers() async {
    final searchTerm = searchController.text.trim().toLowerCase();
    if (searchTerm.isEmpty) {
      final foundUsersMap = <String, Profile>{};
      for (final room in Matrix.of(context).client.rooms) {
        final userId = room.directChatMatrixID;
        if (userId == null) continue;
        final user = room.unsafeGetUserFromMemoryOrFallback(userId);
        foundUsersMap[userId] = Profile(
          userId: userId,
          displayName: user.displayName,
          avatarUrl: user.avatarUrl,
        );
      }
      setState(() {
        foundUsers = foundUsersMap.values.toList();
      });
      return;
    }

    setState(() {
      isSearching = true;
    });

    try {
      final result = await searchPeople(
        Matrix.of(context).client,
        searchTerm,
      );
      setState(() {
        foundUsers = result;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(phoneNumberErrorText(context, e))),
      );
    } finally {
      setState(() {
        isSearching = false;
      });
    }
  }

  Future<void> submitAction([_]) async {
    final client = Matrix.of(context).client;

    try {
      setState(() {
        loading = true;
      });

      final avatar = this.avatar;
      avatarUrl ??= avatar == null ? null : await client.uploadContent(avatar);

      if (!mounted) return;

      await _createGroup();
    } catch (e, s) {
      sdk.Logs().d('Unable to create group', e, s);
      setState(() {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toLocalizedString(context))));
        loading = false;
      });
    }
  }

  void toggleUser(Profile user) {
    setState(() {
      if (!selectedUsers.remove(user)) {
        selectedUsers.add(user);
      }
    });
  }

  @override
  void initState() {
    searchUsers();

    super.initState();
  }

  Timer? _searchCoolDown;

  static const Duration _coolDown = Duration(milliseconds: 500);

  void onSearchTextChanged([String? input]) {
    final searchTerm = input ?? searchController.text;
    if (searchTerm.isEmpty) {
      _searchCoolDown?.cancel();
      setState(() {
        _searchCoolDown = null;
      });
      searchUsers();
      return;
    }
    _searchCoolDown?.cancel();
    _searchCoolDown = Timer(_coolDown, searchUsers);
  }

  void cancelSearch() {
    _searchCoolDown?.cancel();
    searchController.clear();
    searchUsers();
  }

  @override
  void dispose() {
    nameController.dispose();
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NewGroupView(this);

  void setCreateRoomPreset(sdk.CreateRoomPreset? value) {
    if (value == null) return;
    setState(() {
      createRoomPreset = value;
    });
  }
}
