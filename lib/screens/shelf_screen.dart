import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../services/library_store.dart';
import '../services/reading_log.dart';
import '../services/tbr_planner.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';
import '../widgets/reading_bar.dart';
import '../widgets/star_rating.dart';
import 'book_detail_screen.dart';
import 'stats_screen.dart' show openSettings;
import 'history_screen.dart';
import 'suggest_screen.dart';
import 'tbr_screen.dart';

void openBook(BuildContext context, Book b) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => BookDetailScreen(bookId: b.id)),
    );

/// [home]: the dashboard (goal, nightstand, plan, counts). Otherwise the
/// Books tab: search, filters and the paged list.
class ShelfScreen extends StatefulWidget {
  final bool home;
  const ShelfScreen({super.key, this.home = false});
  @override
  State<ShelfScreen> createState() => _ShelfScreenState();
}

class _ShelfScreenState extends State<ShelfScreen> {
  final _listKey = GlobalKey();
  final _scroll = ScrollController();
  int _seenTick = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _jumpToList() {
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    if (widget.home) {
      return const CustomScrollView(slivers: [
        SliverToBoxAdapter(child: _Header()),
        SliverToBoxAdapter(child: _HomeMore()),
      ]);
    }
    if (store.scrollTick != _seenTick) {
      _seenTick = store.scrollTick;
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToList());
    }
    final allBooks = store.filtered;
    final size = store.pageSize;
    final pages = size == 0 ? 1 : ((allBooks.length + size - 1) ~/ size).clamp(1, 1 << 20);
    final page = store.page.clamp(0, pages - 1);
    final books = size == 0 ? allBooks : allBooks.skip(page * size).take(size).toList();
    final width = MediaQuery.sizeOf(context).width;
    final cols = (width / 150).floor().clamp(2, 8).toInt();

