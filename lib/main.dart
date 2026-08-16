import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const TtsgApp());
}

enum ReaderLanguage {
  english('English', 'en-US', ['en-US-AriaNeural', 'en-US-GuyNeural']),
  persian('Persian', 'fa-IR', ['fa-IR-FaridNeural', 'fa-IR-DilaraNeural']);

  const ReaderLanguage(this.label, this.locale, this.voices);

  final String label;
  final String locale;
  final List<String> voices;
}

enum ChunkMode {
  sentence('Sentence'),
  paragraph('Paragraph'),
  word('Word');

  const ChunkMode(this.label);

  final String label;
}

enum ReaderTheme {
  auto('Auto'),
  light('Light'),
  dark('Dark');

  const ReaderTheme(this.label);

  final String label;
}

class ReaderSettings {
  const ReaderSettings({
    this.language = ReaderLanguage.english,
    this.voice = 'en-US-AriaNeural',
    this.chunkMode = ChunkMode.sentence,
    this.theme = ReaderTheme.dark,
    this.fontSize = 16,
    this.speed = 1,
  });

  final ReaderLanguage language;
  final String voice;
  final ChunkMode chunkMode;
  final ReaderTheme theme;
  final double fontSize;
  final double speed;

  ReaderSettings copyWith({
    ReaderLanguage? language,
    String? voice,
    ChunkMode? chunkMode,
    ReaderTheme? theme,
    double? fontSize,
    double? speed,
  }) {
    final nextLanguage = language ?? this.language;
    final nextVoice = voice ?? this.voice;
    return ReaderSettings(
      language: nextLanguage,
      voice: nextLanguage.voices.contains(nextVoice)
          ? nextVoice
          : nextLanguage.voices.first,
      chunkMode: chunkMode ?? this.chunkMode,
      theme: theme ?? this.theme,
      fontSize: fontSize ?? this.fontSize,
      speed: speed ?? this.speed,
    );
  }

  Map<String, Object> toJson() {
    return {
      'language': language.name,
      'voice': voice,
      'chunkMode': chunkMode.name,
      'theme': theme.name,
      'fontSize': fontSize,
      'speed': speed,
    };
  }

  static ReaderSettings fromJson(Map<String, Object?> json) {
    final language = _enumByName(
      ReaderLanguage.values,
      json['language'],
      ReaderLanguage.english,
    );
    return ReaderSettings(
      language: language,
      voice: json['voice'] is String
          ? json['voice']! as String
          : language.voices.first,
      chunkMode: _enumByName(
        ChunkMode.values,
        json['chunkMode'],
        ChunkMode.sentence,
      ),
      theme: _enumByName(ReaderTheme.values, json['theme'], ReaderTheme.dark),
      fontSize: _readDouble(json['fontSize'], 16).clamp(10, 42).toDouble(),
      speed: _readDouble(json['speed'], 1).clamp(0.5, 2).toDouble(),
    ).copyWith(language: language);
  }
}

T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  if (name is! String) {
    return fallback;
  }
  for (final value in values) {
    if (value.name == name) {
      return value;
    }
  }
  return fallback;
}

double _readDouble(Object? value, double fallback) {
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value) ?? fallback;
  }
  return fallback;
}

class TextChunk {
  const TextChunk(this.text, this.start, this.end);

  final String text;
  final int start;
  final int end;
}

TextDirection detectTextDirection(String text) {
  for (final rune in text.runes) {
    if (_isRtlRune(rune)) {
      return TextDirection.rtl;
    }
    if (_isLtrRune(rune)) {
      return TextDirection.ltr;
    }
  }
  return TextDirection.ltr;
}

bool _isRtlRune(int rune) {
  return (rune >= 0x0590 && rune <= 0x08ff) ||
      (rune >= 0xfb1d && rune <= 0xfdff) ||
      (rune >= 0xfe70 && rune <= 0xfefc);
}

bool _isLtrRune(int rune) {
  return (rune >= 0x0041 && rune <= 0x005a) ||
      (rune >= 0x0061 && rune <= 0x007a) ||
      (rune >= 0x00c0 && rune <= 0x02af) ||
      (rune >= 0x0370 && rune <= 0x052f);
}

