// Renders every share template (post + story) to build/previews/*.png so the
// designs can be looked at. Fonts come from tool/get_fonts.sh.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kosha_library/models/book.dart';
import 'package:kosha_library/screens/book_reel_screen.dart';
import 'package:kosha_library/screens/reel_screen.dart';
import 'package:kosha_library/screens/tbr_share_screen.dart';

Future<void> _font(String file, List<String> families) async {
  final f = File('tool/fonts/$file');
  if (!f.existsSync()) return;
  final bytes = f.readAsBytesSync();
  for (final fam in families) {
    final l = FontLoader(fam)..addFont(Future.value(ByteData.view(bytes.buffer)));
    await l.load();
  }
}

List<String> _names(String fam, {bool italic = false}) => [
      for (final w in ['regular', '100', '200', '300', '400', '500', '600', '700', '800', '900'])
        italic ? '${fam}_${w == 'regular' ? 'italic' : '${w}italic'}' : '${fam}_$w',
      if (!italic) fam,
    ];

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('render share templates', (t) async {
    await _font('Caveat.ttf', _names('Caveat'));
    await _font('PlayfairDisplay.ttf', _names('PlayfairDisplay'));
    await _font('PlayfairDisplay-Italic.ttf', _names('PlayfairDisplay', italic: true));
    await _font('DMSerifDisplay.ttf', _names('DMSerifDisplay'));
    await _font('DMSerifDisplay-Italic.ttf', _names('DMSerifDisplay', italic: true));
    await _font('Inter.ttf', _names('Inter'));
    await _font('Fraunces.ttf', [..._names('Fraunces'), ..._names('Fraunces', italic: true)]);
    await _font('Inter.ttf', ['Roboto']);
    await _font('NotoEmoji.ttf', ['NotoEmoji']);
    await _font('Montserrat.ttf', _names('Montserrat'));

    final all = (jsonDecode(File('tool/sample_books.json').readAsStringSync()) as List)
        .map((e) => Book.fromJson(Map<String, dynamic>.from(e as Map)))
        .where((b) => b.status == ReadStatus.tbr)
        .toList();
    final books = all.take(8).toList();
    books[1].status = ReadStatus.read;
    books[3].status = ReadStatus.read;

    t.view.physicalSize = const Size(900, 1500);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Directory('build/previews').createSync(recursive: true);

    // a few frames of the per-book reel
    final rb = Book(
      id: 'r1',
      title: 'Crave Me',
      subtitle: 'Aspen Ridge, #2 · A Small Town, Enemies to Lovers, Workplace Romance',
      author: 'Jenn Plummer',
      genre: 'Romance',
      pages: 380,
      currentPage: 142,
      rating: 4.5,
      status: ReadStatus.reading,
      quote: 'He looked at me like I was the only warm thing in a cold town, and I hated how much I liked it.',
    )..moods = ['cozy', 'romantic', 'slow burn'];
    final sc = bookReelScenes(rb, BookReelText.tropes(rb).length);
    // ignore: avoid_print
    print('BOOKREEL scenes ${sc.map((x) => '${x.$1}@${x.$2.toStringAsFixed(1)}').join(' ')} tropes ${BookReelText.tropes(rb)}');
    for (final x in sc) {
      final ft = (x.$3 + x.$4) / 2;
      final key = GlobalKey();
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: BookReelFrame(t: ft, book: rb, hook: BookReelText.hook(rb), tropes: BookReelText.tropes(rb), hoursLeft: 4.2, real: false),
            ),
          ),
        ),
      ));
      await t.pump(const Duration(milliseconds: 100));
      await t.runAsync(() async {
        final box = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await box.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('build/previews/bookreel-${x.$1}.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    // a few frames of the reel
    for (final ft in [0.3, 1.0, 2.0, 2.45, 3.0, 2.2 + 1.5 * 8 + 0.6, 2.2 + 1.5 * 8 + 2.0]) {
      final key = GlobalKey();
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: ReelFrame(t: ft, books: books, month: 'December', year: 2026, look: reelLooks[0], real: false),
            ),
          ),
        ),
      ));
      await t.pump(const Duration(milliseconds: 100));
      await t.runAsync(() async {
        final box = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await box.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('build/previews/reel-${ft.toStringAsFixed(2)}.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
      // ignore: avoid_print
      print('PREVIEW reel $ft ok');
    }
    // ignore: avoid_print
    print('REEL frames for 8 books: ${ReelTiming.frames(8).length} drawn, ${ReelTiming.frames(8).fold<int>(0, (s, f) => s + f.$2)} video frames');

    for (final tpl in Template.values) {
      for (final story in [false, true]) {
        final key = GlobalKey();
        await t.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Roboto', fontFamilyFallback: const ['NotoEmoji']),
          home: Material(
            child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(key: key, child: tbrTemplate(tpl, books, '2026-12', story: story, ticks: story)),
          ),
          ),
        ));
        await t.pump(const Duration(milliseconds: 100));
        final name = '${tpl.name}-${story ? 'story' : 'post'}';
        await t.runAsync(() async {
          final box = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final img = await box.toImage(pixelRatio: 2);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File('build/previews/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
        });
        // ignore: avoid_print
        print('PREVIEW $name ok');
      }
    }
  });
}
