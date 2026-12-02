import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../services/library_store.dart';
import '../services/reading_log.dart';
import '../theme.dart';

String clock(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int x) => x.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

/// A ticking clock for the running timer (stands still while paused).
class TimerText extends StatefulWidget {
  final TextStyle? style;
  const TimerText({super.key, this.style});
  @override
  State<TimerText> createState() => _TimerTextState();
}

class _TimerTextState extends State<TimerText> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<LibraryStore>();
    return Text(clock(store.activeElapsed), style: widget.style);
  }
}

/// Bar shown above the bottom navigation while the timer runs.
class ReadingBar extends StatelessWidget {
  const ReadingBar({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final b = store.activeBook;
    if (b == null || store.activeStart == null) return const SizedBox.shrink();
    return Material(
      color: AppColors.plum,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(children: [
            const Text('📖', style: TextStyle(fontSize: 20)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(b.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFFBEEF2), fontWeight: FontWeight.w700)),
                Row(children: [
                  const TimerText(
                      style: TextStyle(color: AppColors.gold, fontWeight: FontWeight.w800, fontSize: 16, fontFeatures: [FontFeature.tabularFigures()])),
                  if (store.isPaused)
                    const Text('  paused', style: TextStyle(color: Color(0xFFE2C6D3), fontSize: 12, fontWeight: FontWeight.w700)),
                ]),
              ]),
            ),
            IconButton(
              tooltip: 'Cancel (don’t save)',
              onPressed: () => store.cancelReading(),
              icon: const Icon(Icons.close, color: Color(0xFFE2C6D3)),
            ),
            IconButton.outlined(
              tooltip: store.isPaused ? 'Resume' : 'Pause',
              style: IconButton.styleFrom(side: const BorderSide(color: AppColors.gold)),
              onPressed: store.isPaused ? store.resumeReading : store.pauseReading,
              icon: Icon(store.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded, color: AppColors.gold),
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.plum),
              onPressed: () => stopReadingFlow(context),
              icon: const Icon(Icons.stop_rounded),
              label: const Text('Stop'),
            ),
          ]),
        ),
      ),
    );
  }
}

Future<int?> _askPage(BuildContext context, Book b, {required String title, String? note, bool askMinutes = false, void Function(double?)? minutes}) async {
  final page = TextEditingController(text: b.currentPage == 0 ? '' : '${b.currentPage}');
  final mins = TextEditingController();
  return showDialog<int>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (note != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(note)),
        TextField(
          controller: page,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Page I’m on now',
            helperText: b.pages == null ? 'Was on page ${b.currentPage}' : 'Was on page ${b.currentPage} of ${b.pages}',
          ),
        ),
        if (askMinutes) ...[
          const SizedBox(height: 10),
          TextField(
            controller: mins,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Minutes read (optional)', helperText: 'Helps work out your reading speed'),
          ),
        ],
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final p = int.tryParse(page.text.trim());
            if (p == null) return;
            minutes?.call(double.tryParse(mins.text.trim()));
            Navigator.pop(c, p);
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

void _finished(BuildContext context, LibraryStore store, Book b) {
  if (b.pages != null && b.currentPage >= b.pages!) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('You reached the last page of “${b.title}”!'),
      action: SnackBarAction(label: 'Mark as read', onPressed: () => store.setStatus(b, ReadStatus.read)),
    ));
  }
}

Future<void> stopReadingFlow(BuildContext context) async {
  final store = context.read<LibraryStore>();
  final b = store.activeBook;
  if (b == null || store.activeStart == null) return;
  store.pauseReading(); // the clock stops while you type the page
  final d = store.activeElapsed;
  final p = await _askPage(context, b, title: 'Nice reading!', note: 'You read for ${clock(d)}. Which page did you get to?');
  if (p == null || !context.mounted) {
    store.resumeReading();
    return;
  }
  final x = store.stopReading(p);
  if (x == null) return;
  final pph = x.timed && x.pages > 0 ? (x.pages / (x.minutes! / 60)).round() : null;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text('Saved: ${x.pages} pages in ${ReadingStats.hours(x.minutes! / 60)}${pph == null ? '' : ' · $pph pages/hour'}'),
  ));
  _finished(context, store, b);
}

Future<void> updatePageFlow(BuildContext context, Book b) async {
  final store = context.read<LibraryStore>();
  double? minutes;
  final p = await _askPage(context, b, title: 'Update your page', askMinutes: true, minutes: (m) => minutes = m);
  if (p == null || !context.mounted) return;
  store.logPages(b, p, minutes: minutes);
  _finished(context, store, b);
}

/// Start / stop timer and "Update page" buttons for a book.
class ReadingControls extends StatelessWidget {
  final Book book;
  final bool dense;
  const ReadingControls({super.key, required this.book, this.dense = false});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final mine = store.activeBookId == book.id && store.activeStart != null;
    final other = store.activeBookId != null && !mine;
    return Wrap(spacing: 8, runSpacing: 6, children: [
      if (mine) ...[
        FilledButton.tonalIcon(
          onPressed: store.isPaused ? store.resumeReading : store.pauseReading,
          icon: Icon(store.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded),
          label: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(store.isPaused ? 'Resume · ' : 'Pause · '),
            const TimerText(),
          ]),
        ),
        FilledButton.icon(
          onPressed: () => stopReadingFlow(context),
          icon: const Icon(Icons.stop_rounded),
          label: const Text('Stop'),
        ),
      ] else
        FilledButton.icon(
          onPressed: () async {
            if (other) {
              await stopReadingFlow(context);
              if (store.activeBookId != null || !context.mounted) return;
            }
            store.startReading(book);
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Timer started — enjoy your book! Tap Stop when you finish.')));
          },
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(other ? 'Read this instead' : 'Start reading'),
        ),
      OutlinedButton.icon(
        onPressed: () => updatePageFlow(context, book),
        icon: const Icon(Icons.bookmark_add_outlined),
        label: const Text('Update page'),
      ),
    ]);
  }
}