class HighlightingTextController extends TextEditingController {
  HighlightingTextController({super.text});

  TextRange? _highlight;
  Color highlightColor = const Color(0xffffee7a);
  TextDirection textDirection = TextDirection.ltr;

  TextRange? get highlight => _highlight;

  set highlight(TextRange? value) {
    if (_highlight == value) {
      return;
    }
    _highlight = value;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final range = _highlight;
    if (range == null || !range.isValid || range.isCollapsed || text.isEmpty) {
      return TextSpan(style: style, text: text);
    }

    final start = range.start.clamp(0, text.length);
    final end = range.end.clamp(start, text.length);
    return TextSpan(
      style: style,
      children: [
        _directionalSpan(text.substring(0, start)),
        TextSpan(
          text: text.substring(start, end),
          style: TextStyle(backgroundColor: highlightColor),
        ),
        _directionalSpan(text.substring(end)),
      ],
    );
  }

  TextSpan _directionalSpan(String value) {
    return TextSpan(text: value);
  }
}

class TtsgApp extends StatefulWidget {
  const TtsgApp({super.key});

  @override
  State<TtsgApp> createState() => _TtsgAppState();
}

class _TtsgAppState extends State<TtsgApp> {
  ReaderSettings _settings = const ReaderSettings();
  var _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final loaded = await SettingsStore.load();
    if (!mounted) {
      return;
    }
    setState(() {
      _settings = loaded;
      _loaded = true;
    });
  }

  Future<void> _saveSettings(ReaderSettings settings) async {
    setState(() => _settings = settings);
    await SettingsStore.save(settings);
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = switch (_settings.theme) {
      ReaderTheme.auto => ThemeMode.system,
      ReaderTheme.light => ThemeMode.light,
      ReaderTheme.dark => ThemeMode.dark,
    };

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TTSG',
      themeMode: themeMode,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      home: _loaded
          ? ReaderHome(settings: _settings, onSettingsChanged: _saveSettings)
          : const Scaffold(body: Center(child: CircularProgressIndicator())),
    );
  }

  ThemeData _buildTheme(Brightness brightness) {
    return ThemeData(
      brightness: brightness,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff1f7a68),
        brightness: brightness,
      ),
      useMaterial3: true,
    );
  }
}

class ReaderHome extends StatefulWidget {
  const ReaderHome({
    super.key,
    required this.settings,
    required this.onSettingsChanged,
  });

  final ReaderSettings settings;
  final ValueChanged<ReaderSettings> onSettingsChanged;

  @override
  State<ReaderHome> createState() => _ReaderHomeState();
}

class _ReaderHomeState extends State<ReaderHome> {
  final _textController = HighlightingTextController();
  final _tts = TtsEngine();
  late ReaderSettings _draftSettings;
  TextRange? _highlight;
  var _isPlaying = false;
  var _currentPlaybackSpeed = 1.0;
  var _status = 'Ready';

  @override
  void initState() {
    super.initState();
    _draftSettings = widget.settings;
    _textController.text =
        'Paste or type text here, choose a voice, and press play.\n\n'
        'متن فارسی هم پشتیبانی می‌شود. زبان را روی Persian بگذارید و اجرا کنید.';
    _syncTextDirection();
    _textController.addListener(_syncTextDirection);
  }

