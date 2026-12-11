import 'package:flutter/material.dart';
import 'package:google_mlkit_language_id/google_mlkit_language_id.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';
import 'strings.dart';
import 'translator.dart';

class NeedPack implements Exception {
  final List<String> codes;
  NeedPack(this.codes);
}

class OfflineTr {
  static final _mgr = OnDeviceTranslatorModelManager();
  static final _id = LanguageIdentifier(confidenceThreshold: 0.4);
  static String? hint;

  static Future<String?> detect(String t) async {
    try {
      final l = await _id.identifyLanguage(t);
      return l == 'und' ? null : l.split('-').first;
    } catch (_) {
      return null;
    }
  }

  static Future<void> learnFrom(String sample) async {
    if (sample.trim().length < 20) return;
    final l = await detect(sample.length > 2000 ? sample.substring(0, 2000) : sample);
    if (l != null) hint = l;
  }

  static Future<TrResult> translate(String q) async {
    final code = await detect(q) ?? hint;
    if (code == null) throw Exception('lang');
    if (code == 'ar') return TrResult(q, 'ar');
    final src = BCP47Code.fromRawValue(code);
    if (src == null) throw Exception('unsupported');
    final missing = <String>[];
    if (!await _mgr.isModelDownloaded(src.bcpCode)) missing.add(src.bcpCode);
    if (!await _mgr.isModelDownloaded(TranslateLanguage.arabic.bcpCode)) missing.add(TranslateLanguage.arabic.bcpCode);
    if (missing.isNotEmpty) throw NeedPack(missing);
    final t = OnDeviceTranslator(sourceLanguage: src, targetLanguage: TranslateLanguage.arabic);
    try {
      return TrResult(await t.translateText(q), code);
    } finally {
      await t.close();
    }
  }

  static Future<bool> has(String code) => _mgr.isModelDownloaded(code);
  static Future<void> download(List<String> codes) async {
    for (final c in codes) {
      await _mgr.downloadModel(c, isWifiRequired: false);
    }
  }

  static Future<void> remove(String code) => _mgr.deleteModel(code);
}

class LangPacksScreen extends StatefulWidget {
  const LangPacksScreen({super.key});
  @override
  State<LangPacksScreen> createState() => _LangPacksScreenState();
}

class _LangPacksScreenState extends State<LangPacksScreen> {
  final Map<String, bool> have = {};
  final Set<String> busy = {};

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    for (final l in TranslateLanguage.values) {
      final h = await OfflineTr.has(l.bcpCode);
      if (!mounted) return;
      setState(() => have[l.bcpCode] = h);
    }
  }

  Future<void> _toggle(String code) async {
    setState(() => busy.add(code));
    try {
      if (have[code] == true) {
        await OfflineTr.remove(code);
      } else {
        await OfflineTr.download([code]);
      }
      have[code] = await OfflineTr.has(code);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.t(context, 'dlFail'))));
    }
    if (mounted) setState(() => busy.remove(code));
  }

  @override
  Widget build(BuildContext context) {
    final langs = [...TranslateLanguage.values]..sort((a, b) {
        if (a == TranslateLanguage.arabic) return -1;
        if (b == TranslateLanguage.arabic) return 1;
        return a.name.compareTo(b.name);
      });
    return Scaffold(
      appBar: AppBar(title: Text(S.t(context, 'packs'))),
      body: ListView(children: [
        Padding(padding: const EdgeInsets.all(16), child: Text(S.t(context, 'packsHint'))),
        for (final l in langs)
          ListTile(
            title: Text('${l.name[0].toUpperCase()}${l.name.substring(1)}'),
            subtitle: Text(l.bcpCode),
            trailing: busy.contains(l.bcpCode)
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                : IconButton(
                    icon: Icon(have[l.bcpCode] == true ? Icons.delete_outline : Icons.download_for_offline),
                    onPressed: have.containsKey(l.bcpCode) ? () => _toggle(l.bcpCode) : null,
                  ),
          ),
      ]),
    );
  }
}
