import 'dart:math';

import '../models/book.dart';
import 'tbr_planner.dart';

/// What you feel like reading.
enum Mood { any, cozy, gripping, romantic, funny, inspiring, escape, thoughtful }

extension MoodX on Mood {
  String get label => switch (this) {
        Mood.any => 'Surprise me',
        Mood.cozy => '☕ Cozy',
        Mood.gripping => '🔪 Gripping',
        Mood.romantic => '💕 Romantic',
        Mood.funny => '😄 Light & funny',
        Mood.inspiring => '🌱 Inspiring',
        Mood.escape => '🐉 Escape',
        Mood.thoughtful => '🕯️ Thoughtful',
      };
}

/// How much reading time you have.
enum Length { any, quick, normal, big }

extension LengthX on Length {
  String get label => switch (this) {
        Length.any => 'Any length',
        Length.quick => 'Quick read',
        Length.normal => 'A few evenings',
        Length.big => 'Big book',
      };
}

class Suggestion {
  final Book book;
  final double score;
  final List<String> why;
  Suggestion(this.book, this.score, this.why);
}

class Suggester {
  static const _moodGenres = {
    Mood.cozy: {'Literary Fiction', "Children's", 'Romance', 'Comics'},
    Mood.gripping: {'Thriller & Mystery'},
    Mood.romantic: {'Romance'},
    Mood.funny: {'Comics', "Children's"},
    Mood.inspiring: {'Self-help', 'Spiritual', 'Non-fiction'},
    Mood.escape: {'Fantasy & Sci-Fi', 'Mythology', 'Young Adult'},
    Mood.thoughtful: {'Literary Fiction', 'Classics', 'Non-fiction', 'Spiritual'},
  };
  static const _moodTags = {
    Mood.cozy: {'cozy', 'comforting'},
    Mood.gripping: {'dark', 'twisty', 'fast-paced', 'mysterious'},
    Mood.romantic: {'romantic', 'slow burn'},
    Mood.funny: {'funny'},
    Mood.inspiring: {'inspiring'},
    Mood.escape: {'adventurous'},
    Mood.thoughtful: {'emotional'},
  };
  static final _moodWords = {
    Mood.cozy: RegExp(r'coffee|bookshop|cafe|village|christmas|sweets|morisaki', caseSensitive: false),
    Mood.funny: RegExp(r'funny|pyjamas|underpants|riverdale|akbar|shopaholic|hitchhiker', caseSensitive: false),
    Mood.gripping: RegExp(r'murder|dead|secret|silent|maid|girl who|teacher|verity', caseSensitive: false),
  };

  static bool _isLength(Book b, Length l) {
    final w = TbrPlanner.weight(b);
    return switch (l) {
      Length.any => true,
      Length.quick => w < 1,
      Length.normal => w == 1,
      Length.big => w > 1,
    };
  }

