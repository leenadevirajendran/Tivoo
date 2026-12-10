import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/config/api_config.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/services/tivoo_websocket_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/luxe_theme.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../../core/widgets/glow_icon_button.dart';
import '../../../../core/widgets/gradient_button.dart';
import '../../../../core/widgets/live_badge.dart';
import '../../domain/models/camera_filter_model.dart';
import '../widgets/filter_overlay_widget.dart';
import '../widgets/filter_selection_carousel.dart';
import '../widgets/live_filter_bottom_sheet.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../home/domain/models/live_stream_card_model.dart';
import '../../../home/presentation/controllers/home_controller.dart';
import '../../../live_stream/presentation/widgets/creator_more_options_sheet.dart';
import '../../../pk_battle/core/pk_models.dart';
import '../../../pk_battle/sheets/pk_match_flow.dart';
import '../../../profile/domain/models/user_profile_model.dart';

enum _BroadcastStatus { requesting, denied, error, ready }

/// Go Live camera broadcast screen featuring Instagram/Snapchat-style AR camera filters.
/// Supports pre-live filter selection, real-time animated filter overlays, live broadcasting,
/// on-the-fly filter switching, quick filter carousel, and bottom sheet studio.
class GoLiveBroadcastScreen extends ConsumerStatefulWidget {
  const GoLiveBroadcastScreen({super.key});

  @override
  ConsumerState<GoLiveBroadcastScreen> createState() => _GoLiveBroadcastScreenState();
}

