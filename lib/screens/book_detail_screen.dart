import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/book.dart';
import '../services/file_channel.dart';
import '../services/goodreads_sync.dart';
import '../services/library_store.dart';
import '../services/reading_log.dart';
import '../widgets/finish_predictor.dart';
import '../widgets/reading_bar.dart';
import 'book_reel_screen.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';
import '../widgets/star_rating.dart';
import 'wishlist_screen.dart' show AmazonButton;
import '../ebook/ebook_store.dart';
import '../ebook/ebooks_screen.dart' show openReader;

class BookDetailScreen extends StatefulWidget {
  final String bookId;
  const BookDetailScreen({super.key, required this.bookId});

  @override
  State<BookDetailScreen> createState() => _BookDetailScreenState();
}

class _BookDetailScreenState extends State<BookDetailScreen> {
  late final TextEditingController _review, _quote, _page, _pages, _price, _amz, _cover, _asin;

  @override
  void initState() {
    super.initState();
    final b = context.read<LibraryStore>().byId(widget.bookId);
    _review = TextEditingController(text: b?.review ?? '');
    _quote = TextEditingController(text: b?.quote ?? '');
    _page = TextEditingController(text: (b?.currentPage ?? 0) == 0 ? '' : '${b!.currentPage}');
    _pages = TextEditingController(text: b?.pages?.toString() ?? '');
    _price = TextEditingController(text: b?.price?.toString() ?? '');
    _amz = TextEditingController(text: b?.amz ?? '');
    _cover = TextEditingController(text: b?.coverUrl ?? '');
    _asin = TextEditingController(text: b?.asin ?? '');
  }

  @override
  void dispose() {
    _review.dispose();
    _quote.dispose();
    _page.dispose();
    _pages.dispose();
    _price.dispose();
    _amz.dispose();
    _cover.dispose();
    _asin.dispose();
    super.dispose();
  }

