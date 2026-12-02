import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../services/cover_service.dart';
import '../services/file_channel.dart';
import '../services/library_store.dart';
import '../services/reel_render.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';

void openBookReel(BuildContext context, Book b) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => BookReelScreen(bookId: b.id)));

/// Words for the hook and the "vibes" list, from the book itself.
class BookReelText {
  static bool finished(Book b) => b.status == ReadStatus.read;

  static String hook(Book b) {
    final g = b.genre;
    final done = finished(b);
    if (done) {
      return switch (g) {
        'Thriller & Mystery' => 'just finished this thriller and I need to talk about that ending 😳',
        'Romance' => 'just finished this and I’m not okay 😭💗',
        'Fantasy & Sci-Fi' => 'how do I go back to real life after this world 🐉',
        'Self-help' => 'finished this and I’m changing my whole life 🌱',
        _ => 'just finished this and I can’t stop thinking about it 🥲',
      };
    }
    return switch (g) {
      'Thriller & Mystery' => 'this thriller has me sleeping with the lights on 🔪',
      'Romance' => 'currently obsessed with this romance 😩💗',
      'Fantasy & Sci-Fi' => 'I’ve been sucked into another world 🐉',
      'Self-help' => 'the book that’s quietly changing my life 🌱',
      'Mythology' => 'gods, legends and plot twists… I’m hooked 🔱',
      'Literary Fiction' || 'Classics' => 'this book is doing things to my heart 🥲',
      'Non-fiction' => 'my brain is growing with every page 🧠',
      "Children's" => 'reading this with my little one and we love it 💛',
      _ => 'POV: you finally started the book everyone’s talking about 📖',
    };
  }

  static const _tropes = [
    'enemies to lovers', 'friends to lovers', 'grumpy sunshine', 'grumpy x sunshine', 'slow burn', 'slow-burn',
    'forced proximity', 'second chance', 'fake dating', 'small town', 'found family', 'morally grey', 'dark academia',
    'unreliable narrator', 'plot twist', 'locked room', 'serial killer', 'magic system', 'chosen one', 'time travel',
    'workplace romance', 'office romance', 'billionaire', 'forbidden', 'age gap', 'coming of age', 'retelling',
    'single dad', 'one bed', 'secret identity', 'heist', 'revenge', 'stalker', 'bully romance', 'monster romance',
    'cozy mystery', 'vacation romance', 'frenemies to lovers', 'black cat golden retriever',
  ];
  static const _moodLines = {
    'cozy': 'cozy vibes ☕', 'dark': 'dark & twisty 🖤', 'romantic': 'swoony romance 💗', 'funny': 'laugh-out-loud 😂',
    'mysterious': 'page-turning mystery 🔍', 'slow burn': 'slow burn 🔥', 'adventurous': 'big adventure 🗺️',
    'emotional': 'bring tissues 🥲', 'inspiring': 'so inspiring ✨', 'fast-paced': 'can’t-put-it-down pace ⚡',
    'twisty': 'twists you won’t see coming 🌀', 'hopeful': 'hopeful & warm 🌷', 'reflective': 'makes you think 💭',
  };
  static const _genreLines = {
    'Thriller & Mystery': ['twists you won’t see coming 🌀', 'can’t-put-it-down pace ⚡', 'trust no one 👀'],
    'Romance': ['butterflies on every page 🦋', 'swoony romance 💗', 'kicking my feet 🙈'],
    'Fantasy & Sci-Fi': ['epic world-building 🌌', 'magic everywhere ✨', 'found family 🫶'],
    'Self-help': ['highlight-worthy lines 🖍️', 'actually useful advice ✅', 'mindset shift 🌱'],
    'Literary Fiction': ['beautiful writing 🖋️', 'big feelings 🥲', 'characters that stay with you 💭'],
    'Classics': ['timeless for a reason 📜', 'beautiful writing 🖋️', 'big ideas 💭'],
    'Mythology': ['gods & legends 🔱', 'epic battles ⚔️', 'stories older than time 📜'],
    'Non-fiction': ['mind-blowing facts 🤯', 'easy to read 📖', 'so much to learn 🧠'],
    "Children's": ['fun for all ages 🎈', 'bedtime favourite 🌙', 'giggles guaranteed 😄'],
  };

