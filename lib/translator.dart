import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'offline.dart';

class TrResult {
  final String text;
  final String? lang;
  TrResult(this.text, this.lang);
}

class Translator {
  static final _cache = <String, TrResult>{};

  static Future<TrResult> toArabic(String q) async {
    q = q.trim();
    final c = _cache[q];
    if (c != null) return c;
    TrResult r;
    try {
      r = await _google(q);
    } catch (e) {
      try {
        if (e is SocketException || e is TimeoutException || e is http.ClientException) throw e;
        r = await _myMemory(q);
      } catch (net) {
        try {
          r = await OfflineTr.translate(q);
        } on NeedPack {
          rethrow;
        } catch (_) {
          throw net;
        }
        return r;
      }
    }
    final l = r.lang;
    if (l != null && l != 'ar') OfflineTr.hint = l.split('-').first;
    _cache[q] = r;
    return r;
  }

  static List<String> _chunks(String q) {
    const max = 1200;
    if (q.length <= max) return [q];
    final out = <String>[];
    var s = q;
    while (s.length > max) {
      var i = s.lastIndexOf(RegExp(r'[\s.!?؟]'), max);
      if (i < 200) i = max;
      out.add(s.substring(0, i + 1));
      s = s.substring(i + 1);
    }
    if (s.trim().isNotEmpty) out.add(s);
    return out;
  }

  static Future<TrResult> _google(String q) async {
    final buf = StringBuffer();
    String? lang;
    for (final part in _chunks(q)) {
      final u = Uri.https('translate.googleapis.com', '/translate_a/single',
          {'client': 'gtx', 'sl': 'auto', 'tl': 'ar', 'dt': 't', 'q': part});
      final res = await http.get(u).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) throw Exception('http ${res.statusCode}');
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      for (final s in (j[0] as List)) {
        buf.write(s[0]);
      }
      lang ??= j[2] is String ? j[2] as String : null;
    }
    return TrResult(buf.toString(), lang);
  }

  static Future<TrResult> _myMemory(String q) async {
    final u = Uri.https('api.mymemory.translated.net', '/get',
        {'q': q.length > 450 ? q.substring(0, 450) : q, 'langpair': 'Autodetect|ar'});
    final res = await http.get(u).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) throw Exception('http ${res.statusCode}');
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    final t = j['responseData']?['translatedText'];
    if (t is! String || t.isEmpty) throw Exception('empty');
    return TrResult(t, null);
  }
}
