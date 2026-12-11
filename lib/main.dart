import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'offline.dart';
import 'strings.dart';
import 'viewer.dart';

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});

  ThemeData _theme(Brightness b) => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1565C0), brightness: b),
      );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (c) => S.t(c, 'app'),
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: ThemeMode.system,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('ar'), Locale('en')],
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> recents = [];
  bool busy = false;

  String s(String k) => S.t(context, k);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final out = <Map<String, dynamic>>[];
    for (final e in p.getStringList('recents') ?? <String>[]) {
      final m = jsonDecode(e) as Map<String, dynamic>;
      if (File(m['path'] as String).existsSync()) out.add(m);
    }
    if (mounted) setState(() => recents = out);
  }

  Future<void> _store() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('recents', recents.map(jsonEncode).toList());
  }

  Future<void> _openDoc(String path, String name) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => DocScreen(path: path, name: name)));
    _load();
  }

  Future<void> _pick() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.any);
      final f = r?.files.single;
      if (f == null || f.path == null) return;
      setState(() => busy = true);
      final dir = await getApplicationDocumentsDirectory();
      final dest = '${dir.path}/${DateTime.now().millisecondsSinceEpoch}_${f.name}';
      await File(f.path!).copy(dest);
      recents.insert(0, {'name': f.name, 'path': dest});
      while (recents.length > 20) {
        final old = recents.removeLast();
        try {
          await File(old['path'] as String).delete();
        } catch (_) {}
      }
      await _store();
      if (!mounted) return;
      setState(() => busy = false);
      await _openDoc(dest, f.name);
    } catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${s('openFail')}: $e')));
    }
  }

  Future<void> _remove(Map<String, dynamic> m) async {
    try {
      await File(m['path'] as String).delete();
    } catch (_) {}
    recents.remove(m);
    await _store();
    if (mounted) setState(() {});
  }

  IconData _icon(String n) {
    final e = n.split('.').last.toLowerCase();
    switch (e) {
      case 'pdf':
        return Icons.picture_as_pdf;
      case 'docx':
        return Icons.description;
      case 'xlsx':
        return Icons.table_chart;
      case 'pptx':
        return Icons.slideshow;
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'gif':
      case 'webp':
      case 'bmp':
        return Icons.image;
      default:
        return Icons.article;
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s('app')), actions: [
        IconButton(
          tooltip: s('packs'),
          icon: const Icon(Icons.download_for_offline),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LangPacksScreen())),
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: busy ? null : _pick,
        icon: busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.folder_open),
        label: Text(s('open')),
      ),
      body: recents.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.menu_book, size: 96, color: th.colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(s('empty'), textAlign: TextAlign.center, style: th.textTheme.titleMedium),
                ]),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(s('recent'), style: th.textTheme.titleSmall?.copyWith(color: th.colorScheme.primary)),
                ),
                for (final m in recents)
                  ListTile(
                    leading: Icon(_icon(m['name'] as String)),
                    title: Text(m['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => _openDoc(m['path'] as String, m['name'] as String),
                    trailing: IconButton(
                        tooltip: s('delete'), icon: const Icon(Icons.delete_outline), onPressed: () => _remove(m)),
                  ),
              ],
            ),
    );
  }
}
