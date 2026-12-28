import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/core/services/session_storage.dart';
import 'package:tivoo/features/activity/presentation/controllers/activity_controller.dart';
import 'package:tivoo/features/activity/presentation/screens/activity_screen.dart';
import 'package:tivoo/features/home/domain/models/live_stream_card_model.dart';
import 'package:tivoo/features/profile/domain/models/user_profile_model.dart';
import 'package:tivoo/features/profile/presentation/controllers/follow_controller.dart';
import 'package:tivoo/features/profile/presentation/controllers/follow_requests_controller.dart';
import 'package:tivoo/features/profile/presentation/controllers/profile_controller.dart';
import 'package:tivoo/features/profile/presentation/screens/follow_requests_screen.dart';
import 'package:tivoo/features/profile/presentation/screens/profile_screen.dart';
import 'package:tivoo/features/settings/presentation/screens/privacy_security_screen.dart';
import 'package:tivoo/features/settings/presentation/screens/settings_screen.dart';

Map<String, dynamic> _userJson({
  required String id,
  required String name,
  required String username,
  bool isPrivate = false,
  String followStatus = 'notFollowing',
  int followersCountNum = 3,
  int followingCount = 2,
  int postsCount = 4,
}) => {
  'id': id,
  'name': name,
  'username': username,
  'bio': 'Creator bio',
  'aboutMe': '',
  'links': const [],
  'gender': '',
  'category': '',
  'avatarUrl': '',
  'coverBackgroundUrl': '',
  'email': '$username@tivoo.live',
  'phoneNumber': '',
  'roles': const ['Creator'],
  'isVerified': false,
  'isPrivate': isPrivate,
  'isOnline': true,
  'postsCount': postsCount,
  'followingCount': followingCount,
  'followersCount': '$followersCountNum',
  'followersCountNum': followersCountNum,
  'likesCount': '10',
  'likesCountNum': 10,
  'liveStreamsCount': 0,
  'totalViews': '0',
  'followStatus': followStatus,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SessionStorage.updateTokens(
      accessToken: 'test_token',
      refreshToken: 'test_refresh',
    );
  });

  testWidgets(
      'Settings links to PrivacySecurityScreen, loads real isPrivate, saves via PATCH, and shows errors',
      (tester) async {
    bool serverIsPrivate = true;
    bool failNextPatch = false;
    bool? sentIsPrivate;

    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/profiles/me' && req.method == 'GET') {
        return http.Response(
          jsonEncode(
            _userJson(
              id: 'me_1',
              name: 'Me',
              username: 'me_user',
              isPrivate: serverIsPrivate,
            ),
          ),
          200,
        );
      }
      if (req.url.path == '/api/profiles/me' && req.method == 'PATCH') {
        if (failNextPatch) {
          return http.Response(
            jsonEncode({'message': 'Could not save privacy setting.'}),
            500,
          );
        }
        final decoded = jsonDecode(req.body) as Map<String, dynamic>;
        sentIsPrivate = decoded['isPrivate'] as bool?;
        serverIsPrivate = sentIsPrivate ?? serverIsPrivate;
        return http.Response(
          jsonEncode(
            _userJson(
              id: 'me_1',
              name: 'Me',
              username: 'me_user',
              isPrivate: serverIsPrivate,
            ),
          ),
          200,
        );
      }
      return http.Response(jsonEncode({'videos': []}), 200);
    });

    final container = ProviderContainer(
      overrides: [
        profileControllerProvider.overrideWith((ref) {
          final ctrl =
              ProfileController(ref, httpClient: mockClient, autoFetch: false);
          ctrl.setProfile(
            UserProfileModel.fromJson(
              _userJson(
                id: 'me_1',
                name: 'Me',
                username: 'me_user',
                isPrivate: false,
              ),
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
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Privacy & Security'));
    await tester.pumpAndSettle();

    expect(find.byType(PrivacySecurityScreen), findsOneWidget);
    expect(find.text('Private account'), findsOneWidget);
    expect(
      find.text('Only approved followers can see your posts'),
      findsOneWidget,
    );

    // Server had isPrivate = true -> Switch starts ON
    Switch switchWidget = tester.widget(find.byType(Switch).first);
    expect(switchWidget.value, isTrue);

    // Toggle OFF -> PATCH /api/profiles/me with isPrivate: false
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(sentIsPrivate, isFalse);
    expect(container.read(profileControllerProvider).profile.isPrivate, isFalse);

    // Force failure -> error message displays cleanly and value stays false
    failNextPatch = true;
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.text('Could not save privacy setting.'), findsOneWidget);
    expect(container.read(profileControllerProvider).profile.isPrivate, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets(
      'Private profile viewed by non-follower shows counts and "This account is private" instead of posts',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/profiles/priv_1') {
        return http.Response(
          jsonEncode(
            _userJson(
              id: 'priv_1',
              name: 'Secret User',
              username: 'secret_user',
              isPrivate: true,
              followStatus: 'notFollowing',
              followersCountNum: 12,
              followingCount: 7,
              postsCount: 5,
            ),
          ),
          200,
        );
      }
      return http.Response(jsonEncode({'videos': []}), 200);
    });

    final container = ProviderContainer(
      overrides: [
        profileControllerProvider.overrideWith((ref) {
          final ctrl =
              ProfileController(ref, httpClient: mockClient, autoFetch: false);
          ctrl.setProfile(
            UserProfileModel.fromJson(
              _userJson(id: 'me_1', name: 'Me', username: 'me_user'),
            ),
          );
          return ctrl;
        }),
        followControllerProvider.overrideWith(
          (ref) => FollowController(ref, mockClient),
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
              id: 'priv_1',
              userId: 'priv_1',
              streamerName: 'Secret User',
              streamerBio: '',
              viewersCount: '0',
              diamondsCount: '0',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('12'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('This account is private'), findsOneWidget);
    expect(find.text('No.500+'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets(
      'ActivityScreen shows real sender names, unread state, marks read on open, updates unread badge, and opens right screen on tap',
      (tester) async {
    bool readAllCalled = false;

    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/notifications' && req.method == 'GET') {
        return http.Response(
          jsonEncode({
            'notifications': [
              {
                'id': 'n_1',
                'userId': 'me_1',
                'actorId': 'u_2',
                'actorName': 'Rhea Kapoor',
                'actorUsername': 'rhea_k',
                'actorAvatar': '',
                'notificationType': 'follow_request',
                'title': 'requested to follow you',
                'body': '@rhea_k wants to follow your private account',
                'data': {'requesterId': 'u_2', 'userId': 'u_2'},
                'fcmStatus': 'disabled',
                'isRead': false,
                'createdAt': DateTime.now().toIso8601String(),
              },
              {
                'id': 'n_2',
                'userId': 'me_1',
                'actorId': 'u_3',
                'actorName': 'Kabir Shah',
                'actorUsername': 'kabir',
                'actorAvatar': '',
                'notificationType': 'new_follower',
                'title': 'started following you',
                'body': '@kabir is now following you',
                'data': {'userId': 'u_3'},
                'fcmStatus': 'disabled',
                'isRead': true,
                'createdAt': DateTime.now().toIso8601String(),
              },
            ],
            'unreadCount': 1,
            'total': 2,
            'page': 1,
            'pageSize': 20,
            'hasMore': false,
          }),
          200,
        );
      }
      if (req.url.path == '/api/notifications/read-all' && req.method == 'POST') {
        readAllCalled = true;
        return http.Response(
          jsonEncode({'updatedCount': 1, 'unreadCount': 0}),
          200,
        );
      }
      if (req.url.path == '/api/follows/requests') {
        return http.Response(
          jsonEncode({
            'items': [
              {'userId': 'u_2', 'userName': 'rhea_k', 'userFullName': 'Rhea Kapoor', 'status': 'requested'},
            ],
            'total': 1,
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    });

    final container = ProviderContainer(
      overrides: [
        activityControllerProvider.overrideWith(
          (ref) => ActivityController(ref, mockClient, false),
        ),
        followRequestsProvider.overrideWith(
          (ref) => FollowRequestsController(
            ref,
            httpClient: mockClient,
            autoFetch: false,
          ),
        ),
        profileControllerProvider.overrideWith(
          (ref) => ProfileController(ref, httpClient: mockClient, autoFetch: false),
        ),
        followControllerProvider.overrideWith(
          (ref) => FollowController(ref, mockClient),
        ),
      ],
    );
    addTearDown(container.dispose);

    // Open ActivityScreen via a pushed route (simulates tapping bell icon)
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ActivityScreen()),
                  );
                },
                child: const Text('Open Notifications'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Notifications'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Follow requests show only in the "Follow requests" row, not as list cards.
    expect(find.text('Follow requests'), findsOneWidget);
    expect(find.textContaining('requested to follow', findRichText: true), findsNothing);
    expect(find.textContaining('Kabir Shah', findRichText: true), findsOneWidget);
    expect(readAllCalled, isTrue);
    expect(container.read(activityControllerProvider).unreadCount, 0);

    // Tapping the Follow requests row opens FollowRequestsScreen
    await tester.tap(find.text('Follow requests'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(FollowRequestsScreen), findsOneWidget);
  });
}
