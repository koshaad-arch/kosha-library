import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/book.dart';
import 'reading_log.dart';
import 'tbr_planner.dart';
import 'book_lookup.dart';
import 'genre_finder.dart';
import 'goodreads_sync.dart';
import 'page_finder.dart';

enum SortBy { title, author, rating, finished, shortest, recentlyAdded }

extension SortByX on SortBy {
  String get label => switch (this) {
        SortBy.title => 'Title A–Z',
        SortBy.author => 'Author A–Z',
        SortBy.rating => 'Highest rated',
        SortBy.finished => 'Recently finished',
        SortBy.shortest => 'Shortest first',
        SortBy.recentlyAdded => 'Recently added',
      };
}

/// Holds the whole library, persists it to SharedPreferences and exposes
/// filtered views for the UI.
class LibraryStore extends ChangeNotifier {
  static const _kBooks = 'library_v1';
  static const _kGoal = 'goal_v1';
  static const _kCovers = 'covers_v1';
  static const _kGrLast = 'gr_last_v1';

  final List<Book> _books = [];
  int goal = 24;
  bool showCovers = true;

  // Goodreads sync
  DateTime? grLastSync;
  String syncMessage = '';

  bool loaded = false;

  // page-number lookup
  bool findingPages = false;
  String pagesMessage = '';
  final Set<String> _pageTried = {};

  // UI filter state
  String query = '';
  /// Shelf filters, any number at once. Within a group (status, ownership,
  /// format) a book needs to match one; across groups it must match each.
  final Set<String> filters = {};
  static const filterGroups = {
    'reading': 'status', 'tbr': 'status', 'read': 'status', 'dnf': 'status',
    'own': 'own', 'ku': 'own', 'wish': 'own',
    'digital': 'format', 'physical': 'format',
  };
  bool filterOn(String k) => filters.contains(k);

  /// The Library's four tabs: 'all', 'tbr', 'reading' or 'read'.
  static const statusTabs = ['all', 'tbr', 'reading', 'read'];
  String get statusTab => filters.where((f) => filterGroups[f] == 'status').firstOrNull ?? 'all';
  void setStatusTab(String k) {
    filters.removeWhere((f) => filterGroups[f] == 'status');
    if (k != 'all') filters.add(k);
    page = 0;
    notifyListeners();
  }

  /// Books in a status tab, with the Filter-panel choices (not the search) applied.
  int countTab(String k) {
    final fs = {...filters.where((f) => filterGroups[f] != 'status'), if (k != 'all') k};
    return _books.where((b) => matchesAll(b, fs) && (genreFilter.isEmpty || b.genre == genreFilter)).length;
  }

  /// One choice per group in the Filter panel ('' = any).
  String groupValue(String group) => filters.where((f) => filterGroups[f] == group).firstOrNull ?? '';
  void setGroup(String group, String k) {
    filters.removeWhere((f) => filterGroups[f] == group);
    if (k.isNotEmpty) filters.add(k);
    page = 0;
    notifyListeners();
  }

  /// The Filter-panel choices that are on (shown as removable chips).
  List<String> get panelFilters => [
        ...filters.where((f) => filterGroups[f] != 'status'),
        if (genreFilter.isNotEmpty) 'genre:$genreFilter',
      ];
  void removePanelFilter(String k) {
    if (k.startsWith('genre:')) {
      genreFilter = '';
    } else {
      filters.remove(k);
    }
    page = 0;
    notifyListeners();
  }

  /// Clears the Filter panel, keeping the status tab and the search.
  void clearPanel() {
    filters.removeWhere((f) => filterGroups[f] != 'status');
    genreFilter = '';
    page = 0;
    notifyListeners();
  }

  /// Books that the Filter panel would show (for its "Show N books" button).
  int countWithPanel(Set<String> fs, String genre) =>
      _books.where((b) => matchesAll(b, fs) && (genre.isEmpty || b.genre == genre)).length;

  /// Shelf dashboard: 3 counts, or all of them.
  bool tilesExpanded = false;
  void toggleTiles() {
    tilesExpanded = !tilesExpanded;
    notifyListeners();
  }
  String get filterLabel => filters.map((k) => filterNames[k] ?? k).join(' + ');

  static bool matchesAll(Book b, Set<String> fs) {
    final groups = <String, bool>{};
    for (final f in fs) {
      final g = filterGroups[f];
      final ok = matchesFilter(b, f);
      if (g == null) {
        if (!ok) return false;
      } else {
        groups[g] = (groups[g] ?? false) || ok;
      }
    }
    return groups.values.every((v) => v);
  }

  void toggleFilter(String k) {
    if (k == 'all') {
      filters.clear();
    } else if (!filters.remove(k)) {
      filters.add(k);
    }
    page = 0;
    notifyListeners();
  }

  /// How many books a chip would show, together with the filters already on.
  int countWith(String k) {
    final fs = k == 'all' ? <String>{} : {...filters, k};
    return _books.where((b) => matchesAll(b, fs) && (genreFilter.isEmpty || b.genre == genreFilter)).length;
  }

  /// Changes the status of many books at once (e.g. everything currently shown).
  void setStatusAll(List<Book> list, ReadStatus s) {
    for (final b in list) {
      b.status = s;
      if (s == ReadStatus.read) b.end ??= DateTime.now();
      if (s == ReadStatus.tbr || s == ReadStatus.reading) b.end = null;
    }
    _scheduleSave();
    notifyListeners();
  }
  int tab = 0; // 0 home · 1 library · 2 plan · 3 stats
  int page = 0;
  int pageSize = 24; // 0 = all
  int scrollTick = 0; // bumps when the shelf should jump to the book list
  String statsYear = '${DateTime.now().year}'; // or 'all'
  int statsMonth = 0; // 0 = whole year, 1–12 = that month
  String genreFilter = '';
  SortBy sort = SortBy.title;

  Timer? _saveTimer;

  // reading sessions + the running timer (kept even if the app is closed)
  final List<ReadingSession> sessions = [];
  String? activeBookId;
  DateTime? activeStart;
  int activeFrom = 0;
  DateTime? activePausedAt; // set while paused
  int activePausedSecs = 0; // time spent paused so far

  bool get isPaused => activePausedAt != null;

  /// Reading time so far, not counting pauses.
  Duration get activeElapsed {
    if (activeStart == null) return Duration.zero;
    final end = activePausedAt ?? DateTime.now();
    final d = end.difference(activeStart!) - Duration(seconds: activePausedSecs);
    return d.isNegative ? Duration.zero : d;
  }

  void pauseReading() {
    if (activeStart == null || activePausedAt != null) return;
    activePausedAt = DateTime.now();
    _scheduleSave();
    notifyListeners();
  }

  void resumeReading() {
    if (activePausedAt == null) return;
    activePausedSecs += DateTime.now().difference(activePausedAt!).inSeconds;
    activePausedAt = null;
    _scheduleSave();
    notifyListeners();
  }

  // monthly TBR plan: 'yyyy-mm' → book ids
  Map<String, List<String>> tbrPlan = {};
  int tbrPerMonth = 7;

  /// Books that joined a month because you read them, not because they were planned.
  final Set<String> tbrExtras = {};

  /// Undo the 1 January move: books you were already reading that were pulled
  /// out of last month's plan into this one go back to last month.
  void _repairYearChange() {
    final now = tbrThisMonth;
    final list = tbrPlan[now];
    if (list == null) return;
    final d = TbrPlanner.dateOf(now);
    final prev = TbrPlanner.keyOf(DateTime(d.year, d.month - 1));
    final monthStart = DateTime(d.year, d.month);
    for (final id in [...list]) {
      final b = byId(id);
      if (b == null || tbrExtras.contains(id)) continue;
      final startedBefore = b.start == null || b.start!.isBefore(monthStart);
      if (b.status == ReadStatus.reading && startedBefore) {
        list.remove(id);
        tbrPlan.putIfAbsent(prev, () => []).add(id);
      }
    }
    tbrPlan.removeWhere((_, v) => v.isEmpty);
    _scheduleSave();
  }

