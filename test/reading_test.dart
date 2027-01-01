// Reading speed, streak and estimates from sessions; timer and page updates.
import 'package:flutter_test/flutter_test.dart';
import 'package:kosha_library/models/book.dart';
import 'package:kosha_library/services/library_store.dart';
import 'package:kosha_library/services/reading_log.dart';
import 'package:kosha_library/services/tbr_planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('speed, streak, estimates', () {
    final now = DateTime(2026, 12, 2, 21);
    final a = Book(id: 'a', title: 'Thriller', author: 'X', genre: 'Thriller & Mystery', pages: 400, currentPage: 100);
    final b = Book(id: 'b', title: 'Habits', author: 'Y', genre: 'Self-help', pages: 300);
    ReadingSession s(String id, String book, int daysAgo, double? m, int f, int t) =>
        ReadingSession(id: id, bookId: book, at: now.subtract(Duration(days: daysAgo)), minutes: m, fromPage: f, toPage: t);
    final st = ReadingStats([
      s('1', 'a', 0, 60, 60, 100), // 40 pages in an hour
      s('2', 'a', 1, 30, 40, 60), // 20 in 30 min
      s('3', 'b', 2, 30, 0, 10), // 10 in 30 min (self-help slower)
      s('4', 'a', 2, null, 20, 40), // untimed page update
      s('5', 'a', 9, null, 0, 20),
    ], {'a': a, 'b': b}, now: now);
    // ignore: avoid_print
    print('READ pph ${st.pagesPerHour} wpm ${st.wordsPerMinute} ppd ${st.pagesPerDay} mpd ${st.minutesPerDay} '
        'streak ${st.streak} genres ${st.byGenre} speedFor(a) ${st.speedFor(a)} hoursLeft(a) ${st.hoursFor(a, 300)} '
        'finish ${st.finishDate(a)}');
    expect(st.pagesPerHour, closeTo(70 / 2, 0.01)); // 70 pages in 2 h
    expect(st.streak, 3);
    expect(st.speedFor(a), closeTo(40, 0.01)); // its own 90 timed minutes: 60 pages
    expect(st.byGenre['Thriller & Mystery'], closeTo(40, 0.01));
    expect(st.byGenre['Self-help'], closeTo(20, 0.01));
    expect(st.pagesPerDay, closeTo(110 / 10, 0.01)); // first session 9 days ago → 10 days
    expect(st.lastDays(14).length, 14);
    expect(ReadingStats.hours(1.5), '1 h 30 min');

    // finish predictor for "Thriller": 300 pages left
    final p = st.predict(a)!;
    // ignore: avoid_print
    print('PREDICT hours ${p.hours} (${p.hoursLow}–${p.hoursHigh}) pph ${p.pagesPerHour} usual ${p.usualDate} '
        'min ${p.usualMinutes} perWeek ${p.daysPerWeek} sessions ${p.sessionsLeft} conf ${p.confidence} '
        'at30 ${p.dateAt(30)} at60 ${p.dateAt(60)}');
    expect(p.pagesLeft, 300);
    expect(p.hours, greaterThan(6.5)); // own 40 pph blended with overall 35
    expect(p.hours, lessThan(9));
    expect(p.hoursLow! < p.hours! && p.hours! < p.hoursHigh!, true);
    expect(p.dateAt(60)!.isBefore(p.dateAt(30)!), true);
    expect(p.usualDate!.isAfter(now), true);
    expect(st.predict(Book(id: 'z', title: 'No pages', author: 'Q')), null);
  });

  test('timer and page updates', () async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore()..loaded = true;
    final b = Book(id: 'x', title: 'Book', author: 'Z', pages: 200);
    store.add(b);
    store.startReading(b);
    expect(store.activeBook?.id, 'x');
    expect(b.status, ReadStatus.reading);
    store.activeStart = DateTime.now().subtract(const Duration(minutes: 40));
    store.pauseReading();
    expect(store.isPaused, true);
    store.activePausedAt = DateTime.now().subtract(const Duration(minutes: 10)); // paused for 10 min
    store.resumeReading();
    expect(store.isPaused, false);
    expect(store.activeElapsed.inSeconds / 60, closeTo(30, 0.1));
    final x = store.stopReading(25);
    expect(x!.pages, 25);
    expect(x.minutes, closeTo(30, 0.1));
    expect(store.activeBook, null);
    expect(b.currentPage, 25);
    store.logPages(b, 60, minutes: 45);
    expect(store.sessions.length, 2);
    expect(store.readingStats.pagesPerHour, closeTo(60 / 1.25, 0.01));
    store.logPages(b, 500); // past the end → capped
    expect(b.currentPage, 200);
    // reading outside the plan adds the book to this month
    final planned = Book(id: 'p', title: 'Planned', author: 'P', pages: 100);
    final later = Book(id: 'l', title: 'Later', author: 'L', pages: 100);
    final extra = Book(id: 'e', title: 'Extra', author: 'E', pages: 100);
    final old = Book(id: 'o', title: 'Old read', author: 'O', pages: 100, end: DateTime(2024, 3, 1));
    for (final x in [planned, later, extra, old]) {
      store.add(x);
    }
    final now = store.tbrThisMonth;
    final next = TbrPlanner.nextKey(now);
    store.tbrPlan = {now: ['p'], next: ['l']};
    store.startReading(extra);
    store.cancelReading();
    expect(store.tbrPlan[now], contains('e'));
    expect(store.tbrExtras, contains('e'));
    store.setStatus(later, ReadStatus.reading);
    expect(store.tbrMonthOf('l'), now);
    expect(store.tbrExtras.contains('l'), false);
    store.setStatus(old, ReadStatus.read); // finished long ago: plan unchanged
    expect(store.tbrMonthOf('o'), null);
    // a book planned for an earlier month stays there when you pick it up again
    final prevKey = TbrPlanner.keyOf(DateTime(DateTime.now().year, DateTime.now().month - 1));
    final lastMonth = Book(id: 'lm', title: 'Last month pick', author: 'L', pages: 100);
    store.add(lastMonth);
    store.tbrPlan[prevKey] = ['lm'];
    store.setStatus(lastMonth, ReadStatus.reading);
    expect(store.tbrMonthOf('lm'), prevKey);
    expect(store.tbrUnfinishedPastBooks.any((x) => x.$2.id == 'lm'), true);
    final prevEnd = DateTime(DateTime.now().year, DateTime.now().month, 0);
    store.finishOn(lastMonth, prevEnd);
    expect(lastMonth.status, ReadStatus.read);
    expect(lastMonth.end!.day, prevEnd.day);
    expect(store.tbrMonthOf('lm'), prevKey); // stays in last month's plan
    expect(store.tbrUnfinishedPastBooks.any((x) => x.$2.id == 'lm'), false);

    // books finished this month before the plan existed are picked up
    final done = Book(id: 'd', title: 'Done already', author: 'D', pages: 100, status: ReadStatus.read, end: DateTime.now());
    store.add(done);
    expect(store.tbrMonthOf('d'), null);
    store.syncThisMonth();
    expect(store.tbrMonthOf('d'), now);
    expect(store.tbrCandidates(now).any((x) => x.id == 'o'), false); // finished in 2024
    // ignore: avoid_print
    print('READ store ok ${store.readingStats.pagesPerHour} plan ${store.tbrPlan}');
    await Future.delayed(const Duration(seconds: 1));
  });
}
