import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/core/widgets/avatar_photo_viewer.dart';
import 'package:tivoo/core/widgets/custom_avatar.dart';
import 'package:tivoo/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tivoo/features/home/domain/models/live_stream_card_model.dart';
import 'package:tivoo/features/profile/data/local_drafts_repository.dart';
import 'package:tivoo/features/profile/domain/models/user_profile_model.dart';
import 'package:tivoo/features/profile/presentation/controllers/profile_controller.dart';
import 'package:tivoo/features/profile/presentation/screens/profile_screen.dart';
import 'package:tivoo/features/settings/presentation/screens/edit_profile_screen.dart';

Map<String, dynamic> _sampleProfileJson({
  String avatarUrl = '',
  String username = 'leena_live',
  String name = 'Leena',
}) => {
  'id': 'user_1',
  'name': name,
  'username': username,
  'bio': 'Live streamer',
  'aboutMe': '',
  'links': ['https://tivoo.app'],
  'gender': 'Female',
  'dateOfBirth': '1998-05-12',
  'category': 'Music',
  'avatarUrl': avatarUrl,
  'coverBackgroundUrl': '',
  'email': 'leena@tivoo.live',
  'phoneNumber': '',
  'roles': ['Creator'],
  'isVerified': true,
  'isOnline': true,
  'postsCount': 7,
  'followingCount': 12,
  'followersCount': '34',
  'followersCountNum': 34,
  'likesCount': '99',
  'likesCountNum': 99,
  'liveStreamsCount': 2,
  'totalViews': '120',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'CustomAvatar shows neutral initial-letter colored circle when empty or file fails',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              CustomAvatar(radius: 28, imageUrl: '', fallbackText: 'Leena'),
              CustomAvatar(
                radius: 28,
                imageUrl: '/nonexistent/missing_file_404.jpg',
                fallbackText: '@karthik',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('L'), findsOneWidget);
    expect(find.text('K'), findsOneWidget);
  });

  testWidgets(
      'Own profile avatar sheet shows View/Gallery/Camera and Remove photo only when photo exists',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    bool deleteCalled = false;
    final mockClient = MockClient((req) async {
      if (req.method == 'DELETE' && req.url.path == '/api/profiles/me/avatar') {
        deleteCalled = true;
        return http.Response(jsonEncode(_sampleProfileJson(avatarUrl: '')), 200);
      }
      if (req.url.path == '/api/profiles/me') {
        return http.Response(
          jsonEncode(_sampleProfileJson(
            avatarUrl: deleteCalled ? '' : '/media/profiles/user_1/a.jpg',
          )),
          200,
        );
      }
      if (req.url.path == '/api/videos') {
        return http.Response(jsonEncode({'videos': []}), 200);
      }
      return http.Response('{}', 404);
    });

    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith((ref) {
          final authCtrl = AuthController(ref, autoRestore: false);
          authCtrl.state = const AuthState(
            isAuthenticated: true,
            accessToken: 'test_token',
          );
          return authCtrl;
        }),
        profileControllerProvider.overrideWith((ref) {
          final ctrl =
              ProfileController(ref, httpClient: mockClient, autoFetch: false);
          ctrl.setProfile(
            UserProfileModel.fromJson(
              _sampleProfileJson(avatarUrl: '/media/profiles/user_1/a.jpg'),
            ),
          );
          return ctrl;
        }),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Server counts shown, no fake 4.7K / 300 / 53.1K demo numbers
    expect(find.text('7'), findsOneWidget);
    expect(find.text('34'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('99'), findsOneWidget);
    expect(find.text('4.7K'), findsNothing);

    // Tap own avatar -> 4 options including "Remove photo"
    await tester.tap(find.byType(CustomAvatar).first);
    await tester.pumpAndSettle();

    expect(find.text('View photo'), findsOneWidget);
    expect(find.text('Choose from gallery'), findsOneWidget);
    expect(find.text('Take photo'), findsOneWidget);
    expect(find.text('Remove photo'), findsOneWidget);

    // Tap "Remove photo" -> triggers DELETE /api/profiles/me/avatar
    await tester.tap(find.text('Remove photo'));
    await tester.pumpAndSettle();
    expect(deleteCalled, isTrue);
    expect(container.read(profileControllerProvider).profile.avatarUrl, '');

    // Tap avatar again now that photo is empty -> "Remove photo" hidden
    await tester.tap(find.byType(CustomAvatar).first);
    await tester.pumpAndSettle();
    expect(find.text('View photo'), findsOneWidget);
    expect(find.text('Remove photo'), findsNothing);

    // Tap "View photo" -> opens full-screen zoomable viewer
    await tester.tap(find.text('View photo'));
    await tester.pumpAndSettle();
    expect(find.byType(AvatarPhotoViewer), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets(
      'Viewing another profile avatar opens only zoomable viewer',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockClient = MockClient((req) async {
      if (req.url.path.startsWith('/api/profiles/')) {
        return http.Response(
          jsonEncode(_sampleProfileJson(name: 'Creator Two', username: 'creator_two')),
          200,
        );
      }
      return http.Response(jsonEncode({'videos': []}), 200);
    });

    final container = ProviderContainer(
      overrides: [
        profileControllerProvider.overrideWith(
          (ref) => ProfileController(ref, httpClient: mockClient, autoFetch: false),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: ProfileScreen(
            streamer: LiveStreamCardModel(
              id: 'room_1',
              userId: 'other_user',
              streamerName: 'Creator Two',
              streamerBio: 'Bio here',
              category: 'Music',
              viewersCount: '10',
              diamondsCount: '0',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(CustomAvatar).first);
    await tester.pumpAndSettle();

    expect(find.byType(AvatarPhotoViewer), findsOneWidget);
    expect(find.text('Choose from gallery'), findsNothing);
    expect(find.text('Remove photo'), findsNothing);
  });

  testWidgets(
      'EditProfileScreen has Instagram fields, Save disabled until change, live username check, and server errors',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    bool patchAttempted = false;
    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/profiles/check-username') {
        final handle = req.url.queryParameters['username'] ?? '';
        final taken = handle == 'taken_user';
        return http.Response(
          jsonEncode({
            'username': handle,
            'available': !taken,
            'message': taken ? 'Username is already taken' : 'Username is available',
          }),
          200,
        );
      }
      if (req.method == 'PATCH' && req.url.path == '/api/profiles/me') {
        patchAttempted = true;
        return http.Response(
          jsonEncode({'detail': 'Username is already taken'}),
          409,
        );
      }
      return http.Response('{}', 404);
    });

    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith((ref) {
          final authCtrl = AuthController(ref, autoRestore: false);
          authCtrl.state = const AuthState(
            isAuthenticated: true,
            accessToken: 'test_token',
          );
          return authCtrl;
        }),
        profileControllerProvider.overrideWith((ref) {
          final ctrl =
              ProfileController(ref, httpClient: mockClient, autoFetch: false);
          ctrl.setProfile(UserProfileModel.fromJson(_sampleProfileJson()));
          return ctrl;
        }),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: EditProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edit picture'), findsOneWidget);
    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Bio'), findsOneWidget);
    expect(find.text('Links'), findsOneWidget);
    expect(find.text('Gender'), findsOneWidget);
    expect(find.text('Date of birth'), findsOneWidget);
    expect(find.text('Category'), findsOneWidget);

    // Save disabled initially when nothing changed
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(patchAttempted, isFalse);

    // Live username check -> taken disables save & shows status
    await tester.ensureVisible(find.text('Username'));
    await tester.enterText(find.byType(TextFormField).at(1), 'taken_user');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Username is already taken'), findsOneWidget);

    // Change to available username -> enables Save & sends PATCH
    await tester.enterText(find.byType(TextFormField).at(1), 'fresh_name');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Username is available'), findsOneWidget);

    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(patchAttempted, isTrue);
    expect(find.text('Username is already taken'), findsWidgets);
  });

  testWidgets('Drafts show "No drafts yet" when empty and load real local drafts only',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final container = ProviderContainer(
      overrides: [
        profileControllerProvider.overrideWith((ref) {
          final ctrl = ProfileController(ref, autoFetch: false);
          ctrl.setProfile(UserProfileModel.fromJson(_sampleProfileJson()));
          return ctrl;
        }),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Open Drafts when empty -> "No drafts yet"
    await tester.ensureVisible(find.text('Drafts'));
    await tester.tap(find.text('Drafts'));
    await tester.pumpAndSettle();
    expect(find.text('No drafts yet'), findsOneWidget);
    expect(find.text('Vlog cut #1'), findsNothing);

    // Verify LocalDraftsRepository prunes non-existent files cleanly
    await tester.runAsync(() async {
      final tempDir = await Directory.systemTemp.createTemp('tivoo_drafts_test_');
      try {
        final realVideo = File('${tempDir.path}/clip.mp4')
          ..writeAsBytesSync([0, 1, 2]);

        final saved = await LocalDraftsRepository.saveDraft(
          videoFile: realVideo,
          caption: 'My real draft',
          duration: const Duration(seconds: 25),
        );
        expect(saved.length, 1);
        expect(saved.first.caption, 'My real draft');
        expect(saved.first.duration, '00:25');

        final deleted = await LocalDraftsRepository.deleteDraft(saved.first.id);
        expect(deleted, isEmpty);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
