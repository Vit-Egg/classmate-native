import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../cache_store.dart';
import 'client.dart';
import 'models.dart';
import 'repository.dart';
import 'session.dart';

/// Načtou se v main() před spuštěním (session z bezpečného úložiště, cache ze složky aplikace).
final cacheStoreProvider = Provider<CacheStore>((ref) => throw UnimplementedError('přepíše se v main()'));
final bakalariSessionProvider = Provider<BakalariSession>((ref) => throw UnimplementedError('přepíše se v main()'));

final bakalariRepoProvider = Provider<BakalariRepository>((ref) => BakalariRepository(ref.watch(bakalariSessionProvider), ref.watch(cacheStoreProvider)));

/// Stav propojení s Bakaláři pro UI.
class BkStatus {
  const BkStatus({required this.connected, this.user, this.baseUrl});
  final bool connected;
  final BkUser? user;
  final String? baseUrl;
}

final bakalariStatusProvider = NotifierProvider<BakalariStatus, BkStatus>(BakalariStatus.new);

class BakalariStatus extends Notifier<BkStatus> {
  BakalariSession get _s => ref.read(bakalariSessionProvider);

  @override
  BkStatus build() {
    final s = ref.read(bakalariSessionProvider);
    s.onDisconnected = () => state = const BkStatus(connected: false);
    return BkStatus(connected: s.connected, user: s.user, baseUrl: s.baseUrl);
  }

  /// Vrátí chybovou hlášku, nebo null při úspěchu.
  Future<String?> login(String url, String username, String password) async {
    try {
      final u = await _s.login(url, username, password);
      state = BkStatus(connected: true, user: u, baseUrl: _s.baseUrl);
      return null;
    } on BakalariError catch (e) {
      return e.message;
    } catch (_) {
      return 'Přihlášení se nepovedlo. Zkontroluj připojení k internetu.';
    }
  }

  Future<void> logout() async {
    await _s.logout();
    await ref.read(bakalariRepoProvider).forget();
    state = const BkStatus(connected: false);
  }
}

// ------------------------------------------------------------ data pro stránky

final permanentTimetableProvider = StreamProvider.autoDispose<BkResult<Timetable>>((ref) {
  ref.watch(bakalariStatusProvider);
  return ref.watch(bakalariRepoProvider).permanentTimetable();
});

/// Klíč = pondělí týdne (YYYY-MM-DD).
final weekTimetableProvider = StreamProvider.autoDispose.family<BkResult<Timetable>, String>((ref, monday) {
  ref.watch(bakalariStatusProvider);
  return ref.watch(bakalariRepoProvider).week(monday);
});

final marksProvider = StreamProvider.autoDispose<BkResult<MarksData>>((ref) {
  ref.watch(bakalariStatusProvider);
  return ref.watch(bakalariRepoProvider).marks();
});

final absenceProvider = StreamProvider.autoDispose<BkResult<AbsenceData>>((ref) {
  ref.watch(bakalariStatusProvider);
  return ref.watch(bakalariRepoProvider).absence();
});

final komensProvider = StreamProvider.autoDispose.family<BkResult<List<KomensMessage>>, KomensBox>((ref, box) {
  ref.watch(bakalariStatusProvider);
  return ref.watch(bakalariRepoProvider).komens(box);
});
