// ignore_for_file: avoid_print
import 'package:http/http.dart' as http;

const ua = {'User-Agent': 'Mozilla/5.0 (Linux; Android 16; SM-S901E) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36', 'Accept-Language': 'en-IN,en;q=0.9'};

Future<void> main() async {
  for (final i in ['9789388369152', '9780099134015']) {
    final r = await http.get(Uri.parse('https://books.google.com/books?vid=ISBN$i&hl=en'), headers: ua);
    final h = r.body;
    print('=== $i ${r.statusCode} len=${h.length} url=${r.request?.url}');
    for (final m in RegExp(r'<meta[^>]+>').allMatches(h).take(25)) print('META ${m.group(0)}');
    for (final k in ['inauthor', 'pages', 'Publisher', 'ISBN', 'bookinfo', 'Length', 'synopsis']) {
      final at = h.indexOf(k);
      if (at >= 0) print('CTX $k: ${h.substring((at - 220).clamp(0, h.length), (at + 220).clamp(0, h.length)).replaceAll(RegExp(r'\s+'), ' ')}');
    }
  }
}
