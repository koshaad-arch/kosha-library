import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/file_channel.dart';
import '../services/library_store.dart';
import '../theme.dart';

void openKindleExport(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => const KindleExportScreen()));

/// Column names used for the Kindle library list (same as the import).
const kKindleCols = ['ISBN / ASIN (Amazon ID)', 'Link', 'Acquired Date', 'Read Status', 'Type', 'Origin', 'Title', 'Author(s)'];

String kindleCsv(List<Map<String, String>> rows) {
  String q(String v) => '"${v.replaceAll('"', '""')}"';
  return [
    kKindleCols.map(q).join(','),
    for (final r in rows) kKindleCols.map((c) => q(r[c] ?? '')).join(','),
  ].join('\n');
}

/// Signs in to Amazon in the app and reads the whole Kindle library from
/// Content Library (Books): ASIN, title, authors, date, read status, origin.
class KindleExportScreen extends StatefulWidget {
  const KindleExportScreen({super.key});
  @override
  State<KindleExportScreen> createState() => _KindleExportScreenState();
}

class _KindleExportScreenState extends State<KindleExportScreen> {
  static const _site = 'https://www.amazon.in';
  static const _list = '$_site/hz/mycd/digital-console/contentlist/booksAll/dateDsc/';
  late final WebViewController _web;
  String status = 'Sign in to Amazon below. When you see your books, tap “Read my Kindle library”.';
  bool busy = false;
  String url = '';

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent('Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36')
      ..addJavaScriptChannel('Kosha', onMessageReceived: (m) => _onMsg(m.message))
      ..setNavigationDelegate(NavigationDelegate(onPageFinished: (u) => setState(() => url = u)))
      ..loadRequest(Uri.parse(_list));
  }

  bool get _onList => url.contains('/digital-console/contentlist');

  Future<void> _read() async {
    if (!_onList) {
      await _web.loadRequest(Uri.parse(_list));
      setState(() => status = 'Opening your Content Library… sign in if Amazon asks, then tap the button again.');
      return;
    }
    setState(() {
      busy = true;
      status = 'Reading your Kindle library…';
    });
    await _web.runJavaScript(_js);
  }

  void _onMsg(String raw) {
    Map<String, dynamic> m;
    try {
      m = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    if (m['progress'] != null) {
      setState(() => status = 'Reading your Kindle library… ${m['progress']} books so far');
      return;
    }
    if (m['error'] != null) {
      setState(() {
        busy = false;
        status = 'Could not read the list: ${m['error']}. Make sure you are signed in and can see your books.';
      });
      return;
    }
    final items = (m['items'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    setState(() => busy = false);
    _done(items.map(_row).where((r) => r['Title']!.isNotEmpty && r['Origin'] != 'sample').toList());
  }

  static const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

  static String _date(dynamic v) {
    DateTime? d;
    if (v is num && v > 100000000) d = DateTime.fromMillisecondsSinceEpoch(v.toInt());
    final s = '$v'.toLowerCase();
    if (d == null && RegExp(r'^\d{11,}$').hasMatch(s)) d = DateTime.fromMillisecondsSinceEpoch(int.parse(s));
    if (d == null) {
      final y = RegExp(r'(19|20)\d\d').firstMatch(s)?.group(0);
      final mo = _months.indexWhere((x) => s.contains(x));
      final day = RegExp(r'\b(\d{1,2})\b').firstMatch(s.replaceAll(y ?? '####', ''))?.group(1);
      if (y != null && mo >= 0 && day != null) d = DateTime(int.parse(y), mo + 1, int.parse(day));
    }
    if (d == null) {
      final m = RegExp(r'(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})').firstMatch(s);
      if (m != null) d = DateTime(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    }
    if (d == null) return '';
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(d.day)}-${two(d.month)}-${d.year}';
  }

  static Map<String, String> _row(Map<String, dynamic> x) {
    final asin = '${x['asin'] ?? ''}'.trim().toUpperCase();
    final origin = '${x['origin'] ?? ''}'.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]}_${m[2]}').toLowerCase();
    return {
      'ISBN / ASIN (Amazon ID)': asin,
      'Link': asin.isEmpty ? '' : '$_site/dp/$asin',
      'Acquired Date': _date(x['date']),
      'Read Status': '${x['read'] ?? ''}'.toUpperCase() == 'READ' ? 'READ' : 'UNKNOWN',
      'Type': '${x['type'] ?? 'ebook'}'.toLowerCase(),
      'Origin': origin.isEmpty ? 'purchase' : origin,
      'Title': '${x['title'] ?? ''}'.trim(),
      'Author(s)': '${x['authors'] ?? ''}'.replaceAll(':', ', ').trim(),
    };
  }

  Future<void> _done(List<Map<String, String>> rows) async {
    if (rows.isEmpty) {
      setState(() => status = 'No books found. Open Content Library → Books, make sure the list shows, then try again.');
      return;
    }
    final ku = rows.where((r) => r['Origin']!.contains('unlimited')).length;
    final read = rows.where((r) => r['Read Status'] == 'READ').length;
    // if Amazon says (nearly) everything is read, it's probably wrong: start unticked
    var useRead = read < rows.length * 0.8;
    setState(() => status = 'Found ${rows.length} Kindle books · $ku Kindle Unlimited · $read read.');
    final what = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${rows.length} Kindle books found'),
        content: StatefulBuilder(
          builder: (c, set) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$ku from Kindle Unlimited, ${rows.length - ku} bought.\n\nAdd them to your library, save them as a CSV file, or both?'),
            if (read > 0)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: useRead,
                onChanged: (v) => set(() => useRead = v ?? false),
                title: Text('Mark the $read Amazon says I’ve read as Read'),
                subtitle: Text(read == rows.length ? 'Amazon says every book is read — that’s usually not right.' : 'Untick to keep them all as Want to read.'),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 'csv'), child: const Text('Save CSV')),
          TextButton(onPressed: () => Navigator.pop(c, 'both'), child: const Text('Both')),
          FilledButton(onPressed: () => Navigator.pop(c, 'import'), child: const Text('Add to library')),
        ],
      ),
    );
    if (what == null || !mounted) return;
    final store = context.read<LibraryStore>();
    final notes = <String>[];
    if (!useRead) {
      for (final r in rows) {
        r['Read Status'] = 'UNKNOWN';
      }
    }
    if (what != 'csv') notes.add(store.importKindleLibrary(rows));
    if (what != 'import') {
      final ok = await FileChannel.save('kindle-library.csv', kindleCsv(rows), mime: 'text/csv');
      notes.add(ok ? 'Saved kindle-library.csv.' : 'CSV not saved.');
    }
    if (mounted) setState(() => status = notes.join('\n'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kindle library'),
        actions: [
          IconButton(tooltip: 'Reload', onPressed: () => _web.reload(), icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Column(children: [
        Expanded(child: WebViewWidget(controller: _web)),
        SafeArea(
          top: false,
          child: Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(status, style: const TextStyle(fontSize: 13)),
              if (busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: busy ? null : _read,
                icon: const Icon(Icons.download),
                label: Text(_onList ? 'Read my Kindle library' : 'Open my Content Library'),
              ),
              const SizedBox(height: 4),
              const Text('Your Amazon sign-in stays in this app’s browser; nothing is sent anywhere else.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppColors.mute, fontSize: 11)),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Runs inside Amazon's Content Library page. First asks the page's own data
/// service for all books (100 at a time); if that isn't available, reads the
/// list on screen page by page.
const _js = r'''
(async () => {
  const post = o => Kosha.postMessage(JSON.stringify(o));
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  try {
    let items = [];
    // a "Read" badge: a bare label saying just "Read", not a button, link or menu item
    const isRead = row => [...row.querySelectorAll('span,div,p')].some(e =>
      e.children.length === 0 && /^read$/i.test((e.textContent || '').trim()) &&
      !e.closest('button,a,[role="button"],[role="menu"],[role="menuitem"],[class*="ropdown"],[class*="ction"],[class*="enu"]'));
    const token = window.csrfToken ||
      (document.querySelector('input[name="csrfToken"]') || {}).value ||
      (document.documentElement.innerHTML.match(/csrfToken["']?\s*[:=]\s*["']([^"']+)["']/) || [])[1];
    if (token) {
      let start = 0;
      for (let guard = 0; guard < 300; guard++) {
        const param = {OwnershipData: {sortOrder: 'DESCENDING', sortIndex: 'DATE', startIndex: start, batchSize: 100,
          contentType: 'Ebook', itemStatus: ['Active'], isExtendedMYK: false,
          originType: ['Purchase', 'PublicLibraryLending', 'PersonalLending', 'KindleUnlimited', 'ComicsUnlimited',
            'AmazonEnglish', 'CollectionsPrime', 'Prime', 'Pottermore', 'FreeTrial', 'Sample']}};
        let j = null;
        try {
          const r = await fetch('/hz/mycd/digital-console/ajax', {method: 'POST', credentials: 'include',
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: 'data=' + encodeURIComponent(JSON.stringify({param})) + '&csrfToken=' + encodeURIComponent(token)});
          if (r.ok) j = await r.json();
        } catch (e) {}
        const d = j && (j.OwnershipData || j.GetContentOwnershipData);
        const list = (d && d.items) || [];
        if (!list.length) break;
        for (const x of list) {
          items.push({asin: x.asin, title: x.title,
            authors: Array.isArray(x.authors) ? x.authors.join(', ') : (x.authors || ''),
            date: x.acquiredTime || x.acquiredDate || '', read: String(x.readStatus || '').toUpperCase() === 'READ' ? 'READ' : 'UNKNOWN',
            origin: x.originType || '', type: x.contentType || 'ebook'});
        }
        post({progress: items.length});
        start += list.length;
        if (d.hasMoreItems === false || (d.numberOfItems && start >= d.numberOfItems)) break;
        await sleep(250);
      }
    }
    if (!items.length) {
      const seen = new Set();
      for (let page = 0; page < 300; page++) {
        for (let k = 0; k < 20 && !document.querySelector('[id^="content-title-"]'); k++) await sleep(500);
        const titles = [...document.querySelectorAll('[id^="content-title-"]')];
        for (const el of titles) {
          const asin = el.id.replace('content-title-', '');
          if (seen.has(asin)) continue;
          seen.add(asin);
          let row = el;
          for (let u = 0; u < 8 && row.parentElement; u++) {
            row = row.parentElement;
            if (row.querySelector('[id^="content-acquired-date-"]') && row.querySelectorAll('[id^="content-title-"]').length === 1) break;
          }
          const text = row.innerText || '';
          const au = document.getElementById('content-author-' + asin);
          const dt = document.getElementById('content-acquired-date-' + asin);
          items.push({asin, title: el.innerText.trim(), authors: au ? au.innerText.trim() : '',
            date: dt ? dt.innerText.replace(/^.*?(on|:)\s*/i, '').trim() : '',
            read: isRead(row) ? 'READ' : 'UNKNOWN',
            origin: /Kindle Unlimited|Borrowed|Prime Reading/i.test(text) ? 'kindle_unlimited' : (/sample/i.test(text) ? 'sample' : 'purchase'),
            type: 'ebook'});
        }
        post({progress: items.length});
        const active = document.querySelector('a.page-item.active');
        const next = active && active.nextElementSibling && active.nextElementSibling.matches('a.page-item')
          ? active.nextElementSibling : null;
        if (!next) break;
        const first = titles.length ? titles[0].id : '';
        next.click();
        for (let k = 0; k < 30; k++) {
          await sleep(400);
          const f = document.querySelector('[id^="content-title-"]');
          if (f && f.id !== first) break;
        }
        await sleep(600);
      }
    }
    post({done: true, items});
  } catch (e) {
    post({error: String(e)});
  }
})();
''';
