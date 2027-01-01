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
import 'wishlist_screen.dart' show openWishlist;
import '../ebook/ebooks_screen.dart' show openEbooks;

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
      final reading = store.reading;
      return ListView(padding: const EdgeInsets.only(bottom: 110), children: [
        const _Header(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (reading.isNotEmpty) ...[
              const Text('NOW READING',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.mute)),
              const SizedBox(height: 8),
              for (final b in reading)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _NightCard(book: b, showReal: store.showCovers, width: double.infinity),
                ),
              const SizedBox(height: 8),
            ],
            const _MonthCard(),
            const SizedBox(height: 14),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: const Color(0xFF2A1A00)),
                onPressed: () => openSuggest(context),
                icon: const Text('✨', style: TextStyle(fontSize: 18)),
                label: const Text('What should I read next?', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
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

    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
            child: Row(children: [
              Expanded(child: Text('Library', style: serif(28))),
              TextButton.icon(
                onPressed: () => openWishlist(context),
                icon: const Text('🛒'),
                label: Text('Wishlist ${store.wishlist.length}'),
              ),
              TextButton.icon(
                onPressed: () => openEbooks(context),
                icon: const Text('📱'),
                label: const Text('E-books'),
              ),
            ]),
          ),
        ),
        SliverPersistentHeader(pinned: true, delegate: _FilterBarDelegate()),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Builder(builder: (context) {
              final chips = store.panelFilters;
              final anyOn = chips.isNotEmpty || store.query.isNotEmpty || store.statusTab != 'all';
              return Wrap(
                key: _listKey,
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text('${allBooks.length} ${allBooks.length == 1 ? 'book' : 'books'}',
                        style: const TextStyle(color: AppColors.mute)),
                  ),
                  for (final c in chips)
                    InputChip(
                      label: Text(c.startsWith('genre:') ? c.substring(6) : LibraryStore.filterNames[c] ?? c),
                      selected: true,
                      showCheckmark: false,
                      onDeleted: () => store.removePanelFilter(c),
                      onPressed: () => openFilterPanel(context),
                    ),
                  if (anyOn && allBooks.isNotEmpty)
                    PopupMenuButton<ReadStatus>(
                      tooltip: 'Change all shown',
                      icon: const Icon(Icons.edit_note, size: 22),
                      onSelected: (s) async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: Text('Mark ${allBooks.length} books as “${s.label}”?'),
                            content: const Text('This changes every book shown right now.'),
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
                ],
              );
            }),
          ),
        ),
        if (books.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text('No books here. Try another tab or filter, or tap “Scan / add”.',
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
            onTap: () => openHistory(context, year: '$year'),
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
  final double width;
  const _NightCard({required this.book, required this.showReal, this.width = 320});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => openBook(context, book),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: width,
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

/// Search, one Filter button, and the four status tabs.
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
    final scheme = Theme.of(context).colorScheme;
    final n = store.panelFilters.length;
    const names = {'all': 'All', 'tbr': 'To read', 'reading': 'Reading', 'read': 'Read'};
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: TextField(
                      controller: _q,
                      onChanged: (v) => setState(() => store.setFilter(q: v)),
                      decoration: InputDecoration(
                        hintText: 'Search title or author',
                        prefixIcon: const Icon(Icons.search),
                        contentPadding: EdgeInsets.zero,
                        suffixIcon: _q.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () {
                                  _q.clear();
                                  setState(() => store.setFilter(q: ''));
                                },
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 48,
                  child: FilledButton.tonalIcon(
                    onPressed: () => openFilterPanel(context),
                    icon: const Icon(Icons.tune_rounded, size: 20),
                    label: n == 0
                        ? const Text('Filter')
                        : Row(mainAxisSize: MainAxisSize.min, children: [
                            const Text('Filter'),
                            const SizedBox(width: 6),
                            CircleAvatar(
                              radius: 10,
                              backgroundColor: AppColors.gold,
                              child: Text('$n', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF2A1A00))),
                            ),
                          ]),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              height: 52,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: scheme.onSurface.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(children: [
                for (final k in LibraryStore.statusTabs)
                  Expanded(
                    child: Material(
                      color: store.statusTab == k ? AppColors.gold : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => store.setStatusTab(k),
                        child: Center(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Text(names[k]!,
                                maxLines: 1,
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: store.statusTab == k ? const Color(0xFF2A1A00) : scheme.onSurface.withValues(alpha: 0.75))),
                            Text('${store.countTab(k)}',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: store.statusTab == k ? const Color(0xFF5A3C00) : scheme.onSurface.withValues(alpha: 0.5))),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Everything except the status tabs and the search, in one panel.
Future<void> openFilterPanel(BuildContext context) {
  final store = context.read<LibraryStore>();
  var format = store.groupValue('format');
  var source = store.groupValue('own');
  var genre = store.genreFilter;
  var sort = store.sort;
  var fav = store.filterOn('fav');
  var reviewed = store.filterOn('reviewed');
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      Set<String> fs() => {
            if (store.statusTab != 'all') store.statusTab,
            if (format.isNotEmpty) format,
            if (source.isNotEmpty) source,
            if (fav) 'fav',
            if (reviewed) 'reviewed',
          };
      final count = store.countWithPanel(fs(), genre);
      Widget label(String t) => Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 6),
            child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.mute)),
          );
      Widget choices(List<(String, String)> opts, String value, void Function(String) pick) => Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final o in opts)
                ChoiceChip(label: Text(o.$2), selected: value == o.$1, onSelected: (_) => set(() => pick(o.$1))),
            ],
          );
      return SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(c).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('Filter', style: serif(24))),
              TextButton(
                onPressed: () => set(() {
                  format = '';
                  source = '';
                  genre = '';
                  fav = false;
                  reviewed = false;
                  sort = SortBy.title;
                }),
                child: const Text('Clear all'),
              ),
            ]),
            label('FORMAT'),
            choices([('', 'Any'), ('physical', '📚 Physical'), ('digital', '📱 Kindle / e-book')], format, (v) => format = v),
            label('WHERE IT COMES FROM'),
            choices([('', 'Any'), ('own', 'I own it'), ('ku', 'Kindle Unlimited'), ('wish', 'Wishlist')], source, (v) => source = v),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  label('GENRE'),
                  DropdownButtonFormField<String>(
                    initialValue: genre,
                    isExpanded: true,
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Any genre')),
                      for (final g in store.genresInUse) DropdownMenuItem(value: g, child: Text(g, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => set(() => genre = v ?? ''),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  label('SORT BY'),
                  DropdownButtonFormField<SortBy>(
                    initialValue: sort,
                    isExpanded: true,
                    items: [for (final s in SortBy.values) DropdownMenuItem(value: s, child: Text(s.label, overflow: TextOverflow.ellipsis))],
                    onChanged: (v) => set(() => sort = v ?? SortBy.title),
                  ),
                ]),
              ),
            ]),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('♥ Only my favourites'),
              value: fav,
              onChanged: (v) => set(() => fav = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('✍ Only books I reviewed'),
              value: reviewed,
              onChanged: (v) => set(() => reviewed = v),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: () {
                  store.setGroup('format', format);
                  store.setGroup('own', source);
                  if (fav != store.filterOn('fav')) store.toggleFilter('fav');
                  if (reviewed != store.filterOn('reviewed')) store.toggleFilter('reviewed');
                  store.setFilter(genre: genre, sortBy: sort);
                  Navigator.pop(c);
                },
                child: Text('Show $count ${count == 1 ? 'book' : 'books'}'),
              ),
            ),
          ]),
        ),
      );
    }),
  );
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

