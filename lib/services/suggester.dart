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

  /// Hand-tagged moods for well-known books (title → moods). A tagged book only
  /// matches the moods listed here, so a dark romance never shows up as "cozy".
  static final Map<String, Set<Mood>> _known = () {
    const c = Mood.cozy, g = Mood.gripping, r = Mood.romantic, f = Mood.funny,
        i = Mood.inspiring, e = Mood.escape, t = Mood.thoughtful;
    final m = <String, Set<Mood>>{};
    void tag(Set<Mood> moods, String titles) {
      for (final x in titles.split('|')) {
        m[TbrPlanner.norm(x)] = {...?m[TbrPlanner.norm(x)], ...moods};
      }
    }
    tag({c}, 'Days at the Morisaki Bookshop|Before the Coffee Gets Cold|Before Your Memory Fades|Before We Say Goodbye|'
        'Tales from the Cafe|Talk of the Village|A Christmas Carol|31 Days of Wonder|Ikigai|'
        'The Things You Can See Only When You Slow Down|How I Taught My Grand Mother to Read|The Book of Tomorrow|'
        "Harry Potter and the Philosopher's Stone|Street Lights|Lallan Sweets|The Doctor's Sleigh Bell Proposal|"
        "It's Better This Way|Pride and Prejudice|The Midnight Library|Mrs Funnybones|Pyjamas Are Forgiving");
    tag({g}, 'The Silent Patient|Verity|The Housemaid|The Housemaid Is Watching|The Housemaid\'s Secret|The Teacher|'
        'Dear Debbie|The CoWorker|Good Girl, Bad Blood|As Good As Dead|Nothing More to Tell|The Girl Who Knew Too Much|'
        'That Night|I Hear You|Digital Fortress|Deception Point|The Lost Symbol|Inferno|Origin|The Firm|A Time to Kill|'
        'Kane and Abel|Deja Dead|Forget Me Not|Promise Me|Bad Luck And Trouble|Never Go Back|Murder on the Orient Express|'
        'And Then There Were None|The Shining|It|11/22/63|The Maid\'s Secret|The Maid|False Impressions|The Girl in the Glass');
    tag({r}, 'The Love Hypothesis|Better Than the Movies|Twisted Love|Twisted Games|Twisted Hate|Twisted Lies|King of Pride|'
        'King of Greed|King of Sloth|King of Wrath|Made in Heaven|Our Impossible Love|Of Course I Love You|'
        "Now That You're Rich|You Are the Best Wife|Not Safe for Work|No Matter What I Do...|The Time Traveler's Wife|"
        "Lallan Sweets|The Doctor's Sleigh Bell Proposal|Pride and Prejudice|It's Better This Way|The Forty Rules of Love|Mini Shopaholic");
    tag({f}, "The Hitchhiker's Guide to the Galaxy|Mrs Funnybones|Pyjamas Are Forgiving|Mini Shopaholic|"
        'The Subtle Art of Not Giving a F*ck|The Phantom Tollbooth|Better Than the Movies|Tales from Riverdale|Best of Akbar Birbal');
    tag({i}, 'Atomic Habits|The Power of Habit|Eat That Frog|The 5 AM Club|The 7 Habits of Highly Effective People|Ikigai|'
        'The Psychology of Money|Rich Dad, Poor Dad|The Daily Stoic|The Subtle Art of Not Giving a F*ck|'
        "Don't Believe Everything You Think|When Breath Becomes Air|The Things You Can See Only When You Slow Down|"
        'Attitude Is Everything|How to Stop Worrying and Start Living|The Power of Positive Thinking|'
        'The Power of Your Subconscious Mind|The Secret|Do Epic Shit|The Fifth Hour|The 4-Hour Workweek|'
        'Winning at Work Against All Odds|I AM NOT MY FATHER|Fear to Success|Gift Yourself You|How to Finish Everything You Start|'
        'Everyday Positive Thinking|The Audacity of Being Enough|Teachings of Swami Vivekananda');
    tag({e}, "Project Hail Mary|The Lord of the Rings|The Hitchhiker's Guide to the Galaxy|"
        "Harry Potter and the Philosopher's Stone|Harry Potter and the Chamber of Secrets|Harry Potter and the Prisoner of Azkaban|"
        'Twilight|New Moon|Eclipse|Breaking Dawn|Skandar and the Unicorn Thief|11/22/63|Dharmayoddha Kalki|Satyayoddha Kalki|'
        "Mahayoddha Kalki|Crossroads|Crosslinks|Crosstimes|The Shadow Prince|The Palace of Illusions|The Time Traveler's Wife|"
        'The Midnight Library|Devlok with Devdutt Pattanaik');
    tag({t}, 'The Kite Runner|A Thousand Splendid Suns|And the Mountains Echoed|The Book Thief|To Kill a Mockingbird|1984|'
        "The Handmaid's Tale|The Namesake|Sapiens|A Brief History in Time|A Brief History of Time|When Breath Becomes Air|"
        'The Forty Rules of Love|The Thread|As Long As the Lemon Trees Grow|A Tiger For Malgudi|The Green Mile|'
        'The Midnight Library|The Palace of Illusions|Before the Coffee Gets Cold|In One Brief Moment All Eternity');
    return m;
  }();

  static final _keywords = {
    Mood.cozy: RegExp(r'heartwarming|cozy|cosy|comfort|feel-good|small town|village|bookshop|bakery|caf[eé]|christmas|friendship|gentle|tea\b', caseSensitive: false),
    Mood.gripping: RegExp(r'thriller|murder|killer|twist|suspense|detective|missing|secret|crime|dark|obsess|chilling|page-turner', caseSensitive: false),
    Mood.romantic: RegExp(r'love story|romance|falls? in love|heart|relationship|marriage|wedding', caseSensitive: false),
    Mood.funny: RegExp(r'hilarious|funny|laugh|witty|comic|humou?r', caseSensitive: false),
    Mood.inspiring: RegExp(r'habit|success|mindset|motivat|inspir|happiness|wisdom|purpose|productiv', caseSensitive: false),
    Mood.escape: RegExp(r'magic|dragon|wizard|space|planet|kingdom|quest|time travel|adventure|myth|legend|gods', caseSensitive: false),
    Mood.thoughtful: RegExp(r'literary|moving|profound|war|history|memoir|reflect|identity|grief|humanity', caseSensitive: false),
  };

  /// How well a book fits a mood: 0 = not at all.
  static double moodFit(Book b, Mood mood) {
    if (mood == Mood.any) return 1;
    final known = _known[TbrPlanner.norm(b.title)] ??
        (TbrPlanner.seriesOf(b) == null ? null : _known.entries.where((e) => TbrPlanner.norm(b.title).startsWith(e.key) && e.key.length > 5).firstOrNull?.value);
    if (known != null) return known.contains(mood) ? 4 : 0;
    var score = 0.0;
    if (b.moods.any((m) => _moodTags[mood]!.contains(m))) score += 3;
    final text = '${b.title} ${b.subtitle} ${b.summary}';
    if (_keywords[mood]!.hasMatch(text)) score += 2;
    if (_moodWords[mood]?.hasMatch(b.title) ?? false) score += 1.5;
    if (_moodGenres[mood]!.contains(b.genre)) score += mood == Mood.cozy && b.genre == 'Romance' ? 0 : 1.5;
    return score >= 1.5 ? score : 0;
  }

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
    bool kids = false,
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

      final isKids = b.genre == "Children's" || b.genre == 'Comics';
      if (isKids != kids) continue;

      if (mood != Mood.any) {
        final fit = moodFit(b, mood);
        if (fit == 0) continue;
        score += fit;
        why.add('Just right for a ${mood.label.replaceAll(RegExp(r'^\W+'), '').toLowerCase()} mood');
      }

      // series order: next in a series you started, and never jump ahead
      final s = TbrPlanner.seriesOf(b);
      if (s != null) {
        if (!identical(seriesNext[s.$1], b)) continue;
        if (seriesDone.containsKey(s.$1)) {
          score += 2.5;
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
    // keep the picks varied: one book per author, at most two of a genre
    final picked = <Suggestion>[];
    final authors = <String>{};
    final genres = <String, int>{};
    for (final x in out) {
      final a = x.book.firstAuthor.toLowerCase();
      if (a.isNotEmpty && authors.contains(a)) continue;
      if ((genres[x.book.genre] ?? 0) >= (mood == Mood.any ? 1 : 2)) continue;
      picked.add(x);
      authors.add(a);
      genres.update(x.book.genre, (v) => v + 1, ifAbsent: () => 1);
      if (picked.length == count) break;
    }
    for (final x in out) {
      if (picked.length >= count) break;
      if (!picked.contains(x)) picked.add(x);
    }
    return picked;
  }

  static String _lengthWhy(Book b) {
    final p = b.pages ?? 0;
    if (p > 0) return p < 200 ? 'Short — $p pages' : (p > 450 ? 'A big one — $p pages' : '$p pages');
    return 'From your unread pile';
  }
}
