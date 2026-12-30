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
import 'package:tivoo/features/reports/data/report_api.dart';
import 'package:tivoo/features/reports/presentation/report_sheet.dart';

void main() {
  late List<http.Request> sent;
  late int reportStatus;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SessionStorage.updateTokens(accessToken: 'test_token', refreshToken: 'r');
    sent = [];
    reportStatus = 201;
  });

  Future<bool?> open(WidgetTester tester) async {
    final client = MockClient((req) async {
      sent.add(req);
      if (req.url.path == '/api/reports') {
        return reportStatus == 201
            ? http.Response(jsonEncode({'id': 'r1', 'status': 'open'}), 201)
            : http.Response(jsonEncode({'error': "You can't report yourself or your own content."}), 400);
      }
      if (req.url.path.endsWith('/block')) {
        return http.Response(jsonEncode({'userId': 'u_bala', 'status': 'blocked', 'isBlocked': true}), 200);
      }
      return http.Response('{}', 404);
    });
    bool? result;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((ref) {
          final auth = AuthController(ref, httpClient: client, autoRestore: false);
          auth.state = const AuthState(isAuthenticated: true, accessToken: 'test_token');
          return auth;
        }),
        followControllerProvider.overrideWith((ref) => FollowController(ref, client)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await ReportSheet.show(
                  context,
                  targetType: ReportTarget.reel,
                  targetId: 'v1',
                  title: 'Report reel',
                  userId: 'u_bala',
                  username: 'bala',
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('pick a reason, add details, send, then block', (tester) async {
    await open(tester);
    expect(find.text('Report reel'), findsOneWidget);
    await tester.tap(find.byKey(const Key('report_reason_scam')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('report_details')), 'asks for money');
    await tester.tap(find.byKey(const Key('report_submit')));
    await tester.pumpAndSettle();

    final report = sent.firstWhere((r) => r.url.path == '/api/reports');
    expect(report.method, 'POST');
    expect(jsonDecode(report.body),
        {'targetType': 'reel', 'targetId': 'v1', 'reason': 'scam', 'details': 'asks for money'});
    expect(report.headers['Authorization'], 'Bearer test_token');
    expect(find.text('Thanks for letting us know'), findsOneWidget);

    await tester.tap(find.byKey(const Key('report_block')));
    await tester.pumpAndSettle();
    expect(sent.any((r) => r.url.path.endsWith('/u_bala/block') && r.method == 'POST'), isTrue);
    expect(find.text('Blocked'), findsOneWidget);
  });

  testWidgets('a refused report shows the server message and stays open', (tester) async {
    reportStatus = 400;
    await open(tester);
    await tester.tap(find.byKey(const Key('report_reason_spam')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('report_submit')));
    await tester.pumpAndSettle();
    expect(find.text("You can't report yourself or your own content."), findsOneWidget);
    expect(find.byKey(const Key('report_submit')), findsOneWidget);
  });
}
