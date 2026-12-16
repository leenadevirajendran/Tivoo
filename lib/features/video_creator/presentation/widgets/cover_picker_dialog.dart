import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/theme/luxe_theme.dart';
import '../../../explore/data/video_processor.dart';

/// Instagram-style Reel Cover picker supporting BOTH scrubbing frames from the video
/// itself AND selecting a custom cover photo from the device gallery.
class CoverPickerDialog extends StatefulWidget {
  final File? videoFile;
  final String? videoPath;
  final File? currentCover;
  final Uint8List? currentCoverBytes;
  final String? currentCoverPath;
  final Duration videoDuration;
  final void Function(File file, Uint8List? bytes, String? path) onCoverSelected;

  /// Optional frame loader override for widget tests.
  final Future<Uint8List?> Function(String path, int positionMs)? frameLoader;

  const CoverPickerDialog({
    super.key,
    this.videoFile,
    this.videoPath,
    this.currentCover,
    this.currentCoverBytes,
    this.currentCoverPath,
    required this.videoDuration,
    required this.onCoverSelected,
    this.frameLoader,
  });

  static Future<void> show(
    BuildContext context, {
    File? videoFile,
    String? videoPath,
    File? currentCover,
    Uint8List? currentCoverBytes,
    String? currentCoverPath,
    required Duration videoDuration,
    required void Function(File file, Uint8List? bytes, String? path) onCoverSelected,
    Future<Uint8List?> Function(String path, int positionMs)? frameLoader,
  }) {
    return showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CoverPickerDialog(
        videoFile: videoFile,
        videoPath: videoPath,
        currentCover: currentCover,
        currentCoverBytes: currentCoverBytes,
        currentCoverPath: currentCoverPath,
        videoDuration: videoDuration,
        onCoverSelected: onCoverSelected,
        frameLoader: frameLoader,
      ),
    );
  }

  @override
  State<CoverPickerDialog> createState() => _CoverPickerDialogState();
}

class _CoverPickerDialogState extends State<CoverPickerDialog> {
  static const int _filmstripCount = 5;

  File? _selectedFile;
  Uint8List? _selectedBytes;
  String? _selectedPath;

  bool _loadingFrames = false;
  bool _extractingScrub = false;
  bool _saving = false;
  bool _pickedFromGallery = false;
  int _durationMs = 0;
  double _sliderMs = 0;
  Timer? _scrubDebounce;
  final List<_FilmFrame> _frames = [];

  String? get _resolvedVideoPath {
    final p = widget.videoPath?.trim();
    if (p != null && p.isNotEmpty) return p;
    final fp = widget.videoFile?.path.trim();
    if (fp != null && fp.isNotEmpty) return fp;
    return null;
  }

  @override
  void initState() {
    super.initState();
    _selectedFile = widget.currentCover;
    _selectedBytes = widget.currentCoverBytes;
    _selectedPath = widget.currentCoverPath;
    _loadVideoFrames();
  }

  @override
  void dispose() {
    _scrubDebounce?.cancel();
    super.dispose();
  }

  Future<Uint8List?> _extractFrame(String path, int positionMs, {int quality = 55}) {
    if (widget.frameLoader != null) {
      return widget.frameLoader!(path, positionMs);
    }
    return VideoProcessor.frameBytes(path, quality: quality, positionMs: positionMs);
  }

  Future<void> _loadVideoFrames() async {
    final vPath = _resolvedVideoPath;
    if (vPath == null || kIsWeb) return;

    setState(() => _loadingFrames = true);
    int totalMs = widget.videoDuration.inMilliseconds;
    if (totalMs <= 0 && widget.frameLoader == null) {
      final detected = await VideoProcessor.duration(vPath);
      totalMs = detected?.inMilliseconds ?? 10000;
    }
    if (totalMs <= 0) totalMs = 10000;

    if (!mounted) return;
    setState(() => _durationMs = totalMs);

    final loaded = <_FilmFrame>[];
    for (int i = 0; i < _filmstripCount; i++) {
      if (!mounted) return;
      final ratio = _filmstripCount == 1 ? 0.0 : i / (_filmstripCount - 1);
      final posMs = (totalMs * ratio * 0.92).round();
      final bytes = await _extractFrame(vPath, posMs, quality: 45);
      if (!mounted) return;
      if (bytes != null && bytes.isNotEmpty) {
        loaded.add(_FilmFrame(positionMs: posMs, bytes: bytes));
        setState(() {
          _frames
            ..clear()
            ..addAll(loaded);
          // Default to frame 0 if no cover preview existed yet.
          if (_selectedBytes == null && _selectedFile == null && _selectedPath == null) {
            _selectedBytes = bytes;
            _sliderMs = posMs.toDouble();
          }
        });
      }
    }

    if (mounted) setState(() => _loadingFrames = false);
  }

