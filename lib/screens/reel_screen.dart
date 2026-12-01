import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../services/cover_service.dart';
import '../services/file_channel.dart';
import '../services/library_store.dart';
import '../services/tbr_planner.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';

void openReel(BuildContext context, String month) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => ReelScreen(month: month)));

class ReelLook {
  final String name;
  final List<Color> bg;
  final Color ink, soft, accent;
  const ReelLook(this.name, this.bg, this.ink, this.soft, this.accent);
}

const reelLooks = [
  ReelLook('Plum night', [Color(0xFF4E2343), Color(0xFF1E0F22)], Color(0xFFFBEEF2), Color(0xFFE2C6D3), Color(0xFFF0AC2E)),
  ReelLook('Blush', [Color(0xFFFDE8DC), Color(0xFFF2B8C6)], Color(0xFF3A1F2B), Color(0xFF7A4B5E), Color(0xFFC2416B)),
  ReelLook('Midnight', [Color(0xFF1B2A4A), Color(0xFF080D1A)], Color(0xFFF5F1E8), Color(0xFFB9C0D4), Color(0xFFE9B949)),
  ReelLook('Sage', [Color(0xFFEAF0E4), Color(0xFFC9D8C0)], Color(0xFF1F2E1F), Color(0xFF55684F), Color(0xFF9C5B34)),
  ReelLook('Cream', [Color(0xFFFBF6EE), Color(0xFFEFE3D0)], Color(0xFF2A1F1A), Color(0xFF7D6A5C), Color(0xFFB4532A)),
];

/// The reel's timing, in seconds.
class ReelTiming {
  static const intro = 2.2, perBook = 1.5, outro = 3.2, fps = 24;
  static int shown(int n) => math.min(n, 10);
  static double total(int n) => intro + perBook * shown(n) + outro;

  /// Frames to draw: (time, how many video frames it fills). Still moments are
  /// drawn once and repeated, which keeps rendering quick.
  static List<(double, int)> frames(int n) {
    final out = <(double, int)>[];
    void moving(double a, double b) {
      for (var f = (a * fps).round(); f < (b * fps).round(); f++) {
        out.add((f / fps, 1));
      }
    }

    void still(double a, double b) => out.add((a, ((b - a) * fps).round()));
    moving(0, 1.8);
    still(1.8, intro);
    for (var i = 0; i < shown(n); i++) {
      final s = intro + i * perBook;
      moving(s, s + 0.55);
      still(s + 0.55, s + 1.2);
      moving(s + 1.2, s + perBook);
    }
    final o = intro + perBook * shown(n);
    moving(o, o + 1.6);
    still(o + 1.6, o + outro);
    return out;
  }
}

double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

/// One frame of the reel at time [t]. 360×640 logical pixels.
class ReelFrame extends StatelessWidget {
  final double t;
  final List<Book> books;
  final String month;
  final int year;
  final ReelLook look;
  final bool ticks, real;
  const ReelFrame({
    super.key,
    required this.t,
    required this.books,
    required this.month,
    required this.year,
    required this.look,
    this.ticks = false,
    this.real = true,
  });

