import 'dart:async';
import 'dart:convert';

import 'package:tivoo/core/services/face_effects.dart';
import 'package:tivoo/features/broadcast/presentation/widgets/face_effects_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../../core/widgets/glow_icon_button.dart';
import '../../../../core/widgets/gradient_button.dart';
import '../../../../core/widgets/live_badge.dart';
import '../../domain/models/live_filter.dart';
import '../widgets/live_filter_layer.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../home/domain/models/live_stream_card_model.dart';
import '../../../home/presentation/controllers/home_controller.dart';
import '../../../live_recordings/data/live_recordings_api.dart';
import '../../../live_recordings/presentation/my_lives_screen.dart';
import '../../../live_stream/data/live_api.dart';
import '../../../live_stream/data/live_media_session.dart';
import '../../../live_stream/domain/models/live_comment.dart';
import '../../../live_stream/presentation/controllers/live_stream_controller.dart';
import '../../../live_stream/presentation/widgets/active_gift_animation_overlay.dart';
import '../../../live_stream/presentation/widgets/host_live_controls.dart';
import '../../../live_stream/presentation/widgets/live_chat_list_view.dart';
import '../../../pk_battle/data/pk_api.dart';
import '../../../pk_battle/domain/pk_battle_models.dart';
import '../../../pk_battle/live/pk_host_link.dart';
import '../../../pk_battle/live/pk_invite_dialog.dart';
import '../../../pk_battle/live/pk_live_stage.dart';
import '../../../pk_battle/live/pk_opponent_video.dart';
import '../../../pk_battle/live/pk_start_sheet.dart';
import '../../../profile/domain/models/user_profile_model.dart';
import '../../../../core/services/live_keep_alive.dart';
import '../../../../core/services/screen_awake.dart';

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
  /// Camera preview and, once live, the LiveKit connection that sends it to viewers.
  final LiveHostMedia _media = LiveHostMedia();

  _BroadcastStatus _status = _BroadcastStatus.requesting;
  String? _errorMessage;
  bool _useFallbackFeed = false;
  bool _showFilterRow = false;
  bool _isFlashOn = false;

  // Broadcast state
  bool _isLive = false;
  bool _isStartingLive = false;
  bool _hasEndedRoom = false;

  /// The server can record lives (LiveKit Egress); shows the Save switch.
  bool _recordingAvailable = false;

  /// "Save this live": off by default, the host turns it on per live.
  bool _saveRecording = false;

  /// The host tapped End Stream: the clock stops and the badge says ENDED behind the summary.
  bool _liveFinished = false;
  String? _currentStreamId;
  String? _cachedAccessToken;
  ProviderSubscription<int>? _liveSubscription;
  ProviderSubscription<LiveGiftEvent?>? _giftSubscription;

  /// PK invites and answers for this host, while live.
  PkHostLink? _pkLink;
  bool _pkInviteOpen = false;
  final GlobalKey<ActiveGiftAnimationOverlayState> _giftOverlayKey = GlobalKey();
  Uint8List? _coverBytes;
  late final TextEditingController _titleController;
  String _selectedCategory = 'Popular';
  final List<String> _categories = const ['Popular', 'Chat', 'Music', 'Dance', 'PK Battle', 'Gaming'];
  LiveFilter _filter = LiveFilter.none;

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
    // Preview and live: the host is often not touching the phone, so keep the screen on.
    ScreenAwake.acquire();
    final user = ref.read(authControllerProvider).currentUser;
    final streamerName = _resolveStreamerName(user);
    _titleController = TextEditingController(
      text: streamerName == 'Tivoo user'
          ? 'Live Stream ✨'
          : "$streamerName's Live Stream ✨",
    );
    WidgetsBinding.instance.addObserver(this);
    _setup();
    ref.read(liveRecordingsApiProvider).list().then(
      (list) {
        if (mounted) setState(() => _recordingAvailable = list.enabled);
      },
      onError: (Object _) {},
    );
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
      await _media.startPreview();
      if (!mounted) return;
      setState(() => _status = _BroadcastStatus.ready);
    } catch (e) {
      if (!mounted) return;
      // No usable camera (emulator, or the camera is busy in another app).
      setState(() {
        _useFallbackFeed = true;
        _status = _BroadcastStatus.ready;
      });
    }
  }

  Future<void> _flipCamera() async {
    try {
      await _media.flipCamera();
      if (mounted) setState(() => _isFlashOn = false);
    } catch (e) {
      debugPrint('Flip camera failed: $e');
      if (mounted) _showSnack("Couldn't switch the camera. Please try again.", error: true);
    }
  }

  Future<void> _toggleFlash() async {
    final ok = await _media.setTorch(!_isFlashOn);
    if (!mounted) return;
    if (ok) {
      setState(() => _isFlashOn = !_isFlashOn);
    } else if (!_isFlashOn) {
      _showSnack(_media.isFrontCamera
          ? 'Flash works with the back camera. Flip the camera first.'
          : "This camera doesn't have a flash.");
    }
  }

  void _showSnack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: error ? Colors.redAccent : const Color(0xFF1E1840),
      ));
  }

  /// Beauty and face stickers. They are drawn into the camera's video itself, so the host's
  /// preview and every viewer see them; nothing goes to the server.
  void _openEffectsSheet() {
    if (_useFallbackFeed) {
      _showSnack('Effects need the camera.');
      return;
    }
    if (!FaceEffects.isSupported) {
      _showSnack('Effects are available on Android for now.');
      return;
    }
    var warned = false;
    FaceEffectsSheet.show(
      context,
      initial: _media.effect,
      onChanged: (effect) async {
        final ok = await _media.setEffect(effect);
        if (!mounted) return;
        setState(() {});
        if (!ok && effect.isOn && !warned) {
          warned = true;
          final why = FaceEffects.lastError;
          _showSnack("Effects couldn't start on this camera${why == null ? '' : ' ($why)'}.", error: true);
        }
      },
    );
  }

  /// What the server should tell viewers to draw. When the engine already drew the colour
  /// into the video, viewers get "none" (or they would colour it twice); frames, and colour
  /// on phones without the engine, are still drawn by each viewer.
  LiveFilter get _serverFilter => _media.colorInVideo ? LiveFilter.none : _filter;

  /// The host picks a filter. The engine draws colour filters into the video; once live, the
  /// server stores what viewers still need to draw and tells them.
  Future<void> _setFilter(LiveFilter filter) async {
    if (filter == _filter) return;
    final previous = _filter;
    final previousServer = _serverFilter;
    setState(() => _filter = filter);
    await _applyFilterToEngine(filter);
    if (!mounted) return;
    setState(() {});
    final roomId = _currentStreamId;
    if (!_isLive || roomId == null) return;
    final server = _serverFilter;
    if (server == previousServer) return;
    try {
      await LiveApi.updateSettings(roomId, filter: server);
    } on LiveApiException catch (e) {
      if (!mounted) return;
      setState(() => _filter = previous);
      await _applyFilterToEngine(previous);
      if (mounted) setState(() {});
      _showSnack(e.message, error: true);
    }
  }

  Future<void> _applyFilterToEngine(LiveFilter filter) async {
    if (_useFallbackFeed || !FaceEffects.isSupported) return;
    await _media.setEffect(_media.effect.copyWith(filter: filter.hasColor ? filter : LiveFilter.none));
  }

  Future<String> _uploadCoverIfSelected(String? token) async {
    final bytes = _coverBytes;
    if (bytes == null || bytes.isEmpty || token == null || token.isEmpty) {
      return '';
    }
    try {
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
    setState(() => _isStartingLive = true);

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

      // No cover chosen: use a picture from the camera, so the live list never shows a blank card.
      _coverBytes ??= await _media.captureFrame();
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
            'saveRecording': _saveRecording,
          }),
        ).timeout(const Duration(seconds: 15));

        if (res.statusCode == 200 || res.statusCode == 201) {
          final data = jsonDecode(res.body);
          if (data is Map<String, dynamic> && data['id'] != null) {
            streamId = data['id'].toString();
            _currentStreamId = streamId;
            _hasEndedRoom = false;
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

      // 2. Connect the camera and microphone to LiveKit before anyone is told we're live,
      //    so followers never open a black screen.
      String? videoError;
      if (_useFallbackFeed) {
        videoError = 'No camera is available on this device.';
      } else {
        try {
          final info = await LiveApi.hostToken(streamId);
          if (!info.canConnect) {
            videoError = 'Live video is not available right now. Please try again later.';
          } else {
            await _media.goLive(url: info.serverUrl, token: info.token);
          }
        } on LiveApiException catch (e) {
          videoError = e.message;
        } catch (_) {
          videoError = "Couldn't connect your video. Check your internet and try again.";
        }
      }
      if (videoError != null) {
        await _endLiveIfNeeded();
        _currentStreamId = null;
        _showSnack(videoError, error: true);
        return;
      }

      // 3. Mark the room live (this notifies followers) and apply the chosen filter.
      try {
        await TivooHttpClient.instance.post(
          Uri.parse('${ApiConfig.baseUrl}/api/live/rooms/$streamId/start'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ).timeout(const Duration(seconds: 10));
      } catch (_) {}
      final serverFilter = _serverFilter;
      if (serverFilter != LiveFilter.none) {
        unawaited(LiveApi.updateSettings(streamId, filter: serverFilter).then((_) {}, onError: (_) {}));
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

      // One live socket (shared with the comments list) keeps the viewer count real.
      _liveSubscription?.close();
      _liveSubscription = ref.listenManual<int>(
        liveStreamControllerProvider(streamId).select((s) => s.viewerCount),
        (_, count) {
          if (mounted) setState(() => _viewerCount = count);
        },
      );

      _pkLink?.dispose();
      _pkLink = PkHostLink(onChallenge: _onPkChallenge)..connect();

      // Gifts viewers send arrive on the same socket: play them for the host too.
      _giftSubscription?.close();
      _giftSubscription = ref.listenManual<LiveGiftEvent?>(
        liveStreamControllerProvider(streamId).select((s) => s.latestGiftEvent),
        (prev, next) {
          if (!mounted || next == null || next.transactionId == prev?.transactionId) return;
          _giftOverlayKey.currentState?.playGift(
            next.gift,
            senderName: next.senderName,
            count: next.quantity,
            recipient: 'you',
          );
        },
      );

      if (!mounted) {
        unawaited(_endLiveIfNeeded());
        return;
      }

      // Keep the app running in the background (phone calls, switching apps).
      unawaited(LiveKeepAlive.start());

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
      if (mounted) {
        setState(() => _isStartingLive = false);
      } else {
        _isStartingLive = false;
      }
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
    setState(() => _showFilterRow = !_showFilterRow);
  }

  PkBattle? get _pkBattle {
    final roomId = _currentStreamId;
    if (!_isLive || roomId == null) return null;
    return ref.read(liveStreamControllerProvider(roomId)).pkBattle;
  }

  /// PK button: choose a length, then a random match or invite someone who is live.
  void _openPkBattle({PkOpponentChoice? rematchWith, int? duration}) {
    final roomId = _currentStreamId;
    final link = _pkLink;
    final me = ref.read(authControllerProvider).currentUser?.id ?? '';
    if (!_isLive || roomId == null || link == null || _liveFinished) {
      _showSnack('Go live first to start a PK battle');
      return;
    }
    if (_pkBattle?.isActive ?? false) {
      _showSnack("You're already in a PK battle");
      return;
    }
    PkStartSheet.show(
      context,
      myRoomId: roomId,
      myUserId: me,
      link: link,
      rematchWith: rematchWith,
      initialDuration: duration ?? kPkDefaultDuration,
    );
  }

  /// Another host invited us. Busy (in a battle, or another invite open): decline for us.
  Future<void> _onPkChallenge(PkBattle invite) async {
    final roomId = _currentStreamId;
    final link = _pkLink;
    if (!mounted || roomId == null || link == null || !_isLive || _liveFinished) return;
    if (_pkInviteOpen || (_pkBattle?.isActive ?? false)) {
      unawaited(PkApi.decline(invite.id).then((_) {}, onError: (_) {}));
      return;
    }
    _pkInviteOpen = true;
    final battle = await PkInviteDialog.show(context, invite: invite, myRoomId: roomId, link: link);
    _pkInviteOpen = false;
    if (battle != null && mounted) {
      unawaited(ref.read(liveStreamControllerProvider(roomId).notifier).refreshPkBattle(battle.id));
    }
  }

  Future<void> _confirmEndPk(PkBattle battle) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16113A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('End the PK battle?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        content: Text(
          'The battle ends now and the higher score wins.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep going')),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('End PK', style: TextStyle(color: AppColors.liveRed, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await PkApi.end(battle.id);
    } on LiveApiException catch (e) {
      _showSnack(e.message);
    }
  }

  void _pkRematch(PkBattle battle) {
    final roomId = _currentStreamId;
    if (roomId == null) return;
    final opponent = battle.opponentOfRoom(roomId);
    ref.read(liveStreamControllerProvider(roomId).notifier).closePkResult();
    if (opponent == null) return;
    _openPkBattle(
      rematchWith: PkOpponentChoice(
        userId: opponent.id,
        name: opponent.displayName,
        avatarUrl: opponent.avatarUrl.isNotEmpty ? opponent.avatarUrl : null,
        roomId: opponent.roomId,
      ),
      duration: battle.durationSeconds,
    );
  }

  /// Split screen while in a PK battle; otherwise the normal full-screen camera.
  Widget _buildVideoLayer() {
    final camera = RepaintBoundary(
      child: LiveFilterView(filter: _filter, colorInVideo: _media.colorInVideo, child: _buildCameraPreview()),
    );
    final roomId = _currentStreamId;
    if (!_isLive || roomId == null) return camera;
    final battle = ref.watch(liveStreamControllerProvider(roomId).select((s) => s.pkBattle));
    if (battle == null) return camera;
    final opponent = battle.opponentOfRoom(roomId);
    return PkLiveStage(
      battle: battle,
      myRoomId: roomId,
      leftVideo: camera,
      rightVideo: opponent == null
          ? const ColoredBox(color: Colors.black)
          : PkOpponentVideo(
              key: ValueKey('pk_${battle.id}'),
              battleId: battle.id,
              myRoomId: roomId,
              opponent: opponent,
            ),
      onEndEarly: () => _confirmEndPk(battle),
      onRematch: _liveFinished ? null : () => _pkRematch(battle),
      onCloseResult: () => ref.read(liveStreamControllerProvider(roomId).notifier).closePkResult(),
    );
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
              _liveSubscription?.close();
              _liveSubscription = null;
              _giftSubscription?.close();
              _giftSubscription = null;
              _pkLink?.dispose();
              _pkLink = null;
              if (ctx.mounted) Navigator.of(ctx).pop();
              // Stop the clock and the LIVE badge straight away, before the summary opens.
              _elapsedTimer?.cancel();
              _heartbeatTimer?.cancel();
              if (mounted) setState(() => _liveFinished = true);
              await _endLiveIfNeeded();
              await _media.dispose();
              if (roomId != null && mounted) {
                ref.read(homeControllerProvider.notifier).removeLiveStream(roomId);
                unawaited(ref.read(homeControllerProvider.notifier).fetchLiveRooms());
                // Instagram-style wrap-up: duration, viewers, likes, comments, new followers.
                final openSaved = await LiveSummarySheet.show(context, roomId: roomId);
                if (openSaved == true && mounted) {
                  // Leave the live screen first, then open the saved lives on top of what's below.
                  final nav = Navigator.of(context);
                  nav.pop();
                  nav.push(MaterialPageRoute<void>(builder: (_) => const MyLivesScreen()));
                  return;
                }
              }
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
    // Android blocks the camera in the background: pause the video and resume on return.
    // The live keeps running (and the microphone keeps sending) while the host is away.
    if (state == AppLifecycleState.paused) {
      unawaited(_media.pauseVideo());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_media.resumeVideo());
      // Back from a call or another app: tell the server straight away that we're still live.
      final roomId = _currentStreamId;
      if (_isLive && roomId != null) unawaited(_sendLiveHeartbeat(roomId));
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
    unawaited(LiveKeepAlive.stop());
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
    _countdownTimer?.cancel();
    ScreenAwake.release();
    unawaited(LiveKeepAlive.stop());
    WidgetsBinding.instance.removeObserver(this);
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    if (_isLive && !_hasEndedRoom && _currentStreamId != null) {
      unawaited(_endLiveIfNeeded());
    }
    _liveSubscription?.close();
    _giftSubscription?.close();
    _pkLink?.dispose();
    _viewerTimer?.cancel();
    _elapsedTimer?.cancel();
    unawaited(_media.dispose());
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
        body: ActiveGiftAnimationOverlay(
          key: _giftOverlayKey,
          child: _buildBody(),
        ),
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
            // 1. Full-screen camera with the chosen filter (viewers see the same filter),
            //    or the PK split screen during a battle.
            _buildVideoLayer(),

            // 2. Connection banner while the live reconnects
            if (_isLive) _buildConnectionBanner(),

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
    if (!_useFallbackFeed) {
      return ValueListenableBuilder<lk.LocalVideoTrack?>(
        valueListenable: _media.preview,
        builder: (context, track, _) {
          if (track == null) return const ColoredBox(color: Colors.black);
          return lk.VideoTrackRenderer(
            track,
            fit: lk.VideoViewFit.cover,
            mirrorMode: _media.isFrontCamera ? lk.VideoViewMirrorMode.mirror : lk.VideoViewMirrorMode.off,
          );
        },
      );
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

  Widget _buildConnectionBanner() {
    return ValueListenableBuilder<LiveMediaStatus>(
      valueListenable: _media.status,
      builder: (context, status, _) {
        final reconnecting = status == LiveMediaStatus.reconnecting;
        final failed = status == LiveMediaStatus.failed;
        if (!reconnecting && !failed) return const SizedBox.shrink();
        return Positioned(
          top: MediaQuery.paddingOf(context).top + 56,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: failed ? const Color(0xE6B3261E) : const Color(0xCC000000),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (reconnecting)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  else
                    const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 16),
                  const SizedBox(width: 8),
                  Text(
                    reconnecting
                        ? 'Reconnecting… viewers will see you again shortly'
                        : 'Video disconnected. End the live and try again.',
                    style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // SCREEN 2: Go Live setup – full-screen camera, one title line, a big Go Live button
  // ---------------------------------------------------------------------------

  /// 3, 2, 1 before going live; null when no countdown is running.
  int? _countdown;
  Timer? _countdownTimer;

  void _beginCountdown() {
    if (_isStartingLive || _isLive || _countdown != null) return;
    HapticFeedback.mediumImpact();
    setState(() => _countdown = 3);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final next = (_countdown ?? 1) - 1;
      if (next <= 0) {
        timer.cancel();
        _countdownTimer = null;
        setState(() => _countdown = null);
        HapticFeedback.heavyImpact();
        unawaited(_startGoLive());
      } else {
        HapticFeedback.selectionClick();
        setState(() => _countdown = next);
      }
    });
  }

  void _cancelCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    if (mounted) setState(() => _countdown = null);
  }

  String get _displayTitle {
    final typed = _titleController.text.trim();
    return typed.isNotEmpty ? typed : 'Add a title';
  }

  /// Title, category and cover in one sheet, so the camera stays uncluttered.
  Future<void> _openDetailsSheet({bool focusTitle = false}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: Container(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + MediaQuery.paddingOf(ctx).bottom),
            decoration: const BoxDecoration(
              color: Color(0xFF141226),
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Live details',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _showCoverImagePickerSheet();
                      },
                      child: Container(
                        width: 72,
                        height: 96,
                        decoration: BoxDecoration(
                          color: const Color(0xFF221F3C),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFFFD600).withValues(alpha: 0.6)),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: _coverBytes != null
                            ? Image.memory(_coverBytes!, fit: BoxFit.cover)
                            : const Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_photo_alternate_rounded, color: Color(0xFFFFD600), size: 24),
                                  SizedBox(height: 4),
                                  Text('Cover', style: TextStyle(color: Colors.white70, fontSize: 11)),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _titleController,
                            autofocus: focusTitle,
                            maxLength: 80,
                            textCapitalization: TextCapitalization.sentences,
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
                            decoration: InputDecoration(
                              hintText: 'What is your live about?',
                              hintStyle: const TextStyle(color: Colors.white38),
                              counterStyle: const TextStyle(color: Colors.white38, fontSize: 10),
                              filled: true,
                              fillColor: const Color(0xFF0E0C1C),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: Color(0xFFFFD600)),
                              ),
                            ),
                          ),
                          const Text(
                            'No cover? We use a picture from your camera.',
                            style: TextStyle(color: Colors.white38, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text('Category',
                    style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final cat in _categories)
                      ChoiceChip(
                        label: Text(cat),
                        selected: _selectedCategory == cat,
                        onSelected: (_) {
                          setState(() => _selectedCategory = cat);
                          setSheet(() {});
                        },
                        selectedColor: const Color(0xFFFFD600),
                        backgroundColor: const Color(0xFF221F3C),
                        labelStyle: TextStyle(
                          color: _selectedCategory == cat ? Colors.black : Colors.white70,
                          fontWeight: FontWeight.w700,
                        ),
                        side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
                        showCheckmark: false,
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFFD600),
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _toggleSaveRecording() {
    HapticFeedback.selectionClick();
    setState(() => _saveRecording = !_saveRecording);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        content: Text(_saveRecording
            ? 'This live will be saved for you. Find it in My saved lives after you end.'
            : 'This live will not be saved.'),
      ));
  }

  Widget _buildPreLiveUI() {
    final topPadding = MediaQuery.paddingOf(context).top;
    final user = ref.watch(authControllerProvider).currentUser;
    final avatar = user != null && user.avatarUrl.isNotEmpty ? ApiConfig.resolveMediaUrl(user.avatarUrl) : null;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Soft shade at the top and bottom so the buttons stay readable over any scene.
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x99000000), Colors.transparent, Colors.transparent, Color(0xCC000000)],
                stops: [0, 0.18, 0.55, 1],
              ),
            ),
          ),
        ),

        // Close on the left; camera tools down the right side.
        Positioned(
          top: topPadding + 8,
          left: 16,
          child: GlowIconButton(icon: Icons.close_rounded, onTap: () => Navigator.of(context).pop()),
        ),
        Positioned(
          top: topPadding + 8,
          right: 14,
          child: Column(
            children: [
              _SetupTool(icon: Icons.cameraswitch_rounded, label: 'Flip', onTap: _flipCamera),
              const SizedBox(height: 14),
              _SetupTool(
                icon: Icons.photo_rounded,
                label: 'Cover',
                image: _coverBytes,
                onTap: _showCoverImagePickerSheet,
              ),
              const SizedBox(height: 14),
              _SetupTool(icon: Icons.face_retouching_natural_rounded, label: 'Effects', onTap: _openEffectsSheet),
              if (_recordingAvailable) ...[
                const SizedBox(height: 14),
                _SetupTool(
                  key: const Key('save_live_toggle'),
                  icon: _saveRecording ? Icons.radio_button_checked_rounded : Icons.save_alt_rounded,
                  label: _saveRecording ? 'Saving' : 'Save',
                  active: _saveRecording,
                  onTap: _toggleSaveRecording,
                ),
              ],
            ],
          ),
        ),

        // Bottom: who is going live and the title, then filters and the Go Live button.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    CustomAvatar(radius: 20, imageUrl: avatar),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _openDetailsSheet(focusTitle: true),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    _displayTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _titleController.text.trim().isEmpty ? Colors.white70 : Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      shadows: const [Shadow(color: Colors.black54, blurRadius: 6)],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(Icons.edit_rounded, color: Colors.white70, size: 15),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFD600).withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFFFD600).withValues(alpha: 0.5)),
                              ),
                              child: Text(
                                '# $_selectedCategory',
                                style: const TextStyle(
                                    color: Color(0xFFFFD600), fontSize: 11.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _buildPreLiveBottomPanel(),
            ],
          ),
        ),

        // 3, 2, 1 — tap anywhere to cancel.
        if (_countdown != null)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _cancelCountdown,
              child: ColoredBox(
                color: Colors.black45,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TweenAnimationBuilder<double>(
                      key: ValueKey(_countdown),
                      tween: Tween(begin: 1.6, end: 1),
                      duration: const Duration(milliseconds: 450),
                      curve: Curves.easeOutBack,
                      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
                      child: Text(
                        '$_countdown',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 120,
                          fontWeight: FontWeight.w900,
                          shadows: [Shadow(color: Color(0xFFFF2DC0), blurRadius: 30)],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text('Going live… tap to cancel',
                        style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPreLiveBottomPanel() {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xE60E0A28),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      padding: EdgeInsets.fromLTRB(0, 12, 0, bottomPadding > 0 ? bottomPadding + 8 : 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LiveFilterPicker(selected: _filter, onSelected: _setFilter),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SizedBox(
              width: double.infinity,
              height: 60,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF8B2CFF), Color(0xFFFF2DC0), Color(0xFFFF5282)],
                  ),
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: const [BoxShadow(color: Color(0x66FF2DC0), blurRadius: 22, offset: Offset(0, 6))],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(30),
                    onTap: _isStartingLive ? null : _beginCountdown,
                    child: Center(
                      child: _isStartingLive
                          ? const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                                ),
                                SizedBox(width: 12),
                                Text('Starting your live…',
                                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                              ],
                            )
                          : const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.sensors_rounded, color: Colors.white, size: 26),
                                SizedBox(width: 10),
                                Text(
                                  'Go Live',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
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
                    if (_liveFinished)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Text(
                          'ENDED',
                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      )
                    else
                      const LiveBadge(),
                    if (_saveRecording && !_liveFinished) ...[
                      const SizedBox(width: 6),
                      const MetricBadge(
                        key: Key('rec_badge'),
                        text: 'REC',
                        icon: Icon(Icons.fiber_manual_record, color: AppColors.liveRed, size: 10),
                      ),
                    ],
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

        // Right Floating Action Column: PK Battle, Flip, Flash, Filter Wand, More Options.
        // During a PK battle it moves below the split screen and score bar, without labels.
        Positioned(
          right: 16,
          top: _pkActionsTop() ?? topPadding + 64,
          child: Column(
            children: [
              _buildRightAction(
                icon: Icons.flash_on_rounded,
                color: const Color(0xFFFF2D55),
                onTap: _openPkBattle,
                label: 'PK',
                hasGlow: true,
              ),
              SizedBox(height: _pkActionsTop() == null ? 12 : 8),
              _buildRightAction(
                icon: Icons.cameraswitch_rounded,
                onTap: _flipCamera,
                label: 'Flip',
              ),
              SizedBox(height: _pkActionsTop() == null ? 12 : 8),
              _buildRightAction(
                icon: _isFlashOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                color: _isFlashOn ? const Color(0xFFFFD600) : Colors.white,
                onTap: _toggleFlash,
                label: 'Flash',
              ),
              SizedBox(height: _pkActionsTop() == null ? 12 : 8),
              _buildRightAction(
                icon: Icons.auto_awesome_rounded,
                color: const Color(0xFFFF2DC0),
                onTap: _openLiveFilterSheet,
                label: 'Filters',
                hasGlow: true,
              ),
              SizedBox(height: _pkActionsTop() == null ? 12 : 8),
              _buildRightAction(
                icon: Icons.face_retouching_natural_rounded,
                color: _media.effect.hasFaceEffect ? const Color(0xFFFFD21F) : Colors.white,
                onTap: _openEffectsSheet,
                label: 'Effects',
              ),
              SizedBox(height: _pkActionsTop() == null ? 12 : 8),
              _buildRightAction(
                icon: Icons.tune_rounded,
                onTap: _openHostSettings,
                label: 'Settings',
              ),
            ],
          ),
        ),

        // Bottom: pinned comment, viewers' comments and (when opened) the filter row
        Positioned(
          left: 0,
          right: 0,
          bottom: bottomPadding > 0 ? bottomPadding + 8 : 16,
          child: _buildHostBottom(),
        ),
      ],
    );
  }

  /// What the host sees at the bottom while live: the pinned comment, the comments
  /// (long-press one to pin it or remove that person) and the filter row.
  Widget _buildHostBottom() {
    final roomId = _currentStreamId;
    if (roomId == null) return const SizedBox.shrink();
    final screen = MediaQuery.sizeOf(context);
    final live = ref.watch(liveStreamControllerProvider(roomId));
    final controller = ref.read(liveStreamControllerProvider(roomId).notifier);
    final hostId = ref.read(authControllerProvider).currentUser?.id;
    final pinned = live.pinned;

    Future<void> onHostLongPress(LiveComment comment) => HostCommentActions.show(
          context,
          comment: comment,
          isPinned: pinned?.id == comment.id,
          onPin: controller.pinComment,
          onRemove: controller.removeViewer,
          hostId: hostId,
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pinned != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 72, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: LivePinnedBanner(comment: pinned, onUnpin: () => controller.pinComment(null)),
            ),
          ),
        if (!live.allowChat)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(
              'Commenting is off',
              style: TextStyle(color: Colors.white70, fontSize: 12.5, shadows: [Shadow(blurRadius: 4)]),
            ),
          ),
        SizedBox(
          height: (screen.height * 0.26).clamp(140.0, 240.0),
          child: Padding(
            padding: const EdgeInsets.only(right: 72),
            child: LiveChatListView(
              comments: live.comments,
              isCreator: true,
              onHostLongPress: onHostLongPress,
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: _showFilterRow
              ? Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: LiveFilterPicker(selected: _filter, onSelected: _setFilter),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  void _openHostSettings() {
    final roomId = _currentStreamId;
    if (roomId == null) return;
    final controller = ref.read(liveStreamControllerProvider(roomId).notifier);
    HostLiveSettingsSheet.show(
      context,
      roomId: roomId,
      allowChat: ref.read(liveStreamControllerProvider(roomId)).allowChat,
      onCommentsChanged: controller.setCommentsEnabled,
      onRemoveViewer: controller.removeViewer,
    );
  }

  /// During a PK battle: where the right-hand buttons start, just below the score bar
  /// (and top gifters), so they never cover the videos. Null when not in a battle.
  double? _pkActionsTop() {
    final roomId = _currentStreamId;
    if (!_isLive || roomId == null) return null;
    final battle = ref.watch(liveStreamControllerProvider(roomId).select((s) => s.pkBattle));
    if (battle == null) return null;
    final hasGifters = battle.hostA.topGifters.isNotEmpty || battle.hostB.topGifters.isNotEmpty;
    return PkLiveStage.splitTop(context) +
        PkLiveStage.splitHeight(MediaQuery.sizeOf(context).width) +
        (hasGifters ? 104 : 64);
  }

  Widget _buildRightAction({
    required IconData icon,
    required VoidCallback onTap,
    required String label,
    Color color = Colors.white,
    bool hasGlow = false,
  }) {
    final showLabel = _pkActionsTop() == null;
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
          if (showLabel) ...[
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

/// Round tool button down the right side of the Go Live camera (Flip, Cover, Details).
class _SetupTool extends StatelessWidget {
  const _SetupTool({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.image,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Uint8List? image;

  /// Switched on (gold ring and icon).
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.4),
                border: Border.all(
                  color: active ? const Color(0xFFFFD600) : Colors.white.withValues(alpha: 0.25),
                  width: active ? 2 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: image != null
                  ? Image.memory(image!, fit: BoxFit.cover)
                  : Icon(icon, color: active ? const Color(0xFFFFD600) : Colors.white, size: 22),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
