import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../services/cover_service.dart';
import '../services/file_channel.dart';
import '../services/library_store.dart';
import '../services/tbr_planner.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';
import 'reel_screen.dart';

void openTbrShare(BuildContext context, String month) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => TbrShareScreen(month: month)));

enum Template { polaroid, shelf, editorial, fan, journal }

extension TemplateX on Template {
  String get label => switch (this) {
        Template.polaroid => 'Polaroid wall',
        Template.shelf => 'Cozy shelf',
        Template.editorial => 'Magazine',
        Template.fan => 'Fanned stack',
        Template.journal => 'Journal page',
      };
  Color get swatch => switch (this) {
        Template.polaroid => const Color(0xFFF3EADF),
        Template.shelf => const Color(0xFFB98B64),
        Template.editorial => const Color(0xFF1B1B1B),
        Template.fan => const Color(0xFFF3B6C3),
        Template.journal => const Color(0xFFA9C4E8),
      };
}

/// Makes a shareable picture of one month's TBR — 4:5 post or 9:16 story.
class TbrShareScreen extends StatefulWidget {
  final String month;
  const TbrShareScreen({super.key, required this.month});
  @override
  State<TbrShareScreen> createState() => _TbrShareScreenState();
}

class _TbrShareScreenState extends State<TbrShareScreen> {
  final _key = GlobalKey();
  bool story = false;
  bool ticks = false;
  Template tpl = Template.polaroid;
  bool busy = false;

