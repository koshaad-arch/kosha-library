import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../services/library_store.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';
import 'book_detail_screen.dart';

void openHistory(BuildContext context, {String? year}) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => HistoryScreen(year: year)));

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// Every book you've read, year by year and month by month.
class HistoryScreen extends StatelessWidget {
  final String? year;
  const HistoryScreen({super.key, this.year});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final read = store.read;
    final years = {for (final b in read) if (b.end != null) '${b.end!.year}'}.toList()..sort((a, b) => b.compareTo(a));
    final undated = read.where((b) => b.end == null).toList()..sort((a, b) => a.title.compareTo(b.title));
    final tabs = [...years, if (undated.isNotEmpty) 'No date'];
    if (tabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Books I’ve read')),
        body: const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Books you mark as read will show up here, year by year.'))),
      );
    }
    final start = year != null && tabs.contains(year) ? tabs.indexOf(year!) : 0;
    return DefaultTabController(
      length: tabs.length,
      initialIndex: start,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Books I’ve read'),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              for (final t in tabs)
                Tab(text: t == 'No date' ? 'No date · ${undated.length}' : '$t · ${read.where((b) => '${b.end?.year}' == t).length}'),
            ],
          ),
        ),
        body: TabBarView(children: [
          for (final t in tabs)
            t == 'No date' ? _YearList(books: undated, undated: true) : _YearList(books: read.where((b) => '${b.end?.year}' == t).toList(), year: t),
        ]),
      ),
    );
  }
}

class _YearList extends StatelessWidget {
  final List<Book> books;
  final String? year;
  final bool undated;
  const _YearList({required this.books, this.year, this.undated = false});

  @override
  Widget build(BuildContext context) {
    final store = context.read<LibraryStore>();
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurface.withValues(alpha: 0.7);
    final pages = books.fold<int>(0, (s, b) => s + (b.pages ?? 0));
    final rated = books.where((b) => b.rating > 0).toList();
    final avg = rated.isEmpty ? null : rated.fold<double>(0, (s, b) => s + b.rating) / rated.length;
    final favs = books.where((b) => b.fav).length;

    final groups = <int, List<Book>>{};
    if (!undated) {
      for (final b in books) {
        groups.putIfAbsent(b.end!.month, () => []).add(b);
      }
      for (final l in groups.values) {
        l.sort((a, b) => b.end!.compareTo(a.end!));
      }
    }
    final order = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    Widget grid(List<Book> l) => LayoutBuilder(builder: (c, box) {
          final cols = box.maxWidth > 600 ? 6 : 4;
          const gap = 10.0;
          final w = (box.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(spacing: gap, runSpacing: 14, children: [
            for (final b in l)
              SizedBox(
                width: w,
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BookDetailScreen(bookId: b.id))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Stack(children: [
                      ClipRRect(borderRadius: BorderRadius.circular(5), child: BookCover(book: b, width: w, showReal: store.showCovers)),
                      if (b.fav) const Positioned(right: 4, top: 4, child: Text('♥', style: TextStyle(color: AppColors.rose, fontSize: 16))),
                      if (b.status != ReadStatus.read)
                        Positioned(
                          left: 3,
                          top: 3,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(color: const Color(0xFFFFC83D), borderRadius: BorderRadius.circular(4)),
                            child: const Text('⚑', style: TextStyle(fontSize: 11, color: Colors.black)),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 4),
                    Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: scheme.onSurface, height: 1.2)),
                    if (b.rating > 0)
                      Text('★ ${b.rating % 1 == 0 ? b.rating.toInt() : b.rating}', style: const TextStyle(fontSize: 11, color: AppColors.gold, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
          ]);
        });

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
      children: [
        Text(
          [
            '${books.length} book${books.length == 1 ? '' : 's'}',
            if (pages > 0) '${pages.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')} pages',
            if (avg != null) '★ ${avg.toStringAsFixed(1)} average',
            if (favs > 0) '$favs ♥',
          ].join(' · '),
          style: serif(18, color: scheme.onSurface),
        ),
        if (!undated && year != null && year == '${DateTime.now().year}' && store.goal > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Goal: ${books.length} of ${store.goal}', style: TextStyle(color: muted)),
          ),
        if (books.any((b) => b.status != ReadStatus.read))
          Builder(builder: (context) {
            final odd = books.where((b) => b.status != ReadStatus.read).toList();
            return Card(
              margin: const EdgeInsets.only(top: 10),
              color: const Color(0xFFFFF3DC),
              child: ListTile(
                title: Text('${odd.length} ${odd.length == 1 ? 'has' : 'have'} a finish date but ${odd.length == 1 ? 'isn’t' : 'aren’t'} marked Read',
                    style: const TextStyle(color: Color(0xFF3A2A20), fontSize: 14)),
                subtitle: Text('They’re counted here. Marked with ⚑ below.', style: TextStyle(color: const Color(0xFF3A2A20).withValues(alpha: 0.7), fontSize: 12)),
                trailing: TextButton(
                  onPressed: () {
                    for (final b in odd) {
                      store.setStatus(b, ReadStatus.read);
                    }
                  },
                  child: const Text('Mark them Read'),
                ),
              ),
            );
          }),
        if (undated)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('These are marked read but have no finish date. Add one on the book page to put it in its year.',
                style: TextStyle(color: muted, fontSize: 13)),
          ),
        const SizedBox(height: 14),
        if (undated)
          grid(books)
        else
          for (final m in order) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 8),
              child: Row(children: [
                Text(_months[m - 1], style: serif(19, color: scheme.onSurface)),
                const SizedBox(width: 8),
                Text('${groups[m]!.length}', style: TextStyle(color: muted, fontWeight: FontWeight.w700)),
              ]),
            ),
            grid(groups[m]!),
            const SizedBox(height: 14),
          ],
      ],
    );
  }
}
