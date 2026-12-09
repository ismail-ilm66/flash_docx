// Update 2, U2-01: the PDF engine on a device or emulator (the Kotlin side
// can't run in `flutter test`). Run:
//   flutter run -d emulator-5554 -t tool/pdf_selftest/main.dart
// and read "[selftest]" lines; the last is PASS or FAIL.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

final _fails = <String>[];

void _log(String s) => debugPrint('[selftest] $s');

void _check(bool ok, String what) {
  _log('${ok ? 'ok  ' : 'FAIL'} $what');
  if (!ok) _fails.add(what);
}

Future<PdfError?> _errorOf(Future<Object?> f) async {
  try {
    await f;
    return null;
  } on PdfException catch (e) {
    return e.error;
  }
}

Future<String> _make(String dir, String name, List<(String, bool)> pages) async {
  final doc = pw.Document();
  for (final (text, landscape) in pages) {
    doc.addPage(
      pw.Page(
        pageFormat: landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.letter,
        build: (_) => pw.Center(child: pw.Text(text, style: const pw.TextStyle(fontSize: 28))),
      ),
    );
  }
  final path = p.join(dir, '$name.pdf');
  await File(path).writeAsBytes(await doc.save());
  return path;
}

Future<String> _png(String dir) async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawLine(const Offset(10, 50), const Offset(190, 30), Paint()
    ..color = const Color(0xFF1030A0)
    ..strokeWidth = 6);
  final img = await rec.endRecording().toImage(200, 80);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  final path = p.join(dir, 'sign.png');
  await File(path).writeAsBytes(bytes!.buffer.asUint8List());
  return path;
}