  /// Puts books you're reading, or finished this month, into this month's plan.
  void syncThisMonth() {
    if (tbrPlan.isEmpty) return;
    final now = tbrThisMonth;
    var changed = false;
    for (final b in _books) {
      final finishedNow = b.status == ReadStatus.read && b.end != null && TbrPlanner.keyOf(b.end!) == now;
      if ((b.status == ReadStatus.reading || finishedNow) && tbrMonthOf(b.id) != now) {
        _autoPlan(b);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  /// Books that can be added to [month]: unread ones, plus (for this or an
  /// earlier month) books being read and books finished in that month.
  List<Book> tbrCandidates(String month, {bool includeWish = false}) {
    final now = tbrThisMonth;
    return _books.where((b) {
      if (b.status == ReadStatus.tbr) return includeWish || !b.isWish;
      if (month.compareTo(now) > 0) return false;
      if (b.status == ReadStatus.reading) return month == now;
      if (b.status == ReadStatus.read) return b.end != null && TbrPlanner.keyOf(b.end!) == month;
      return false;
    }).toList();
  }

  /// Reading (or finishing) a book this month puts it in this month's plan.
  void _autoPlan(Book b) {
    if (tbrPlan.isEmpty) return;
    final now = tbrThisMonth;
    if (b.status == ReadStatus.read && b.end != null && TbrPlanner.keyOf(b.end!) != now) return;
    final at = tbrMonthOf(b.id);
    if (at == now) return;
    // a book planned for an earlier month stays there (that month's record);
    // only unplanned books, or ones planned for later, come to this month
    if (at != null && at.compareTo(now) < 0) return;
    if (at != null) {
      tbrPlan[at]!.remove(b.id);
      tbrPlan.removeWhere((_, v) => v.isEmpty);
    } else {
      tbrExtras.add(b.id);
    }
    tbrPlan.putIfAbsent(now, () => []).add(b.id);
    _scheduleSave();
  }

  List<Book> get books => List.unmodifiable(_books);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_kBooks);
    if (saved != null) _books.addAll(Book.decodeList(saved));
    goal = prefs.getInt(_kGoal) ?? 24;
    showCovers = prefs.getBool(_kCovers) ?? true;
    pageSize = prefs.getInt('page_size_v1') ?? 24;
    final last = prefs.getString(_kGrLast);
    grLastSync = last == null ? null : DateTime.tryParse(last);
    _pageTried.addAll(prefs.getStringList('pages_tried_v1') ?? []);
    tbrPerMonth = prefs.getInt('tbr_per_month_v1') ?? 7;
    _loadSessions(prefs.getString('sessions_v1'));
    activeBookId = prefs.getString('active_book_v1');
    activeStart = DateTime.tryParse(prefs.getString('active_start_v1') ?? '');
    activeFrom = prefs.getInt('active_from_v1') ?? 0;
    activePausedAt = DateTime.tryParse(prefs.getString('active_paused_at_v1') ?? '');
    activePausedSecs = prefs.getInt('active_paused_secs_v1') ?? 0;
    if (activeBookId == null || activeStart == null) {
      activeBookId = null;
      activeStart = null;
    }
    tbrExtras.addAll(prefs.getStringList('tbr_extras_v1') ?? []);
    final tp = prefs.getString('tbr_plan_v1');
    if (tp != null) tbrPlan = _decodePlan(tp);
    if (!(prefs.getBool('tbr_yearfix_v1') ?? false)) {
      _repairYearChange();
      await prefs.setBool('tbr_yearfix_v1', true);
    }
    syncThisMonth();
    loaded = true;
    notifyListeners();
    Future.delayed(const Duration(seconds: 4), () => findMissingPages());
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _saveNow);
  }

