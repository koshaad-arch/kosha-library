// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

const ua = {'User-Agent': 'Mozilla/5.0 (Linux; Android 16; SM-S901E) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36', 'Accept-Language': 'en-IN,en;q=0.9'};

Future<(int, String, String)> page(String u) async {
  try {
    final r = await http.get(Uri.parse(u), headers: ua).timeout(const Duration(seconds: 25));
    return (r.statusCode, r.body, r.request?.url.toString() ?? '');
  } catch (e) {
    return (-1, '$e', '');
  }
}

String meta(String html, String prop) =>
    RegExp('<meta[^>]+(?:property|name)=["\\\']$prop["\\\'][^>]+content=["\\\']([^"\\\']*)', caseSensitive: false).firstMatch(html)?.group(1) ?? '';

Future<void> main() async {
  final isbns = ['9798246949092', '9781635350418', '9788196525651', '9780552169592', '9789395624268', '9781464230837', '9780008539047', '9781471172397', '9780099134015', '9781781257654', '9789388369152', '9788184000665'];
  var gr = 0, gb = 0;
  for (final i in isbns) {
    final g = await page('https://www.goodreads.com/book/isbn/$i');
    final ld = RegExp(r'<script type="application/ld\+json">([\s\S]*?)</script>').firstMatch(g.$2)?.group(1) ?? '';
    String t = meta(g.$2, 'og:title'), a = '', pages = '';
    try {
      final m = jsonDecode(ld) as Map;
      t = (m['name'] ?? t).toString();
      a = ((m['author'] as List?) ?? []).map((x) => x['name']).join(', ');
      pages = '${m['numberOfPages'] ?? ''}';
    } catch (_) {}
    if (g.$1 == 200 && t.isNotEmpty && !t.toLowerCase().contains('search')) gr++;
    final b = await page('https://books.google.com/books?vid=ISBN$i&hl=en');
    final bt = meta(b.$2, 'og:title');
    if (b.$1 == 200 && bt.isNotEmpty) gb++;
    print('ISBN $i\n   GR ${g.$1} "$t" by $a p=$pages img=${meta(g.$2, 'og:image').isNotEmpty} final=${g.$3.length > 70 ? g.$3.substring(0, 70) : g.$3}\n   GB ${b.$1} "$bt" desc=${meta(b.$2, 'og:description').length} img=${meta(b.$2, 'og:image').isNotEmpty}');
  }
  print('TALLY goodreads=$gr/${isbns.length} googlebooks-web=$gb/${isbns.length}');
}
