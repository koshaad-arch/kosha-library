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

  // ---------- finish predictor ----------

  /// Speed for [b] with a low–high range. Blends the book's own timed speed
  /// with your genre/overall speed until the book has plenty of data.
  (double mid, double low, double high, double basisMinutes)? speedRange(Book b) {
    final own = _timed.where((s) => s.bookId == b.id).toList();
    final ownMins = own.fold<double>(0, (a, s) => a + s.minutes!);
    final ownSpeed = ownMins >= 10 ? _pph(own) : null;
    final genre = _timed.where((s) => books[s.bookId]?.genre == b.genre && s.bookId != b.id).toList();
    final fallback = (genre.fold<double>(0, (a, s) => a + s.minutes!) >= 20 ? _pph(genre) : null) ?? pagesPerHour;
    double? mid;
    if (ownSpeed != null && fallback != null) {
      final w = (ownMins / 120).clamp(0.35, 0.9);
      mid = ownSpeed * w + fallback * (1 - w);
    } else {
      mid = ownSpeed ?? fallback;
    }
    if (mid == null || mid <= 0) return null;
    final basis = ownMins >= 10 ? own : _timed.toList();
    final basisMins = basis.fold<double>(0, (a, s) => a + s.minutes!);
    // spread of session speeds, weighted by minutes
    var spread = 0.2;
    if (basis.length >= 3) {
      final speeds = [for (final s in basis) (s.pages / (s.minutes! / 60), s.minutes!)];
      final m = speeds.fold<double>(0, (a, x) => a + x.$1 * x.$2) / basisMins;
      final varr = speeds.fold<double>(0, (a, x) => a + (x.$1 - m) * (x.$1 - m) * x.$2) / basisMins;
      spread = (math.sqrt(varr) / m).clamp(0.08, 0.35);
    }
    return (mid, mid * (1 - spread), mid * (1 + spread), ownMins >= 10 ? ownMins : basisMins);
  }

  /// Minutes you read on a day you read, and how many days a week you read
  /// (last 4 weeks).
  (double minutesPerReadingDay, double daysPerWeek)? get habit {
    final recent = sessions.where((s) => now.difference(s.at).inDays < 28);
    final days = recent.map((s) => _day(s.at)).toSet();
    if (days.isEmpty) return null;
    final timedDays = recent.where((s) => s.timed).map((s) => _day(s.at)).toSet();
    final mins = recent.where((s) => s.timed).fold<double>(0, (a, s) => a + s.minutes!);
    final span = math.min(28, now.difference(_day(recent.map((s) => s.at).reduce((a, b) => a.isBefore(b) ? a : b))).inDays + 1);
    final perWeek = (days.length / span * 7).clamp(0.5, 7.0);
    if (timedDays.isEmpty) return (0, perWeek);
    return (mins / timedDays.length, perWeek);
  }

  /// Everything the predictor shows for [b], or null without enough data.
  FinishPrediction? predict(Book b) {
    final total = b.pages ?? 0;
    if (total <= 0) return null;
    final left = math.max(0, total - b.currentPage);
    final r = speedRange(b);
    final h = habit;
    double? hMid, hLow, hHigh;
    if (r != null) {
      hMid = left / r.$1;
      hLow = left / r.$3;
      hHigh = left / r.$2;
    }
    DateTime? usual;
    double? usualMinutes, perWeek;
    if (h != null && hMid != null && h.$1 >= 1) {
      usualMinutes = h.$1;
      perWeek = h.$2;
      final perDay = h.$1 * h.$2 / 7; // minutes per calendar day
      usual = _day(now).add(Duration(days: math.max(0, (hMid * 60 / perDay).ceil() - 1)));
    } else if (pagesPerDay >= 1) {
      usual = _day(now).add(Duration(days: math.max(0, (left / pagesPerDay).ceil() - 1)));
    }
    if (hMid == null && usual == null) return null;
    final basis = r?.$4 ?? 0;
    return FinishPrediction(
      pagesLeft: left,
      hours: hMid,
      hoursLow: hLow,
      hoursHigh: hHigh,
      pagesPerHour: r?.$1,
      usualDate: usual,
      usualMinutes: usualMinutes,
      daysPerWeek: perWeek,
      confidence: basis >= 120 ? 'high' : (basis >= 30 ? 'medium' : 'low'),
      basisMinutes: basis,
      today: _day(now),
    );
  }

  static String hours(double h) {
    if (h < 1) return '${(h * 60).round()} min';
    final whole = h.floor(), min = ((h - whole) * 60).round();
    return min == 0 || whole >= 10 ? '$whole h' : '$whole h $min min';
  }
}

class FinishPrediction {
  final int pagesLeft;
  final double? hours, hoursLow, hoursHigh, pagesPerHour, usualMinutes, daysPerWeek;
  final DateTime? usualDate;
  final String confidence; // low · medium · high
  final double basisMinutes;
  final DateTime today;
  FinishPrediction({
    required this.pagesLeft,
    required this.hours,
    required this.hoursLow,
    required this.hoursHigh,
    required this.pagesPerHour,
    required this.usualDate,
    required this.usualMinutes,
    required this.daysPerWeek,
    required this.confidence,
    required this.basisMinutes,
    required this.today,
  });

  /// Finish date if you read [minutesPerDay] every day.
  DateTime? dateAt(double minutesPerDay) {
    if (hours == null || minutesPerDay <= 0) return null;
    return today.add(Duration(days: (hours! * 60 / minutesPerDay).ceil() - 1));
  }

  /// Sessions of your usual length still to go.
  int? get sessionsLeft => hours == null || (usualMinutes ?? 0) < 1 ? null : (hours! * 60 / usualMinutes!).ceil();
}
