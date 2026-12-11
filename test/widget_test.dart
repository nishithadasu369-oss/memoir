// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoir/main.dart';

void main() {
  test('daily highlights use other dates and stay stable for the day', () {
    final today = DateTime(2026, 12, 11);
    final memories = [
      _memory('today', '2026-12-11'),
      _memory('anniversary', '2025-12-11'),
      _memory('day-1', '2026-12-10'),
      _memory('day-2', '2026-12-09'),
      _memory('day-3', '2026-12-08'),
      _memory('day-4', '2026-12-07'),
    ];

    final highlights = selectDailyMemoryHighlights(memories, today);

    expect(highlights, hasLength(1));
    expect(highlights.any((memory) => memory.id == 'today'), isFalse);
    expect(
      highlights,
      selectDailyMemoryHighlights(memories, today),
    );
  });

  test('Memory supports multiple photos and keeps the first-path field', () {
    final memory = Memory(
      id: 'memory-1',
      title: 'A day out',
      body: 'A lovely day.',
      date: '2026-12-11',
      emotion: 'Happy',
      people: '',
      location: '',
      photoPaths: ['/photos/one.jpg', '/photos/two.jpg'],
    );

    final restored = Memory.fromMap(memory.toMap());
    expect(restored.photoPaths, ['/photos/one.jpg', '/photos/two.jpg']);
    expect(restored.photoPath, '/photos/one.jpg');
  });

  test('Memory reads legacy single-photo records', () {
    final memory = Memory.fromMap({
      'id': 'memory-legacy',
      'title': 'Old memory',
      'body': 'A saved moment.',
      'date': '2026-12-11',
      'emotion': 'Grateful',
      'people': '',
      'location': '',
      'photoPath': '/photos/legacy.jpg',
      'photoPaths': null,
    });

    expect(memory.photoPaths, ['/photos/legacy.jpg']);
  });

  testWidgets('Memoir app loads', (WidgetTester tester) async {
    await tester.pumpWidget(const MemoirApp());
    await tester.pump();

    expect(find.text('MEMOIR'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.text('A new memory'), findsOneWidget);
  });
}

Memory _memory(String id, String date) => Memory(
      id: id,
      title: id,
      body: '',
      date: date,
      emotion: '',
      people: '',
      location: '',
    );