  static List<String> tropes(Book b) {
    final out = <String>[];
    final text = '${b.subtitle} ${b.summary} ${b.review}'.toLowerCase();
    for (final t in _tropes) {
      if (text.contains(t) && out.length < 4) {
        final nice = t.replaceAll('-', ' ').replaceAll(' x ', ' × ');
        if (!out.any((o) => o.toLowerCase().startsWith(nice.split(' ').first) && o.toLowerCase().contains(nice.split(' ').last))) {
          out.add(nice);
        }
      }
    }
    for (final m in b.moods) {
      final l = _moodLines[m];
      if (l != null && out.length < 4 && !out.contains(l)) out.add(l);
    }
    for (final l in _genreLines[b.genre] ?? const ['a total page-turner 📖', 'can’t stop reading 🌙', 'already recommending it 💌']) {
      if (out.length < 3 && !out.contains(l)) out.add(l);
    }
    return out;
  }
}

/// Scene times for one book's reel: (name, start, animation ends, end).
List<(String, double, double, double)> bookReelScenes(Book b, int tropeCount) {
  final out = <(String, double, double, double)>[];
  var t = 0.0;
  void add(String n, double anim, double len) {
    out.add((n, t, t + anim, t + len));
    t += len;
  }

  add('hook', 0.7, 2.2);
  add('cover', 1.6, 2.4);
  add('vibes', 0.5 + 0.45 * tropeCount, 1.4 + 0.45 * tropeCount);
  add('progress', 1.3, 2.2);
  if (b.quote.trim().isNotEmpty) add('quote', 1.8, 3.0);
  add('rating', 0.9, 1.6);
  add('cta', 0.6, 2.4);
  return out;
}

double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

/// One frame (360×640) of a book's reel at time [t].
class BookReelFrame extends StatelessWidget {
  final double t;
  final Book book;
  final String hook;
  final List<String> tropes;
  final double? hoursLeft;
  final int? finishedInDays;
  final bool real;
  const BookReelFrame({
    super.key,
    required this.t,
    required this.book,
    required this.hook,
    required this.tropes,
    this.hoursLeft,
    this.finishedInDays,
    this.real = true,
  });

  static const _rose = Color(0xFFFF4D8D);

  TextStyle _cap(double size, {Color color = Colors.black}) =>
      GoogleFonts.montserrat(fontSize: size, fontWeight: FontWeight.w800, color: color, height: 1.25);

