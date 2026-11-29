// CI check: how many of your books the combined ISBN lookup finds.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'package:kosha_library/services/isbn_sources.dart';

Future<void> main() async {
  final books = (jsonDecode(File('tool/sample_books.json').readAsStringSync()) as List)
      .where((b) => IsbnSources.digits('${b['isbn'] ?? ''}').length >= 10)
      .toList();
  final pick = [for (var i = 0; i < books.length; i += (books.length ~/ 25).clamp(1, 99)) books[i]].take(25).toList();
  var found = 0;
  final bySource = <String, int>{};
  for (final b in pick) {
    final h = await IsbnSources.lookup('${b['isbn']}');
    if (h != null) {
      found++;
      bySource[h.source] = (bySource[h.source] ?? 0) + 1;
    }
    print('ISBN ${b['isbn']} (${b['t']}) -> ${h == null ? 'NOT FOUND' : '"${h.title}" by ${h.author} · ${h.pages ?? '?'} p · ${h.source}${h.cover.isNotEmpty ? ' · cover' : ''}'}');
  }
  print('TOTAL found $found of ${pick.length} · first answer from: $bySource');
}
// run 2
