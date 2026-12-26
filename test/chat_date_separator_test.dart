import 'package:chat_connect/features/chats/presentation/widgets/chat_date_separator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatChatDateLabel', () {
    final now = DateTime(2026, 12, 24, 15, 30);

    test('returns Today for same calendar day', () {
      expect(formatChatDateLabel(DateTime(2026, 12, 24, 0, 1), now: now), 'Today');
      expect(formatChatDateLabel(DateTime(2026, 12, 24, 23, 59), now: now), 'Today');
    });

    test('returns Yesterday for previous calendar day', () {
      expect(
        formatChatDateLabel(DateTime(2026, 12, 23, 23, 59), now: now),
        'Yesterday',
      );
      expect(
        formatChatDateLabel(DateTime(2026, 12, 23, 0, 0), now: now),
        'Yesterday',
      );
    });

    test('returns day and short month for earlier dates in the same year', () {
      expect(formatChatDateLabel(DateTime(2026, 12, 12, 9, 0), now: now), '12 Dec');
      expect(formatChatDateLabel(DateTime(2026, 1, 5, 18, 0), now: now), '5 Jan');
    });

    test('includes year for dates in a different year', () {
      expect(
        formatChatDateLabel(DateTime(2025, 12, 12, 9, 0), now: now),
        '12 Dec 2025',
      );
    });
  });

  group('isSameCalendarDay', () {
    test('returns true for same day and false for different days', () {
      expect(
        isSameCalendarDay(
          DateTime(2026, 12, 24, 1, 0),
          DateTime(2026, 12, 24, 22, 30),
        ),
        isTrue,
      );
      expect(
        isSameCalendarDay(
          DateTime(2026, 12, 23, 23, 59),
          DateTime(2026, 12, 24, 0, 0),
        ),
        isFalse,
      );
    });
  });

  group('ChatDateSeparator', () {
    testWidgets('renders label for inline and sticky variants', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ChatDateSeparator(label: 'Today'),
                ChatDateSeparator(label: '12 Dec', isSticky: true),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Today'), findsOneWidget);
      expect(find.text('12 Dec'), findsOneWidget);
    });
  });

  group('ScrollToBottomButton', () {
    testWidgets('renders badge count and invokes onPressed when tapped', (tester) async {
      var tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScrollToBottomButton(
              visible: true,
              unreadCount: 5,
              onPressed: () => tapped = true,
            ),
          ),
        ),
      );

      expect(find.text('5'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      expect(tapped, isTrue);
    });

    testWidgets('caps badge count at 99+', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScrollToBottomButton(
              visible: true,
              unreadCount: 150,
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.text('99+'), findsOneWidget);
    });

    testWidgets('hides badge when unreadCount is 0', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScrollToBottomButton(
              visible: true,
              unreadCount: 0,
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.text('0'), findsNothing);
    });
  });
}
