import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/core/services/session_storage.dart';
import 'package:tivoo/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tivoo/features/profile/presentation/controllers/follow_controller.dart';
import 'package:tivoo/features/settings/presentation/controllers/settings_controller.dart';
import 'package:tivoo/features/settings/presentation/screens/account_settings_screen.dart';
import 'package:tivoo/features/settings/presentation/screens/change_password_screen.dart';

const _user = {
  'id': 'u1',
  'name': 'Ann',
  'username': 'ann',
  'email': 'ann@example.com',
  'createdAt': '2025-03-10T09:00:00',
};

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// A signed-in app whose server is [handler].
Future<ProviderContainer> _signedIn(Future<http.Response> Function(http.Request) handler) async {
  SharedPreferences.setMockInitialValues({});
  await SessionStorage.saveSession(accessToken: 'a1', refreshToken: 'r1', userJson: _user);
  final client = MockClient(handler);
  final container = ProviderContainer(
    overrides: [
      authControllerProvider.overrideWith(
        (ref) => AuthController(ref, httpClient: client, autoRestore: false),
      ),
      followControllerProvider.overrideWith((ref) => FollowController(ref, client)),
    ],
  );
  await container.read(authControllerProvider.notifier).restoreSession();
  return container;
}

void main() {
  test('loads saved settings and saves only the changed one', () async {
    final patches = <Map<String, dynamic>>[];
    final container = await _signedIn((req) async {
      if (req.url.path == '/api/settings/me') {
        if (req.method == 'PATCH') patches.add(jsonDecode(req.body) as Map<String, dynamic>);
        return _json({'acceptGifts': false, 'notifyLikes': patches.isEmpty});
      }
      if (req.url.path == '/api/follows/blocked') {
        return _json({
          'items': [
            {'userId': 'u2', 'userName': 'bob', 'userFullName': 'Bob', 'status': 'blocked'},
          ],
          'total': 1,
        });
      }
      return _json(_user);
    });
    addTearDown(container.dispose);

    final settings = container.read(settingsControllerProvider.notifier);
    expect(container.read(settingsControllerProvider).privacy.blockedUsers, isEmpty);
    await settings.load();
    var state = container.read(settingsControllerProvider);
    expect(state.liveContent.acceptVirtualGifts, isFalse);
    expect(state.privacy.blockedUsers.single.username, '@bob');

    settings.toggleNotificationLikes(false);
    expect(container.read(settingsControllerProvider).notifications.likes, isFalse);
    await pumpEventQueue();
    expect(patches, [
      {'notifyLikes': false},
    ]);
    state = container.read(settingsControllerProvider);
    expect(state.notifications.likes, isFalse);
    expect(state.saveError, isNull);
  });

  for (final loadedFirst in [true, false]) {
    test('a failed save puts the switch back (loaded first: $loadedFirst)', () async {
      final container = await _signedIn((req) async {
        if (req.url.path == '/api/profiles/me') return _json(_user);
        if (req.method == 'PATCH' || !loadedFirst) return _json({'error': 'down'}, 500);
        if (req.url.path == '/api/settings/me') return _json({'acceptGifts': true});
        return _json({'items': <Object>[], 'total': 0});
      });
      addTearDown(container.dispose);
      final settings = container.read(settingsControllerProvider.notifier);
      await settings.load();

      settings.toggleAcceptVirtualGifts(false);
      expect(container.read(settingsControllerProvider).liveContent.acceptVirtualGifts, isFalse);
      await pumpEventQueue();
      final state = container.read(settingsControllerProvider);
      expect(state.liveContent.acceptVirtualGifts, isTrue);
      expect(state.saveError, isNotNull);
    });
  }

  test('changing the password swaps in the new session', () async {
    final container = await _signedIn((req) async {
      if (req.url.path == '/api/auth/change-password') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (body['currentPassword'] != 'old-pass') {
          return _json({'error': 'Current password is incorrect'}, 400);
        }
        return _json({'accessToken': 'a2', 'refreshToken': 'r2', 'user': _user});
      }
      return _json(_user);
    });
    addTearDown(container.dispose);
    final auth = container.read(authControllerProvider.notifier);

    expect(await auth.changePassword('nope', 'new-pass-1'), 'Current password is incorrect');
    expect(await SessionStorage.getAccessToken(), 'a1');
    expect(await auth.changePassword('old-pass', 'new-pass-1'), isNull);
    expect(await SessionStorage.getAccessToken(), 'a2');
    expect(container.read(authControllerProvider).refreshToken, 'r2');
  });

  test('a failed delete keeps the user signed in', () async {
    var allow = false;
    final container = await _signedIn((req) async {
      if (req.url.path == '/api/auth/delete-account') {
        return allow ? _json({'message': 'ok'}) : _json({'error': 'You have a pending withdrawal.'}, 409);
      }
      return _json(_user);
    });
    addTearDown(container.dispose);
    final auth = container.read(authControllerProvider.notifier);

    expect(await auth.deleteAccount('pw'), 'You have a pending withdrawal.');
    expect(container.read(authControllerProvider).isAuthenticated, isTrue);
    allow = true;
    expect(await auth.deleteAccount('pw'), isNull);
    expect(container.read(authControllerProvider).isAuthenticated, isFalse);
    expect(await SessionStorage.getAccessToken(), isNull);
  });

  test('blocking waits for the server', () async {
    var up = false;
    final calls = <String>[];
    final container = await _signedIn((req) async {
      if (!req.url.path.endsWith('/block')) return _json(_user);
      calls.add(req.method);
      if (!up) return _json({'error': 'down'}, 500);
      return _json({
        'userId': 'u2',
        'userFullName': 'Bob',
        'status': req.method == 'POST' ? 'blocked' : 'notFollowing',
      });
    });
    addTearDown(container.dispose);
    final follows = container.read(followControllerProvider.notifier);
    final messages = <String>[];

    expect(await follows.blockUser('u2', onStatusNotify: messages.add), isFalse);
    expect(follows.getRelationship('u2').isBlocked, isFalse);
    up = true;
    expect(await follows.blockUser('u2', onStatusNotify: messages.add), isTrue);
    expect(follows.getRelationship('u2').isBlocked, isTrue);
    expect(await follows.unblockUser('u2', onStatusNotify: messages.add), isTrue);
    expect(follows.getRelationship('u2').isBlocked, isFalse);
    expect(calls, ['POST', 'POST', 'DELETE']);
    expect(messages.skip(1), ['Blocked Bob', 'Unblocked Bob']);
  });

  testWidgets('password screen shows the server error and stays open', (tester) async {
    final container = (await tester.runAsync(
      () => _signedIn((req) async => req.url.path == '/api/auth/change-password'
          ? _json({'error': 'Current password is incorrect'}, 400)
          : _json(_user)),
    ))!;
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ChangePasswordScreen()),
      ),
    );
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'wrong-pass');
    await tester.enterText(fields.at(1), 'new-pass-1');
    await tester.enterText(fields.at(2), 'new-pass-1');
    await tester.ensureVisible(find.text('Update Password'));
    await tester.tap(find.text('Update Password'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Current password is incorrect'), findsOneWidget);
    expect(find.byType(ChangePasswordScreen), findsOneWidget);
  });

  testWidgets('account screen shows the real join date', (tester) async {
    final container = (await tester.runAsync(() => _signedIn((_) async => _json(_user))))!;
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: AccountSettingsScreen()),
      ),
    );
    await tester.pump();
    expect(find.text('March 2025'), findsOneWidget);
  });
}
