import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/features/profile/domain/models/user_profile_model.dart';
import 'package:tivoo/features/profile/presentation/controllers/profile_controller.dart';
import 'package:tivoo/features/profile/presentation/screens/profile_screen.dart';

ProviderScope _wrapProfile(UserProfileModel profile) {
  return ProviderScope(
    overrides: [
      profileControllerProvider.overrideWith((ref) {
        final ctrl = ProfileController(ref, autoFetch: false);
        ctrl.setProfile(profile);
        return ctrl;
      }),
    ],
    child: const MaterialApp(home: ProfileScreen()),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  final serverProfile = UserProfileModel(
    id: 'u1',
    name: 'Leena',
    username: 'leena_live',
    bio: 'Streaming live music',
    aboutMe: '',
    category: 'Music',
    links: const ['https://tivoo.app'],
    avatarUrl: '',
    coverBackgroundUrl: '',
    postsCount: 3,
    followingCount: 15,
    followersCount: '24',
    followersCountNum: 24,
    likesCount: '88',
    likesCountNum: 88,
    liveStreamsCount: 1,
    totalViews: '200',
    posts: const [],
  );

  testWidgets('ProfileScreen renders VIP Gold theme and server profile data without mock values',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrapProfile(serverProfile));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
    expect(find.byIcon(Icons.settings_rounded), findsOneWidget);

    expect(find.text('leena_live'), findsOneWidget);
    expect(find.text('Leena'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Streaming live music'), findsOneWidget);
    expect(find.text('https://tivoo.app'), findsOneWidget);

    expect(find.text('3'), findsOneWidget);
    // The stats label and the Posts tab above the grid.
    expect(find.text('Posts'), findsNWidgets(2));
    expect(find.text('24'), findsOneWidget);
    expect(find.text('Followers'), findsOneWidget);
    expect(find.text('15'), findsOneWidget);
    expect(find.text('Following'), findsOneWidget);
    expect(find.text('88'), findsOneWidget);
    expect(find.text('Likes'), findsOneWidget);

    // Ensure old mock values are gone
    expect(find.text('Rohit_Rajdhani66'), findsNothing);
    expect(find.text('4.7K'), findsNothing);
    expect(find.text('53.1K'), findsNothing);

    expect(find.text('Edit Profile'), findsOneWidget);
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('Drafts'), findsWidgets);
  });

  testWidgets('ProfileScreen renders without overflow on compact 320px phone',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320 * 2, 640 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrapProfile(serverProfile));
    await tester.pumpAndSettle();

    expect(find.text('leena_live'), findsOneWidget);
    expect(find.text('Edit Profile'), findsOneWidget);
  });

  testWidgets('ProfileScreen renders without overflow on 800px tablet',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800 * 2, 1280 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_wrapProfile(serverProfile));
    await tester.pumpAndSettle();

    expect(find.text('leena_live'), findsOneWidget);
  });
}