  /// Ranks [candidates] (unread books) using [library] for your history.
  static List<Suggestion> suggest({
    required List<Book> candidates,
    required List<Book> library,
    Map<String, List<String>> tbrPlan = const {},
    Mood mood = Mood.any,
    Length length = Length.any,
    String format = 'any', // any | physical | digital
    bool mixItUp = true,
    int seed = 0,
    int count = 5,
  }) {
    final rnd = Random(seed);
    final read = library.where((b) => b.status == ReadStatus.read).toList()
      ..sort((a, b) => (b.end ?? b.added).compareTo(a.end ?? a.added));
    final recentGenres = read.take(3).map((b) => b.genre).toList();

    // how you rate each author
    final authorStars = <String, List<double>>{};
    final authorDnf = <String>{};
    for (final b in library) {
      final a = b.firstAuthor.toLowerCase();
      if (a.isEmpty) continue;
      if (b.status == ReadStatus.read && b.rating > 0) authorStars.putIfAbsent(a, () => []).add(b.rating);
      if (b.status == ReadStatus.dnf) authorDnf.add(a);
    }
    // genres you rate highly
    final genreStars = <String, List<double>>{};
    for (final b in read.where((b) => b.rating > 0)) {
      genreStars.putIfAbsent(b.genre, () => []).add(b.rating);
    }
    double avg(List<double> l) => l.reduce((a, b) => a + b) / l.length;

    // series you have started: the next unread one gets a boost
    final seriesDone = <int, int>{};
    for (final b in library.where((b) => b.status == ReadStatus.read || b.status == ReadStatus.reading)) {
      final s = TbrPlanner.seriesOf(b);
      if (s != null) seriesDone[s.$1] = max(seriesDone[s.$1] ?? -1, s.$2);
    }
    final seriesNext = <int, Book>{};
    for (final b in candidates) {
      final s = TbrPlanner.seriesOf(b);
      if (s == null) continue;
      final cur = seriesNext[s.$1];
      if (cur == null || s.$2 < TbrPlanner.seriesOf(cur)!.$2) seriesNext[s.$1] = b;
    }

    final thisMonth = TbrPlanner.keyOf(DateTime.now());
    final inThisMonth = (tbrPlan[thisMonth] ?? const []).toSet();
    final now = DateTime.now();

    final out = <Suggestion>[];
    for (final b in candidates) {
      if (!_isLength(b, length)) continue;
      if (format == 'physical' && b.isDigital) continue;
      if (format == 'digital' && !b.isDigital) continue;

      var score = 0.0;
      final why = <String>[];

      if (mood != Mood.any) {
        final g = _moodGenres[mood]!.contains(b.genre);
        final t = b.moods.any((m) => _moodTags[mood]!.contains(m));
        final w = _moodWords[mood]?.hasMatch(b.title) ?? false;
        if (!g && !t && !w) continue;
        score += (g ? 3 : 0) + (t ? 3 : 0) + (w ? 1.5 : 0);
        why.add('Matches your ${mood.label.replaceAll(RegExp(r'^\W+'), '').toLowerCase()} mood');
      }

      // series order: next in a series you started, and never jump ahead
      final s = TbrPlanner.seriesOf(b);
      if (s != null) {
        if (!identical(seriesNext[s.$1], b)) continue;
        if (seriesDone.containsKey(s.$1)) {
          score += 4;
          why.add('Next in a series you’ve started');
        }
      }

      final a = b.firstAuthor.toLowerCase();
      final st = authorStars[a];
      if (st != null) {
        final r = avg(st);
        if (r >= 3.5) {
          score += r - 2;
          why.add('You rated ${b.firstAuthor} ${r.toStringAsFixed(1)}★');
        }
      }
      if (authorDnf.contains(a)) {
        score -= 2.5;
      }

      final gs = genreStars[b.genre];
      if (gs != null && gs.length >= 2 && avg(gs) >= 4) {
        score += 1.2;
        why.add('You love ${b.genre.toLowerCase()} (${avg(gs).toStringAsFixed(1)}★ avg)');
      }

      if (mixItUp && recentGenres.isNotEmpty) {
        final same = recentGenres.where((g) => g == b.genre).length;
        if (same >= 2) {
          score -= 2;
        } else if (same == 0 && b.genre.isNotEmpty) {
          score += 1;
          why.add('A change from your last reads');
        }
      }

      if (inThisMonth.contains(b.id)) {
        score += 2;
        why.add('On this month’s TBR');
      }

      final s2 = TbrPlanner.season(b);
      if (s2 != null && s2 == now.month) {
        score += 3;
        why.add('Perfect for this time of year');
      }

      final days = now.difference(b.added).inDays;
      if (days > 365) {
        score += 1;
        why.add('Waiting on your shelf over a year');
      } else if (days > 180) {
        score += 0.5;
      }

      if (b.fav) {
        score += 1;
        why.add('You marked it ♥');
      }
      if (b.isWish) score -= 1.5; // you’d have to buy it first

      score += rnd.nextDouble() * 1.2; // a little variety each time
      if (why.isEmpty) why.add(_lengthWhy(b));
      out.add(Suggestion(b, score, why.take(3).toList()));
    }
    out.sort((x, y) => y.score.compareTo(x.score));
    return out.take(count).toList();
  }

  static String _lengthWhy(Book b) {
    final p = b.pages ?? 0;
    if (p > 0) return p < 200 ? 'Short — $p pages' : (p > 450 ? 'A big one — $p pages' : '$p pages');
    return 'From your unread pile';
  }
}
