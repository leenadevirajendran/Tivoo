import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/core/config/api_config.dart';
import 'package:tivoo/features/home/domain/models/live_stream_card_model.dart';
import 'package:tivoo/features/home/presentation/widgets/home_grid_stream_card.dart';

void main() {
  test('ApiConfig.resolveMediaUrl resolves relative backend paths', () {
    expect(
      ApiConfig.resolveMediaUrl('/media/live_covers/abc.jpg'),
      '${ApiConfig.baseUrl}/media/live_covers/abc.jpg',
    );
    expect(
      ApiConfig.resolveMediaUrl('https://cdn.example.com/a.jpg'),
      'https://cdn.example.com/a.jpg',
    );
    expect(ApiConfig.resolveMediaUrl('  '), '');
  });

  testWidgets('HomeGridStreamCard displays real name, viewers, and avoids demo image fallback',
      (WidgetTester tester) async {
    const stream = LiveStreamCardModel(
      id: 'room-123',
      userId: 'user-123',
      streamerName: 'arjun_live',
      streamerBio: 'Music Session',
      streamTitle: 'Acoustic Night',
      viewersCount: '42',
      diamondsCount: '10',
      category: 'Music',
    );

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 220,
              height: 300,
              child: HomeGridStreamCard(stream: stream),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('arjun_live'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('Acoustic Night'), findsOneWidget);
    expect(find.text('Leena'), findsNothing);
    // Uses monogram fallback instead of hardcoded demo AppAssets.status1 Image.asset
    expect(find.byType(Image), findsNothing);
  });
}