  @override
  void didUpdateWidget(covariant ReaderHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings) {
      _draftSettings = widget.settings;
    }
  }

  @override
  void dispose() {
    _textController.removeListener(_syncTextDirection);
    _textController.dispose();
    _tts.stop();
    super.dispose();
  }

  Future<void> _play() async {
    final selection = _textController.selection;
    final fullText = _textController.text;
    final hasSelection = selection.isValid && !selection.isCollapsed;
    final selectionStart = hasSelection ? selection.start : 0;
    final selectionEnd = hasSelection ? selection.end : fullText.length;
    final selectedText = fullText.substring(selectionStart, selectionEnd);
    final chunks = splitIntoChunks(selectedText, widget.settings.chunkMode);
    if (chunks.isEmpty || _isPlaying) {
      return;
    }

    setState(() {
      _isPlaying = true;
      _currentPlaybackSpeed = widget.settings.speed;
      _status =
          'Speaking continuously, highlighting ${chunks.length} ${chunks.length == 1 ? 'chunk' : 'chunks'}';
      _setHighlight(null);
    });

    try {
      var highlightStarted = false;
      await _tts.speak(
        selectedText,
        language: widget.settings.language,
        voice: widget.settings.voice,
        speed: widget.settings.speed,
        onPlaybackStarted: () {
          if (highlightStarted) {
            return;
          }
          highlightStarted = true;
          unawaited(
            _runEstimatedHighlight(
              chunks: chunks,
              selectionStart: selectionStart,
              selectedText: selectedText,
            ),
          );
        },
      );
    } on Object catch (error) {
      if (mounted) {
        setState(() => _status = 'TTS error: $error');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _setHighlight(null);
          if (!_status.startsWith('TTS error')) {
            _status = 'Ready';
          }
        });
      }
    }
  }

  Future<void> _stop() async {
    setState(() {
      _isPlaying = false;
      _setHighlight(null);
      _status = 'Stopped';
    });
    await _tts.stop();
  }

  Future<void> _runEstimatedHighlight({
    required List<TextChunk> chunks,
    required int selectionStart,
    required String selectedText,
  }) async {
    if (chunks.isEmpty) {
      return;
    }

    final charCount = selectedText.runes.length;
    final baseDurationMs = (charCount * 72).round().clamp(900, 600000);
    var effectiveElapsedMs = 0.0;
    var lastTick = DateTime.now();
    var lastIndex = -1;

    while (mounted && _isPlaying) {
      final now = DateTime.now();
      final deltaMs = now.difference(lastTick).inMilliseconds;
      lastTick = now;
      effectiveElapsedMs += deltaMs * _currentPlaybackSpeed;
      final progress = (effectiveElapsedMs / baseDurationMs).clamp(0.0, 1.0);
      final targetOffset = (selectedText.length * progress).round();
      final index = _chunkIndexForOffset(chunks, targetOffset);
      if (index != lastIndex) {
        final chunk = chunks[index];
        setState(() {
          _setHighlight(
            TextRange(
              start: selectionStart + chunk.start,
              end: selectionStart + chunk.end,
            ),
          );
        });
        lastIndex = index;
      }

      if (progress >= 1.0) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 70));
    }
  }

  int _chunkIndexForOffset(List<TextChunk> chunks, int offset) {
    for (var i = 0; i < chunks.length; i++) {
      if (offset >= chunks[i].start && offset < chunks[i].end) {
        return i;
      }
      if (offset < chunks[i].start) {
        return i == 0 ? 0 : i - 1;
      }
    }
    return chunks.length - 1;
  }

  void _setHighlight(TextRange? range) {
    _highlight = range;
    _textController.highlight = range;
  }

  void _handleSettingsChanged(ReaderSettings settings) {
    final speedChanged = settings.speed != widget.settings.speed;
    _currentPlaybackSpeed = settings.speed;
    widget.onSettingsChanged(settings);
    if (_isPlaying && speedChanged) {
      _applyLiveSpeed(settings.speed);
    }
  }

  void _handleDraftSettingsChanged(ReaderSettings settings) {
    final speedChanged = settings.speed != _draftSettings.speed;
    setState(() => _draftSettings = settings);
    if (_isPlaying && speedChanged) {
      _applyLiveSpeed(settings.speed);
    }
  }

  void _applyLiveSpeed(double speed) {
    _currentPlaybackSpeed = speed;
    unawaited(
      _tts.setSpeed(speed).then((changed) {
        if (!mounted || !_isPlaying) {
          return;
        }
        setState(() {
          _status = changed
              ? 'Speed: ${speed.toStringAsFixed(2)}x'
              : 'Speed changes after playback starts';
        });
      }),
    );
  }

  void _syncTextDirection() {
    final nextDirection = detectTextDirection(_textController.text);
    if (_textController.textDirection == nextDirection) {
      return;
    }
    _textController.textDirection = nextDirection;
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('TTSG'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.record_voice_over), text: 'Reader'),
              Tab(icon: Icon(Icons.tune), text: 'Settings'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _ReaderTab(
              controller: _textController,
              settings: widget.settings,
              highlight: _highlight,
              isPlaying: _isPlaying,
              onSettingsChanged: _handleSettingsChanged,
              onPlay: _play,
              onStop: _stop,
            ),
            _SettingsTab(
              settings: _draftSettings,
              onChanged: _handleDraftSettingsChanged,
              onSave: () {
                widget.onSettingsChanged(_draftSettings);
                setState(() => _status = 'Settings saved');
              },
              onReset: () {
                const defaults = ReaderSettings();
                setState(() => _draftSettings = defaults);
                widget.onSettingsChanged(defaults);
              },
            ),
          ],
        ),
        bottomNavigationBar: Container(
          height: 36,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
          ),
          child: Text(
            _status,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ),
    );
  }
}

