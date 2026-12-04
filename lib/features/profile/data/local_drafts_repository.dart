import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Locally saved video draft stored on this phone via [SharedPreferences].
class LocalDraft {
  final String id;
  final String videoPath;
  final String? thumbnailPath;
  final String caption;
  final String duration;
  final DateTime createdAt;

  const LocalDraft({
    required this.id,
    required this.videoPath,
    this.thumbnailPath,
    required this.caption,
    required this.duration,
    required this.createdAt,
  });

  factory LocalDraft.fromJson(Map<String, dynamic> json) {
    return LocalDraft(
      id: json['id']?.toString() ?? '',
      videoPath: json['videoPath']?.toString() ?? '',
      thumbnailPath: json['thumbnailPath']?.toString(),
      caption: json['caption']?.toString() ?? '',
      duration: json['duration']?.toString() ?? '0:00',
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'videoPath': videoPath,
    if (thumbnailPath != null) 'thumbnailPath': thumbnailPath,
    'caption': caption,
    'duration': duration,
    'createdAt': createdAt.toIso8601String(),
  };

  String get formattedDate {
    final diff = DateTime.now().difference(createdAt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return 'Today';
    if (diff.inDays == 1) return 'Yesterday';
    return '${diff.inDays}d ago';
  }
}

/// Manages drafts saved locally on this phone.
class LocalDraftsRepository {
  LocalDraftsRepository._();

  static const String _storageKey = 'tivoo_local_drafts_v1';

  static Future<List<LocalDraft>> loadDrafts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];

      final valid = <LocalDraft>[];
      var pruned = false;
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        final draft = LocalDraft.fromJson(item);
        if (draft.id.isEmpty || draft.videoPath.isEmpty) {
          pruned = true;
          continue;
        }
        if (!kIsWeb && !File(draft.videoPath).existsSync()) {
          pruned = true;
          continue;
        }
        valid.add(draft);
      }

      if (pruned) {
        await _persist(prefs, valid);
      }
      return valid;
    } catch (_) {
      return const [];
    }
  }

  static Future<List<LocalDraft>> saveDraft({
    required File videoFile,
    File? thumbnailFile,
    String caption = '',
    Duration? duration,
  }) async {
    final drafts = await loadDrafts();
    final mins = duration?.inMinutes ?? 0;
    final secs = (duration?.inSeconds ?? 0) % 60;
    final durLabel =
        '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';

    final draft = LocalDraft(
      id: 'draft_${DateTime.now().millisecondsSinceEpoch}',
      videoPath: videoFile.path,
      thumbnailPath: thumbnailFile?.path,
      caption: caption.trim(),
      duration: durLabel,
      createdAt: DateTime.now(),
    );

    final updated = [draft, ...drafts];
    final prefs = await SharedPreferences.getInstance();
    await _persist(prefs, updated);
    return updated;
  }

  static Future<List<LocalDraft>> deleteDraft(String id) async {
    final drafts = await loadDrafts();
    final updated = drafts.where((d) => d.id != id).toList();
    final prefs = await SharedPreferences.getInstance();
    await _persist(prefs, updated);
    return updated;
  }

  static Future<void> _persist(
    SharedPreferences prefs,
    List<LocalDraft> drafts,
  ) async {
    await prefs.setString(
      _storageKey,
      jsonEncode(drafts.map((d) => d.toJson()).toList()),
    );
  }
}