  Widget _pill(String text, {double size = 20, Color bg = Colors.white, Color fg = Colors.black, double angle = -0.02}) =>
      Transform.rotate(
        angle: angle,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: Text(text, textAlign: TextAlign.center, style: _cap(size, color: fg)),
        ),
      );

  Widget _fade(double o, Offset off, Widget c) =>
      Opacity(opacity: o.clamp(0.0, 1.0), child: Transform.translate(offset: off, child: c));

  @override
  Widget build(BuildContext context) {
    final scenes = bookReelScenes(book, tropes.length);
    final cur = scenes.lastWhere((s) => t >= s.$2, orElse: () => scenes.first);
    final u = t - cur.$2;
    final done = BookReelText.finished(book);
    final zoom = 1.18 + 0.06 * math.sin(t / 3);
    final scene = switch (cur.$1) {
      'hook' => _hook(u),
      'cover' => _cover(u),
      'vibes' => _vibes(u),
      'progress' => _progress(u, done),
      'quote' => _quote(u),
      'rating' => _rating(u, done),
      _ => _cta(u, done),
    };
    return SizedBox(
      width: 360,
      height: 640,
      child: ClipRect(
        child: Stack(children: [
          // blurred cover fills the background
          Positioned.fill(
            child: Transform.scale(
              scale: zoom,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28, tileMode: TileMode.clamp),
                child: OverflowBox(
                  maxWidth: 440,
                  maxHeight: 660,
                  child: BookCover(book: book, width: 440, showReal: real),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black.withValues(alpha: 0.30), Colors.black.withValues(alpha: 0.55), Colors.black.withValues(alpha: 0.75)],
                ),
              ),
            ),
          ),
          Positioned(
            top: 34,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(color: _rose, borderRadius: BorderRadius.circular(20)),
                child: Text(done ? '✅ JUST FINISHED' : '📖 CURRENTLY READING',
                    style: GoogleFonts.montserrat(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 1.4)),
              ),
            ),
          ),
          Positioned.fill(child: scene),
          // thin progress line at the very top, like stories
          Positioned(
            top: 0,
            left: 0,
            child: Container(height: 3, width: 360 * (t / scenes.last.$4).clamp(0.0, 1.0), color: Colors.white.withValues(alpha: 0.8)),
          ),
        ]),
      ),
    );
  }

  Widget _cover(double u, {double w = 200, double top = 92}) {
    final a = Curves.easeOutBack.transform(_seg(u, 0, 1.1));
    final shine = _seg(u, 0.9, 1.6);
    final txt = Curves.easeOutCubic.transform(_seg(u, 0.8, 1.3));
    final m = Matrix4.identity()
      ..setEntry(3, 2, 0.0012)
      ..rotateY((1 - a) * 1.3);
    return Column(children: [
      SizedBox(height: top),
      Transform(
        alignment: Alignment.center,
        transform: m,
        child: Transform.scale(
          scale: 0.7 + 0.3 * a,
          child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 30, offset: Offset(0, 14))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Stack(children: [
              BookCover(book: book, width: w, showReal: real),
              if (shine > 0 && shine < 1)
                Positioned.fill(
                  child: Transform.translate(
                    offset: Offset(-w + 2 * w * shine, 0),
                    child: Transform.rotate(
                      angle: 0.35,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [
                            Colors.white.withValues(alpha: 0),
                            Colors.white.withValues(alpha: 0.55),
                            Colors.white.withValues(alpha: 0),
                          ], stops: const [0.35, 0.5, 0.65]),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
        ),
      ),
      SizedBox(height: top == 0 ? 12 : 26),
      _fade(txt, Offset(0, 16 * (1 - txt)), Padding(
        padding: const EdgeInsets.symmetric(horizontal: 26),
        child: Column(children: [
          Text(book.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.playfairDisplay(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white, height: 1.1)),
          if (book.author.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('by ${book.firstAuthor}', style: GoogleFonts.montserrat(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white70)),
          ],
        ]),
      )),
    ]);
  }

  Widget _hook(double u) {
    final a = Curves.easeOutBack.transform(_seg(u, 0.05, 0.6));
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 26),
        child: Transform.scale(scale: 0.5 + 0.5 * a, child: Opacity(opacity: _seg(u, 0, 0.25), child: _pill(hook, size: 23))),
      ),
    );
  }

  Widget _vibes(double u) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 0),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _fade(_seg(u, 0, 0.3), Offset.zero, Text('the vibes ✨', style: GoogleFonts.caveat(fontSize: 46, fontWeight: FontWeight.w700, color: Colors.white))),
        const SizedBox(height: 14),
        for (var i = 0; i < tropes.length; i++)
          Builder(builder: (c) {
            final p = Curves.easeOutCubic.transform(_seg(u, 0.4 + 0.45 * i, 0.75 + 0.45 * i));
            return _fade(p, Offset(-40 * (1 - p), 0), Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: _rose, borderRadius: BorderRadius.circular(8)),
                  child: Transform.scale(scale: Curves.easeOutBack.transform(_seg(u, 0.6 + 0.45 * i, 0.85 + 0.45 * i)),
                      child: const Icon(Icons.check_rounded, color: Colors.white, size: 22)),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(tropes[i], style: _cap(19, color: Colors.white))),
              ]),
            ));
          }),
      ]),
    );
  }

  Widget _progress(double u, bool done) {
    final total = book.pages ?? 0;
    final now = done ? total : book.currentPage;
    final pct = total > 0 ? (now / total).clamp(0.0, 1.0) : 0.0;
    final p = Curves.easeOutCubic.transform(_seg(u, 0.1, 1.2));
    final shown = (now * p).round();
    final sub = done
        ? (finishedInDays != null ? 'finished in $finishedInDays ${finishedInDays == 1 ? 'day' : 'days'} 🏁' : 'all done 🏁')
        : [
            '${(pct * 100).round()}% in',
            if (hoursLeft != null) '~${hoursLeft! < 1 ? '${(hoursLeft! * 60).round()} min' : '${hoursLeft!.round()} h'} to go',
          ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 30),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (total > 0) ...[
          Text(done ? 'pages read' : 'I’m on page', style: GoogleFonts.montserrat(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white70)),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: '$shown', style: GoogleFonts.montserrat(fontSize: 76, fontWeight: FontWeight.w900, color: Colors.white)),
              TextSpan(text: ' / $total', style: GoogleFonts.montserrat(fontSize: 26, fontWeight: FontWeight.w700, color: Colors.white60)),
            ]),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(children: [
              Container(height: 16, color: Colors.white24),
              FractionallySizedBox(widthFactor: pct * p, child: Container(height: 16, color: _rose)),
            ]),
          ),
          const SizedBox(height: 14),
          _fade(_seg(u, 0.8, 1.2), Offset.zero, _pill(sub, size: 17)),
        ] else
          _pill(done ? 'finished it! 🏁' : 'just getting started 👀', size: 24),
      ]),
    );
  }

  Widget _quote(double u) {
    final q = book.quote.trim();
    final n = (q.length * _seg(u, 0.3, 1.8)).round();
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 26),
        child: _fade(_seg(u, 0, 0.3), Offset(0, 20 * (1 - _seg(u, 0, 0.3))), Container(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBF3),
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 24, offset: Offset(0, 10))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('the line that got me', style: GoogleFonts.caveat(fontSize: 24, fontWeight: FontWeight.w700, color: _rose)),
            const SizedBox(height: 6),
            Text('“${q.substring(0, n.clamp(0, q.length))}${n < q.length ? '|' : '”'}',
                maxLines: 9,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.playfairDisplay(fontSize: q.length > 160 ? 16 : 19, fontStyle: FontStyle.italic, color: const Color(0xFF2A1F1A), height: 1.35)),
          ]),
        )),
      ),
    );
  }

  Widget _rating(double u, bool done) {
    final r = book.rating;
    final head = done ? 'my rating' : 'rating so far';
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _fade(_seg(u, 0, 0.25), Offset.zero, Text(head, style: GoogleFonts.caveat(fontSize: 40, fontWeight: FontWeight.w700, color: Colors.white))),
        const SizedBox(height: 10),
        if (r > 0)
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < 5; i++)
              Builder(builder: (c) {
                final p = Curves.easeOutBack.transform(_seg(u, 0.15 + i * 0.12, 0.45 + i * 0.12));
                final full = r >= i + 1, half = !full && r > i;
                return Transform.scale(
                  scale: p,
                  child: Icon(full ? Icons.star_rounded : (half ? Icons.star_half_rounded : Icons.star_outline_rounded),
                      size: 54, color: const Color(0xFFFFC83D)),
                );
              }),
          ])
        else
          _pill('too early to tell 👀', size: 22),
      ]),
    );
  }

  Widget _cta(double u, bool done) {
    final a = Curves.easeOutBack.transform(_seg(u, 0, 0.5));
    return Column(children: [
      const SizedBox(height: 84),
      Transform.scale(scale: 0.6 + 0.4 * a, child: _cover(9, w: 120, top: 0)),
      const Spacer(),
      Transform.scale(
        scale: 0.6 + 0.4 * a,
        child: _pill(done ? 'have you read it? tell me your rating 👇' : 'have you read it? 👇\nno spoilers please 🤫', size: 21),
      ),
      const SizedBox(height: 16),
      _fade(_seg(u, 0.3, 0.6), Offset.zero,
          Text('#currentlyreading #booktok #bookstagram', style: GoogleFonts.montserrat(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white70))),
      const SizedBox(height: 50),
    ]);
  }
}