class _GoLiveBroadcastScreenState extends ConsumerState<GoLiveBroadcastScreen>
    with WidgetsBindingObserver {
  CameraController? _cameraController;
  List<CameraDescription> _cameras = [];
  int _cameraIndex = 0;

  _BroadcastStatus _status = _BroadcastStatus.requesting;
  String? _errorMessage;
  bool _useFallbackFeed = false;
  bool _isFlashOn = false;

  // Broadcast state
  bool _isLive = false;
  bool _isStartingLive = false;
  bool _hasEndedRoom = false;
  String? _currentStreamId;
  String? _cachedAccessToken;
  TivooWebSocketClient? _liveWsClient;
  Uint8List? _coverBytes;
  late final TextEditingController _titleController;
  String _selectedCategory = 'Popular';
  final List<String> _categories = const ['Popular', 'Chat', 'Music', 'Dance', 'PK Battle', 'Gaming'];
  CameraFilterModel _selectedFilter = MockFilterData.allFilters[1]; // Defaults to Butterfly

  // Live metrics
  Timer? _viewerTimer;
  Timer? _elapsedTimer;
  Timer? _heartbeatTimer;
  int _viewerCount = 0;
  Duration _elapsed = Duration.zero;

  String _resolveStreamerName(UserProfileModel? user) {
    final name = user?.name.trim() ?? '';
    if (name.isNotEmpty) return name;
    final username = user?.username.trim() ?? '';
    if (username.isNotEmpty) return username;
    return 'Tivoo user';
  }

  @override
  void initState() {
    super.initState();
    final user = ref.read(authControllerProvider).currentUser;
    final streamerName = _resolveStreamerName(user);
    _titleController = TextEditingController(
      text: streamerName == 'Tivoo user'
          ? 'Live Stream ✨'
          : "$streamerName's Live Stream ✨",
    );
    WidgetsBinding.instance.addObserver(this);
    _setup();
  }

  Future<void> _setup() async {
    final cameraStatus = await Permission.camera.request();
    final micStatus = await Permission.microphone.request();

    if (!mounted) return;
    if (!cameraStatus.isGranted || !micStatus.isGranted) {
      setState(() => _status = _BroadcastStatus.denied);
      return;
    }

    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        // Fallback to high quality mock camera feed so reviewers can test filters on simulator
        setState(() {
          _useFallbackFeed = true;
          _status = _BroadcastStatus.ready;
        });
        return;
      }

      final frontIndex = _cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      _cameraIndex = frontIndex >= 0 ? frontIndex : 0;

      await _startCamera(_cameras[_cameraIndex]);
      if (!mounted) return;
      setState(() => _status = _BroadcastStatus.ready);
    } catch (e) {
      if (!mounted) return;
      // If camera controller initialization errors (e.g. on macOS desktop/simulator), fallback gracefully
      setState(() {
        _useFallbackFeed = true;
        _status = _BroadcastStatus.ready;
      });
    }
  }

  Future<void> _startCamera(CameraDescription description) async {
    final previous = _cameraController;
    final controller = CameraController(
      description,
      ResolutionPreset.high,
      enableAudio: true,
    );
    _cameraController = controller;
    await controller.initialize();
    await previous?.dispose();
    if (mounted) setState(() {});
  }

  Future<void> _flipCamera() async {
    if (_cameras.length < 2) {
      // Toggle simulated front/back feed
      setState(() => _cameraIndex = (_cameraIndex + 1) % 2);
      return;
    }
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    await _startCamera(_cameras[_cameraIndex]);
  }

  Future<void> _toggleFlash() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) {
      setState(() => _isFlashOn = !_isFlashOn);
      return;
    }
    try {
      if (_isFlashOn) {
        await controller.setFlashMode(FlashMode.off);
      } else {
        await controller.setFlashMode(FlashMode.torch);
      }
      setState(() => _isFlashOn = !_isFlashOn);
    } catch (_) {
      setState(() => _isFlashOn = !_isFlashOn);
    }
  }

  Future<String> _uploadCoverIfSelected(String? token) async {
    final bytes = _coverBytes;
    if (bytes == null || bytes.isEmpty || token == null || token.isEmpty) {
      return '';
    }
    try {
      await ApiConfig.selectHealthyBaseUrl();
      final uri = Uri.parse('${ApiConfig.baseUrl}/api/live/rooms/cover');
      final request = http.MultipartRequest('POST', uri)
        ..headers['Authorization'] = 'Bearer $token'
        ..files.add(
          http.MultipartFile.fromBytes(
            'file',
            bytes,
            filename: 'live_cover.jpg',
          ),
        );
      final streamed = await TivooHttpClient.instance
          .send(request)
          .timeout(const Duration(seconds: 20));
      final body = await streamed.stream.bytesToString();
      if (streamed.statusCode == 200 || streamed.statusCode == 201) {
        final data = jsonDecode(body);
        if (data is Map<String, dynamic>) {
          return data['coverUrl']?.toString() ?? '';
        }
      }
    } catch (_) {}
    return '';
  }

  Future<void> _startGoLive() async {
    if (_isStartingLive || _isLive) return;
    _isStartingLive = true;

    try {
      final user = ref.read(authControllerProvider).currentUser;
      final streamerName = _resolveStreamerName(user);

      final title = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : (streamerName == 'Tivoo user'
              ? 'Live Stream ✨'
              : "$streamerName's Live Stream ✨");

      String? token = ref.read(authControllerProvider).accessToken;
      if (token == null || token.isEmpty) {
        token = await SessionStorage.getAccessToken();
      }
      _cachedAccessToken = token;

      if (token == null || token.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please log in before starting a live stream.'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }

      final uploadedCoverUrl = await _uploadCoverIfSelected(token);
      String? streamId;

      // 1. Create real room on the backend
      try {
        final url = Uri.parse('${ApiConfig.baseUrl}/api/live/rooms');
        final res = await TivooHttpClient.instance.post(
          url,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'title': title,
            'category': _selectedCategory,
            if (uploadedCoverUrl.isNotEmpty) 'coverUrl': uploadedCoverUrl,
            'allowPk': true,
          }),
        ).timeout(const Duration(seconds: 15));

        if (res.statusCode == 200 || res.statusCode == 201) {
          final data = jsonDecode(res.body);
          if (data is Map<String, dynamic> && data['id'] != null) {
            streamId = data['id'].toString();
            _currentStreamId = streamId;
            _hasEndedRoom = false;

            // Start room in MySQL
            final startUrl = Uri.parse('${ApiConfig.baseUrl}/api/live/rooms/$streamId/start');
            await TivooHttpClient.instance.post(
              startUrl,
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
            ).timeout(const Duration(seconds: 10));

            // Fetch host RTC publisher token
            final hostTokenUrl = Uri.parse('${ApiConfig.baseUrl}/api/live/rooms/$streamId/host-token');
            await TivooHttpClient.instance.post(
              hostTokenUrl,
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
            ).timeout(const Duration(seconds: 10));
          }
        }
      } catch (_) {}

      if (streamId == null || streamId.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not start live room on server. Please try again.'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }

      final resolvedAvatar = (user != null && user.avatarUrl.isNotEmpty)
          ? ApiConfig.resolveMediaUrl(user.avatarUrl)
          : null;
      final resolvedCover = uploadedCoverUrl.isNotEmpty
          ? ApiConfig.resolveMediaUrl(uploadedCoverUrl)
          : null;

      final stream = LiveStreamCardModel(
        id: streamId,
        userId: user?.id,
        streamerName: streamerName,
        streamerBio: title,
        streamerAvatarUrl: resolvedAvatar,
        coverBytes: _coverBytes,
        coverImageUrl: resolvedCover,
        streamTitle: title,
        category: _selectedCategory,
        viewersCount: '0',
        diamondsCount: '0',
        isLive: true,
        heatScore: 0,
        tags: [_selectedCategory, 'Live', 'Tivoo'],
        badge: 'Live',
      );

      // Register live stream so it appears in the main live screen!
      ref.read(homeControllerProvider.notifier).addLiveStream(stream);

      // Connect to WebSocket /ws/live/{room_id} for real live viewers count & real comments
      _liveWsClient?.dispose();
      _liveWsClient = TivooWebSocketClient(
        path: '/ws/live/$streamId',
        token: token,
        onEvent: (event, data) {
          if (!mounted) return;
          if (event == 'viewer_count_updated' &&
              data is Map<String, dynamic>) {
            final count = (data['viewerCount'] as num?)?.toInt() ?? _viewerCount;
            setState(() => _viewerCount = count);
          }
        },
      );

      if (!mounted) {
        unawaited(_endLiveIfNeeded());
        return;
      }

      setState(() {
        _isLive = true;
        _currentStreamId = streamId;
        _elapsed = Duration.zero;
        _viewerCount = 0;
      });

      _elapsedTimer?.cancel();
      _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _elapsed += const Duration(seconds: 1));
      });

      final activeRoomId = streamId;
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (!mounted || !_isLive || _hasEndedRoom) {
          _heartbeatTimer?.cancel();
          _heartbeatTimer = null;
          return;
        }
        unawaited(_sendLiveHeartbeat(activeRoomId));
      });
    } finally {
      _isStartingLive = false;
    }
  }

  void _showCoverImagePickerSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141226),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Choose Cover Photo',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'A striking cover image attracts more viewers to your live stream.',
                style: TextStyle(color: Colors.white60, fontSize: 13),
              ),
              const SizedBox(height: 20),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                ),
                tileColor: const Color(0xFF1D1B36),
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFD600).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.photo_camera_rounded, color: Color(0xFFFFD600), size: 24),
                ),
                title: const Text(
                  'Take Photo with Camera',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
                ),
                subtitle: const Text(
                  'Capture a live selfie as your stream cover',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white38, size: 16),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickCoverImage(ImageSource.camera);
                },
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                ),
                tileColor: const Color(0xFF1D1B36),
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2E9BFF).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.photo_library_rounded, color: Color(0xFF2E9BFF), size: 24),
                ),
                title: const Text(
                  'Choose from File Manager / Gallery',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
                ),
                subtitle: const Text(
                  'Pick an image from files or photo album',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white38, size: 16),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickCoverImage(ImageSource.gallery);
                },
              ),
              const SizedBox(height: 14),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickCoverImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        maxWidth: 1080,
        maxHeight: 1080,
        imageQuality: 85,
      );
      if (picked != null) {
        final bytes = await picked.readAsBytes();
        setState(() {
          _coverBytes = bytes;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Cover image selected successfully!'),
              backgroundColor: Color(0xFF00C853),
              duration: Duration(seconds: 2),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not pick image: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  void _openLiveFilterSheet() {
    LiveFilterBottomSheet.show(
      context,
      selectedFilter: _selectedFilter,
      onSelectFilter: (newFilter) {
        setState(() => _selectedFilter = newFilter);
      },
    );
  }

  void _openPkBattle() {
    final user = ref.read(authControllerProvider).currentUser;
    final streamerName = _resolveStreamerName(user);

    PkMatchFlow(
      context: context,
      host: PkHost(
        id: user?.id ?? '',
        roomId: _currentStreamId,
        name: streamerName,
        avatarAsset: (user?.avatarUrl.isNotEmpty == true)
            ? ApiConfig.resolveMediaUrl(user!.avatarUrl)
            : '',
        videoAsset: AppAssets.video1,
        likes: '0',
        viewers: _formattedViewers,
        coverBytes: _coverBytes,
      ),
    ).start();
  }

  void _endLiveConfirm() {
    if (!_isLive) {
      Navigator.of(context).pop();
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16113A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: Color(0x33FF2DC0), width: 1.2),
        ),
        title: const Row(
          children: [
            Icon(Icons.sensors_off_rounded, color: AppColors.liveRed, size: 24),
            SizedBox(width: 10),
            Text('End Live Stream?', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text(
          'You currently have $_formattedViewers viewers watching your broadcast. Are you sure you want to end this stream?',
          style: const TextStyle(color: Colors.white70, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Stay Live', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.liveRed,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: () async {
              final roomId = _currentStreamId;
              _liveWsClient?.dispose();
              _liveWsClient = null;
              await _endLiveIfNeeded();
              if (roomId != null && mounted) {
                ref.read(homeControllerProvider.notifier).removeLiveStream(roomId);
                unawaited(ref.read(homeControllerProvider.notifier).fetchLiveRooms());
              }
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) Navigator.of(context).pop();
            },
            child: const Text('End Stream', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  String get _formattedElapsed {
    final minutes = _elapsed.inMinutes.toString().padLeft(2, '0');
    final seconds = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String get _formattedViewers {
    if (_viewerCount >= 1000) {
      return '${(_viewerCount / 1000).toStringAsFixed(1)}K';
    }
    return _viewerCount.toString();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached && _isLive) {
      unawaited(_endLiveIfNeeded());
    }
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      controller.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _startCamera(controller.description);
    }
  }

  Future<String?> _resolveAccessToken() async {
    String? token = _cachedAccessToken;
    if ((token == null || token.isEmpty) && mounted) {
      token = ref.read(authControllerProvider).accessToken;
    }
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    return token;
  }

  Future<void> _sendLiveHeartbeat(String roomId) async {
    if (_hasEndedRoom || roomId.isEmpty) return;
    try {
      final token = await _resolveAccessToken();
      if (token == null || token.isEmpty) return;
      final hbUrl = Uri.parse('${ApiConfig.baseUrl}/api/live/rooms/$roomId/heartbeat');
      await TivooHttpClient.instance.post(
        hbUrl,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  Future<void> _endLiveIfNeeded() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    final roomId = _currentStreamId;
    if (_hasEndedRoom || roomId == null || roomId.isEmpty) return;
    _hasEndedRoom = true;
    await _endLiveStreamBackend(roomId);
  }

  Future<void> _endLiveStreamBackend(String roomId) async {
    try {
      final token = await _resolveAccessToken();
      final endUrl = Uri.parse('${ApiConfig.baseUrl}/api/live/rooms/$roomId/end');
      await TivooHttpClient.instance.post(
        endUrl,
        headers: {
          'Content-Type': 'application/json',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    if (_isLive && !_hasEndedRoom && _currentStreamId != null) {
      unawaited(_endLiveIfNeeded());
    }
    _liveWsClient?.dispose();
    _viewerTimer?.cancel();
    _elapsedTimer?.cancel();
    _cameraController?.dispose();
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isLive,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _endLiveConfirm();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF070514),
        resizeToAvoidBottomInset: false,
        body: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    switch (_status) {
      case _BroadcastStatus.requesting:
        return const Center(
          child: CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(AppColors.primaryPink),
          ),
        );
      case _BroadcastStatus.denied:
        return _buildMessageState(
          icon: Icons.no_photography_rounded,
          title: 'Camera access needed',
          message: 'Tivoo needs camera and microphone access to start a live broadcast and apply beauty filters. Please enable them in your device settings.',
          actionLabel: 'Open Settings',
          onAction: openAppSettings,
        );
      case _BroadcastStatus.error:
        return _buildMessageState(
          icon: Icons.error_outline_rounded,
          title: 'Camera unavailable',
          message: _errorMessage ?? 'Something went wrong starting the camera.',
          actionLabel: 'Retry Camera',
          onAction: _setup,
        );
      case _BroadcastStatus.ready:
        return Stack(
          fit: StackFit.expand,
          children: [
            // 1. Full-screen Camera / Stream Preview
            _buildCameraPreview(),

            // 2. Animated AR / Visual Filter Overlay
            FilterOverlayWidget(filter: _selectedFilter),

            // 3. UI Chrome (Pre-Live Screen vs Active Live Screen)
            if (!_isLive)
              _buildPreLiveUI()
            else
              _buildActiveLiveUI(),
          ],
        );
    }
  }

  Widget _buildCameraPreview() {
    final controller = _cameraController;
    if (!_useFallbackFeed && controller != null && controller.value.isInitialized) {
      final previewSize = controller.value.previewSize;
      if (previewSize != null) {
        return SizedBox.expand(
          child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: previewSize.height,
              height: previewSize.width,
              child: CameraPreview(controller),
            ),
          ),
        );
      }
    }

    // Camera unavailable fallback (e.g. simulator / testing)
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1D1538), Color(0xFF0D0920), Color(0xFF070514)],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.videocam_rounded,
          size: 72,
          color: Colors.white.withValues(alpha: 0.14),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SCREEN 2: Pre-Live Filter Selection Studio
  // ---------------------------------------------------------------------------
  Widget _buildPreLiveUI() {
    final topPadding = MediaQuery.paddingOf(context).top;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Top Header: [ X ] [ Go Live Title ] [ Flip Camera ]
        Positioned(
          top: topPadding + 8,
          left: 16,
          right: 16,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GlowIconButton(
                icon: Icons.close_rounded,
                onTap: () => Navigator.of(context).pop(),
              ),
              const Text(
                'Go Live',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
              GlowIconButton(
                icon: Icons.cameraswitch_rounded,
                onTap: _flipCamera,
              ),
            ],
          ),
        ),

        // Live Setup Card: Cover Image (Camera / File Manager), Title, Category
        Positioned(
          top: topPadding + 62,
          left: 16,
          right: 16,
          child: _buildPreLiveSetupCard(),
        ),

        // Bottom Filter Studio Panel
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: FilterSelectionCarousel(
            selectedFilter: _selectedFilter,
            onSelectFilter: (newFilter) {
              setState(() => _selectedFilter = newFilter);
            },
            onGoLiveTap: _startGoLive,
          ),
        ),
      ],
    );
  }

  Widget _buildPreLiveSetupCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF141226).withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFFFFD600).withValues(alpha: 0.35),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Cover Image Box (Camera / Gallery / File Manager)
              GestureDetector(
                onTap: _showCoverImagePickerSheet,
                child: Stack(
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: const Color(0xFF221F3C),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFFFFD600).withValues(alpha: 0.7),
                          width: 1.5,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _coverBytes != null
                          ? Image.memory(_coverBytes!, fit: BoxFit.cover)
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.add_a_photo_rounded,
                                  color: Color(0xFFFFD600),
                                  size: 26,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Set Cover',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.9),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                    ),
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Color(0xFFFFD600),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.camera_alt_rounded,
                          color: Colors.black,
                          size: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Stream Title & Details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _titleController,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        hintText: 'Enter stream title...',
                        hintStyle: TextStyle(
                          color: Colors.white.withValues(alpha: 0.4),
                          fontSize: 13.5,
                        ),
                        filled: true,
                        fillColor: const Color(0xFF0E0C1C),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: Color(0xFFFFD600)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Hint row
                    Row(
                      children: [
                        const Icon(Icons.touch_app_rounded, color: Color(0xFFFFD600), size: 14),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Tap cover to choose from Camera / Files',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.7),
                              fontSize: 10.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Category selection pills
          SizedBox(
            height: 28,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _categories.length,
              separatorBuilder: (context, index) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final cat = _categories[index];
                final isSelected = _selectedCategory == cat;
                return GestureDetector(
                  onTap: () => setState(() => _selectedCategory = cat),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 4),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFFFD600)
                          : const Color(0xFF221F3C),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFFFFD600)
                            : Colors.white.withValues(alpha: 0.15),
                      ),
                    ),
                    child: Text(
                      cat,
                      style: TextStyle(
                        color: isSelected ? Colors.black : Colors.white70,
                        fontSize: 11.5,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SCREEN 3: Active Live Broadcast UI
  // ---------------------------------------------------------------------------
  Widget _buildActiveLiveUI() {
    final topPadding = MediaQuery.paddingOf(context).top;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final user = ref.watch(authControllerProvider).currentUser;
    final streamerName = _resolveStreamerName(user);
    final activeTitle = _titleController.text.trim().isNotEmpty
        ? _titleController.text.trim()
        : 'Live Broadcast';

    return Stack(
      fit: StackFit.expand,
      children: [
        // Top gradient for readability
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 120,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.black.withValues(alpha: 0.65), Colors.transparent],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
        ),

        // Top Live Bar: [ Avatar + Host Name ] [ LIVE ] [ 👁 Viewers ] [ X ]
        Positioned(
          top: topPadding + 8,
          left: 16,
          right: 16,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Host Profile Tag + LIVE + Viewers
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0x99000000),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.2), width: 1),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CustomAvatar(
                              radius: 13,
                              imageUrl: user?.avatarUrl,
                              fallbackText: streamerName,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                streamerName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const LiveBadge(),
                    const SizedBox(width: 6),
                    MetricBadge(
                      text: _formattedViewers,
                      icon: const Icon(Icons.visibility_outlined, color: Colors.white, size: 14),
                    ),
                    const SizedBox(width: 6),
                    MetricBadge(
                      text: _formattedElapsed,
                      icon: const Icon(Icons.fiber_manual_record, color: AppColors.liveRed, size: 10),
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 8),
              // End Live Button [ X ]
              GlowIconButton(
                icon: Icons.close_rounded,
                onTap: _endLiveConfirm,
              ),
            ],
          ),
        ),

        // Right Floating Action Column: PK Battle, Flip, Flash, Filter Wand, More Options
        Positioned(
          right: 16,
          top: topPadding + 64,
          child: Column(
            children: [
              _buildRightAction(
                icon: Icons.flash_on_rounded,
                color: const Color(0xFFFF2D55),
                onTap: _openPkBattle,
                label: 'PK',
                hasGlow: true,
              ),
              const SizedBox(height: 12),
              _buildRightAction(
                icon: Icons.cameraswitch_rounded,
                onTap: _flipCamera,
                label: 'Flip',
              ),
              const SizedBox(height: 12),
              _buildRightAction(
                icon: _isFlashOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                color: _isFlashOn ? const Color(0xFFFFD600) : Colors.white,
                onTap: _toggleFlash,
                label: 'Flash',
              ),
              const SizedBox(height: 12),
              _buildRightAction(
                icon: Icons.auto_awesome_rounded,
                color: const Color(0xFFFF2DC0),
                onTap: _openLiveFilterSheet,
                label: 'Filters',
                hasGlow: true,
              ),
              const SizedBox(height: 12),
              _buildRightAction(
                icon: Icons.more_horiz_rounded,
                onTap: () => CreatorMoreOptionsSheet.show(
                  context,
                  streamTitle: activeTitle,
                  onPkBattleTap: _openPkBattle,
                ),
                label: 'More',
              ),
            ],
          ),
        ),

        // Bottom: Quick Horizontal Filter Carousel (Screenshot 3)
        Positioned(
          left: 0,
          right: 0,
          bottom: bottomPadding > 0 ? bottomPadding + 12 : 20,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Filter Carousel Label Bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Filter: ${_selectedFilter.name}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                      ),
                    ),
                    GestureDetector(
                      onTap: _openLiveFilterSheet,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0x66000000),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white24, width: 0.8),
                        ),
                        child: const Row(
                          children: [
                            Text(
                              'All Filters',
                              style: TextStyle(color: LuxeColors.gold, fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                            Icon(Icons.keyboard_arrow_up_rounded, color: LuxeColors.gold, size: 16),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),

              // Horizontal Quick Filters Bar
              SizedBox(
                height: 94,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: MockFilterData.allFilters.length,
                  separatorBuilder: (context, index) => const SizedBox(width: 14),
                  itemBuilder: (context, index) {
                    final filter = MockFilterData.allFilters[index];
                    final isSelected = filter.id == _selectedFilter.id;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedFilter = filter),
                      behavior: HitTestBehavior.opaque,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOutCubic,
                            width: isSelected ? 52 : 46,
                            height: isSelected ? 52 : 46,
                            padding: const EdgeInsets.all(2.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: isSelected
                                  ? LinearGradient(
                                      colors: [filter.primaryColor, const Color(0xFFFFD600)],
                                    )
                                  : const LinearGradient(
                                      colors: [Colors.white24, Colors.white12],
                                    ),
                              boxShadow: isSelected
                                  ? [
                                      BoxShadow(
                                        color: filter.primaryColor.withValues(alpha: 0.7),
                                        blurRadius: 12,
                                        spreadRadius: 1,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: ClipOval(
                              child: Container(
                                color: const Color(0xFF140F30),
                                child: filter.isNone
                                    ? const Center(
                                        child: Icon(Icons.block_flipped, color: Colors.white70, size: 22),
                                      )
                                    : filter.thumbnailAsset != null
                                        ? Image.asset(
                                            filter.thumbnailAsset!,
                                            fit: BoxFit.cover,
                                            errorBuilder: (context, error, stackTrace) => Icon(
                                              filter.fallbackIcon ?? Icons.auto_awesome,
                                              color: filter.primaryColor,
                                              size: 20,
                                            ),
                                          )
                                        : Icon(
                                            filter.fallbackIcon ?? Icons.auto_awesome,
                                            color: filter.primaryColor,
                                            size: 20,
                                          ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            width: 58,
                            child: Text(
                              filter.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: isSelected ? LuxeColors.gold : Colors.white70,
                                fontSize: 10.5,
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRightAction({
    required IconData icon,
    required VoidCallback onTap,
    required String label,
    Color color = Colors.white,
    bool hasGlow = false,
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
              color: const Color(0x66000000),
              border: Border.all(
                color: hasGlow ? const Color(0xFFFF2DC0) : Colors.white.withValues(alpha: 0.25),
                width: 1.2,
              ),
              boxShadow: hasGlow
                  ? [
                      const BoxShadow(
                        color: Color(0x66FF2DC0),
                        blurRadius: 10,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageState({
    required IconData icon,
    required String title,
    required String message,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppColors.primaryPink, size: 56),
            const SizedBox(height: 20),
            Text(
              title,
              style: AppTextStyles.heroHeading.copyWith(fontSize: 20),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              message,
              style: AppTextStyles.heroSubtitle,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            GradientButton(text: actionLabel, onPressed: onAction),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(
                'Cancel',
                style: TextStyle(color: Colors.white54),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