  void _selectFilmFrame(_FilmFrame frame) {
    setState(() {
      _pickedFromGallery = false;
      _sliderMs = frame.positionMs.toDouble();
      _selectedBytes = frame.bytes;
      _selectedFile = null;
      _selectedPath = null;
    });
  }

  void _onScrubChanged(double ms) {
    setState(() {
      _pickedFromGallery = false;
      _sliderMs = ms;
    });

    // Show nearest filmstrip frame immediately while debouncing high-res extraction
    if (_frames.isNotEmpty) {
      _FilmFrame nearest = _frames.first;
      int bestDist = (nearest.positionMs - ms.round()).abs();
      for (final f in _frames.skip(1)) {
        final d = (f.positionMs - ms.round()).abs();
        if (d < bestDist) {
          bestDist = d;
          nearest = f;
        }
      }
      setState(() => _selectedBytes = nearest.bytes);
    }

    _scrubDebounce?.cancel();
    _scrubDebounce = Timer(const Duration(milliseconds: 260), () async {
      final vPath = _resolvedVideoPath;
      if (vPath == null || !mounted || kIsWeb || _extractingScrub) return;
      _extractingScrub = true;
      try {
        final hiRes = await _extractFrame(vPath, ms.round(), quality: 80);
        if (mounted && hiRes != null && hiRes.isNotEmpty && !_pickedFromGallery) {
          setState(() {
            _selectedBytes = hiRes;
            _selectedFile = null;
            _selectedPath = null;
          });
        }
      } finally {
        _extractingScrub = false;
      }
    });
  }

