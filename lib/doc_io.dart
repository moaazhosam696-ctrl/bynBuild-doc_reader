import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:xml/xml.dart';

enum Kind { text, docx, pptx, xlsx, pdf, image }

Kind kindOf(String path) {
  final e = path.split('.').last.toLowerCase();
  switch (e) {
    case 'docx':
      return Kind.docx;
    case 'pptx':
      return Kind.pptx;
    case 'xlsx':
      return Kind.xlsx;
    case 'pdf':
      return Kind.pdf;
    case 'png':
    case 'jpg':
    case 'jpeg':
    case 'gif':
    case 'webp':
    case 'bmp':
      return Kind.image;
    default:
      return Kind.text;
  }
}

bool isRtl(String s) {
  for (final r in s.runes) {
    if ((r >= 0x590 && r <= 0x8FF) || (r >= 0xFB1D && r <= 0xFDFF) || (r >= 0xFE70 && r <= 0xFEFF)) return true;
    if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A)) return false;
  }
  return false;
}

String pdfPlainText(Uint8List b) {
  final d = PdfDocument(inputBytes: b);
  try {
    return PdfTextExtractor(d).extractText();
  } finally {
    d.dispose();
  }
}

/// DOCX / PPTX paragraphs: read and edit text while keeping the original formatting.
class OoxmlDoc {
  final Archive archive;
  final String pre;
  final Map<String, XmlDocument> parts = {};
  final List<XmlElement> paras = [];
  OoxmlDoc._(this.archive, this.pre);

  factory OoxmlDoc.load(Uint8List bytes, {required bool slides}) {
    final a = ZipDecoder().decodeBytes(bytes);
    final d = OoxmlDoc._(a, slides ? 'a' : 'w');
    final re = slides ? RegExp(r'^ppt/slides/slide(\d+)\.xml$') : RegExp(r'^word/document\.xml$');
    final names = a.files.where((f) => f.isFile && re.hasMatch(f.name)).map((f) => f.name).toList();
    int num(String n) {
      final m = re.firstMatch(n)!;
      return m.groupCount > 0 ? int.parse(m.group(1)!) : 0;
    }

    names.sort((x, y) => num(x).compareTo(num(y)));
    for (final n in names) {
      final xml = XmlDocument.parse(utf8.decode(a.findFile(n)!.content as List<int>));
      d.parts[n] = xml;
      d.paras.addAll(xml.descendantElements.where((e) => e.name.local == 'p' && e.name.prefix == d.pre));
    }
    return d;
  }

  List<XmlElement> _ts(XmlElement p) =>
      p.descendantElements.where((e) => e.name.local == 't' && e.name.prefix == pre).toList();

  List<String> texts() => paras.map((p) => _ts(p).map((t) => t.innerText).join()).toList();

  void apply(List<String> v) {
    for (var i = 0; i < paras.length && i < v.length; i++) {
      final p = paras[i];
      final ts = _ts(p);
      final old = ts.map((t) => t.innerText).join();
      if (old == v[i]) continue;
      if (ts.isEmpty) {
        if (v[i].isEmpty) continue;
        final run = XmlElement(XmlName.qualified('$pre:r'), [], [
          XmlElement(XmlName.qualified('$pre:t'), [XmlAttribute(XmlName.qualified('xml:space'), 'preserve')], [XmlText(v[i])])
        ]);
        final end = p.children.whereType<XmlElement>().where((e) => e.name.local == 'endParaRPr').firstOrNull;
        if (end != null) {
          p.children.insert(p.children.indexOf(end), run);
        } else {
          p.children.add(run);
        }
      } else {
        ts.first.children
          ..clear()
          ..add(XmlText(v[i]));
        ts.first.setAttribute('xml:space', 'preserve');
        for (final t in ts.skip(1)) {
          t.children.clear();
        }
      }
    }
  }

  Uint8List encode() {
    final out = Archive();
    for (final f in archive.files) {
      final x = parts[f.name];
      if (x != null) {
        final b = utf8.encode(x.toXmlString());
        out.addFile(ArchiveFile(f.name, b.length, b));
      } else {
        out.addFile(f);
      }
    }
    return Uint8List.fromList(ZipEncoder().encode(out)!);
  }
}
