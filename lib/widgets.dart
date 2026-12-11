import 'dart:async';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'doc_io.dart';
import 'offline.dart';
import 'strings.dart';
import 'translator.dart';

/// Text whose words are individually tappable.
class WordText extends StatefulWidget {
  final String text;
  final double fontSize;
  final void Function(String) onWord;
  final VoidCallback onLong;
  const WordText({super.key, required this.text, required this.fontSize, required this.onWord, required this.onLong});
  @override
  State<WordText> createState() => _WordTextState();
}

class _WordTextState extends State<WordText> {
  static final _re = RegExp(r"[\p{L}\p{M}\p{N}][\p{L}\p{M}\p{N}'’\-]*", unicode: true);
  final _recs = <TapGestureRecognizer>[];
  List<InlineSpan> _spans = [];

  @override
  void initState() {
    super.initState();
    _spans = _build();
  }

  @override
  void didUpdateWidget(WordText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      for (final r in _recs) {
        r.dispose();
      }
      _recs.clear();
      _spans = _build();
    }
  }

  @override
  void dispose() {
    for (final r in _recs) {
      r.dispose();
    }
    super.dispose();
  }

  List<InlineSpan> _build() {
    final t = widget.text;
    final out = <InlineSpan>[];
    var last = 0;
    for (final m in _re.allMatches(t)) {
      if (m.start > last) out.add(TextSpan(text: t.substring(last, m.start)));
      final w = m.group(0)!.replaceAll(RegExp(r'[\-]+$'), '');
      final r = TapGestureRecognizer()..onTap = () => widget.onWord(w);
      _recs.add(r);
      out.add(TextSpan(text: m.group(0), recognizer: r));
      last = m.end;
    }
    if (last < t.length) out.add(TextSpan(text: t.substring(last)));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.text.trim().isEmpty) return SizedBox(height: widget.fontSize * 0.8);
    return Directionality(
      textDirection: isRtl(widget.text) ? TextDirection.rtl : TextDirection.ltr,
      child: GestureDetector(
        onLongPress: widget.onLong,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: SizedBox(
            width: double.infinity,
            child: Text.rich(TextSpan(children: _spans),
                textAlign: TextAlign.start, style: TextStyle(fontSize: widget.fontSize, height: 1.6)),
          ),
        ),
      ),
    );
  }
}

void showTranslation(BuildContext c, String text) {
  showModalBottomSheet(
      context: c, isScrollControlled: true, showDragHandle: true, builder: (_) => TranslateSheet(text: text));
}

class TranslateSheet extends StatefulWidget {
  final String text;
  const TranslateSheet({super.key, required this.text});
  @override
  State<TranslateSheet> createState() => _TranslateSheetState();
}

class _TranslateSheetState extends State<TranslateSheet> {
  late Future<TrResult> f = Translator.toArabic(widget.text);
  bool dl = false;
  String? dlErr;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    String s(String k) => S.t(context, k);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: FutureBuilder<TrResult>(
          future: f,
          builder: (c, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
            }
            if (snap.hasError) {
              final e = snap.error;
              if (e is NeedPack) {
                return Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.download_for_offline, size: 40, color: th.colorScheme.primary),
                  const SizedBox(height: 8),
                  Text(s('needPack'), textAlign: TextAlign.center),
                  Text(e.codes.join(' + ').toUpperCase(), style: th.textTheme.labelLarge),
                  if (dlErr != null) Text(dlErr!, style: TextStyle(color: th.colorScheme.error)),
                  const SizedBox(height: 8),
                  dl
                      ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          const SizedBox(width: 8),
                          Text(s('downloading')),
                        ])
                      : FilledButton.icon(
                          icon: const Icon(Icons.download),
                          label: Text(s('download')),
                          onPressed: () async {
                            setState(() {
                              dl = true;
                              dlErr = null;
                            });
                            try {
                              await OfflineTr.download(e.codes);
                              if (!mounted) return;
                              setState(() {
                                dl = false;
                                f = Translator.toArabic(widget.text);
                              });
                            } catch (_) {
                              if (mounted) {
                                setState(() {
                                  dl = false;
                                  dlErr = s('dlFail');
                                });
                              }
                            }
                          }),
                ]);
              }
              final offline = e is SocketException || e is TimeoutException || e is http.ClientException;
              return Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(offline ? Icons.wifi_off : Icons.error_outline, size: 40, color: th.colorScheme.error),
                const SizedBox(height: 8),
                Text(offline ? s('noNet') : s('trFail')),
                const SizedBox(height: 8),
                FilledButton.tonal(
                    onPressed: () => setState(() => f = Translator.toArabic(widget.text)), child: Text(s('retry'))),
              ]);
            }
            final r = snap.data!;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Directionality(
                textDirection: isRtl(widget.text) ? TextDirection.rtl : TextDirection.ltr,
                child: SelectableText(widget.text, style: th.textTheme.titleMedium, textAlign: TextAlign.start),
              ),
              const Divider(height: 24),
              Directionality(
                textDirection: TextDirection.rtl,
                child: SelectableText(r.text,
                    style: th.textTheme.headlineSmall?.copyWith(color: th.colorScheme.primary),
                    textAlign: TextAlign.start),
              ),
              const SizedBox(height: 12),
              Row(children: [
                if (r.lang != null)
                  Chip(
                      label: Text(r.lang == 'ar'
                          ? s('alreadyAr')
                          : '${s('detected')}: ${r.lang!.toUpperCase()}')),
                const Spacer(),
                TextButton.icon(
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(s('copy')),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: r.text));
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s('copied'))));
                  },
                ),
              ]),
            ]);
          },
        ),
      ),
    );
  }
}
