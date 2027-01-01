import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../services/library_store.dart';
import '../services/reading_log.dart';
import '../services/tbr_planner.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';
import 'book_detail_screen.dart';
import 'suggest_screen.dart';
import 'reel_screen.dart';
import 'tbr_share_screen.dart';

/// One Share button for a month: a picture or a Reel.
Future<void> shareMonth(BuildContext context, String month) => showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Share ${TbrPlanner.label(month)}', style: serif(20)),
          ),
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Text('Image'),
            subtitle: const Text('A picture of the month for your feed or story'),
            onTap: () {
              Navigator.pop(c);
              openTbrShare(context, month);
            },
          ),
          ListTile(
            leading: const Icon(Icons.movie_creation_outlined),
            title: const Text('Reel'),
            subtitle: const Text('A short video of this month's books'),
            onTap: () {
              Navigator.pop(c);
              openReel(context, month);
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );

void openTbr(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => const TbrScreen()));

/// Month-by-month reading plan.
class TbrScreen extends StatelessWidget {
  final bool embedded; // inside the Plan tab: no app bar of its own
  const TbrScreen({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final months = store.tbrMonths;
    if (embedded) {
      final body = months.isEmpty ? const SingleChildScrollView(child: _Setup()) : _Plan(months: months);
      return Stack(children: [
        Positioned.fill(child: body),
        if (months.isNotEmpty)
          Positioned(
            top: 0,
            right: 4,
            child: PopupMenuButton<String>(
              tooltip: 'Plan options',
              onSelected: (v) => _menu(context, store, v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'new', child: Text('Make a new plan')),
                PopupMenuItem(value: 'copy', child: Text('Copy plan as text')),
                PopupMenuItem(value: 'clear', child: Text('Clear plan')),
              ],
            ),
          ),
      ]);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Monthly TBR'),
        actions: [
          IconButton(tooltip: 'What should I read next?', onPressed: () => openSuggest(context), icon: const Icon(Icons.auto_awesome)),
          if (months.isNotEmpty)
            PopupMenuButton<String>(
              onSelected: (v) => _menu(context, store, v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'new', child: Text('Make a new plan')),
                PopupMenuItem(value: 'copy', child: Text('Copy plan as text')),
                PopupMenuItem(value: 'clear', child: Text('Clear plan')),
              ],
            ),
        ],
      ),
      body: months.isEmpty ? const SingleChildScrollView(child: _Setup()) : _Plan(months: months),
    );
  }

  static Future<void> _menu(BuildContext context, LibraryStore store, String v) async {
    switch (v) {
      case 'new':
        await showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => const SafeArea(child: SingleChildScrollView(child: _Setup(replacing: true))),
        );
      case 'copy':
        final buf = StringBuffer();
        for (final (k, list) in store.tbrMonths) {
          buf.writeln(TbrPlanner.label(k));
          for (final b in list) {
            buf.writeln('${b.status == ReadStatus.read ? '✓' : '•'} ${b.title}${b.author.isEmpty ? '' : ' — ${b.author}'}');
          }
          buf.writeln();
        }
        await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Plan copied — paste it anywhere.')));
        }
      case 'clear':
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Clear the plan?'),
            content: const Text('Your books stay in the library — only the monthly plan goes.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Clear')),
            ],
          ),
        );
        if (ok == true) store.clearTbrPlan();
    }
  }
}

class _Setup extends StatefulWidget {
  final bool replacing;
  const _Setup({this.replacing = false});
  @override
  State<_Setup> createState() => _SetupState();
}

class _SetupState extends State<_Setup> {
  late int per = context.read<LibraryStore>().tbrPerMonth;
  bool wish = false;

  void _make(List<Book> pool) {
    final store = context.read<LibraryStore>();
    if (pool.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No unread books to plan yet.')));
      return;
    }
    store.makeTbrPlan(pool, perMonth: per);
    if (widget.replacing) Navigator.pop(context);
    final n = store.tbrMonths.length;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Planned ${pool.length} books over $n months — about $per a month.')));
  }