  @override
  Widget build(BuildContext context) {
    final n = ReelTiming.shown(books.length);
    final outroAt = ReelTiming.intro + ReelTiming.perBook * n;
    Widget scene;
    if (t < ReelTiming.intro) {
      scene = _intro(t);
    } else if (t < outroAt) {
      final i = ((t - ReelTiming.intro) / ReelTiming.perBook).floor().clamp(0, n - 1);
      scene = _book(i, t - ReelTiming.intro - i * ReelTiming.perBook, n);
    } else {
      scene = _outro(t - outroAt);
    }
    return Container(
      width: 360,
      height: 640,
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: look.bg),
      ),
      child: Stack(children: [
        for (final s in const [(0.1, 0.1, 10.0), (0.85, 0.16, 7.0), (0.15, 0.78, 8.0), (0.9, 0.7, 11.0), (0.5, 0.05, 6.0), (0.7, 0.92, 9.0)])
          Positioned(
            left: 360 * s.$1,
            top: 640 * s.$2 + math.sin(t * 1.3 + s.$1 * 9) * 6,
            child: Text('✦', style: TextStyle(fontSize: s.$3, color: look.accent.withValues(alpha: 0.55))),
          ),
        Positioned.fill(child: scene),
      ]),
    );
  }

  Widget _fade(double o, Offset off, Widget c) =>
      Opacity(opacity: o.clamp(0.0, 1.0), child: Transform.translate(offset: off, child: c));

  Widget _cover(Book b, double w) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 8))],
        ),
        child: Stack(children: [
          ClipRRect(borderRadius: BorderRadius.circular(5), child: BookCover(book: b, width: w, showReal: real)),
          if (ticks && b.status == ReadStatus.read)
            Positioned(
              right: 4,
              top: 4,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(color: Color(0xFF2E7D32), shape: BoxShape.circle),
                child: Icon(Icons.check, size: w * 0.16, color: Colors.white),
              ),
            ),
        ]),
      );

  Widget _intro(double t) {
    final a = Curves.easeOutCubic.transform(_seg(t, 0.1, 0.8));
    final b = Curves.easeOutBack.transform(_seg(t, 0.5, 1.1));
    final c = _seg(t, 0.9, 1.3);
    final d = Curves.easeOutCubic.transform(_seg(t, 1.0, 1.8));
    final fan = books.take(5).toList();
    final read = books.where((x) => x.status == ReadStatus.read).length;
    return Column(children: [
      const SizedBox(height: 150),
      _fade(_seg(t, 0, 0.4), Offset.zero,
          Text('MY $year READING', style: GoogleFonts.inter(fontSize: 11, letterSpacing: 3, fontWeight: FontWeight.w700, color: look.soft))),
      const SizedBox(height: 8),
      _fade(a, Offset(0, 30 * (1 - a)),
          Text(month, style: GoogleFonts.playfairDisplay(fontSize: 62, fontWeight: FontWeight.w800, color: look.ink, height: 1))),
      Transform.scale(
        scale: 0.6 + 0.4 * b,
        child: Opacity(
          opacity: _seg(t, 0.5, 0.8),
          child: Text(ticks ? 'wrap-up' : 'TBR', style: GoogleFonts.caveat(fontSize: 58, fontWeight: FontWeight.w700, color: look.accent, height: 1)),
        ),
      ),
      const SizedBox(height: 6),
      _fade(c, Offset.zero,
          Text(ticks ? '$read of ${books.length} read' : '${books.length} books to read',
              style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600, color: look.soft))),
      const Spacer(),
      SizedBox(
        height: 200,
        child: Stack(alignment: Alignment.bottomCenter, clipBehavior: Clip.none, children: [
          for (var i = 0; i < fan.length; i++)
            Positioned(
              bottom: -60 + 80 * d,
              child: Transform.rotate(
                alignment: Alignment.bottomCenter,
                angle: fan.length == 1 ? 0.0 : (-0.5 + i / (fan.length - 1)) * 0.7 * d,
                child: Opacity(opacity: d, child: _cover(fan[i], 92)),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 40),
    ]);
  }

  Widget _book(int i, double u, int n) {
    final b = books[i];
    final inn = Curves.easeOutCubic.transform(_seg(u, 0, 0.45));
    final out = Curves.easeInCubic.transform(_seg(u, 1.2, ReelTiming.perBook));
    final text = Curves.easeOutCubic.transform(_seg(u, 0.15, 0.55));
    final x = 280 * (1 - inn) - 320 * out;
    final rot = 0.18 * (1 - inn) - 0.12 * out;
    final done = ticks && b.status == ReadStatus.read;
    return Stack(children: [
      Positioned(
        top: 40,
        right: 18,
        child: Opacity(
          opacity: 0.18 * inn * (1 - out),
          child: Text((i + 1).toString().padLeft(2, '0'),
              style: GoogleFonts.playfairDisplay(fontSize: 150, fontWeight: FontWeight.w900, color: look.ink, height: 1)),
        ),
      ),
      Column(children: [
        const SizedBox(height: 110),
        Transform.translate(
          offset: Offset(x, 0),
          child: Transform.rotate(angle: rot, child: Transform.scale(scale: 0.85 + 0.15 * inn, child: _cover(b, 190))),
        ),
        const SizedBox(height: 26),
        _fade(text * (1 - out), Offset(0, 18 * (1 - text)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(children: [
                Text(b.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.playfairDisplay(fontSize: 25, fontWeight: FontWeight.w700, color: look.ink, height: 1.15)),
                if (b.author.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(b.firstAuthor, style: GoogleFonts.inter(fontSize: 14, color: look.soft)),
                ],
                if (b.genre.isNotEmpty || done) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: look.accent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
                    child: Text(done ? '✓ read' : b.genre,
                        style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: look.accent, letterSpacing: 0.5)),
                  ),
                ],
              ]),
            )),
        const Spacer(),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var k = 0; k < n; k++)
            Container(
              width: k == i ? 18 : 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: k <= i ? look.accent : look.soft.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ]),
        const SizedBox(height: 46),
      ]),
    ]);
  }

  Widget _outro(double u) {
    final grid = books.take(9).toList();
    final cols = grid.length <= 4 ? 2 : 3;
    final cw = cols == 2 ? 112.0 : 88.0;
    final cap = _seg(u, 1.0, 1.4);
    return Column(children: [
      const SizedBox(height: 56),
      _fade(_seg(u, 0, 0.3), Offset.zero,
          Text('$month ${ticks ? 'wrap-up' : 'TBR'}',
              style: GoogleFonts.playfairDisplay(fontSize: 30, fontWeight: FontWeight.w800, color: look.ink))),
      const SizedBox(height: 14),
      Expanded(
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: 330,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (var i = 0; i < grid.length; i++)
                    Transform.scale(
                      scale: Curves.easeOutBack.transform(_seg(u, 0.1 + i * 0.08, 0.5 + i * 0.08)),
                      child: _cover(grid[i], cw),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      _fade(cap, Offset(0, 12 * (1 - cap)),
          Text(ticks ? 'What should I read next?' : 'Which one should I read first?',
              textAlign: TextAlign.center, style: GoogleFonts.caveat(fontSize: 32, fontWeight: FontWeight.w700, color: look.accent))),
      _fade(cap, Offset.zero, Text('tell me in the comments ↓', style: GoogleFonts.inter(fontSize: 12, color: look.soft))),
      const SizedBox(height: 14),
      _fade(cap, Offset.zero, Text('#tbr  #bookstagram  #booktok', style: GoogleFonts.inter(fontSize: 11, color: look.soft))),
      const SizedBox(height: 46),
    ]);
  }
}

/// Preview + "Make the Reel" (renders frames and encodes an MP4 on the phone).
class ReelScreen extends StatefulWidget {
  final String month;
  const ReelScreen({super.key, required this.month});
  @override
  State<ReelScreen> createState() => _ReelScreenState();
}

class _ReelScreenState extends State<ReelScreen> with SingleTickerProviderStateMixin {
  static const _video = MethodChannel('kosha/video');
  final _key = GlobalKey();
  late final AnimationController _play = AnimationController(vsync: this, duration: const Duration(seconds: 20))..repeat();
  int look = 0;
  bool ticks = false;
  double? renderT; // set while rendering
  String status = '';
  bool busy = false;

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  Future<void> _waitCovers(List<Book> books) async {
    await GoogleFonts.pendingFonts();
    final notes = [for (final b in books) CoverService.instance.coverFor(b)];
    for (var k = 0; k < 40 && notes.any((n) => n.value == null); k++) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
    if (!mounted) return;
    final urls = notes.map((n) => n.value).whereType<String>().where((u) => u.isNotEmpty);
    await Future.wait(urls.map((u) => precacheImage(NetworkImage(u), context)));
  }

  Future<void> _make(List<Book> books) async {
    setState(() {
      busy = true;
      status = 'Getting covers ready…';
    });
    _play.stop();
    try {
      await _waitCovers(books);
      final frames = ReelTiming.frames(books.length);
      await _video.invokeMethod('start', {'w': 720, 'h': 1280, 'fps': ReelTiming.fps});
      for (var k = 0; k < frames.length; k++) {
        if (!mounted) return;
        setState(() {
          renderT = frames[k].$1;
          status = 'Making your Reel… ${(100 * k / frames.length).round()}%';
        });
        await WidgetsBinding.instance.endOfFrame;
        final box = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await box.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        img.dispose();
        await _video.invokeMethod('frame', {'rgba': bytes!.buffer.asUint8List(), 'repeat': frames[k].$2});
      }
      final path = await _video.invokeMethod<String>('finish');
      if (!mounted) return;
      setState(() => status = 'Done! Pick Instagram → Reels in the share sheet.');
      final name = '${TbrPlanner.label(widget.month)} TBR reel.mp4';
      await FileChannel.shareFile(path!, name, 'video/mp4', title: 'Share your Reel');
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
    final books = store.tbrMonths.where((m) => m.$1 == widget.month).firstOrNull?.$2 ?? const <Book>[];
    final d = TbrPlanner.dateOf(widget.month);
    final total = ReelTiming.total(books.length);
    return Scaffold(
      appBar: AppBar(title: const Text('Instagram Reel')),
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
                    child: ReelFrame(
                      t: renderT ?? (_play.value * 20) % total,
                      books: books,
                      month: TbrPlanner.months[d.month - 1],
                      year: d.year,
                      look: reelLooks[look],
                      ticks: ticks,
                      real: store.showCovers,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text('${total.toStringAsFixed(0)} seconds · 9:16 · ${books.length > 10 ? 'first 10 books' : '${books.length} books'}',
              textAlign: TextAlign.center, style: const TextStyle(color: AppColors.mute)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (var i = 0; i < reelLooks.length; i++)
              ChoiceChip(
                label: Text(reelLooks[i].name),
                avatar: CircleAvatar(backgroundColor: reelLooks[i].bg.first),
                selected: look == i,
                onSelected: busy ? null : (_) => setState(() => look = i),
              ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: ticks,
            onChanged: busy ? null : (v) => setState(() => ticks = v),
            title: const Text('Month wrap-up'),
            subtitle: const Text('Tick the books I’ve read'),
          ),
          FilledButton.icon(
            onPressed: busy || books.isEmpty ? null : () => _make(books),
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
          const Text(
            'It has no sound, so add a trending song in Instagram when you post. Keep the app open while it’s being made '
            '(about half a minute).',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.mute, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