  Future<void> _share(List<Book> books) async {
    setState(() => busy = true);
    try {
      // make sure fonts and covers are loaded before the picture is taken
      await GoogleFonts.pendingFonts();
      final urls = [for (final b in books) CoverService.instance.coverFor(b).value].whereType<String>().where((u) => u.isNotEmpty);
      await Future.wait(urls.map((u) => precacheImage(NetworkImage(u), context).catchError((_) {})));
      await Future.delayed(const Duration(milliseconds: 600));
      final box = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await box.toImage(pixelRatio: 1080 / box.size.width);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final name = 'TBR ${TbrPlanner.label(widget.month)} ${tpl.label}${story ? ' story' : ''}.png';
      final f = File('${dir.path}/$name');
      await f.writeAsBytes(png!.buffer.asUint8List());
      final ok = await FileChannel.shareFile(f.path, name, 'image/png', title: 'Share your TBR');
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the share sheet.')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not make the image: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final books = store.tbrMonths.where((m) => m.$1 == widget.month).firstOrNull?.$2 ?? const <Book>[];
    final d = TbrPlanner.dateOf(widget.month);
    final p = _P(
      books: books,
      month: TbrPlanner.months[d.month - 1],
      year: d.year,
      monthNo: d.month,
      story: story,
      ticks: ticks,
      real: store.showCovers,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Share for Instagram')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Center(
            child: Container(
              decoration: BoxDecoration(boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 6))]),
              child: FittedBox(
                child: RepaintBoundary(
                  key: _key,
                  child: SizedBox(width: 360, height: story ? 640 : 450, child: _build(tpl, p)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final t in Template.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(t.label),
                      avatar: CircleAvatar(backgroundColor: t.swatch),
                      selected: tpl == t,
                      onSelected: (_) => setState(() => tpl = t),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Post 4:5'), icon: Icon(Icons.crop_portrait)),
              ButtonSegment(value: true, label: Text('Story 9:16'), icon: Icon(Icons.stay_current_portrait)),
            ],
            selected: {story},
            onSelectionChanged: (s) => setState(() => story = s.first),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: ticks,
            onChanged: (v) => setState(() => ticks = v),
            title: const Text('Tick the books I’ve read'),
            subtitle: const Text('Nice for a month wrap-up'),
          ),
          FilledButton.icon(
            onPressed: busy || books.isEmpty ? null : () => _share(books),
            icon: busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.ios_share),
            label: Text(busy ? 'Making the image…' : 'Share — pick Instagram'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: books.isEmpty ? null : () => openReel(context, widget.month),
            icon: const Icon(Icons.movie_creation_outlined),
            label: const Text('Make an Instagram Reel (video)'),
          ),
          const SizedBox(height: 6),
          const Text('The share sheet also has “Save to device” if you want to post it later.',
              textAlign: TextAlign.center, style: TextStyle(color: AppColors.mute, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _build(Template t, _P p) => switch (t) {
        Template.polaroid => _Polaroid(p),
        Template.shelf => _Shelf(p),
        Template.editorial => _Editorial(p),
        Template.fan => _Fan(p),
        Template.journal => _Journal(p),
      };
}

/// Builds one template on its own (used by the preview test).
@visibleForTesting
Widget tbrTemplate(Template t, List<Book> books, String monthKey, {bool story = false, bool ticks = false}) {
  final d = TbrPlanner.dateOf(monthKey);
  final p = _P(books: books, month: TbrPlanner.months[d.month - 1], year: d.year, monthNo: d.month, story: story, ticks: ticks, real: false);
  return SizedBox(
    width: 360,
    height: story ? 640 : 450,
    child: switch (t) {
      Template.polaroid => _Polaroid(p),
      Template.shelf => _Shelf(p),
      Template.editorial => _Editorial(p),
      Template.fan => _Fan(p),
      Template.journal => _Journal(p),
    },
  );
}

/// What every template gets.
class _P {
  final List<Book> books;
  final String month;
  final int year, monthNo;
  final bool story, ticks, real;
  const _P({
    required this.books,
    required this.month,
    required this.year,
    required this.monthNo,
    required this.story,
    required this.ticks,
    required this.real,
  });
  double get h => story ? 640 : 450;
  bool done(Book b) => ticks && b.status == ReadStatus.read;
  int get readCount => books.where((b) => b.status == ReadStatus.read).length;
  String get count => ticks ? '$readCount of ${books.length} read' : '${books.length} books';
}

Widget _cover(_P p, Book b, double w, {double radius = 3, bool shadow = true}) => Stack(children: [
      Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: shadow ? const [BoxShadow(color: Color(0x55000000), blurRadius: 6, offset: Offset(1, 3))] : null,
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: BookCover(book: b, width: w, showReal: p.real)),
      ),
      if (p.done(b))
        Positioned(
          right: 3,
          top: 3,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: const BoxDecoration(color: Color(0xFF2E7D32), shape: BoxShape.circle),
            child: Icon(Icons.check, size: w * 0.14, color: Colors.white),
          ),
        ),
    ]);

// ---------------------------------------------------------------- Polaroid
class _Polaroid extends StatelessWidget {
  final _P p;
  const _Polaroid(this.p);
  @override
  Widget build(BuildContext context) {
    final shown = p.books.take(p.story ? 12 : 9).toList();
    final cols = shown.length <= 4 ? 2 : 3;
    const tilts = [-0.07, 0.05, -0.03, 0.06, -0.05, 0.03, -0.06, 0.04, -0.02, 0.05, -0.04, 0.02];
    const tape = [Color(0x99F2C14E), Color(0x99E89AAE), Color(0x998FC1B5), Color(0x99B9A6E3)];
    return Container(
      color: const Color(0xFFF3EADF),
      child: CustomPaint(
        painter: _Dots(const Color(0x22000000)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(22, p.story ? 50 : 22, 22, p.story ? 44 : 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.month, style: GoogleFonts.caveat(fontSize: p.story ? 64 : 54, fontWeight: FontWeight.w700, color: const Color(0xFF3B2A25), height: 0.9)),
            Text('my to-be-read pile ♡ ${p.year}', style: GoogleFonts.caveat(fontSize: 22, color: const Color(0xFFC2416B))),
            const SizedBox(height: 10),
            Expanded(
              child: LayoutBuilder(builder: (c, box) {
                final rows = (shown.length / cols).ceil();
                const gap = 12.0;
                var fw = (box.maxWidth - gap * (cols - 1)) / cols; // frame width
                final fh = (box.maxHeight - gap * (rows - 1)) / rows;
                // frame = cover + 6 side + 20 bottom
                var cw = fw - 12;
                if (cw * 1.5 + 26 > fh) cw = (fh - 26) / 1.5;
                fw = cw + 12;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  alignment: WrapAlignment.center,
                  children: [
                    for (var i = 0; i < shown.length; i++)
                      Transform.rotate(
                        angle: tilts[i % tilts.length],
                        child: Stack(clipBehavior: Clip.none, children: [
                          Container(
                            width: fw,
                            padding: const EdgeInsets.fromLTRB(6, 6, 6, 20),
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(1, 3))],
                            ),
                            child: _cover(p, shown[i], cw, radius: 0, shadow: false),
                          ),
                          Positioned(
                            top: -7,
                            left: fw / 2 - 18,
                            child: Transform.rotate(
                              angle: -tilts[i % tilts.length] * 2,
                              child: Container(width: 36, height: 13, color: tape[i % tape.length]),
                            ),
                          ),
                        ]),
                      ),
                  ],
                );
              }),
            ),
            if (p.books.length > shown.length)
              Text('+ ${p.books.length - shown.length} more', style: GoogleFonts.caveat(fontSize: 20, color: const Color(0xFF6B5A53))),
            Row(children: [
              Text(p.count, style: GoogleFonts.caveat(fontSize: 20, color: const Color(0xFF6B5A53))),
              const Spacer(),
              Text('#tbr #bookstagram', style: GoogleFonts.caveat(fontSize: 18, color: const Color(0xFF6B5A53))),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _Dots extends CustomPainter {
  final Color c;
  _Dots(this.c);
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = c;
    for (var y = 8.0; y < size.height; y += 16) {
      for (var x = 8.0; x < size.width; x += 16) {
        canvas.drawCircle(Offset(x, y), 0.7, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Dots old) => false;
}

// ---------------------------------------------------------------- Shelf
class _Shelf extends StatelessWidget {
  final _P p;
  const _Shelf(this.p);
  @override
  Widget build(BuildContext context) {
    final perRow = p.books.length <= 6 ? 3 : 4;
    final maxRows = p.story ? 3 : 2;
    final shown = p.books.take(perRow * maxRows).toList();
    final rows = <List<Book>>[];
    for (var i = 0; i < shown.length; i += perRow) {
      rows.add(shown.sublist(i, math.min(i + perRow, shown.length)));
    }
    const decor = ['🪴', '🕯️', '☕', '🌿'];
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF1E3D3), Color(0xFFE2CBB2)],
        ),
      ),
      padding: EdgeInsets.fromLTRB(20, p.story ? 54 : 24, 20, p.story ? 40 : 16),
      child: Column(children: [
        Text('— ${p.year} —', style: GoogleFonts.playfairDisplay(fontSize: 12, letterSpacing: 3, color: const Color(0xFF8A6A52))),
        Text('${p.month} TBR',
            style: GoogleFonts.playfairDisplay(fontSize: p.story ? 44 : 38, fontStyle: FontStyle.italic, fontWeight: FontWeight.w700, color: const Color(0xFF4A2C1D))),
        SizedBox(height: p.story ? 18 : 8),
        Expanded(
          child: LayoutBuilder(builder: (c, box) {
            final rowH = box.maxHeight / math.max(2, rows.length);
            var cw = (box.maxWidth - 8 * perRow - 12) / (perRow + 0.6);
            if (cw * 1.5 > rowH - 22) cw = (rowH - 22) / 1.5;
            return Column(children: [
              for (var r = 0; r < rows.length; r++)
                SizedBox(
                  height: rowH,
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (r.isEven) Text(decor[r % 4], style: TextStyle(fontSize: cw * 0.42)),
                        const SizedBox(width: 6),
                        for (final b in rows[r]) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: _cover(p, b, cw, radius: 2)),
                        const SizedBox(width: 6),
                        if (r.isOdd) Text(decor[(r + 1) % 4], style: TextStyle(fontSize: cw * 0.42)),
                      ],
                    ),
                    ),
                    Container(
                      height: 11,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFA9754D), Color(0xFF6E4429)]),
                        boxShadow: [BoxShadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 5))],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ]),
                ),
            ]);
          }),
        ),
        Row(children: [
          Text(p.books.length > shown.length ? '${p.count} · ${p.books.length - shown.length} more' : p.count,
              style: GoogleFonts.playfairDisplay(fontSize: 13, color: const Color(0xFF6B4A35))),
          const Spacer(),
          Text('#tbr  #bookstagram', style: GoogleFonts.playfairDisplay(fontSize: 12, color: const Color(0xFF6B4A35))),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- Editorial
class _Editorial extends StatelessWidget {
  final _P p;
  const _Editorial(this.p);
  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF151515), paper = Color(0xFFF4F0E8), red = Color(0xFFC8102E);
    final grid = p.books.take(p.story ? 9 : 6).toList();
    final list = p.books.take(p.story ? 12 : 8).toList();
    final small = GoogleFonts.inter(fontSize: 8.5, letterSpacing: 1.6, fontWeight: FontWeight.w700, color: ink);
    return Container(
      color: paper,
      padding: EdgeInsets.fromLTRB(20, p.story ? 44 : 18, 20, p.story ? 36 : 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('THE TBR ISSUE', style: small),
          const Spacer(),
          Text('NO. ${p.monthNo.toString().padLeft(2, '0')} · ${p.year}', style: small),
        ]),
        const Divider(color: ink, thickness: 1.2, height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(p.month.substring(0, 3).toUpperCase(),
              style: GoogleFonts.dmSerifDisplay(fontSize: p.story ? 120 : 96, height: 0.85, color: ink, letterSpacing: -2)),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('what I’m', style: GoogleFonts.dmSerifDisplay(fontSize: 18, fontStyle: FontStyle.italic, color: red, height: 1)),
                Text('reading', style: GoogleFonts.dmSerifDisplay(fontSize: 18, fontStyle: FontStyle.italic, color: red, height: 1)),
                const SizedBox(height: 4),
                Text(p.count.toUpperCase(), style: small),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Expanded(
          flex: p.story ? 5 : 4,
          child: LayoutBuilder(builder: (c, box) {
            final cols = grid.length <= 4 ? 2 : 3;
            final rows = (grid.length / cols).ceil().clamp(1, 3);
            var cw = (box.maxWidth - 12 * (cols - 1)) / cols;
            final fh = (box.maxHeight - 12 * (rows - 1)) / rows;
            if (cw * 1.5 > fh) cw = fh / 1.5;
            return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var r = 0; r < rows; r++)
                Padding(
                  padding: EdgeInsets.only(bottom: r == rows - 1 ? 0 : 12),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    for (final b in grid.skip(r * cols).take(cols))
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: _cover(p, b, cw, radius: 0)),
                  ]),
                ),
            ]);
          }),
        ),
        const Divider(color: ink, thickness: 1.2, height: 16),
        Expanded(
          flex: p.story ? 3 : 2,
          child: LayoutBuilder(builder: (c, box) {
            final half = (list.length / 2).ceil();
            Widget col(List<Book> l, int start) => Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (var i = 0; i < l.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: '${(start + i + 1).toString().padLeft(2, '0')}  ', style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w800, color: red)),
                            TextSpan(
                              text: l[i].title,
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: ink,
                                decoration: p.done(l[i]) ? TextDecoration.lineThrough : null,
                              ),
                            ),
                          ]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ]),
                );
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              col(list.take(half).toList(), 0),
              const SizedBox(width: 12),
              col(list.skip(half).toList(), half),
            ]);
          }),
        ),
        Row(children: [
          Text('KOSHA’S LIBRARY', style: small),
          const Spacer(),
          Text('#TBR #BOOKSTAGRAM', style: small),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- Fan
class _Fan extends StatelessWidget {
  final _P p;
  const _Fan(this.p);
  @override
  Widget build(BuildContext context) {
    final shown = p.books.take(9).toList();
    final n = shown.length;
    final cw = p.story ? 110.0 : 96.0;
    final spread = math.min(0.95, 0.16 * (n - 1)); // total angle in radians
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFDE8DC), Color(0xFFF6BFCB), Color(0xFFCE97C4)],
        ),
      ),
      child: Stack(children: [
        for (final s in const [
          (0.08, 0.12, 18.0), (0.86, 0.09, 14.0), (0.12, 0.62, 12.0), (0.9, 0.55, 20.0), (0.5, 0.06, 10.0), (0.78, 0.86, 13.0),
        ])
          Positioned(
            left: 360 * s.$1,
            top: p.h * s.$2,
            child: Text('✦', style: TextStyle(fontSize: s.$3, color: Colors.white.withValues(alpha: 0.85))),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, p.story ? 60 : 26, 20, p.story ? 44 : 18),
          child: Column(children: [
            Text('${p.year} · ${p.count}', style: GoogleFonts.inter(fontSize: 10, letterSpacing: 2, fontWeight: FontWeight.w700, color: const Color(0xFF7A3C62))),
            const SizedBox(height: 4),
            Text(p.month, style: GoogleFonts.playfairDisplay(fontSize: p.story ? 54 : 46, fontWeight: FontWeight.w800, color: Colors.white, height: 1,
                shadows: const [Shadow(color: Color(0x40000000), blurRadius: 10, offset: Offset(0, 2))])),
            Text('reading list', style: GoogleFonts.caveat(fontSize: 26, color: const Color(0xFF7A3C62))),
            Expanded(
              child: Center(
                child: SizedBox(
                  width: 340,
                  height: cw * 1.5 + 70,
                  child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
                    for (var i = 0; i < n; i++)
                      Positioned(
                        bottom: 10,
                        left: 170 - cw / 2,
                        child: Transform.rotate(
                          alignment: Alignment.bottomCenter,
                          angle: n == 1 ? 0.0 : -spread / 2 + spread * i / (n - 1),
                          child: Transform.translate(
                            offset: Offset(0, -((i - (n - 1) / 2).abs() < 0.6 ? 14.0 : 0.0)),
                            child: _cover(p, shown[i], cw, radius: 4),
                          ),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
            if (p.books.length > n)
              Text('+ ${p.books.length - n} more', style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF7A3C62))),
            Text('#tbr  #bookstagram  #currentlyreading', style: GoogleFonts.inter(fontSize: 10, color: const Color(0xFF7A3C62))),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- Journal
class _Journal extends StatelessWidget {
  final _P p;
  const _Journal(this.p);
  @override
  Widget build(BuildContext context) {
    final list = p.books.take(p.story ? 10 : 8).toList();
    final thumbs = p.books.take(p.story ? 6 : 5).toList();
    const ink = Color(0xFF2B3A55);
    final gap = p.story ? 34.0 : 28.0;
    final top = p.story ? 160.0 : 112.0; // first ruled line
    return Container(
      color: const Color(0xFFFFFDF6),
      child: Stack(children: [
        CustomPaint(size: Size(360, p.h), painter: _Lines(top: top, gap: gap)),
        Positioned(left: -6, top: 14, child: _Washi(const Color(0xAAF2B5C4), -0.5)),
        Positioned(right: -6, top: 14, child: _Washi(const Color(0xAAA9C4E8), 0.5)),
        Positioned(
          left: 56,
          right: 20,
          top: p.story ? 52 : 26,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${p.month} TBR', style: GoogleFonts.caveat(fontSize: p.story ? 52 : 44, fontWeight: FontWeight.w700, color: ink, height: 1)),
            Text('${p.count} · ${p.year}', style: GoogleFonts.caveat(fontSize: 20, color: const Color(0xFFC2416B), height: 1.1)),
          ]),
        ),
        Positioned(
          left: 56,
          right: 20,
          top: top - gap,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final b in list)
              SizedBox(
                height: gap,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Container(
                    width: 13,
                    height: 13,
                    margin: const EdgeInsets.only(bottom: 6, right: 8),
                    decoration: BoxDecoration(border: Border.all(color: ink, width: 1.4), borderRadius: BorderRadius.circular(2)),
                    child: p.done(b) ? const Icon(Icons.check, size: 12, color: Color(0xFFC2416B)) : null,
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 1),
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: b.title, style: GoogleFonts.caveat(fontSize: p.story ? 24 : 21, fontWeight: FontWeight.w700, color: ink)),
                          if (b.author.isNotEmpty)
                            TextSpan(text: '  ${b.firstAuthor}', style: GoogleFonts.caveat(fontSize: 16, color: const Color(0xFF7D8799))),
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ]),
              ),
            if (p.books.length > list.length)
              SizedBox(
                height: gap,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Text('+ ${p.books.length - list.length} more…', style: GoogleFonts.caveat(fontSize: 19, color: ink)),
                ),
              ),
          ]),
        ),
        Positioned(
          left: 56,
          right: 20,
          bottom: p.story ? 34 : 12,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            LayoutBuilder(builder: (c, box) {
              final w = math.min(p.story ? 44.0 : 38.0, (box.maxWidth - 8.0 * thumbs.length) / thumbs.length);
              return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (var i = 0; i < thumbs.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Transform.rotate(angle: (i.isEven ? -1 : 1) * 0.05, child: _cover(p, thumbs[i], w, radius: 2)),
                  ),
              ]);
            }),
            const SizedBox(height: 4),
            Text('#tbr #bookstagram #bookjournal', style: GoogleFonts.caveat(fontSize: 16, color: const Color(0xFF7D8799))),
          ]),
        ),
      ]),
    );
  }
}

class _Lines extends CustomPainter {
  final double top, gap;
  _Lines({required this.top, required this.gap});
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = const Color(0x33547AA5)
      ..strokeWidth = 0.8;
    for (var y = top; y < size.height - 96; y += gap) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    canvas.drawLine(const Offset(44, 0), Offset(44, size.height),
        Paint()
          ..color = const Color(0x66E05A5A)
          ..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(covariant _Lines old) => old.top != top || old.gap != gap;
}

class _Washi extends StatelessWidget {
  final Color c;
  final double angle;
  const _Washi(this.c, this.angle);
  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: angle,
        child: Container(
          width: 70,
          height: 20,
          decoration: BoxDecoration(color: c),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [for (var i = 0; i < 6; i++) Container(width: 2, height: 20, color: Colors.white.withValues(alpha: 0.35))],
          ),
        ),
      );
}
