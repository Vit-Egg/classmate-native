import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../theme/cm_theme.dart';
import '../widgets/cm_widgets.dart';
import 'version.g.dart';

/// Odkud se berou nové verze: vydání (Releases) veřejného repozitáře aplikace.
const releasesApi = 'https://api.github.com/repos/Vit-Egg/classmate-native/releases/latest';

/// Stahovat se smí jen z vydání tohoto repozitáře na GitHubu (adresu přebíráme z metadat, tak ji musíme hlídat).
bool trustedDownload(String url) {
  final u = Uri.tryParse(url);
  if (u == null || u.scheme != 'https' || u.userInfo.isNotEmpty) return false;
  if (u.host == 'github.com') return u.path.startsWith('/Vit-Egg/classmate-native/releases/download/');
  return false;
}

/// Kontrolní součet z metadat vydání ("sha256:…"), pokud ho GitHub uvádí.
String? assetSha256(Map<String, dynamic> a) {
  final d = '${a['digest'] ?? ''}'.toLowerCase();
  final m = RegExp(r'^sha256:([0-9a-f]{64})$').firstMatch(d);
  return m?.group(1);
}

/// 2.0.10 > 2.0.9 (porovnání po číslech, „v“ na začátku se ignoruje).
bool isNewer(String remote, String local) {
  List<int> parts(String v) => v.replaceFirst(RegExp(r'^v'), '').split(RegExp(r'[.+-]')).take(3).map((p) => int.tryParse(p) ?? 0).toList();
  final a = parts(remote), b = parts(local);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Který soubor z vydání patří tomuhle zařízení.
String? pickAsset(List<String> names, {required bool android, required bool arm64}) {
  if (android) {
    if (arm64) {
      final a = names.where((n) => n.endsWith('-android-arm64.apk')).firstOrNull;
      if (a != null) return a;
    }
    return names.where((n) => n.endsWith('-android.apk')).firstOrNull;
  }
  return names.where((n) => n.startsWith('Classmate-Setup-') && n.endsWith('.exe')).firstOrNull;
}

class UpdateInfo {
  const UpdateInfo({required this.version, required this.url, required this.name, required this.notes, required this.size, this.sha256});
  final String version;
  final String url;
  final String name;
  final String notes;
  final int size;

  /// SHA-256 souboru z metadat vydání (pokud je k dispozici); po stažení se musí shodovat.
  final String? sha256;
}

class UpdateState {
  const UpdateState({this.available, this.progress, this.error, this.dismissed = false});
  final UpdateInfo? available;

  /// 0–1 při stahování
  final double? progress;
  final String? error;
  final bool dismissed;
}

final updaterProvider = NotifierProvider<Updater, UpdateState>(Updater.new);

class Updater extends Notifier<UpdateState> {
  static const _ch = MethodChannel('classmate/update');
  Timer? _timer;

  @override
  UpdateState build() {
    ref.onDispose(() => _timer?.cancel());
    return const UpdateState();
  }

  /// Kontrola hned a pak každých 12 hodin, dokud aplikace běží.
  void start() {
    if (!(Platform.isAndroid || Platform.isWindows)) return;
    Future.delayed(const Duration(seconds: 8), check);
    _timer = Timer.periodic(const Duration(hours: 12), (_) => check());
  }

  Future<UpdateInfo?> check() async {
    try {
      final r = await Dio(BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 15), headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Classmate-native'}))
          .get<Map<String, dynamic>>(releasesApi);
      final j = r.data!;
      final tag = '${j['tag_name'] ?? ''}';
      if (!isNewer(tag, appVersion)) {
        state = UpdateState(dismissed: state.dismissed);
        return null;
      }
      final assets = [for (final a in (j['assets'] as List? ?? const [])) if (a is Map) a.cast<String, dynamic>()];
      final name = pickAsset([for (final a in assets) '${a['name']}'], android: Platform.isAndroid, arm64: Abi.current() == Abi.androidArm64);
      if (name == null) return null;
      final a = assets.firstWhere((a) => a['name'] == name);
      final url = '${a['browser_download_url']}';
      if (!trustedDownload(url) || name.contains('/') || name.contains(r'\')) return null; // podezřelá adresa nebo název: nabídka se nezobrazí
      final info = UpdateInfo(version: tag.replaceFirst('v', ''), url: url, name: name, notes: '${j['body'] ?? ''}', size: (a['size'] as num?)?.toInt() ?? 0, sha256: assetSha256(a));
      state = UpdateState(available: info, dismissed: state.dismissed);
      return info;
    } catch (_) {
      return null; // bez internetu nebo bez vydání se nic neděje
    }
  }

  void dismiss() => state = UpdateState(available: state.available, dismissed: true);

  /// Stáhne a spustí instalaci. Windows: instalátor se spustí a aplikace se zavře (instalátor ji pak znovu otevře).
  /// Android: otevře se systémová instalace balíčku (Android se zeptá na potvrzení).
  Future<void> install() async {
    final u = state.available;
    if (u == null || state.progress != null) return;
    state = UpdateState(available: u, progress: 0);
    try {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}${Platform.pathSeparator}${u.name}';
      await Dio().download(u.url, path, onReceiveProgress: (got, total) {
        final t = total > 0 ? total : u.size;
        if (t > 0) state = UpdateState(available: u, progress: got / t);
      });
      final want = u.sha256;
      if (want != null) {
        final got = (await sha256.bind(File(path).openRead()).first).toString();
        if (got != want) {
          try {
            File(path).deleteSync();
          } catch (_) {}
          throw 'stažený soubor neodpovídá kontrolnímu součtu z vydání';
        }
      }
      if (Platform.isWindows) {
        // podepsaný instalátor musí mít platný podpis; nepodepsaný (zatím běžný stav) projde jen s kontrolním součtem výše
        final sig = await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', r'(Get-AuthenticodeSignature -LiteralPath $env:CM_INSTALLER).Status'], environment: {'CM_INSTALLER': path});
        final status = '${sig.stdout}'.trim();
        if (status.isNotEmpty && status != 'Valid' && status != 'NotSigned') {
          try {
            File(path).deleteSync();
          } catch (_) {}
          throw 'podpis instalátoru není platný ($status)';
        }
        await Process.start(path, ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'], mode: ProcessStartMode.detached);
        exit(0);
      } else {
        await _ch.invokeMethod('installApk', {'path': path});
        state = UpdateState(available: u);
      }
    } catch (e) {
      state = UpdateState(available: u, error: 'Aktualizace se nepovedla: $e');
    }
  }
}

/// Poznámky k vydání (Markdown z GitHubu) jako prostý text s odrážkami.
String cleanNotes(String raw) {
  final lines = <String>[];
  for (var l in raw.replaceAll('\r', '').split('\n')) {
    l = l.trimRight();
    if (l.trim().isEmpty) {
      if (lines.isNotEmpty && lines.last.isNotEmpty) lines.add('');
      continue;
    }
    l = l.replaceFirst(RegExp(r'^\s*#{1,6}\s*'), '').replaceAll('**', '').replaceAll('`', '');
    l = l.replaceFirst(RegExp(r'^\s*[-*]\s+'), '• ');
    lines.add(l);
  }
  return lines.join('\n').trim();
}

/// Lišta nahoře v aplikaci, když je k dispozici nová verze (s tlačítkem Co je nového).
class UpdateBar extends ConsumerStatefulWidget {
  const UpdateBar({super.key});

  @override
  ConsumerState<UpdateBar> createState() => _UpdateBarState();
}

class _UpdateBarState extends ConsumerState<UpdateBar> {
  bool _news = false;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(updaterProvider);
    final u = s.available;
    if (u == null || (s.dismissed && s.progress == null)) return const SizedBox.shrink();
    final cm = context.cm;
    final ctl = ref.read(updaterProvider.notifier);
    final notes = cleanNotes(u.notes);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: cm.c.accentSoft, borderRadius: BorderRadius.circular(14), border: Border.all(color: cm.c.accent.withValues(alpha: 0.35))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('Nová verze Classmate ${u.version}', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
              if (s.progress != null)
                Padding(padding: const EdgeInsets.only(top: 6), child: LinearProgressIndicator(value: s.progress, color: cm.c.accent, backgroundColor: cm.c.border))
              else if (s.error != null)
                Text(s.error!, style: TextStyle(fontSize: 12.5, color: cm.c.danger))
              else
                Text(Platform.isAndroid ? 'Stáhne se a Android se zeptá na instalaci.' : 'Stáhne se, nainstaluje a Classmate se znovu otevře.', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
            ]),
          ),
          const SizedBox(width: 10),
          if (s.progress == null) ...[
            if (notes.isNotEmpty) CmButton(label: _news ? 'Skrýt novinky' : 'Co je nového', onPressed: () => setState(() => _news = !_news)),
            const SizedBox(width: 6),
            CmButton(label: 'Aktualizovat', primary: true, onPressed: ctl.install),
            IconButton(onPressed: ctl.dismiss, icon: Icon(Icons.close, size: 18, color: cm.c.muted), tooltip: 'Teď ne'),
          ],
        ]),
        if (_news && notes.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 240),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: cm.c.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: cm.c.border)),
            child: SingleChildScrollView(child: Text(notes, style: TextStyle(fontSize: 13.5, height: 1.5, color: cm.c.text))),
          ),
        ],
      ]),
    );
  }
}
