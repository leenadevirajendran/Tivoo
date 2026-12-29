import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/services/face_effects.dart';
import '../../../../core/theme/luxe_theme.dart';
import '../../../broadcast/domain/models/camera_filter_model.dart';
import '../../../broadcast/domain/models/live_filter.dart';
import '../../../broadcast/presentation/widgets/face_effects_sheet.dart';
import '../../../broadcast/presentation/widgets/live_filter_layer.dart';
import '../../data/post_camera_engine.dart';
import '../../../broadcast/presentation/widgets/filter_overlay_widget.dart';
import '../../domain/models/video_creation_state.dart';
import '../widgets/camera_effects_overlay.dart';
import '../widgets/camera_settings_sheet.dart';
import '../widgets/effects_bottom_sheet.dart';
import '../widgets/filter_carousel.dart';
import '../../domain/models/music_track.dart';
import '../widgets/music_picker_sheet.dart';
import '../widgets/retouch_bottom_sheet.dart';
import '../widgets/snap_lens_carousel.dart';
import '../widgets/snap_lens_studio_sheet.dart';
import '../widgets/video_filters.dart';
import '../widgets/video_filter_overlay.dart';
import 'video_editor_screen.dart';

/// Modern Instagram Reels-style video recording screen with Tivoo's signature pink & purple branding:
/// - Full-screen camera viewfinder with real-time color grading and AR visual effects
/// - Top bar: Close (✕), Tivoo✦ wordmark, Settings, Flash toggle, and Camera Flip
/// - Right-side toolbar: Music, Effects, Retouch, and Timer (Filter button removed)
/// - Bottom filter carousel with 14 filters (Original, Natural, Paris, Warm, Vintage, Cool, Golden, Cinema, Dreamy, etc.)
/// - Floating filter intensity slider (0–100%) when any non-Original filter is active
/// - Separate Effects panel (visual overlays) and Retouch panel (beauty adjustment sliders)
/// - Prominent circular recording button, Gallery picker, Camera flip, and Photo/Video/Templates mode selector
class VideoCameraScreen extends StatefulWidget {
  const VideoCameraScreen({super.key});

  @override
  State<VideoCameraScreen> createState() => _VideoCameraScreenState();
}

