import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/core/theme.dart';
import 'package:optibook/data/sync_status.dart';
import 'package:optibook/widgets/common.dart';

import 'support/test_app.dart';

void main() {
  tearDown(WriteTracker.instance.reset);

  group('WriteTracker', () {
    test('counts writes until the server confirms them', () async {
      final tracker = WriteTracker.instance;
      final a = Completer<void>();
      final b = Completer<void>();
      tracker.track(a.future, 'Bill INV-0001');
      tracker.track(b.future, 'Customer Ramesh');
      expect(tracker.pending, 2);
      a.complete();
      await Future<void>.delayed(Duration.zero);
      expect(tracker.pending, 1);
      b.complete();
      await Future<void>.delayed(Duration.zero);
      expect(tracker.pending, 0);
    });

    test('reports a refused write in plain words', () async {
      final tracker = WriteTracker.instance;
      final failures = <WriteFailure>[];
      final sub = tracker.failures.listen(failures.add);
      addTearDown(sub.cancel);
      tracker.track(Future<void>.error(FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied')), 'Bill INV-0042');
      await Future<void>.delayed(Duration.zero);
      expect(tracker.pending, 0);
      expect(failures.single.message, startsWith('Bill INV-0042 wasn’t saved'));
      expect(failures.single.message, contains('undone on this phone'));
    });

    test('writes from before a sign-out no longer count', () async {
      final tracker = WriteTracker.instance;
      final old = Completer<void>();
      tracker.track(old.future, 'Bill INV-0001');
      tracker.reset();
      expect(tracker.pending, 0);
      old.complete();
      await Future<void>.delayed(Duration.zero);
      expect(tracker.pending, 0, reason: 'must not go negative or change');
    });
  });

  testWidgets('Leaving a form with changes asks before discarding', (tester) async {
    final router = await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    router.push('/customers/new');
    await tester.pumpAndSettle();

    // No changes yet: Back just leaves.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('New customer'), findsNothing);

    router.push('/customers/new');
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Full name *'), 'Anita Rao');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);

    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Anita Rao'), findsOneWidget, reason: 'still on the form, text kept');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('New customer'), findsNothing);
  });

  testWidgets('Demo mode shows a sample-data banner', (tester) async {
    await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^Sample data. Nothing you add is kept')), findsOneWidget);
  });

  testWidgets('The sync chip appears only while changes wait', (tester) async {
    await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    final write = Completer<void>();
    WriteTracker.instance.track(write.future, 'Bill INV-0009');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('1 waiting'), findsNothing, reason: 'a quick online save must not flash the chip');

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('1 waiting'), findsOneWidget);

    write.complete();
    await tester.pumpAndSettle();
    expect(find.text('1 waiting'), findsNothing);
  });

  group('detail pages', () {
    Future<void> pump(WidgetTester tester, AsyncValue<String?> value) => tester.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (_) => detailPage<String>(
              value: value,
              notFound: 'Bill not found',
              icon: Icons.search_off,
              builder: (s) => Text('Loaded $s'),
            ),
          ),
        ));

    testWidgets('show a placeholder while loading, not "not found"', (tester) async {
      await pump(tester, const AsyncLoading());
      expect(find.byType(DetailSkeletonPage), findsOneWidget);
      expect(find.text('Bill not found'), findsNothing);
    });

    testWidgets('say "not found" only once loaded', (tester) async {
      await pump(tester, const AsyncData(null));
      expect(find.text('Bill not found'), findsOneWidget);
      await pump(tester, const AsyncData('INV-1'));
      expect(find.text('Loaded INV-1'), findsOneWidget);
    });

    testWidgets('explain errors in plain words', (tester) async {
      await pump(tester, AsyncError(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'), StackTrace.empty));
      expect(find.textContaining('No internet connection'), findsOneWidget);
    });
  });
}
