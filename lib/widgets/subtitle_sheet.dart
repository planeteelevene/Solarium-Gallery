import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import 'file_browser_dialog.dart';
import 'sample_artwork.dart';

class SubtitleSettings extends ChangeNotifier {
  SubtitleSettings._();
  static final SubtitleSettings instance = SubtitleSettings._();

  static const builtInFonts = <String, String?>{
    'Default': null,
    'Sans': 'sans-serif',
    'Sans medium': 'sans-serif-medium',
    'Condensed': 'sans-serif-condensed',
    'Serif': 'serif',
    'Mono': 'monospace',
    'Casual': 'casual',
    'Cursive': 'cursive',
  };

  String? fontFamily;
  double fontSize = 18;
  final Map<String, String> customFonts = {}; // family -> file path
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    fontFamily = prefs.getString('subtitle.font');
    fontSize = prefs.getDouble('subtitle.size') ?? 18;
    for (final path in prefs.getStringList('subtitle.customFonts') ?? []) {
      await _registerFont(path);
    }
    notifyListeners();
  }

  Future<String?> _registerFont(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final name = path.split('/').last.replaceAll(RegExp(r'\.[^.]+$'), '');
      final family = 'Custom $name';
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(await file.readAsBytes())));
      await loader.load();
      customFonts[family] = path;
      return family;
    } catch (_) {
      return null;
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    if (fontFamily == null) {
      await prefs.remove('subtitle.font');
    } else {
      await prefs.setString('subtitle.font', fontFamily!);
    }
    await prefs.setDouble('subtitle.size', fontSize);
    await prefs.setStringList(
      'subtitle.customFonts',
      customFonts.values.toList(),
    );
  }

  void setFont(String? family) {
    fontFamily = family;
    notifyListeners();
    _save();
  }

  void setSize(double size) {
    fontSize = size;
    notifyListeners();
    _save();
  }

  Future<bool> addFontFile(String path) async {
    final lower = path.toLowerCase();
    if (!lower.endsWith('.ttf') && !lower.endsWith('.otf')) return false;
    // Copy into app storage so the font survives cache cleanup.
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/fonts',
    );
    await dir.create(recursive: true);
    final copy = await File(path).copy('${dir.path}/${path.split('/').last}');
    final family = await _registerFont(copy.path);
    if (family == null) return false;
    fontFamily = family;
    notifyListeners();
    await _save();
    return true;
  }

  static Future<List<String>> findSidecars(String? videoPath) async {
    if (videoPath == null) return const [];
    final video = File(videoPath);
    final name = video.uri.pathSegments.last;
    final base = name.contains('.')
        ? name.substring(0, name.lastIndexOf('.'))
        : name;
    final dirs = <String>{
      video.parent.path,
      '/storage/emulated/0/Download',
      '/storage/emulated/0/Download/Subtitles',
      '/storage/emulated/0/Subtitles',
      '/storage/emulated/0/Movies',
    };
    final found = <String>[];
    for (final d in dirs) {
      try {
        final dir = Directory(d);
        if (!await dir.exists()) continue;
        await for (final e in dir.list(followLinks: false)) {
          if (e is! File) continue;
          final n = e.uri.pathSegments.last.toLowerCase();
          if ((n.endsWith('.srt') ||
                  n.endsWith('.vtt') ||
                  n.endsWith('.ass') ||
                  n.endsWith('.ssa')) &&
              n.startsWith(base.toLowerCase())) {
            found.add(e.path);
          }
        }
      } catch (_) {}
    }
    return found;
  }

  static Future<ClosedCaptionFile> parse(String path) async {
    final bytes = await File(path).readAsBytes();
    String text;
    try {
      text = utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      text = latin1.decode(bytes, allowInvalid: true);
    }
    // Strip UTF-8 BOM and normalise line endings so parsers never drop cue 1.
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lower = path.toLowerCase();
    if (lower.endsWith('.ass') || lower.endsWith('.ssa')) {
      return _parseAssSubtitles(text);
    }
    if (lower.endsWith('.vtt')) {
      final vtt = WebVTTCaptionFile(text);
      if (vtt.captions.isNotEmpty) return vtt;
    }
    final srt = SubRipCaptionFile(text);
    if (srt.captions.isNotEmpty) return srt;
    return _parseForgivingSrt(text);
  }

  static ClosedCaptionFile _parseAssSubtitles(String text) {
    final captions = <Caption>[];
    var idx = 1;
    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
      if (!line.startsWith('Dialogue:')) continue;
      // Format: Dialogue: Layer,Start,End,Style,Name,MarginL,MarginR,MarginV,Effect,Text
      final body = line.substring('Dialogue:'.length).trim();
      final parts = <String>[];
      var start = 0;
      for (var i = 0; i < 9; i++) {
        final comma = body.indexOf(',', start);
        if (comma < 0) break;
        parts.add(body.substring(start, comma).trim());
        start = comma + 1;
      }
      if (parts.length < 9) continue;
      final cueStart = _parseAssTime(parts[1]);
      final cueEnd = _parseAssTime(parts[2]);
      if (cueStart == null || cueEnd == null || cueEnd <= cueStart) continue;
      final cueText = body
          .substring(start)
          .replaceAll(RegExp(r'\{[^}]*\}'), '')
          .replaceAll(r'\N', '\n')
          .replaceAll(r'\n', '\n')
          .replaceAll(r'\h', ' ')
          .trim();
      if (cueText.isEmpty) continue;
      captions.add(
        Caption(number: idx++, start: cueStart, end: cueEnd, text: cueText),
      );
    }
    captions.sort((a, b) => a.start.compareTo(b.start));
    return _SolariumCaptionFile(captions);
  }

  static Duration? _parseAssTime(String raw) {
    final m = RegExp(r'^(\d+):(\d{2}):(\d{2})[.,](\d{1,3})$').firstMatch(raw);
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    final sec = int.parse(m.group(3)!);
    final fracRaw = m.group(4)!;
    final ms = fracRaw.length == 2
        ? int.parse(fracRaw) * 10
        : fracRaw.length == 1
        ? int.parse(fracRaw) * 100
        : int.parse(fracRaw);
    return Duration(hours: h, minutes: min, seconds: sec, milliseconds: ms);
  }

  static ClosedCaptionFile _parseForgivingSrt(String text) {
    final captions = <Caption>[];
    final timeLineRe = RegExp(
      r'(\d{1,2}:\d{2}:\d{2}[.,]\d{1,3})\s*-->\s*(\d{1,2}:\d{2}:\d{2}[.,]\d{1,3})',
    );
    final lines = text.split('\n');
    var i = 0;
    var idx = 1;
    while (i < lines.length) {
      final m = timeLineRe.firstMatch(lines[i].trim());
      if (m == null) {
        i++;
        continue;
      }
      final start = _parseAssTime(m.group(1)!);
      final end = _parseAssTime(m.group(2)!);
      i++;
      final buf = <String>[];
      while (i < lines.length && lines[i].trim().isNotEmpty) {
        buf.add(lines[i].trim().replaceAll(RegExp(r'<[^>]*>'), ''));
        i++;
      }
      if (start != null && end != null && end > start && buf.isNotEmpty) {
        captions.add(
          Caption(
            number: idx++,
            start: start,
            end: end,
            text: buf.join('\n'),
          ),
        );
      }
    }
    return _SolariumCaptionFile(captions);
  }

  TextStyle captionStyle() => TextStyle(
    color: Colors.white,
    fontSize: fontSize,
    fontFamily: fontFamily,
    fontWeight: FontWeight.w600,
    height: 1.25,
    shadows: const [
      Shadow(blurRadius: 4, color: Colors.black),
      Shadow(blurRadius: 2, color: Colors.black),
    ],
  );
}

