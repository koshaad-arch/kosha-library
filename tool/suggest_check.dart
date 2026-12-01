// CI check: suggestions from the bundled list for each mood.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:kosha_library/models/book.dart';
import 'package:kosha_library/services/suggester.dart';

void main() {
  final all = (jsonDecode(File('tool/sample_books.json').readAsStringSync()) as List)
      .map((e) => Book.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();
  final pool = all.where((b) => b.status == ReadStatus.tbr).toList();
  for (final m in Mood.values) {
    final sw = Stopwatch()..start();
    final r = Suggester.suggest(candidates: pool, library: all, mood: m, seed: 1);
    print('SUGGEST ${m.name} (${sw.elapsedMilliseconds} ms): ${r.map((s) => '${s.book.title} [${s.why.join('; ')}]').join(' | ')}');
  }
  final k = Suggester.suggest(candidates: pool, library: all, kids: true, seed: 1);
  print('SUGGEST kids: ${k.map((s) => s.book.title).join(' | ')}');
  final q = Suggester.suggest(candidates: pool, library: all, length: Length.quick, seed: 1);
  print('SUGGEST quick: ${q.map((s) => s.book.title).join(' | ')}');
}
