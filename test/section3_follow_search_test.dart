import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/core/services/session_storage.dart';
import 'package:tivoo/features/profile/domain/models/user_profile_model.dart';
import 'package:tivoo/features/profile/presentation/controllers/follow_controller.dart';
import 'package:tivoo/features/profile/presentation/controllers/follow_requests_controller.dart';
import 'package:tivoo/features/profile/presentation/controllers/profile_controller.dart';
import 'package:tivoo/features/profile/presentation/screens/find_people_screen.dart';
import 'package:tivoo/features/profile/presentation/screens/follow_list_screen.dart';
import 'package:tivoo/features/profile/presentation/screens/follow_requests_screen.dart';
import 'package:tivoo/features/profile/presentation/screens/profile_screen.dart';
import 'package:tivoo/features/profile/presentation/widgets/instagram_follow_button.dart';

Map<String, dynamic> _profileJson({
  required String id,
  required String name,
  required String username,
  String followStatus = 'notFollowing',
  int followersCountNum = 5,
  int followingCount = 2,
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
  'isOnline': true,
  'postsCount': 0,
  'followingCount': followingCount,
  'followersCount': '$followersCountNum',
  'followersCountNum': followersCountNum,
  'likesCount': '0',
  'likesCountNum': 0,
  'liveStreamsCount': 0,
  'totalViews': '0',
  'followStatus': followStatus,
};

Map<String, dynamic> _relJson({
  required String userId,
  required String userName,
  required String userFullName,
  required String status,
  int followerCount = 3,
}) => {
  'userId': userId,
  'userName': userName,
  'userFullName': userFullName,
  'userAvatar': '',
  'status': status,
  'theyFollowMe': false,
  'isMutual': status == 'mutual',
  'followerCount': followerCount,
  'isCloseFriend': false,
  'isMuted': false,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SessionStorage.updateTokens(
      accessToken: 'test_access_token',
      refreshToken: 'test_refresh_token',
    );
  });

  testWidgets(
      'FindPeopleScreen shows suggested users excluding self, searches with debounce, and renders empty state',
      (tester) async {
    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/profiles/search') {
        final q = req.url.queryParameters['q'] ?? '';
        if (q.isEmpty) {
          return http.Response(
            jsonEncode({
              'profiles': [
                _profileJson(id: 'me_1', name: 'Me', username: 'me_user'),
                _profileJson(id: 'u_2', name: 'Aarav', username: 'aarav_singh'),
                _profileJson(id: 'u_3', name: 'Zoya', username: 'zoya_k'),
              ],
              'total': 3,
            }),
            200,
          );
        }
        if (q == 'zzznomatch') {
          return http.Response(jsonEncode({'profiles': [], 'total': 0}), 200);
        }
        return http.Response(
          jsonEncode({
            'profiles': [
              _profileJson(id: 'u_2', name: 'Aarav', username: 'aarav_singh'),
            ],
            'total': 1,
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'videos': []}), 200);
    });

    final container = ProviderContainer(
      overrides: [
        profileControllerProvider.overrideWith((ref) {
          final ctrl = ProfileController(ref, httpClient: mockClient, autoFetch: false);
          ctrl.setProfile(
            UserProfileModel.fromJson(
              _profileJson(id: 'me_1', name: 'Me', username: 'me_user'),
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
        child: const MaterialApp(home: FindPeopleScreen(autoFocus: false)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Suggested for you'), findsOneWidget);
    expect(find.text('Aarav'), findsOneWidget);
    expect(find.text('Zoya'), findsOneWidget);
    expect(find.text('@me_user'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzznomatch');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('Search results'), findsOneWidget);
    expect(find.text('No users found'), findsOneWidget);
  });

  testWidgets(
      'FollowController waits for server response (no optimistic guess), updates counts by status, cancels requests, and never shows "null"',
      (tester) async {
    final publicCompleter = Completer<void>();
    String nextFollowStatus = 'following';

    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/follows/u_pub' && req.method == 'POST') {
        await publicCompleter.future;
        return http.Response(
          jsonEncode(
            _relJson(
              userId: 'u_pub',
              userName: 'pub_user',
              userFullName: 'Public Creator',
              status: nextFollowStatus,
              followerCount: 11,
            ),
          ),
          200,
        );
      }
      if (req.url.path == '/api/follows/u_priv' && req.method == 'POST') {
        return http.Response(
          jsonEncode(
            _relJson(
              userId: 'u_priv',
              userName: 'priv_user',
              userFullName: 'Private Creator',
              status: 'requested',
              followerCount: 4,
            ),
          ),
          200,
        );
      }
      if (req.url.path == '/api/follows/u_priv' && req.method == 'DELETE') {
        return http.Response(
          jsonEncode(
            _relJson(
              userId: 'u_priv',
              userName: 'priv_user',
              userFullName: 'Private Creator',
              status: 'notFollowing',
              followerCount: 4,
            ),
          ),
          200,
        );
      }
      if (req.url.path == '/api/follows/u_err' && req.method == 'POST') {
        return http.Response(
          jsonEncode({'detail': null, 'message': 'Cannot follow this account right now.'}),
          400,
        );
      }
      return http.Response('{}', 200);
    });

    final container = ProviderContainer(
      overrides: [
        profileControllerProvider.overrideWith((ref) {
          final ctrl = ProfileController(ref, httpClient: mockClient, autoFetch: false);
          ctrl.setProfile(
            UserProfileModel.fromJson(
              _profileJson(id: 'me_1', name: 'Me', username: 'me_user', followingCount: 2),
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
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: const [
                InstagramFollowButton(userId: 'u_pub', userName: 'Public Creator'),
                InstagramFollowButton(userId: 'u_priv', userName: 'Private Creator'),
                InstagramFollowButton(userId: 'u_err', userName: 'Blocked Creator'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Start public follow and confirm state does NOT optimistically jump to Requested
    await tester.tap(find.text('Follow').first);
    await tester.pump();
    expect(find.text('Requested'), findsNothing);

    publicCompleter.complete();
    await tester.pumpAndSettle();
    expect(find.text('Following'), findsOneWidget);
    expect(container.read(profileControllerProvider).profile.followingCount, 3);

    // Follow private user -> server returns 'requested', followingCount stays 3
    await tester.tap(find.text('Follow').first);
    await tester.pumpAndSettle();
    expect(find.text('Requested'), findsOneWidget);
    expect(container.read(profileControllerProvider).profile.followingCount, 3);

    // Cancel pending request via sheet
    await tester.tap(find.text('Requested'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel Follow Request'));
    await tester.pumpAndSettle();
    expect(find.text('Requested'), findsNothing);
    expect(container.read(profileControllerProvider).profile.followingCount, 3);

    // Server error shows readable message and never "null"
    await tester.tap(find.text('Follow').last);
    await tester.pumpAndSettle();
    expect(find.text('Cannot follow this account right now.'), findsOneWidget);
    expect(find.textContaining('null'), findsNothing);
  });

  testWidgets(
      'FollowRequestsScreen lists requests, updates badge count on Accept and Decline',
      (tester) async {
    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/follows/requests' && req.method == 'GET') {
        return http.Response(
          jsonEncode({
            'items': [
              _relJson(
                userId: 'req_1',
                userName: 'rhea',
                userFullName: 'Rhea Kapoor',
                status: 'requested',
              ),
              _relJson(
                userId: 'req_2',
                userName: 'kabir',
                userFullName: 'Kabir Shah',
                status: 'requested',
              ),
            ],
            'total': 2,
          }),
          200,
        );
      }
      if (req.url.path == '/api/follows/req_1/accept' && req.method == 'POST') {
        return http.Response(
          jsonEncode(
            _relJson(
              userId: 'req_1',
              userName: 'rhea',
              userFullName: 'Rhea Kapoor',
              status: 'following',
            ),
          ),
          200,
        );
      }
      if (req.url.path == '/api/follows/req_2/decline' && req.method == 'POST') {
        return http.Response(
          jsonEncode(
            _relJson(
              userId: 'req_2',
              userName: 'kabir',
              userFullName: 'Kabir Shah',
              status: 'notFollowing',
            ),
          ),
          200,
        );
      }
      return http.Response('{}', 200);
    });

    final container = ProviderContainer(
      overrides: [
        profileControllerProvider.overrideWith((ref) {
          final ctrl = ProfileController(ref, httpClient: mockClient, autoFetch: false);
          ctrl.setProfile(
            UserProfileModel.fromJson(
              _profileJson(
                id: 'me_1',
                name: 'Me',
                username: 'me_user',
                followersCountNum: 10,
              ),
            ),
          );
          return ctrl;
        }),
        followControllerProvider.overrideWith(
          (ref) => FollowController(ref, mockClient),
        ),
        followRequestsProvider.overrideWith(
          (ref) => FollowRequestsController(ref, httpClient: mockClient, autoFetch: false),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FollowRequestsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rhea Kapoor'), findsOneWidget);
    expect(find.text('Kabir Shah'), findsOneWidget);
    expect(container.read(pendingFollowRequestsCountProvider), 2);

    // Accept first request -> increments followersCountNum to 11, badge becomes 1
    await tester.tap(find.text('Accept').first);
    await tester.pumpAndSettle();
    expect(find.text('Rhea Kapoor'), findsNothing);
    expect(container.read(pendingFollowRequestsCountProvider), 1);
    expect(container.read(profileControllerProvider).profile.followersCountNum, 11);

    // Decline second request -> badge becomes 0 and empty state renders
    await tester.tap(find.text('Decline').first);
    await tester.pumpAndSettle();
    expect(find.text('Kabir Shah'), findsNothing);
    expect(find.text('No follow requests'), findsOneWidget);
    expect(container.read(pendingFollowRequestsCountProvider), 0);
  });

  testWidgets(
      'FollowListScreen filters Followers/Following and performs Remove follower & Unfollow',
      (tester) async {
    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/follows/me_1/followers') {
        return http.Response(
          jsonEncode({
            'items': [
              _relJson(
                userId: 'f_1',
                userName: 'maya',
                userFullName: 'Maya Roy',
                status: 'notFollowing',
              ),
              _relJson(
                userId: 'f_2',
                userName: 'neil',
                userFullName: 'Neil Verma',
                status: 'notFollowing',
              ),
            ],
            'total': 2,
          }),
          200,
        );
      }
      if (req.url.path == '/api/follows/me_1/following') {
        return http.Response(
          jsonEncode({
            'items': [
              _relJson(
                userId: 'g_1',
                userName: 'arjun',
                userFullName: 'Arjun Dev',
                status: 'following',
              ),
            ],
            'total': 1,
          }),
          200,
        );
      }
      if (req.url.path == '/api/follows/followers/f_1' && req.method == 'DELETE') {
        return http.Response(
          jsonEncode(
            _relJson(
              userId: 'f_1',
              userName: 'maya',
              userFullName: 'Maya Roy',
              status: 'notFollowing',
            ),
          ),
          200,
        );
      }
      if (req.url.path == '/api/follows/g_1' && req.method == 'DELETE') {
        return http.Response(
          jsonEncode(
            _relJson(
              userId: 'g_1',
              userName: 'arjun',
              userFullName: 'Arjun Dev',
              status: 'notFollowing',
            ),
          ),
          200,
        );
      }
      return http.Response('{}', 200);
    });

    final container = ProviderContainer(
      overrides: [
        profileControllerProvider.overrideWith((ref) {
          final ctrl = ProfileController(ref, httpClient: mockClient, autoFetch: false);
          ctrl.setProfile(
            UserProfileModel.fromJson(
              _profileJson(
                id: 'me_1',
                name: 'Me',
                username: 'me_user',
                followersCountNum: 2,
                followingCount: 1,
              ),
            ),
          );
          return ctrl;
        }),
        followControllerProvider.overrideWith(
          (ref) => FollowController(ref, mockClient),
        ),
        followRequestsProvider.overrideWith(
          (ref) => FollowRequestsController(ref, httpClient: mockClient, autoFetch: false),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: FollowListScreen(
            userId: 'me_1',
            profileName: 'Me',
            initialShowFollowers: true,
            isOwnProfile: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Maya Roy'), findsOneWidget);
    expect(find.text('Neil Verma'), findsOneWidget);
    expect(find.text('Find people'), findsOneWidget);

    // Search filter inside followers list
    await tester.enterText(find.byType(TextField), 'maya');
    await tester.pumpAndSettle();
    expect(find.text('Maya Roy'), findsOneWidget);
    expect(find.text('Neil Verma'), findsNothing);

    // Remove follower
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Maya Roy'), findsNothing);
    expect(container.read(profileControllerProvider).profile.followersCountNum, 1);

    // Clear search, switch to Following tab, and Unfollow
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Following'));
    await tester.pumpAndSettle();
    expect(find.text('Arjun Dev'), findsOneWidget);

    await tester.tap(find.text('Unfollow'));
    await tester.pumpAndSettle();
    expect(find.text('Arjun Dev'), findsNothing);
    expect(container.read(profileControllerProvider).profile.followingCount, 0);
  });

  testWidgets('ProfileScreen shows Follow Requests badge on own top bar', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/follows/requests') {
        return http.Response(
          jsonEncode({
            'items': [
              _relJson(
                userId: 'req_1',
                userName: 'rhea',
                userFullName: 'Rhea',
                status: 'requested',
              ),
            ],
            'total': 1,
          }),
          200,
        );
      }
      if (req.url.path == '/api/profiles/me') {
        return http.Response(
          jsonEncode(_profileJson(id: 'me_1', name: 'Me', username: 'me_user')),
          200,
        );
      }
      return http.Response(jsonEncode({'videos': []}), 200);
    });

    final container = ProviderContainer(
      overrides: [
        profileControllerProvider.overrideWith((ref) {
          final ctrl = ProfileController(ref, httpClient: mockClient, autoFetch: false);
          ctrl.setProfile(
            UserProfileModel.fromJson(
              _profileJson(id: 'me_1', name: 'Me', username: 'me_user'),
            ),
          );
          return ctrl;
        }),
        followControllerProvider.overrideWith(
          (ref) => FollowController(ref, mockClient),
        ),
        followRequestsProvider.overrideWith((ref) {
          final ctrl = FollowRequestsController(
            ref,
            httpClient: mockClient,
            autoFetch: false,
          );
          ctrl.fetchRequests();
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

    expect(find.bySemanticsLabel('Follow Requests'), findsOneWidget);
    expect(find.text('1'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(seconds: 11));
  });
}