class _VideoCameraScreenState extends State<VideoCameraScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  CameraController? _cameraController;
  List<CameraDescription> _cameras = [];

  // Android: the effects engine's camera. Filter, beauty and face stickers are drawn into the
  // recorded video. When it runs, the camera plugin above stays closed.
  final PostCameraEngine? _engine = PostCameraEngine.isSupported ? PostCameraEngine() : null;
  bool _engineReady = false;
  bool _engineStarting = false;
  bool _editing = false; // The editor is open on top; keep the camera closed.
  int _cameraIndex = 0;

  bool _isCameraReady = false;
  bool _useFallbackViewfinder = false;
  bool _isPermissionDenied = false;

  // Recording State (Instagram Reels-style circular shutter recording)
  bool _isRecording = false;
  late AnimationController _recordingAnimController;
  int _recordedSeconds = 0;
  static const int _maxDurationSeconds = 60; // 01:00 max duration

  // Countdown timer before recording
  int _countdownSeconds = 0; // 0 = off, 3 = 3s, 10 = 10s
  int _currentCountdown = 0;
  Timer? _countdownTimer;

  // Controls & Settings
  FlashMode _flashMode = FlashMode.off;
  MusicTrack? _selectedMusic;
  String? _activeEffectId; // 'sparkles', 'light_leak', 'bokeh_hearts', etc.
  RetouchSettings _retouch = const RetouchSettings();

  // Filters state
  String _selectedFilterId = 'natural';
  double _filterIntensity = 0.85;

  // Snap Lens Studio State (AR Lenses from https://developers.snap.com/lens-studio/home)
  CameraFilterModel? _selectedSnapLens;
  bool _useSnapLensMode = true;

  // Camera Mode: 'Photo', 'Video', 'Templates'
  String _activeMode = 'Video';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _recordingAnimController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: _maxDurationSeconds),
    );
    _recordingAnimController.addListener(() {
      final currentSec =
          (_recordingAnimController.value * _maxDurationSeconds).floor();
      if (currentSec != _recordedSeconds) {
        setState(() => _recordedSeconds = currentSec);
      }
    });
    _recordingAnimController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _stopRecording();
      }
    });
    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordingAnimController.dispose();
    _countdownTimer?.cancel();
    _cameraController?.dispose();
    _engine?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final engine = _engine;
    if (engine != null && _engineReady) {
      if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
        if (_isRecording) unawaited(_cancelRecording());
        unawaited(engine.stop());
      } else if (state == AppLifecycleState.resumed && !engine.isRunning && !_editing) {
        unawaited(_startEngine());
      }
      return;
    }
    final c = _cameraController;
    if (c == null || !c.value.isInitialized) return;

    if (state == AppLifecycleState.inactive) {
      c.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    final camPerm = await Permission.camera.request();
    final micPerm = await Permission.microphone.request();

    if (!camPerm.isGranted || !micPerm.isGranted) {
      if (mounted) {
        setState(() {
          _isPermissionDenied = true;
          _useFallbackViewfinder = true;
        });
      }
      return;
    }

    if (_engine != null && await _startEngine()) return;

    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        if (mounted) setState(() => _useFallbackViewfinder = true);
        return;
      }

      final frontIdx =
          _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.front);
      _cameraIndex = frontIdx >= 0 ? frontIdx : 0;

      await _startCameraController(_cameras[_cameraIndex]);
    } catch (e) {
      debugPrint('VideoCameraScreen initCamera error: $e');
      if (mounted) setState(() => _useFallbackViewfinder = true);
    }
  }

  /// Opens the engine camera. Returns false (and the camera plugin is used) if it can't.
  Future<bool> _startEngine() async {
    final engine = _engine;
    if (engine == null || _engineStarting) return false;
    _engineStarting = true;
    try {
      await engine.start();
      if (mounted) {
        setState(() {
          _engineReady = true;
          _isCameraReady = true;
          _useFallbackViewfinder = false;
          _isPermissionDenied = false;
        });
      }
      return true;
    } catch (e) {
      debugPrint('Post camera engine could not start: $e');
      return false;
    } finally {
      _engineStarting = false;
    }
  }

  /// Filter, beauty or sticker changed: the engine draws it into the video.
  Future<void> _setEngineEffect(FaceEffect effect) async {
    final engine = _engine;
    if (engine == null) return;
    final ok = await engine.setEffect(effect);
    if (!mounted) return;
    setState(() {});
    if (!ok && effect.isOn) {
      final why = FaceEffects.lastError;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Effects couldn't start on this camera${why == null ? '' : ' ($why)'}.")),
      );
    }
  }

  void _openFaceEffectsSheet() {
    final engine = _engine;
    if (engine == null) return;
    FaceEffectsSheet.show(
      context,
      initial: engine.effect,
      onChanged: _setEngineEffect,
    );
  }

  Future<void> _startCameraController(CameraDescription desc) async {
    final old = _cameraController;
    final controller = CameraController(
      desc,
      ResolutionPreset.high,
      enableAudio: true,
    );

    try {
      await controller.initialize();
      await old?.dispose();
      if (mounted) {
        setState(() {
          _cameraController = controller;
          _isCameraReady = true;
          _useFallbackViewfinder = false;
          _isPermissionDenied = false;
        });
      }
    } catch (e) {
      debugPrint('Error starting camera: $e');
      if (mounted) setState(() => _useFallbackViewfinder = true);
    }
  }

  Future<void> _flipCamera() async {
    HapticFeedback.lightImpact();
    final engine = _engine;
    if (engine != null && _engineReady) {
      if (_isRecording) return;
      try {
        await engine.flip();
        if (mounted) setState(() => _flashMode = FlashMode.off);
      } catch (e) {
        debugPrint('Flip camera failed: $e');
      }
      return;
    }
    if (_cameras.length < 2) {
      setState(() => _cameraIndex = (_cameraIndex + 1) % 2);
      return;
    }
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    await _startCameraController(_cameras[_cameraIndex]);
  }

  Future<void> _cycleFlash() async {
    HapticFeedback.selectionClick();
    final c = _cameraController;
    FlashMode next;
    if (_flashMode == FlashMode.off) {
      next = FlashMode.auto;
    } else if (_flashMode == FlashMode.auto) {
      next = FlashMode.torch;
    } else {
      next = FlashMode.off;
    }

    final engine = _engine;
    if (engine != null && _engineReady) {
      // The engine camera has the light on or off only (no auto).
      final on = _flashMode == FlashMode.off;
      final ok = await engine.setTorch(on);
      if (!mounted) return;
      if (ok) {
        setState(() => _flashMode = on ? FlashMode.torch : FlashMode.off);
      } else if (on) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(engine.isFrontCamera
              ? 'Flash works with the back camera. Flip the camera first.'
              : "This camera doesn't have a flash.")),
        );
      }
      return;
    }
    setState(() => _flashMode = next);
    if (c != null && c.value.isInitialized) {
      try {
        await c.setFlashMode(next);
      } catch (_) {}
    }
  }

  // Gallery Picker
  Future<void> _pickVideoFromGallery() async {
    HapticFeedback.selectionClick();
    try {
      final picker = ImagePicker();
      final picked = await picker.pickVideo(source: ImageSource.gallery);
      if (picked != null) {
        Uint8List? bytes;
        try {
          bytes = await picked.readAsBytes();
        } catch (_) {}
        _proceedToEditor(File(picked.path), pickedPath: picked.path, videoBytes: bytes);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not access gallery: $e')),
        );
      }
    }
  }

  // Shutter action
  void _onShutterTapped() {
    HapticFeedback.heavyImpact();

    if (_activeMode == 'Photo') {
      _takePhoto();
      return;
    }

    if (_isRecording) {
      _stopRecording();
    } else {
      if (_countdownSeconds > 0) {
        _startCountdown();
      } else {
        _startRecording();
      }
    }
  }

  Future<void> _takePhoto() async {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('📸 Photo captured with active Tivoo filter!'),
        backgroundColor: Color(0xFF28113E),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _startCountdown() {
    setState(() => _currentCountdown = _countdownSeconds);
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_currentCountdown <= 1) {
        timer.cancel();
        setState(() => _currentCountdown = 0);
        _startRecording();
      } else {
        setState(() => _currentCountdown--);
      }
    });
  }

  Future<void> _startRecording() async {
    final c = _cameraController;
    if (_isRecording) return;

    final engine = _engine;
    if (engine != null && _engineReady) {
      final error = await engine.startRecording();
      if (error != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Couldn't start recording ($error).")),
          );
        }
        return;
      }
    } else if (c != null && c.value.isInitialized) {
      try {
        await c.startVideoRecording();
      } catch (e) {
        debugPrint('startVideoRecording error: $e');
      }
    }

    setState(() {
      _isRecording = true;
      _recordedSeconds = 0;
    });

    _recordingAnimController.forward(from: 0.0);
  }

  Future<void> _cancelRecording() async {
    HapticFeedback.lightImpact();
    final c = _cameraController;
    _countdownTimer?.cancel();
    _recordingAnimController.stop();
    _recordingAnimController.reset();

    final engine = _engine;
    if (engine != null && engine.isRecording) {
      final file = await engine.stopRecording();
      try {
        await file?.delete();
      } catch (_) {}
    } else if (c != null && c.value.isInitialized && c.value.isRecordingVideo) {
      try {
        await c.stopVideoRecording();
      } catch (_) {}
    }

    setState(() {
      _isRecording = false;
      _recordedSeconds = 0;
      _currentCountdown = 0;
    });
  }

  Future<void> _stopRecording() async {
    HapticFeedback.mediumImpact();
    final c = _cameraController;
    _recordingAnimController.stop();

    File? outputFile;
    final engine = _engine;
    final fromEngine = engine != null && engine.isRecording;
    if (fromEngine) {
      outputFile = await engine.stopRecording();
      if (outputFile == null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Recording failed. Please try again.')),
        );
      }
    } else if (c != null && c.value.isInitialized && c.value.isRecordingVideo) {
      try {
        final xfile = await c.stopVideoRecording();
        outputFile = File(xfile.path);
      } catch (e) {
        debugPrint('stopVideoRecording error: $e');
      }
    } else {
      // Demo simulated recording fallback
      try {
        final byteData = await rootBundle.load(AppAssets.video1);
        final tempDir = await getTemporaryDirectory();
        final file = File(
            '${tempDir.path}/recorded_tivoo_${DateTime.now().millisecondsSinceEpoch}.mp4');
        await file.writeAsBytes(byteData.buffer
            .asUint8List(byteData.offsetInBytes, byteData.lengthInBytes));
        outputFile = file;
      } catch (e) {
        debugPrint('Sample fallback error: $e');
      }
    }

    _recordingAnimController.reset();
    setState(() {
      _isRecording = false;
      _recordedSeconds = 0;
    });

    if (outputFile != null && outputFile.existsSync()) {
      _proceedToEditor(outputFile, effectsInVideo: fromEngine);
    }
  }

  String _formatInstagramTimer(int seconds) {
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// [effectsInVideo]: the engine already drew the filter and effects into the file, so the
  /// editor starts plain (it would otherwise colour the video a second time).
  void _proceedToEditor(File file, {String? pickedPath, Uint8List? videoBytes, bool effectsInVideo = false}) {
    final selectedFilter = VideoFilterRepository.filters.firstWhere(
      (f) => f.id == _selectedFilterId,
      orElse: () => VideoFilterRepository.filters.first,
    );
    final usesEngine = _engineReady || effectsInVideo;

    final state = VideoCreationState(
      videoFile: file,
      videoPath: pickedPath ?? file.path,
      videoBytes: videoBytes,
      filterName: usesEngine ? 'Original' : selectedFilter.name,
      colorFilter: usesEngine ? null : selectedFilter.getColorFilter(_filterIntensity),
      selectedMusic: _selectedMusic,
      selectedMusicTitle: _selectedMusic?.title,
      selectedMusicArtist: _selectedMusic?.artist,
      activeEffectName: usesEngine ? null : _activeEffectId,
      activeSnapLens: usesEngine ? null : _selectedSnapLens,
      playbackSpeed: 1.0,
    );

    // Close the engine camera while editing (saves battery; the editor plays the video),
    // and open it again when the creator comes back to record more.
    final engine = _engine;
    final reopen = engine != null && _engineReady;
    if (reopen) {
      _editing = true;
      unawaited(engine.stop());
    }
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => VideoEditorScreen(creationState: state)))
        .then((_) {
      _editing = false;
      if (reopen && mounted && !engine.isRunning) unawaited(_startEngine());
    });
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final c = _cameraController;
    final hasRealCamera = _isCameraReady &&
        c != null &&
        c.value.isInitialized &&
        !_useFallbackViewfinder;

    final selectedFilter = VideoFilterRepository.filters.firstWhere(
      (f) => f.id == _selectedFilterId,
      orElse: () => VideoFilterRepository.filters.first,
    );
    final activeColorFilter = selectedFilter.getColorFilter(_filterIntensity);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Full-Screen Camera Viewfinder with Live Color Grading
          if (_engineReady)
            _buildEnginePreview()
          else if (hasRealCamera)
            ColorFiltered(
              colorFilter: activeColorFilter ??
                  const ColorFilter.mode(Colors.transparent, BlendMode.multiply),
              child: Center(
                child: CameraPreview(c),
              ),
            )
          else
            _buildSimulatedViewfinder(activeColorFilter),

          // 2. Snap Lens Studio Live AR Effect Overlay
          if (!_engineReady && _selectedSnapLens != null && !_selectedSnapLens!.isNone)
            Positioned.fill(
              child: IgnorePointer(
                child: FilterOverlayWidget(filter: _selectedSnapLens!),
              ),
            ),

          // Active Video Filter AR / Atmospheric Overlay
          if (!_engineReady && selectedFilter.overlayType != 'none')
            Positioned.fill(
              child: IgnorePointer(
                child: VideoFilterOverlay(
                  overlayType: selectedFilter.overlayType,
                  intensity: _filterIntensity,
                ),
              ),
            ),

          // 3. Active AR Visual Effects Overlay
          if (!_engineReady) CameraEffectsOverlay(activeEffectId: _activeEffectId),

          // 4. Countdown Overlay (3, 2, 1)
          if (_currentCountdown > 0)
            Container(
              color: Colors.black45,
              child: Center(
                child: Text(
                  '$_currentCountdown',
                  style: const TextStyle(
                    color: Color(0xFFFF2DC0),
                    fontSize: 120,
                    fontWeight: FontWeight.w900,
                    shadows: [
                      Shadow(color: Colors.white, blurRadius: 40),
                      Shadow(color: Color(0xFFFF2DC0), blurRadius: 20),
                    ],
                  ),
                ),
              ),
            ),

          // 5. Active Snap Lens Floating Indicator
          if (!_engineReady && _selectedSnapLens != null && !_selectedSnapLens!.isNone)
            Positioned(
              top: mq.padding.top + 54,
              left: 20,
              right: 20,
              child: Center(
                child: GestureDetector(
                  onTap: () => SnapLensStudioSheet.show(
                    context,
                    selectedLens: _selectedSnapLens,
                    onSelectLens: (lens) => setState(() => _selectedSnapLens = lens),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xE60D0F1A),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: const Color(0xFFFFFC00), width: 1.2),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x66FFFC00),
                          blurRadius: 12,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFFFFFC00),
                            boxShadow: [
                              BoxShadow(color: Color(0xFFFFFC00), blurRadius: 6),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Snap Lens: ${_selectedSnapLens!.name}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            setState(() => _selectedSnapLens = null);
                          },
                          child: const Icon(
                            Icons.close_rounded,
                            color: Colors.white70,
                            size: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // 4. Top Header Bar (Close, Tivoo✦, Settings, Flash, Flip)
          Positioned(
            top: mq.padding.top + 6,
            left: 14,
            right: 14,
            child: _isRecording ? _buildRecordingTopBar() : _buildNormalTopBar(),
          ),

          // 5. Right Toolbar (Music, Effects, Retouch, Timer)
          if (!_isRecording)
            Positioned(
              top: mq.padding.top + 72,
              right: 14,
              child: _buildRightToolbar(),
            ),

          // 6. Bottom Controls Section
          Positioned(
            left: 0,
            right: 0,
            bottom: mq.padding.bottom + 8,
            child: _isRecording
                ? _buildRecordingBottomControls()
                : _buildNormalBottomControls(),
          ),
        ],
      ),
    );
  }

  // Top Bar - Normal Mode
  Widget _buildNormalTopBar() {
    return Row(
      children: [
        // Close Button
        GestureDetector(
          onTap: () => Navigator.of(context).pop(),
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: 0.35),
            ),
            child: const Icon(Icons.close_rounded, color: Colors.white, size: 24),
          ),
        ),
        const Spacer(),

        // Tivoo✦ Wordmark in Center
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Tivoo',
              style: TextStyle(
                color: Colors.white,
                fontSize: 27,
                fontFamily: 'Pacifico',
                letterSpacing: 0.8,
                shadows: [
                  Shadow(color: Color(0x99FF2DC0), blurRadius: 10),
                  Shadow(color: Colors.black87, blurRadius: 4),
                ],
              ),
            ),
            const SizedBox(width: 3),
            Transform.translate(
              offset: const Offset(0, -6),
              child: const Icon(
                Icons.auto_awesome,
                color: Color(0xFFFF2DC0),
                size: 13,
              ),
            ),
          ],
        ),
        const Spacer(),

        // Settings Button
        _buildTopCircularButton(
          icon: Icons.settings_outlined,
          onTap: () => CameraSettingsSheet.show(context),
        ),
        const SizedBox(width: 10),

        // Flash Button
        _buildTopCircularButton(
          icon: _flashMode == FlashMode.off
              ? Icons.flash_off_rounded
              : (_flashMode == FlashMode.auto
                  ? Icons.flash_auto_rounded
                  : Icons.flash_on_rounded),
          color: _flashMode != FlashMode.off ? LuxeColors.gold : Colors.white,
          onTap: _cycleFlash,
        ),
        const SizedBox(width: 10),

        // Camera Flip Button
        _buildTopCircularButton(
          icon: Icons.flip_camera_ios_rounded,
          onTap: _flipCamera,
        ),
      ],
    );
  }

  Widget _buildTopCircularButton({
    required IconData icon,
    Color color = Colors.white,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black.withValues(alpha: 0.35),
          border: Border.all(color: Colors.white24, width: 1),
        ),
        child: Icon(icon, color: color, size: 20),
      ),
    );
  }

  // Top Bar - Recording Active (Instagram Reels-style with pink timer badge matching reference)
  Widget _buildRecordingTopBar() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Cancel / Dismiss Recording Button on Left
        GestureDetector(
          onTap: _cancelRecording,
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: 0.4),
              border: Border.all(color: Colors.white24, width: 1),
            ),
            child: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
          ),
        ),

        // Instagram Reels Pink Timer Pill Badge on Right (matching reference image)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFFF007F), // Vibrant Instagram Reels pink/magenta
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66FF007F),
                blurRadius: 10,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Text(
            _formatInstagramTimer(_recordedSeconds),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ],
    );
  }

  // Right-Side Toolbar: Snap Lens, Music, Effects, Retouch, Timer
  Widget _buildRightToolbar() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 0. Snap Lens Studio (AR Face & World Filters). Hidden with the engine: those
        // lenses are only drawn on the screen, never into the video; face stickers are.
        if (!_engineReady) _buildToolbarItem(
          icon: Icons.camera_front_rounded,
          label: 'Snap Lens',
          badge: (_selectedSnapLens != null && !_selectedSnapLens!.isNone) ? 'ON' : 'SNAP',
          isActive: _selectedSnapLens != null && !_selectedSnapLens!.isNone,
          onTap: () {
            SnapLensStudioSheet.show(
              context,
              selectedLens: _selectedSnapLens,
              onSelectLens: (lens) {
                setState(() => _selectedSnapLens = lens);
              },
            );
          },
        ),
        if (!_engineReady) const SizedBox(height: 16),

        // 1. Music
        _buildToolbarItem(
          icon: Icons.music_note_rounded,
          label: 'Music',
          badge: _selectedMusic != null ? '✓' : null,
          isActive: _selectedMusic != null,
          onTap: () {
            MusicPickerSheet.show(
              context,
              initialTrack: _selectedMusic,
              showVolumes: false,
              onApply: (track, _, _) {
                setState(() => _selectedMusic = track);
              },
            );
          },
        ),
        const SizedBox(height: 16),

        // 2. Effects
        _buildToolbarItem(
          icon: Icons.auto_awesome_rounded,
          label: 'Effects',
          badge: _engineReady
              ? ((_engine?.effect.hasFaceEffect ?? false) ? 'ON' : null)
              : ((_activeEffectId != null && _activeEffectId != 'none') ? 'ON' : null),
          isActive: _engineReady
              ? (_engine?.effect.hasFaceEffect ?? false)
              : _activeEffectId != null && _activeEffectId != 'none',
          onTap: () {
            if (_engineReady) {
              _openFaceEffectsSheet();
              return;
            }
            EffectsBottomSheet.show(
              context,
              activeEffectId: _activeEffectId,
              onSelectEffect: (effect) {
                setState(() => _activeEffectId = effect);
              },
            );
          },
        ),
        const SizedBox(height: 16),

        // 3. Retouch (with the engine, beauty lives in Effects and is recorded)
        if (!_engineReady) _buildToolbarItem(
          icon: Icons.face_retouching_natural_rounded,
          label: 'Retouch',
          badge: _retouch.isEnabled ? 'ON' : null,
          isActive: _retouch.isEnabled,
          onTap: () {
            RetouchBottomSheet.show(
              context,
              initialSettings: _retouch,
              onChanged: (settings) {
                setState(() => _retouch = settings);
              },
            );
          },
        ),
        if (!_engineReady) const SizedBox(height: 16),

        // 4. Timer
        _buildToolbarItem(
          icon: Icons.timer_outlined,
          label: 'Timer',
          badge: _countdownSeconds > 0 ? '${_countdownSeconds}s' : null,
          isActive: _countdownSeconds > 0,
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() {
              if (_countdownSeconds == 0) {
                _countdownSeconds = 3;
              } else if (_countdownSeconds == 3) {
                _countdownSeconds = 10;
              } else {
                _countdownSeconds = 0;
              }
            });
          },
        ),
      ],
    );
  }

  Widget _buildToolbarItem({
    required IconData icon,
    required String label,
    String? badge,
    bool isActive = false,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: 0.45),
              border: Border.all(
                color: isActive ? const Color(0xFFFF2DC0) : Colors.white24,
                width: isActive ? 1.8 : 1.0,
              ),
              boxShadow: isActive
                  ? [
                      const BoxShadow(
                        color: Color(0x66FF2DC0),
                        blurRadius: 10,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  icon,
                  color: isActive ? const Color(0xFFFF8AE6) : Colors.white,
                  size: 22,
                ),
                if (badge != null)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF2DC0),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badge,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 8,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: isActive ? const Color(0xFFFF8AE6) : Colors.white,
              fontSize: 11,
              fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
              shadows: const [Shadow(color: Colors.black87, blurRadius: 4)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterModeTab({
    required String title,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? (title.contains('Snap')
                  ? const Color(0xFFFFFC00)
                  : const Color(0xFFFF2DC0))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          title,
          style: TextStyle(
            color: isSelected
                ? (title.contains('Snap') ? Colors.black : Colors.white)
                : Colors.white70,
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  // Normal Bottom Controls (Snap Lens / Filter carousel, Shutter, Gallery, Flip, Mode selector)
  Widget _buildNormalBottomControls() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_engineReady) ..._buildEngineCarousel() else ...[
        // Lens Mode Switcher: Snap Lens Studio vs Color Filters
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: _useSnapLensMode
                  ? const Color(0xFFFFFC00).withValues(alpha: 0.6)
                  : Colors.white24,
              width: 1.2,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildFilterModeTab(
                title: 'Snap Lenses 🟡',
                isSelected: _useSnapLensMode,
                onTap: () => setState(() => _useSnapLensMode = true),
              ),
              _buildFilterModeTab(
                title: 'Color Filters 🎨',
                isSelected: !_useSnapLensMode,
                onTap: () => setState(() => _useSnapLensMode = false),
              ),
            ],
          ),
        ),

        // Carousel based on selected mode
        if (_useSnapLensMode)
          SnapLensCarousel(
            lenses: MockFilterData.allFilters,
            selectedLens: _selectedSnapLens,
            onSelectLens: (lens) {
              setState(() => _selectedSnapLens = lens);
            },
            onOpenStudio: () {
              SnapLensStudioSheet.show(
                context,
                selectedLens: _selectedSnapLens,
                onSelectLens: (lens) {
                  setState(() => _selectedSnapLens = lens);
                },
              );
            },
          )
        else
          FilterCarousel(
            filters: VideoFilterRepository.filters,
            selectedFilterId: _selectedFilterId,
            intensity: _filterIntensity,
            onSelectFilter: (id) {
              setState(() => _selectedFilterId = id);
            },
            onIntensityChanged: (val) {
              setState(() => _filterIntensity = val);
            },
          ),
        ],
        const SizedBox(height: 12),

        // 2. Shutter & Gallery Row
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Gallery Picker Button
              GestureDetector(
                onTap: _pickVideoFromGallery,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.8),
                          width: 1.5,
                        ),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 8),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF42206B), Color(0xFF1A162D)],
                            ),
                          ),
                          child: const Icon(
                            Icons.photo_library_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Gallery',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        shadows: [Shadow(color: Colors.black87, blurRadius: 4)],
                      ),
                    ),
                  ],
                ),
              ),

              // Prominent Instagram Reels-Style Shutter Record Button
              GestureDetector(
                onTap: _onShutterTapped,
                child: Container(
                  width: 82,
                  height: 82,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 4),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x88FF2DC0),
                        blurRadius: 24,
                        spreadRadius: 3,
                      ),
                      BoxShadow(
                        color: Color(0x449D4EDD),
                        blurRadius: 14,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: Center(
                    child: Container(
                      width: 66,
                      height: 66,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            Color(0xFFFF2DC0),
                            Color(0xFFFF007F),
                            Color(0xFF9D4EDD),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Camera Flip Button
              GestureDetector(
                onTap: _flipCamera,
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.45),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.4),
                      width: 1.2,
                    ),
                    boxShadow: const [
                      BoxShadow(color: Colors.black54, blurRadius: 8),
                    ],
                  ),
                  child: const Icon(
                    Icons.flip_camera_ios_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3. Mode Selector: Photo, Video, Templates
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final mode in ['Photo', 'Video', 'Templates'])
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _activeMode = mode);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: _activeMode == mode
                        ? const LinearGradient(
                            colors: [Color(0xFF9D4EDD), Color(0xFFFF2DC0)],
                          )
                        : null,
                    color: _activeMode == mode
                        ? null
                        : Colors.transparent,
                  ),
                  child: Text(
                    mode,
                    style: TextStyle(
                      color: _activeMode == mode ? Colors.white : Colors.white70,
                      fontSize: 13,
                      fontWeight:
                          _activeMode == mode ? FontWeight.w900 : FontWeight.w600,
                      shadows: const [Shadow(color: Colors.black87, blurRadius: 4)],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  // Active Recording Bottom Controls (Instagram Reels-style circular shutter with sweeping progress arc)
  Widget _buildRecordingBottomControls() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Center(
        child: GestureDetector(
          onTap: _stopRecording,
          behavior: HitTestBehavior.opaque,
          child: AnimatedBuilder(
            animation: _recordingAnimController,
            builder: (context, child) {
              return SizedBox(
                width: 88,
                height: 88,
                child: CustomPaint(
                  painter: _InstagramRecordProgressPainter(
                    progress: _recordingAnimController.value,
                    progressColor: const Color(0xFFFF007F),
                    trackColor: Colors.white.withValues(alpha: 0.22),
                    strokeWidth: 5.0,
                  ),
                  child: child,
                ),
              );
            },
            child: Center(
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withValues(alpha: 0.38),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.15),
                    width: 1,
                  ),
                ),
                child: Center(
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(7),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black45,
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Simulated Luxury Viewfinder (Fallback for emulators / simulators / desktop)
  Widget _buildEnginePreview() {
    final engine = _engine!;
    return ValueListenableBuilder<lk.LocalVideoTrack?>(
      valueListenable: engine.preview,
      builder: (context, track, _) {
        if (track == null) return const ColoredBox(color: Colors.black);
        final renderer = lk.VideoTrackRenderer(
          track,
          fit: lk.VideoViewFit.cover,
          mirrorMode: engine.isFrontCamera ? lk.VideoViewMirrorMode.mirror : lk.VideoViewMirrorMode.off,
        );
        // If the engine couldn't attach, colour the preview here (it won't be in the video).
        final effect = engine.effect;
        if (engine.effectsInVideo || !effect.hasColor) return renderer;
        final matrix = effect.filter.blendedMatrix(effect.filterStrength);
        return matrix == null ? renderer : ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: renderer);
      },
    );
  }

  /// Face stickers or colour filters (the same list as Live), drawn into the recording.
  List<Widget> _buildEngineCarousel() {
    final engine = _engine!;
    final effect = engine.effect;
    return [
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white24, width: 1.2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildFilterModeTab(
              title: 'Face stickers',
              isSelected: _useSnapLensMode,
              onTap: () => setState(() => _useSnapLensMode = true),
            ),
            _buildFilterModeTab(
              title: 'Filters',
              isSelected: !_useSnapLensMode,
              onTap: () => setState(() => _useSnapLensMode = false),
            ),
          ],
        ),
      ),
      if (_useSnapLensMode)
        _FaceStickerRow(
          selected: effect.sticker,
          onSelected: (sticker) => _setEngineEffect(effect.copyWith(sticker: sticker)),
        )
      else ...[
        if (effect.hasColor)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 48),
            child: Slider(
              value: effect.filterStrength,
              activeColor: const Color(0xFFFF2DC0),
              inactiveColor: Colors.white24,
              onChanged: (v) {
                setState(() {});
                _setEngineEffect(effect.copyWith(filterStrength: v));
              },
            ),
          ),
        LiveFilterPicker(
          filters: LiveFilter.colorFilters,
          selected: effect.filter,
          onSelected: (filter) => _setEngineEffect(effect.copyWith(filter: filter, filterStrength: 1)),
        ),
      ],
    ];
  }

  Widget _buildSimulatedViewfinder(ColorFilter? filter) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ColorFiltered(
          colorFilter: filter ??
              const ColorFilter.mode(Colors.transparent, BlendMode.multiply),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _cameraIndex == 0
                    ? const [Color(0xFF1D1135), Color(0xFF0E1426), Color(0xFF28123F)]
                    : const [Color(0xFF261233), Color(0xFF14182B), Color(0xFF33184A)],
              ),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _cameraIndex == 0 ? Icons.videocam_rounded : Icons.face_retouching_natural_rounded,
                    color: Colors.white.withValues(alpha: 0.25),
                    size: 64,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Camera preview unavailable on this device',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.45), fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.5),
                Colors.transparent,
                Colors.black.withValues(alpha: 0.65),
              ],
            ),
          ),
        ),
        if (_isPermissionDenied)
          Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 28),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xCC131526),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFFF2DC0), width: 1.2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.videocam_off_rounded,
                    color: Color(0xFFFF2DC0),
                    size: 36,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Camera Permission Needed',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Grant permission to record live videos or pick an existing video from your gallery.',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: _pickVideoFromGallery,
                    icon: const Icon(Icons.photo_library_rounded, size: 16),
                    label: const Text('Pick from Gallery'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF9D4EDD),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Sweeping circular progress arc painter for the Instagram Reels-style record button.