class BookReelScreen extends StatefulWidget {
  final String bookId;
  const BookReelScreen({super.key, required this.bookId});
  @override
  State<BookReelScreen> createState() => _BookReelScreenState();
}

class _BookReelScreenState extends State<BookReelScreen> with SingleTickerProviderStateMixin {
  final _key = GlobalKey();
  late final AnimationController _play = AnimationController(vsync: this, duration: const Duration(seconds: 30))..repeat();
  late TextEditingController _hook;
  late TextEditingController _tropes;
  double? renderT;
  bool busy = false;
  String status = '';

  @override
  void initState() {
    super.initState();
    final b = context.read<LibraryStore>().byId(widget.bookId)!;
    _hook = TextEditingController(text: BookReelText.hook(b));
    _tropes = TextEditingController(text: BookReelText.tropes(b).join(', '));
  }

  @override
  void dispose() {
    _play.dispose();
    _hook.dispose();
    _tropes.dispose();
    super.dispose();
  }

  List<String> get _tropeList => _tropes.text.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).take(5).toList();

  Future<void> _make(Book b, double total) async {
    setState(() {
      busy = true;
      status = 'Getting the cover ready…';
    });
    _play.stop();
    try {
      await GoogleFonts.pendingFonts();
      final n = CoverService.instance.coverFor(b);
      for (var k = 0; k < 40 && n.value == null; k++) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
      if (n.value != null && n.value!.isNotEmpty && mounted) await precacheImage(NetworkImage(n.value!), context);
      final scenes = bookReelScenes(b, _tropeList.length);
      final path = await ReelRender.render(
        key: _key,
        frames: ReelRender.frames([for (final s in scenes) (s.$2, s.$3, s.$4)]),
        show: (t) => setState(() => renderT = t),
        progress: (p) => setState(() => status = 'Making your Reel… ${(p * 100).round()}%'),
        alive: () => mounted,
      );
      if (path == null || !mounted) return;
      setState(() => status = 'Done! Pick Instagram → Reels in the share sheet.');
      await FileChannel.shareFile(path, '${b.title} reel.mp4', 'video/mp4', title: 'Share your Reel');
    } catch (e) {
      if (mounted) setState(() => status = 'Could not make the video: $e');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          renderT = null;
        });
        _play.repeat();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final b = store.byId(widget.bookId);
    if (b == null) return const Scaffold(body: Center(child: Text('Book not found')));
    final st = store.readingStats;
    final left = b.pages == null ? null : (b.pages! - b.currentPage).clamp(0, 100000);
    final hrs = left == null ? null : st.hoursFor(b, left);
    final days = b.start != null && b.end != null ? b.end!.difference(b.start!).inDays + 1 : null;
    final scenes = bookReelScenes(b, _tropeList.length);
    final total = scenes.last.$4;
    return Scaffold(
      appBar: AppBar(title: Text(BookReelText.finished(b) ? '“Just finished” Reel' : '“Currently reading” Reel')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Center(
            child: SizedBox(
              height: 460,
              child: FittedBox(
                child: AnimatedBuilder(
                  animation: _play,
                  builder: (c, _) => RepaintBoundary(
                    key: _key,
                    child: BookReelFrame(
                      t: renderT ?? (_play.value * 30) % total,
                      book: b,
                      hook: _hook.text,
                      tropes: _tropeList,
                      hoursLeft: hrs,
                      finishedInDays: days,
                      real: store.showCovers,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text('${total.toStringAsFixed(0)} seconds · 9:16', textAlign: TextAlign.center, style: const TextStyle(color: AppColors.mute)),
          const SizedBox(height: 12),
          TextField(
            controller: _hook,
            enabled: !busy,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Hook (the first line people see)', border: OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _tropes,
            enabled: !busy,
            decoration: const InputDecoration(labelText: 'The vibes (separate with commas)', border: OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
          ),
          if (b.quote.trim().isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Tip: save a favourite quote on the book page and it gets its own scene.',
                  style: TextStyle(color: AppColors.mute, fontSize: 12)),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: busy ? null : () => _make(b, total),
            icon: busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.movie_creation_outlined),
            label: Text(busy ? 'Making…' : 'Make the Reel'),
          ),
          if (status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(status, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          const SizedBox(height: 8),
          const Text('No sound — add a trending song in Instagram. Keep the app open while it’s made (about 30 seconds).',
              textAlign: TextAlign.center, style: TextStyle(color: AppColors.mute, fontSize: 12)),
        ],
      ),
    );
  }
}