  Future<void> _open(String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn\'t open the link.')));
    }
  }

  /// Opens the book in the Kindle app (exact book if we know its ASIN), else the
  /// Kindle app's library, else Kindle in the browser.
  Future<void> _readOnKindle(Book b) async {
    final asin = b.kindleAsin;
    if (asin.isNotEmpty) {
      try {
        if (await launchUrl(Uri.parse('kindle://book?action=open&asin=$asin'), mode: LaunchMode.externalApplication)) return;
      } catch (_) {}
    }
    if (await FileChannel.openApp('com.amazon.kindle')) {
      if (asin.isEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Kindle opened — find “${b.title}” in your library. Add the book’s ASIN here to open it directly next time.')));
      }
      return;
    }
    await launchUrl(
        Uri.parse(asin.isNotEmpty ? 'https://read.amazon.in/?asin=$asin' : 'https://read.amazon.in/kindle-library'),
        mode: LaunchMode.externalApplication);
  }

  Future<void> _postReview(Book b, {required bool goodreads}) async {
    if (b.review.trim().isEmpty && b.rating == 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Write a review or give a rating first.')));
      return;
    }
    final full = b.rating.floor();
    final stars = '★' * full + (b.rating - full >= 0.5 ? '½' : '') + '☆' * (5 - b.rating.ceil());
    final text = [if (b.rating > 0) '$stars (${b.rating}/5)', if (b.review.trim().isNotEmpty) b.review.trim()].join('\n\n');
    await Clipboard.setData(ClipboardData(text: text));
    final i = b.isbn.replaceAll(RegExp(r'[^0-9Xx]'), '').toUpperCase();
    final asin = i.length == 10 ? i : (i.length == 13 && i.startsWith('978') ? Book.isbn13to10(i) : '');
    final url = goodreads
        ? (b.goodreadsId.isNotEmpty
            ? 'https://www.goodreads.com/review/edit/${b.goodreadsId}'
            : GoodreadsSync.goodreadsUrl(b))
        : (asin.isNotEmpty ? 'https://www.amazon.in/review/create-review?asin=$asin' : b.amazonLink);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 6),
      content: Text(goodreads
          ? 'Review copied. On Goodreads, sign in if asked, tap your stars, paste the review and Post.'
          : (asin.isNotEmpty
              ? 'Review copied. On Amazon, pick your stars, paste the review and Submit.'
              : 'Review copied. Open the book on Amazon, scroll to “Write a product review”, paste and submit.')),
    ));
    await _open(url);
  }

  Future<void> _pickDate(LibraryStore store, Book b, bool isStart) async {
    final now = DateTime.now();
    final initial = (isStart ? b.start : b.end) ?? now;
    final d = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(now) ? now : initial,
      firstDate: DateTime(1990),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (d == null) return;
    if (isStart) {
      b.start = d;
    } else {
      b.end = d;
    }
    store.touch(b);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final b = store.byId(widget.bookId);
    if (b == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('This book was removed.')));
    }
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurface.withValues(alpha: 0.6);
    final info = [
      if (b.pages != null) '${b.pages} pages',
      if (b.year != null) '${b.year}',
      if (b.publisher.isNotEmpty) b.publisher,
    ].join(' · ');

    Widget label(String t) => Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 8),
          child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        );

    return Scaffold(
      appBar: AppBar(
        actions: [
          TextButton.icon(
            onPressed: () => openBookReel(context, b),
            icon: const Icon(Icons.ios_share, size: 18),
            label: const Text('Share'),
          ),
          IconButton(
            tooltip: b.fav ? 'Remove favourite' : 'Mark as favourite',
            onPressed: () {
              b.fav = !b.fav;
              store.touch(b);
            },
            icon: Icon(b.fav ? Icons.favorite : Icons.favorite_border, color: b.fav ? const Color(0xFFE0457B) : null),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'delete') {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Remove this book?'),
                    content: Text('“${b.title}” will be removed from your library.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep it')),
                      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
                    ],
                  ),
                );
                if (ok == true && context.mounted) {
                  Navigator.pop(context);
                  store.remove(b);
                }
              }
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Remove from library'))],
          ),
        ],
      ),
      body: DefaultTabController(
        length: 3,
        child: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: 
Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              BookCover(book: b, width: 120, showReal: store.showCovers),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.title, style: serif(24, color: scheme.onSurface)),
                    const SizedBox(height: 6),
                    Text(b.author, style: TextStyle(color: muted, fontSize: 15)),
                    if (b.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(b.subtitle, style: TextStyle(color: muted, fontSize: 13)),
                    ],
                    if (info.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(info, style: TextStyle(color: muted, fontSize: 13)),
                    ],
                    if (b.isbn.isNotEmpty)
                      Text('ISBN ${b.isbn}', style: TextStyle(color: muted, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
              ),
            ),
            const SliverPersistentHeader(pinned: true, delegate: _TabsHeader()),
          ],
          body: TabBarView(children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
              children: [
          label('Status'),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 3.6,
            children: ReadStatus.values.map((s) {
              final on = b.status == s;
              return on
                  ? FilledButton(onPressed: () {}, child: Text(s.label))
                  : OutlinedButton(
                      onPressed: () {
                        store.setStatus(b, s);
                        if (s == ReadStatus.read && b.pages != null) _page.text = '${b.pages}';
                        if (b.isWish && (s == ReadStatus.reading || s == ReadStatus.read)) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            duration: const Duration(seconds: 8),
                            content: const Text('This book is on your wishlist. Did you buy it?'),
                            action: SnackBarAction(label: 'Yes, I own it', onPressed: () => store.setOwn(b, 'own')),
                          ));
                        }
                      },
                      child: Text(s.label),
                    );
            }).toList(),
          ),
          if (b.status == ReadStatus.tbr) ...[
            label('Reading time'),
            ReadingControls(book: b),
            if (store.readingStats.hoursFor(b, b.pages ?? 0) case final h? when (b.pages ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('At your speed this is about ${ReadingStats.hours(h)} of reading.', style: TextStyle(color: muted, fontSize: 13)),
              ),
          ],
          if (b.status == ReadStatus.reading) ...[
            label('Where are you up to?'),
            ReadingControls(book: b),
            const SizedBox(height: 4),
            FinishPredictor(book: b),
            const SizedBox(height: 8),
            _PaceLine(book: b),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: b.progress,
                minHeight: 9,
                backgroundColor: AppColors.chip,
                color: AppColors.rose,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _page,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Current page'),
                    onChanged: (v) {
                      b.currentPage = int.tryParse(v) ?? 0;
                      store.touch(b);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _pages,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Total pages'),
                    onChanged: (v) {
                      b.pages = int.tryParse(v);
                      store.touch(b);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [10, 25, 50].map((n) {
                return ActionChip(
                  label: Text('+$n pages'),
                  onPressed: () {
                    var v = b.currentPage + n;
                    if (b.pages != null && v > b.pages!) v = b.pages!;
                    store.logPages(b, v);
                    _page.text = '$v';
                    if (b.pages != null && v >= b.pages!) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: const Text('You reached the last page!'),
                        action: SnackBarAction(label: 'Mark as read', onPressed: () => store.setStatus(b, ReadStatus.read)),
                      ));
                    }
                  },
                );
              }).toList(),
            ),
          ],
          label('Dates'),
          Row(
            children: [
              Expanded(child: _DateBox(title: 'Started', date: b.start, onTap: () => _pickDate(store, b, true), onClear: () {
                b.start = null;
                store.touch(b);
              })),
              const SizedBox(width: 10),
              Expanded(child: _DateBox(title: 'Finished', date: b.end, onTap: () => _pickDate(store, b, false), onClear: () {
                b.end = null;
                store.touch(b);
              })),
            ],
          ),
          if (b.format == 'Kindle' || b.kindleAsin.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: const Color(0xFF232F3E),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.tablet_android),
                label: const Text('Read on Kindle'),
                onPressed: () => _readOnKindle(b),
              ),
            ),
          Builder(builder: (context) {
            final eb = context.watch<EbookStore>().forBook(b.id);
            if (eb == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 14),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.chrome_reader_mode),
                label: Text(eb.progress > 0 ? 'Continue reading · ${(eb.progress * 100).round()}%' : 'Read now'),
                onPressed: () => openReader(context, eb),
              ),
            );
          }),
              ],
            ),
            ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
              children: [
          label('Your rating'),
          Row(
            children: [
              StarPicker(
                rating: b.rating,
                onChanged: (v) {
                  b.rating = v;
                  store.touch(b);
                },
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(b.rating == 0 ? 'Tap to rate' : '${b.rating} / 5',
                    overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          Text('Tap the left half of a star for a half star.', style: TextStyle(color: muted, fontSize: 12)),
          label('Mood'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: kMoods.map((m) {
              final on = b.moods.contains(m);
              return FilterChip(
                label: Text(m),
                selected: on,
                selectedColor: AppColors.gold,
                onSelected: (sel) {
                  if (sel) {
                    b.moods.add(m);
                  } else {
                    b.moods.remove(m);
                  }
                  store.touch(b);
                },
              );
            }).toList(),
          ),
          label('My review'),
          TextField(
            controller: _review,
            minLines: 4,
            maxLines: 12,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'What did you love? What stayed with you?'),
            onChanged: (v) {
              b.review = v;
              store.touch(b);
            },
          ),
          const SizedBox(height: 8),
          Text('Post it: your stars and review are copied — paste them on the page that opens and submit.',
              style: TextStyle(color: muted, fontSize: 12.5)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: const Text('Post on Goodreads'),
                onPressed: () => _postReview(b, goodreads: true),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.shopping_bag_outlined, size: 18),
                label: const Text('Post on Amazon'),
                onPressed: () => _postReview(b, goodreads: false),
              ),
            ],
          ),
          if (b.kindleNotes.isNotEmpty) ...[
            const SizedBox(height: 14),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: true,
              title: Text('Kindle highlights (${b.kindleNotes.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
              trailing: IconButton(
                tooltip: 'Copy all',
                icon: const Icon(Icons.copy_all),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: '${b.title} — ${b.author}\n\n${b.kindleNotes.map((n) => '“$n”').join('\n\n')}'));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Highlights copied')));
                },
              ),
              children: [
                for (final n in b.kindleNotes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(width: 4, height: 38, margin: const EdgeInsets.only(right: 10, top: 2), color: const Color(0xFFF0AC2E)),
                      Expanded(child: Text(n, style: const TextStyle(height: 1.4))),
                    ]),
                  ),
              ],
            ),
          ],
          label('Favourite quote'),
          TextField(
            controller: _quote,
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'A line worth keeping…'),
            onChanged: (v) {
              b.quote = v;
              store.touch(b);
            },
          ),
              ],
            ),
            ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
              children: [
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: AmazonButton(url: b.amazonLink, label: 'Buy on Amazon.in ↗')),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.menu_book_outlined, size: 18),
                  label: const Text('Goodreads'),
                  onPressed: () => _open(GoodreadsSync.goodreadsUrl(b)),
                ),
              ),
            ],
          ),
          label('Do you own it?'),
          SegmentedButton<String>(
            segments: kOwnLabels.entries
                .map((e) => ButtonSegment(value: e.key, label: Text(e.value, style: const TextStyle(fontSize: 12.5))))
                .toList(),
            selected: {b.own},
            showSelectedIcon: false,
            onSelectionChanged: (s) => store.setOwn(b, s.first),
          ),
          if (b.isWish) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _price,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Price (₹)', hintText: 'e.g. 399'),
                    onChanged: (v) {
                      b.price = int.tryParse(v);
                      store.touch(b);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: kPriorities.contains(b.prio) ? b.prio : null,
                    decoration: const InputDecoration(labelText: 'Priority'),
                    items: kPriorities.map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
                    onChanged: (v) {
                      b.prio = v ?? '';
                      store.touch(b);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF1F5A35)),
              icon: const Icon(Icons.check),
              label: const Text('I bought it'),
              onPressed: () {
                store.setOwn(b, 'own');
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Moved to your shelf — enjoy!')));
              },
            ),
          ],
          label('Details'),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: kFormats.contains(b.format) ? b.format : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Format'),
                  items: kFormats.map((f) => DropdownMenuItem(value: f, child: Text(f))).toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    b.format = v;
                    store.touch(b);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: kGenres.contains(b.genre) ? b.genre : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Genre'),
                  items: kGenres.map((g) => DropdownMenuItem(value: g, child: Text(g, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    b.genre = v;
                    store.touch(b);
                  },
                ),
              ),
            ],
          ),
          if (b.status != ReadStatus.reading) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _pages,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Pages'),
              onChanged: (v) {
                b.pages = int.tryParse(v);
                store.touch(b);
              },
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _amz,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
                labelText: 'Amazon link (optional)', hintText: 'Paste the exact product page'),
            onChanged: (v) {
              b.amz = v.trim();
              store.touch(b);
            },
          ),
          if (b.format == 'Kindle') ...[
            const SizedBox(height: 10),
            TextField(
              controller: _asin,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Kindle ASIN (optional)',
                hintText: 'B0… — lets “Read on Kindle” open this exact book',
              ),
              onChanged: (v) {
                b.asin = v.trim();
                store.touch(b);
              },
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _cover,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
                labelText: 'Cover image link (optional)', hintText: 'https://… to use your own cover'),
            onChanged: (v) {
              final t = v.trim();
              if (t.isEmpty || t.startsWith('https://')) {
                b.coverUrl = t;
                store.touch(b);
              }
            },
          ),
          if (b.summary.isNotEmpty) ...[
            const SizedBox(height: 16),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('About this book', style: TextStyle(fontWeight: FontWeight.w700)),
              children: [Text(b.summary, style: TextStyle(color: muted, height: 1.5))],
            ),
          ],
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