class _ReaderTab extends StatelessWidget {
  const _ReaderTab({
    required this.controller,
    required this.settings,
    required this.highlight,
    required this.isPlaying,
    required this.onSettingsChanged,
    required this.onPlay,
    required this.onStop,
  });

  final HighlightingTextController controller;
  final ReaderSettings settings;
  final TextRange? highlight;
  final bool isPlaying;
  final ValueChanged<ReaderSettings> onSettingsChanged;
  final VoidCallback onPlay;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 760;
    final controls = _ControlPanel(
      settings: settings,
      onChanged: onSettingsChanged,
      isPlaying: isPlaying,
      onPlay: onPlay,
      onStop: onStop,
    );
    final editor = _HighlightedEditor(
      controller: controller,
      settings: settings,
      highlight: highlight,
    );

    return Padding(
      padding: const EdgeInsets.all(12),
      child: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 260, child: controls),
                const SizedBox(width: 12),
                Expanded(child: editor),
              ],
            )
          : Column(
              children: [
                controls,
                const SizedBox(height: 12),
                Expanded(child: editor),
              ],
            ),
    );
  }
}

class _ControlPanel extends StatelessWidget {
  const _ControlPanel({
    required this.settings,
    required this.onChanged,
    required this.isPlaying,
    required this.onPlay,
    required this.onStop,
  });

  final ReaderSettings settings;
  final ValueChanged<ReaderSettings> onChanged;
  final bool isPlaying;
  final VoidCallback onPlay;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return ListView(
      shrinkWrap: true,
      children: [
        _DropdownField<ReaderLanguage>(
          label: 'Language',
          value: settings.language,
          values: ReaderLanguage.values,
          text: (value) => value.label,
          onChanged: (language) =>
              onChanged(settings.copyWith(language: language)),
        ),
        _DropdownField<String>(
          label: 'Voice',
          value: settings.voice,
          values: settings.language.voices,
          text: (value) => value,
          onChanged: (voice) => onChanged(settings.copyWith(voice: voice)),
        ),
        _DropdownField<ChunkMode>(
          label: 'Highlight',
          value: settings.chunkMode,
          values: ChunkMode.values,
          text: (value) => value.label,
          onChanged: (mode) => onChanged(settings.copyWith(chunkMode: mode)),
        ),
        _DropdownField<ReaderTheme>(
          label: 'Theme',
          value: settings.theme,
          values: ReaderTheme.values,
          text: (value) => value.label,
          onChanged: (theme) => onChanged(settings.copyWith(theme: theme)),
        ),
        const SizedBox(height: 6),
        _SliderField(
          label: 'Font',
          value: settings.fontSize,
          min: 10,
          max: 42,
          divisions: 32,
          suffix: 'pt',
          onChanged: (value) => onChanged(settings.copyWith(fontSize: value)),
        ),
        _SliderField(
          label: 'Speed',
          value: settings.speed,
          min: 0.5,
          max: 2,
          divisions: 30,
          suffix: 'x',
          onChanged: (value) => onChanged(settings.copyWith(speed: value)),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: isPlaying ? null : onPlay,
          icon: const Icon(Icons.play_arrow),
          label: const Text('Play'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: isPlaying ? onStop : null,
          icon: const Icon(Icons.stop),
          label: const Text('Stop'),
        ),
      ],
    );
  }
}

class _HighlightedEditor extends StatelessWidget {
  const _HighlightedEditor({
    required this.controller,
    required this.settings,
    required this.highlight,
  });

  final HighlightingTextController controller;
  final ReaderSettings settings;
  final TextRange? highlight;