    return Container(
      child: CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 2),
            child: Text('Your books', style: serif(26)),
          ),
        ),
        SliverPersistentHeader(pinned: true, delegate: _FilterBarDelegate()),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          sliver: SliverToBoxAdapter(
            child: Builder(builder: (context) {
              final filtered = store.filters.isNotEmpty || store.query.isNotEmpty || store.genreFilter.isNotEmpty;
              final what = [
                if (store.filters.isNotEmpty) store.filterLabel,
                store.genreFilter,
                if (store.query.isNotEmpty) '“${store.query}”',
              ].where((x) => x.isNotEmpty).join(' · ');
              return Row(
                key: _listKey,
                children: [
                  Expanded(
                    child: Text(
                      '${allBooks.length} ${allBooks.length == 1 ? 'book' : 'books'}${filtered ? ' · $what' : ' on your shelf'}',
                      style: const TextStyle(color: AppColors.mute),
                    ),
                  ),
                  if (filtered && allBooks.isNotEmpty)
                    PopupMenuButton<ReadStatus>(
                      tooltip: 'Change all shown',
                      icon: const Icon(Icons.edit_note),
                      onSelected: (s) async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: Text('Mark ${allBooks.length} books as “${s.label}”?'),
                            content: Text('This changes every book shown (${what.isEmpty ? 'all' : what}).'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Change them')),
                            ],
                          ),
                        );
                        if (ok == true) store.setStatusAll(allBooks, s);
                      },
                      itemBuilder: (_) => [
                        for (final s in ReadStatus.values) PopupMenuItem(value: s, child: Text('Mark all shown as ${s.label}')),
                      ],
                    ),
                  if (filtered)
                    TextButton.icon(
                      onPressed: store.clearFilters,
                      icon: const Icon(Icons.close, size: 16),
                      label: const Text('Show all'),
                    ),
                ],
              );
            }),
          ),
        ),
        if (pages > 1)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: _Pager(page: page, pages: pages, total: allBooks.length, size: size, store: store, compact: true),
            ),
          ),
        if (books.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text('No books here yet. Try another filter, or tap “Scan / add”.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppColors.mute)),
            ),
          )
        else if (store.filters.contains('reviewed'))
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (c, i) => _ReviewCard(book: books[i], showReal: store.showCovers),
                childCount: books.length,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 18,
                crossAxisSpacing: 14,
                childAspectRatio: 0.42,
              ),
              delegate: SliverChildBuilderDelegate(
                (c, i) => _BookTile(book: books[i], showReal: store.showCovers),
                childCount: books.length,
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
            child: _Pager(page: page, pages: pages, total: allBooks.length, size: size, store: store),
          ),
        ),
      ],
    ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final year = DateTime.now().year;
    final done = store.readInYear(year).length;
    final pct = store.goal == 0 ? 0.0 : (done / store.goal).clamp(0, 1).toDouble();
    final reading = store.reading;
    const onPlum = Color(0xFFFBEEF2);
    const soft = Color(0xFFE2C6D3);

    return Container(
      color: AppColors.plum,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text("Kosha's Library", style: serif(28, color: onPlum))),
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined, color: onPlum),
              onPressed: () => openSettings(context),
            ),
          ]),
          const SizedBox(height: 10),
          // reading goal, one line
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => store.goTo('readyr'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                      Text('$done of ${store.goal} books in $year', style: serif(16, color: onPlum)),
                      if (done < store.goal) _PacePill(done: done, goal: store.goal),
                      if (done >= store.goal) const Text('🎉', style: TextStyle(fontSize: 15)),
                    ]),
                  ),
                  InkWell(
                    onTap: () => _editGoal(context, store),
                    child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.edit_outlined, size: 18, color: soft)),
                  ),
                ]),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: pct,
                    minHeight: 7,
                    backgroundColor: Colors.white.withValues(alpha: 0.15),
                    color: AppColors.gold,
                  ),
                ),
              ]),
            ),
          ),
          if (store.readInYear(year - 1).isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => openHistory(context, year: '${year - 1}'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text('${year - 1}: ${store.readInYear(year - 1).length} books read  ›',
                      style: const TextStyle(color: soft, fontSize: 13, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          if (reading.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('On the nightstand', style: serif(18, color: onPlum)),
            const SizedBox(height: 8),
            SizedBox(
              height: 120,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: reading.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (c, i) => _NightCard(book: reading[i], showReal: store.showCovers),
              ),
            ),
          ],
          const SizedBox(height: 14),
          const _QuickRow(),
          const SizedBox(height: 12),
          _Tiles(store: store),
        ],
      ),
    );
  }

  static int _perMonth(int done, int goal) {
    final now = DateTime.now();
    final monthsLeft = (12 - now.month - now.day / 31).clamp(1, 12);
    return ((goal - done) / monthsLeft).ceil().clamp(1, 1000).toInt();
  }

  Future<void> _editGoal(BuildContext context, LibraryStore store) async {
    final ctrl = TextEditingController(text: '${store.goal}');
    final v = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Books to read in ${DateTime.now().year}'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(c, int.tryParse(ctrl.text)),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (v != null && v > 0) store.setGoal(v);
  }
}

class _NightCard extends StatelessWidget {
  final Book book;
  final bool showReal;
  const _NightCard({required this.book, required this.showReal});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => openBook(context, book),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 320,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: const Color(0xFFFFF6F2), borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            BookCover(book: book, width: 66, showReal: showReal),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(book.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: serif(16, color: AppColors.ink)),
                  Text(book.firstAuthor, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.mute, fontSize: 13)),
                  Builder(builder: (context) {
                    final p = context.watch<LibraryStore>().readingStats.predict(book);
                    if (p == null || p.pagesLeft == 0) return const SizedBox.shrink();
                    final t = p.hours != null ? '~${ReadingStats.hours(p.hours!)} left' : '${p.pagesLeft} pages left';
                    return Text(t, maxLines: 1, style: const TextStyle(color: AppColors.rose, fontSize: 11.5, fontWeight: FontWeight.w700));
                  }),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: book.progress,
                      minHeight: 7,
                      backgroundColor: const Color(0xFFF0DCD7),
                      color: AppColors.rose,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    book.pages == null
                        ? 'Tap to log your page'
                        : 'Page ${book.currentPage} of ${book.pages} · ${(book.progress * 100).round()}%',
                    style: const TextStyle(color: AppColors.mute, fontSize: 12),
                  ),
                ],
              ),
            ),
            Builder(builder: (context) {
              final store = context.watch<LibraryStore>();
              final mine = store.activeBookId == book.id && store.activeStart != null;
              return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: mine ? AppColors.gold : AppColors.rose),
                  tooltip: mine ? 'Stop the timer' : 'Start reading timer',
                  onPressed: () async {
                    if (mine) {
                      await stopReadingFlow(context);
                    } else {
                      if (store.activeBookId != null) {
                        await stopReadingFlow(context);
                        if (store.activeBookId != null) return;
                      }
                      store.startReading(book);
                    }
                  },
                  icon: Icon(mine ? Icons.stop_rounded : Icons.play_arrow_rounded, color: Colors.white),
                ),
                if (mine)
                  InkWell(
                    onTap: store.isPaused ? store.resumeReading : store.pauseReading,
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(store.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 14, color: AppColors.rose),
                        const TimerText(style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.rose)),
                      ]),
                    ),
                  )
                else
                  InkWell(
                    onTap: () => updatePageFlow(context, book),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Text('page', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.rose)),
                    ),
                  ),
              ]);
            }),
          ],
        ),
      ),
    );
  }
}

