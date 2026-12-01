// CI check: build a monthly TBR from the bundled list's unread books.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:kosha_library/models/book.dart';
import 'package:kosha_library/services/tbr_planner.dart';

void main() {
  final all = (jsonDecode(File('tool/sample_books.json').readAsStringSync()) as List)
      .map((e) => Book.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();
  final pool = all.where((b) => b.status == ReadStatus.tbr).toList();
  final sw = Stopwatch()..start();
  final plan = TbrPlanner.plan(pool, perMonth: 7, start: DateTime(2026, 12));
  print('TBR time ${sw.elapsedMilliseconds} ms for ${pool.length} books');
  // stress: every book in the list, three times over, at each pace
  final big = [
    for (var r = 0; r < 3; r++)
      for (final b in all) Book.fromJson({...b.toJson(), 'id': '${b.id}-$r', 'status': 'tbr'}),
  ];
  for (final per in [2, 7, 15]) {
    sw.reset();
    final p = TbrPlanner.plan(big, perMonth: per);
    print('TBR stress ${big.length} books @ $per/month -> ${p.values.fold<int>(0, (s, v) => s + v.length)} planned in ${sw.elapsedMilliseconds} ms');
  }
  final byId = {for (final b in pool) b.id: b};
  var n = 0;
  for (final e in plan.entries) {
    n += e.value.length;
    print('TBR ${TbrPlanner.label(e.key)} (${e.value.length}): ${e.value.map((id) => byId[id]!.title).join(' | ')}');
  }
  final ids = plan.values.expand((v) => v).toList();
  print('TBR planned $n of ${pool.length} · ${plan.length} months · duplicates ${ids.length - ids.toSet().length}');
  // series order check
  final pos = {for (var i = 0; i < ids.length; i++) ids[i]: i};
  var bad = 0;
  for (final a in pool) {
    for (final b in pool) {
      final sa = TbrPlanner.seriesOf(a), sb = TbrPlanner.seriesOf(b);
      if (sa != null && sb != null && sa.$1 == sb.$1 && sa.$2 < sb.$2 && pos[a.id]! > pos[b.id]!) {
        bad++;
        print('TBR ORDER WRONG ${a.title} after ${b.title}');
      }
    }
  }
  print('TBR series order problems: $bad');
  for (final e in plan.entries) {
    for (final id in e.value) {
      final s = TbrPlanner.season(byId[id]!);
      if (s != null && s != TbrPlanner.dateOf(e.key).month) print('TBR SEASON WRONG ${byId[id]!.title} in ${e.key}');
    }
  }
}
