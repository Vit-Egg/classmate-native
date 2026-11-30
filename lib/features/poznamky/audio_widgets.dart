import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';

import '../../theme/cm_theme.dart';
import '../../widgets/cm_widgets.dart';

String fmtDur(Duration d) {
  final m = d.inMinutes, s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Pruh nahrávání: časovač, Zastavit a Zrušit. Po zastavení zavolá [onDone] se souborem a délkou.
class RecorderBar extends StatefulWidget {
  const RecorderBar({super.key, required this.dir, required this.onDone, required this.onCancel});
  final Directory dir;
  final void Function(String fileName, Duration length) onDone;
  final VoidCallback onCancel;

  @override
  State<RecorderBar> createState() => _RecorderBarState();
}

class _RecorderBarState extends State<RecorderBar> {
  final _rec = AudioRecorder();
  Timer? _tick;
  final _watch = Stopwatch();
  String? _path;
  String? _error;
  bool _starting = true;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      if (!await _rec.hasPermission()) {
        setState(() => _error = 'Aplikace nemá povolený mikrofon.');
        return;
      }
      // m4a (AAC) je malé; kdyby ho zařízení neumělo, použije se wav
      final aac = await _rec.isEncoderSupported(AudioEncoder.aacLc);
      final ext = aac ? 'm4a' : 'wav';
      _path = '${widget.dir.path}${Platform.pathSeparator}rec_${DateTime.now().microsecondsSinceEpoch}.$ext';
      await _rec.start(RecordConfig(encoder: aac ? AudioEncoder.aacLc : AudioEncoder.wav), path: _path!);
      _watch.start();
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => setState(() {}));
      setState(() => _starting = false);
    } catch (e) {
      setState(() => _error = 'Nahrávání se nespustilo: $e');
    }
  }

  Future<void> _stop() async {
    _tick?.cancel();
    _watch.stop();
    final len = _watch.elapsed;
    final path = await _rec.stop();
    final p = path ?? _path;
    if (p == null || !File(p).existsSync()) {
      widget.onCancel();
      return;
    }
    widget.onDone(p.substring(p.lastIndexOf(Platform.pathSeparator) + 1), len);
  }

  Future<void> _cancel() async {
    _tick?.cancel();
    try {
      await _rec.stop();
    } catch (_) {}
    final p = _path;
    if (p != null) {
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
    widget.onCancel();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _rec.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cm.c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _error == null ? const Color(0xFFE5484D) : cm.c.border),
      ),
      child: _error != null
          ? Row(
              children: [
                Expanded(child: Text(_error!, style: TextStyle(color: cm.c.muted))),
                CmButton(label: 'Zavřít', onPressed: widget.onCancel),
              ],
            )
          : Row(
              children: [
                Container(width: 10, height: 10, decoration: const BoxDecoration(color: Color(0xFFE5484D), shape: BoxShape.circle)),
                const SizedBox(width: 10),
                Text(_starting ? 'Spouštím…' : 'Nahrávám  ${fmtDur(_watch.elapsed)}', style: TextStyle(fontWeight: FontWeight.w700, color: cm.c.text)),
                const Spacer(),
                CmButton(label: 'Zrušit', onPressed: _cancel),
                const SizedBox(width: 6),
                CmButton(label: 'Zastavit a vložit', onPressed: _starting ? null : _stop),
              ],
            ),
    );
  }
}

/// Přehrávač nahrávky v poznámce.
class AudioTile extends StatefulWidget {
  const AudioTile({super.key, required this.file, required this.label, required this.onRemove});
  final File file;
  final String label;
  final VoidCallback onRemove;

  @override
  State<AudioTile> createState() => _AudioTileState();
}

class _AudioTileState extends State<AudioTile> {
  AudioPlayer? _p;
  PlayerState _state = PlayerState.stopped;
  Duration _pos = Duration.zero, _len = Duration.zero;
  final _subs = <StreamSubscription>[];

  AudioPlayer get _player {
    final existing = _p;
    if (existing != null) return existing;
    final p = _p = AudioPlayer();
    _subs
      ..add(p.onPlayerStateChanged.listen((s) => mounted ? setState(() => _state = s) : null))
      ..add(p.onPositionChanged.listen((d) => mounted ? setState(() => _pos = d) : null))
      ..add(p.onDurationChanged.listen((d) => mounted ? setState(() => _len = d) : null))
      ..add(p.onPlayerComplete.listen((_) => mounted ? setState(() => _pos = Duration.zero) : null));
    return p;
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _p?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_state == PlayerState.playing) {
      await _player.pause();
    } else if (_state == PlayerState.paused) {
      await _player.resume();
    } else {
      await _player.play(DeviceFileSource(widget.file.path));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final exists = widget.file.existsSync();
    final playing = _state == PlayerState.playing;
    final max = _len.inMilliseconds.toDouble();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: cm.c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cm.c.border),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: exists ? _toggle : null,
            icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: exists ? cm.c.accent : cm.c.muted),
          ),
          Expanded(
            child: exists
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: cm.c.text)),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(trackHeight: 3, overlayShape: SliderComponentShape.noOverlay),
                        child: Slider(
                          value: max <= 0 ? 0 : _pos.inMilliseconds.clamp(0, max.toInt()).toDouble(),
                          max: max <= 0 ? 1 : max,
                          activeColor: cm.c.accent,
                          onChanged: max <= 0 ? null : (v) => _player.seek(Duration(milliseconds: v.toInt())),
                        ),
                      ),
                    ],
                  )
                : Text('Tahle nahrávka je jen v zařízení, kde vznikla.', style: TextStyle(color: cm.c.muted, fontSize: 13)),
          ),
          if (exists) Text('${fmtDur(_pos)} / ${fmtDur(_len)}', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
          const SizedBox(width: 6),
          CmButton(label: 'Odebrat', danger: true, onPressed: widget.onRemove),
        ],
      ),
    );
  }
}