  Future<void> _pickFromGallery() async {
    try {
      final img = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
      );
      if (img == null) return;
      final bytes = await img.readAsBytes();
      final path = img.path;
      final f = File(path);
      if (!mounted) return;
      setState(() {
        _pickedFromGallery = true;
        _selectedFile = f;
        _selectedBytes = bytes;
        _selectedPath = path;
      });
    } catch (e) {
      debugPrint('Error picking cover from gallery: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open gallery')),
        );
      }
    }
  }

  Future<void> _saveCover() async {
    if (_saving) return;
    setState(() => _saving = true);

    try {
      File? outFile = _selectedFile;
      Uint8List? outBytes = _selectedBytes;
      String? outPath = _selectedPath;

      final vPath = _resolvedVideoPath;
      if (!_pickedFromGallery && outFile == null && vPath != null && !kIsWeb) {
        final posMs = _sliderMs.round();
        if (widget.frameLoader == null) {
          final extracted = await VideoProcessor.frameFile(
            vPath,
            quality: 88,
            positionMs: posMs,
          );
          if (extracted != null) {
            outFile = extracted;
            outPath = extracted.path;
            outBytes = await extracted.readAsBytes();
          }
        }
        if (outFile == null && outBytes != null && outBytes.isNotEmpty) {
          final tmp = File(
            '${Directory.systemTemp.path}/tivoo_cover_${DateTime.now().millisecondsSinceEpoch}.jpg',
          );
          tmp.writeAsBytesSync(outBytes);
          outFile = tmp;
          outPath = tmp.path;
        }
      }

      if (outFile == null && outPath != null && outPath.isNotEmpty) {
        outFile = File(outPath);
      }

      if (outFile != null) {
        widget.onCoverSelected(outFile, outBytes, outPath ?? outFile.path);
      }
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _defaultPlaceholder() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF2C1654), Color(0xFF131526)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.video_library_rounded, size: 36, color: Colors.white.withValues(alpha: 0.7)),
            const SizedBox(height: 8),
            Text(
              'Select Cover',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCoverPreview() {
    if (_selectedBytes != null) {
      return Image.memory(_selectedBytes!, fit: BoxFit.cover);
    }
    if (_selectedPath != null && _selectedPath!.isNotEmpty) {
      if (kIsWeb || _selectedPath!.startsWith('blob:') || _selectedPath!.startsWith('http')) {
        return Image.network(
          _selectedPath!,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _defaultPlaceholder(),
        );
      }
      return Image.file(
        File(_selectedPath!),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _defaultPlaceholder(),
      );
    }
    if (!kIsWeb && _selectedFile != null) {
      return Image.file(
        _selectedFile!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _defaultPlaceholder(),
      );
    }
    return _defaultPlaceholder();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final hasVideo = _resolvedVideoPath != null && !kIsWeb;
    final sliderMax = _durationMs > 0 ? _durationMs.toDouble() : 1000.0;

    return Container(
      constraints: BoxConstraints(maxHeight: mq.size.height * 0.86),
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + mq.padding.bottom),
      decoration: const BoxDecoration(
        color: Color(0xFF131526),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: Color(0x33FFC928), width: 1.2)),
        boxShadow: [
          BoxShadow(color: Colors.black87, blurRadius: 28, offset: Offset(0, -6)),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text('Cancel', style: TextStyle(color: Colors.white60, fontWeight: FontWeight.w600)),
                  ),
                  const Text(
                    'Edit Cover',
                    style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w800),
                  ),
                  TextButton(
                    onPressed: _saving ? null : _saveCover,
                    child: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: LuxeColors.gold),
                          )
                        : const Text('Done', style: TextStyle(color: LuxeColors.gold, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // 9:16 Live Cover Preview
              Container(
                width: 132,
                height: 210,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: LuxeColors.gold, width: 2),
                  boxShadow: [
                    BoxShadow(color: LuxeColors.gold.withValues(alpha: 0.28), blurRadius: 16, spreadRadius: 1),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: _buildCoverPreview(),
                ),
              ),
              const SizedBox(height: 18),

              // Instagram-style "Choose from Video" Filmstrip Scrubber
              if (hasVideo) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Choose a frame from video',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (_frames.isNotEmpty) ...[
                  SizedBox(
                    height: 62,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Row(
                        children: [
                          for (final frame in _frames)
                            Expanded(
                              child: GestureDetector(
                                onTap: () => _selectFilmFrame(frame),
                                child: Container(
                                  decoration: BoxDecoration(
                                    border: !_pickedFromGallery &&
                                            (_sliderMs.round() - frame.positionMs).abs() <
                                                (_durationMs / (_filmstripCount * 2)).round().clamp(150, 5000)
                                        ? Border.all(color: LuxeColors.gold, width: 2)
                                        : null,
                                  ),
                                  child: Image.memory(frame.bytes, fit: BoxFit.cover, height: 62),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: LuxeColors.gold,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                      overlayColor: LuxeColors.gold.withValues(alpha: 0.2),
                      trackHeight: 3,
                    ),
                    child: Slider(
                      min: 0,
                      max: sliderMax,
                      value: _sliderMs.clamp(0.0, sliderMax),
                      onChanged: _onScrubChanged,
                    ),
                  ),
                ] else if (_loadingFrames)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: LuxeColors.gold),
                        ),
                        SizedBox(width: 10),
                        Text('Loading video frames...', style: TextStyle(color: Colors.white60, fontSize: 12)),
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
              ],

              // Gallery upload option
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: _saving ? null : _pickFromGallery,
                  icon: const Icon(Icons.add_photo_alternate_rounded, color: LuxeColors.gold, size: 20),
                  label: const Text(
                    'Add from Gallery',
                    style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: LuxeColors.gold.withValues(alpha: 0.7), width: 1.3),
                    backgroundColor: LuxeColors.gold.withValues(alpha: 0.08),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Pick any frame from your reel or upload an image from your gallery',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11.5),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilmFrame {
  final int positionMs;
  final Uint8List bytes;

  const _FilmFrame({required this.positionMs, required this.bytes});
}