Future<void> _run() async {
  final e = PdfEngine();
  final dir = Directory(p.join((await getTemporaryDirectory()).path, 'selftest'));
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);
  String out(String n) => p.join(dir.path, n);

  final a = await _make(dir.path, 'a', [('Alpha page 1', false), ('Alpha page 2', false), ('Alpha page 3', false)]);
  final b = await _make(dir.path, 'b', [('Beta portrait', false), ('Beta landscape', true)]);
  final aBytes = File(a).readAsBytesSync();

  final ia = await e.info(a);
  _check(ia.pages == 3 && !ia.locked, 'info: 3 pages, not locked');

  final merged = await e.merge([(path: a, password: null), (path: b, password: null)], out: out('merged.pdf'), inPages: 5).result;
  _check(merged == 5 && (await e.info(out('merged.pdf'))).pages == 5, 'merge: 5 pages');

  await e.split(a, groups: [[0, 1], [2]], outs: [out('s1.pdf'), out('s2.pdf')]).result;
  _check((await e.info(out('s1.pdf'))).pages == 2 && (await e.info(out('s2.pdf'))).pages == 1, 'split: 2 + 1 pages');
  final s2Text = await e.text(out('s2.pdf')).result;
  _check(s2Text.single.contains('Alpha page 3'), 'split: page 3 keeps its text (inherited resources)');

  final pagesN = await e.pages(a, ops: [(page: 2, turns: 1), (page: 0, turns: 0), (page: 0, turns: 2)], out: out('pages.pdf')).result;
  final pagesText = await e.text(out('pages.pdf')).result;
  _check(pagesN == 3 && pagesText[0].contains('3') && pagesText[1].contains('1') && pagesText[2].contains('1'), 'pages: order 3,1,1');

  final sized = await e.pageSize(b, size: 'a4', out: out('a4.pdf')).result;
  final r0 = await e.render(out('a4.pdf'), 0, width: 300, out: out('a4_0.jpg'));
  final r1 = await e.render(out('a4.pdf'), 1, width: 300, out: out('a4_1.jpg'));
  await e.closeRenderer(out('a4.pdf'));
  _check(sized == 2 && r0.height > r0.width && r1.width > r1.height, 'page size A4: portrait stays portrait, landscape stays landscape');
  final a4Text = await e.text(out('a4.pdf')).result;
  _check(a4Text[1].contains('Beta landscape'), 'page size: text stays text');
  _check((await e.pageSize(b, size: 'fit', out: out('fit.pdf')).result) == 2, 'page size: fit each page');

  await e.lock(a, newPassword: 'abcd', out: out('locked.pdf')).result;
  _check((await e.info(out('locked.pdf'))).locked, 'lock: needs a password');
  _check(await _errorOf(e.info(out('locked.pdf'), password: 'nope')) == PdfError.password, 'lock: wrong password is "password"');
  _check((await e.info(out('locked.pdf'), password: 'abcd')).pages == 3, 'lock: right password opens');

  await e.unlock(out('locked.pdf'), password: 'abcd', out: out('unlocked.pdf')).result;
  _check(!(await e.info(out('unlocked.pdf'))).locked, 'unlock: opens without a password');
  _check(await _errorOf(e.unlock(a, password: 'x', out: out('nope.pdf')).result) == PdfError.notLocked, 'unlock: not locked → notLocked');
  _check(await _errorOf(e.unlock(out('locked.pdf'), password: 'bad', out: out('nope2.pdf')).result) == PdfError.password, 'unlock: wrong password');
  _check(!File(out('nope2.pdf')).existsSync(), 'unlock: no half file after an error');

  final mergedLocked = await e.merge([(path: out('locked.pdf'), password: 'abcd'), (path: b, password: null)], out: out('ml.pdf')).result;
  _check(mergedLocked == 5 && !(await e.info(out('ml.pdf'))).locked, 'merge: locked input merges, output has no password');

  await e.decrypt(out('locked.pdf'), password: 'abcd', out: out('dec.pdf'));
  final rd = await e.render(out('dec.pdf'), 0, width: 400, out: out('dec.jpg'));
  await e.closeRenderer(out('dec.pdf'));
  _check(rd.width == 400 && File(out('dec.jpg')).lengthSync() > 1000, 'decrypt + render');

  final text = await e.text(a).result;
  _check(text.length == 3 && text[1].contains('Alpha page 2'), 'text: per page');

  final png = await _png(dir.path);
  final stamped = await e.stamp(a, stamps: [PdfStamp(page: 0, png: png, left: 0.5, top: 0.8, width: 0.4, height: 0.1, rotation: 8)], out: out('signed.pdf')).result;
  final signedText = await e.text(out('signed.pdf')).result;
  _check(stamped == 3 && signedText[0].contains('Alpha page 1'), 'sign: stamped, text still text');
  await e.render(out('signed.pdf'), 0, width: 600, out: out('signed.jpg'));
  await e.closeRenderer(out('signed.pdf'));

  final many = [for (var i = 0; i < 40; i++) (path: a, password: null as String?)];
  final job = e.merge(many, out: out('cancel.pdf'));
  await job.cancel();
  _check(await _errorOf(job.result) == PdfError.cancelled, 'cancel: stops');
  _check(!File(out('cancel.pdf')).existsSync() && !File(out('cancel.pdf.part')).existsSync(), 'cancel: no half file');

  File(out('notes.txt')).writeAsStringSync('hello');
  _check(await _errorOf(e.info(out('notes.txt'))) == PdfError.notPdf, 'not a PDF');
  File(out('broken.pdf')).writeAsBytesSync(aBytes.sublist(0, aBytes.length ~/ 3));
  final broken = await _errorOf(e.info(out('broken.pdf')));
  _log('broken file → $broken (pages if opened anyway)');

  _check(File(a).readAsBytesSync().length == aBytes.length, 'inputs never change');
  _log('files in ${dir.path}');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('PDF self-test')))));
  try {
    await _run();
  } catch (e, s) {
    _fails.add('crash: $e');
    _log('$e\n$s');
  }
  _log(_fails.isEmpty ? 'PASS' : 'FAIL (${_fails.length}): ${_fails.join('; ')}');
}