  Future<void> _paste() async {
    final ctl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Paste your TBR list'),
        content: SizedBox(
          width: 400,
          child: TextField(
            controller: ctl,
            maxLines: 12,
            minLines: 8,
            decoration: const InputDecoration(
              hintText: 'One title per line\n\nAtomic Habits\nThe Kite Runner\nVerity – Colleen Hoover',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Plan these')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    final store = context.read<LibraryStore>();
    final (books, matched, added) = store.booksFromTitleList(text);
    _make(books);
    if (added > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        content: Text('$matched matched your shelf · $added new books added. Their genres and pages are being '
            'looked up online, so tap ⋮ → Make a new plan later for a better genre mix.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final pool = store.tbrPool(includeWish: wish);
    final months = pool.isEmpty ? 0 : (pool.length / per).ceil();
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.replacing ? 'Make a new plan' : 'Plan your reading, month by month', style: serif(24)),
          const SizedBox(height: 6),
          Text(
            'Each month gets a mix of genres, at most one big book, series in order, and seasonal picks — '
            'Christmas reads in December, a romance in February, horror in October, a habits book in January.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 20),
          Text('Books a month: $per', style: const TextStyle(fontWeight: FontWeight.w700)),
          Slider(
            value: per.toDouble(),
            min: 2,
            max: 15,
            divisions: 13,
            label: '$per',
            onChanged: (v) => setState(() => per = v.round()),
          ),
          Text('Short and children’s books count as half.', style: TextStyle(color: muted, fontSize: 12)),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: wish,
            onChanged: (v) => setState(() => wish = v),
            title: const Text('Include wishlist books'),
            subtitle: const Text('Books you still need to buy'),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: pool.isEmpty ? null : () => _make(pool),
            icon: const Icon(Icons.calendar_month),
            label: Text(pool.isEmpty ? 'No unread books yet' : 'Plan my ${pool.length} unread books (~$months months)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _paste,
            icon: const Icon(Icons.content_paste),
            label: const Text('Paste a list of titles instead'),
          ),
          if (widget.replacing)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('This replaces your current plan. Books you have read stay read.',
                  style: TextStyle(color: muted, fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

class _Plan extends StatelessWidget {
  final List<(String, List<Book>)> months;
  const _Plan({required this.months});

  @override
  Widget build(BuildContext context) {
    final store = context.read<LibraryStore>();
    final now = store.tbrThisMonth;
    final thisYear = now.substring(0, 4);
    final years = {...months.map((m) => m.$1.substring(0, 4)), thisYear}.toList()..sort();
    final total = months.fold<int>(0, (s, m) => s + m.$2.length);
    final read = months.fold<int>(0, (s, m) => s + m.$2.where((b) => b.status == ReadStatus.read).length);
    final carry = store.tbrUnfinishedPast;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);

    Widget yearList(String y) {
      final ms = months.where((m) => m.$1.startsWith(y)).toList();
      final yr = ms.fold<int>(0, (s, m) => s + m.$2.where((b) => b.status == ReadStatus.read).length);
      final yt = ms.fold<int>(0, (s, m) => s + m.$2.length);
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 44, 10),
            child: Text(
              ms.isEmpty ? 'Nothing planned for $y yet.' : '$y: $yr of $yt read · whole plan: $read of $total · ${store.tbrPerMonth} a month',
              style: TextStyle(color: muted),
            ),
          ),
          if (y == thisYear && carry > 0)
            Card(
              color: const Color(0xFFFFF3DC),
              child: ListTile(
                leading: const Text('⏳', style: TextStyle(fontSize: 22)),
                title: Text('$carry book${carry == 1 ? '' : 's'} from earlier months not read yet',
                    style: const TextStyle(color: Color(0xFF3A2A20))),
                subtitle: Wrap(spacing: 4, children: [
                  TextButton(
                    onPressed: () => finishedSomeFlow(context),
                    child: const Text('I finished some'),
                  ),
                  TextButton(
                    onPressed: () {
                      final n = store.rollOverTbr();
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text('Moved $n to ${TbrPlanner.label(now)}.')));
                    },
                    child: const Text('Move the rest to this month'),
                  ),
                ]),
              ),
            ),
          for (final m in ms) _MonthCard(month: m.$1, books: m.$2, current: m.$1 == now),
        ],
      );
    }

    return DefaultTabController(
      length: years.length,
      initialIndex: years.indexOf(thisYear),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.only(right: 44),
          child: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final y in years) Tab(text: y)],
          ),
        ),
        Expanded(child: TabBarView(children: [for (final y in years) yearList(y)])),
      ]),
    );
  }
}

