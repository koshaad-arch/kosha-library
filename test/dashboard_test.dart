// Checks that the Shelf dashboard tiles follow every change to the library.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kosha_library/models/book.dart';
import 'package:kosha_library/screens/history_screen.dart';
import 'package:kosha_library/screens/shelf_screen.dart';
import 'package:kosha_library/services/library_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

String tile(WidgetTester t, String label) {
  final col = find.ancestor(of: find.text(label), matching: find.byType(Column)).first;
  final texts = t.widgetList<Text>(find.descendant(of: col, matching: find.byType(Text))).map((x) => x.data ?? '').toList();
  return texts[0].split(' ').last; // "📚 2" → "2"
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('dashboard counts follow adds, removes and status changes', (t) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore()
      ..loaded = true
      ..showCovers = false
      ..tilesExpanded = true;
    final a = Book(id: 'a', title: 'Alpha', author: 'X', pages: 100);
    final b = Book(id: 'b', title: 'Beta', author: 'Y', pages: 200, status: ReadStatus.read, end: DateTime.now());
    store.add(a);
    store.add(b);
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: store,
      child: const MaterialApp(home: Scaffold(body: ShelfScreen(home: true))),
    ));
    await t.pump(const Duration(seconds: 1));

    void expectTiles(String step, Map<String, String> want) {
      for (final e in want.entries) {
        final got = tile(t, e.key);
        // ignore: avoid_print
        print('DASH $step · ${e.key} = $got (want ${e.value})');
        expect(got, e.value, reason: '$step: ${e.key}');
      }
    }

    expectTiles('start', {'books owned': '2', 'books read': '1', 'reading now': '0', 'owned, not read': '1', 'pages read': '200'});

    store.setStatus(a, ReadStatus.reading);
    await t.pump(const Duration(seconds: 1));
    expectTiles('Alpha → reading', {'reading now': '1', 'owned, not read': '0'});

    store.setStatus(a, ReadStatus.dnf);
    await t.pump(const Duration(seconds: 1));
    expectTiles('Alpha → DNF', {'reading now': '0', 'owned, not read': '0', 'books read': '1', 'did not finish': '1', 'want to read': '0'});

    store.setStatus(a, ReadStatus.read);
    await t.pump(const Duration(seconds: 1));
    expectTiles('Alpha → read', {'books read': '2', 'pages read': '300'});

    store.setStatus(a, ReadStatus.tbr);
    await t.pump(const Duration(seconds: 1));
    expectTiles('Alpha → want to read', {'books read': '1', 'owned, not read': '1', 'pages read': '200', 'want to read': '1', 'did not finish': '0'});

    store.add(Book(id: 'c', title: 'Gamma', author: 'Z'));
    await t.pump(const Duration(seconds: 1));
    expectTiles('add Gamma', {'books owned': '3', 'owned, not read': '2'});

    store.add(Book(id: 'w', title: 'Wish', author: 'Q', own: 'wish'));
    await t.pump(const Duration(seconds: 1));
    expectTiles('add wishlist book', {'books owned': '3', 'on the wishlist': '1'});

    store.remove(store.byId('c')!);
    await t.pump(const Duration(seconds: 1));
    expectTiles('remove Gamma', {'books owned': '2', 'owned, not read': '1'});
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('reading history has a tab per year', (t) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore()
      ..loaded = true
      ..showCovers = false;
    store.add(Book(id: '1', title: 'Old one', author: 'A', status: ReadStatus.read, end: DateTime(2025, 5, 2), pages: 200));
    store.add(Book(id: '2', title: 'December read', author: 'B', status: ReadStatus.read, end: DateTime(2026, 12, 30), pages: 300, rating: 4));
    store.add(Book(id: '3', title: 'November read', author: 'C', status: ReadStatus.read, end: DateTime(2026, 11, 3)));
    store.add(Book(id: '4', title: 'No date read', author: 'D', status: ReadStatus.read));
    store.add(Book(id: '5', title: 'Unread', author: 'E'));
    store.add(Book(id: '6', title: 'Dated but not marked', author: 'F', end: DateTime(2026, 12, 12)));
    store.add(Book(id: '7', title: 'Gave up', author: 'G', status: ReadStatus.dnf, end: DateTime(2026, 12, 1)));
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: store,
      child: const MaterialApp(home: HistoryScreen(year: '2026')),
    ));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('2026 · 3'), findsOneWidget); // includes the dated one, not the DNF
    expect(find.textContaining('finish date but'), findsOneWidget);
    expect(find.text('Gave up'), findsNothing);
    expect(find.text('2025 · 1'), findsOneWidget);
    expect(find.text('No date · 1'), findsOneWidget);
    expect(find.text('December'), findsOneWidget);
    expect(find.text('November'), findsOneWidget);
    expect(find.text('Unread'), findsNothing);
    // ignore: avoid_print
    print('HISTORY ok');
    await t.pump(const Duration(seconds: 2));
  });
}
