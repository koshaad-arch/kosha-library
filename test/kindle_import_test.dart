// Checks the Kindle library list import (tab-separated, as pasted from a sheet).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kosha_library/models/book.dart';
import 'package:kosha_library/services/library_store.dart';
import 'package:kosha_library/services/tbr_planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Kindle library import', () async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore()..loaded = true;
    store.add(Book(id: 'p1', title: 'How to Stop Worrying and Start Living', author: 'Dale Carnegie'));
    final rows = LibraryStore.tableMaps(File('tool/kindle_library.tsv').readAsStringSync());
    expect(LibraryStore.isKindleLibrary(rows), true);
    final msg = store.importKindleLibrary(rows);
    // ignore: avoid_print
    print('KINDLE $msg');
    for (final b in store.books) {
      // ignore: avoid_print
      print('KINDLE ${b.title} | ${b.subtitle} | ${b.author} | ${b.genre} | ${b.own} | ${b.status.name} | ${b.format} | '
          '${b.asin} | ${b.added.toIso8601String().substring(0, 10)} | ${b.moods.join(",")} | series ${TbrPlanner.seriesOf(b)}');
    }
    expect(store.books.length, 10); // 9 new + the paperback, which gets its Kindle link
    final p = store.byId('p1')!;
    expect(p.asin, 'B08N6P2MVG');
    expect(p.own, 'own');
    final h = store.books.firstWhere((b) => b.title == 'Haunting Adeline');
    expect(h.own, 'ku');
    expect(h.author, 'H. D. Carlton');
    expect(store.books.firstWhere((b) => b.title.startsWith('Bossed')).status, ReadStatus.read);
    expect(TbrPlanner.seriesOf(store.books.firstWhere((b) => b.title == 'Unravel Me'))?.$2, 1);
    expect(TbrPlanner.seriesOf(store.books.firstWhere((b) => b.title == 'Crave Me'))?.$2, 2);
    // several filters at once
    store.toggleFilter('ku');
    store.toggleFilter('tbr');
    expect(store.filtered.length, 7);
    store.toggleFilter('all');
    store.toggleFilter('read');
    store.toggleFilter('digital');
    expect(store.filtered.map((b) => b.title).toList(), ['Bossed By The Grumpy Pixie']);
    store.toggleFilter('physical'); // digital OR physical
    expect(store.filtered.length, 1);
    store.toggleFilter('digital');
    expect(store.filtered.length, 0);
    store.toggleFilter('all');
    store.toggleFilter('tbr');
    store.toggleFilter('reading'); // want to read OR reading
    expect(store.filtered.length, 9);
    // bulk change
    store.toggleFilter('all');
    store.toggleFilter('ku');
    store.setStatusAll(store.filtered, ReadStatus.read);
    expect(store.books.where((b) => b.isKu && b.status == ReadStatus.read).length, 8);
    // ignore: avoid_print
    print('KINDLE filters ok');
    await Future.delayed(const Duration(seconds: 1));
  });
}