class _MonthCard extends StatelessWidget {
  final String month;
  final List<Book> books;
  final bool current;
  const _MonthCard({required this.month, required this.books, required this.current});

  @override
  Widget build(BuildContext context) {
    final read = books.where((b) => b.status == ReadStatus.read).length;
    final pct = books.isEmpty ? 0.0 : read / books.length;
    final st = context.watch<LibraryStore>().readingStats;
    double? hrs;
    for (final b in books.where((b) => b.status != ReadStatus.read && (b.pages ?? 0) > 0)) {
      final h = st.hoursFor(b, (b.pages! - b.currentPage).clamp(0, 100000));
      if (h != null) hrs = (hrs ?? 0) + h;
    }
    const onPlum = Color(0xFFFBEEF2);
    final head = current ? onPlum : AppColors.ink;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      color: current ? AppColors.plum : AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: current ? AppColors.plum : AppColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (current)
                    const Text('THIS MONTH',
                        style: TextStyle(color: AppColors.gold, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                  Text(TbrPlanner.label(month), style: serif(22, color: head)),
                  if (hrs != null && hrs > 0)
                    Text('≈ ${ReadingStats.hours(hrs)} of reading left at your speed',
                        style: TextStyle(fontSize: 12, color: current ? const Color(0xFFE2C6D3) : AppColors.mute)),
                ]),
              ),
              Text('$read / ${books.length}', style: serif(18, color: current ? AppColors.gold : AppColors.rose)),
              IconButton(
                tooltip: 'Share · image or Reel',
                onPressed: () => shareMonth(context, month),
                icon: Icon(Icons.ios_share, color: current ? AppColors.gold : AppColors.rose),
              ),
            ]),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: pct,
                  minHeight: 5,
                  color: AppColors.gold,
                  backgroundColor: current ? Colors.white.withValues(alpha: 0.15) : AppColors.chip,
                ),
              ),
            ),
            const SizedBox(height: 6),
            for (final b in books) _BookRow(book: b, month: month, onDark: current),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: current ? AppColors.gold : AppColors.rose),
                onPressed: () async {
                  final store = context.read<LibraryStore>();
                  final id = await pickBookForTbr(context, 'Add to ${TbrPlanner.label(month)}', month: month);
                  if (id != null) {
                    final wasPlanned = store.tbrMonthOf(id) != null;
                    store.moveTbr(id, month);
                    if (!wasPlanned && store.byId(id)?.status != ReadStatus.tbr) store.tbrExtras.add(id);
                  }
                },
                icon: const Icon(Icons.add),
                label: const Text('Add a book'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BookRow extends StatelessWidget {
  final Book book;
  final String month;
  final bool onDark;
  const _BookRow({required this.book, required this.month, required this.onDark});

  @override
  Widget build(BuildContext context) {
    final store = context.read<LibraryStore>();
    final done = book.status == ReadStatus.read;
    final reading = book.status == ReadStatus.reading;
    final ink = onDark ? const Color(0xFFFBEEF2) : AppColors.ink;
    final mute = onDark ? const Color(0xFFD6B7C6) : AppColors.mute;
    final sub = [if (book.author.isNotEmpty) book.author, if (book.genre.isNotEmpty) book.genre].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BookDetailScreen(bookId: book.id))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: BookCover(book: book, width: 34, showReal: store.showCovers),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(book.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    decoration: done ? TextDecoration.lineThrough : null,
                    decorationColor: mute,
                  )),
              if (sub.isNotEmpty)
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: mute, fontSize: 12)),
            ]),
          ),
          if (store.tbrExtras.contains(book.id))
            Tooltip(
              message: 'You read this outside the plan, so it was added',
              child: Container(
                margin: const EdgeInsets.only(left: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: onDark ? Colors.white.withValues(alpha: 0.15) : AppColors.chip,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('📌 added', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: ink)),
              ),
            ),
          if (reading) const Padding(padding: EdgeInsets.only(left: 4), child: Text('📖')),
          IconButton(
            tooltip: done ? 'Read' : 'Mark as read',
            onPressed: () async {
              if (done) {
                store.setStatus(book, ReadStatus.tbr);
                book.end = null;
                return;
              }
              if (month.compareTo(store.tbrThisMonth) < 0) {
                final when = await askFinishDate(context, month);
                if (when != null) store.finishOn(book, when);
              } else {
                store.setStatus(book, ReadStatus.read);
              }
            },
            icon: Icon(done ? Icons.check_circle : Icons.radio_button_unchecked,
                color: done ? AppColors.gold : mute),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: mute),
            onSelected: (v) => _act(context, store, v),
            itemBuilder: (_) => [
              if (!reading && !done) const PopupMenuItem(value: 'reading', child: Text('Start reading')),
              const PopupMenuItem(value: 'swap', child: Text('Swap for another book…')),
              const PopupMenuItem(value: 'next', child: Text('Push to next month')),
              const PopupMenuItem(value: 'move', child: Text('Move to another month…')),
              const PopupMenuItem(value: 'remove', child: Text('Take out of the plan')),
            ],
          ),
        ]),
      ),
    );
  }

  Future<void> _act(BuildContext context, LibraryStore store, String v) async {
    switch (v) {
      case 'reading':
        store.setStatus(book, ReadStatus.reading);
      case 'next':
        store.moveTbr(book.id, TbrPlanner.nextKey(month));
      case 'remove':
        store.removeFromTbr(book.id);
      case 'swap':
        final id = await pickBookForTbr(context, 'Swap “${book.title}” for…', month: month, exclude: book.id);
        if (id != null) {
          final from = store.tbrMonthOf(id);
          store.swapTbr(book.id, id);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(from == null
                  ? 'Swapped. “${book.title}” is out of the plan.'
                  : 'Swapped. “${book.title}” moved to ${TbrPlanner.label(from)}.'),
            ));
          }
        }
      case 'move':
        final now = store.tbrThisMonth;
        final keys = <String>{...store.tbrPlan.keys.where((k) => k.compareTo(now) >= 0)};
        var k = now;
        for (var i = 0; i < 12; i++) {
          keys.add(k);
          k = TbrPlanner.nextKey(k);
        }
        final list = keys.toList()..sort();
        final to = await showDialog<String>(
          context: context,
          builder: (c) => SimpleDialog(
            title: Text('Move “${book.title}” to'),
            children: [
              for (final m in list)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, m),
                  child: Text(TbrPlanner.label(m) + (m == month ? '  (now)' : '')),
                ),
            ],
          ),
        );
        if (to != null && to != month) store.moveTbr(book.id, to);
    }
  }
}

