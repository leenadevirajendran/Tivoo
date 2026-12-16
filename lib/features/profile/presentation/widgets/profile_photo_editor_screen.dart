import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/theme/app_colors.dart';

/// Instagram-style dark & gold profile photo editor supporting pinch/slider zoom
/// (resize), drag positioning, 90-degree rotation, fine straighten tilt,
/// horizontal flip, Fit/Fill framing, and Reset before upload.
class ProfilePhotoEditorScreen extends StatefulWidget {
  final File imageFile;

  const ProfilePhotoEditorScreen({
    super.key,
    required this.imageFile,
  });

  static Future<File?> open(
    BuildContext context, {
    required File imageFile,
  }) {
    return Navigator.of(context).push<File>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ProfilePhotoEditorScreen(imageFile: imageFile),
      ),
    );
  }

  @override
  State<ProfilePhotoEditorScreen> createState() =>
      _ProfilePhotoEditorScreenState();
}

enum _EditorSliderMode { zoom, straighten }

class _ProfilePhotoEditorScreenState extends State<ProfilePhotoEditorScreen> {
  final GlobalKey _cropKey = GlobalKey();

  double _imgWidth = 1;
  double _imgHeight = 1;
  bool _imageLoaded = false;
  bool _loadFailed = false;
  bool _exporting = false;
  bool _isInteracting = false;

  // Transform state
  double _zoom = 1.0;
  double _gestureStartZoom = 1.0;
  Offset _offset = Offset.zero;
  Offset _gestureStartOffset = Offset.zero;
  Offset _gestureStartFocal = Offset.zero;
  int _quarterTurns = 0; // multiples of 90 deg
  double _straightenDeg = 0.0; // -45 .. +45 deg fine tilt
  bool _flipX = false;
  bool _fillCircle = true; // true = Fill crop circle, false = Fit whole image
  _EditorSliderMode _sliderMode = _EditorSliderMode.zoom;

  @override
  void initState() {
    super.initState();
    _loadImageMetadata();
  }

  Future<void> _loadImageMetadata() async {
    try {
      final bytes = await widget.imageFile.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final decoded = frame.image;
      if (!mounted) {
        decoded.dispose();
        codec.dispose();
        return;
      }
      setState(() {
        _imgWidth = decoded.width.toDouble().clamp(1, 20000);
        _imgHeight = decoded.height.toDouble().clamp(1, 20000);
        _imageLoaded = true;
      });
      decoded.dispose();
      codec.dispose();
    } catch (_) {
      if (mounted) {
        setState(() => _loadFailed = true);
      }
    }
  }

  double get _totalAngleRad =>
      (_quarterTurns * 90.0 + _straightenDeg) * (math.pi / 180.0);

  double _computeBaseScale(double cropSize) {
    final isOdd = _quarterTurns.abs() % 2 == 1;
    final effW = isOdd ? _imgHeight : _imgWidth;
    final effH = isOdd ? _imgWidth : _imgHeight;
    if (_fillCircle) {
      return math.max(cropSize / effW, cropSize / effH);
    }
    return math.min(cropSize / effW, cropSize / effH);
  }

  Offset _clampOffset(Offset raw, double cropSize) {
    final baseScale = _computeBaseScale(cropSize);
    final isOdd = _quarterTurns.abs() % 2 == 1;
    final effW = (isOdd ? _imgHeight : _imgWidth) * baseScale * _zoom;
    final effH = (isOdd ? _imgWidth : _imgHeight) * baseScale * _zoom;

    final maxDx = _fillCircle
        ? math.max(0.0, (effW - cropSize) / 2 + cropSize * 0.12)
        : cropSize * 0.45;
    final maxDy = _fillCircle
        ? math.max(0.0, (effH - cropSize) / 2 + cropSize * 0.12)
        : cropSize * 0.45;

    return Offset(
      raw.dx.clamp(-maxDx, maxDx),
      raw.dy.clamp(-maxDy, maxDy),
    );
  }

