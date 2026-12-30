import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/controllers/auth_controller.dart';

/// What can be reported. Matches `targetType` of POST /api/reports (backend reports module).
class ReportTarget {
  static const user = 'user';
  static const reel = 'reel';
  static const comment = 'comment';
  static const live = 'live';
  static const liveComment = 'live_comment';
  static const message = 'message';
  static const problem = 'problem';
}

/// Reasons for reporting a person or content (`reason` values the server accepts).
const reportReasons = <(String, String)>[
  ('spam', 'Spam'),
  ('nudity', 'Nudity or sexual content'),
  ('harassment', 'Bullying or harassment'),
  ('hate', 'Hate speech or symbols'),
  ('violence', 'Violence or threats'),
  ('self_harm', 'Suicide or self-harm'),
  ('scam', 'Scam or fraud'),
  ('underage', 'May be under 18'),
  ('false_info', 'False information'),
  ('ip', 'Copyright or trademark'),
  ('other', 'Something else'),
];

/// Sends a report. The server takes the reporter from the login token. Returns null on
/// success, or a message to show.
Future<String?> submitReport(
  BuildContext context, {
  required String targetType,
  String targetId = '',
  required String reason,
  String details = '',
}) async {
  final auth = ProviderScope.containerOf(context, listen: false).read(authControllerProvider.notifier);
  try {
    final res = await auth.sendAuthorized('POST', '/api/reports', body: {
      'targetType': targetType,
      'targetId': targetId,
      'reason': reason,
      'details': details.trim(),
    });
    if (res.statusCode == 200 || res.statusCode == 201) return null;
    try {
      final data = jsonDecode(res.body);
      if (data is Map && data['error'] is String) return data['error'] as String;
      if (data is Map && data['detail'] is String) return data['detail'] as String;
    } catch (_) {}
    return 'Could not send the report. Please try again.';
  } catch (_) {
    return 'Could not send the report. Please check your internet connection.';
  }
}
