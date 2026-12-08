import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../services/library_store.dart';
import '../services/suggester.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';
import 'book_detail_screen.dart';

void openSuggest(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => const SuggestScreen()));

/// "What should I read next?" — picks from your unread books.
class SuggestScreen extends StatefulWidget {
  final bool embedded; // inside the Plan tab: no app bar of its own
  const SuggestScreen({super.key, this.embedded = false});
  @override
  State<SuggestScreen> createState() => _SuggestScreenState();
}

class _SuggestScreenState extends State<SuggestScreen> {
  Mood mood = Mood.any;
  Length length = Length.any;
  String format = 'any';
  bool mix = true;
  bool wish = false;
  bool kids = false;
  int seed = DateTime.now().millisecondsSinceEpoch;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final res = Suggester.suggest(
      candidates: store.tbrPool(includeWish: wish),
      library: store.books,
      tbrPlan: store.tbrPlan,
      mood: mood,
      length: length,
      format: format,
      mixItUp: mix,
      kids: kids,
      seed: seed,
    );
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    Widget chips<T>(List<T> values, T current, String Function(T) label, void Function(T) set) => Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final v in values)
              ChoiceChip(label: Text(label(v)), selected: v == current, onSelected: (_) => setState(() => set(v))),
          ],
        );

    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: const Text('What should I read next?')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Text('I’m in the mood for…', style: serif(18)),
          const SizedBox(height: 8),
          chips(Mood.values, mood, (m) => m.label, (m) => mood = m),
          const SizedBox(height: 16),
          Text('Time I have', style: serif(18)),
          const SizedBox(height: 8),
          chips(Length.values, length, (l) => l.label, (l) => length = l),
          const SizedBox(height: 16),
          Text('Format', style: serif(18)),
          const SizedBox(height: 8),
          chips(const ['any', 'physical', 'digital'], format,
              (f) => const {'any': 'Either', 'physical': '📚 Physical', 'digital': '📱 Kindle / e-book'}[f]!, (f) => format = f),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: mix,
            onChanged: (v) => setState(() => mix = v),
            title: const Text('Mix it up'),
            subtitle: const Text('Prefer a different genre from my last few reads'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: wish,
            onChanged: (v) => setState(() => wish = v),
            title: const Text('Include books I’d need to buy'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: kids,
            onChanged: (v) => setState(() => kids = v),
            title: const Text('Children’s books'),
            subtitle: const Text('Suggest from the kids’ shelf instead'),
          ),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(child: Text(res.isEmpty ? '' : 'Top picks for you', style: serif(20))),
            TextButton.icon(
              onPressed: () => setState(() => seed++),
              icon: const Icon(Icons.shuffle),
              label: const Text('Shuffle'),
            ),
          ]),
          if (res.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text('Nothing on your unread pile matches all of that. Try “Surprise me” or any length.',
                  textAlign: TextAlign.center, style: TextStyle(color: muted)),
            ),
          for (final s in res) _Pick(s: s),
        ],
      ),
    );
  }
}

class _Pick extends StatelessWidget {
  final Suggestion s;
  const _Pick({required this.s});

  @override
  Widget build(BuildContext context) {
    final store = context.read<LibraryStore>();
    final b = s.book;
    final inMonth = store.tbrMonthOf(b.id) == store.tbrThisMonth;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: AppColors.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.line)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BookDetailScreen(bookId: b.id))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: BookCover(book: b, width: 64, showReal: store.showCovers),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(b.title, style: serif(17, color: AppColors.ink)),
                if (b.author.isNotEmpty) Text(b.author, style: const TextStyle(color: AppColors.mute)),
                const SizedBox(height: 6),
                for (final w in s.why)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text('✦ $w', style: const TextStyle(fontSize: 12.5, color: AppColors.ink)),
                  ),
                const SizedBox(height: 6),
                Wrap(spacing: 8, children: [
                  FilledButton.tonal(
                    onPressed: () {
                      store.setStatus(b, ReadStatus.reading);
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text('“${b.title}” is on the nightstand. Happy reading!')));
                    },
                    child: const Text('Start reading'),
                  ),
                  if (!inMonth)
                    OutlinedButton(
                      onPressed: () {
                        store.moveTbr(b.id, store.tbrThisMonth);
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text('Added to this month’s TBR.')));
                      },
                      child: const Text('Add to this month'),
                    ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Small entry card for the shelf header.
class SuggestHeaderCard extends StatelessWidget {
  const SuggestHeaderCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => openSuggest(context),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Text('✨', style: TextStyle(fontSize: 22)),
            SizedBox(width: 12),
            Expanded(
              child: Text('What should I read next?',
                  style: TextStyle(color: Color(0xFFFBEEF2), fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            Icon(Icons.chevron_right, color: Color(0xFFE2C6D3)),
          ]),
        ),
      ),
    );
  }
}