Future<void> showSubtitleSheet({
  required BuildContext context,
  required GalleryController ctrl,
  bool fonts = false,
  required SolariumPalette palette,
  required Future<String?> Function() videoPath,
  required String? currentPath,
  required Future<void> Function(String? path) onSelect,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: palette.menuSurface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _SubtitleSheet(
      ctrl: ctrl,
      fonts: fonts,
      palette: palette,
      videoPath: videoPath,
      currentPath: currentPath,
      onSelect: onSelect,
    ),
  );
}

class _SubtitleSheet extends StatefulWidget {
  const _SubtitleSheet({
    required this.ctrl,
    required this.fonts,
    required this.palette,
    required this.videoPath,
    required this.currentPath,
    required this.onSelect,
  });
  final GalleryController ctrl;
  final bool fonts;
  final SolariumPalette palette;
  final Future<String?> Function() videoPath;
  final String? currentPath;
  final Future<void> Function(String? path) onSelect;

  @override
  State<_SubtitleSheet> createState() => _SubtitleSheetState();
}

class _SubtitleSheetState extends State<_SubtitleSheet> {
  final _settings = SubtitleSettings.instance;
  List<String>? _found;
  String? _current;
  bool _searching = true;

  @override
  void initState() {
    super.initState();
    _current = widget.currentPath;
    _settings.addListener(_refresh);
    _search();
  }

