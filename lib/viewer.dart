import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart' as ex;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import 'doc_io.dart';
import 'offline.dart';
import 'strings.dart';
import 'widgets.dart';

class DocScreen extends StatefulWidget {
  final String path;
  final String name;
  const DocScreen({super.key, required this.path, required this.name});
  @override
  State<DocScreen> createState() => _DocScreenState();
}

class _DocScreenState extends State<DocScreen> {
  late final Kind kind = kindOf(widget.path);
  bool loading = true, editing = false, dirty = false, pdfText = false;
  String? error;
  Uint8List? bytes;
  List<String> blocks = [];
  OoxmlDoc? ox;
  ex.Excel? excel;
  String? sheet;
  List<TextEditingController> ctrls = [];
  final textCtrl = TextEditingController();
  double fs = 18;
  String pdfSel = '';
  bool pdfExtracted = false;

  String s(String k) => S.t(context, k);
  bool get _blockEdit => kind == Kind.docx || kind == Kind.pptx;
  bool get _canEdit => _blockEdit || kind == Kind.text || (kind == Kind.pdf && pdfText);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final b = await File(widget.path).readAsBytes();
      bytes = b;
      switch (kind) {
        case Kind.docx:
        case Kind.pptx:
          ox = OoxmlDoc.load(b, slides: kind == Kind.pptx);
          blocks = ox!.texts();
        case Kind.xlsx:
          excel = ex.Excel.decodeBytes(b);
          if (excel!.tables.isNotEmpty) sheet = excel!.tables.keys.first;
        case Kind.text:
          blocks = const LineSplitter().convert(utf8.decode(b, allowMalformed: true));
        case Kind.pdf:
        case Kind.image:
          break;
      }
    } catch (e) {
      error = e.toString();
    }
    if (blocks.isNotEmpty) OfflineTr.learnFrom(blocks.join(' '));
    if (mounted) setState(() => loading = false);
  }

  void _togglePdfText() {
    if (!pdfText && !pdfExtracted) {
      try {
        blocks = const LineSplitter().convert(pdfPlainText(bytes!));
        pdfExtracted = true;
        OfflineTr.learnFrom(blocks.join(' '));
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${s('openFail')}: $e')));
        return;
      }
    }
    if (pdfText && editing) _toggleEdit();
    setState(() {
      pdfText = !pdfText;
      pdfSel = '';
    });
  }

  void _toggleEdit() {
    if (!editing) {
      if (_blockEdit) {
        ctrls = blocks.map((b) => TextEditingController(text: b)).toList();
      } else {
        textCtrl.text = blocks.join('\n');
      }
      setState(() => editing = true);
    } else {
      if (_blockEdit) {
        blocks = ctrls.map((c) => c.text).toList();
        ctrls = [];
      } else {
        blocks = textCtrl.text.split('\n');
      }
      setState(() => editing = false);
    }
  }

  Uint8List? _encode() {
    switch (kind) {
      case Kind.docx:
      case Kind.pptx:
        ox!.apply(blocks);
        return ox!.encode();
      case Kind.xlsx:
        final b = excel!.encode();
        return b == null ? null : Uint8List.fromList(b);
      case Kind.text:
        return Uint8List.fromList(utf8.encode(blocks.join('\n')));
      case Kind.pdf:
        return pdfText ? Uint8List.fromList(utf8.encode(blocks.join('\n'))) : bytes;
      case Kind.image:
        return bytes;
    }
  }

  void _msg(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _save() async {
    if (editing) _toggleEdit();
    try {
      final d = _encode();
      if (d == null) return;
      await File(widget.path).writeAsBytes(d);
      if (!mounted) return;
      setState(() => dirty = false);
      _msg(s('saved'));
    } catch (e) {
      if (mounted) _msg('$e');
    }
  }

  Future<void> _export() async {
    if (editing) _toggleEdit();
    try {
      final d = _encode();
      if (d == null) return;
      var n = widget.name;
      if (kind == Kind.pdf && pdfText) n = '${n.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')}.txt';
      final r = await FilePicker.platform.saveFile(fileName: n, bytes: d);
      if (r != null && mounted) _msg(s('exported'));
    } catch (e) {
      if (mounted) _msg('$e');
    }
  }

  Future<void> _editCell(int r, int k, String cur) async {
    final c = TextEditingController(text: cur);
    final v = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(s('cellEdit')),
        content: TextField(controller: c, autofocus: true, maxLines: null),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(s('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, c.text), child: Text(s('ok'))),
        ],
      ),
    );
    if (v == null || v == cur) return;
    final t = excel!.tables[sheet]!;
    final i = int.tryParse(v);
    final d = double.tryParse(v);
    final ex.CellValue val = i != null
        ? ex.IntCellValue(i)
        : d != null
            ? ex.DoubleCellValue(d)
            : ex.TextCellValue(v);
    t.updateCell(ex.CellIndex.indexByColumnRow(columnIndex: k, rowIndex: r), val);
    setState(() => dirty = true);
  }

  Widget _hint() => Container(
        width: double.infinity,
        color: Theme.of(context).colorScheme.secondaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(s('hint'), style: Theme.of(context).textTheme.bodySmall),
      );

  Widget _blocksView() {
    if (blocks.isEmpty) return Center(child: Text(s('noText')));
    return Column(children: [
      _hint(),
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
          itemCount: blocks.length,
          itemBuilder: (c, i) => WordText(
              text: blocks[i],
              fontSize: fs,
              onWord: (w) => showTranslation(c, w),
              onLong: () => showTranslation(c, blocks[i])),
        ),
      ),
    ]);
  }

  Widget _editView() {
    if (_blockEdit) {
      return ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: ctrls.length,
        itemBuilder: (c, i) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(
            controller: ctrls[i],
            maxLines: null,
            style: TextStyle(fontSize: fs),
            textDirection: isRtl(ctrls[i].text) ? TextDirection.rtl : TextDirection.ltr,
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
            onChanged: (_) {
              if (!dirty) setState(() => dirty = true);
            },
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(12),
      child: TextField(
        controller: textCtrl,
        maxLines: null,
        expands: true,
        textAlignVertical: TextAlignVertical.top,
        style: TextStyle(fontSize: fs),
        textDirection: isRtl(textCtrl.text) ? TextDirection.rtl : TextDirection.ltr,
        decoration: const InputDecoration(border: OutlineInputBorder()),
        onChanged: (_) {
          if (!dirty) setState(() => dirty = true);
        },
      ),
    );
  }

  Widget _sheetView() {
    if (sheet == null) return Center(child: Text(s('emptySheet')));
    final t = excel!.tables[sheet]!;
    final rows = t.rows;
    final cols = t.maxColumns;
    if (cols < 1 || rows.isEmpty) return Center(child: Text(s('emptySheet')));
    const w = 130.0;
    final line = Theme.of(context).dividerColor;
    return Column(children: [
      if (excel!.tables.length > 1)
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              for (final n in excel!.tables.keys)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: ChoiceChip(label: Text(n), selected: n == sheet, onSelected: (_) => setState(() => sheet = n)),
                ),
            ],
          ),
        ),
      _hint(),
      Expanded(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: cols * w,
            child: ListView.builder(
              itemCount: rows.length,
              itemBuilder: (c, r) => Row(children: [
                for (var k = 0; k < cols; k++)
                  Builder(builder: (c) {
                    final v = k < rows[r].length ? (rows[r][k]?.value?.toString() ?? '') : '';
                    return InkWell(
                      onTap: () => _editCell(r, k, v),
                      onLongPress: v.trim().isEmpty ? null : () => showTranslation(c, v),
                      child: Container(
                        width: w,
                        height: 48,
                        alignment: AlignmentDirectional.centerStart,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(border: Border.all(color: line, width: 0.5)),
                        child: Text(v, maxLines: 2, overflow: TextOverflow.ellipsis),
                      ),
                    );
                  }),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _body() {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${s('openFail')}\n$error')));
    }
    switch (kind) {
      case Kind.image:
        return InteractiveViewer(
            maxScale: 6,
            child: Center(
                child: Image.memory(bytes!, errorBuilder: (_, __, ___) => Text(s('openFail')))));
      case Kind.xlsx:
        return _sheetView();
      case Kind.pdf:
        if (pdfText) return editing ? _editView() : _blocksView();
        return SfPdfViewer.memory(
          bytes!,
          onTextSelectionChanged: (d) {
            final t = (d.selectedText ?? '').trim();
            if (t != pdfSel) setState(() => pdfSel = t);
          },
          onDocumentLoadFailed: (d) => _msg('${s('openFail')}: ${d.description}'),
        );
      case Kind.docx:
      case Kind.pptx:
      case Kind.text:
        return editing ? _editView() : _blocksView();
    }
  }

  @override
  Widget build(BuildContext context) {
    final showFont = !loading && error == null && kind != Kind.image && kind != Kind.xlsx && !(kind == Kind.pdf && !pdfText);
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            content: Text(s('unsaved')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s('cancel'))),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(s('discard'))),
            ],
          ),
        );
        if (ok == true && mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.name, overflow: TextOverflow.ellipsis),
          actions: [
            if (kind == Kind.pdf && !loading)
              IconButton(
                tooltip: pdfText ? s('pdfMode') : s('textMode'),
                icon: Icon(pdfText ? Icons.picture_as_pdf : Icons.translate),
                onPressed: _togglePdfText,
              ),
            if (showFont) ...[
              IconButton(
                  icon: const Icon(Icons.text_decrease), onPressed: () => setState(() => fs = (fs - 2).clamp(12, 40))),
              IconButton(
                  icon: const Icon(Icons.text_increase), onPressed: () => setState(() => fs = (fs + 2).clamp(12, 40))),
            ],
            if (!loading && error == null && _canEdit)
              IconButton(
                tooltip: editing ? s('done') : s('edit'),
                icon: Icon(editing ? Icons.check : Icons.edit),
                onPressed: _toggleEdit,
              ),
            if (!loading && error == null && kind != Kind.image)
              PopupMenuButton<String>(
                onSelected: (v) => v == 'save' ? _save() : _export(),
                itemBuilder: (_) => [
                  if (kind != Kind.pdf) PopupMenuItem(value: 'save', child: Text(s('save'))),
                  PopupMenuItem(value: 'export', child: Text(s('export'))),
                ],
              ),
          ],
        ),
        body: SafeArea(child: _body()),
        floatingActionButton: (kind == Kind.pdf && !pdfText && pdfSel.isNotEmpty)
            ? FloatingActionButton.extended(
                icon: const Icon(Icons.translate),
                label: Text(s('translateSel')),
                onPressed: () => showTranslation(context, pdfSel),
              )
            : null,
      ),
    );
  }
}
