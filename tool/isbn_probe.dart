// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

Future<(int, Map?)> j(String u) async {
  try {
    final r = await http.get(Uri.parse(u), headers: {'User-Agent': 'KoshasLibrary/1.0 (Android)'}).timeout(const Duration(seconds: 20));
    Map? m;
    try { m = jsonDecode(r.body) as Map; } catch (_) {}
    return (r.statusCode, m);
  } catch (e) {
    return (-1, null);
  }
}

Future<void> main() async {
  final books = (jsonDecode(File('tool/sample_books.json').readAsStringSync()) as List)
      .where((b) => (b['isbn'] ?? '').toString().length >= 10).toList();
  final pick = [for (var i = 0; i < books.length; i += (books.length ~/ 20).clamp(1, 99)) books[i]].take(20);
  final tally = <String, int>{};
  for (final b in pick) {
    final isbn = b['isbn'].toString();
    final res = <String>[];
    final g1 = await j('https://www.googleapis.com/books/v1/volumes?q=isbn:$isbn');
    final g1n = (g1.$2?['totalItems'] ?? 0) as int;
    res.add('G ${g1.$1}/${g1n}${g1.$1 != 200 ? ' ${jsonEncode(g1.$2?['error']?['message'] ?? '').substring(0, 0)}' : ''}');
    final g2 = await j('https://www.googleapis.com/books/v1/volumes?q=isbn:$isbn&country=IN');
    res.add('G-IN ${g2.$1}/${g2.$2?['totalItems'] ?? 0}');
    final o1 = await j('https://openlibrary.org/api/books?bibkeys=ISBN:$isbn&format=json&jscmd=data');
    res.add('OLapi ${o1.$1}/${o1.$2?.isNotEmpty == true ? 1 : 0}');
    final o2 = await j('https://openlibrary.org/search.json?isbn=$isbn&fields=title,author_name&limit=1');
    res.add('OLsearch ${o2.$1}/${o2.$2?['numFound'] ?? 0}');
    final o3 = await j('https://openlibrary.org/isbn/$isbn.json');
    res.add('OLisbn ${o3.$1}');
    for (final r in res) {
      final ok = RegExp(r' 200/[1-9]| 200$').hasMatch(' $r');
      if (ok) tally[r.split(' ').first] = (tally[r.split(' ').first] ?? 0) + 1;
    }
    print('ISBN $isbn ${b['t']} :: ${res.join(' | ')}');
    if (g1.$1 != 200) print('   google said: ${g1.$2?['error']?['message']}');
  }
  print('TALLY found-by-source of ${pick.length}: $tally');
}