/// Small card for the shelf header: this month's picks at a glance.
class TbrHeaderCard extends StatelessWidget {
  const TbrHeaderCard({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final now = store.tbrThisMonth;
    final m = store.tbrMonths.where((e) => e.$1 == now).firstOrNull;
    const onPlum = Color(0xFFFBEEF2);
    const soft = Color(0xFFE2C6D3);
    final read = m?.$2.where((b) => b.status == ReadStatus.read).length ?? 0;
    final next = m?.$2.where((b) => b.status != ReadStatus.read).take(3).map((b) => b.title).join(' · ') ?? '';
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => openTbr(context),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            const Text('🗓️', style: TextStyle(fontSize: 26)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  m == null
                      ? (store.tbrPlan.isEmpty ? 'Plan a monthly TBR' : 'Nothing planned for ${TbrPlanner.label(now)}')
                      : '${TbrPlanner.months[DateTime.now().month - 1]} TBR · $read of ${m.$2.length} read',
                  style: serif(17, color: onPlum),
                ),
                const SizedBox(height: 2),
                Text(
                  m == null
                      ? 'Spread your unread books over the months ahead'
                      : (next.isEmpty ? 'All done this month — wonderful!' : 'Up next: $next'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: soft, fontSize: 13),
                ),
              ]),
            ),
            const Icon(Icons.chevron_right, color: soft),
          ]),
        ),
      ),
    );
  }
}

/// Lets you choose an unread book (search by title or author). Returns its id.
Future<String?> pickBookForTbr(BuildContext context, String title, {required String month, String? exclude}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _BookPicker(title: title, month: month, exclude: exclude),
  );
}

class _BookPicker extends StatefulWidget {
  final String title, month;
  final String? exclude;
  const _BookPicker({required this.title, required this.month, this.exclude});
  @override
  State<_BookPicker> createState() => _BookPickerState();
}