  @override
  Widget build(BuildContext context) {
    final textStyle = TextStyle(fontSize: settings.fontSize, height: 1.5);
    controller.highlightColor = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xff8a6f22)
        : const Color(0xffffee7a);

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: TextField(
        controller: controller,
        expands: true,
        maxLines: null,
        minLines: null,
        textDirection: controller.textDirection,
        textAlign: TextAlign.start,
        textAlignVertical: TextAlignVertical.top,
        style: textStyle,
        decoration: const InputDecoration(
          border: InputBorder.none,
          contentPadding: EdgeInsets.all(16),
        ),
      ),
    );
  }
}

class _SettingsTab extends StatelessWidget {
  const _SettingsTab({
    required this.settings,
    required this.onChanged,
    required this.onSave,
    required this.onReset,
  });

  final ReaderSettings settings;
  final ValueChanged<ReaderSettings> onChanged;
  final VoidCallback onSave;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DropdownField<ReaderLanguage>(
                label: 'Default language',
                value: settings.language,
                values: ReaderLanguage.values,
                text: (value) => value.label,
                onChanged: (language) =>
                    onChanged(settings.copyWith(language: language)),
              ),
              _DropdownField<String>(
                label: 'Default voice',
                value: settings.voice,
                values: settings.language.voices,
                text: (value) => value,
                onChanged: (voice) =>
                    onChanged(settings.copyWith(voice: voice)),
              ),
              _DropdownField<ChunkMode>(
                label: 'Default highlight',
                value: settings.chunkMode,
                values: ChunkMode.values,
                text: (value) => value.label,
                onChanged: (mode) =>
                    onChanged(settings.copyWith(chunkMode: mode)),
              ),
              _DropdownField<ReaderTheme>(
                label: 'Default theme',
                value: settings.theme,
                values: ReaderTheme.values,
                text: (value) => value.label,
                onChanged: (theme) =>
                    onChanged(settings.copyWith(theme: theme)),
              ),
              _SliderField(
                label: 'Default font',
                value: settings.fontSize,
                min: 10,
                max: 42,
                divisions: 32,
                suffix: 'pt',
                onChanged: (value) =>
                    onChanged(settings.copyWith(fontSize: value)),
              ),
              _SliderField(
                label: 'Default speed',
                value: settings.speed,
                min: 0.5,
                max: 2,
                divisions: 30,
                suffix: 'x',
                onChanged: (value) =>
                    onChanged(settings.copyWith(speed: value)),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: onSave,
                    icon: const Icon(Icons.save),
                    label: const Text('Apply & Save'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onReset,
                    icon: const Icon(Icons.restore),
                    label: const Text('Reset'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DropdownField<T> extends StatelessWidget {
  const _DropdownField({
    required this.label,
    required this.value,
    required this.values,
    required this.text,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<T> values;
  final String Function(T value) text;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<T>(
        initialValue: value,
        isExpanded: true,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
        ).copyWith(labelText: label),
        items: [
          for (final item in values)
            DropdownMenuItem<T>(value: item, child: Text(text(item))),
        ],
        onChanged: (value) {
          if (value != null) {
            onChanged(value);
          }
        },
      ),
    );
  }
}

class _SliderField extends StatelessWidget {
  const _SliderField({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.suffix,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String suffix;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label: ${value.toStringAsFixed(suffix == 'x' ? 2 : 0)}$suffix'),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class TtsEngine {
  static const _channel = MethodChannel('ttsg/native_tts');
  var _stopped = false;
  Process? _linuxProcess;

  Future<void> speak(
    String text, {
    required ReaderLanguage language,
    required String voice,
    required double speed,
    VoidCallback? onPlaybackStarted,
  }) async {
    _stopped = false;
    if (defaultTargetPlatform == TargetPlatform.android) {
      onPlaybackStarted?.call();
      await _channel.invokeMethod<void>('speak', {
        'text': text,
        'locale': language.locale,
        'voice': voice,
        'speed': speed,
      });
      return;
    }
    if (Platform.isLinux) {
      await _speakLinux(
        text,
        voice: voice,
        speed: speed,
        onPlaybackStarted: onPlaybackStarted,
      );
      return;
    }
    throw UnsupportedError('TTS is implemented for Android and Linux desktop.');
  }

  Future<void> stop() async {
    _stopped = true;
    if (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.linux) {
      await _channel.invokeMethod<void>('stop');
    }
    final process = _linuxProcess;
    if (process != null) {
      process.kill();
      _linuxProcess = null;
    }
  }

  Future<bool> setSpeed(double speed) async {
    final nextSpeed = speed.clamp(0.5, 2).toDouble();
    if (defaultTargetPlatform == TargetPlatform.android) {
      await _channel.invokeMethod<void>('setSpeed', {'speed': nextSpeed});
      return true;
    }
    if (Platform.isLinux) {
      final changed = await _channel.invokeMethod<bool>('setSpeed', {
        'speed': nextSpeed,
      });
      return changed ?? false;
    }
    return false;
  }

  Future<void> _speakLinux(
    String text, {
    required String voice,
    required double speed,
    VoidCallback? onPlaybackStarted,
  }) async {
    final python = await _findExecutable('python3');
    if (python == null) {
      throw StateError('edge-tts needs python3 on Linux.');
    }

    final worker = File('${Directory.current.path}/tts_worker.py');
    if (!await worker.exists()) {
      throw StateError('tts_worker.py was not found next to the app project.');
    }

    final audioFile = File(
      '${Directory.systemTemp.path}/ttsg_${DateTime.now().microsecondsSinceEpoch}.mp3',
    );

    _linuxProcess = await Process.start(python, [
      worker.path,
      '--voice',
      voice,
      '--text',
      text,
      '--out',
      audioFile.path,
      '--speed',
      '1.00',
    ]);
    final synthCode = await _linuxProcess!.exitCode;
    _linuxProcess = null;
    if (synthCode != 0) {
      if (_stopped) {
        return;
      }
      throw StateError(
        'edge-tts failed. Run: python3 -m pip install -r requirements.txt',
      );
    }

    if (_stopped) {
      return;
    }

    onPlaybackStarted?.call();
    try {
      await _channel.invokeMethod<void>('playAudio', {
        'path': audioFile.path,
        'speed': speed,
      });
    } finally {
      unawaited(audioFile.delete().catchError((_) => audioFile));
    }
  }

  Future<String?> _findExecutable(String name) async {
    final result = await Process.run('which', [name]);
    if (result.exitCode != 0) {
      return null;
    }
    final path = result.stdout.toString().trim();
    return path.isEmpty ? null : path;
  }
}

class SettingsStore {
  static const _channel = MethodChannel('ttsg/native_tts');

  static Future<ReaderSettings> load() async {
    try {
      final file = await _settingsFile();
      if (!await file.exists()) {
        return const ReaderSettings();
      }
      final json = jsonDecode(await file.readAsString());
      if (json is Map<String, Object?>) {
        return ReaderSettings.fromJson(json);
      }
    } on Object {
      return const ReaderSettings();
    }
    return const ReaderSettings();
  }

  static Future<void> save(ReaderSettings settings) async {
    final file = await _settingsFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(settings.toJson()),
    );
  }

  static Future<File> _settingsFile() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final dir = await _channel.invokeMethod<String>('configDirectory');
      if (dir != null && dir.isNotEmpty) {
        return File('$dir/settings.json');
      }
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return File('$home/.config/ttsg/settings.json');
    }
    return File('${Directory.systemTemp.path}/ttsg/settings.json');
  }
}

List<TextChunk> splitIntoChunks(String text, ChunkMode mode) {
  final matches = switch (mode) {
    ChunkMode.paragraph => RegExp(
      r'\S(?:.|\n)*?(?=\n\s*\n|$)',
    ).allMatches(text),
    ChunkMode.word => RegExp(r'\S+').allMatches(text),
    ChunkMode.sentence => RegExp(
      r'\S[^.!?؟。\n]*(?:[.!?؟。]+|$)',
    ).allMatches(text),
  };
  final chunks = <TextChunk>[];
  for (final match in matches) {
    final value = match.group(0);
    if (value == null || value.trim().isEmpty) {
      continue;
    }
    chunks.add(TextChunk(value, match.start, match.end));
  }
  if (chunks.isEmpty && text.trim().isNotEmpty) {
    chunks.add(TextChunk(text, 0, text.length));
  }
  return chunks;
}
