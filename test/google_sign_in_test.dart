import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/features/auth/presentation/controllers/auth_controller.dart';

/// Stands in for the phone's Google account picker.
class _FakeGoogle extends GoogleSignInPlatform {
  GoogleSignInException? fail;
  String? serverClientId;

  @override
  Future<void> init(InitParameters params) async => serverClientId = params.serverClientId;

  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) async {
    if (fail != null) throw fail!;
    return const AuthenticationResults(
      user: GoogleSignInUserData(email: 'meera@gmail.com', id: 'g-1'),
      authenticationTokens: AuthenticationTokenData(idToken: 'google-proof-123'),
    );
  }

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) =>
      null;
  @override
  bool supportsAuthenticate() => true;
  @override
  bool authorizationRequiresUserInteraction() => false;
  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async =>
      null;
  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async =>
      null;
  @override
  Future<void> signOut(SignOutParams params) async {}
  @override
  Future<void> disconnect(DisconnectParams params) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final google = _FakeGoogle();
  GoogleSignInPlatform.instance = google;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    google.fail = null;
  });

  AuthController controllerWith(MockClient client) {
    late AuthController auth;
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(
          (ref) => auth = AuthController(ref, httpClient: client, autoRestore: false),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(authControllerProvider);
    return auth;
  }

  test('Google proof goes to the server, and its answer signs the user in', () async {
    final sent = <Map<String, dynamic>>[];
    final auth = controllerWith(MockClient((req) async {
      expect(req.url.path, '/api/auth/google');
      sent.add(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response(
        jsonEncode({
          'accessToken': 'a.b.c',
          'refreshToken': 'r-1',
          'user': {'id': 'u1', 'name': 'Meera', 'username': 'meera', 'email': 'meera@gmail.com'},
        }),
        200,
      );
    }));

    expect(await auth.signInWithGoogle(), isTrue);
    expect(sent.single['idToken'], 'google-proof-123');
    expect(google.serverClientId, endsWith('.apps.googleusercontent.com'));
    expect(auth.state.isAuthenticated, isTrue);
    expect(auth.state.errorMessage, isNull);
  });

  test('closing the account picker is not an error and calls no server', () async {
    google.fail = const GoogleSignInException(code: GoogleSignInExceptionCode.canceled);
    var calls = 0;
    final auth = controllerWith(MockClient((_) async {
      calls++;
      return http.Response('{}', 200);
    }));

    expect(await auth.signInWithGoogle(), isFalse);
    expect(auth.state.errorMessage, isNull);
    expect(auth.state.isLoading, isFalse);
    expect(calls, 0);
  });

  test('a refused proof shows the server message', () async {
    final auth = controllerWith(MockClient((_) async => http.Response(
          jsonEncode({'detail': 'Google sign-in failed. Please try again.'}),
          401,
        )));

    expect(await auth.signInWithGoogle(), isFalse);
    expect(auth.state.isAuthenticated, isFalse);
    expect(auth.state.errorMessage, 'Google sign-in failed. Please try again.');
  });
}
