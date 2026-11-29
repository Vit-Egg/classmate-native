import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Nastavení vzhledu a zapnuté moduly. Uložené v zařízení (shared_preferences).
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.accent = 'mint',
    this.lunch = true,
    this.study = true,
    this.classConnected = false,
    this.closedGroups = const {'more'},
  });

  final ThemeMode themeMode;
  final String accent;
  final bool lunch;
  final bool study;

  /// Připojeno ke třídě (server třídního Classmate). Zatím jen přepínač pro vzhled menu.
  final bool classConnected;

  /// Sbalené skupiny postranního menu.
  final Set<String> closedGroups;

  bool hasFeature(String? f) => switch (f) {
        null => true,
        'lunch' => lunch,
        'study' => study,
        'class' => classConnected,
        _ => false,
      };

  AppSettings copyWith({ThemeMode? themeMode, String? accent, bool? lunch, bool? study, bool? classConnected, Set<String>? closedGroups}) => AppSettings(
        themeMode: themeMode ?? this.themeMode,
        accent: accent ?? this.accent,
        lunch: lunch ?? this.lunch,
        study: study ?? this.study,
        classConnected: classConnected ?? this.classConnected,
        closedGroups: closedGroups ?? this.closedGroups,
      );
}

/// Načte se v main() před spuštěním, aby první snímek měl správný motiv (žádné probliknutí).
final sharedPrefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('přepíše se v main()'));

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(SettingsController.new);

class SettingsController extends Notifier<AppSettings> {
  SharedPreferences get _p => ref.read(sharedPrefsProvider);

  @override
  AppSettings build() {
    final p = ref.read(sharedPrefsProvider);
    return AppSettings(
      themeMode: ThemeMode.values.asNameMap()[p.getString('theme')] ?? ThemeMode.system,
      accent: p.getString('accent') ?? 'mint',
      lunch: p.getBool('lunch') ?? true,
      study: p.getBool('study') ?? true,
      classConnected: p.getBool('classConnected') ?? false,
      closedGroups: (p.getStringList('navClosed') ?? const ['more']).toSet(),
    );
  }

  void setThemeMode(ThemeMode m) {
    _p.setString('theme', m.name);
    state = state.copyWith(themeMode: m);
  }

  void setAccent(String id) {
    _p.setString('accent', id);
    state = state.copyWith(accent: id);
  }

  void setLunch(bool v) {
    _p.setBool('lunch', v);
    state = state.copyWith(lunch: v);
  }

  void setStudy(bool v) {
    _p.setBool('study', v);
    state = state.copyWith(study: v);
  }

  void setClassConnected(bool v) {
    _p.setBool('classConnected', v);
    state = state.copyWith(classConnected: v);
  }

  void toggleGroup(String id) {
    final next = {...state.closedGroups};
    if (!next.remove(id)) next.add(id);
    _p.setStringList('navClosed', next.toList());
    state = state.copyWith(closedGroups: next);
  }
}
