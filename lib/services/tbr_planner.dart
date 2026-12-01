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
      'Captain Underpants and the Invasion of the Incredibly Naughty Cafeteria Ladies from Outer Space',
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

  static final _seriesCache = <String, (int, int)?>{};

  /// Which series a book is in, and where: exact title first, then a title that
  /// starts with a series title followed by ":" " (" or " -" (so "The Housemaid's
  /// Secret" is not mistaken for "The Housemaid").
  static final _dynSeries = <String, int>{};

  static (int, int)? seriesOf(Book b) => _seriesCache.putIfAbsent('${b.title}|${b.subtitle}', () {
        final t = norm(b.title);
        for (var i = 0; i < _series.length; i++) {
          for (var k = 0; k < _series[i].length; k++) {
            if (t == norm(_series[i][k])) return (i, k);
          }
        }
        final low = b.title.toLowerCase();
        for (var i = 0; i < _series.length; i++) {
          for (var k = 0; k < _series[i].length; k++) {
            final s = _series[i][k].toLowerCase();
            if (low.startsWith(s) && RegExp(r'^\s*([:(\-–]|book\b|$)').hasMatch(low.substring(s.length))) return (i, k);
          }
        }
        // series written on the book itself: "Aspen Ridge, #2" or "(Aspen Ridge Book 2)"
        final m = RegExp(r'([^·(),]+?),?\s+(?:#|Book\s+)(\d+)\b', caseSensitive: false).firstMatch('${b.subtitle} · ${b.title}');
        if (m != null) {
          final name = norm(m[1]!.replaceAll(RegExp(r'\s+series$', caseSensitive: false), ''));
          if (name.length >= 3) {
            final id = _dynSeries.putIfAbsent(name, () => 1000 + _dynSeries.length);
            return (id, int.parse(m[2]!));
          }
        }
        return null;
      });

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
  /// Everything about each book is worked out once up front, so this runs in a
  /// few milliseconds even for hundreds of books.
  static Map<String, List<String>> plan(List<Book> pool, {int perMonth = 7, DateTime? start}) {
    final books = [
      for (final b in pool)
        _B(b.id, b.genre, weight(b), family(b), season(b), seriesOf(b), _habit(b), _mix(b.title)),
    ]..sort((a, b) => a.mix.compareTo(b.mix));
    // each series' books in reading order
    final series = <int, List<_B>>{};
    for (final b in books) {
      if (b.ser != null) series.putIfAbsent(b.ser!.$1, () => []).add(b);
    }
    for (final l in series.values) {
      l.sort((a, b) => a.ser!.$2.compareTo(b.ser!.$2));
    }

    final out = <String, List<String>>{};
    var key = keyOf(start ?? DateTime.now());
    final budget = perMonth.toDouble();
    var left = books.length;
    var guard = 0;

    while (left > 0 && guard++ < 360) {
      final month = dateOf(key).month;
      final pick = <_B>[];
      var w = 0.0, longs = 0;
      final fams = <String, int>{};
      final seriesUsed = <int>{};
      final onlySeasonLeft = books.every((b) => b.done || b.season != null);

      bool ok(_B b, {bool force = false}) {
        if (b.done) return false;
        if (b.season != null && b.season != month && !onlySeasonLeft) return false;
        final sr = b.ser;
        if (sr != null) {
          if (seriesUsed.contains(sr.$1)) return false;
          if (!identical(series[sr.$1]!.firstWhere((x) => !x.done), b)) return false;
        }
        if (b.w > 1 && longs >= 1 && !force) return false;
        return true;
      }

      void take(_B b) {
        pick.add(b);
        b.done = true;
        left--;
        w += b.w;
        fams.update(b.fam, (v) => v + 1, ifAbsent: () => 1);
        if (b.ser != null) seriesUsed.add(b.ser!.$1);
        if (b.w > 1) longs++;
      }

      var pinned = 0;
      for (final b in books) {
        if (pinned < 3 && b.season == month && ok(b, force: true)) {
          take(b);
          pinned++;
        }
      }
      if (month == 2) {
        final r = books.where((b) => b.genre == 'Romance' && ok(b)).firstOrNull;
        if (r != null) take(r);
      }
      if (month == 1) {
        final h = books.where((b) => b.habit && ok(b)).firstOrNull;
        if (h != null) take(h);
      }

      final bigLeft = books.where((b) => !b.done && b.w > 1).length;
      final restWeight = books.where((b) => !b.done).fold<double>(0, (s, b) => s + b.w);
      final monthsLeft = (restWeight / budget).ceil().clamp(1, 1000);
      final want = (bigLeft > monthsLeft && pinned == 0 ? 2 : 1) - longs;
      for (var i = 0; i < want; i++) {
        final c = books.where((b) => b.w > 1 && ok(b, force: true)).firstOrNull;
        if (c != null) take(c);
      }

      while (w < budget - 0.25) {
        final rem = <String, int>{};
        _B? firstOf(String f) => books.where((b) => b.fam == f && ok(b)).firstOrNull;
        for (final b in books) {
          if (ok(b)) rem.update(b.fam, (v) => v + 1, ifAbsent: () => 1);
        }
        if (rem.isEmpty) break;
        final f = rem.keys.reduce((a, b) {
          final fa = fams[a] ?? 0, fb = fams[b] ?? 0;
          if (fa != fb) return fa < fb ? a : b;
          return rem[a]! >= rem[b]! ? a : b;
        });
        take(firstOf(f)!);
      }

      if (pick.isNotEmpty) out[key] = pick.map((b) => b.id).toList();
      key = nextKey(key);
    }
    return out;
  }
}

class _B {
  final String id, genre, fam;
  final double w;
  final int? season;
  final (int, int)? ser;
  final bool habit;
  final int mix;
  bool done = false;
  _B(this.id, this.genre, this.w, this.fam, this.season, this.ser, this.habit, this.mix);
}
