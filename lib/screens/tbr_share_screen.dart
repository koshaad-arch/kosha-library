import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../services/file_channel.dart';
import '../services/library_store.dart';
import '../services/tbr_planner.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';

void openTbrShare(BuildContext context, String month) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => TbrShareScreen(month: month)));

class _Look {
  final String name;
  final List<Color> bg;
  final Color ink, soft, accent;
  const _Look(this.name, this.bg, this.ink, this.soft, this.accent);
}

const _looks = [
  _Look('Plum', [Color(0xFF4E2343), Color(0xFF2B1530)], Color(0xFFFBEEF2), Color(0xFFE2C6D3), Color(0xFFF0AC2E)),
  _Look('Blush', [Color(0xFFFBEFEC), Color(0xFFF4DCD8)], Color(0xFF2A1823), Color(0xFF7A5F6D), Color(0xFFC2416B)),
  _Look('Midnight', [Color(0xFF14213D), Color(0xFF0B1226)], Color(0xFFF5F1E8), Color(0xFFB9C0D4), Color(0xFFE9B949)),
  _Look('Sage', [Color(0xFFE8EFE4), Color(0xFFCFDDC8)], Color(0xFF1F2E1F), Color(0xFF55684F), Color(0xFF7A4E2D)),
];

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
  bool titles = true;
  bool ticks = false;
  int look = 0;
  bool busy = false;

  Future<void> _share() async {
    setState(() => busy = true);
    try {
      await Future.delayed(const Duration(milliseconds: 1200)); // let covers finish loading
      final box = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await box.toImage(pixelRatio: 1080 / box.size.width);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final name = 'TBR ${TbrPlanner.label(widget.month)}${story ? ' story' : ''}.png';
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
    return Scaffold(
      appBar: AppBar(title: const Text('Share for Instagram')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Center(
            child: FittedBox(
              child: RepaintBoundary(
                key: _key,
                child: _Poster(
                  month: widget.month,
                  books: books,
                  story: story,
                  titles: titles,
                  ticks: ticks,
                  look: _looks[look],
                  showReal: store.showCovers,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Post 4:5'), icon: Icon(Icons.crop_portrait)),
              ButtonSegment(value: true, label: Text('Story 9:16'), icon: Icon(Icons.stay_current_portrait)),
            ],
            selected: {story},
            onSelectionChanged: (s) => setState(() => story = s.first),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (var i = 0; i < _looks.length; i++)
                ChoiceChip(
                  label: Text(_looks[i].name),
                  selected: look == i,
                  avatar: CircleAvatar(backgroundColor: _looks[i].bg.first),
                  onSelected: (_) => setState(() => look = i),
                ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: titles,
            onChanged: (v) => setState(() => titles = v),
            title: const Text('List the titles'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: ticks,
            onChanged: (v) => setState(() => ticks = v),
            title: const Text('Tick the books I’ve read'),
            subtitle: const Text('Nice for a month wrap-up'),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: busy || books.isEmpty ? null : _share,
            icon: busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.ios_share),
            label: Text(busy ? 'Making the image…' : 'Share — pick Instagram'),
          ),
          const SizedBox(height: 6),
          const Text('The share sheet also has “Save to device” if you want to post it later.',
              textAlign: TextAlign.center, style: TextStyle(color: AppColors.mute, fontSize: 12)),
        ],
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  final String month;
  final List<Book> books;
  final bool story, titles, ticks, showReal;
  final _Look look;
  const _Poster({
    required this.month,
    required this.books,
    required this.story,
    required this.titles,
    required this.ticks,
    required this.look,
    required this.showReal,
  });

  @override
  Widget build(BuildContext context) {
    const w = 360.0;
    final h = story ? 640.0 : 450.0;
    final d = TbrPlanner.dateOf(month);
    final shown = books.take(story ? 12 : 9).toList();
    final cols = shown.length <= 4 ? 2 : (shown.length <= 9 ? 3 : 4);
    final read = books.where((b) => b.status == ReadStatus.read).length;
    final listTitles = titles && (story || books.length <= 6);

    Widget cover(Book b) {
      final done = b.status == ReadStatus.read;
      return LayoutBuilder(builder: (c, box) {
        final cw = box.maxWidth;
        return Stack(children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 3))],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: BookCover(book: b, width: cw, showReal: showReal),
            ),
          ),
          if (ticks && done)
            Positioned(
              right: 4,
              top: 4,
              child: CircleAvatar(
                radius: 10,
                backgroundColor: look.accent,
                child: const Icon(Icons.check, size: 14, color: Colors.white),
              ),
            ),
        ]);
      });
    }

    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: look.bg),
      ),
      padding: EdgeInsets.fromLTRB(22, story ? 46 : 22, 22, story ? 40 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('MY ${d.year} READING', style: TextStyle(color: look.accent, fontSize: 10, letterSpacing: 2.4, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: Text('${TbrPlanner.months[d.month - 1]} TBR', style: serif(story ? 40 : 34, color: look.ink))),
            Text(ticks ? '$read / ${books.length}' : '${books.length} books',
                style: serif(15, color: look.soft, weight: FontWeight.w600)),
          ]),
          SizedBox(height: story ? 18 : 12),
          Expanded(
            child: LayoutBuilder(builder: (c, box) {
              const gap = 10.0;
              final rows = (shown.length / cols).ceil().clamp(1, 10);
              var cw = (box.maxWidth - gap * (cols - 1)) / cols;
              final fitH = (box.maxHeight - (listTitles ? 0 : 0) - gap * (rows - 1)) / rows / 1.5;
              if (fitH < cw) cw = fitH;
              return Align(
                alignment: Alignment.topCenter,
                child: Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  alignment: WrapAlignment.center,
                  children: [for (final b in shown) SizedBox(width: cw, height: cw * 1.5, child: cover(b))],
                ),
              );
            }),
          ),
          if (listTitles) ...[
            const SizedBox(height: 12),
            for (final b in books.take(story ? 12 : 6))
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '${ticks && b.status == ReadStatus.read ? '✓' : '•'}  ${b.title}${b.author.isEmpty ? '' : '  —  ${b.author.split(',').first}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: look.ink, fontSize: 11.5, height: 1.25),
                ),
              ),
          ] else if (books.length > shown.length)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('+ ${books.length - shown.length} more', style: TextStyle(color: look.soft, fontSize: 12)),
            ),
          const SizedBox(height: 10),
          Row(children: [
            Text('Kosha’s Library', style: serif(13, color: look.soft, weight: FontWeight.w600)),
            const Spacer(),
            Text('#tbr  #bookstagram', style: TextStyle(color: look.soft, fontSize: 11)),
          ]),
        ],
      ),
    );
  }
}
