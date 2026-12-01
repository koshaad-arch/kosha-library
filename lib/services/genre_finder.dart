import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/book.dart';
import 'book_lookup.dart';
import 'isbn_sources.dart';
import 'known_genres.dart';

/// Works out a book's genre: built-in list → other books by the same author
/// → online (Goodreads genres, Open Library, Google Books) → its summary.
class GenreFinder {
  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static String known(Book b) {
    final t = _norm(b.title);
    final k = kKnownGenres[t];
    if (k != null) return k;
    final short = _norm(b.title.split(RegExp(r'[:(]')).first);
    return kKnownGenres[short] ?? '';
  }

  static String fromAuthor(Book b, List<Book> library) {
    final a = b.firstAuthor.toLowerCase();
    if (a.isEmpty || a == 'misc' || a == 'unknown') return '';
    final counts = <String, int>{};
    for (final o in library) {
      if (o.id == b.id || o.genre.isEmpty || o.genre == 'Other') continue;
      if (o.firstAuthor.toLowerCase() == a) counts.update(o.genre, (v) => v + 1, ifAbsent: () => 1);
    }
    if (counts.isEmpty) return '';
    return counts.entries.reduce((x, y) => x.value >= y.value ? x : y).key;
  }

  static Future<String> online(Book b) async {
    final isbn = b.isbn.replaceAll(RegExp(r'[^0-9Xx]'), '');
    if (isbn.length == 10 || isbn.length == 13) {
      final h = await IsbnSources.lookup(isbn);
      final g = BookLookup.guessGenre(h?.subjects ?? '', allowOther: false);
      if (g.isNotEmpty) return g;
    }
    final t = b.title.split(':').first.trim();
    if (t.isEmpty) return '';
    try {
      final u = Uri.https('openlibrary.org', '/search.json',
          {'title': t, if (b.firstAuthor.isNotEmpty) 'author': b.firstAuthor, 'limit': '3', 'fields': 'subject'});
      final r = await http.get(u).timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        for (final d in ((jsonDecode(r.body) as Map)['docs'] as List?) ?? []) {
          final g = BookLookup.guessGenre((((d as Map)['subject'] as List?) ?? []).take(12).join(', '), allowOther: false);
          if (g.isNotEmpty) return g;
        }
      }
    } catch (_) {}
    return '';
  }

  /// '' when nothing could be found.
  static Future<String> find(Book b, List<Book> library, {bool useNet = true}) async {
    var g = known(b);
    if (g.isNotEmpty) return g;
    g = fromAuthor(b, library);
    if (g.isNotEmpty) return g;
    if (useNet) {
      g = await online(b);
      if (g.isNotEmpty) return g;
    }
    if (b.summary.isNotEmpty) return BookLookup.guessGenre('${b.subtitle} ${b.summary}', allowOther: false);
    return '';
  }
}
