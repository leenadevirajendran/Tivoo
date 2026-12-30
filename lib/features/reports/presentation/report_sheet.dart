import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../profile/presentation/controllers/follow_controller.dart';
import '../data/report_api.dart';

/// Instagram-style report: pick a reason, add details if you want, send. Afterwards it
/// offers to block the person. Reports go to the admin panel for review.
class ReportSheet extends ConsumerStatefulWidget {
  const ReportSheet({
    super.key,
    required this.targetType,
    required this.targetId,
    required this.title,
    this.userId,
    this.username,
    this.sent,
  });

  /// Set to true once the report is sent (read by [show]).
  final ValueNotifier<bool>? sent;
  final String targetType;
  final String targetId;

  /// e.g. "Report reel", "Report @anna".
  final String title;

  /// The person behind the content, for "Block @username" after sending.
  final String? userId;
  final String? username;

  /// Returns true when a report was sent.
  static Future<bool> show(
    BuildContext context, {
    required String targetType,
    required String targetId,
    required String title,
    String? userId,
    String? username,
  }) async {
    final sent = ValueNotifier(false);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ReportSheet(
        targetType: targetType,
        targetId: targetId,
        title: title,
        userId: userId,
        username: username,
        sent: sent,
      ),
    );
    final result = sent.value;
    sent.dispose();
    return result;
  }

  @override
  ConsumerState<ReportSheet> createState() => _ReportSheetState();
}

enum _Step { reason, details, done }

class _ReportSheetState extends ConsumerState<ReportSheet> {
  _Step _step = _Step.reason;
  (String, String)? _reason;
  final _details = TextEditingController();
  bool _sending = false;
  String? _error;
  bool _blocked = false;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await submitReport(
      context,
      targetType: widget.targetType,
      targetId: widget.targetId,
      reason: _reason!.$1,
      details: _details.text,
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      _error = error;
      if (error == null) _step = _Step.done;
    });
    if (error == null) widget.sent?.value = true;
  }

  Future<void> _block() async {
    final ok = await ref.read(followControllerProvider.notifier).blockUser(widget.userId!);
    if (mounted && ok) setState(() => _blocked = true);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 0, 10, 10 + bottom),
      child: Material(
        color: const Color(0xFF16161C),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
            child: AnimatedSize(
              duration: const Duration(milliseconds: 180),
              child: switch (_step) {
                _Step.reason => _reasonStep(),
                _Step.details => _detailsStep(),
                _Step.done => _doneStep(),
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(String title, {String? subtitle, VoidCallback? onBack}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
      child: Column(
        children: [
          Container(
            width: 38,
            height: 4,
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
          ),
          Row(
            children: [
              SizedBox(
                width: 40,
                child: onBack == null
                    ? null
                    : IconButton(
                        tooltip: 'Back',
                        icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white70, size: 18),
                        onPressed: onBack,
                      ),
              ),
              Expanded(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 40),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white60, fontSize: 13, height: 1.35),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _reasonStep() {
    return Column(
      key: const ValueKey('reason'),
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(
          widget.title,
          subtitle: 'Why are you reporting this? The person won\'t know who reported them.',
        ),
        const Divider(color: Colors.white12, height: 1),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 6),
            children: [
              for (final reason in reportReasons)
                ListTile(
                  key: Key('report_reason_${reason.$1}'),
                  title: Text(reason.$2, style: const TextStyle(color: Colors.white, fontSize: 15)),
                  trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white38),
                  onTap: () => setState(() {
                    _reason = reason;
                    _step = _Step.details;
                  }),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _detailsStep() {
    return SingleChildScrollView(
      key: const ValueKey('details'),
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(_reason!.$2, onBack: _sending ? null : () => setState(() => _step = _Step.reason)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('report_details'),
                  controller: _details,
                  maxLength: 1000,
                  maxLines: 4,
                  minLines: 3,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: 'Add details (optional)',
                    hintStyle: const TextStyle(color: Colors.white38),
                    counterStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(_error!, style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 13)),
                  ),
                const Text(
                  'If someone is in immediate danger, contact local emergency services.',
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  key: const Key('report_submit'),
                  onPressed: _sending ? null : _send,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primaryYellow,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: _sending
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                      : const Text('Submit report', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _doneStep() {
    final canBlock = widget.userId != null && widget.userId!.isNotEmpty;
    final name = (widget.username ?? '').replaceFirst('@', '');
    return Padding(
      key: const ValueKey('done'),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.check_circle_rounded, color: Color(0xFF2FD67B), size: 52),
          const SizedBox(height: 10),
          const Text(
            'Thanks for letting us know',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          const Text(
            'Our team will review it. Your report is anonymous.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white60, fontSize: 13),
          ),
          const SizedBox(height: 18),
          if (canBlock)
            OutlinedButton.icon(
              key: const Key('report_block'),
              onPressed: _blocked ? null : _block,
              icon: Icon(_blocked ? Icons.check_rounded : Icons.block_rounded, size: 18),
              label: Text(_blocked ? 'Blocked' : (name.isEmpty ? 'Block this person' : 'Block @$name')),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFF6B6B),
                side: const BorderSide(color: Color(0x55FF6B6B)),
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          const SizedBox(height: 8),
          TextButton(
            key: const Key('report_done'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
