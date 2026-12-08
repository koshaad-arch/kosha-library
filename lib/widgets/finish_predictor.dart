import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../services/library_store.dart';
import '../services/reading_log.dart';
import '../theme.dart';

const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String niceDate(DateTime d, DateTime today) {
  final days = d.difference(today).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'tomorrow';
  final s = '${_wd[d.weekday - 1]} ${d.day} ${_mo[d.month - 1]}';
  return days < 7 ? s : '$s (in $days days)';
}

/// "How much longer?" card for a book you're reading.
class FinishPredictor extends StatefulWidget {
  final Book book;
  const FinishPredictor({super.key, required this.book});
  @override
  State<FinishPredictor> createState() => _FinishPredictorState();
}

class _FinishPredictorState extends State<FinishPredictor> {
  double? perDay; // the "what if" slider, minutes a day

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final b = widget.book;
    final p = store.readingStats.predict(b);
    final scheme = Theme.of(context).colorScheme;
    final ink = scheme.onSurface;
    final muted = ink.withValues(alpha: 0.7);
    final accent = scheme.primary;

    Widget card(List<Widget> children) => Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('⏳', style: TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
              Text('Finish predictor', style: serif(17, color: ink)),
              const Spacer(),
              if (p != null && p.hours != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: switch (p.confidence) {
                      'high' => const Color(0xFFDDEFD9),
                      'medium' => const Color(0xFFFFF0D2),
                      _ => AppColors.chip,
                    },
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    switch (p.confidence) { 'high' => 'confident', 'medium' => 'fairly sure', _ => 'rough guess' },
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF3A2A20)),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            ...children,
          ]),
        );

    if ((b.pages ?? 0) <= 0) {
      return card([Text('Add the page count to this book to see how long it will take.', style: TextStyle(color: muted, fontSize: 13))]);
    }
    if (p == null) {
      return card([
        Text('Time one reading session with “Start reading” (10 minutes or more) and I’ll predict how long this book will take and when you’ll finish.',
            style: TextStyle(color: muted, fontSize: 13)),
      ]);
    }
    if (p.pagesLeft == 0) {
      return card([Text('You’re on the last page — finish it and mark it read! 🎉', style: TextStyle(fontWeight: FontWeight.w700, color: ink))]);
    }

    final lines = <Widget>[];
    if (p.hours != null) {
      lines.add(Text.rich(TextSpan(style: TextStyle(color: ink, fontSize: 14), children: [
        const TextSpan(text: 'About '),
        TextSpan(text: ReadingStats.hours(p.hours!), style: serif(24, color: accent)),
        const TextSpan(text: ' of reading left'),
      ])));
      lines.add(Text(
        '${p.pagesLeft} pages at ~${p.pagesPerHour!.round()} pages/hour · '
        'between ${ReadingStats.hours(p.hoursLow!)} and ${ReadingStats.hours(p.hoursHigh!)}',
        style: TextStyle(color: muted, fontSize: 12.5),
      ));
    } else {
      lines.add(Text('${p.pagesLeft} pages left', style: serif(20, color: accent)));
    }
    if (p.usualDate != null) {
      final how = p.usualMinutes != null && p.usualMinutes! >= 1
          ? 'At your usual pace (${p.usualMinutes!.round()} min, ${p.daysPerWeek!.toStringAsFixed(p.daysPerWeek! % 1 == 0 ? 0 : 1)} days a week)'
          : 'At your usual pace';
      lines.add(Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text.rich(TextSpan(style: TextStyle(color: ink, fontSize: 14), children: [
          TextSpan(text: '$how → '),
          TextSpan(text: niceDate(p.usualDate!, p.today), style: const TextStyle(fontWeight: FontWeight.w800)),
        ])),
      ));
    }
    if (p.sessionsLeft != null) {
      lines.add(Text('≈ ${p.sessionsLeft} more ${p.sessionsLeft == 1 ? 'session' : 'sessions'} of your usual ${p.usualMinutes!.round()} min',
          style: TextStyle(color: muted, fontSize: 12.5)));
    }
    if (p.hours != null) {
      final v = perDay ?? ((p.usualMinutes ?? 30).clamp(10, 180) / 5).round() * 5.0;
      final d = p.dateAt(v)!;
      lines.addAll([
        const SizedBox(height: 10),
        Text.rich(TextSpan(style: TextStyle(color: ink, fontSize: 14), children: [
          TextSpan(text: 'If I read ${v.round()} min a day → '),
          TextSpan(text: niceDate(d, p.today), style: TextStyle(fontWeight: FontWeight.w800, color: accent)),
        ])),
        Slider(
          value: v.toDouble(),
          min: 10,
          max: 180,
          divisions: 34,
          label: '${v.round()} min',
          onChanged: (x) => setState(() => perDay = x),
        ),
      ]);
    }
    lines.add(Text(
      p.basisMinutes > 0
          ? 'Based on ${ReadingStats.hours(p.basisMinutes / 60)} of timed reading — it gets sharper as you time more.'
          : 'Based on your page updates — time a session for a sharper guess.',
      style: TextStyle(color: muted, fontSize: 11.5),
    ));
    return card(lines);
  }
}