  void _rotate90({required bool clockwise}) {
    setState(() {
      _quarterTurns = (_quarterTurns + (clockwise ? 1 : -1)) % 4;
      _offset = Offset.zero;
    });
  }

  void _toggleFlip() {
    setState(() {
      _flipX = !_flipX;
      _offset = Offset(-_offset.dx, _offset.dy);
    });
  }

  void _toggleFillFit() {
    setState(() {
      _fillCircle = !_fillCircle;
      _zoom = 1.0;
      _offset = Offset.zero;
    });
  }

  void _resetAll() {
    setState(() {
      _zoom = 1.0;
      _offset = Offset.zero;
      _quarterTurns = 0;
      _straightenDeg = 0.0;
      _flipX = false;
      _fillCircle = true;
    });
  }

  Future<void> _exportAndPop(double cropSize) async {
    if (_exporting || !_imageLoaded) return;
    setState(() => _exporting = true);

    try {
      final renderObj = _cropKey.currentContext?.findRenderObject();
      if (renderObj is! RenderRepaintBoundary) {
        throw StateError('Crop surface not ready.');
      }
      final pixelRatio = (900.0 / cropSize).clamp(2.0, 4.0);
      final ui.Image image = await renderObj.toImage(pixelRatio: pixelRatio);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();

      if (byteData == null) {
        throw StateError('Failed to encode cropped image.');
      }

      final outFile = File(
        '${Directory.systemTemp.path}/tivoo_avatar_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await outFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

      if (!mounted) return;
      Navigator.of(context).pop(outFile);
    } catch (_) {
      if (!mounted) return;
      setState(() => _exporting = false);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text('Could not crop photo. Please try again.'),
            backgroundColor: Color(0xFFFF453A),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF070614),
      appBar: AppBar(
        backgroundColor: const Color(0xFF070614),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Colors.white),
          onPressed: _exporting ? null : () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Edit Profile Photo',
          style: TextStyle(
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: true,
        actions: [
          LayoutBuilder(
            builder: (context, _) {
              return TextButton(
                onPressed: (!_imageLoaded || _exporting)
                    ? null
                    : () {
                        final size = MediaQuery.sizeOf(context);
                        final cropSize = math
                            .min(size.width - 32, size.height * 0.48)
                            .clamp(220.0, 380.0);
                        _exportAndPop(cropSize);
                      },
                child: _exporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primaryYellow,
                        ),
                      )
                    : const Text(
                        'Done',
                        style: TextStyle(
                          color: AppColors.primaryYellow,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              );
            },
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: _loadFailed
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white54,
                      size: 48,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Could not load selected image.',
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryYellow,
                        foregroundColor: Colors.black,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Go Back'),
                    ),
                  ],
                ),
              )
            : !_imageLoaded
                ? const Center(
                    child: CircularProgressIndicator(
                      color: AppColors.primaryYellow,
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final cropSize = math
                          .min(
                            constraints.maxWidth - 32,
                            constraints.maxHeight * 0.56,
                          )
                          .clamp(220.0, 380.0);
                      final baseScale = _computeBaseScale(cropSize);
                      final renderW = _imgWidth * baseScale;
                      final renderH = _imgHeight * baseScale;

                      return Column(
                        children: [
                          const SizedBox(height: 8),
                          Text(
                            'Pinch to resize, drag to position',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.55),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const Spacer(),

                          // Crop Viewport
                          GestureDetector(
                            onScaleStart: (details) {
                              setState(() {
                                _isInteracting = true;
                                _gestureStartZoom = _zoom;
                                _gestureStartOffset = _offset;
                                _gestureStartFocal = details.focalPoint;
                              });
                            },
                            onScaleUpdate: (details) {
                              final nextZoom =
                                  (_gestureStartZoom * details.scale)
                                      .clamp(1.0, 4.5);
                              final delta =
                                  details.focalPoint - _gestureStartFocal;
                              setState(() {
                                _zoom = nextZoom;
                                _offset = _clampOffset(
                                  _gestureStartOffset + delta,
                                  cropSize,
                                );
                              });
                            },
                            onScaleEnd: (_) {
                              setState(() => _isInteracting = false);
                            },
                            child: SizedBox(
                              width: cropSize,
                              height: cropSize,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  // Pure image layer captured on export
                                  RepaintBoundary(
                                    key: _cropKey,
                                    child: Container(
                                      width: cropSize,
                                      height: cropSize,
                                      color: const Color(0xFF0E0C22),
                                      child: ClipRect(
                                        child: OverflowBox(
                                          minWidth: 0,
                                          minHeight: 0,
                                          maxWidth: double.infinity,
                                          maxHeight: double.infinity,
                                          child: Transform.translate(
                                            offset: _offset,
                                            child: Transform.scale(
                                              scale: _zoom,
                                              child: Transform.rotate(
                                                angle: _totalAngleRad,
                                                child: Transform.flip(
                                                  flipX: _flipX,
                                                  child: SizedBox(
                                                    width: renderW,
                                                    height: renderH,
                                                    child: Image.file(
                                                      widget.imageFile,
                                                      fit: BoxFit.fill,
                                                      filterQuality:
                                                          FilterQuality.high,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),

                                  // Circular Instagram-style crop overlay + 3x3 guide
                                  IgnorePointer(
                                    child: CustomPaint(
                                      size: Size(cropSize, cropSize),
                                      painter: _CircleCropOverlayPainter(
                                        showGrid: _isInteracting,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          const Spacer(),

                          // Slider Mode Switch (Zoom / Straighten)
                          Container(
                            margin: const EdgeInsets.symmetric(horizontal: 20),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF131032),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    _ModePill(
                                      label:
                                          'Resize (${_zoom.toStringAsFixed(1)}x)',
                                      selected:
                                          _sliderMode == _EditorSliderMode.zoom,
                                      onTap: () => setState(
                                        () => _sliderMode =
                                            _EditorSliderMode.zoom,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _ModePill(
                                      label:
                                          'Tilt (${_straightenDeg.round()}°)',
                                      selected: _sliderMode ==
                                          _EditorSliderMode.straighten,
                                      onTap: () => setState(
                                        () => _sliderMode =
                                            _EditorSliderMode.straighten,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                if (_sliderMode == _EditorSliderMode.zoom)
                                  Row(
                                    children: [
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(
                                          Icons.remove_circle_outline_rounded,
                                          color: Colors.white70,
                                          size: 20,
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _zoom =
                                                (_zoom - 0.2).clamp(1.0, 4.5);
                                            _offset = _clampOffset(
                                              _offset,
                                              cropSize,
                                            );
                                          });
                                        },
                                      ),
                                      Expanded(
                                        child: SliderTheme(
                                          data: SliderTheme.of(context).copyWith(
                                            activeTrackColor:
                                                AppColors.primaryYellow,
                                            inactiveTrackColor: Colors.white12,
                                            thumbColor: AppColors.primaryYellow,
                                            overlayColor: AppColors.primaryYellow
                                                .withValues(alpha: 0.2),
                                          ),
                                          child: Slider(
                                            value: _zoom,
                                            min: 1.0,
                                            max: 4.5,
                                            onChangeStart: (_) => setState(
                                              () => _isInteracting = true,
                                            ),
                                            onChanged: (v) {
                                              setState(() {
                                                _zoom = v;
                                                _offset = _clampOffset(
                                                  _offset,
                                                  cropSize,
                                                );
                                              });
                                            },
                                            onChangeEnd: (_) => setState(
                                              () => _isInteracting = false,
                                            ),
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(
                                          Icons.add_circle_outline_rounded,
                                          color: Colors.white70,
                                          size: 20,
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _zoom =
                                                (_zoom + 0.2).clamp(1.0, 4.5);
                                            _offset = _clampOffset(
                                              _offset,
                                              cropSize,
                                            );
                                          });
                                        },
                                      ),
                                    ],
                                  )
                                else
                                  Row(
                                    children: [
                                      const Text(
                                        '-45°',
                                        style: TextStyle(
                                          color: Colors.white54,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Expanded(
                                        child: SliderTheme(
                                          data: SliderTheme.of(context).copyWith(
                                            activeTrackColor:
                                                AppColors.primaryYellow,
                                            inactiveTrackColor: Colors.white12,
                                            thumbColor: AppColors.primaryYellow,
                                            overlayColor: AppColors.primaryYellow
                                                .withValues(alpha: 0.2),
                                          ),
                                          child: Slider(
                                            value: _straightenDeg,
                                            min: -45.0,
                                            max: 45.0,
                                            onChangeStart: (_) => setState(
                                              () => _isInteracting = true,
                                            ),
                                            onChanged: (v) {
                                              setState(
                                                () => _straightenDeg = v,
                                              );
                                            },
                                            onChangeEnd: (_) => setState(
                                              () => _isInteracting = false,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const Text(
                                        '+45°',
                                        style: TextStyle(
                                          color: Colors.white54,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceAround,
                                  children: [
                                    _ToolButton(
                                      icon: Icons.rotate_left_rounded,
                                      label: 'Left 90°',
                                      onTap: () =>
                                          _rotate90(clockwise: false),
                                    ),
                                    _ToolButton(
                                      icon: Icons.rotate_right_rounded,
                                      label: 'Right 90°',
                                      onTap: () => _rotate90(clockwise: true),
                                    ),
                                    _ToolButton(
                                      icon: Icons.flip_rounded,
                                      label: 'Flip',
                                      isActive: _flipX,
                                      onTap: _toggleFlip,
                                    ),
                                    _ToolButton(
                                      icon: _fillCircle
                                          ? Icons.fit_screen_rounded
                                          : Icons.crop_free_rounded,
                                      label: _fillCircle ? 'Fit' : 'Fill',
                                      isActive: !_fillCircle,
                                      onTap: _toggleFillFit,
                                    ),
                                    _ToolButton(
                                      icon: Icons.restart_alt_rounded,
                                      label: 'Reset',
                                      onTap: _resetAll,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                      );
                    },
                  ),
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primaryYellow.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.primaryYellow : Colors.white12,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? AppColors.primaryYellow : Colors.white70,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isActive;

  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = isActive ? AppColors.primaryYellow : Colors.white;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isActive
                    ? AppColors.primaryYellow.withValues(alpha: 0.16)
                    : Colors.white.withValues(alpha: 0.06),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 19),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: color.withValues(alpha: 0.85),
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CircleCropOverlayPainter extends CustomPainter {
  final bool showGrid;

  const _CircleCropOverlayPainter({required this.showGrid});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;

    final scrimPath = Path()
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: center, radius: radius))
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(
      scrimPath,
      Paint()..color = Colors.black.withValues(alpha: 0.68),
    );

    if (showGrid) {
      canvas.save();
      canvas.clipPath(
        Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
      );
      final gridPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..strokeWidth = 0.8;
      final thirdW = size.width / 3;
      final thirdH = size.height / 3;
      for (var i = 1; i <= 2; i++) {
        canvas.drawLine(
          Offset(thirdW * i, 0),
          Offset(thirdW * i, size.height),
          gridPaint,
        );
        canvas.drawLine(
          Offset(0, thirdH * i),
          Offset(size.width, thirdH * i),
          gridPaint,
        );
      }
      canvas.restore();
    }

    canvas.drawCircle(
      center,
      radius - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = AppColors.primaryYellow.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(covariant _CircleCropOverlayPainter oldDelegate) =>
      oldDelegate.showGrid != showGrid;
}
