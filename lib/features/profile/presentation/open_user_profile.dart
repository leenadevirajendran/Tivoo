import 'package:flutter/material.dart';

import '../../home/domain/models/live_stream_card_model.dart';
import 'screens/profile_screen.dart';

/// Opens someone's full profile page, the same way from everywhere (reels, comments,
/// the post viewer, chats, lists): tap their name or their picture.
///
/// [userId] must be the account id from the server, never a username. Does nothing
/// when it is empty, so a missing id can't open the wrong person.
Future<void> openUserProfile(
  BuildContext context, {
  required String userId,
  String name = '',
  String username = '',
  String avatarUrl = '',
  bool isVerified = false,
}) async {
  final id = userId.trim();
  if (id.isEmpty) return;
  final shown = username.isNotEmpty ? username : (name.isNotEmpty ? name : 'Tivoo user');
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ProfileScreen(
        streamer: LiveStreamCardModel(
          id: id,
          userId: id,
          streamerName: shown,
          streamerBio: '',
          streamerAvatarUrl: avatarUrl.isNotEmpty ? avatarUrl : null,
          viewersCount: '0',
          diamondsCount: '0',
          isVerified: isVerified,
        ),
      ),
    ),
  );
}