/// This month's TBR in one card: how many read and what's up next. Opens Plan.
class _MonthCard extends StatelessWidget {
  const _MonthCard();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final scheme = Theme.of(context).colorScheme;
    final m = store.tbrMonths.where((e) => e.$1 == store.tbrThisMonth).firstOrNull;
    final list = m?.$2 ?? const <Book>[];
    final read = list.where((b) => b.status == ReadStatus.read).length;
    final next = list.where((b) => b.status != ReadStatus.read && b.status != ReadStatus.dnf).take(3).map((b) => b.title).toList();
    final month = TbrPlanner.months[DateTime.now().month - 1];
    return Material(
      color: scheme.onSurface.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => store.setTab(2),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('🗓️  $month TBR', style: serif(18))),
              Text(list.isEmpty ? 'Plan it ›' : '$read of ${list.length} read ›',
                  style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.w800, fontSize: 13)),
            ]),
            if (list.isNotEmpty) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: read / list.length,
                  minHeight: 6,
                  backgroundColor: scheme.onSurface.withValues(alpha: 0.1),
                  color: AppColors.gold,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              list.isEmpty
                  ? 'Pick the books you want to read this month.'
                  : next.isEmpty
                      ? 'All done this month 🎉'
                      : 'Up next: ${next.join(' · ')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.mute, fontSize: 13),
            ),
          ]),
        ),
      ),
    );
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
