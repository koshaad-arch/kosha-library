import '../models/book.dart';

/// Builds a month-by-month TBR from unread books.
///
/// Each month gets a mix of genres, at most one or two big books, series in
/// reading order (one book of a series a month), and a few seasonal picks:
/// Christmas books in December, horror in October, a romance in February and
/// a habits book in January.
class TbrPlanner {
  static const months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  static String keyOf(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
  static DateTime dateOf(String k) => DateTime(int.parse(k.substring(0, 4)), int.parse(k.substring(5, 7)));
  static String label(String k) {
    final d = dateOf(k);
    return '${months[d.month - 1]} ${d.year}';
  }

  static String nextKey(String k) {
    final d = dateOf(k);
    return keyOf(DateTime(d.year, d.month + 1));
  }

  static String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Series in reading order. Only the books that are in the pool count.
  static const _series = [
    ['Twilight', 'New Moon', 'Eclipse', 'Breaking Dawn', 'Midnight Sun'],
    [
      "Harry Potter and the Philosopher's Stone", "Harry Potter and the Sorcerer's Stone",
      'Harry Potter and the Chamber of Secrets', 'Harry Potter and the Prisoner of Azkaban',
      'Harry Potter and the Goblet of Fire', 'Harry Potter and the Order of the Phoenix',
      'Harry Potter and the Half-Blood Prince', 'Harry Potter and the Deathly Hallows',
    ],
    ['Dharmayoddha Kalki', 'Satyayoddha Kalki', 'Mahayoddha Kalki'],
    [
      'The Adventures of Captain Underpants', 'Captain Underpants and the Attack of the Talking Toilets',
      'Captain Underpants and the Invasion of the Incredibly Naughty Cafeteria Ladies',
      'Captain Underpants and the Perilous Plot of Professor Poopypants',
      'Captain Underpants and the Wrath of the Wicked Wedgie Woman',
    ],
    ['Twisted Love', 'Twisted Games', 'Twisted Hate', 'Twisted Lies'],
    ['King of Wrath', 'King of Pride', 'King of Greed', 'King of Sloth'],
    ['Before the Coffee Gets Cold', 'Tales from the Cafe', 'Before Your Memory Fades', 'Before We Say Goodbye',
     'Before We Forget Kindness'],
    ["A Good Girl's Guide to Murder", 'Good Girl, Bad Blood', 'As Good As Dead'],
    ['The Housemaid', "The Housemaid's Secret", 'The Housemaid Is Watching'],
    ['The Maid', 'The Mystery Guest', "The Maid's Secret"],
    ['Angels & Demons', 'Angels and Demons', 'The Da Vinci Code', 'The Lost Symbol', 'Inferno', 'Origin'],
    ['Killing Floor', 'Bad Luck and Trouble', 'Never Go Back'],
    ['Crossroads', 'Crosslinks', 'Crosstimes'],
    ['The Fellowship of the Ring', 'The Two Towers', 'The Return of the King'],
  ];

  static (int, int)? seriesOf(Book b) {
    final t = norm(b.title);
    for (var i = 0; i < _series.length; i++) {
      for (var k = 0; k < _series[i].length; k++) {
        final s = norm(_series[i][k]);
        if (t == s || t.startsWith(s)) return (i, k);
      }
    }
    return null;
  }

  static const _longTitles = {
    '112263', 'it', 'thelordoftherings', 'kaneandabel', 'sapiens', 'theshining', 'thegreenmile',
    'thetimetravelerswife', 'projecthailmary', 'thebookthief', 'atimetokill', 'thefirm', 'thestand',
  };

  /// 0.5 short · 1 normal · 1.5 big, by pages when known.
  static double weight(Book b) {
    final p = b.pages ?? 0;
    if (p > 0) return p >= 500 ? 1.5 : (p <= 160 ? 0.5 : 1);
    if (b.genre == "Children's" || b.genre == 'Comics') return 0.5;
    if (_longTitles.contains(norm(b.title))) return 1.5;
    return 1;
  }

  static String family(Book b) => switch (b.genre) {
        'Young Adult' => 'Literary Fiction',
        'Comics' => "Children's",
        'Reference' => 'Non-fiction',
        'Mythology' || 'Spiritual' => 'Mythology & Spiritual',
        '' => 'Other',
        _ => b.genre,
      };

  /// Month (1–12) a book is saved for, or null.
  static int? season(Book b) {
    final t = norm(b.title);
    if (RegExp(r'christmas|sleighbell|santa|mistletoe|achristmascarol|holidayromance').hasMatch(t)) return 12;
    if (t == 'it' || t == 'theshining' || t == 'dracula' || t == 'frankenstein' ||
        b.genre.toLowerCase().contains('horror')) {
      return 10;
    }
    return null;
  }

  static bool _habit(Book b) =>
      RegExp(r'habit|eatthatfrog|5amclub|thefifthhour|howtofinisheverything').hasMatch(norm(b.title));

  static int _mix(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h;
  }

  /// Returns month key → book ids, starting at [start] (defaults to this month).
  static Map<String, List<String>> plan(List<Book> pool, {int perMonth = 7, DateTime? start}) {
    final books = [...pool]..sort((a, b) => _mix(a.title).compareTo(_mix(b.title)));
    final done = <String>{};
    final out = <String, List<String>>{};
    var key = keyOf(start ?? DateTime.now());
    final budget = perMonth.toDouble();
    var guard = 0;

    while (done.length < books.length && guard++ < 240) {
      final month = dateOf(key).month;
      final pick = <Book>[];
      var w = 0.0, longs = 0;
      final fams = <String, int>{};
      final seriesUsed = <int>{};
      final heldBack = books.where((b) => !done.contains(b.id) && season(b) != null).length;
      final onlySeasonLeft = heldBack == books.length - done.length;

      bool ok(Book b, {bool force = false}) {
        if (done.contains(b.id)) return false;
        final s = season(b);
        if (s != null && s != month && !force && !onlySeasonLeft) return false;
        final sr = seriesOf(b);
        if (sr != null) {
          if (seriesUsed.contains(sr.$1)) return false;
          for (final o in books) {
            if (done.contains(o.id) || o.id == b.id) continue;
            final os = seriesOf(o);
            if (os != null && os.$1 == sr.$1 && os.$2 < sr.$2) return false;
          }
        }
        if (weight(b) > 1 && longs >= 1 && !force) return false;
        return true;
      }

      void take(Book b) {
        pick.add(b);
        done.add(b.id);
        w += weight(b);
        fams.update(family(b), (v) => v + 1, ifAbsent: () => 1);
        final sr = seriesOf(b);
        if (sr != null) seriesUsed.add(sr.$1);
        if (weight(b) > 1) longs++;
      }

      // seasonal picks first
      var pinned = 0;
      for (final b in books) {
        if (season(b) == month && ok(b, force: true) && pinned < 3) {
          take(b);
          pinned++;
        }
      }
      if (month == 2) {
        final r = books.where((b) => b.genre == 'Romance' && ok(b)).firstOrNull;
        if (r != null) take(r);
      }
      if (month == 1) {
        final h = books.where((b) => _habit(b) && ok(b)).firstOrNull;
        if (h != null) take(h);
      }

      // one big book a month, two if they would otherwise pile up at the end
      final left = books.where((b) => !done.contains(b.id) && weight(b) > 1).toList();
      final restWeight = books.where((b) => !done.contains(b.id)).fold<double>(0, (s, b) => s + weight(b));
      final monthsLeft = (restWeight / budget).ceil().clamp(1, 1000);
      final want = (left.length > monthsLeft && pinned == 0 ? 2 : 1) - longs;
      for (var i = 0; i < want; i++) {
        final c = left.where((b) => ok(b, force: true)).firstOrNull;
        if (c != null) take(c);
      }

      // fill with the genre this month has least of
      while (w < budget - 0.25) {
        final rem = <String, int>{};
        for (final b in books) {
          if (ok(b)) rem.update(family(b), (v) => v + 1, ifAbsent: () => 1);
        }
        if (rem.isEmpty) break;
        final f = rem.keys.reduce((a, b) {
          final fa = fams[a] ?? 0, fb = fams[b] ?? 0;
          if (fa != fb) return fa < fb ? a : b;
          return rem[a]! >= rem[b]! ? a : b;
        });
        take(books.firstWhere((b) => family(b) == f && ok(b)));
      }

      if (pick.isNotEmpty) out[key] = pick.map((b) => b.id).toList();
      key = nextKey(key);
    }
    return out;
  }
}
