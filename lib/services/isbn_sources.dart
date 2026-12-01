import 'dart:convert';

import 'package:http/http.dart' as http;

/// What one source knows about an ISBN.
class IsbnHit {
  String title, subtitle, author, publisher, description, cover, subjects, source;
  int? year, pages;
  IsbnHit({
    this.title = '',
    this.subtitle = '',
    this.author = '',
    this.publisher = '',
    this.description = '',
    this.cover = '',
    this.subjects = '',
    this.source = '',
    this.year,
    this.pages,
  });

  bool get ok => title.trim().isNotEmpty;

  /// Tidies what the sources return: spacing, stray symbols, series tags, duplicate authors, 0 pages.
  void tidy() {
    String sp(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
    title = sp(title).replaceAll(RegExp(r'^[*\s]+|[*\s]+$'), '');
    final series = RegExp(r'\s*\(([^()]*#\s*[\d.]+)\)\s*$').firstMatch(title);
    if (series != null) {
      title = title.substring(0, series.start).trim();
      subtitle = [subtitle, series.group(1)!].where((x) => x.trim().isNotEmpty).join(' · ');
    }
    if (title == title.toUpperCase() && title.length > 3) {
      title = title.toLowerCase().split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
    }
    subtitle = sp(subtitle);
    final seen = <String>{};
    author = sp(author)
        .split(RegExp(r',\s*'))
        .where((a) => a.isNotEmpty && seen.add(a.split(' ').last.toLowerCase()))
        .join(', ');
    if (pages != null && pages! <= 0) pages = null;
  }

  /// Fills gaps from another source.
  void absorb(IsbnHit o) {
    if (subtitle.isEmpty) subtitle = o.subtitle;
    if (author.isEmpty) author = o.author;
    if (publisher.isEmpty) publisher = o.publisher;
    if (description.length < 40 && o.description.length > description.length) description = o.description;
    if (cover.isEmpty) cover = o.cover;
    if (o.subjects.isNotEmpty && !subjects.contains(o.subjects)) subjects = subjects.isEmpty ? o.subjects : '$subjects, ${o.subjects}';
    year ??= o.year;
    if (pages == null || pages! <= 0) pages = o.pages;
  }
}

/// Looks an ISBN up in several free places at once, because each one misses books:
/// Open Library, the Google Books web page (no daily limit), Goodreads, and the
/// Google Books API (often "quota exceeded" for apps without their own key).
class IsbnSources {
  static const _ua = {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
    'Accept-Language': 'en-IN,en;q=0.9',
  };

  static String digits(String s) => s.replaceAll(RegExp(r'[^0-9Xx]'), '').toUpperCase();

  static String to10(String i13) {
    if (i13.length != 13 || !i13.startsWith('978')) return '';
    final c = i13.substring(3, 12);
    var s = 0;
    for (var k = 0; k < 9; k++) {
      s += (10 - k) * int.parse(c[k]);
    }
    final r = (11 - s % 11) % 11;
    return '$c${r == 10 ? 'X' : r}';
  }

  static String to13(String i10) {
    if (i10.length != 10) return '';
    final core = '978${i10.substring(0, 9)}';
    var s = 0;
    for (var k = 0; k < 12; k++) {
      s += int.parse(core[k]) * (k.isEven ? 1 : 3);
    }
    return '$core${(10 - s % 10) % 10}';
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .trim();

  /// False when the last lookup could not reach any website (phone offline).
  static bool lastLookupOnline = true;
  static bool _reached = false;

  static Future<http.Response?> _get(String url, {int seconds = 15, int tries = 2}) async {
    for (var t = 0; t < tries; t++) {
      try {
        final r = await http.get(Uri.parse(url), headers: _ua).timeout(Duration(seconds: seconds));
        _reached = true;
        if (r.statusCode < 500) return r;
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 600));
    }
    return null;
  }