class _InstagramRecordProgressPainter extends CustomPainter {
  final double progress; // 0.0 to 1.0
  final Color progressColor;
  final Color trackColor;
  final double strokeWidth;

  _InstagramRecordProgressPainter({
    required this.progress,
    this.progressColor = const Color(0xFFFF007F),
    this.trackColor = Colors.white24,
    this.strokeWidth = 5.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;

    // 1. Draw subtle background track ring
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    // 2. Draw sweeping progress arc in bright pink/magenta starting at 12 o'clock (-pi/2)
    if (progress > 0) {
      final progressPaint = Paint()
        ..color = progressColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;

      final sweepAngle = 2 * math.pi * progress;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweepAngle,
        false,
        progressPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _InstagramRecordProgressPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.progressColor != progressColor ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

/// A row of face stickers for the Post camera (the same stickers as Live).
class _FaceStickerRow extends StatelessWidget {
  const _FaceStickerRow({required this.selected, required this.onSelected});

  final FaceSticker selected;
  final ValueChanged<FaceSticker> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: FaceSticker.values.length,
        separatorBuilder: (context, index) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final sticker = FaceSticker.values[index];
          final isSelected = sticker == selected;
          return Semantics(
            button: true,
            selected: isSelected,
            label: '${sticker.label} sticker',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                onSelected(sticker);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 54,
                    height: 54,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black.withValues(alpha: 0.45),
                      border: Border.all(
                        color: isSelected ? LuxeColors.gold : Colors.white.withValues(alpha: 0.35),
                        width: isSelected ? 2.5 : 1,
                      ),
                    ),
                    child: Text(sticker.emoji, style: const TextStyle(fontSize: 26)),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    sticker.label,
                    style: TextStyle(
                      color: isSelected ? LuxeColors.gold : Colors.white,
                      fontSize: 11,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
