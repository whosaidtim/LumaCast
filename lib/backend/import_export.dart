// Abos importieren/exportieren als JSON und OPML.
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:xml/xml.dart';
import 'models.dart';
import 'store.dart';
String _xmlEscape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String subsToJson(List<Podcast> subs) =>
    const JsonEncoder.withIndent('  ').convert({
      'app': 'LumaCast',
      'format': 'podcast-subscriptions',
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'subscriptions': subs.map((e) => e.toJson()).toList(),
    });

List<Podcast> subsFromJson(String content) {
  final j = jsonDecode(content);
  final List list = j is Map && j['subscriptions'] is List
      ? j['subscriptions']
      : (j is List ? j : []);
  return list
      .map((e) {
        final m = Map<String, dynamic>.from(e);
        return Podcast(
          m['title'] ?? '',
          m['artist'] ?? '',
          m['feedUrl'] ?? m['url'] ?? '',
          m['image'] ?? '',
          m['genre'] ?? '',
        );
      })
      .where((x) => x.feedUrl.isNotEmpty)
      .toList();
}

String subsToOpml(List<Podcast> subs) {
  final b = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8"?>\n<opml version="2.0">\n  <head><title>LumaCast Abos</title></head>\n  <body>\n',
  );
  for (final s in subs) {
    b.writeln(
      '    <outline type="rss" text="${_xmlEscape(s.title)}" title="${_xmlEscape(s.title)}" xmlUrl="${_xmlEscape(s.feedUrl)}" htmlUrl=""/>',
    );
  }
  b.write('  </body>\n</opml>\n');
  return b.toString();
}

List<Podcast> subsFromOpml(String content) {
  final doc = XmlDocument.parse(content);
  return doc
      .findAllElements('outline')
      .where((o) => (o.getAttribute('xmlUrl') ?? '').isNotEmpty)
      .map(
        (o) => Podcast(
          o.getAttribute('title') ?? o.getAttribute('text') ?? '',
          '',
          o.getAttribute('xmlUrl')!,
          '',
          'OPML-Import',
        ),
      )
      .toList();
}

Future<void> exportSubs(BuildContext c, Store store, String format) async {
  final isJson = format == 'json';
  final content = isJson ? subsToJson(store.subs) : subsToOpml(store.subs);
  final uri = await FilePicker.saveFile(
    dialogTitle: isJson
        ? 'Abos als JSON exportieren'
        : 'Abos als OPML exportieren',
    fileName: isJson ? 'podcast_abos.json' : 'abos.opml',
    bytes: utf8.encode(content),
    mimeType: isJson ? 'application/json' : 'text/x-opml',
  );
  if (uri == null) return;
  if (c.mounted)
    ScaffoldMessenger.of(c).showSnackBar(
      SnackBar(content: Text('${store.subs.length} Abos exportiert')),
    );
}

Future<void> importSubs(BuildContext c, Store store, String format) async {
  final isJson = format == 'json';
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: isJson ? ['json'] : ['opml', 'xml'],
    dialogTitle: isJson
        ? 'Abos aus JSON importieren'
        : 'Abos aus OPML importieren',
  );
  final file = picked.isEmpty ? null : picked.single;
  if (file == null) return;
  final content = utf8.decode(await file.readAsBytes());
  if (content.isEmpty) return;
  final incoming = isJson ? subsFromJson(content) : subsFromOpml(content);
  final before = store.subs.length;
  await store.mergeSubs(incoming);
  if (c.mounted)
    ScaffoldMessenger.of(c).showSnackBar(
      SnackBar(
        content: Text(
          '${store.subs.length - before} neue Abos importiert (${incoming.length} in der Datei)',
        ),
      ),
    );
}

