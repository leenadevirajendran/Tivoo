import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/explore/domain/models/post_comment.dart';
import 'package:tivoo/features/profile/presentation/open_user_profile.dart';
import 'package:tivoo/features/profile/presentation/widgets/profile_luxe_sections.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  test('comments keep the commenter account id', () {
    final c = PostComment.fromJson({
      'id': 'c1',
      'userId': 'user-42',
      'authorName': 'sapna_here',
      'text': 'hi',
    });
    expect(c.authorId, 'user-42');
    expect(c.copyWith(likes: 3).authorId, 'user-42');
  });

  testWidgets('openUserProfile does nothing without an account id', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(_wrap(Builder(builder: (c) {
      ctx = c;
      return const Text('home');
    })));
    await openUserProfile(ctx, userId: '  ', username: 'someone');
    await tester.pump();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('header shows the tick and level only when known', (tester) async {
    await tester.pumpWidget(_wrap(ProfileIdentityHeader(
      username: 'sapna_here',
      avatarAsset: '',
      onAvatarCamera: () {},
    )));
    expect(find.byIcon(Icons.verified_rounded), findsNothing);
    expect(find.textContaining('Lv '), findsNothing);

    await tester.pumpWidget(_wrap(ProfileIdentityHeader(
      username: 'sapna_here',
      avatarAsset: '',
      onAvatarCamera: () {},
      isVerified: true,
      level: 3,
    )));
    expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
    expect(find.text('Lv 3'), findsOneWidget);
  });

  testWidgets('posts grid shows a Posts tab and loading tiles', (tester) async {
    await tester.pumpWidget(_wrap(SingleChildScrollView(
      child: ProfileContentPanel(videos: const [], isLoading: true, onOpen: (_) {}),
    )));
    expect(find.text('Posts'), findsOneWidget);
    expect(find.text('No videos yet'), findsNothing);
  });
}