  @override
  void dispose() {
    _settings.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _search() async {
    setState(() => _searching = true);
    await _settings.load();
    final found = await SubtitleSettings.findSidecars(await widget.videoPath());
    if (!mounted) return;
    setState(() {
      _found = found;
      _searching = false;
    });
  }

  Future<void> _select(String? path) async {
    await widget.onSelect(path);
    if (mounted) setState(() => _current = path);
  }

  Future<void> _browse() async {
    final path = await pickFileInApp(
      context: context,
      ctrl: widget.ctrl,
      palette: widget.palette,
      title: 'Choose subtitle file',
      extensions: const ['.srt', '.vtt', '.ass', '.ssa'],
      startCandidates: const [
        '/storage/emulated/0/Subtitles',
        '/storage/emulated/0/Download/Subtitles',
      ],
      extraRoots: const [
        '/storage/emulated/0/Subtitles',
        '/storage/emulated/0/Download/Subtitles',
      ],
    );
    if (path != null) await _select(path);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final label = TextStyle(
      color: p.textSecondary,
      fontWeight: FontWeight.w800,
      fontSize: 12,
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          children: [
            if (!widget.fonts) ...[
            Text('SUBTITLES', style: label),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.subtitles_off_rounded),
              title: const Text('Off'),
              trailing: _current == null
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => _select(null),
            ),
            if (_searching)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Center(
                  child: SolariumExpressiveLoader(
                    size: 34,
                    contained: true,
                    color: widget.palette.accentSoftText,
                  ),
                ),
              ),
            for (final path in _found ?? const <String>[])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.subtitles_rounded),
                title: Text(
                  path.split('/').last,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: const Text('Found on device'),
                trailing: _current == path
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => _select(path),
              ),
            if (!_searching && (_found?.isEmpty ?? true))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'No matching .srt/.vtt found next to this video or in Download/Subtitles.',
                  style: TextStyle(color: p.textSecondary),
                ),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.folder_open_rounded),
              title: const Text('Browse for subtitle file…'),
              onTap: _browse,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.refresh_rounded),
              title: const Text('Search again'),
              onTap: _search,
            ),
            ],
            if (widget.fonts) ...[
            Text('FONT', style: label),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in SubtitleSettings.builtInFonts.entries)
                  ChoiceChip(
                    label: Text(e.key, style: TextStyle(fontFamily: e.value)),
                    selected: _settings.fontFamily == e.value,
                    onSelected: (_) => _settings.setFont(e.value),
                  ),
                for (final family in _settings.customFonts.keys)
                  ChoiceChip(
                    label: Text(
                      family.replaceFirst('Custom ', ''),
                      style: TextStyle(fontFamily: family),
                    ),
                    selected: _settings.fontFamily == family,
                    onSelected: (_) => _settings.setFont(family),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add font file'),
                  onPressed: () async {
                    final path = await pickFileInApp(
                      context: context,
                      ctrl: widget.ctrl,
                      palette: p,
                      title: 'Choose font file',
                      extensions: const ['.ttf', '.otf'],
                      startCandidates: const [
                        '/storage/emulated/0/Fonts',
                        '/storage/emulated/0/Download/Fonts',
                      ],
                      extraRoots: const [
                        '/storage/emulated/0/Fonts',
                        '/storage/emulated/0/Download/Fonts',
                      ],
                    );
                    if (path == null) return;
                    final ok = await _settings.addFontFile(path);
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(
                          content: Text('Choose a .ttf or .otf font'),
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text('Size', style: TextStyle(color: p.textSecondary)),
                Expanded(
                  child: Slider(
                    min: 12,
                    max: 36,
                    value: _settings.fontSize.clamp(12, 36),
                    onChanged: _settings.setSize,
                  ),
                ),
              ],
            ),
            Center(
              child: Text(
                'Sample subtitle text',
                style: _settings.captionStyle().copyWith(
                  color: p.textPrimary,
                  shadows: const [],
                ),
              ),
            ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SolariumCaptionFile extends ClosedCaptionFile {
  _SolariumCaptionFile(this._captions);
  final List<Caption> _captions;

  @override
  List<Caption> get captions => _captions;
}