  // ---------------- Open Library ----------------
  static Future<IsbnHit?> openLibrary(String isbn) async {
    final r = await _get('https://openlibrary.org/api/books?bibkeys=ISBN:$isbn&format=json&jscmd=data');
    if (r != null && r.statusCode == 200) {
      try {
        final d = (jsonDecode(r.body) as Map)['ISBN:$isbn'];
        if (d is Map && (d['title'] ?? '').toString().isNotEmpty) {
          return IsbnHit(
            source: 'Open Library',
            title: '${d['title']}',
            subtitle: '${d['subtitle'] ?? ''}',
            author: ((d['authors'] as List?) ?? []).map((e) => (e as Map)['name']).join(', '),
            publisher: ((d['publishers'] as List?) ?? []).map((e) => (e as Map)['name']).join(', '),
            year: int.tryParse(RegExp(r'\d{4}').stringMatch('${d['publish_date'] ?? ''}') ?? ''),
            pages: d['number_of_pages'] is int ? d['number_of_pages'] as int : null,
            cover: '${(d['cover'] as Map?)?['medium'] ?? ''}',
            subjects: ((d['subjects'] as List?) ?? []).take(8).map((e) => (e as Map)['name']).join(' '),
          );
        }
      } catch (_) {}
    }
    final s = await _get('https://openlibrary.org/search.json?isbn=$isbn&limit=1'
        '&fields=title,subtitle,author_name,publisher,first_publish_year,number_of_pages_median,cover_i,subject');
    if (s != null && s.statusCode == 200) {
      try {
        final docs = (jsonDecode(s.body) as Map)['docs'] as List? ?? [];
        if (docs.isNotEmpty) {
          final d = docs.first as Map;
          return IsbnHit(
            source: 'Open Library',
            title: '${d['title'] ?? ''}',
            subtitle: '${d['subtitle'] ?? ''}',
            author: ((d['author_name'] as List?) ?? []).join(', '),
            publisher: ((d['publisher'] as List?) ?? []).take(1).join(),
            year: d['first_publish_year'] as int?,
            pages: d['number_of_pages_median'] as int?,
            cover: d['cover_i'] == null ? '' : 'https://covers.openlibrary.org/b/id/${d['cover_i']}-M.jpg',
            subjects: ((d['subject'] as List?) ?? []).take(8).join(' '),
          );
        }
      } catch (_) {}
    }
    return null;
  }

  // ---------------- Google Books web page (no API quota) ----------------
  static Future<IsbnHit?> googleWeb(String isbn) async {
    final r = await _get('https://books.google.com/books?vid=ISBN$isbn&hl=en', seconds: 18);
    if (r == null || r.statusCode != 200) return null;
    final h = r.body;
    String meta(String key) =>
        _unescape(RegExp('<meta[^>]+(?:property|name)="$key"[^>]+content="([^"]*)"').firstMatch(h)?.group(1) ?? '');
    final title = meta('og:title');
    if (title.isEmpty) return null;
    final authors = RegExp(r'q=inauthor:%22(.+?)%22')
        .allMatches(h)
        .map((m) => Uri.decodeQueryComponent(m.group(1)!).trim())
        .where((a) => a.isNotEmpty)
        .toSet()
        .join(', ');
    String row(String label) => _unescape(RegExp(
                '<span dir=ltr>$label</span></td><td class="metadata_value">([\\s\\S]*?)</td>')
            .firstMatch(h)
            ?.group(1) ??
        '');
    final pubRow = row('Publisher');
    final pages = int.tryParse(RegExp(r'(\d+) pages').firstMatch(row('Length'))?.group(1) ?? '');
    final subjects = RegExp(r'q=subject:%22([^"&]+?)%22')
        .allMatches(h)
        .map((m) => Uri.decodeQueryComponent(m.group(1)!))
        .toSet()
        .join(' ');
    final parts = title.split(RegExp(r':\s+'));
    return IsbnHit(
      source: 'Google Books',
      title: parts.first,
      subtitle: parts.skip(1).join(': '),
      author: authors,
      publisher: pubRow.replaceFirst(RegExp(r',\s*\d{4}$'), ''),
      year: int.tryParse(RegExp(r'(\d{4})\s*$').firstMatch(pubRow)?.group(1) ?? ''),
      pages: pages,
      description: meta('description'),
      cover: meta('og:image').replaceFirst('http://', 'https://'),
      subjects: subjects,
    );
  }