class _BookPickerState extends State<_BookPicker> {
  String q = '';
  bool wish = false;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    final ql = q.toLowerCase();
    final list = store
        .tbrCandidates(widget.month, includeWish: wish)
        .where((b) => b.id != widget.exclude && store.tbrMonthOf(b.id) != widget.month)
        .where((b) => ql.isEmpty || '${b.title} ${b.author} ${b.genre}'.toLowerCase().contains(ql))
        .toList()
      ..sort((a, b) {
        final pa = store.tbrMonthOf(a.id) == null ? 0 : 1, pb = store.tbrMonthOf(b.id) == null ? 0 : 1;
        return pa != pb ? pa.compareTo(pb) : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.85,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.title, style: serif(20)),
            const SizedBox(height: 10),
            TextField(
              autofocus: false,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search title, author or genre'),
              onChanged: (v) => setState(() => q = v),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: wish,
              onChanged: (v) => setState(() => wish = v ?? false),
              title: const Text('Show wishlist books too'),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ]),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('No unread books match.'))
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (c, i) {
                    final b = list[i];
                    final at = store.tbrMonthOf(b.id);
                    return ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: BookCover(book: b, width: 32, showReal: store.showCovers),
                      ),
                      title: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text([
                        if (b.author.isNotEmpty) b.author,
                        if (b.status == ReadStatus.read) '✓ read',
                        if (b.status == ReadStatus.reading) '📖 reading',
                        at == null ? 'Not planned yet' : 'Planned for ${TbrPlanner.label(at)}',
                      ].join(' · ')),
                      onTap: () => Navigator.pop(context, b.id),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

DateTime _endOf(String month) {
  final d = TbrPlanner.dateOf(month);
  return DateTime(d.year, d.month + 1, 0);
}

/// "When did you finish it?" for a book from an earlier month.
Future<DateTime?> askFinishDate(BuildContext context, String month) async {
  final end = _endOf(month);
  final name = TbrPlanner.months[end.month - 1];
  final pick = await showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('When did you finish it?'),
      children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'month'), child: Text('In $name (${end.day} $name ${end.year})')),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'today'), child: const Text('Today')),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'pick'), child: const Text('Pick a date…')),
      ],
    ),
  );
  if (pick == null || !context.mounted) return null;
  if (pick == 'month') return end;
  if (pick == 'today') return DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: end.isAfter(DateTime.now()) ? DateTime.now() : end,
    firstDate: DateTime(2000),
    lastDate: DateTime.now(),
    helpText: 'Finished on',
  );
}

/// Tick off books from earlier months that you finished but didn't mark.
Future<void> finishedSomeFlow(BuildContext context) async {
  final store = context.read<LibraryStore>();
  final items = store.tbrUnfinishedPastBooks;
  if (items.isEmpty) return;
  final chosen = <String>{};
  DateTime? custom;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(c).height * 0.75,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Which ones did you finish?', style: serif(20)),
                const SizedBox(height: 4),
                Text(
                  custom == null
                      ? 'They’ll be marked read on the last day of the month they were planned for.'
                      : 'They’ll be marked read on ${custom!.day}/${custom!.month}/${custom!.year}.',
                  style: TextStyle(color: Theme.of(c).colorScheme.onSurface.withValues(alpha: 0.7), fontSize: 13),
                ),
                TextButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: c,
                      initialDate: DateTime.now(),
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now(),
                      helpText: 'Finished on',
                    );
                    if (d != null) set(() => custom = d);
                  },
                  icon: const Icon(Icons.event, size: 18),
                  label: const Text('Use one date for all…'),
                ),
              ]),
            ),
            Expanded(
              child: ListView(children: [
                for (final (m, b) in items)
                  CheckboxListTile(
                    value: chosen.contains(b.id),
                    onChanged: (v) => set(() => v == true ? chosen.add(b.id) : chosen.remove(b.id)),
                    title: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${TbrPlanner.label(m)}${b.status == ReadStatus.reading ? ' · was reading' : ''}'),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton(
                onPressed: chosen.isEmpty ? null : () => Navigator.pop(c, true),
                child: Text(chosen.isEmpty ? 'Tick the books you finished' : 'Mark ${chosen.length} as read'),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
  if (ok != true) return;
  for (final (m, b) in items.where((x) => chosen.contains(x.$2.id))) {
    store.finishOn(b, custom ?? _endOf(m));
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Marked ${chosen.length} as read. Nice!')));
  }
}