  Future<void> _saveNow() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kBooks, Book.encodeList(_books));
    await prefs.setInt(_kGoal, goal);
    await prefs.setBool(_kCovers, showCovers);
    await prefs.setInt('page_size_v1', pageSize);
    await prefs.setInt('tbr_per_month_v1', tbrPerMonth);
    await prefs.setString('sessions_v1', jsonEncode(sessions.map((x) => x.toJson()).toList()));
    if (activeBookId == null) {
      await prefs.remove('active_book_v1');
      await prefs.remove('active_start_v1');
    } else {
      await prefs.setString('active_book_v1', activeBookId!);
      await prefs.setString('active_start_v1', activeStart!.toIso8601String());
      await prefs.setInt('active_from_v1', activeFrom);
      await prefs.setInt('active_paused_secs_v1', activePausedSecs);
      if (activePausedAt == null) {
        await prefs.remove('active_paused_at_v1');
      } else {
        await prefs.setString('active_paused_at_v1', activePausedAt!.toIso8601String());
      }
    }
    await prefs.setString('tbr_plan_v1', jsonEncode(tbrPlan));
    await prefs.setStringList('tbr_extras_v1', tbrExtras.toList());
    if (grLastSync != null) await prefs.setString(_kGrLast, grLastSync!.toIso8601String());
  }

  Book? byId(String id) {
    for (final b in _books) {
      if (b.id == id) return b;
    }
    return null;
  }

  static String normIsbn(String s) => s.replaceAll(RegExp(r'[^0-9Xx]'), '').toUpperCase();

  /// Converts ISBN-10 to ISBN-13 so both forms match each other.
  static String isbn13(String s) {
    final n = normIsbn(s);
    if (n.length != 10) return n;
    final core = '978${n.substring(0, 9)}';
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      sum += int.parse(core[i]) * (i.isEven ? 1 : 3);
    }
    return '$core${(10 - sum % 10) % 10}';
  }

  Book? byIsbn(String isbn) {
    final target = isbn13(isbn);
    if (target.isEmpty) return null;
    for (final b in _books) {
      if (b.isbn.isNotEmpty && isbn13(b.isbn) == target) return b;
    }
    return null;
  }

  void add(Book b) {
    if (b.genre.isEmpty || b.genre == 'Other') {
      final g = GenreFinder.known(b);
      b.genre = g.isNotEmpty ? g : (GenreFinder.fromAuthor(b, _books).isNotEmpty ? GenreFinder.fromAuthor(b, _books) : b.genre);
    }
    _books.add(b);
    _scheduleSave();
    notifyListeners();
  }

  void remove(Book b) {
    _books.removeWhere((x) => x.id == b.id);
    _scheduleSave();
    notifyListeners();
  }

  /// Call after mutating a book's fields.
  void touch(Book b) {
    _scheduleSave();
    notifyListeners();
  }

  void setStatus(Book b, ReadStatus s) {
    b.status = s;
    final now = DateTime.now();
    if (s == ReadStatus.reading) b.start ??= now;
    if (s == ReadStatus.tbr) b.end = null; // not read after all
    if (s == ReadStatus.read) {
      b.end ??= now;
      if (b.pages != null) b.currentPage = b.pages!;
    }
    if (s == ReadStatus.reading || s == ReadStatus.read) _autoPlan(b);
    touch(b);
  }

  void setGoal(int g) {
    goal = g;
    _scheduleSave();
    notifyListeners();
  }

  /// Reads the CSV from Goodreads → My Books → Import and export → Export Library,
  /// and merges it into the shelf. Returns a short summary for the user.
  String importGoodreadsCsv(String text) {
    final rows = parseCsv(text.replaceFirst('﻿', '').trim());
    if (rows.length < 2 || !rows.first.contains('Exclusive Shelf')) {
      return 'That file doesn\'t look like a Goodreads export. Use “Export Library” on goodreads.com.';
    }
    final h = rows.first.map((e) => e.trim()).toList();
    String v(List<String> r, String n) {
      final i = h.indexOf(n);
      if (i < 0 || i >= r.length) return '';
      return r[i].trim().replaceAll(RegExp(r'^="?|"$'), '');
    }

    DateTime? d(String s) {
      final m = RegExp(r'(\d{4})[/-](\d{1,2})[/-](\d{1,2})').firstMatch(s);
      return m == null ? null : DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
    }

    final items = <GrItem>[];
    for (final r in rows.skip(1)) {
      final title = v(r, 'Title');
      if (title.isEmpty) continue;
      final isbn13 = v(r, 'ISBN13');
      items.add(GrItem(
        grId: v(r, 'Book Id'),
        title: title,
        author: v(r, 'Author'),
        isbn: isbn13.isNotEmpty ? isbn13 : v(r, 'ISBN'),
        review: v(r, 'My Review').replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n').replaceAll(RegExp(r'<[^>]+>'), ''),
        imageUrl: '',
        description: '',
        shelf: v(r, 'Exclusive Shelf'),
        binding: v(r, 'Binding'),
        rating: double.tryParse(v(r, 'My Rating')) ?? 0,
        readAt: d(v(r, 'Date Read')),
        addedAt: d(v(r, 'Date Added')),
        pages: int.tryParse(v(r, 'Number of Pages')),
        year: int.tryParse(v(r, 'Original Publication Year')) ?? int.tryParse(v(r, 'Year Published')),
        owned: (int.tryParse(v(r, 'Owned Copies')) ?? 0) > 0 ||
            v(r, 'Bookshelves').toLowerCase().split(RegExp(r',\s*')).any((x) => x.contains('owned') || x == 'own' || x.contains('my-books')),
      ));
    }
    final (added, updated) = _mergeGoodreads(items);
    Future.delayed(const Duration(seconds: 2), findMissingPages);
    grLastSync = DateTime.now();
    syncMessage = 'Goodreads import: ${items.length} books checked, $added new, $updated updated.';
    _scheduleSave();
    notifyListeners();
    return syncMessage;
  }

  (int, int) _mergeGoodreads(List<GrItem> items) {
    var added = 0, updated = 0;
    final byGr = <String, Book>{};
    final byIsbn = <String, Book>{};
    final byKey = <String, Book>{};
    for (final b in _books) {
      if (b.goodreadsId.isNotEmpty) byGr[b.goodreadsId] = b;
      if (b.isbn.isNotEmpty) byIsbn[isbn13(b.isbn)] = b;
      byKey[GoodreadsSync.matchKey(b.title, b.author)] = b;
    }
    for (final g in items) {
      Book? b = (g.grId.isNotEmpty ? byGr[g.grId] : null) ??
          (g.isbn.isNotEmpty ? byIsbn[isbn13(g.isbn)] : null) ??
          byKey[GoodreadsSync.matchKey(g.title, g.author)];
      var isNew = false;
      if (b == null) {
        final t = g.title;
        final cut = t.indexOf(RegExp(r' \(|: '));
        b = Book(
          id: g.grId.isNotEmpty ? 'g${g.grId}' : 'u${DateTime.now().microsecondsSinceEpoch}$added',
          title: cut > 2 ? t.substring(0, cut) : t,
          subtitle: cut > 2 ? t.substring(cut).replaceAll(RegExp(r'^[ :(]+|\)$'), '') : '',
          author: g.author,
          isbn: g.isbn,
          pages: g.pages,
          year: g.year,
          added: g.addedAt,
          own: g.owned ? 'own' : (g.status == ReadStatus.tbr ? 'wish' : 'none'),
        );
        _books.add(b);
        if (g.grId.isNotEmpty) byGr[g.grId] = b;
        isNew = true;
        added++;
      }
      if (g.grId.isNotEmpty) b.goodreadsId = g.grId;
      if (g.owned && b.own != 'own') b.own = 'own';
      final fmt = GrItem.formatOf(g.binding);
      if (fmt.isNotEmpty && (isNew || b.format == 'Paperback')) b.format = fmt;
      if (b.isbn.isEmpty && g.isbn.isNotEmpty) b.isbn = g.isbn;
      if (b.pages == null && g.pages != null) b.pages = g.pages;
      if (b.grSig == g.signature) continue; // unchanged on Goodreads since the last import
      b.status = g.status;
      if (g.rating > 0) b.rating = g.rating;
      if (g.readAt != null) b.end = g.readAt;
      if (g.status == ReadStatus.reading) b.start ??= g.addedAt;
      if (g.status == ReadStatus.read && b.pages != null) b.currentPage = b.pages!;
      if (g.review.trim().isNotEmpty) b.review = g.review.trim();
      b.grSig = g.signature;
      if (!isNew) updated++;
    }
    return (added, updated);
  }

  int get missingPages => _books.where((b) => (b.pages ?? 0) <= 0).length;

  /// Fills in real page counts for books that have none (runs in the background).
  /// [retryAll] also retries books that weren't found before.
  Future<void> findMissingPages({bool retryAll = false}) async {
    if (findingPages) return;
    if (retryAll) _pageTried.clear();
    final todo = _books.where((b) => ((b.pages ?? 0) <= 0 || b.genre.isEmpty) && !_pageTried.contains(b.id)).toList();
    if (todo.isEmpty) {
      pagesMessage = missingPages == 0 ? 'Every book has its page count.' : '$missingPages books could not be found online — add their pages by hand.';
      notifyListeners();
      findMissingGenres();
      return;
    }
    findingPages = true;
    var found = 0, done = 0;
    pagesMessage = 'Looking up page numbers… 0 of ${todo.length}';
    notifyListeners();
    var i = 0;
    Future<void> worker() async {
      while (i < todo.length) {
        final b = todo[i++];
        final (p, cats) = await PageFinder.find(b);
        done++;
        _pageTried.add(b.id);
        if (p != null && (b.pages ?? 0) <= 0) {
          b.pages = p;
          if (b.status == ReadStatus.read) b.currentPage = p;
          found++;
        }
        if ((b.genre.isEmpty || b.genre == 'Other') && cats.isNotEmpty) {
          final g = BookLookup.guessGenre(cats, allowOther: false);
          if (g.isNotEmpty) b.genre = g;
        }
        pagesMessage = 'Looking up page numbers… $done of ${todo.length} ($found found)';
        if (done % 5 == 0) _scheduleSave();
        notifyListeners();
      }
    }

    await Future.wait([worker(), worker(), worker()]);
    findingPages = false;
    pagesMessage = 'Found page numbers for $found of ${todo.length} books.'
        '${missingPages > 0 ? ' $missingPages still missing — you can type them on the book page.' : ''}';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('pages_tried_v1', _pageTried.toList());
    _scheduleSave();
    notifyListeners();
    findMissingGenres();
  }

  // ---------- genres ----------
  bool findingGenres = false;
  String genresMessage = '';
  int get missingGenres => _books.where((b) => b.genre.isEmpty || b.genre == 'Other').length;

  /// Fills in genres for books that have none (or "Other").
  Future<void> findMissingGenres({bool retryAll = false}) async {
    if (findingGenres) return;
    final prefs = await SharedPreferences.getInstance();
    final tried = retryAll ? <String>{} : (prefs.getStringList('genre_tried_v1') ?? []).toSet();
    // quick, offline pass first
    var quick = 0;
    for (final b in _books.where((b) => b.genre.isEmpty || b.genre == 'Other')) {
      final g = await GenreFinder.find(b, _books, useNet: false);
      if (g.isNotEmpty) {
        b.genre = g;
        quick++;
      }
    }
    final todo = _books.where((b) => (b.genre.isEmpty || b.genre == 'Other') && !tried.contains(b.id)).toList();
    if (todo.isEmpty) {
      genresMessage = missingGenres == 0
          ? 'Every book has a genre${quick > 0 ? ' ($quick just filled in)' : ''}.'
          : '$missingGenres books still need a genre — pick one on the book page.';
      _scheduleSave();
      notifyListeners();
      return;
    }
    findingGenres = true;
    var found = quick, done = 0, i = 0;
    genresMessage = 'Looking up genres… 0 of ${todo.length}';
    notifyListeners();
    Future<void> worker() async {
      while (i < todo.length) {
        final b = todo[i++];
        final g = await GenreFinder.find(b, _books);
        done++;
        tried.add(b.id);
        if (g.isNotEmpty) {
          b.genre = g;
          found++;
        }
        genresMessage = 'Looking up genres… $done of ${todo.length}';
        if (done % 5 == 0) _scheduleSave();
        notifyListeners();
      }
    }

    await Future.wait([worker(), worker(), worker()]);
    findingGenres = false;
    genresMessage = 'Filled in $found genres.${missingGenres > 0 ? ' $missingGenres still unknown — pick one on the book page.' : ''}';
    await prefs.setStringList('genre_tried_v1', tried.toList());
    _scheduleSave();
    notifyListeners();
  }

  void setShowCovers(bool v) {
    showCovers = v;
    _scheduleSave();
    notifyListeners();
  }

  void setFilter({String? q, String? status, String? genre, SortBy? sortBy}) {
    if (q != null) query = q;
    if (status != null) {
      filters.clear();
      if (status != 'all') filters.add(status);
    }
    if (genre != null) genreFilter = genre;
    if (sortBy != null) sort = sortBy;
    page = 0;
    notifyListeners();
  }

  List<Book> get filtered {
    final q = query.trim().toLowerCase();
    final list = _books.where((b) {
      final okStatus = matchesAll(b, filters);
      final okGenre = genreFilter.isEmpty || b.genre == genreFilter;
      final okQ = q.isEmpty ||
          [b.title, b.subtitle, b.author, b.genre, b.moods.join(' '), b.isbn, b.review]
              .join(' ')
              .toLowerCase()
              .contains(q);
      return okStatus && okGenre && okQ;
    }).toList();
    int byTitle(Book a, Book b) => a.title.toLowerCase().compareTo(b.title.toLowerCase());
    switch (sort) {
      case SortBy.title:
        list.sort(byTitle);
      case SortBy.author:
        list.sort((a, b) {
          final c = a.author.toLowerCase().compareTo(b.author.toLowerCase());
          return c != 0 ? c : byTitle(a, b);
        });
      case SortBy.rating:
        list.sort((a, b) {
          final c = b.rating.compareTo(a.rating);
          return c != 0 ? c : byTitle(a, b);
        });
      case SortBy.finished:
        list.sort((a, b) => (b.end ?? DateTime(1900)).compareTo(a.end ?? DateTime(1900)));
      case SortBy.shortest:
        list.sort((a, b) => (a.pages ?? 1 << 30).compareTo(b.pages ?? 1 << 30));
      case SortBy.recentlyAdded:
        list.sort((a, b) => b.added.compareTo(a.added));
    }
    return list;
  }

  static bool matchesFilter(Book b, String f) => switch (f) {
        'all' => true,
        'fav' => b.fav,
        'own' => b.isOwned,
        'wish' => b.isWish,
        'ku' => b.isKu,
        'ownunread' => b.isOwned && b.status == ReadStatus.tbr,
        'readyr' => b.status == ReadStatus.read && b.end?.year == DateTime.now().year,
        'reviewed' => b.hasReview,
        'digital' => b.isDigital,
        'physical' => !b.isDigital,
        _ => b.status.key == f,
      };

  static const filterNames = {
    'all': 'All', 'reading': 'Reading', 'tbr': 'Want to read', 'read': 'Read', 'dnf': 'Did not finish',
    'fav': 'Favourites', 'own': 'Owned', 'wish': 'Wishlist', 'ownunread': 'Owned, not read yet',
    'readyr': 'Read this year', 'reviewed': 'Reviewed', 'digital': 'Kindle & e-books', 'physical': 'Physical books',
    'ku': 'Kindle Unlimited',
  };

  int count(String status) => _books.where((b) => matchesFilter(b, status)).length;

  void setTab(int t) {
    tab = t;
    notifyListeners();
  }

  void setStatsYear(String y) {
    statsYear = y;
    statsMonth = 0;
    notifyListeners();
  }

  void setStatsMonth(int m) {
    statsMonth = statsMonth == m ? 0 : m;
    notifyListeners();
  }

  /// Opens Stats on a given year.
  void showYear(String y) {
    statsYear = y;
    statsMonth = 0;
    tab = 3;
    notifyListeners();
  }

  /// Applies a stat-tile shortcut: filters the shelf (tapping the same tile again clears it).
  void goTo(String key) {
    if (key == 'pages' || key == 'year') {
      statsYear = key == 'year' ? '${DateTime.now().year}' : 'all';
      tab = 3;
    } else {
      final same = filters.length == 1 && filters.contains(key) && key != 'readyr';
      filters.clear();
      if (!same) filters.add(key);
      query = '';
      genreFilter = '';
      page = 0;
      tab = 1;
      scrollTick++;
    }
    notifyListeners();
  }

  void clearFilters() {
    filters.clear();
    query = '';
    genreFilter = '';
    page = 0;
    notifyListeners();
  }

  void setPage(int p) {
    page = p;
    scrollTick++;
    notifyListeners();
  }

  void setPageSize(int s) {
    pageSize = s;
    page = 0;
    _scheduleSave();
    notifyListeners();
  }

  void setOwn(Book b, String own) {
    b.own = own;
    touch(b);
  }

  List<Book> get wishlist {
    const order = {'High': 0, 'Medium': 1, 'Low': 2};
    final w = _books.where((b) => b.isWish).toList()
      ..sort((a, b) {
        final c = (order[a.prio] ?? 3).compareTo(order[b.prio] ?? 3);
        return c != 0 ? c : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    return w;
  }

  List<Book> get owned => _books.where((b) => b.isOwned).toList();

  List<Book> get reading => _books.where((b) => b.status == ReadStatus.reading).toList();
  /// Books you've finished: marked Read, or given a finish date (not DNF).
  static bool finished(Book b) => b.status == ReadStatus.read || (b.end != null && b.status != ReadStatus.dnf);
  List<Book> get read => _books.where(finished).toList();
  List<Book> readInYear(int y) => read.where((b) => b.end?.year == y).toList();
  int get pagesRead => read.fold(0, (s, b) => s + (b.pages ?? 0));

  List<String> get genresInUse {
    final s = _books.map((b) => b.genre).where((g) => g.isNotEmpty).toSet().toList()..sort();
    return s;
  }

  // ---------- CSV (matches the web tracker's "Copy my library as CSV") ----------
  static const csvCols = [
    'Title', 'Author', 'Genre', 'Status', 'Rating', 'Started', 'Finished', 'Pages',
    'Format', 'Favourite', 'Moods', 'Review', 'ISBN', 'Owned', 'Price', 'Amazon link',
  ];

  String toCsv() {
    String q(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
    final rows = _books.map((b) => [
          b.title, b.author, b.genre, b.status.label, b.rating == 0 ? '' : b.rating,
          Book.isoDate(b.start), Book.isoDate(b.end), b.pages, b.format, b.fav ? 'Yes' : '',
          b.moods.join('; '), b.review, b.isbn,
          {'own': 'Owned', 'ku': 'Kindle Unlimited', 'wish': 'Wishlist', 'none': 'Not owned'}[b.own] ?? 'Owned', b.price ?? '', b.amazonLink,
        ].map(q).join(','));
    return [csvCols.join(','), ...rows].join('\n');
  }

  static List<List<String>> parseCsv(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var inQ = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (inQ) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQ = false;
          }
        } else {
          cell.write(c);
        }
      } else if (c == '"') {
        inQ = true;
      } else if (c == ',') {
        row.add(cell.toString());
        cell.clear();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(cell.toString());
        cell.clear();
        if (row.any((x) => x.isNotEmpty)) rows.add(row);
        row = <String>[];
      } else {
        cell.write(c);
      }
    }
    row.add(cell.toString());
    if (row.any((x) => x.isNotEmpty)) rows.add(row);
    return rows;
  }

  /// Merges a CSV copied from the web tracker. Matches by ISBN, then by title+author.
  /// Returns (updated, added).
  (int, int) importCsv(String text) {
    final rows = parseCsv(text.trim());
    if (rows.length < 2) return (0, 0);
    final h = rows.first.map((e) => e.trim()).toList();
    int col(String n) => h.indexOf(n);
    String v(List<String> r, String n) {
      final i = col(n);
      return (i >= 0 && i < r.length) ? r[i].trim() : '';
    }

    var updated = 0, added = 0;
    for (final r in rows.skip(1)) {
      final title = v(r, 'Title');
      if (title.isEmpty) continue;
      final author = v(r, 'Author');
      final isbn = v(r, 'ISBN');
      Book? b = isbn.isNotEmpty ? byIsbn(isbn) : null;
      b ??= _books.cast<Book?>().firstWhere(
          (x) => x!.title.toLowerCase() == title.toLowerCase() &&
              x.author.toLowerCase() == author.toLowerCase(),
          orElse: () => null);
      final isNew = b == null;
      b ??= Book(id: 'u${DateTime.now().microsecondsSinceEpoch}', title: title, author: author, isbn: isbn);
      final st = ReadStatus.values.firstWhere((s) => s.label == v(r, 'Status'), orElse: () => b!.status);
      b.status = st;
      if (v(r, 'Genre').isNotEmpty) b.genre = v(r, 'Genre');
      b.rating = double.tryParse(v(r, 'Rating')) ?? b.rating;
      b.start = DateTime.tryParse(v(r, 'Started')) ?? b.start;
      b.end = DateTime.tryParse(v(r, 'Finished')) ?? b.end;
      b.pages = int.tryParse(v(r, 'Pages')) ?? b.pages;
      if (v(r, 'Format').isNotEmpty) b.format = v(r, 'Format');
      b.fav = v(r, 'Favourite') == 'Yes' || b.fav;
      final moods = v(r, 'Moods');
      if (moods.isNotEmpty) b.moods = moods.split(';').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      if (v(r, 'Review').isNotEmpty) b.review = v(r, 'Review');
      final ownTxt = v(r, 'Owned');
      if (ownTxt.isNotEmpty) {
        b.own = ownTxt == 'Wishlist' ? 'wish' : ownTxt == 'Not owned' ? 'none' : ownTxt == 'Kindle Unlimited' ? 'ku' : 'own';
      }
      b.price = int.tryParse(v(r, 'Price')) ?? b.price;
      final link = v(r, 'Amazon link');
      if (link.startsWith('https://www.amazon') && link.contains('/dp/')) b.amz = link;
      if (isNew) {
        _books.add(b);
        added++;
      } else {
        updated++;
      }
    }
    _scheduleSave();
    notifyListeners();
    return (updated, added);
  }


  // ---------- helpers shared by imports ----------
  static List<Map<String, String>> csvMaps(String text) {
    final rows = parseCsv(text.replaceFirst('﻿', '').trim());
    if (rows.isEmpty) return [];
    final h = rows.first.map((e) => e.trim()).toList();
    return rows.skip(1).map((r) => {for (var i = 0; i < h.length; i++) h[i]: i < r.length ? r[i].trim() : ''}).toList();
  }

  /// First non-empty value whose header matches one of [names] (letters/digits only, exact then partial).
  static String pick(Map<String, String> r, List<String> names) {
    String k(String x) => x.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    for (final n in names) {
      for (final e in r.entries) {
        if (k(e.key) == n && e.value.trim().isNotEmpty) return e.value.trim();
      }
    }
    for (final n in names) {
      for (final e in r.entries) {
        if (k(e.key).contains(n) && e.value.trim().isNotEmpty) return e.value.trim();
      }
    }
    return '';
  }

  static String normT(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
      .split(':')
      .first
      .trim()
      .replaceFirst(RegExp(r'^(the|a|an)\s+'), '')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
  static String surname(String a) =>
      a.split(',').first.trim().split(RegExp(r'\s+')).last.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  Book? findBook({String title = '', String author = '', String isbn = ''}) {
    if (isbn.isNotEmpty) {
      final b = byIsbn(isbn);
      if (b != null) return b;
    }
    final k = normT(title);
    if (k.isEmpty) return null;
    final c = _books.where((b) => normT(b.title) == k).toList();
    if (c.isEmpty) return null;
    final s = surname(author);
    for (final b in c) {
      if (s.isNotEmpty && surname(b.author) == s) return b;
    }
    if (c.length == 1 && (s.isEmpty || surname(c.first.author).isEmpty)) return c.first;
    return s.isEmpty ? c.first : null;
  }

  String _newId(String prefix) => '$prefix${DateTime.now().microsecondsSinceEpoch}';

  // ---------- owned-books list (CSV / Excel rows) ----------
  /// Returns a summary and the owned books that were NOT in the file.
  (String, List<Book>) importOwned(List<Map<String, String>> rows, String fileName) {
    rows = rows.where((r) => pick(r, ['title', 'booktitle', 'book', 'name']).isNotEmpty).toList();
    if (rows.isEmpty) return ('No titles found — the file needs a Title column.', []);
    const stMap = {
      'read': 'read', 'finished': 'read', 'done': 'read', 'completed': 'read', 'reading': 'reading',
      'currentlyreading': 'reading', 'current': 'reading', 'dnf': 'dnf', 'didnotfinish': 'dnf', 'abandoned': 'dnf',
      'tbr': 'tbr', 'toread': 'tbr', 'wanttoread': 'tbr', 'unread': 'tbr', 'notread': 'tbr',
    };
    final hit = <String>{};
    var added = 0, updated = 0, already = 0;
    for (final r in rows) {
      final t = pick(r, ['title', 'booktitle', 'book', 'name']);
      final a = pick(r, ['author', 'authors', 'writer', 'by']);
      final i = normIsbn(pick(r, ['isbn13', 'isbn', 'isbn10']));
      final p = int.tryParse(pick(r, ['pages', 'numberofpages', 'pagecount']));
      final g = pick(r, ['genre', 'category']);
      final pub = pick(r, ['publisher']);
      final y = int.tryParse(RegExp(r'\d{4}').stringMatch(pick(r, ['year', 'yearpublished', 'published'])) ?? '');
      final fmt = pick(r, ['format', 'binding', 'type']);
      var stRaw = pick(r, ['status', 'readingstatus', 'exclusiveshelf']).toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
      final readYN = (r.entries.where((e) => e.key.trim().toLowerCase() == 'read').firstOrNull?.value ?? '').trim().toLowerCase();
      if (stRaw.isEmpty && (readYN == 'yes' || readYN == 'y' || readYN == 'true')) stRaw = 'read';
      if (stRaw.isEmpty && (readYN == 'no' || readYN == 'n' || readYN == 'false')) stRaw = 'tbr';
      // "Reading periods" like 22/06/2023 - 13/08/2025 (either side may be ?)
      DateTime? dmy(String x) {
        final m = RegExp(r'(\d{1,2})/(\d{1,2})/(\d{4})').firstMatch(x);
        return m == null ? null : DateTime(int.parse(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
      }
      final periods = pick(r, ['readingperiods', 'readingperiod', 'dates']);
      final halves = periods.split(' - ');
      final start = periods.isEmpty ? null : dmy(halves.first);
      final end = halves.length > 1 ? dmy(halves[1]) : null;
      if (stRaw == 'read' && start != null && end == null) stRaw = 'reading';
      final cats = pick(r, ['categories', 'category', 'genre', 'shelves']);
      final summary = pick(r, ['summary', 'description']);
      final fmtTxt = '$fmt $cats';
      final gOk = kGenres.contains(g) ? g : BookLookup.guessGenre(cats) == 'Other' ? '' : BookLookup.guessGenre(cats);
      final b = findBook(title: t, author: a, isbn: i);
      if (b != null) {
        if (!hit.add(b.id)) continue;
        final wasOwned = b.isOwned;
        var changed = 0;
        if (!b.isOwned) {
          b.own = 'own';
          changed++;
        }
        if (i.isNotEmpty && b.isbn.isEmpty) { b.isbn = i; changed++; }
        if (p != null && b.pages == null) { b.pages = p; changed++; }
        if (gOk.isNotEmpty && b.genre.isEmpty) { b.genre = gOk; changed++; }
        if (pub.isNotEmpty && b.publisher.isEmpty) { b.publisher = pub; changed++; }
        if (y != null && b.year == null) { b.year = y; changed++; }
        if (wasOwned && changed == 0) {
          already++;
        } else {
          updated++;
        }
      } else {
        final nb = Book(
          id: _newId('o'),
          title: t,
          author: a,
          isbn: i,
          pages: p,
          genre: gOk,
          publisher: pub,
          year: y,
          own: 'own',
          status: ReadStatusX.parse(stMap[stRaw] ?? 'tbr'),
          start: start,
          end: end,
          summary: _cleanSummary(summary),
          format: RegExp(r'kindle|ebook', caseSensitive: false).hasMatch(fmtTxt)
              ? 'Kindle'
              : RegExp(r'audio', caseSensitive: false).hasMatch(fmtTxt)
                  ? 'Audiobook'
                  : RegExp(r'hard', caseSensitive: false).hasMatch(fmt)
                      ? 'Hardcover'
                      : 'Paperback',
        );
        _books.add(nb);
        hit.add(nb.id);
        added++;
      }
    }
    final gone = _books.where((b) => b.isOwned && !hit.contains(b.id)).toList();
    _scheduleSave();
    notifyListeners();
    Future.delayed(const Duration(seconds: 2), findMissingPages);
    return ('Owned books from “$fileName”: $added added · $updated marked owned or filled in · $already already up to date.', gone);
  }

  static String _cleanSummary(String s) {
    final t = s.replaceAll('\r', '').trim();
    // drop second-hand seller notes ("Paperback. Very Good. We ship fast…")
    if (t.length < 60 || RegExp(r'brand new|very good\.|like new|softcover|shipping|thriftbooks', caseSensitive: false).hasMatch(t.substring(0, t.length < 160 ? t.length : 160))) {
      return '';
    }
    return t.length > 900 ? '${t.substring(0, 900)}…' : t;
  }

  /// Removes every book (used by “Start over” in Settings).
  void clearLibrary() {
    _books.clear();
    tbrPlan = {};
    page = 0;
    filters.clear();
    _pageTried.clear();
    _scheduleSave();
    notifyListeners();
  }

  /// Imports Kindle highlights & notes from "My Clippings.txt" (Kindle e-reader)
  /// or the Notebook export the Kindle app emails (HTML). Books not on the shelf
  /// are added as Kindle books.
  String importKindleHighlights(String text) {
    final items = <(String, String, String)>[]; // title, author, note line
    String clean(String s) => s
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&amp;', '&')
        .replaceAll('&#39;', "'")
        .replaceAll('&quot;', '"')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.contains('noteText') || text.contains('bookTitle')) {
      final title = clean(RegExp(r'''class=["']bookTitle["'][^>]*>([\s\S]*?)</div>''').firstMatch(text)?.group(1) ?? '');
      final author = clean(RegExp(r'''class=["']authors["'][^>]*>([\s\S]*?)</div>''').firstMatch(text)?.group(1) ?? '');
      final re = RegExp(r'''class=["']noteHeading["'][^>]*>([\s\S]*?)</div>\s*<div[^>]*class=["']noteText["'][^>]*>([\s\S]*?)</(?:div|h3)>''');
      for (final m in re.allMatches(text)) {
        final head = clean(m.group(1)!);
        final body = clean(m.group(2)!);
        if (body.isEmpty) continue;
        final where = RegExp(r'(Page \S+|Location \S+)').allMatches(head).map((x) => x.group(1)).join(' · ');
        final isNote = head.toLowerCase().startsWith('note');
        items.add((title, author, '${isNote ? '📝 ' : ''}$body${where.isNotEmpty ? '  ($where)' : ''}'));
      }
    } else {
      for (final block in text.replaceAll('﻿', '').split('==========')) {
        final lines = block.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
        if (lines.length < 3) continue;
        final head = lines[0];
        final meta = lines[1];
        if (!meta.startsWith('-') || meta.toLowerCase().contains('bookmark')) continue;
        final am = RegExp(r'^(.*)\(([^()]*)\)\s*$').firstMatch(head);
        final title = (am?.group(1) ?? head).trim();
        var author = (am?.group(2) ?? '').trim();
        final parts = author.split(', ');
        if (parts.length == 2 && !parts[1].contains(' ')) author = '${parts[1]} ${parts[0]}';
        final where = RegExp(r'(page \S+|Location \S+)', caseSensitive: false).allMatches(meta).map((x) => x.group(1)).join(' · ');
        final isNote = meta.toLowerCase().contains('your note');
        items.add((title, author, '${isNote ? '📝 ' : ''}${lines.sublist(2).join(' ')}${where.isNotEmpty ? '  ($where)' : ''}'));
      }
    }
    if (items.isEmpty) return 'No Kindle highlights found in that file. Use “My Clippings.txt” or the Notebook export from the Kindle app.';
    var newBooks = 0, added = 0;
    final touched = <String>{};
    for (final (title, author, note) in items) {
      if (title.isEmpty) continue;
      var b = findBook(title: title, author: author);
      if (b == null) {
        final cut = title.indexOf(RegExp(r' \(|: '));
        b = Book(
          id: _newId('k'),
          title: cut > 2 ? title.substring(0, cut).trim() : title,
          subtitle: cut > 2 ? title.substring(cut).replaceAll(RegExp(r'^[ :(]+|\)$'), '').trim() : '',
          author: author,
          format: 'Kindle',
          own: 'own',
          status: ReadStatus.reading,
        );
        _books.add(b);
        newBooks++;
      }
      if (!b.kindleNotes.contains(note)) {
        b.kindleNotes.add(note);
        added++;
      }
      touched.add(b.id);
    }
    _scheduleSave();
    notifyListeners();
    Future.delayed(const Duration(seconds: 2), findMissingPages);
    return 'Kindle: $added new highlights across ${touched.length} books'
        '${newBooks > 0 ? ' · $newBooks Kindle books added to your shelf' : ''}.';
  }

  void markNotOwned(List<Book> list) {
    for (final b in list) {
      b.own = 'none';
    }
    _scheduleSave();
    notifyListeners();
  }

  // ---------- Amazon wishlist CSV ----------
  String importAmazon(List<Map<String, String>> rows) {
    rows = rows.where((r) => pick(r, ['title']).isNotEmpty).toList();
    if (rows.isEmpty) return 'That does not look like the Amazon wishlist file.';
    var added = 0, moved = 0, ownedAlready = 0, skipped = 0;
    for (final r in rows) {
      var full = pick(r, ['title']).replaceFirst(RegExp(r'\s*\((paperback|hardcover|kindle edition)\)\s*$', caseSensitive: false), '');
      final a = pick(r, ['author']);
      final price = double.tryParse(pick(r, ['price']).replaceAll(RegExp(r'[^0-9.]'), ''))?.round();
      final link = pick(r, ['amazonlink', 'link', 'url']);
      final asin = pick(r, ['asin']).toUpperCase();
      final isbnRaw = RegExp(r'^\d{9}[\dX]$').hasMatch(asin) ? asin : pick(r, ['isbn']);
      final i = normIsbn(isbnRaw);
      if (i.isEmpty && a.isEmpty && asin.startsWith('B0')) {
        skipped++;
        continue;
      }
      final ser = RegExp(r'\s*\(([^)]*\d[^)]*)\)\s*$').firstMatch(full)?.group(1);
      if (ser != null) full = full.replaceFirst(RegExp(r'\s*\([^)]*\)\s*$'), '');
      final parts = full.split(RegExp(r':\s+|\s+[–—-]\s+'));
      final t = parts.first.trim().isEmpty ? full : parts.first.trim();
      final sub = [parts.skip(1).join(': ').trim(), ser ?? ''].where((x) => x.isNotEmpty).join(' · ');
      final b = findBook(title: t, author: a, isbn: i);
      if (b != null) {
        if (b.isOwned) {
          ownedAlready++;
          continue;
        }
        b.own = 'wish';
        if (price != null && price > 0) b.price = price;
        if (link.startsWith('https://')) b.amz = link;
        if (i.isNotEmpty && b.isbn.isEmpty) b.isbn = i;
        moved++;
        continue;
      }
      _books.add(Book(
        id: _newId('az'),
        title: t,
        subtitle: sub,
        author: a,
        isbn: i,
        price: (price != null && price > 0) ? price : null,
        amz: link.startsWith('https://') ? link : '',
        own: 'wish',
        format: pick(r, ['title']).toLowerCase().contains('kindle') ? 'Kindle' : 'Paperback',
      ));
      added++;
    }
    _scheduleSave();
    notifyListeners();
    Future.delayed(const Duration(seconds: 2), findMissingPages);
    return 'Amazon wishlist: $added added · $moved moved to your wishlist · $ownedAlready skipped (already owned)'
        '${skipped > 0 ? ' · $skipped non-book items left out' : ''}.';
  }

  // ---------- Kindle library (Amazon "Content & Devices" style list) ----------
  /// A table with ASIN + Origin / Acquired Date / Read Status columns.
  static bool isKindleLibrary(List<Map<String, String>> rows) {
    if (rows.isEmpty) return false;
    String k(String x) => x.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final keys = rows.first.keys.map(k).toList();
    return keys.any((x) => x.contains('asin')) && keys.any((x) => x == 'origin' || x == 'acquireddate' || x == 'readstatus');
  }

  /// Splits "Title: subtitle (Series Name Book 2)" into title, subtitle and
  /// a series line ("Series Name, #2") kept in the subtitle.
  static (String, String) splitKindleTitle(String raw) {
    var t = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    var series = '';
    final m = RegExp(r'\s*\(([^()]*?)\)\s*$').firstMatch(t);
    if (m != null) {
      final inside = m[1]!.trim();
      final sm = RegExp(r'^(.*?)(?:\s+Series)?(?:,)?\s+(?:Book|#|Vol\.?|Volume)\s*(\d+)$', caseSensitive: false).firstMatch(inside);
      series = sm != null ? '${sm[1]!.trim()}, #${sm[2]}' : inside;
      t = t.substring(0, m.start).trim();
    }
    var sub = '';
    final c = t.indexOf(': ');
    if (c > 1) {
      sub = t.substring(c + 2).trim();
      t = t.substring(0, c).trim();
    }
    final parts = [if (series.isNotEmpty) series, if (sub.isNotEmpty) sub];
    return (t, parts.join(' · '));
  }

  static String _tidyAuthors(String a) {
    final seen = <String>{};
    return a
        .replaceAll(RegExp(r'\s+'), ' ')
        .split(',')
        .map((x) => x.trim())
        .where((x) => x.isNotEmpty && x.toLowerCase() != 'multiple writers' && seen.add(x.toLowerCase()))
        .join(', ');
  }

  /// Moods from the tropes Kindle titles list ("enemies to lovers", "dark"…).
  static List<String> _tropeMoods(String s) {
    final l = s.toLowerCase();
    return [
      if (RegExp(r'cozy|cosy|small town').hasMatch(l)) 'cozy',
      if (RegExp(r'dark|bully|stalker|haunting|hunting').hasMatch(l)) 'dark',
      if (RegExp(r'romance|lovers|love').hasMatch(l)) 'romantic',
      if (RegExp(r'slow.?burn').hasMatch(l)) 'slow burn',
      if (RegExp(r'mystery|murder|disappearance').hasMatch(l)) 'mysterious',
      if (RegExp(r'satire|funny|comedy|grumpy').hasMatch(l)) 'funny',
    ];
  }

  String importKindleLibrary(List<Map<String, String>> rows) {
    var added = 0, linked = 0, ku = 0, bought = 0, read = 0;
    for (final r in rows) {
      final asin = pick(r, ['isbnasinamazonid', 'asin', 'isbnasin']).toUpperCase();
      final rawTitle = pick(r, ['title']);
      if (rawTitle.isEmpty) continue;
      final author = _tidyAuthors(pick(r, ['authors', 'author']));
      final link = pick(r, ['link', 'url']);
      final origin = pick(r, ['origin']).toLowerCase();
      final status = pick(r, ['readstatus', 'status']).toUpperCase();
      final type = pick(r, ['type']).toLowerCase();
      final dm = RegExp(r'(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})').firstMatch(pick(r, ['acquireddate', 'date']));
      final acquired = dm == null ? null : DateTime(int.parse(dm[3]!), int.parse(dm[2]!), int.parse(dm[1]!));
      final (title, subtitle) = splitKindleTitle(rawTitle);
      final isKu = RegExp(r'unlimited|prime|lending|^ku$').hasMatch(origin);
      if (isKu) {
        ku++;
      } else {
        bought++;
      }

      Book? b;
      for (final x in _books) {
        if (asin.isNotEmpty && x.kindleAsin == asin) {
          b = x;
          break;
        }
      }
      b ??= findBook(title: title, author: author);
      if (b != null) {
        // already on the shelf (maybe as a paperback): just link the Kindle copy
        if (b.asin.isEmpty && asin.startsWith('B')) b.asin = asin;
        if (b.amz.isEmpty && link.startsWith('https://')) b.amz = link;
        if (status == 'READ' && b.status == ReadStatus.tbr) {
          b.status = ReadStatus.read;
          read++;
        }
        if (b.own == 'wish' || b.own == 'none') b.own = isKu ? 'ku' : 'own';
        linked++;
        continue;
      }
      final nb = Book(
        id: _newId('kl'),
        title: title,
        subtitle: subtitle,
        author: author,
        format: type.contains('audio') ? 'Audiobook' : 'Kindle',
        own: isKu ? 'ku' : 'own',
        asin: asin.startsWith('B') ? asin : '',
        isbn: asin.startsWith('B') ? '' : asin,
        amz: link.startsWith('https://') ? link : (asin.isNotEmpty ? 'https://www.amazon.in/dp/$asin' : ''),
        status: status == 'READ' ? ReadStatus.read : ReadStatus.tbr,
        added: acquired,
      );
      nb.moods = _tropeMoods(rawTitle);
      var g = GenreFinder.known(nb);
      if (g.isEmpty) g = BookLookup.guessGenre('$subtitle $rawTitle', allowOther: false);
      if (g.isEmpty) g = GenreFinder.fromAuthor(nb, _books);
      nb.genre = g;
      if (asin.startsWith('B')) nb.coverUrl = 'https://m.media-amazon.com/images/P/$asin.01._SCLZZZZZZZ_.jpg';
      if (nb.status == ReadStatus.read) read++;
      _books.add(nb);
      added++;
    }
    _scheduleSave();
    notifyListeners();
    Future.delayed(const Duration(seconds: 2), () => findMissingPages());
    return 'Kindle library: $added added, $linked already here (Kindle copy linked) · '
        '$ku Kindle Unlimited, $bought bought · $read marked read.';
  }

  /// Rows from pasted text: tab-separated (copied from a sheet) or CSV.
  static List<Map<String, String>> tableMaps(String text) {
    final t = text.replaceFirst('﻿', '').trim();
    final first = t.split('\n').first;
    if (!first.contains('\t')) return csvMaps(t);
    final lines = t.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
    final h = lines.first.split('\t').map((e) => e.trim()).toList();
    return lines.skip(1).map((l) {
      final v = l.split('\t');
      return {for (var i = 0; i < h.length; i++) h[i]: i < v.length ? v[i].trim() : ''};
    }).toList();
  }

  // ---------- backup ----------
  String backupJson() => const JsonEncoder.withIndent(' ').convert({
        'app': 'kosha-library-android',
        'v': 1,
        'saved': DateTime.now().toIso8601String(),
        'goal': goal,
        'tbr': tbrPlan,
        'sessions': sessions.map((x) => x.toJson()).toList(),
        'tbrPerMonth': tbrPerMonth,
        'tbrExtras': tbrExtras.toList(),
        'books': _books.map((b) => b.toJson()).toList(),
      });

  String restoreBackup(String text) {
    Map<String, dynamic> d;
    try {
      d = Map<String, dynamic>.from(jsonDecode(text) as Map);
    } catch (_) {
      return 'That is not a backup file.';
    }
    if (d['app'] != 'kosha-library-android' || d['books'] is! List) return 'That is not a Kosha’s Library app backup.';
    final list = (d['books'] as List).map((e) => Book.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    final byId = {for (final b in _books) b.id: b};
    for (final b in list) {
      final i = _books.indexWhere((x) => x.id == b.id);
      if (i >= 0) {
        _books[i] = b;
      } else if (!byId.containsKey(b.id)) {
        _books.add(b);
      }
    }
    if (d['goal'] is int) goal = d['goal'] as int;
    if (d['tbr'] is Map) tbrPlan = _decodePlan(jsonEncode(d['tbr']));
    if (d['sessions'] is List) _loadSessions(jsonEncode(d['sessions']));
    if (d['tbrPerMonth'] is int) tbrPerMonth = d['tbrPerMonth'] as int;
    if (d['tbrExtras'] is List) tbrExtras.addAll([for (final x in d['tbrExtras'] as List) '$x']);
    _scheduleSave();
    notifyListeners();
    return 'Restored ${list.length} books from the backup.';
  }

  // ---------- suggestions ----------
  int pickSeed = 0;
  void morePicks() {
    pickSeed++;
    notifyListeners();
  }

  /// Top 3 genres you read (falling back to what's on your shelf), each with up to 4 books you don't have.
  List<(String, int, List<(String, String)>)> picks(Map<String, List<String>> pool) {
    final c = <String, int>{}, rs = <String, double>{};
    for (final b in read) {
      if (b.genre.isNotEmpty && pool.containsKey(b.genre)) {
        c[b.genre] = (c[b.genre] ?? 0) + 1;
        rs[b.genre] = (rs[b.genre] ?? 0) + b.rating;
      }
    }
    var g = c.keys.toList()
      ..sort((a, b) {
        final x = c[b]!.compareTo(c[a]!);
        return x != 0 ? x : rs[b]!.compareTo(rs[a]!);
      });
    if (g.length < 3) {
      final o = <String, int>{};
      for (final b in _books) {
        if (b.genre.isNotEmpty && pool.containsKey(b.genre) && !g.contains(b.genre)) o[b.genre] = (o[b.genre] ?? 0) + 1;
      }
      g = [...g, ...(o.keys.toList()..sort((a, b) => o[b]!.compareTo(o[a]!)))];
    }
    final have = _books.map((b) => normT(b.title)).toSet();
    return g.take(3).map((genre) {
      final list = pool[genre]!
          .map((s) {
            final parts = s.split('|');
            return (parts[0], parts.length > 1 ? parts[1] : '');
          })
          .where((x) => !have.contains(normT(x.$1)))
          .toList();
      final seeded = [...list]..sort((x, y) => (x.$1.hashCode ^ pickSeed * 7919).compareTo(y.$1.hashCode ^ pickSeed * 7919));
      final chosen = seeded.length <= 4 ? seeded : List.generate(4, (k) => seeded[(pickSeed * 4 + k) % seeded.length]);
      return (genre, c[genre] ?? 0, chosen);
    }).toList();
  }

  Book addToWishlist(String title, String author, String genre) {
    final existing = findBook(title: title, author: author);
    if (existing != null) return existing;
    final b = Book(id: _newId('sg'), title: title, author: author, genre: genre, own: 'wish');
    add(b);
    return b;
  }

  // ---------- reading sessions ----------
  void _loadSessions(String? raw) {
    if (raw == null) return;
    try {
      sessions
        ..clear()
        ..addAll((jsonDecode(raw) as List).map((e) => ReadingSession.fromJson(e as Map)).whereType<ReadingSession>());
    } catch (_) {}
  }

  ReadingStats get readingStats => ReadingStats(sessions, {for (final b in _books) b.id: b});
  List<ReadingSession> sessionsFor(String bookId) => sessions.where((x) => x.bookId == bookId).toList();
  Book? get activeBook => activeBookId == null ? null : byId(activeBookId!);

  /// Starts the reading timer for [b] (stops nothing else: one book at a time).
  void startReading(Book b) {
    activeBookId = b.id;
    activeStart = DateTime.now();
    activeFrom = b.currentPage;
    activePausedAt = null;
    activePausedSecs = 0;
    if (b.status == ReadStatus.tbr) {
      b.status = ReadStatus.reading;
      b.start ??= DateTime.now();
    }
    _autoPlan(b);
    _scheduleSave();
    notifyListeners();
  }

  /// Stops the timer at page [toPage]. Returns the saved session.
  ReadingSession? stopReading(int toPage) {
    final b = activeBook;
    final st = activeStart;
    final elapsed = activeElapsed;
    activeBookId = null;
    activeStart = null;
    activePausedAt = null;
    activePausedSecs = 0;
    if (b == null || st == null) {
      _scheduleSave();
      notifyListeners();
      return null;
    }
    final mins = elapsed.inSeconds / 60;
    final x = ReadingSession(
      id: _newId('s'),
      bookId: b.id,
      at: DateTime.now(),
      minutes: mins,
      fromPage: activeFrom,
      toPage: math.max(toPage, activeFrom),
    );
    sessions.add(x);
    if (toPage > b.currentPage) b.currentPage = b.pages == null ? toPage : math.min(toPage, b.pages!);
    _scheduleSave();
    notifyListeners();
    return x;
  }

  void cancelReading() {
    activeBookId = null;
    activeStart = null;
    activePausedAt = null;
    activePausedSecs = 0;
    _scheduleSave();
    notifyListeners();
  }

  /// A quick page update ("I'm on page 120"), optionally with minutes read.
  void logPages(Book b, int toPage, {double? minutes}) {
    final from = b.currentPage;
    if (toPage <= from && minutes == null) {
      b.currentPage = toPage;
      touch(b);
      return;
    }
    sessions.add(ReadingSession(
      id: _newId('s'),
      bookId: b.id,
      at: DateTime.now(),
      minutes: minutes,
      fromPage: from,
      toPage: math.max(toPage, from),
    ));
    b.currentPage = b.pages == null ? toPage : math.min(toPage, b.pages!);
    if (b.status == ReadStatus.tbr) {
      b.status = ReadStatus.reading;
      b.start ??= DateTime.now();
    }
    _autoPlan(b);
    _scheduleSave();
    notifyListeners();
  }

  void deleteSession(String id) {
    sessions.removeWhere((x) => x.id == id);
    _scheduleSave();
    notifyListeners();
  }

  // ---------- monthly TBR ----------
  static Map<String, List<String>> _decodePlan(String s) {
    try {
      final m = jsonDecode(s) as Map;
      return {for (final e in m.entries) '${e.key}': [for (final x in e.value as List) '$x']};
    } catch (_) {
      return {};
    }
  }

  String get tbrThisMonth => TbrPlanner.keyOf(DateTime.now());

  /// Unread books that can go in a plan (wishlist books only if asked).
  List<Book> tbrPool({bool includeWish = false}) =>
      _books.where((b) => b.status == ReadStatus.tbr && (includeWish || !b.isWish)).toList();

  /// Plan months in order, with books that were deleted dropped.
  List<(String, List<Book>)> get tbrMonths {
    final keys = tbrPlan.keys.toList()..sort();
    final out = <(String, List<Book>)>[];
    for (final k in keys) {
      final list = [for (final id in tbrPlan[k]!) byId(id)].whereType<Book>().toList();
      if (list.isNotEmpty) out.add((k, list));
    }
    return out;
  }

  String? tbrMonthOf(String id) {
    for (final e in tbrPlan.entries) {
      if (e.value.contains(id)) return e.key;
    }
    return null;
  }

  void makeTbrPlan(List<Book> pool, {int? perMonth}) {
    if (perMonth != null) tbrPerMonth = perMonth;
    tbrPlan = TbrPlanner.plan(pool, perMonth: tbrPerMonth);
    tbrExtras.clear();
    syncThisMonth();
    _scheduleSave();
    notifyListeners();
  }

  void moveTbr(String id, String toKey) {
    for (final l in tbrPlan.values) {
      l.remove(id);
    }
    tbrPlan.putIfAbsent(toKey, () => []).add(id);
    tbrPlan.removeWhere((_, v) => v.isEmpty);
    _scheduleSave();
    notifyListeners();
  }

  /// Puts [newId] where [oldId] was; [oldId] goes to the month [newId] came
  /// from, or out of the plan if [newId] wasn't planned.
  void swapTbr(String oldId, String newId) {
    final at = tbrMonthOf(oldId);
    if (at == null) return;
    final from = tbrMonthOf(newId);
    final list = tbrPlan[at]!;
    final i = list.indexOf(oldId);
    if (from != null) {
      final fl = tbrPlan[from]!;
      final j = fl.indexOf(newId);
      fl[j] = oldId;
      list[i] = newId;
    } else {
      list[i] = newId;
    }
    _scheduleSave();
    notifyListeners();
  }

  void removeFromTbr(String id) {
    for (final l in tbrPlan.values) {
      l.remove(id);
    }
    tbrPlan.removeWhere((_, v) => v.isEmpty);
    _scheduleSave();
    notifyListeners();
  }

  /// Moves books not yet read from past months into this month.
  int rollOverTbr() {
    final now = tbrThisMonth;
    var n = 0;
    for (final k in tbrPlan.keys.where((k) => k.compareTo(now) < 0).toList()) {
      for (final id in [...tbrPlan[k]!]) {
        final b = byId(id);
        if (b == null || b.status == ReadStatus.read || b.status == ReadStatus.dnf) continue;
        tbrPlan[k]!.remove(id);
        tbrPlan.putIfAbsent(now, () => []).add(id);
        n++;
      }
    }
    if (n > 0) {
      _scheduleSave();
      notifyListeners();
    }
    return n;
  }

  int get tbrUnfinishedPast {
    final now = tbrThisMonth;
    var n = 0;
    for (final e in tbrPlan.entries.where((e) => e.key.compareTo(now) < 0)) {
      for (final id in e.value) {
        final b = byId(id);
        if (b != null && (b.status == ReadStatus.tbr || b.status == ReadStatus.reading)) n++;
      }
    }
    return n;
  }

  /// Marks [b] read with the date you really finished it.
  void finishOn(Book b, DateTime when) {
    b.end = DateTime(when.year, when.month, when.day, 12);
    b.start ??= b.end;
    setStatus(b, ReadStatus.read);
  }

  /// Books from earlier months' plans that aren't marked read yet.
  List<(String, Book)> get tbrUnfinishedPastBooks {
    final now = tbrThisMonth;
    final out = <(String, Book)>[];
    for (final e in tbrPlan.entries.where((e) => e.key.compareTo(now) < 0)) {
      for (final id in e.value) {
        final b = byId(id);
        if (b != null && (b.status == ReadStatus.tbr || b.status == ReadStatus.reading)) out.add((e.key, b));
      }
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return out;
  }

  void clearTbrPlan() {
    tbrPlan = {};
    _scheduleSave();
    notifyListeners();
  }

  /// Turns a pasted list of titles (one per line, "Title - Author" also works)
  /// into the books for a plan. Titles not on the shelf are added as owned,
  /// unread books. Books already read are left out.
  (List<Book>, int, int) booksFromTitleList(String text) {
    final out = <Book>[];
    var matched = 0, added = 0;
    final seen = <String>{};
    for (var line in const LineSplitter().convert(text)) {
      line = line.replaceFirst(RegExp(r'^\s*(\d+[.)]|[-•*])\s+'), '').trim();
      if (line.isEmpty) continue;
      var title = line, author = '';
      final m = RegExp(r'^(.+?)\s+(?:-|–|—|by)\s+(.+)$').firstMatch(line);
      if (m != null && findBook(title: line) == null) {
        title = m[1]!.trim();
        author = m[2]!.trim();
      }
      var b = findBook(title: title, author: author) ?? _looseFind(title);
      if (b == null) {
        b = Book(id: _newId('t$added-'), title: title, author: author, own: 'own');
        _books.add(b);
        added++;
      } else {
        matched++;
      }
      if (b.status == ReadStatus.read || !seen.add(b.id)) continue;
      out.add(b);
    }
    if (added > 0) {
      _scheduleSave();
      notifyListeners();
      Future.delayed(const Duration(seconds: 2), () => findMissingPages());
    }
    return (out, matched, added);
  }

  Book? _looseFind(String title) {
    final k = normT(title);
    if (k.length < 4) return null;
    for (final b in _books) {
      final t = normT(b.title);
      if (t.startsWith(k) || k.startsWith(t) && t.length >= 6) return b;
    }
    return null;
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _saveNow();
    super.dispose();
  }
}