class _BookTile extends StatelessWidget {
  final Book book;
  final bool showReal;
  const _BookTile({required this.book, required this.showReal});

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);
    return InkWell(
      onTap: () => openBook(context, book),
      borderRadius: BorderRadius.circular(10),
      child: LayoutBuilder(
        builder: (c, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BookCover(book: book, width: box.maxWidth, showReal: showReal),
            const SizedBox(height: 8),
            Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: serif(14, color: Theme.of(context).colorScheme.onSurface)),
            Text(book.firstAuthor, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 12.5)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusPill(status: book.status),
                if (book.isWish) const _MiniPill('🛒 To buy', Color(0xFFFFE0C2), Color(0xFF7A3D00)),
                if (book.own == 'none') const _MiniPill('Not owned', Color(0xFFE9E2E6), Color(0xFF5A4A53)),
                if (book.formatBadge.isNotEmpty) _MiniPill(book.formatBadge, const Color(0xFFE3ECF5), const Color(0xFF24425E)),
                if (book.hasReview) const _MiniPill('✍', Color(0xFFFFF1C2), Color(0xFF6B4300)),
                if (book.rating > 0) Stars(rating: book.rating, size: 12),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  final ReadStatus status;
  const StatusPill({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (status) {
      ReadStatus.read => (const Color(0xFFD9EFE0), const Color(0xFF1F5A35)),
      ReadStatus.reading => (const Color(0xFFFFE6B3), const Color(0xFF6B4300)),
      ReadStatus.dnf => (const Color(0xFFE9E2E6), const Color(0xFF5A4A53)),
      ReadStatus.tbr => (AppColors.chip, AppColors.ink),
    };
    final label = status == ReadStatus.tbr ? 'To read' : status == ReadStatus.dnf ? 'DNF' : status.label;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
      child: Text(label, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}

class _FilterBarDelegate extends SliverPersistentHeaderDelegate {
  @override
  double get minExtent => 124;
  @override
  double get maxExtent => 124;
  @override
  bool shouldRebuild(covariant SliverPersistentHeaderDelegate old) => true;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      const _FilterBar();
}

class _FilterBar extends StatefulWidget {
  const _FilterBar();
  @override
  State<_FilterBar> createState() => _FilterBarState();
}

class _FilterBarState extends State<_FilterBar> {
  late final TextEditingController _q;

  @override
  void initState() {
    super.initState();
    _q = TextEditingController(text: context.read<LibraryStore>().query);
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final chips = [
      ('all', 'All'),
      ('reading', 'Reading'),
      ('tbr', 'Want to read'),
      ('read', 'Read'),
      ('dnf', 'DNF'),
      ('fav', '♥ Favourites'),
      ('own', '📚 Owned'),
      ('wish', '🛒 Wishlist'),
      ('reviewed', '✍ Reviews'),
      ('digital', '📱 Digital'),
      ('ku', '📲 Kindle Unlimited'),
      ('physical', '📚 Physical'),
    ];
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: TextField(
                      controller: _q,
                      onChanged: (v) => store.setFilter(q: v),
                      decoration: InputDecoration(
                        hintText: 'Search title, author, ISBN, mood…',
                        prefixIcon: const Icon(Icons.search),
                        contentPadding: EdgeInsets.zero,
                        suffixIcon: _q.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () {
                                  _q.clear();
                                  store.setFilter(q: '');
                                },
                              ),
                      ),
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Genre',
                  icon: Icon(Icons.category_outlined,
                      color: store.genreFilter.isEmpty ? null : AppColors.rose),
                  onSelected: (g) => store.setFilter(genre: g),
                  itemBuilder: (_) => [
                    CheckedPopupMenuItem(value: '', checked: store.genreFilter.isEmpty, child: const Text('All genres')),
                    ...store.genresInUse.map((g) =>
                        CheckedPopupMenuItem(value: g, checked: store.genreFilter == g, child: Text(g))),
                  ],
                ),
                PopupMenuButton<SortBy>(
                  tooltip: 'Sort',
                  icon: const Icon(Icons.sort_rounded),
                  onSelected: (s) => store.setFilter(sortBy: s),
                  itemBuilder: (_) => SortBy.values
                      .map((s) => CheckedPopupMenuItem(value: s, checked: store.sort == s, child: Text(s.label)))
                      .toList(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: chips
                    .map((c) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: c.$1 == 'all'
                              ? ChoiceChip(
                                  label: Text('${c.$2}  ${store.books.length}'),
                                  selected: store.filters.isEmpty,
                                  onSelected: (_) => store.toggleFilter('all'),
                                )
                              : FilterChip(
                                  label: Text('${c.$2}  ${store.countWith(c.$1)}'),
                                  selected: store.filterOn(c.$1),
                                  onSelected: (_) => store.toggleFilter(c.$1),
                                ),
                        ))
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _MiniPill extends StatelessWidget {
  final String text;
  final Color bg, fg;
  const _MiniPill(this.text, this.bg, this.fg);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Text(text, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

class _PacePill extends StatelessWidget {
  final int done, goal;
  const _PacePill({required this.done, required this.goal});
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final doy = now.difference(DateTime(now.year, 1, 1)).inDays + 1;
    final pace = done - (goal * doy / 365).floor();
    final on = pace >= 0;
    return _MiniPill(on ? 'on track' : '${-pace} behind', on ? const Color(0xFFD9EFE0) : const Color(0xFFFFE6B3),
        on ? const Color(0xFF1F5A35) : const Color(0xFF6B4300));
  }
}

/// The six tappable summary tiles from the web tracker.
class _Tiles extends StatelessWidget {
  final LibraryStore store;
  const _Tiles({required this.store});

  @override
  Widget build(BuildContext context) {
    final year = DateTime.now().year;
    final all = store.books;
    final read = store.read;
    final yr = store.readInYear(year);
    final owned = all.where((b) => b.isOwned).toList();
    final ownRead = owned.where((b) => b.status == ReadStatus.read).length;
    final pctR = owned.isEmpty ? 0 : (ownRead / owned.length * 100).round();
    final ownUnread = owned.where((b) => b.status == ReadStatus.tbr).length;
    final reading = store.reading;
    final wish = store.wishlist;
    final wTot = wish.fold<int>(0, (s, b) => s + (b.price ?? 0));
    final rated = read.where((b) => b.rating > 0).toList();
    final avg = rated.isEmpty ? '' : ' · avg ${(rated.fold<double>(0, (s, b) => s + b.rating) / rated.length).toStringAsFixed(1)} ★';
    final pYr = yr.fold<int>(0, (s, b) => s + (b.pages ?? 0));
    String n(int x) => x.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (m) => '${m[1]},');
    final tiles = [
      ('own', '📚', '${owned.length}', 'books owned', '$pctR% of them read', pctR / 100.0),
      ('read', '✅', '${read.length}', 'books read', '${yr.length} in $year$avg', null),
      ('reading', '📖', '${reading.length}', 'reading now', reading.isEmpty ? 'nothing open' : reading.first.title + (reading.length > 1 ? ' +${reading.length - 1}' : ''), null),
      ('tbr', '🔖', '${store.count('tbr')}', 'want to read', '$ownUnread of them owned', null),
      ('ownunread', '⏳', '$ownUnread', 'owned, not read', ownUnread > 0 ? 'your to-read pile' : 'all caught up!', null),
      ('dnf', '🚫', '${store.count('dnf')}', 'did not finish', store.count('dnf') == 0 ? 'none — nice!' : 'set aside', null),
      ('fav', '♥', '${store.count('fav')}', 'favourites', 'books you loved', null),
      ('wish', '🛒', '${wish.length}', 'on the wishlist', wTot > 0 ? '₹${n(wTot)} total' : 'books to buy', null),
      ('pages', '📄', n(store.pagesRead), 'pages read', '${n(pYr)} in $year', null),
    ];
    final order = ['own', 'read', 'tbr', 'reading', 'ownunread', 'dnf', 'fav', 'wish', 'pages'];
    tiles.sort((x, y) => order.indexOf(x.$1).compareTo(order.indexOf(y.$1)));
    final shown = store.tilesExpanded ? tiles : tiles.take(3).toList();
    final cols = MediaQuery.sizeOf(context).width > 1000 ? 9 : 3;
    return Column(children: [
      GridView.count(
        crossAxisCount: cols,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.55,
        children: shown.map((t) {
          final on = store.filters.length == 1 && store.filterOn(t.$1);
          return Tooltip(
            message: t.$5,
            child: Material(
              color: on ? const Color(0x2EF0AC2E) : Colors.white.withValues(alpha: 0.08),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: on ? AppColors.gold : Colors.white.withValues(alpha: 0.06)),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => store.goTo(t.$1),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text('${t.$2} ${t.$3}', style: serif(20, color: const Color(0xFFFBEEF2))),
                      ),
                      Text(t.$4, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFE2C6D3), fontSize: 11.5, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: const Color(0xFFE2C6D3), minimumSize: const Size(0, 34)),
          onPressed: store.toggleTiles,
          icon: Icon(store.tilesExpanded ? Icons.expand_less : Icons.expand_more, size: 18),
          label: Text(store.tilesExpanded ? 'Fewer' : 'More counts'),
        ),
      ),
    ]);
  }
}

/// Below the dashboard: books added lately and a way into the full list.
class _HomeMore extends StatelessWidget {
  const _HomeMore();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final recent = [...store.books]..sort((a, b) => b.added.compareTo(a.added));
    final read = store.read.where((b) => b.end != null).toList()..sort((a, b) => b.end!.compareTo(a.end!));
    Widget strip(String title, List<Book> l, {VoidCallback? more}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
            child: Row(children: [
              Expanded(child: Text(title, style: serif(19))),
              if (more != null) TextButton(onPressed: more, child: const Text('See all')),
            ]),
          ),
          SizedBox(
            height: 150,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              scrollDirection: Axis.horizontal,
              itemCount: l.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (c, i) => InkWell(
                onTap: () => openBook(context, l[i]),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: BookCover(book: l[i], width: 96, showReal: store.showCovers),
                ),
              ),
            ),
          ),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (recent.isNotEmpty) strip('Recently added', recent.take(12).toList()),
      if (read.isNotEmpty) strip('Recently finished', read.take(12).toList(), more: () => openHistory(context)),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 110),
        child: OutlinedButton.icon(
          onPressed: () => store.setTab(1),
          icon: const Icon(Icons.auto_stories_outlined),
          label: Text('See all ${store.books.length} books'),
        ),
      ),
    ]);
  }
}