class _TabsHeader extends SliverPersistentHeaderDelegate {
  const _TabsHeader();
  @override
  double get minExtent => 48;
  @override
  double get maxExtent => 48;
  @override
  bool shouldRebuild(covariant SliverPersistentHeaderDelegate old) => false;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: const TabBar(tabs: [Tab(text: 'Reading'), Tab(text: 'My notes'), Tab(text: 'Details')]),
      );
}

class _DateBox extends StatelessWidget {
  final String title;
  final DateTime? date;
  final VoidCallback onTap, onClear;
  const _DateBox({required this.title, required this.date, required this.onTap, required this.onClear});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: title,
          suffixIcon: date == null
              ? const Icon(Icons.event_outlined)
              : IconButton(icon: const Icon(Icons.close, size: 18), onPressed: onClear, tooltip: 'Clear date'),
        ),
        child: Text(date == null ? 'Add date' : Book.dateLabel(date)),
      ),
    );
  }
}

/// "42 pages/hour · about 3 h left · done around 9 Dec" plus recent sessions.
class _PaceLine extends StatelessWidget {
  final Book book;
  const _PaceLine({required this.book});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final st = store.readingStats;
    final mine = store.sessionsFor(book.id)..sort((a, b) => b.at.compareTo(a.at));
    final speed = st.speedFor(book);
    final left = book.pages == null ? null : (book.pages! - book.currentPage).clamp(0, 100000);
    final hrs = left == null ? null : st.hoursFor(book, left);
    final fin = st.finishDate(book);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final bits = [
      if (speed != null) '${speed.round()} pages/hour',
      if (hrs != null && left! > 0) 'about ${ReadingStats.hours(hrs)} left',
      if (fin != null && (left ?? 0) > 0) 'done around ${fin.day} ${months[fin.month - 1]}',
    ];
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
        bits.isEmpty ? 'Time a session or update your page to see your pace.' : bits.join(' · '),
        style: TextStyle(
            color: bits.isEmpty ? muted : Theme.of(context).colorScheme.onSurface,
            fontWeight: bits.isEmpty ? FontWeight.w400 : FontWeight.w700,
            fontSize: 13),
      ),
      if (mine.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${mine.length} session${mine.length == 1 ? '' : 's'} · '
            '${mine.fold<int>(0, (a, x) => a + x.pages)} pages · '
            '${ReadingStats.hours(mine.where((x) => x.timed).fold<double>(0, (a, x) => a + x.minutes!) / 60)} timed',
            style: TextStyle(color: muted, fontSize: 12),
          ),
        ),
    ]);
  }
}
