/// Google Gemini s vlastním klíčem uživatele (Google AI Studio). Klíč je v zabezpečeném úložišti zařízení (DPAPI / Keystore).
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Pořadí modelů jako v původním Classmate: když první nejde (limit, výpadek), zkusí se další.
const geminiModels = ['gemini-3.8-flash', 'gemini-3.5-flash-lite'];

class AiError implements Exception {
  AiError(this.message, {this.status = 0});
  final String message;
  final int status;
  @override
  String toString() => message;
}

class Gemini {
  Gemini({FlutterSecureStorage? storage, Dio? dio})
      : _storage = storage ?? const FlutterSecureStorage(),
        _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 150),
              validateStatus: (_) => true,
              responseType: ResponseType.plain,
            ));

  final FlutterSecureStorage _storage;
  final Dio _dio;
  static const _kKey = 'gemini.key';
  String? _key;

  Future<String?> key() async => _key ??= await _storage.read(key: _kKey);

  Future<void> setKey(String? key) async {
    final k = key?.trim();
    if (k == null || k.isEmpty) {
      _key = null;
      await _storage.delete(key: _kKey);
    } else {
      _key = k;
      await _storage.write(key: _kKey, value: k);
    }
  }

  /// Ověří klíč (seznam modelů); vrátí chybovou hlášku, nebo null.
  Future<String?> test(String key) async {
    try {
      final r = await _dio.get<String>('https://generativelanguage.googleapis.com/v1beta/models', options: Options(headers: {'x-goog-api-key': key.trim()}));
      if (r.statusCode == 200) return null;
      if (r.statusCode == 400 || r.statusCode == 401 || r.statusCode == 403) return 'Klíč nefunguje. Zkontroluj, že je zkopírovaný celý.';
      return 'Google vrátil chybu ${r.statusCode}.';
    } on DioException {
      return 'Nepodařilo se spojit s Googlem. Zkontroluj internet.';
    }
  }

  /// Jeden dotaz; zkouší modely postupně. [json] = odpověď jako JSON.
  Future<String> generate({required String system, required String user, bool json = false, double temperature = 0.4, int maxTokens = 8192}) async {
    final k = await key();
    if (k == null) throw AiError('Chybí klíč ke Google Gemini. Vlož ho v Nastavení → Studium s AI.');
    AiError last = AiError('Nepodařilo se vytvořit odpověď.');
    for (final model in geminiModels) {
      final Response<String> r;
      try {
        r = await _dio.post<String>(
          'https://generativelanguage.googleapis.com/v1beta/models/${Uri.encodeComponent(model)}:generateContent',
          data: jsonEncode({
            'systemInstruction': {
              'parts': [
                {'text': system},
              ],
            },
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {'text': user},
                ],
              },
            ],
            'generationConfig': {'temperature': temperature, 'maxOutputTokens': maxTokens, if (json) 'responseMimeType': 'application/json'},
          }),
          options: Options(headers: {'x-goog-api-key': k, 'Content-Type': 'application/json'}),
        );
      } on DioException {
        last = AiError('Nepodařilo se spojit s Googlem. Zkontroluj internet.');
        continue;
      }
      final s = r.statusCode ?? 0;
      if (s == 400 || s == 401 || s == 403) throw AiError('Klíč ke Google Gemini nefunguje. Zkontroluj ho v Nastavení → Studium s AI.', status: s);
      if (s == 429) {
        last = AiError('Vyčerpaný limit Google Gemini. Zkus to za chvíli.', status: s);
        continue;
      }
      if (s != 200) {
        last = AiError('Google Gemini vrátil chybu $s.', status: s);
        continue;
      }
      try {
        final j = jsonDecode(r.data!) as Map;
        final c = (j['candidates'] as List?)?.firstOrNull as Map?;
        final parts = ((c?['content'] as Map?)?['parts'] as List?) ?? const [];
        final text = parts.whereType<Map>().where((p) => p['thought'] != true).map((p) => p['text'] ?? '').join().trim();
        if (text.isEmpty) throw AiError('Prázdná odpověď.');
        if (json && c?['finishReason'] == 'MAX_TOKENS') throw AiError('Odpověď se nevešla do limitu.');
        return text;
      } on AiError catch (e) {
        last = e;
      } catch (_) {
        last = AiError('Neočekávaná odpověď od Google Gemini.');
      }
    }
    throw last;
  }
}