/// Two small buttons: this month's TBR and "What next?".
class _QuickRow extends StatelessWidget {
  const _QuickRow();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final now = store.tbrThisMonth;
    final m = store.tbrMonths.where((e) => e.$1 == now).firstOrNull;
    final read = m?.$2.where((b) => b.status == ReadStatus.read).length ?? 0;
    Widget pill(String emoji, String title, String sub, VoidCallback onTap) => Expanded(
          child: Material(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(children: [
                  Text(emoji, style: const TextStyle(fontSize: 20)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFFBEEF2), fontWeight: FontWeight.w700, fontSize: 14)),
                      Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFE2C6D3), fontSize: 11.5)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        );
    return Row(children: [
      pill('🗓️', m == null ? 'Monthly TBR' : '${TbrPlanner.months[DateTime.now().month - 1]} TBR',
          m == null ? 'Plan your months' : '$read of ${m.$2.length} read', () => openTbr(context)),
      const SizedBox(width: 10),
      pill('✨', 'What next?', 'Pick by mood', () => openSuggest(context)),
    ]);
  }
}


class _Pager extends StatelessWidget {
  final int page, pages, total, size;
  final LibraryStore store;
  final bool compact; // a one-line pager above the list
  const _Pager({required this.page, required this.pages, required this.total, required this.size, required this.store, this.compact = false});

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Row(children: [
        Text('Page ${page + 1} of $pages', style: const TextStyle(color: AppColors.mute, fontSize: 13)),
        const Spacer(),
        IconButton(
          tooltip: 'Previous page',
          onPressed: page > 0 ? () => store.setPage(page - 1) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        IconButton(
          tooltip: 'Next page',
          onPressed: page < pages - 1 ? () => store.setPage(page + 1) : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ]);
    }
    if (total <= 24 && size != 0) return const SizedBox.shrink();
    final from = size == 0 ? 1 : page * size + 1;
    final to = size == 0 ? total : ((page + 1) * size).clamp(0, total);
    final nums = <int>[];
    for (var k = 0; k < pages; k++) {
      if (k == 0 || k == pages - 1 || (k - page).abs() <= 1) nums.add(k);
    }
    final items = <Widget>[];
    int? prev;
    for (final k in nums) {
      if (prev != null && k - prev > 1) items.add(const Padding(padding: EdgeInsets.symmetric(horizontal: 2), child: Text('…')));
      items.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: k == page
            ? FilledButton(onPressed: null, style: FilledButton.styleFrom(minimumSize: const Size(44, 44), padding: EdgeInsets.zero), child: Text('${k + 1}'))
            : OutlinedButton(
                onPressed: () => store.setPage(k),
                style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44), padding: EdgeInsets.zero),
                child: Text('${k + 1}')),
      ));
      prev = k;
    }
    return Column(
      children: [
        if (pages > 1)
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 6,
            children: [
              IconButton(
                  tooltip: 'Previous page',
                  onPressed: page > 0 ? () => store.setPage(page - 1) : null,
                  icon: const Icon(Icons.chevron_left)),
              ...items,
              IconButton(
                  tooltip: 'Next page',
                  onPressed: page < pages - 1 ? () => store.setPage(page + 1) : null,
                  icon: const Icon(Icons.chevron_right)),
            ],
          ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('$from–$to of $total  ·  Show ', style: const TextStyle(color: AppColors.mute)),
            DropdownButton<int>(
              value: size,
              underline: const SizedBox.shrink(),
              items: const [24, 48, 96, 0]
                  .map((z) => DropdownMenuItem(value: z, child: Text(z == 0 ? 'all' : '$z')))
                  .toList(),
              onChanged: (v) => store.setPageSize(v ?? 24),
            ),
            const Text(' per page', style: TextStyle(color: AppColors.mute)),
          ],
        ),
      ],
    );
  }
}


/// One of your reviews, shown in full.
class _ReviewCard extends StatelessWidget {
  final Book book;
  final bool showReal;
  const _ReviewCard({required this.book, required this.showReal});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurface.withValues(alpha: 0.6);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => openBook(context, book),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BookCover(book: book, width: 64, showReal: showReal),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(book.title, style: serif(17, color: scheme.onSurface)),
                    Text(book.firstAuthor, style: TextStyle(color: muted, fontSize: 13)),
                    const SizedBox(height: 4),
                    Row(children: [
                      if (book.rating > 0) Stars(rating: book.rating, size: 15),
                      if (book.end != null) Text('  · finished ${Book.dateLabel(book.end)}', style: TextStyle(color: muted, fontSize: 12)),
                    ]),
                    const SizedBox(height: 8),
                    Text(book.review.trim(), style: const TextStyle(height: 1.45)),
                    if (book.quote.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text('“${book.quote.trim()}”', style: TextStyle(fontStyle: FontStyle.italic, color: muted)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