  // ---------------- Goodreads ----------------
  static Future<IsbnHit?> goodreads(String isbn) async {
    final r = await _get('https://www.goodreads.com/book/isbn/$isbn', seconds: 15, tries: 1);
    if (r == null || r.statusCode != 200) return null;
    final ld = RegExp(r'<script type="application/ld\+json">([\s\S]*?)</script>').firstMatch(r.body)?.group(1);
    if (ld == null) return null;
    // genre tags on the page, most important first: /genres/thriller …
    final genres = <String>[];
    for (final g in RegExp(r'goodreads\.com/genres/([a-z0-9-]+)').allMatches(r.body)) {
      final x = g.group(1)!.replaceAll('-', ' ');
      if (!genres.contains(x)) genres.add(x);
      if (genres.length >= 6) break;
    }
    try {
      final m = jsonDecode(ld) as Map;
      final name = _unescape('${m['name'] ?? ''}');
      if (name.isEmpty) return null;
      final parts = name.split(RegExp(r':\s+'));
      return IsbnHit(
        source: 'Goodreads',
        title: parts.first,
        subtitle: parts.skip(1).join(': '),
        author: ((m['author'] as List?) ?? [])
            .map((a) => '${(a as Map)['name'] ?? ''}')
            .where((a) => a.isNotEmpty && a != 'Unknown Author')
            .join(', '),
        pages: m['numberOfPages'] is int ? m['numberOfPages'] as int : int.tryParse('${m['numberOfPages'] ?? ''}'),
        cover: '${m['image'] ?? ''}',
        subjects: genres.join(', '),
      );
    } catch (_) {
      return null;
    }
  }

  // ---------------- Google Books API ----------------
  static Future<IsbnHit?> googleApi(String isbn) async {
    final r = await _get('https://www.googleapis.com/books/v1/volumes?q=isbn:$isbn&country=IN', tries: 1);
    if (r == null || r.statusCode != 200) return null;
    try {
      final items = (jsonDecode(r.body) as Map)['items'] as List?;
      if (items == null || items.isEmpty) return null;
      final v = (items.first as Map)['volumeInfo'] as Map;
      final links = (v['imageLinks'] as Map?) ?? {};
      return IsbnHit(
        source: 'Google Books',
        title: '${v['title'] ?? ''}',
        subtitle: '${v['subtitle'] ?? ''}',
        author: ((v['authors'] as List?) ?? []).join(', '),
        publisher: '${v['publisher'] ?? ''}',
        year: int.tryParse('${v['publishedDate'] ?? ''}'.split('-').first),
        pages: v['pageCount'] as int?,
        description: '${v['description'] ?? ''}',
        cover: '${links['thumbnail'] ?? links['smallThumbnail'] ?? ''}'.replaceFirst('http://', 'https://'),
        subjects: ((v['categories'] as List?) ?? []).join(' '),
      );
    } catch (_) {
      return null;
    }
  }

  /// Asks every source at once (with both ISBN-13 and ISBN-10) and merges the answers.
  static Future<IsbnHit?> lookup(String raw) async {
    final i = digits(raw);
    if (i.length != 10 && i.length != 13) return null;
    final i13 = i.length == 13 ? i : to13(i);
    final i10 = i.length == 10 ? i : to10(i);
    _reached = false;
    lastLookupOnline = true;
    final hits = await Future.wait([
      goodreads(i13),
      googleApi(i13),
      googleWeb(i13),
      openLibrary(i13),
    ]);
    var found = hits.whereType<IsbnHit>().where((h) => h.ok).toList();
    if (found.isEmpty && i10.isNotEmpty) {
      final more = await Future.wait([googleWeb(i10), openLibrary(i10)]);
      found = more.whereType<IsbnHit>().where((h) => h.ok).toList();
    }
    lastLookupOnline = _reached;
    if (found.isEmpty) return null;
    for (final h in found) {
      h.tidy();
    }
    final best = found.first;
    for (final h in found.skip(1)) {
      best.absorb(h);
    }
    best.tidy();
    return best;
  }
}
