import 'dart:math' as math;

import '../models/book.dart';

/// One reading session: timed with the in-app timer, or a quick page update
/// (minutes == null when you didn't time it).
class ReadingSession {
  final String id, bookId;
  final DateTime at; // when it ended
  final double? minutes;
  final int fromPage, toPage;
  ReadingSession({
    required this.id,
    required this.bookId,
    required this.at,
    required this.fromPage,
    required this.toPage,
    this.minutes,
  });

  int get pages => math.max(0, toPage - fromPage);
  bool get timed => minutes != null && minutes! >= 1;

  Map<String, dynamic> toJson() => {
        'id': id,
        'b': bookId,
        'at': at.toIso8601String(),
        if (minutes != null) 'm': minutes,
        'f': fromPage,
        't': toPage,
      };

  static ReadingSession? fromJson(Map m) {
    try {
      return ReadingSession(
        id: '${m['id']}',
        bookId: '${m['b']}',
        at: DateTime.parse('${m['at']}'),
        minutes: (m['m'] as num?)?.toDouble(),
        fromPage: (m['f'] as num).toInt(),
        toPage: (m['t'] as num).toInt(),
      );
    } catch (_) {
      return null;
    }
  }
}

class DayTotal {
  final DateTime day;
  final int pages;
  final double minutes;
  DayTotal(this.day, this.pages, this.minutes);
}

/// Speed and habits worked out from the sessions.
class ReadingStats {
  final List<ReadingSession> sessions;
  final Map<String, Book> books;
  final DateTime now;
  ReadingStats(this.sessions, this.books, {DateTime? now}) : now = now ?? DateTime.now();

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  Iterable<ReadingSession> get _timed => sessions.where((s) => s.timed && s.pages > 0);

  /// Pages per hour from timed sessions (null until you've timed 10+ minutes).
  double? get pagesPerHour => _pph(_timed);

  static double? _pph(Iterable<ReadingSession> l) {
    final mins = l.fold<double>(0, (a, s) => a + s.minutes!);
    if (mins < 10) return null;
    final pages = l.fold<int>(0, (a, s) => a + s.pages);
    return pages / (mins / 60);
  }

  /// Rough words per minute (about 275 words on a printed page).
  int? get wordsPerMinute => pagesPerHour == null ? null : (pagesPerHour! * 275 / 60).round();

  /// Your speed for one genre (needs 20+ timed minutes in it).
  double? pphFor(String genre) {
    final l = _timed.where((s) => books[s.bookId]?.genre == genre);
    final mins = l.fold<double>(0, (a, s) => a + s.minutes!);
    return mins < 20 ? null : _pph(l);
  }

  Map<String, double> get byGenre {
    final out = <String, double>{};
    for (final g in _timed.map((s) => books[s.bookId]?.genre ?? '').where((g) => g.isNotEmpty).toSet()) {
      final v = pphFor(g);
      if (v != null) out[g] = v;
    }
    return Map.fromEntries(out.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  /// Days covered by the last-30-days averages (fewer if you only just started).
  int get _span {
    if (sessions.isEmpty) return 30;
    final first = sessions.map((s) => s.at).reduce((a, b) => a.isBefore(b) ? a : b);
    return now.difference(_day(first)).inDays.clamp(0, 29) + 1;
  }

  Iterable<ReadingSession> get _last30 => sessions.where((s) => now.difference(s.at).inDays < 30);

  double get pagesPerDay => _last30.fold<int>(0, (a, s) => a + s.pages) / _span;
  double get minutesPerDay => _last30.where((s) => s.timed).fold<double>(0, (a, s) => a + s.minutes!) / _span;

  double get totalHours => _timed.fold<double>(0, (a, s) => a + s.minutes!) / 60;
  int get totalPages => sessions.fold<int>(0, (a, s) => a + s.pages);

  /// Days in a row with some reading, counting back from today (or yesterday).
  int get streak {
    final days = sessions.where((s) => s.pages > 0 || s.timed).map((s) => _day(s.at)).toSet();
    var d = _day(now);
    if (!days.contains(d)) d = d.subtract(const Duration(days: 1));
    var n = 0;
    while (days.contains(d)) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  List<DayTotal> lastDays(int n) {
    final today = _day(now);
    return [
      for (var i = n - 1; i >= 0; i--)
        () {
          final d = today.subtract(Duration(days: i));
          final l = sessions.where((s) => _day(s.at) == d);
          return DayTotal(d, l.fold<int>(0, (a, s) => a + s.pages), l.where((s) => s.timed).fold<double>(0, (a, s) => a + s.minutes!));
        }(),
    ];
  }

  /// Best guess at your speed for a book: the book itself, then its genre, then overall.
  double? speedFor(Book b) {
    final own = _timed.where((s) => s.bookId == b.id);
    if (own.fold<double>(0, (a, s) => a + s.minutes!) >= 15) return _pph(own);
    return pphFor(b.genre) ?? pagesPerHour;
  }

  /// Hours to read [pages] of book [b] at your speed.
  double? hoursFor(Book b, int pages) {
    final v = speedFor(b);
    return v == null || v <= 0 ? null : pages / v;
  }

  /// When you'd finish [b] at your recent daily pace.
  DateTime? finishDate(Book b) {
    final total = b.pages ?? 0;
    if (total <= 0 || pagesPerDay < 1) return null;
    final left = math.max(0, total - b.currentPage);
    return _day(now).add(Duration(days: (left / pagesPerDay).ceil()));
  }

  static String hours(double h) {
    if (h < 1) return '${(h * 60).round()} min';
    final whole = h.floor(), min = ((h - whole) * 60).round();
    return min == 0 || whole >= 10 ? '$whole h' : '$whole h $min min';
  }
}
