import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/core/services/session_storage.dart';
import 'package:tivoo/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tivoo/features/auth/presentation/screens/login_screen.dart';
import 'package:tivoo/features/auth/presentation/screens/register_screen.dart';

String _makeJwt({required int expSecondsSinceEpoch}) {
  final header = base64Url.encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'));
  final payload = base64Url.encode(
    utf8.encode('{"sub":"user-1","exp":$expSecondsSinceEpoch}'),
  );
  return '$header.$payload.sig';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AuthController unit tests', () {
    test('restoreSession refreshes expired access token cleanly on restart',
        () async {
      final expiredJwt = _makeJwt(expSecondsSinceEpoch: 1000000);
      final freshJwt = _makeJwt(
        expSecondsSinceEpoch:
            DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + 3600,
      );

      await SessionStorage.saveSession(
        accessToken: expiredJwt,
        refreshToken: 'old_refresh_token_value',
        userJson: {
          'id': 'u1',
          'name': 'Test User',
          'username': 'testuser',
          'email': 'test@tivoo.live',
        },
      );

      final requests = <http.Request>[];
      final mockClient = MockClient((req) async {
        requests.add(req);
        expect(req.url.path, '/api/auth/refresh');
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['refreshToken'], 'old_refresh_token_value');
        return http.Response(
          jsonEncode({
            'accessToken': freshJwt,
            'refreshToken': 'new_refresh_token_value',
            'user': {
              'id': 'u1',
              'name': 'Test User',
              'username': 'testuser',
              'email': 'test@tivoo.live',
            },
          }),
          200,
        );
      });

      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(
            (ref) => AuthController(
              ref,
              httpClient: mockClient,
              autoRestore: false,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final restored =
          await container.read(authControllerProvider.notifier).restoreSession();

      expect(restored, isTrue);
      expect(requests.length, 1);
      final state = container.read(authControllerProvider);
      expect(state.isAuthenticated, isTrue);
      expect(state.accessToken, freshJwt);
      expect(state.refreshToken, 'new_refresh_token_value');
      expect(await SessionStorage.getAccessToken(), freshJwt);
      expect(
        await SessionStorage.getRefreshToken(),
        'new_refresh_token_value',
      );
    });

    test('restoreSession clears session when refresh token is rejected (401)',
        () async {
      final expiredJwt = _makeJwt(expSecondsSinceEpoch: 1000000);
      await SessionStorage.saveSession(
        accessToken: expiredJwt,
        refreshToken: 'revoked_refresh_token',
        userJson: {'id': 'u1', 'name': 'Test User', 'username': 'testuser'},
      );

      final mockClient = MockClient((req) async {
        return http.Response(
          jsonEncode({'detail': 'Refresh token has expired or was revoked'}),
          401,
        );
      });

      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(
            (ref) => AuthController(
              ref,
              httpClient: mockClient,
              autoRestore: false,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final restored =
          await container.read(authControllerProvider.notifier).restoreSession();

      expect(restored, isFalse);
      expect(container.read(authControllerProvider).isAuthenticated, isFalse);
      expect(await SessionStorage.getAccessToken(), isNull);
    });

    test('readable error messages for 401, 409, 422, 502 HTML, and offline',
        () async {
      int mode = 0;
      final mockClient = MockClient((req) async {
        switch (mode) {
          case 0:
            return http.Response(
              jsonEncode({'detail': 'Invalid email/username/phone or password'}),
              401,
            );
          case 1:
            return http.Response(
              jsonEncode({'detail': 'An account with this email already exists'}),
              409,
            );
          case 2:
            return http.Response(
              jsonEncode({
                'detail': [
                  {
                    'loc': ['body', 'newPassword'],
                    'msg': 'String should have at least 8 characters',
                  }
                ],
              }),
              422,
            );
          case 3:
            return http.Response('<html><body>502 Bad Gateway</body></html>', 502);
          case 4:
            throw const SocketException('Failed host lookup');
          default:
            throw TimeoutException('Timed out');
        }
      });

      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(
            (ref) => AuthController(
              ref,
              httpClient: mockClient,
              autoRestore: false,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final ctrl = container.read(authControllerProvider.notifier);

      mode = 0;
      expect(await ctrl.login('a@b.com', 'wrongpass'), isFalse);
      expect(
        container.read(authControllerProvider).errorMessage,
        'Invalid email/username/phone or password',
      );

      mode = 1;
      expect(
        await ctrl.register(
          name: 'User',
          username: 'user1',
          email: 'a@b.com',
          password: 'password123',
        ),
        isFalse,
      );
      expect(
        container.read(authControllerProvider).errorMessage,
        'An account with this email already exists',
      );

      mode = 2;
      expect(
        await ctrl.resetPassword(
          email: 'a@b.com',
          otp: '123456',
          newPassword: 'password123',
        ),
        isFalse,
      );
      expect(
        container.read(authControllerProvider).errorMessage,
        'Password must be at least 8 characters long.',
      );

      mode = 3;
      expect(await ctrl.login('a@b.com', 'password123'), isFalse);
      final serverErr = container.read(authControllerProvider).errorMessage!;
      expect(serverErr, isNot(contains('null')));
      expect(serverErr, isNot(contains('<html>')));

      mode = 4;
      expect(await ctrl.login('a@b.com', 'password123'), isFalse);
      expect(
        container.read(authControllerProvider).errorMessage,
        contains('No internet connection'),
      );

      mode = 5;
      expect(await ctrl.login('a@b.com', 'password123'), isFalse);
      expect(
        container.read(authControllerProvider).errorMessage,
        contains('timed out'),
      );
    });
  });

  group('Auth UI flows', () {
    testWidgets(
        'Forgot password sends OTP, starts 30s countdown, shows errors, resets password, returns to Login with message',
        (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);

      bool failOtpLookup = true;
      bool failResetCode = true;
      final recordedCalls = <Map<String, dynamic>>[];

      final mockClient = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        recordedCalls.add({'path': req.url.path, 'body': body});

        if (req.url.path == '/api/auth/email/send-otp') {
          if (failOtpLookup) {
            return http.Response(
              jsonEncode({'detail': 'No account found with that email address'}),
              404,
            );
          }
          return http.Response(jsonEncode({'message': 'OTP dispatched'}), 200);
        }

        if (req.url.path == '/api/auth/reset-password') {
          if (failResetCode) {
            return http.Response(
              jsonEncode({'detail': 'Incorrect OTP code. 4 attempt(s) remaining.'}),
              401,
            );
          }
          return http.Response(
            jsonEncode({'message': 'Password updated successfully.'}),
            200,
          );
        }

        return http.Response('{}', 404);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              (ref) => AuthController(
                ref,
                httpClient: mockClient,
                autoRestore: false,
              ),
            ),
          ],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.pump();

      // Verify phone login option is hidden on LoginScreen
      expect(find.text('Email or Username'), findsOneWidget);
      expect(find.textContaining('Phone Number'), findsNothing);
      expect(find.textContaining('Verify phone'), findsNothing);
      expect(find.textContaining('Tivoo5477@gmail.com'), findsNothing);

      // Navigate to Forgot Password
      await tester.tap(find.text('Forgot Password?'));
      await tester.pumpAndSettle();

      expect(find.text('Forgot Password'), findsOneWidget);

      // Enter unknown email -> shows server 404 error
      await tester.enterText(
        find.byType(TextField).first,
        'missing@tivoo.live',
      );
      await tester.tap(find.text('Send Code'));
      await tester.pumpAndSettle();

      expect(
        find.text('No account found with that email address'),
        findsOneWidget,
      );

      // Succeed on send-otp -> moves to code + password step with 30s countdown
      failOtpLookup = false;
      await tester.enterText(find.byType(TextField).first, 'user@tivoo.live');
      await tester.tap(find.text('Send Code'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Enter Reset Code'), findsOneWidget);
      expect(find.text('Resend code (30s)'), findsOneWidget);
      expect(recordedCalls.last['path'], '/api/auth/email/send-otp');
      expect(recordedCalls.last['body']['purpose'], 'reset_password');

      // Show/hide toggle works on New Password & Confirm New Password
      final fieldsBefore =
          tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(fieldsBefore[1].obscureText, isTrue);
      expect(fieldsBefore[2].obscureText, isTrue);

      await tester.tap(find.byIcon(Icons.visibility_off_outlined).first);
      await tester.pump();
      final fieldsAfter =
          tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(fieldsAfter[1].obscureText, isFalse);

      // Wrong OTP shows clear server error
      await tester.enterText(find.byType(TextField).at(0), '111111');
      await tester.enterText(find.byType(TextField).at(1), 'NewPass123!');
      await tester.enterText(find.byType(TextField).at(2), 'NewPass123!');
      await tester.tap(find.text('Reset Password'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('Incorrect OTP code. 4 attempt(s) remaining.'),
        findsOneWidget,
      );

      // Valid OTP succeeds and returns to Login with "Password changed"
      failResetCode = false;
      await tester.enterText(find.byType(TextField).at(0), '654321');
      await tester.tap(find.text('Reset Password'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(recordedCalls.last['path'], '/api/auth/reset-password');
      expect(recordedCalls.last['body'], {
        'channel': 'email',
        'target': 'user@tivoo.live',
        'otp': '654321',
        'newPassword': 'NewPass123!',
      });
      expect(find.text('Welcome Back'), findsOneWidget);
      expect(find.text('Password changed'), findsOneWidget);
    });

    testWidgets('Show/hide password toggles work on LoginScreen and RegisterScreen',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: LoginScreen())),
      );
      await tester.pump();

      final loginPwBefore =
          tester.widgetList<TextField>(find.byType(TextField)).elementAt(1);
      expect(loginPwBefore.obscureText, isTrue);

      await tester.tap(find.byIcon(Icons.visibility_off_outlined));
      await tester.pump();

      final loginPwAfter =
          tester.widgetList<TextField>(find.byType(TextField)).elementAt(1);
      expect(loginPwAfter.obscureText, isFalse);

      // Navigate to RegisterScreen and check both password & confirm toggles
      await tester.tap(find.text('Sign Up'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.byType(RegisterScreen), findsOneWidget);
      final regFieldsBefore =
          tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(regFieldsBefore[3].obscureText, isTrue);
      expect(regFieldsBefore[4].obscureText, isTrue);

      await tester.tap(find.byIcon(Icons.visibility_off_outlined).first);
      await tester.pump();
      final regFieldsAfter =
          tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(regFieldsAfter[3].obscureText, isFalse);
      expect(regFieldsAfter[4].obscureText, isTrue);
    });
  });
}
