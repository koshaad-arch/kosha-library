// Checks that the Shelf dashboard tiles follow every change to the library.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kosha_library/models/book.dart';
import 'package:kosha_library/ebook/ebook_store.dart';
import 'package:kosha_library/screens/book_detail_screen.dart';
import 'package:kosha_library/screens/history_screen.dart';
import 'package:kosha_library/screens/shelf_screen.dart';
import 'package:kosha_library/services/library_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The count under a Library tab label, e.g. "To read" → "2".
String tabCount(WidgetTester t, String label) {
  final col = find.ancestor(of: find.text(label), matching: find.byType(Column)).first;
  final texts = t.widgetList<Text>(find.descendant(of: col, matching: find.byType(Text))).map((x) => x.data ?? '').toList();
  return texts[1];
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('library tabs and filter panel follow every change', (t) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore()
      ..loaded = true
      ..showCovers = false;
    final a = Book(id: 'a', title: 'Alpha', author: 'X', pages: 100);
    final b = Book(id: 'b', title: 'Beta', author: 'Y', pages: 200, status: ReadStatus.read, end: DateTime.now());
    store.add(a);
    store.add(b);
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: store,
      child: const MaterialApp(home: Scaffold(body: ShelfScreen())),
    ));
    await t.pump(const Duration(seconds: 1));

    Future<void> expectTabs(String step, Map<String, String> want) async {
      await t.pump(const Duration(seconds: 1));
      for (final e in want.entries) {
        final got = tabCount(t, e.key);
        // ignore: avoid_print
        print('LIB $step · ${e.key} = $got (want ${e.value})');
        expect(got, e.value, reason: '$step: ${e.key}');
      }
    }

    await expectTabs('start', {'All': '2', 'To read': '1', 'Reading': '0', 'Read': '1'});
    store.setStatus(a, ReadStatus.reading);
    await expectTabs('Alpha → reading', {'To read': '0', 'Reading': '1'});
    store.setStatus(a, ReadStatus.dnf);
    await expectTabs('Alpha → DNF', {'All': '2', 'Reading': '0', 'Read': '1', 'To read': '0'});
    store.setStatus(a, ReadStatus.read);
    await expectTabs('Alpha → read', {'Read': '2'});
    store.setStatus(a, ReadStatus.tbr);
    store.add(Book(id: 'w', title: 'Wish', author: 'Q', own: 'wish'));
    store.add(Book(id: 'k', title: 'Kindle one', author: 'K', format: 'Kindle'));
    await expectTabs('add wish + kindle', {'All': '4', 'To read': '3'});

    // the status tab narrows the list; the Filter panel narrows every tab
    store.setStatusTab('tbr');
    await t.pump(const Duration(seconds: 1));
    expect(store.filtered.length, 3);
    store.setGroup('format', 'digital');
    await expectTabs('Kindle filter', {'All': '1', 'To read': '1', 'Read': '0'});
    expect(find.text('Kindle & e-books'), findsOneWidget); // removable chip
    expect(store.panelFilters, ['digital']);
    store.removePanelFilter('digital');
    store.setGroup('own', 'wish');
    await expectTabs('Wishlist filter', {'All': '1', 'To read': '1'});
    expect(store.statusTab, 'tbr');
    store.clearPanel();
    await expectTabs('cleared', {'All': '4'});
    expect(store.statusTab, 'tbr');
    store.remove(store.byId('k')!);
    await expectTabs('remove Kindle one', {'All': '3', 'To read': '2'});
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

  testWidgets('book page has Reading, My notes and Details tabs', (t) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore()
      ..loaded = true
      ..showCovers = false;
    store.add(Book(id: 'r', title: 'Crave Me', author: 'Jenn Plummer', pages: 380, status: ReadStatus.reading, review: 'Loved it'));
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: store),
        ChangeNotifierProvider(create: (_) => EbookStore()),
      ],
      child: const MaterialApp(home: BookDetailScreen(bookId: 'r')),
    ));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Status'), findsOneWidget); // Reading tab
    expect(find.text('Dates'), findsOneWidget);
    await t.tap(find.text('My notes'));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    expect(find.text('Your rating'), findsOneWidget);
    expect(find.text('My review'), findsOneWidget);
    await t.tap(find.text('Details'));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    expect(find.text('Do you own it?'), findsOneWidget);
    // ignore: avoid_print
    print('BOOKPAGE tabs ok');
    await t.pump(const Duration(seconds: 2));
  });
}
