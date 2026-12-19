import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/file_browser_dialog.dart';
import '../widgets/sample_artwork.dart';
import '../widgets/selection_bars.dart';

enum _EditorCategory {
  tune('Tune'),
  clipper('Cutout'),
  effects('Effects'),
  filters('Filters'),
  colour('Colour'),
  markup('Markup'),
  heal('Heal');

  const _EditorCategory(this.label);
  final String label;
}

enum _LightingTool {
  brightness('Brightness', Icons.brightness_low_rounded, -1.0, 1.0),
  tone('Tone', Icons.tonality_rounded, -1.0, 1.0),
  contrast('Contrast', Icons.contrast_rounded, -1.0, 1.0),
  blackpoint('Blackpoint', Icons.circle_rounded, -1.0, 1.0),
  whitepoint('Whitepoint', Icons.circle_outlined, -1.0, 1.0),
  highlights('Highlights', Icons.layers_outlined, -1.0, 1.0),
  shadows('Shadows', Icons.cloud_outlined, -1.0, 1.0),
  vignette('Vignette', Icons.vignette_rounded, 0.0, 1.0);

  const _LightingTool(this.label, this.icon, this.min, this.max);
  final String label;
  final IconData icon;
  final double min;
  final double max;
}

enum _ColourTool {
  saturation('Saturation', Icons.water_drop_outlined, -1.0, 1.0),
  warmth('Warmth', Icons.wb_sunny_outlined, -1.0, 1.0),
  tint('Tint', Icons.colorize_rounded, -1.0, 1.0),
  hue('Hue', Icons.palette_outlined, -1.0, 1.0);

  const _ColourTool(this.label, this.icon, this.min, this.max);
  final String label;
  final IconData icon;
  final double min;
  final double max;
}

enum _EffectTool {
  fade('Fade', Icons.blur_linear_rounded),
  blur('Blur', Icons.blur_on_rounded),
  sharpen('Sharpen', Icons.change_history_rounded),
  denoise('Denoise', Icons.grain_rounded),
  dehaze('Dehaze', Icons.dehaze_rounded),
  ambiance('Ambiance', Icons.auto_fix_high_rounded);

  const _EffectTool(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum _HslChannel {
  red('Red', Color(0xFFE53935), 0.0),
  orange('Orange', Color(0xFFFB8C00), 30.0),
  yellow('Yellow', Color(0xFFFDD835), 60.0),
  green('Green', Color(0xFF43A047), 120.0),
  aqua('Aqua', Color(0xFF00ACC1), 180.0),
  blue('Blue', Color(0xFF1E88E5), 240.0),
  purple('Purple', Color(0xFF8E24AA), 280.0),
  magenta('Magenta', Color(0xFFD81B60), 320.0);

  const _HslChannel(this.label, this.swatch, this.centerHue);
  final String label;
  final Color swatch;
  final double centerHue;
}

class _HslAdjustment {
  const _HslAdjustment({
    this.hue = 0.0,
    this.saturation = 0.0,
    this.lightness = 0.0,
  });

  final double hue;
  final double saturation;
  final double lightness;

  bool get isNeutral =>
      hue.abs() <= 0.005 &&
      saturation.abs() <= 0.005 &&
      lightness.abs() <= 0.005;

  _HslAdjustment copyWith({
    double? hue,
    double? saturation,
    double? lightness,
  }) => _HslAdjustment(
    hue: hue ?? this.hue,
    saturation: saturation ?? this.saturation,
    lightness: lightness ?? this.lightness,
  );
}

enum _ToneZone {
  shadows('Shadows'),
  midtones('Midtones'),
  highlights('Highlights');

  const _ToneZone(this.label);
  final String label;
}

class _SplitToneZoneValues {
  const _SplitToneZoneValues({this.hue = 0.0, this.intensity = 0.0});
  final double hue;
  final double intensity;

  bool get isNeutral => intensity <= 0.005;

  _SplitToneZoneValues copyWith({double? hue, double? intensity}) =>
      _SplitToneZoneValues(
        hue: hue ?? this.hue,
        intensity: intensity ?? this.intensity,
      );
}

class _TextOverlay {
  _TextOverlay({
    required this.id,
    required this.text,
    this.position = const Offset(0.5, 0.5),
    this.fontSize = 0.08,
    this.rotation = 0.0,
    this.color = Colors.white,
    this.fontFamily,
  });

  final String id;
  String text;
  Offset position;
  double fontSize;
  double rotation;
  Color color;
  String? fontFamily;

  _TextOverlay copy() => _TextOverlay(
    id: id,
    text: text,
    position: position,
    fontSize: fontSize,
    rotation: rotation,
    color: color,
    fontFamily: fontFamily,
  );
}

const List<(String label, String? family)> _bundledEditorFonts = [
  ('Default', null),
  ('Serif', 'serif'),
  ('Mono', 'monospace'),
  ('Cursive', 'cursive'),
  ('Condensed', 'sans-serif-condensed'),
];

class _StickerLayer {
  _StickerLayer({
    required this.id,
    required this.image,
    required this.pngBytes,
    this.position = const Offset(0.5, 0.5),
    this.scale = 0.55,
  });

  final String id;
  final ui.Image image;
  final Uint8List pngBytes;
  Offset position;
  double scale;

  _StickerLayer copy() => _StickerLayer(
    id: id,
    image: image,
    pngBytes: pngBytes,
    position: position,
    scale: scale,
  );
}

class _EditSnapshot {
  const _EditSnapshot({
    required this.quarterTurns,
    required this.flipHorizontal,
    required this.aspect,
    required this.cropRect,
    required this.lighting,
    required this.colour,
    required this.effects,
    required this.hsl,
    required this.splitTone,
    required this.splitBalance,
    required this.filterIdx,
    required this.filterStrength,
    required this.strokes,
    required this.healStrokes,
    required this.textOverlays,
    required this.stickerLayers,
  });

  final int quarterTurns;
  final bool flipHorizontal;
  final _CropAspectPreset aspect;
  final Rect cropRect;
  final Map<_LightingTool, double> lighting;
  final Map<_ColourTool, double> colour;
  final Map<_EffectTool, double> effects;
  final Map<_HslChannel, _HslAdjustment> hsl;
  final Map<_ToneZone, _SplitToneZoneValues> splitTone;
  final double splitBalance;
  final int filterIdx;
  final double filterStrength;
  final List<_Stroke> strokes;
  final List<_Stroke> healStrokes;
  final List<_TextOverlay> textOverlays;
  final List<_StickerLayer> stickerLayers;
}

class _ToolSpec {
  const _ToolSpec(
    this.id,
    this.label,
    this.icon,
    this.value,
    this.min,
    this.max,
    this.set,
  );
  final String id;
  final String label;
  final IconData icon;
  final double value;
  final double min;
  final double max;
  final void Function(double) set;
}

class _Stroke {
  _Stroke(this.color, this.width) : points = [];
  final Color color;
  final double width;
  final List<Offset> points;
}

class _FilterPreset {
  const _FilterPreset(this.name, this.matrix);
  final String name;
  final List<double> matrix;
}

const List<double> _identityM = [
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0,
  0, 0, 1, 0, 0,
  0, 0, 0, 1, 0,
];

/// Applies [a] first, then [b].
List<double> _mulM(List<double> b, List<double> a) {
  final o = List<double>.filled(20, 0);
  for (var r = 0; r < 4; r++) {
    for (var c = 0; c < 5; c++) {
      var sum = 0.0;
      for (var k = 0; k < 4; k++) {
        sum += b[r * 5 + k] * a[k * 5 + c];
      }
      if (c == 4) sum += b[r * 5 + 4];
      o[r * 5 + c] = sum;
    }
  }
  return o;
}

List<double> _lerpM(List<double> a, List<double> b, double t) => [
  for (var i = 0; i < 20; i++) a[i] + (b[i] - a[i]) * t,
];

List<double> _satM(double s) => [
  0.2126 * (1 - s) + s, 0.7152 * (1 - s), 0.0722 * (1 - s), 0, 0, //
  0.2126 * (1 - s), 0.7152 * (1 - s) + s, 0.0722 * (1 - s), 0, 0,
  0.2126 * (1 - s), 0.7152 * (1 - s), 0.0722 * (1 - s) + s, 0, 0,
  0, 0, 0, 1, 0,
];

List<double> _chanM(
  double rs,
  double gs,
  double bs,
  double ro,
  double go,
  double bo,
) => [
  rs, 0, 0, 0, ro, //
  0, gs, 0, 0, go,
  0, 0, bs, 0, bo,
  0, 0, 0, 1, 0,
];

List<double> _contrastM(double c) =>
    _chanM(c, c, c, (1 - c) * 127.5, (1 - c) * 127.5, (1 - c) * 127.5);

List<double> _hueM(double deg) {
  final r = deg * math.pi / 180.0;
  final c = math.cos(r);
  final n = math.sin(r);
  return [
    0.213 + c * 0.787 - n * 0.213, 0.715 - c * 0.715 - n * 0.715,
    0.072 - c * 0.072 + n * 0.928, 0, 0, //
    0.213 - c * 0.213 + n * 0.143, 0.715 + c * 0.285 + n * 0.140,
    0.072 - c * 0.072 - n * 0.283, 0, 0,
    0.213 - c * 0.213 - n * 0.787, 0.715 - c * 0.715 + n * 0.715,
    0.072 + c * 0.928 + n * 0.072, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

final List<_FilterPreset> _filterPresets = [
  const _FilterPreset('Original', _identityM),
  _FilterPreset('Vivid', _mulM(_contrastM(1.1), _satM(1.45))),
  _FilterPreset('Warm', _chanM(1.08, 1.0, 0.9, 12, 4, -12)),
  _FilterPreset('Cool', _chanM(0.92, 1.0, 1.08, -12, 0, 14)),
  _FilterPreset('Mono', _satM(0)),
  _FilterPreset('Noir', _mulM(_contrastM(1.4), _satM(0))),
  const _FilterPreset('Sepia', [
    0.393, 0.769, 0.189, 0, 0, //
    0.349, 0.686, 0.168, 0, 0,
    0.272, 0.534, 0.131, 0, 0,
    0, 0, 0, 1, 0,
  ]),
  _FilterPreset('Fade', _mulM(_satM(0.8), _chanM(0.88, 0.88, 0.88, 30, 30, 30))),
  _FilterPreset('Dramatic', _mulM(_contrastM(1.3), _satM(1.2))),
  _FilterPreset('Sunset', _chanM(1.12, 0.98, 0.86, 18, 4, -10)),
];

const List<Color> _penColors = [
  Colors.white,
  Colors.black,
  Color(0xFFFF4D4D),
  Color(0xFFFFB020),
  Color(0xFFFFE94D),
  Color(0xFF4DDB6A),
  Color(0xFF4DA6FF),
  Color(0xFFB76BFF),
];

enum _CropAspectPreset {
  free('Free', null),
  square('1:1', 1.0),
  fourThree('4:3', 4 / 3),
  threeFour('3:4', 3 / 4),
  sixteenNine('16:9', 16 / 9),
  nineSixteen('9:16', 9 / 16);

  const _CropAspectPreset(this.label, this.ratio);
  final String label;
  final double? ratio;
}

enum _CropDragTarget {
  none,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
  top,
  bottom,
  left,
  right,
  move,
}

class CropEditorScreen extends StatefulWidget {
  const CropEditorScreen({
    super.key,
    required this.controller,
    required this.item,
  });

  final GalleryController controller;
  final MediaItem item;

  @override
  State<CropEditorScreen> createState() => _CropEditorScreenState();
}

class _CropEditorScreenState extends State<CropEditorScreen> {
  static const Color _handleColor = Color(0xFFD8D0F0);
  static const double _minCropSize = 0.08;

  ui.Image? _decodedImage;
  Uint8List? _sourceBytes;
  bool _loading = true;
  bool _saving = false;
  bool _showGrid = true;
  bool _cropMode = false;
  int _quarterTurns = 0;
  bool _flipHorizontal = false;
  _CropAspectPreset _aspect = _CropAspectPreset.free;
  _EditorCategory _category = _EditorCategory.tune;
  String? _activeId;
  final Map<_ColourTool, double> _colour = {
    for (final t in _ColourTool.values) t: 0.0,
  };
  final Map<_EffectTool, double> _effects = {
    for (final t in _EffectTool.values) t: 0.0,
  };
  final Map<_HslChannel, _HslAdjustment> _hsl = {
    for (final c in _HslChannel.values) c: const _HslAdjustment(),
  };
  _HslChannel _activeHslChannel = _HslChannel.red;
  final Map<_ToneZone, _SplitToneZoneValues> _splitTone = {
    for (final z in _ToneZone.values) z: const _SplitToneZoneValues(),
  };
  _ToneZone _activeToneZone = _ToneZone.shadows;
  double _splitBalance = 0.0;
  final List<_TextOverlay> _textOverlays = [];
  String? _selectedTextId;
  String? _draggingTextId;
  Offset _textDragOffset = Offset.zero;
  final Map<String, String> _customFonts = {};
  int _nextTextId = 1;
  int _filterIdx = 0;
  double _filterStrength = 1.0;
  final List<_Stroke> _strokes = [];
  final List<_Stroke> _healStrokes = [];
  double _healBrushSize = 0.035;
  final List<_StickerLayer> _stickerLayers = [];
  String? _selectedStickerId;
  String? _draggingStickerId;
  Offset _stickerDragOffset = Offset.zero;
  int _nextStickerId = 1;
  bool _segmenting = false;
  double _clipTolerance = 0.24;
  Uint8List? _clipCutoutBytes;
  ui.Image? _clipCutoutImage;
  List<Offset> _clipOutlineNorm = const [];
  Rect? _clipBoundsNorm;
  Offset? _lastClipSeed;
  Color _penColor = Colors.white;
  double _penWidth = 0.008;
  final Map<_LightingTool, double> _lighting = {
    for (final tool in _LightingTool.values) tool: 0.0,
  };
  static const int _maxHistory = 40;
  final List<_EditSnapshot> _undoStack = [];
  final List<_EditSnapshot> _redoStack = [];
  _EditSnapshot? _pendingDragSnapshot;
  bool _pendingDragChanged = false;

  /// Normalized crop rect in displayed (post-rotate/flip) image space (0..1).
  Rect _cropRect = const Rect.fromLTWH(0, 0, 1, 1);
  _CropDragTarget _dragTarget = _CropDragTarget.none;
  Rect _dragStartRect = const Rect.fromLTWH(0, 0, 1, 1);
  Offset _dragStartLocal = Offset.zero;

  bool get _hasLightingChanges => _lighting.values.any((v) => v.abs() > 0.005);

  double _effectValue(_EffectTool t) => _effects[t] ?? 0.0;

  ui.Image? _sharpPreview;
  int _sharpToken = 0;

  bool get _hasHslChanges => _hsl.values.any((a) => !a.isNeutral);
  bool get _hasSplitToneChanges => _splitTone.values.any((v) => !v.isNeutral);

  _EditSnapshot _captureSnapshot() => _EditSnapshot(
    quarterTurns: _quarterTurns,
    flipHorizontal: _flipHorizontal,
    aspect: _aspect,
    cropRect: _cropRect,
    lighting: Map<_LightingTool, double>.from(_lighting),
    colour: Map<_ColourTool, double>.from(_colour),
    effects: Map<_EffectTool, double>.from(_effects),
    hsl: Map<_HslChannel, _HslAdjustment>.from(_hsl),
    splitTone: Map<_ToneZone, _SplitToneZoneValues>.from(_splitTone),
    splitBalance: _splitBalance,
    filterIdx: _filterIdx,
    filterStrength: _filterStrength,
    strokes: [
      for (final s in _strokes)
        _Stroke(s.color, s.width)..points.addAll(s.points),
    ],
    healStrokes: [
      for (final s in _healStrokes)
        _Stroke(s.color, s.width)..points.addAll(s.points),
    ],
    textOverlays: [for (final t in _textOverlays) t.copy()],
    stickerLayers: [for (final l in _stickerLayers) l.copy()],
  );

  void _pushSnapshot(_EditSnapshot snap) {
    _undoStack.add(snap);
    if (_undoStack.length > _maxHistory) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _pushHistory() => _pushSnapshot(_captureSnapshot());

  void _applySnapshot(_EditSnapshot snap) {
    setState(() {
      _quarterTurns = snap.quarterTurns;
      _flipHorizontal = snap.flipHorizontal;
      _aspect = snap.aspect;
      _cropRect = snap.cropRect;
      _lighting
        ..clear()
        ..addAll(snap.lighting);
      _colour
        ..clear()
        ..addAll(snap.colour);
      _effects
        ..clear()
        ..addAll(snap.effects);
      _hsl
        ..clear()
        ..addAll(snap.hsl);
      _splitTone
        ..clear()
        ..addAll(snap.splitTone);
      _splitBalance = snap.splitBalance;
      _filterIdx = snap.filterIdx;
      _filterStrength = snap.filterStrength;
      _strokes
        ..clear()
        ..addAll([
          for (final s in snap.strokes)
            _Stroke(s.color, s.width)..points.addAll(s.points),
        ]);
      _healStrokes
        ..clear()
        ..addAll([
          for (final s in snap.healStrokes)
            _Stroke(s.color, s.width)..points.addAll(s.points),
        ]);
      _textOverlays
        ..clear()
        ..addAll([for (final t in snap.textOverlays) t.copy()]);
      _stickerLayers
        ..clear()
        ..addAll([for (final l in snap.stickerLayers) l.copy()]);
      if (_selectedTextId != null &&
          !_textOverlays.any((t) => t.id == _selectedTextId)) {
        _selectedTextId = null;
      }
      if (_selectedStickerId != null &&
          !_stickerLayers.any((l) => l.id == _selectedStickerId)) {
        _selectedStickerId = null;
      }
    });
    unawaited(_updateSharpPreview());
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    _redoStack.add(_captureSnapshot());
    final snap = _undoStack.removeLast();
    _applySnapshot(snap);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    _undoStack.add(_captureSnapshot());
    final snap = _redoStack.removeLast();
    _applySnapshot(snap);
  }

  Future<void> _updateSharpPreview() async {
    final token = ++_sharpToken;
    final amt = _effects[_EffectTool.sharpen] ?? 0.0;
    final hasHsl = _hasHslChanges;
    final hasSplit = _hasSplitToneChanges;
    final hasHeal = _healStrokes.isNotEmpty;
    final src = _decodedImage;
    if ((amt < 0.005 && !hasHsl && !hasSplit && !hasHeal) || src == null) {
      final old = _sharpPreview;
      if (mounted) setState(() => _sharpPreview = null);
      old?.dispose();
      return;
    }
    try {
      final scale = math.min(1.0, 1280 / math.max(src.width, src.height));
      final w = math.max(1, (src.width * scale).round());
      final h = math.max(1, (src.height * scale).round());
      final rec = ui.PictureRecorder();
      Canvas(rec).drawImageRect(
        src,
        Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final pic = rec.endRecording();
      final small = await pic.toImage(w, h);
      pic.dispose();
      final data = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
      small.dispose();
      if (data == null) return;
      var pixels = data.buffer.asUint8List();
      if (hasHeal) {
        pixels = await compute(
          _applyHealRgba,
          _packHealArgs(pixels, w, h),
        );
      }
      if (amt >= 0.005) {
        pixels = await compute(_sharpenRgba, _SharpArgs(pixels, w, h, amt));
      }
      if (hasHsl) {
        pixels = await compute(
          _applyHslRgba,
          _HslArgs(pixels, _packHslParams()),
        );
      }
      if (hasSplit) {
        pixels = await compute(
          _applySplitToneRgba,
          _packSplitToneArgs(pixels),
        );
      }
      final img = await _imageFromRgba(pixels, w, h);
      if (!mounted || token != _sharpToken) {
        img.dispose();
        return;
      }
      final old = _sharpPreview;
      setState(() => _sharpPreview = img);
      old?.dispose();
    } catch (_) {}
  }

  _SplitToneArgs _packSplitToneArgs(Uint8List pixels) {
    final s = _splitTone[_ToneZone.shadows] ?? const _SplitToneZoneValues();
    final m = _splitTone[_ToneZone.midtones] ?? const _SplitToneZoneValues();
    final h = _splitTone[_ToneZone.highlights] ?? const _SplitToneZoneValues();
    return _SplitToneArgs(
      pixels,
      s.hue,
      s.intensity,
      m.hue,
      m.intensity,
      h.hue,
      h.intensity,
      _splitBalance,
    );
  }

  List<double> _packHslParams() => [
    for (final c in _HslChannel.values) ...[
      c.centerHue,
      (_hsl[c]?.hue ?? 0.0),
      (_hsl[c]?.saturation ?? 0.0),
      (_hsl[c]?.lightness ?? 0.0),
    ],
  ];

  bool get _hasColorChanges =>
      _hasLightingChanges ||
      _filterIdx > 0 ||
      _colour.values.any((v) => v.abs() > 0.005) ||
      (_effects[_EffectTool.fade] ?? 0.0) > 0.005 ||
      (_effects[_EffectTool.dehaze] ?? 0.0) > 0.005 ||
      (_effects[_EffectTool.ambiance] ?? 0.0).abs() > 0.005;

  double get _blurFraction =>
      (_effects[_EffectTool.blur] ?? 0.0) * 0.012 +
      (_effects[_EffectTool.denoise] ?? 0.0) * 0.0025;

  _HealArgs _packHealArgs(Uint8List pixels, int w, int h) => _HealArgs(
    pixels,
    w,
    h,
    [
      for (final s in _healStrokes)
        _HealStrokeData(
          s.width,
          [for (final p in s.points) p.dx],
          [for (final p in s.points) p.dy],
        ),
    ],
  );

  bool get _hasChanges =>
      _strokes.isNotEmpty ||
      _healStrokes.isNotEmpty ||
      _textOverlays.isNotEmpty ||
      _stickerLayers.isNotEmpty ||
      (_effects[_EffectTool.sharpen] ?? 0.0) > 0.005 ||
      _hasHslChanges ||
      _hasSplitToneChanges ||
      _blurFraction > 0.0001 ||
      _hasColorChanges ||
      _quarterTurns != 0 ||
      _flipHorizontal ||
      _hasLightingChanges ||
      (_cropRect.left > 0.004 ||
          _cropRect.top > 0.004 ||
          _cropRect.right < 0.996 ||
          _cropRect.bottom < 0.996);

  @override
  void initState() {
    super.initState();
    unawaited(_loadImage());
    unawaited(_loadCustomFonts());
  }

  Future<void> _loadCustomFonts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final paths = prefs.getStringList('editor.customFonts') ?? const [];
      for (final path in paths) {
        await _registerCustomFont(path, save: false);
      }
    } catch (_) {}
  }

  Future<String?> _registerCustomFont(String path, {bool save = true}) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final base = path.split('/').last.replaceAll(RegExp(r'\.[^.]+$'), '');
      final family = 'EditorFont_$base';
      final bytes = await file.readAsBytes();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      if (mounted) {
        setState(() => _customFonts[family] = path);
      } else {
        _customFonts[family] = path;
      }
      if (save) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(
          'editor.customFonts',
          _customFonts.values.toSet().toList(),
        );
      }
      return family;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _clipCutoutImage?.dispose();
    _sharpPreview?.dispose();
    _decodedImage?.dispose();
    super.dispose();
  }

  Future<void> _loadImage() async {
    try {
      final entity = widget.item.assetEntity;
      Uint8List? bytes;
      if (entity != null) {
        final file = await entity.originFile ?? await entity.file;
        if (file != null && await file.exists()) {
          bytes = await file.readAsBytes();
        }
        bytes ??= await entity.thumbnailDataWithSize(
          const ThumbnailSize(2048, 2048),
          quality: 96,
        );
      }
      if (bytes == null || bytes.isEmpty) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() {
        _sourceBytes = bytes;
        _decodedImage = frame.image;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Size _displayedImageSize() {
    final img = _decodedImage;
    if (img == null) return const Size(1, 1);
    final w = img.width.toDouble();
    final h = img.height.toDouble();
    return _quarterTurns.isOdd ? Size(h, w) : Size(w, h);
  }

  void _cycleAspect() {
    HapticFeedback.selectionClick();
    _pushHistory();
    final values = _CropAspectPreset.values;
    final next = values[(_aspect.index + 1) % values.length];
    setState(() {
      _aspect = next;
      if (next.ratio != null) {
        _applyAspectRatio(next.ratio!);
      }
    });
  }

  void _applyAspectRatio(double targetRatio) {
    final imgSize = _displayedImageSize();
    final imgRatio = imgSize.width / imgSize.height;
    // Normalized width / normalized height = targetRatio / imgRatio
    final normRatio = targetRatio / imgRatio;
    double w;
    double h;
    if (normRatio >= 1.0) {
      w = 0.92;
      h = (w / normRatio).clamp(_minCropSize, 0.92);
      w = (h * normRatio).clamp(_minCropSize, 0.92);
    } else {
      h = 0.92;
      w = (h * normRatio).clamp(_minCropSize, 0.92);
      h = (w / normRatio).clamp(_minCropSize, 0.92);
    }
    final cx = _cropRect.center.dx.clamp(w / 2, 1.0 - w / 2);
    final cy = _cropRect.center.dy.clamp(h / 2, 1.0 - h / 2);
    _cropRect = Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
  }

  void _rotate90() {
    HapticFeedback.selectionClick();
    _pushHistory();
    setState(() {
      _quarterTurns = (_quarterTurns + 1) % 4;
      // Rotate normalized crop rect clockwise by 90 degrees
      final r = _cropRect;
      _cropRect = Rect.fromLTRB(1.0 - r.bottom, r.left, 1.0 - r.top, r.right);
      for (final st in _strokes) {
        for (var i = 0; i < st.points.length; i++) {
          final q = st.points[i];
          st.points[i] = Offset(1.0 - q.dy, q.dx);
        }
      }
      for (final st in _healStrokes) {
        for (var i = 0; i < st.points.length; i++) {
          final q = st.points[i];
          st.points[i] = Offset(1.0 - q.dy, q.dx);
        }
      }
      for (final l in _stickerLayers) {
        l.position = Offset(1.0 - l.position.dy, l.position.dx);
      }
      for (final t in _textOverlays) {
        t.position = Offset(1.0 - t.position.dy, t.position.dx);
        t.rotation += math.pi / 2;
      }
    });
  }

  void _flip() {
    HapticFeedback.selectionClick();
    _pushHistory();
    setState(() {
      _flipHorizontal = !_flipHorizontal;
      final r = _cropRect;
      _cropRect = Rect.fromLTRB(1.0 - r.right, r.top, 1.0 - r.left, r.bottom);
      for (final st in _strokes) {
        for (var i = 0; i < st.points.length; i++) {
          final q = st.points[i];
          st.points[i] = Offset(1.0 - q.dx, q.dy);
        }
      }
      for (final st in _healStrokes) {
        for (var i = 0; i < st.points.length; i++) {
          final q = st.points[i];
          st.points[i] = Offset(1.0 - q.dx, q.dy);
        }
      }
      for (final l in _stickerLayers) {
        l.position = Offset(1.0 - l.position.dx, l.position.dy);
      }
      for (final t in _textOverlays) {
        t.position = Offset(1.0 - t.position.dx, t.position.dy);
        t.rotation = -t.rotation;
      }
    });
  }

  void _resetCrop() {
    HapticFeedback.lightImpact();
    _pushHistory();
    setState(() {
      _aspect = _CropAspectPreset.free;
      _cropRect = const Rect.fromLTWH(0, 0, 1, 1);
    });
  }

  _CropDragTarget _hitTestHandle(Offset local, Rect pixelRect) {
    const cornerHit = 34.0;
    const edgeHit = 24.0;
    if ((local - pixelRect.topLeft).distance <= cornerHit) {
      return _CropDragTarget.topLeft;
    }
    if ((local - pixelRect.topRight).distance <= cornerHit) {
      return _CropDragTarget.topRight;
    }
    if ((local - pixelRect.bottomLeft).distance <= cornerHit) {
      return _CropDragTarget.bottomLeft;
    }
    if ((local - pixelRect.bottomRight).distance <= cornerHit) {
      return _CropDragTarget.bottomRight;
    }
    if ((local.dy - pixelRect.top).abs() <= edgeHit &&
        local.dx >= pixelRect.left &&
        local.dx <= pixelRect.right) {
      return _CropDragTarget.top;
    }
    if ((local.dy - pixelRect.bottom).abs() <= edgeHit &&
        local.dx >= pixelRect.left &&
        local.dx <= pixelRect.right) {
      return _CropDragTarget.bottom;
    }
    if ((local.dx - pixelRect.left).abs() <= edgeHit &&
        local.dy >= pixelRect.top &&
        local.dy <= pixelRect.bottom) {
      return _CropDragTarget.left;
    }
    if ((local.dx - pixelRect.right).abs() <= edgeHit &&
        local.dy >= pixelRect.top &&
        local.dy <= pixelRect.bottom) {
      return _CropDragTarget.right;
    }
    if (pixelRect.contains(local)) {
      return _CropDragTarget.move;
    }
    return _CropDragTarget.none;
  }

  Offset _norm(Offset local, Rect box) => Offset(
    ((local.dx - box.left) / box.width).clamp(0.0, 1.0),
    ((local.dy - box.top) / box.height).clamp(0.0, 1.0),
  );

  String? _hitTestText(Offset local, Rect box) {
    for (var i = _textOverlays.length - 1; i >= 0; i--) {
      final t = _textOverlays[i];
      final center = Offset(
        box.left + t.position.dx * box.width,
        box.top + t.position.dy * box.height,
      );
      final delta = local - center;
      final cosR = math.cos(-t.rotation);
      final sinR = math.sin(-t.rotation);
      final rx = delta.dx * cosR - delta.dy * sinR;
      final ry = delta.dx * sinR + delta.dy * cosR;
      final tp = TextPainter(
        text: TextSpan(
          text: t.text,
          style: TextStyle(
            fontSize: (t.fontSize * box.width).clamp(10.0, 400.0),
            fontWeight: FontWeight.w700,
            fontFamily: t.fontFamily,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final hitRect = Rect.fromCenter(
        center: Offset.zero,
        width: tp.width + 28,
        height: tp.height + 24,
      );
      if (hitRect.contains(Offset(rx, ry))) return t.id;
    }
    return null;
  }

  String? _hitTestSticker(Offset local, Rect box) {
    for (var i = _stickerLayers.length - 1; i >= 0; i--) {
      final l = _stickerLayers[i];
      final center = Offset(
        box.left + l.position.dx * box.width,
        box.top + l.position.dy * box.height,
      );
      final w = box.width * l.scale;
      final aspect = l.image.height / math.max(1, l.image.width);
      final h = w * aspect;
      if (Rect.fromCenter(center: center, width: w, height: h).contains(local)) {
        return l.id;
      }
    }
    return null;
  }

  void _onPanStart(DragStartDetails details, Rect imageBox) {
    if (_category == _EditorCategory.markup) {
      if (!imageBox.inflate(12).contains(details.localPosition)) return;
      _pushHistory();
      setState(() {
        _strokes.add(
          _Stroke(_penColor, _penWidth)
            ..points.add(_norm(details.localPosition, imageBox)),
        );
      });
      return;
    }
    if (_category == _EditorCategory.heal) {
      if (!imageBox.inflate(12).contains(details.localPosition)) return;
      _pushHistory();
      setState(() {
        _healStrokes.add(
          _Stroke(const Color(0x88D8D0F0), _healBrushSize)
            ..points.add(_norm(details.localPosition, imageBox)),
        );
      });
      return;
    }
    if (_category == _EditorCategory.clipper) {
      final hitSticker = _hitTestSticker(details.localPosition, imageBox);
      if (hitSticker != null) {
        final l = _stickerLayers.firstWhere((e) => e.id == hitSticker);
        final normPos = _norm(details.localPosition, imageBox);
        _draggingStickerId = hitSticker;
        _stickerDragOffset = l.position - normPos;
        _pendingDragSnapshot = _captureSnapshot();
        _pendingDragChanged = false;
        setState(() => _selectedStickerId = hitSticker);
      }
      return;
    }
    if (_category == _EditorCategory.effects && _activeId == 'e_text') {
      final hitId = _hitTestText(details.localPosition, imageBox);
      if (hitId != null) {
        final t = _textOverlays.firstWhere((e) => e.id == hitId);
        final normPos = _norm(details.localPosition, imageBox);
        _draggingTextId = hitId;
        _textDragOffset = t.position - normPos;
        _pendingDragSnapshot = _captureSnapshot();
        _pendingDragChanged = false;
        setState(() => _selectedTextId = hitId);
        return;
      }
      setState(() => _selectedTextId = null);
    }
    if (!_cropMode) return;
    final pixelRect = Rect.fromLTRB(
      imageBox.left + _cropRect.left * imageBox.width,
      imageBox.top + _cropRect.top * imageBox.height,
      imageBox.left + _cropRect.right * imageBox.width,
      imageBox.top + _cropRect.bottom * imageBox.height,
    );
    _dragTarget = _hitTestHandle(details.localPosition, pixelRect);
    _dragStartRect = _cropRect;
    _dragStartLocal = details.localPosition;
    _pendingDragSnapshot =
        _dragTarget != _CropDragTarget.none ? _captureSnapshot() : null;
    _pendingDragChanged = false;
  }

  void _onPanUpdate(DragUpdateDetails details, Rect imageBox) {
    if (_category == _EditorCategory.markup) {
      if (_strokes.isEmpty || imageBox.width <= 0) return;
      setState(() {
        _strokes.last.points.add(_norm(details.localPosition, imageBox));
      });
      return;
    }
    if (_category == _EditorCategory.heal) {
      if (_healStrokes.isEmpty || imageBox.width <= 0) return;
      setState(() {
        _healStrokes.last.points.add(_norm(details.localPosition, imageBox));
      });
      return;
    }
    if (_draggingStickerId != null && imageBox.width > 0 && imageBox.height > 0) {
      final idx = _stickerLayers.indexWhere((e) => e.id == _draggingStickerId);
      if (idx >= 0) {
        final next = _norm(details.localPosition, imageBox) + _stickerDragOffset;
        _pendingDragChanged = true;
        setState(() {
          _stickerLayers[idx].position = Offset(
            next.dx.clamp(0.02, 0.98),
            next.dy.clamp(0.02, 0.98),
          );
        });
      }
      return;
    }
    if (_draggingTextId != null && imageBox.width > 0 && imageBox.height > 0) {
      final idx = _textOverlays.indexWhere((e) => e.id == _draggingTextId);
      if (idx >= 0) {
        final next = _norm(details.localPosition, imageBox) + _textDragOffset;
        _pendingDragChanged = true;
        setState(() {
          _textOverlays[idx].position = Offset(
            next.dx.clamp(0.02, 0.98),
            next.dy.clamp(0.02, 0.98),
          );
        });
      }
      return;
    }
    if (_dragTarget == _CropDragTarget.none ||
        imageBox.width <= 0 ||
        imageBox.height <= 0) {
      return;
    }
    final dx = (details.localPosition.dx - _dragStartLocal.dx) / imageBox.width;
    final dy =
        (details.localPosition.dy - _dragStartLocal.dy) / imageBox.height;

    final r = _dragStartRect;
    if (_dragTarget == _CropDragTarget.move) {
      final newLeft = (r.left + dx).clamp(0.0, 1.0 - r.width);
      final newTop = (r.top + dy).clamp(0.0, 1.0 - r.height);
      _pendingDragChanged = true;
      setState(() {
        _cropRect = Rect.fromLTWH(newLeft, newTop, r.width, r.height);
      });
      return;
    }

    var left = r.left;
    var top = r.top;
    var right = r.right;
    var bottom = r.bottom;

    switch (_dragTarget) {
      case _CropDragTarget.topLeft:
        left = (r.left + dx).clamp(0.0, r.right - _minCropSize);
        top = (r.top + dy).clamp(0.0, r.bottom - _minCropSize);
      case _CropDragTarget.topRight:
        right = (r.right + dx).clamp(r.left + _minCropSize, 1.0);
        top = (r.top + dy).clamp(0.0, r.bottom - _minCropSize);
      case _CropDragTarget.bottomLeft:
        left = (r.left + dx).clamp(0.0, r.right - _minCropSize);
        bottom = (r.bottom + dy).clamp(r.top + _minCropSize, 1.0);
      case _CropDragTarget.bottomRight:
        right = (r.right + dx).clamp(r.left + _minCropSize, 1.0);
        bottom = (r.bottom + dy).clamp(r.top + _minCropSize, 1.0);
      case _CropDragTarget.top:
        top = (r.top + dy).clamp(0.0, r.bottom - _minCropSize);
      case _CropDragTarget.bottom:
        bottom = (r.bottom + dy).clamp(r.top + _minCropSize, 1.0);
      case _CropDragTarget.left:
        left = (r.left + dx).clamp(0.0, r.right - _minCropSize);
      case _CropDragTarget.right:
        right = (r.right + dx).clamp(r.left + _minCropSize, 1.0);
      case _CropDragTarget.move:
      case _CropDragTarget.none:
        break;
    }

    final ratio = _aspect.ratio;
    if (ratio != null) {
      final imgSize = _displayedImageSize();
      final normRatio = ratio / (imgSize.width / imgSize.height);
      final w = right - left;
      final h = bottom - top;
      if (_dragTarget == _CropDragTarget.top ||
          _dragTarget == _CropDragTarget.bottom) {
        final targetW = (h * normRatio).clamp(_minCropSize, 1.0);
        final cx = ((left + right) / 2).clamp(targetW / 2, 1.0 - targetW / 2);
        left = cx - targetW / 2;
        right = cx + targetW / 2;
      } else {
        final targetH = (w / normRatio).clamp(_minCropSize, 1.0);
        if (_dragTarget == _CropDragTarget.topLeft ||
            _dragTarget == _CropDragTarget.topRight) {
          top = (bottom - targetH).clamp(0.0, bottom - _minCropSize);
        } else {
          bottom = (top + targetH).clamp(top + _minCropSize, 1.0);
        }
      }
    }

    _pendingDragChanged = true;
    setState(() {
      _cropRect = Rect.fromLTRB(left, top, right, bottom);
    });
  }

  List<double> _buildLightingMatrix() {
    final brightness = _lighting[_LightingTool.brightness] ?? 0.0;
    final tone = _lighting[_LightingTool.tone] ?? 0.0;
    final contrast = _lighting[_LightingTool.contrast] ?? 0.0;
    final blackpoint = _lighting[_LightingTool.blackpoint] ?? 0.0;
    final whitepoint = _lighting[_LightingTool.whitepoint] ?? 0.0;
    final highlights = _lighting[_LightingTool.highlights] ?? 0.0;
    final shadows = _lighting[_LightingTool.shadows] ?? 0.0;

    final cFactor = (1.0 + contrast * 0.65 + tone * 0.18).clamp(0.35, 1.85);
    final wFactor = (1.0 + whitepoint * 0.35 + highlights * 0.22).clamp(
      0.55,
      1.55,
    );
    final bFactor = (1.0 - blackpoint * 0.25).clamp(0.65, 1.35);
    final scale = cFactor * wFactor * bFactor;

    final offsetNorm =
        brightness * 0.28 +
        shadows * 0.16 -
        blackpoint * 0.12 +
        highlights * 0.06 +
        tone * 0.04;
    final translate = ((1.0 - cFactor) * 0.5 + offsetNorm) * 255.0;

    final warmShift = tone * 14.0;
    return <double>[
      scale,
      0,
      0,
      0,
      translate + warmShift,
      0,
      scale,
      0,
      0,
      translate + warmShift * 0.35,
      0,
      0,
      scale,
      0,
      translate - warmShift,
      0,
      0,
      0,
      1,
      0,
    ];
  }

  List<double> _buildFullMatrix() {
    var m = _buildLightingMatrix();
    if (_filterIdx > 0) {
      m = _mulM(
        _lerpM(_identityM, _filterPresets[_filterIdx].matrix, _filterStrength),
        m,
      );
    }
    final sat = _colour[_ColourTool.saturation] ?? 0.0;
    final warm = _colour[_ColourTool.warmth] ?? 0.0;
    final tint = _colour[_ColourTool.tint] ?? 0.0;
    final hue = _colour[_ColourTool.hue] ?? 0.0;
    if (sat.abs() > 0.005) m = _mulM(_satM(1.0 + sat), m);
    if (warm.abs() > 0.005) {
      m = _mulM(
        _chanM(
          1 + warm * 0.1,
          1,
          1 - warm * 0.1,
          warm * 18,
          warm * 4,
          -warm * 18,
        ),
        m,
      );
    }
    if (tint.abs() > 0.005) {
      m = _mulM(
        _chanM(
          1 + tint * 0.05,
          1 - tint * 0.08,
          1 + tint * 0.05,
          tint * 8,
          -tint * 10,
          tint * 8,
        ),
        m,
      );
    }
    if (hue.abs() > 0.005) m = _mulM(_hueM(hue * 60), m);
    final haze = _effects[_EffectTool.dehaze] ?? 0.0;
    if (haze > 0.005) {
      final k = 1.0 + 0.4 * haze;
      m = _mulM(_chanM(k, k, k, -haze * 38, -haze * 38, -haze * 38), m);
      m = _mulM(_satM(1.0 + 0.25 * haze), m);
    }
    final ambiance = _effects[_EffectTool.ambiance] ?? 0.0;
    if (ambiance.abs() > 0.005) {
      // Local-contrast / highlight-shadow balance approximation for real-time rendering.
      final c = (1.0 + ambiance * 0.22).clamp(0.7, 1.35);
      final lift = ambiance * 14.0;
      m = _mulM(
        _chanM(
          c,
          c,
          c,
          (1 - c) * 127.5 + lift,
          (1 - c) * 127.5 + lift,
          (1 - c) * 127.5 + lift,
        ),
        m,
      );
      m = _mulM(_satM((1.0 + ambiance * 0.30).clamp(0.5, 1.5)), m);
    }
    final fade = _effects[_EffectTool.fade] ?? 0.0;
    if (fade > 0.005) {
      final k = 1.0 - 0.22 * fade;
      m = _mulM(_chanM(k, k, k, fade * 55, fade * 55, fade * 55), m);
      m = _mulM(_satM(1.0 - 0.3 * fade), m);
    }
    return m;
  }

  Future<void> _saveCopy() async {
    final img = _decodedImage;
    if (img == null || _saving) return;
    setState(() => _saving = true);
    try {
      final displaySize = _displayedImageSize();
      final cropPx = Rect.fromLTRB(
        (_cropRect.left * displaySize.width).roundToDouble(),
        (_cropRect.top * displaySize.height).roundToDouble(),
        (_cropRect.right * displaySize.width).roundToDouble(),
        (_cropRect.bottom * displaySize.height).roundToDouble(),
      );
      final outW = math.max(1, cropPx.width.round());
      final outH = math.max(1, cropPx.height.round());

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.save();
      canvas.translate(-cropPx.left, -cropPx.top);
      canvas.translate(displaySize.width / 2, displaySize.height / 2);
      if (_flipHorizontal) {
        canvas.scale(-1.0, 1.0);
      }
      if (_quarterTurns != 0) {
        canvas.rotate(_quarterTurns * (math.pi / 2));
      }
      canvas.translate(-img.width / 2.0, -img.height / 2.0);
      final paint = Paint()..filterQuality = FilterQuality.high;
      if (_hasColorChanges) {
        paint.colorFilter = ColorFilter.matrix(_buildFullMatrix());
      }
      if (_blurFraction > 0.0001) {
        final sg = _blurFraction * displaySize.width;
        paint.imageFilter = ui.ImageFilter.blur(
          sigmaX: sg,
          sigmaY: sg,
          tileMode: TileMode.clamp,
        );
      }
      ui.Image drawSrc = img;
      final sharpAmt = _effects[_EffectTool.sharpen] ?? 0.0;
      final hasHsl = _hasHslChanges;
      final hasSplit = _hasSplitToneChanges;
      final hasHeal = _healStrokes.isNotEmpty;
      if (sharpAmt > 0.005 || hasHsl || hasSplit || hasHeal) {
        final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (raw != null) {
          var pixels = raw.buffer.asUint8List();
          if (hasHeal) {
            pixels = await compute(
              _applyHealRgba,
              _packHealArgs(pixels, img.width, img.height),
            );
          }
          if (sharpAmt > 0.005) {
            pixels = await compute(
              _sharpenRgba,
              _SharpArgs(pixels, img.width, img.height, sharpAmt),
            );
          }
          if (hasHsl) {
            pixels = await compute(
              _applyHslRgba,
              _HslArgs(pixels, _packHslParams()),
            );
          }
          if (hasSplit) {
            pixels = await compute(
              _applySplitToneRgba,
              _packSplitToneArgs(pixels),
            );
          }
          drawSrc = await _imageFromRgba(pixels, img.width, img.height);
        }
      }
      canvas.drawImage(drawSrc, Offset.zero, paint);
      if (!identical(drawSrc, img)) drawSrc.dispose();
      canvas.restore();

      canvas.save();
      canvas.translate(-cropPx.left, -cropPx.top);
      _paintStrokes(
        canvas,
        Rect.fromLTWH(0, 0, displaySize.width, displaySize.height),
        _strokes,
      );
      _paintStickerLayers(
        canvas,
        Rect.fromLTWH(0, 0, displaySize.width, displaySize.height),
        _stickerLayers,
      );
      _paintTextOverlays(
        canvas,
        Rect.fromLTWH(0, 0, displaySize.width, displaySize.height),
        _textOverlays,
      );
      canvas.restore();

      final vignette = _lighting[_LightingTool.vignette] ?? 0.0;
      if (vignette > 0.005) {
        final outRect = Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble());
        canvas.drawRect(
          outRect,
          Paint()
            ..shader = RadialGradient(
              radius: 0.85,
              colors: [
                Colors.transparent,
                Colors.black.withValues(
                  alpha: (vignette * 0.78).clamp(0.0, 0.85),
                ),
              ],
              stops: const [0.42, 1.0],
            ).createShader(outRect),
        );
      }

      final picture = recorder.endRecording();
      final outImage = await picture.toImage(outW, outH);
      final byteData = await outImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      outImage.dispose();
      picture.dispose();

      final bytes = byteData?.buffer.asUint8List() ?? _sourceBytes;
      if (bytes == null) {
        if (mounted) setState(() => _saving = false);
        return;
      }

      final dot = widget.item.title.lastIndexOf('.');
      final base = dot > 0
          ? widget.item.title.substring(0, dot)
          : widget.item.title;
      final outName =
          '${base}_crop_${DateTime.now().millisecondsSinceEpoch}.png';

      await PhotoManager.editor.saveImage(
        bytes,
        filename: outName,
        title: outName,
      );
      await widget.controller.loadDeviceMedia();

      if (!mounted) return;
      showSolariumToast(context, 'Saved cropped copy', bottom: 110);
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        showSolariumToast(context, 'Could not save cropped copy', bottom: 110);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _hasChanges && !_saving && _decodedImage != null;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar: Close (X), Undo, Redo, and Save Copy
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 14, 6),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                    tooltip: 'Close',
                  ),
                  const Spacer(),
                  _CropCircleButton(
                    icon: Icons.undo_rounded,
                    enabled: _undoStack.isNotEmpty,
                    onTap: _undoStack.isNotEmpty ? _undo : null,
                  ),
                  const SizedBox(width: 8),
                  _CropCircleButton(
                    icon: Icons.redo_rounded,
                    enabled: _redoStack.isNotEmpty,
                    onTap: _redoStack.isNotEmpty ? _redo : null,
                  ),
                  const SizedBox(width: 10),
                  Material(
                    color: canSave ? Colors.white : const Color(0xFF1C1C20),
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: canSave ? _saveCopy : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 11,
                        ),
                        child: _saving
                            ? const SolariumExpressiveLoader(
                                size: 18,
                                color: Colors.black,
                              )
                            : Text(
                                'Save Copy',
                                style: TextStyle(
                                  color: canSave
                                      ? Colors.black
                                      : Colors.white54,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Crop toolbar: Grid toggle | Aspect, Flip, Rotate, Crop pill
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
              child: Row(
                children: [
                  _CropCircleButton(
                    icon: Icons.grid_on_rounded,
                    active: _showGrid,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _showGrid = !_showGrid);
                    },
                  ),
                  const Spacer(),
                  _CropCircleButton(
                    icon: Icons.aspect_ratio_rounded,
                    active: _aspect != _CropAspectPreset.free,
                    onTap: _cycleAspect,
                  ),
                  const SizedBox(width: 10),
                  _CropCircleButton(
                    icon: Icons.flip_rounded,
                    active: _flipHorizontal,
                    onTap: _flip,
                  ),
                  const SizedBox(width: 10),
                  _CropCircleButton(
                    icon: Icons.rotate_right_rounded,
                    active: _quarterTurns != 0,
                    onTap: _rotate90,
                  ),
                  const SizedBox(width: 10),
                  Material(
                    color: _cropMode
                        ? const Color(0xFF3A3548)
                        : const Color(0xFF1E1E24),
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _cropMode = !_cropMode);
                      },
                      onLongPress: _cropMode ? _resetCrop : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.crop_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _aspect == _CropAspectPreset.free
                                  ? 'Crop'
                                  : _aspect.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Crop canvas
            Expanded(
              child: _loading
                  ? const Center(
                      child: SolariumExpressiveLoader(
                        color: Colors.white,
                        size: 48,
                        contained: true,
                      ),
                    )
                  : _decodedImage == null
                  ? const Center(
                      child: Text(
                        'Unable to load image',
                        style: TextStyle(color: Colors.white70),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        const pad = 24.0;
                        final availW = math.max(
                          1.0,
                          constraints.maxWidth - pad * 2,
                        );
                        final availH = math.max(
                          1.0,
                          constraints.maxHeight - pad * 2,
                        );
                        final disp = _displayedImageSize();
                        final scale = math.min(
                          availW / disp.width,
                          availH / disp.height,
                        );
                        final boxW = disp.width * scale;
                        final boxH = disp.height * scale;
                        final imageBox = Rect.fromCenter(
                          center: Offset(
                            constraints.maxWidth / 2,
                            constraints.maxHeight / 2,
                          ),
                          width: boxW,
                          height: boxH,
                        );

                        return RepaintBoundary(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapUp: _category == _EditorCategory.clipper
                                    ? (d) {
                                        if (!imageBox.contains(
                                          d.localPosition,
                                        )) {
                                          return;
                                        }
                                        final hit = _hitTestSticker(
                                          d.localPosition,
                                          imageBox,
                                        );
                                        if (hit != null) {
                                          setState(
                                            () => _selectedStickerId = hit,
                                          );
                                          return;
                                        }
                                        unawaited(
                                          _segmentSubjectAt(
                                            _norm(d.localPosition, imageBox),
                                          ),
                                        );
                                      }
                                    : null,
                                onLongPressStart:
                                    _category != _EditorCategory.markup &&
                                        _category != _EditorCategory.heal &&
                                        !_cropMode
                                    ? (d) {
                                        if (!imageBox.contains(
                                          d.localPosition,
                                        )) {
                                          return;
                                        }
                                        final seed = _norm(
                                          d.localPosition,
                                          imageBox,
                                        );
                                        if (_category !=
                                            _EditorCategory.clipper) {
                                          setState(() {
                                            _category = _EditorCategory.clipper;
                                            _activeId = null;
                                          });
                                        }
                                        unawaited(_segmentSubjectAt(seed));
                                      }
                                    : null,
                                onPanStart: (d) => _onPanStart(d, imageBox),
                                onPanUpdate: (d) => _onPanUpdate(d, imageBox),
                                onPanEnd: (_) {
                                  if (_category == _EditorCategory.heal) {
                                    unawaited(_updateSharpPreview());
                                  }
                                  final snap = _pendingDragSnapshot;
                                  if (snap != null && _pendingDragChanged) {
                                    _pushSnapshot(snap);
                                    setState(() {});
                                  }
                                  _pendingDragSnapshot = null;
                                  _pendingDragChanged = false;
                                  _draggingTextId = null;
                                  _draggingStickerId = null;
                                  _dragTarget = _CropDragTarget.none;
                                },
                                child: CustomPaint(
                                  size: Size(
                                    constraints.maxWidth,
                                    constraints.maxHeight,
                                  ),
                                  painter: _CropCanvasPainter(
                                    image: _sharpPreview ?? _decodedImage!,
                                    imageBox: imageBox,
                                    cropRect: _cropRect,
                                    quarterTurns: _quarterTurns,
                                    flipHorizontal: _flipHorizontal,
                                    showGrid: _showGrid,
                                    showCropOverlay: _cropMode,
                                    handleColor: _handleColor,
                                    colorFilter: _hasColorChanges
                                        ? ColorFilter.matrix(_buildFullMatrix())
                                        : null,
                                    blur: _blurFraction,
                                    strokes: _strokes,
                                    stickerLayers: _stickerLayers,
                                    selectedStickerId:
                                        _category == _EditorCategory.clipper
                                        ? _selectedStickerId
                                        : null,
                                    clipOutline:
                                        _category == _EditorCategory.clipper
                                        ? _clipOutlineNorm
                                        : const [],
                                    textOverlays: _textOverlays,
                                    selectedTextId:
                                        _category == _EditorCategory.effects &&
                                            _activeId == 'e_text'
                                        ? _selectedTextId
                                        : null,
                                    vignette:
                                        _lighting[_LightingTool.vignette] ??
                                        0.0,
                                  ),
                                ),
                              ),
                              if (_segmenting)
                                const Center(
                                  child: SolariumExpressiveLoader(
                                    color: Colors.white,
                                    size: 42,
                                    contained: true,
                                  ),
                                ),
                              if (_category == _EditorCategory.clipper &&
                                  _clipCutoutBytes != null &&
                                  !_segmenting)
                                Positioned(
                                  left: 12,
                                  right: 12,
                                  bottom: 10,
                                  child: Center(
                                    child: SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          _textActionChip(
                                            icon: Icons.copy_rounded,
                                            label: 'Copy sticker',
                                            onTap: () =>
                                                unawaited(_copyCutoutSticker()),
                                          ),
                                          const SizedBox(width: 8),
                                          _textActionChip(
                                            icon: Icons.save_alt_rounded,
                                            label: 'Save PNG',
                                            onTap: () =>
                                                unawaited(_saveCutoutPng()),
                                          ),
                                          const SizedBox(width: 8),
                                          _textActionChip(
                                            icon: Icons.share_rounded,
                                            label: 'Share',
                                            onTap: () =>
                                                unawaited(_shareCutoutPng()),
                                          ),
                                          const SizedBox(width: 8),
                                          _textActionChip(
                                            icon: Icons.layers_outlined,
                                            label: 'Use as layer',
                                            onTap: () => _useCutoutAsLayer(),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            _buildCategoryPanel(),
            const SizedBox(height: 8),
            // Bottom editor category tabs
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                itemCount: _EditorCategory.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, index) {
                  final cat = _EditorCategory.values[index];
                  final selected = _category == cat;
                  return Material(
                    color: selected
                        ? const Color(0xFF1E1E24)
                        : Colors.transparent,
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _category = cat;
                          _activeId = null;
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        child: Text(
                          cat.label,
                          style: TextStyle(
                            color: selected ? Colors.white : Colors.white70,
                            fontSize: 13.5,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryPanel() {
    switch (_category) {
      case _EditorCategory.tune:
        return _sliderPanel([
          for (final t in _LightingTool.values)
            _ToolSpec(
              'l_${t.name}',
              t.label,
              t.icon,
              _lighting[t] ?? 0.0,
              t.min,
              t.max,
              (v) => _lighting[t] = v,
            ),
        ]);
      case _EditorCategory.colour:
        return _colourPanel();
      case _EditorCategory.effects:
        return _effectsPanel();
      case _EditorCategory.filters:
        return _filtersPanel();
      case _EditorCategory.markup:
        return _markupPanel();
      case _EditorCategory.heal:
        return _healPanel();
      case _EditorCategory.clipper:
        return _clipperPanel();
    }
  }

  Widget _healPanel() {
    return SizedBox(
      height: 112,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _CropCircleButton(
                  icon: Icons.undo_rounded,
                  enabled: _healStrokes.isNotEmpty,
                  onTap: _healStrokes.isEmpty
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          _pushHistory();
                          setState(_healStrokes.removeLast);
                          unawaited(_updateSharpPreview());
                        },
                ),
                const SizedBox(width: 8),
                _CropCircleButton(
                  icon: Icons.delete_sweep_rounded,
                  enabled: _healStrokes.isNotEmpty,
                  onTap: _healStrokes.isEmpty
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          _pushHistory();
                          setState(_healStrokes.clear);
                          unawaited(_updateSharpPreview());
                        },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Paint over spots or dust to blend',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                const Text(
                  'Brush',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      activeTrackColor: _handleColor,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                    ),
                    child: Slider(
                      value: _healBrushSize.clamp(0.012, 0.09),
                      min: 0.012,
                      max: 0.09,
                      onChanged: (v) => setState(() => _healBrushSize = v),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _clipperPanel() {
    final hasCutout = _clipCutoutBytes != null;
    final selectedSticker = _selectedStickerId == null
        ? null
        : _stickerLayers.where((e) => e.id == _selectedStickerId).firstOrNull;
    return SizedBox(
      height: selectedSticker != null ? 132 : 112,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _CropCircleButton(
                  icon: Icons.auto_awesome_rounded,
                  active: hasCutout,
                  enabled: _lastClipSeed != null,
                  onTap: _lastClipSeed == null
                      ? null
                      : () => unawaited(_segmentSubjectAt(_lastClipSeed!)),
                ),
                const SizedBox(width: 8),
                _CropCircleButton(
                  icon: Icons.clear_rounded,
                  enabled: hasCutout || selectedSticker != null,
                  onTap: () {
                    setState(() {
                      if (selectedSticker != null) {
                        _pushHistory();
                        _stickerLayers.removeWhere(
                          (e) => e.id == selectedSticker.id,
                        );
                        _selectedStickerId = null;
                      } else {
                        _clearClipCutout();
                      }
                    });
                  },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    selectedSticker != null
                        ? 'Drag sticker layer on canvas'
                        : 'Tap or hold a subject to isolate',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.75),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          if (selectedSticker != null)
            _buildSlider(
              'Layer size',
              selectedSticker.scale.clamp(0.15, 1.2),
              0.15,
              1.2,
              (v) => setState(() => selectedSticker.scale = v),
              () {
                _pushHistory();
                setState(() => selectedSticker.scale = 0.55);
              },
              percentOnly: true,
              onStart: _pushHistory,
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  const Text(
                    'Sensitivity',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        activeTrackColor: _handleColor,
                        inactiveTrackColor: Colors.white24,
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        value: _clipTolerance.clamp(0.08, 0.55),
                        min: 0.08,
                        max: 0.55,
                        onChanged: (v) => setState(() => _clipTolerance = v),
                        onChangeEnd: (_) {
                          final seed = _lastClipSeed;
                          if (seed != null) {
                            unawaited(_segmentSubjectAt(seed));
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _clearClipCutout() {
    _clipCutoutImage?.dispose();
    _clipCutoutImage = null;
    _clipCutoutBytes = null;
    _clipOutlineNorm = const [];
    _clipBoundsNorm = null;
    _lastClipSeed = null;
  }

  Future<void> _segmentSubjectAt(Offset normSeed) async {
    final src = _decodedImage;
    if (src == null || _segmenting) return;
    HapticFeedback.mediumImpact();
    _lastClipSeed = normSeed;
    setState(() => _segmenting = true);
    try {
      final scale = math.min(1.0, 512 / math.max(src.width, src.height));
      final w = math.max(1, (src.width * scale).round());
      final h = math.max(1, (src.height * scale).round());
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      canvas.save();
      canvas.translate(w / 2.0, h / 2.0);
      if (_flipHorizontal) canvas.scale(-1.0, 1.0);
      if (_quarterTurns != 0) canvas.rotate(_quarterTurns * (math.pi / 2));
      final drawW = _quarterTurns.isOdd ? h.toDouble() : w.toDouble();
      final drawH = _quarterTurns.isOdd ? w.toDouble() : h.toDouble();
      canvas.drawImageRect(
        src,
        Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
        Rect.fromCenter(center: Offset.zero, width: drawW, height: drawH),
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
      final pic = rec.endRecording();
      final small = await pic.toImage(w, h);
      pic.dispose();
      final raw = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
      small.dispose();
      if (raw == null) {
        if (mounted) setState(() => _segmenting = false);
        return;
      }
      final result = await compute(
        _segmentSubjectRgba,
        _SegmentArgs(
          raw.buffer.asUint8List(),
          w,
          h,
          normSeed.dx.clamp(0.0, 1.0),
          normSeed.dy.clamp(0.0, 1.0),
          _clipTolerance,
        ),
      );
      final cropW = math.max(1, result.cropRight - result.cropLeft + 1);
      final cropH = math.max(1, result.cropBottom - result.cropTop + 1);
      final cutoutImg = await _imageFromRgba(result.rgba, cropW, cropH);
      final pngData = await cutoutImg.toByteData(
        format: ui.ImageByteFormat.png,
      );
      final pngBytes = pngData?.buffer.asUint8List();
      if (!mounted) {
        cutoutImg.dispose();
        return;
      }
      _clipCutoutImage?.dispose();
      setState(() {
        _clipCutoutImage = cutoutImg;
        _clipCutoutBytes = pngBytes;
        _clipOutlineNorm = [
          for (var i = 0; i < result.outlineXs.length; i++)
            Offset(result.outlineXs[i], result.outlineYs[i]),
        ];
        _clipBoundsNorm = Rect.fromLTRB(
          result.cropLeft / w,
          result.cropTop / h,
          (result.cropRight + 1) / w,
          (result.cropBottom + 1) / h,
        );
        _segmenting = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _segmenting = false);
        showSolariumToast(context, 'Could not isolate subject', bottom: 140);
      }
    }
  }

  Future<String?> _writeTempCutout() async {
    final bytes = _clipCutoutBytes;
    if (bytes == null) return null;
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/solarium_cutout_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<void> _copyCutoutSticker() async {
    final path = await _writeTempCutout();
    if (path == null || !mounted) return;
    await Clipboard.setData(ClipboardData(text: path));
    if (mounted) {
      showSolariumToast(context, 'Sticker copied to clipboard', bottom: 140);
    }
  }

  Future<void> _saveCutoutPng() async {
    final bytes = _clipCutoutBytes;
    if (bytes == null || !mounted) return;
    final name = 'cutout_${DateTime.now().millisecondsSinceEpoch}.png';
    await PhotoManager.editor.saveImage(bytes, filename: name, title: name);
    await widget.controller.loadDeviceMedia();
    if (mounted) {
      showSolariumToast(context, 'Saved transparent cutout PNG', bottom: 140);
    }
  }

  Future<void> _shareCutoutPng() async {
    final path = await _writeTempCutout();
    if (path == null) return;
    try {
      await const MethodChannel('solarium/device_storage').invokeMethod<void>(
        'shareFiles',
        {
          'paths': [path],
        },
      );
    } catch (_) {
      if (mounted) {
        showSolariumToast(context, 'Could not share cutout', bottom: 140);
      }
    }
  }

  void _useCutoutAsLayer() {
    final img = _clipCutoutImage;
    final bytes = _clipCutoutBytes;
    if (img == null || bytes == null) return;
    HapticFeedback.lightImpact();
    _pushHistory();
    final center = _clipBoundsNorm?.center ?? const Offset(0.5, 0.5);
    final layer = _StickerLayer(
      id: 'stk_${_nextStickerId++}',
      image: img,
      pngBytes: bytes,
      position: center,
      scale: (_clipBoundsNorm?.width ?? 0.5).clamp(0.2, 0.9),
    );
    setState(() {
      _stickerLayers.add(layer);
      _selectedStickerId = layer.id;
      _clipCutoutImage = null;
      _clipCutoutBytes = null;
      _clipOutlineNorm = const [];
      _clipBoundsNorm = null;
    });
    showSolariumToast(context, 'Added cutout as layer', bottom: 140);
  }

  Widget _colourPanel() {
    final specs = [
      for (final t in _ColourTool.values)
        _ToolSpec(
          'c_${t.name}',
          t.label,
          t.icon,
          _colour[t] ?? 0.0,
          t.min,
          t.max,
          (v) => _colour[t] = v,
        ),
    ];
    final hslSelected = _activeId == 'c_hsl';
    final splitSelected = _activeId == 'c_split';
    _ToolSpec? active;
    if (!hslSelected && !splitSelected) {
      for (final sp in specs) {
        if (sp.id == _activeId) active = sp;
      }
    }
    final activeAdj = _hsl[_activeHslChannel] ?? const _HslAdjustment();
    final activeZone =
        _splitTone[_activeToneZone] ?? const _SplitToneZoneValues();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (active != null)
          _buildSlider(
            active.label,
            active.value.clamp(active.min, active.max),
            active.min,
            active.max,
            (v) => setState(() => active!.set(v)),
            () {
              _pushHistory();
              setState(() => active!.set(0.0));
            },
            onStart: _pushHistory,
          )
        else if (hslSelected)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _HslChannel.values.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final ch = _HslChannel.values[index];
                      final isChSelected = _activeHslChannel == ch;
                      final isChEdited = !(_hsl[ch]?.isNeutral ?? true);
                      return Material(
                        color: isChSelected
                            ? const Color(0xFF343140)
                            : const Color(0xFF1A1A20),
                        shape: StadiumBorder(
                          side: BorderSide(
                            color: isChSelected
                                ? _handleColor
                                : (isChEdited
                                      ? ch.swatch
                                      : Colors.transparent),
                            width: 1.2,
                          ),
                        ),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _activeHslChannel = ch);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: ch.swatch,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  ch.label,
                                  style: TextStyle(
                                    color: isChSelected
                                        ? Colors.white
                                        : Colors.white70,
                                    fontSize: 11.5,
                                    fontWeight: isChSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 6),
                _buildSlider(
                  'Hue',
                  activeAdj.hue,
                  -1.0,
                  1.0,
                  (v) => setState(
                    () => _hsl[_activeHslChannel] = activeAdj.copyWith(hue: v),
                  ),
                  () {
                    _pushHistory();
                    setState(
                      () =>
                          _hsl[_activeHslChannel] = activeAdj.copyWith(hue: 0),
                    );
                    unawaited(_updateSharpPreview());
                  },
                  onStart: _pushHistory,
                  onEnd: () => unawaited(_updateSharpPreview()),
                ),
                _buildSlider(
                  'Saturation',
                  activeAdj.saturation,
                  -1.0,
                  1.0,
                  (v) => setState(
                    () => _hsl[_activeHslChannel] = activeAdj.copyWith(
                      saturation: v,
                    ),
                  ),
                  () {
                    _pushHistory();
                    setState(
                      () => _hsl[_activeHslChannel] = activeAdj.copyWith(
                        saturation: 0,
                      ),
                    );
                    unawaited(_updateSharpPreview());
                  },
                  onStart: _pushHistory,
                  onEnd: () => unawaited(_updateSharpPreview()),
                ),
                _buildSlider(
                  'Lightness',
                  activeAdj.lightness,
                  -1.0,
                  1.0,
                  (v) => setState(
                    () => _hsl[_activeHslChannel] = activeAdj.copyWith(
                      lightness: v,
                    ),
                  ),
                  () {
                    _pushHistory();
                    setState(
                      () => _hsl[_activeHslChannel] = activeAdj.copyWith(
                        lightness: 0,
                      ),
                    );
                    unawaited(_updateSharpPreview());
                  },
                  onStart: _pushHistory,
                  onEnd: () => unawaited(_updateSharpPreview()),
                ),
              ],
            ),
          )
        else if (splitSelected)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _ToneZone.values.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final zone = _ToneZone.values[index];
                      final isZoneSelected = _activeToneZone == zone;
                      final zv =
                          _splitTone[zone] ?? const _SplitToneZoneValues();
                      final dotColor = zv.isNeutral
                          ? Colors.white30
                          : HSLColor.fromAHSL(1.0, zv.hue, 0.9, 0.6).toColor();
                      return Material(
                        color: isZoneSelected
                            ? const Color(0xFF343140)
                            : const Color(0xFF1A1A20),
                        shape: StadiumBorder(
                          side: BorderSide(
                            color: isZoneSelected
                                ? _handleColor
                                : (zv.isNeutral
                                      ? Colors.transparent
                                      : dotColor),
                            width: 1.2,
                          ),
                        ),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _activeToneZone = zone);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: dotColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  zone.label,
                                  style: TextStyle(
                                    color: isZoneSelected
                                        ? Colors.white
                                        : Colors.white70,
                                    fontSize: 11.5,
                                    fontWeight: isZoneSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 6),
                _buildSlider(
                  'Hue',
                  activeZone.hue,
                  0.0,
                  360.0,
                  (v) => setState(
                    () => _splitTone[_activeToneZone] = activeZone.copyWith(
                      hue: v,
                    ),
                  ),
                  () {
                    _pushHistory();
                    setState(
                      () => _splitTone[_activeToneZone] = activeZone.copyWith(
                        hue: 0.0,
                      ),
                    );
                    unawaited(_updateSharpPreview());
                  },
                  rawUnits: true,
                  unitSuffix: '°',
                  onStart: _pushHistory,
                  onEnd: () => unawaited(_updateSharpPreview()),
                ),
                _buildSlider(
                  'Intensity',
                  activeZone.intensity,
                  0.0,
                  1.0,
                  (v) => setState(
                    () => _splitTone[_activeToneZone] = activeZone.copyWith(
                      intensity: v,
                    ),
                  ),
                  () {
                    _pushHistory();
                    setState(
                      () => _splitTone[_activeToneZone] = activeZone.copyWith(
                        intensity: 0.0,
                      ),
                    );
                    unawaited(_updateSharpPreview());
                  },
                  percentOnly: true,
                  onStart: _pushHistory,
                  onEnd: () => unawaited(_updateSharpPreview()),
                ),
                _buildSlider(
                  'Balance',
                  _splitBalance,
                  -1.0,
                  1.0,
                  (v) => setState(() => _splitBalance = v),
                  () {
                    _pushHistory();
                    setState(() => _splitBalance = 0.0);
                    unawaited(_updateSharpPreview());
                  },
                  onStart: _pushHistory,
                  onEnd: () => unawaited(_updateSharpPreview()),
                ),
              ],
            ),
          ),
        SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: specs.length + 2,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              if (index == specs.length) {
                final isEdited = _hasHslChanges;
                return _buildToolCircle(
                  label: 'HSL',
                  icon: Icons.tune_rounded,
                  isSelected: hslSelected,
                  isEdited: isEdited,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _activeId = hslSelected ? null : 'c_hsl');
                  },
                );
              }
              if (index == specs.length + 1) {
                return _buildToolCircle(
                  label: 'Split Toning',
                  icon: Icons.gradient_rounded,
                  isSelected: splitSelected,
                  isEdited: _hasSplitToneChanges,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(
                      () => _activeId = splitSelected ? null : 'c_split',
                    );
                  },
                );
              }
              final sp = specs[index];
              final isSelected = _activeId == sp.id;
              final isEdited = sp.value.abs() > 0.005;
              return _buildToolCircle(
                label: sp.label,
                icon: sp.icon,
                isSelected: isSelected,
                isEdited: isEdited,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _activeId = isSelected ? null : sp.id);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildToolCircle({
    required String label,
    required IconData icon,
    required bool isSelected,
    required bool isEdited,
    required VoidCallback onTap,
  }) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: SizedBox(
      width: 68,
      height: 88,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isSelected || isEdited ? Colors.white : Colors.white70,
              fontSize: 11,
              fontWeight: isSelected || isEdited
                  ? FontWeight.w700
                  : FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: isSelected
                  ? const Color(0xFF343140)
                  : const Color(0xFF1A1A20),
              shape: BoxShape.circle,
              border: Border.all(
                color: isSelected
                    ? _handleColor
                    : (isEdited ? Colors.white38 : Colors.transparent),
                width: 1.5,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, color: Colors.white, size: 22),
                if (isEdited)
                  Positioned(
                    bottom: 6,
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: const BoxDecoration(
                        color: _handleColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _effectsPanel() {
    final specs = [
      for (final t in _EffectTool.values)
        _ToolSpec(
          'e_${t.name}',
          t.label,
          t.icon,
          _effectValue(t),
          t == _EffectTool.ambiance ? -1.0 : 0.0,
          1.0,
          (v) => _effects[t] = v,
        ),
    ];
    final textSelected = _activeId == 'e_text';
    _ToolSpec? active;
    if (!textSelected) {
      for (final sp in specs) {
        if (sp.id == _activeId) active = sp;
      }
    }
    final selectedText = _selectedTextId == null
        ? null
        : _textOverlays.where((e) => e.id == _selectedTextId).firstOrNull;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (active != null)
          _buildSlider(
            active.label,
            active.value.clamp(active.min, active.max),
            active.min,
            active.max,
            (v) => setState(() => active!.set(v)),
            () {
              _pushHistory();
              setState(() => active!.set(0.0));
              if (active!.id == 'e_sharpen') _updateSharpPreview();
            },
            onStart: _pushHistory,
            onEnd: active.id == 'e_sharpen' ? _updateSharpPreview : null,
          )
        else if (textSelected)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _textActionChip(
                        icon: Icons.add_rounded,
                        label: 'Add Text',
                        onTap: () => unawaited(_promptAddOrEditText()),
                      ),
                      if (selectedText != null) ...[
                        const SizedBox(width: 8),
                        _textActionChip(
                          icon: Icons.edit_rounded,
                          label: 'Edit',
                          onTap: () => unawaited(
                            _promptAddOrEditText(existing: selectedText),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _textActionChip(
                          icon: Icons.font_download_outlined,
                          label: _fontLabelFor(selectedText.fontFamily),
                          onTap: () => unawaited(_showFontPicker(selectedText)),
                        ),
                        const SizedBox(width: 8),
                        _textActionChip(
                          icon: Icons.delete_outline_rounded,
                          label: 'Delete',
                          onTap: () {
                            _pushHistory();
                            setState(() {
                              _textOverlays.removeWhere(
                                (e) => e.id == selectedText.id,
                              );
                              _selectedTextId = null;
                            });
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                if (selectedText != null) ...[
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final c in _penColors)
                          GestureDetector(
                            onTap: () {
                              _pushHistory();
                              setState(() => selectedText.color = c);
                            },
                            child: Container(
                              width: 26,
                              height: 26,
                              margin: const EdgeInsets.only(right: 10),
                              decoration: BoxDecoration(
                                color: c,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selectedText.color == c
                                      ? _handleColor
                                      : Colors.white24,
                                  width: selectedText.color == c ? 2.5 : 1,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  _buildSlider(
                    'Size',
                    selectedText.fontSize.clamp(0.03, 0.22),
                    0.03,
                    0.22,
                    (v) => setState(() => selectedText.fontSize = v),
                    () {
                      _pushHistory();
                      setState(() => selectedText.fontSize = 0.08);
                    },
                    percentOnly: true,
                    onStart: _pushHistory,
                  ),
                  _buildSlider(
                    'Rotate',
                    (selectedText.rotation * 180 / math.pi).clamp(-180.0, 180.0),
                    -180.0,
                    180.0,
                    (v) => setState(
                      () => selectedText.rotation = v * math.pi / 180,
                    ),
                    () {
                      _pushHistory();
                      setState(() => selectedText.rotation = 0.0);
                    },
                    rawUnits: true,
                    unitSuffix: '°',
                    onStart: _pushHistory,
                  ),
                ],
              ],
            ),
          ),
        SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: specs.length + 1,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              if (index == specs.length) {
                return _buildToolCircle(
                  label: 'Text',
                  icon: Icons.title_rounded,
                  isSelected: textSelected,
                  isEdited: _textOverlays.isNotEmpty,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _activeId = textSelected ? null : 'e_text';
                      if (!textSelected &&
                          _selectedTextId == null &&
                          _textOverlays.isNotEmpty) {
                        _selectedTextId = _textOverlays.last.id;
                      }
                    });
                  },
                );
              }
              final sp = specs[index];
              final isSelected = _activeId == sp.id;
              final isEdited = sp.value.abs() > 0.005;
              return _buildToolCircle(
                label: sp.label,
                icon: sp.icon,
                isSelected: isSelected,
                isEdited: isEdited,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _activeId = isSelected ? null : sp.id);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _textActionChip({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) => Material(
    color: const Color(0xFF1E1E24),
    shape: const StadiumBorder(),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 16),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  String _fontLabelFor(String? family) {
    if (family == null) return 'Default';
    for (final f in _bundledEditorFonts) {
      if (f.$2 == family) return f.$1;
    }
    if (_customFonts.containsKey(family)) {
      return family.replaceFirst('EditorFont_', '');
    }
    return 'Font';
  }

  Future<void> _promptAddOrEditText({_TextOverlay? existing}) async {
    final textCtrl = TextEditingController(text: existing?.text ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: Text(
          existing == null ? 'Add text' : 'Edit text',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Enter text',
            hintStyle: TextStyle(color: Colors.white38),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Colors.white70),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, textCtrl.text.trim()),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    textCtrl.dispose();
    if (result == null || result.isEmpty || !mounted) return;
    _pushHistory();
    setState(() {
      if (existing != null) {
        existing.text = result;
        _selectedTextId = existing.id;
      } else {
        final overlay = _TextOverlay(
          id: 'txt_${_nextTextId++}',
          text: result,
          color: _penColor,
        );
        _textOverlays.add(overlay);
        _selectedTextId = overlay.id;
      }
    });
  }

  Future<void> _showFontPicker(_TextOverlay overlay) async {
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      Theme.of(context).brightness,
    );
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1A1A20),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final customEntries = _customFonts.entries.toList();
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white30,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text(
                        'Font',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () async {
                          final path = await pickFileInApp(
                            context: context,
                            ctrl: widget.controller,
                            palette: palette,
                            title: 'Select font (.ttf / .otf)',
                            extensions: const ['.ttf', '.otf'],
                          );
                          if (path == null) return;
                          final family = await _registerCustomFont(path);
                          if (!mounted) return;
                          if (family != null) {
                            _pushHistory();
                            setState(() => overlay.fontFamily = family);
                            setSheetState(() {});
                          } else {
                            showSolariumToast(
                              context,
                              'Could not load font file',
                            );
                          }
                        },
                        icon: const Icon(
                          Icons.file_upload_outlined,
                          size: 18,
                          color: _handleColor,
                        ),
                        label: const Text(
                          'Import .ttf / .otf',
                          style: TextStyle(
                            color: _handleColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final font in _bundledEditorFonts)
                          ListTile(
                            title: Text(
                              font.$1,
                              style: TextStyle(
                                color: Colors.white,
                                fontFamily: font.$2,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            trailing: overlay.fontFamily == font.$2
                                ? const Icon(
                                    Icons.check_rounded,
                                    color: _handleColor,
                                  )
                                : null,
                            onTap: () {
                              _pushHistory();
                              setState(() => overlay.fontFamily = font.$2);
                              Navigator.pop(sheetCtx);
                            },
                          ),
                        for (final entry in customEntries)
                          ListTile(
                            title: Text(
                              entry.key.replaceFirst('EditorFont_', ''),
                              style: TextStyle(
                                color: Colors.white,
                                fontFamily: entry.key,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: const Text(
                              'Custom font',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 11,
                              ),
                            ),
                            trailing: overlay.fontFamily == entry.key
                                ? const Icon(
                                    Icons.check_rounded,
                                    color: _handleColor,
                                  )
                                : null,
                            onTap: () {
                              _pushHistory();
                              setState(() => overlay.fontFamily = entry.key);
                              Navigator.pop(sheetCtx);
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _sliderPanel(List<_ToolSpec> specs) {
    _ToolSpec? active;
    for (final sp in specs) {
      if (sp.id == _activeId) active = sp;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (active != null)
          _buildSlider(
            active.label,
            active.value.clamp(active.min, active.max),
            active.min,
            active.max,
            (v) => setState(() => active!.set(v)),
            () {
              _pushHistory();
              setState(() => active!.set(0.0));
              if (active!.id == 'e_sharpen') _updateSharpPreview();
            },
            onStart: _pushHistory,
            onEnd: active.id == 'e_sharpen' ? _updateSharpPreview : null,
          ),
        SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: specs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final sp = specs[index];
              final isSelected = _activeId == sp.id;
              final isEdited = sp.value.abs() > 0.005;
              return _buildToolCircle(
                label: sp.label,
                icon: sp.icon,
                isSelected: isSelected,
                isEdited: isEdited,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _activeId = isSelected ? null : sp.id);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _filtersPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_filterIdx > 0)
          _buildSlider(
            'Intensity',
            _filterStrength,
            0.0,
            1.0,
            (v) => setState(() => _filterStrength = v),
            () {
              _pushHistory();
              setState(() => _filterStrength = 1.0);
            },
            percentOnly: true,
            onStart: _pushHistory,
          ),
        SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _filterPresets.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final f = _filterPresets[i];
              final selected = _filterIdx == i;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (_filterIdx == i) return;
                  HapticFeedback.selectionClick();
                  _pushHistory();
                  setState(() {
                    _filterIdx = i;
                    _filterStrength = 1.0;
                  });
                },
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      f.name,
                      style: TextStyle(
                        color: selected ? Colors.white : Colors.white70,
                        fontSize: 11,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: 62,
                      height: 62,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? _handleColor : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: ClipOval(
                        child: _decodedImage == null
                            ? const SizedBox.shrink()
                            : ColorFiltered(
                                colorFilter: ColorFilter.matrix(f.matrix),
                                child: RawImage(
                                  image: _decodedImage,
                                  fit: BoxFit.cover,
                                  filterQuality: FilterQuality.low,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _markupPanel() {
    return SizedBox(
      height: 112,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _CropCircleButton(
                  icon: Icons.undo_rounded,
                  enabled: _strokes.isNotEmpty,
                  onTap: _strokes.isEmpty
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          _pushHistory();
                          setState(_strokes.removeLast);
                        },
                ),
                const SizedBox(width: 8),
                _CropCircleButton(
                  icon: Icons.delete_sweep_rounded,
                  enabled: _strokes.isNotEmpty,
                  onTap: _strokes.isEmpty
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          _pushHistory();
                          setState(_strokes.clear);
                        },
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: SizedBox(
                    height: 42,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _penColors.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final c = _penColors[index];
                        final isSelected = _penColor == c;
                        return Center(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _penColor = c);
                            },
                            child: Container(
                              width: 34,
                              height: 34,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isSelected
                                      ? _handleColor
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: c,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white24,
                                    width: 1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                const Text(
                  'Size',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      activeTrackColor: _handleColor,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                    ),
                    child: Slider(
                      value: _penWidth,
                      min: 0.003,
                      max: 0.03,
                      onChanged: (v) => setState(() => _penWidth = v),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
    VoidCallback onReset, {
    bool percentOnly = false,
    bool rawUnits = false,
    String unitSuffix = '',
    VoidCallback? onStart,
    VoidCallback? onEnd,
  }) {
    final displayInt = rawUnits ? value.round() : (value * 100).round();
    final formatted = displayInt > 0 && !percentOnly && !rawUnits
        ? '+$displayInt$unitSuffix'
        : '$displayInt$unitSuffix';
    final showReset = percentOnly
        ? value < 0.995 && (min == 0.0 ? value > 0.005 : true)
        : value.abs() > 0.005;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatted,
                style: const TextStyle(
                  color: _handleColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              if (showReset)
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onReset();
                  },
                  child: const Text(
                    'Reset',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: _handleColor,
              inactiveTrackColor: Colors.white24,
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: value,
              min: min,
              max: max,
              onChangeStart: onStart == null ? null : (_) => onStart(),
              onChanged: onChanged,
              onChangeEnd: onEnd == null ? null : (_) => onEnd(),
            ),
          ),
        ],
      ),
    );
  }
}

void _paintStrokes(Canvas canvas, Rect box, List<_Stroke> strokes) {
  canvas.save();
  canvas.clipRect(box);
  for (final st in strokes) {
    if (st.points.isEmpty) continue;
    final w = st.width * box.width;
    Offset map(Offset q) =>
        Offset(box.left + q.dx * box.width, box.top + q.dy * box.height);
    if (st.points.length == 1) {
      canvas.drawCircle(
        map(st.points.first),
        w / 2,
        Paint()..color = st.color,
      );
      continue;
    }
    final paint = Paint()
      ..color = st.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final first = map(st.points.first);
    final path = Path()..moveTo(first.dx, first.dy);
    for (var i = 1; i < st.points.length; i++) {
      final q = map(st.points[i]);
      path.lineTo(q.dx, q.dy);
    }
    canvas.drawPath(path, paint);
  }
  canvas.restore();
}

void _paintStickerLayers(
  Canvas canvas,
  Rect box,
  List<_StickerLayer> layers, {
  String? selectedId,
}) {
  if (layers.isEmpty) return;
  canvas.save();
  canvas.clipRect(box);
  for (final l in layers) {
    final center = Offset(
      box.left + l.position.dx * box.width,
      box.top + l.position.dy * box.height,
    );
    final w = box.width * l.scale;
    final aspect = l.image.height / math.max(1, l.image.width);
    final h = w * aspect;
    final dst = Rect.fromCenter(center: center, width: w, height: h);
    final src = Rect.fromLTWH(
      0,
      0,
      l.image.width.toDouble(),
      l.image.height.toDouble(),
    );
    canvas.drawImageRect(
      l.image,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
    if (l.id == selectedId) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(dst, const Radius.circular(8)),
        Paint()
          ..color = const Color(0xFFD8D0F0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
  }
  canvas.restore();
}

void _paintClipOutline(Canvas canvas, Rect box, List<Offset> points) {
  if (points.isEmpty) return;
  canvas.save();
  canvas.clipRect(box);
  final glowPaint = Paint()
    ..color = const Color(0x88D8D0F0)
    ..strokeWidth = 5
    ..strokeCap = StrokeCap.round;
  final dotPaint = Paint()
    ..color = Colors.white
    ..strokeWidth = 2.2
    ..strokeCap = StrokeCap.round;
  final screenPts = <Offset>[
    for (final p in points)
      Offset(box.left + p.dx * box.width, box.top + p.dy * box.height),
  ];
  canvas.drawPoints(ui.PointMode.points, screenPts, glowPaint);
  canvas.drawPoints(ui.PointMode.points, screenPts, dotPaint);
  canvas.restore();
}

void _paintTextOverlays(
  Canvas canvas,
  Rect box,
  List<_TextOverlay> overlays, {
  String? selectedId,
}) {
  if (overlays.isEmpty) return;
  canvas.save();
  canvas.clipRect(box);
  for (final t in overlays) {
    final center = Offset(
      box.left + t.position.dx * box.width,
      box.top + t.position.dy * box.height,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: t.text,
        style: TextStyle(
          color: t.color,
          fontSize: (t.fontSize * box.width).clamp(10.0, 400.0),
          fontWeight: FontWeight.w700,
          fontFamily: t.fontFamily,
          shadows: const [
            Shadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 1)),
          ],
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();

    canvas.save();
    canvas.translate(center.dx, center.dy);
    if (t.rotation != 0.0) canvas.rotate(t.rotation);
    if (t.id == selectedId) {
      final selRect = Rect.fromCenter(
        center: Offset.zero,
        width: tp.width + 16,
        height: tp.height + 10,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(selRect, const Radius.circular(6)),
        Paint()
          ..color = const Color(0xFFD8D0F0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
  }
  canvas.restore();
}

class _CropCircleButton extends StatelessWidget {
  const _CropCircleButton({
    required this.icon,
    required this.onTap,
    this.active = false,
    this.enabled = true,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final bool active;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final canTap = enabled && onTap != null;
    return Material(
      color: active ? const Color(0xFF3A3548) : const Color(0xFF1E1E24),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: canTap ? onTap : null,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(
            icon,
            color: canTap ? Colors.white : Colors.white24,
            size: 20,
          ),
        ),
      ),
    );
  }
}

class _CropCanvasPainter extends CustomPainter {
  const _CropCanvasPainter({
    required this.image,
    required this.imageBox,
    required this.cropRect,
    required this.quarterTurns,
    required this.flipHorizontal,
    required this.showGrid,
    this.showCropOverlay = false,
    required this.handleColor,
    this.colorFilter,
    this.vignette = 0.0,
    this.blur = 0.0,
    this.strokes = const [],
    this.stickerLayers = const [],
    this.selectedStickerId,
    this.clipOutline = const [],
    this.textOverlays = const [],
    this.selectedTextId,
  });

  final double blur;
  final List<_Stroke> strokes;
  final List<_StickerLayer> stickerLayers;
  final String? selectedStickerId;
  final List<Offset> clipOutline;
  final List<_TextOverlay> textOverlays;
  final String? selectedTextId;
  final ui.Image image;
  final Rect imageBox;
  final Rect cropRect;
  final int quarterTurns;
  final bool flipHorizontal;
  final bool showGrid;
  final bool showCropOverlay;
  final Color handleColor;
  final ColorFilter? colorFilter;
  final double vignette;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(imageBox.center.dx, imageBox.center.dy);
    if (flipHorizontal) {
      canvas.scale(-1.0, 1.0);
    }
    if (quarterTurns != 0) {
      canvas.rotate(quarterTurns * (math.pi / 2));
    }
    final drawSize = quarterTurns.isOdd
        ? Size(imageBox.height, imageBox.width)
        : Size(imageBox.width, imageBox.height);
    final dst = Rect.fromCenter(
      center: Offset.zero,
      width: drawSize.width,
      height: drawSize.height,
    );
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final imgPaint = Paint()..filterQuality = FilterQuality.medium;
    if (colorFilter != null) {
      imgPaint.colorFilter = colorFilter;
    }
    if (blur > 0.0001) {
      final sg = blur * imageBox.width;
      imgPaint.imageFilter = ui.ImageFilter.blur(
        sigmaX: sg,
        sigmaY: sg,
        tileMode: TileMode.clamp,
      );
    }
    canvas.drawImageRect(image, src, dst, imgPaint);
    canvas.restore();
    _paintStrokes(canvas, imageBox, strokes);
    _paintStickerLayers(
      canvas,
      imageBox,
      stickerLayers,
      selectedId: selectedStickerId,
    );
    _paintClipOutline(canvas, imageBox, clipOutline);
    _paintTextOverlays(
      canvas,
      imageBox,
      textOverlays,
      selectedId: selectedTextId,
    );

    final activeRect = Rect.fromLTRB(
      imageBox.left + cropRect.left * imageBox.width,
      imageBox.top + cropRect.top * imageBox.height,
      imageBox.left + cropRect.right * imageBox.width,
      imageBox.top + cropRect.bottom * imageBox.height,
    );

    if (vignette > 0.005) {
      canvas.drawRect(
        activeRect,
        Paint()
          ..shader = RadialGradient(
            radius: 0.85,
            colors: [
              Colors.transparent,
              Colors.black.withValues(
                alpha: (vignette * 0.78).clamp(0.0, 0.85),
              ),
            ],
            stops: const [0.42, 1.0],
          ).createShader(activeRect),
      );
    }

    if (!showCropOverlay) return;

    // Dim outside crop rectangle
    final dimPath = Path()
      ..addRect(imageBox)
      ..addRect(activeRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      dimPath,
      Paint()..color = Colors.black.withValues(alpha: 0.58),
    );

    // Border around crop rectangle
    canvas.drawRect(
      activeRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Rule-of-thirds grid lines
    if (showGrid) {
      final gridPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.30)
        ..strokeWidth = 0.8;
      for (var i = 1; i <= 2; i++) {
        final x = activeRect.left + activeRect.width * (i / 3);
        final y = activeRect.top + activeRect.height * (i / 3);
        canvas.drawLine(
          Offset(x, activeRect.top),
          Offset(x, activeRect.bottom),
          gridPaint,
        );
        canvas.drawLine(
          Offset(activeRect.left, y),
          Offset(activeRect.right, y),
          gridPaint,
        );
      }
    }

    // Crisp L-shaped corner handles
    const arm = 22.0;
    final cornerPaint = Paint()
      ..color = handleColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.square;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(activeRect.left, activeRect.top + arm)
        ..lineTo(activeRect.left, activeRect.top)
        ..lineTo(activeRect.left + arm, activeRect.top),
      cornerPaint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(activeRect.right - arm, activeRect.top)
        ..lineTo(activeRect.right, activeRect.top)
        ..lineTo(activeRect.right, activeRect.top + arm),
      cornerPaint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(activeRect.left, activeRect.bottom - arm)
        ..lineTo(activeRect.left, activeRect.bottom)
        ..lineTo(activeRect.left + arm, activeRect.bottom),
      cornerPaint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(activeRect.right - arm, activeRect.bottom)
        ..lineTo(activeRect.right, activeRect.bottom)
        ..lineTo(activeRect.right, activeRect.bottom - arm),
      cornerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CropCanvasPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.imageBox != imageBox ||
      oldDelegate.cropRect != cropRect ||
      oldDelegate.quarterTurns != quarterTurns ||
      oldDelegate.flipHorizontal != flipHorizontal ||
      oldDelegate.showGrid != showGrid ||
      oldDelegate.showCropOverlay != showCropOverlay ||
      true;
}

class _SharpArgs {
  const _SharpArgs(this.rgba, this.w, this.h, this.amount);
  final Uint8List rgba;
  final int w;
  final int h;
  final double amount;
}

Future<ui.Image> _imageFromRgba(Uint8List rgba, int w, int h) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

/// Unsharp mask: out = orig + k * (orig - boxBlur3x3(orig)).
Uint8List _sharpenRgba(_SharpArgs a) {
  final w = a.w;
  final h = a.h;
  final src = a.rgba;
  final k = a.amount * 1.6;
  final tmp = Uint8List(src.length);
  final out = Uint8List.fromList(src);
  for (var y = 0; y < h; y++) {
    final row = y * w * 4;
    for (var x = 0; x < w; x++) {
      final xl = (x > 0 ? x - 1 : x) * 4;
      final xr = (x < w - 1 ? x + 1 : x) * 4;
      final i = row + x * 4;
      for (var c = 0; c < 3; c++) {
        tmp[i + c] = (src[row + xl + c] + src[i + c] + src[row + xr + c]) ~/ 3;
      }
    }
  }
  for (var y = 0; y < h; y++) {
    final yu = (y > 0 ? y - 1 : y) * w * 4;
    final yd = (y < h - 1 ? y + 1 : y) * w * 4;
    final row = y * w * 4;
    for (var x = 0; x < w; x++) {
      final xo = x * 4;
      for (var c = 0; c < 3; c++) {
        final blur = (tmp[yu + xo + c] + tmp[row + xo + c] + tmp[yd + xo + c]) ~/ 3;
        final o = src[row + xo + c];
        final v = o + k * (o - blur);
        out[row + xo + c] = v < 0 ? 0 : (v > 255 ? 255 : v.round());
      }
    }
  }
  return out;
}

class _HslArgs {
  const _HslArgs(this.rgba, this.params);
  final Uint8List rgba;
  /// Packed quadruples: [centerHue, hueShift, satShift, lightShift] per channel.
  final List<double> params;
}

/// Applies targeted-channel Hue, Saturation, and Lightness adjustments in RGBA.
Uint8List _applyHslRgba(_HslArgs a) {
  final out = Uint8List.fromList(a.rgba);
  final p = a.params;
  final channels = p.length ~/ 4;
  for (var i = 0; i < out.length; i += 4) {
    final r = out[i] / 255.0;
    final g = out[i + 1] / 255.0;
    final b = out[i + 2] / 255.0;

    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    final delta = maxC - minC;
    var l = (maxC + minC) * 0.5;
    if (delta < 1e-4) continue;

    var s = delta / (1.0 - (2.0 * l - 1.0).abs());
    double h;
    if (maxC == r) {
      h = 60.0 * (((g - b) / delta) % 6.0);
    } else if (maxC == g) {
      h = 60.0 * (((b - r) / delta) + 2.0);
    } else {
      h = 60.0 * (((r - g) / delta) + 4.0);
    }
    if (h < 0) h += 360.0;

    var dh = 0.0;
    var ds = 0.0;
    var dl = 0.0;
    for (var ch = 0; ch < channels; ch++) {
      final base = ch * 4;
      final shiftH = p[base + 1];
      final shiftS = p[base + 2];
      final shiftL = p[base + 3];
      if (shiftH.abs() <= 0.005 &&
          shiftS.abs() <= 0.005 &&
          shiftL.abs() <= 0.005) {
        continue;
      }
      final center = p[base];
      var dist = (h - center).abs();
      if (dist > 180.0) dist = 360.0 - dist;
      const halfWidth = 45.0;
      if (dist >= halfWidth) continue;
      final w = 0.5 * (1.0 + math.cos(math.pi * dist / halfWidth));
      dh += shiftH * 30.0 * w;
      ds += shiftS * w;
      dl += shiftL * 0.35 * w;
    }

    if (dh == 0.0 && ds == 0.0 && dl == 0.0) continue;
    h = (h + dh) % 360.0;
    if (h < 0) h += 360.0;
    s = (s * (1.0 + ds)).clamp(0.0, 1.0);
    l = (l + dl).clamp(0.0, 1.0);

    final c = (1.0 - (2.0 * l - 1.0).abs()) * s;
    final x = c * (1.0 - (((h / 60.0) % 2.0) - 1.0).abs());
    final m = l - c * 0.5;
    double nr;
    double ng;
    double nb;
    if (h < 60.0) {
      nr = c;
      ng = x;
      nb = 0;
    } else if (h < 120.0) {
      nr = x;
      ng = c;
      nb = 0;
    } else if (h < 180.0) {
      nr = 0;
      ng = c;
      nb = x;
    } else if (h < 240.0) {
      nr = 0;
      ng = x;
      nb = c;
    } else if (h < 300.0) {
      nr = x;
      ng = 0;
      nb = c;
    } else {
      nr = c;
      ng = 0;
      nb = x;
    }
    out[i] = ((nr + m) * 255.0).round().clamp(0, 255);
    out[i + 1] = ((ng + m) * 255.0).round().clamp(0, 255);
    out[i + 2] = ((nb + m) * 255.0).round().clamp(0, 255);
  }
  return out;
}

class _SplitToneArgs {
  const _SplitToneArgs(
    this.rgba,
    this.shadowHue,
    this.shadowIntensity,
    this.midHue,
    this.midIntensity,
    this.highHue,
    this.highIntensity,
    this.balance,
  );
  final Uint8List rgba;
  final double shadowHue;
  final double shadowIntensity;
  final double midHue;
  final double midIntensity;
  final double highHue;
  final double highIntensity;
  final double balance;
}

(double, double, double) _hueToRgbUnit(double hue) {
  final h = ((hue % 360.0) + 360.0) % 360.0;
  final x = 1.0 - (((h / 60.0) % 2.0) - 1.0).abs();
  if (h < 60) return (1.0, x, 0.0);
  if (h < 120) return (x, 1.0, 0.0);
  if (h < 180) return (0.0, 1.0, x);
  if (h < 240) return (0.0, x, 1.0);
  if (h < 300) return (x, 0.0, 1.0);
  return (1.0, 0.0, x);
}

/// Applies independent shadow/midtone/highlight colour grading in RGBA.
Uint8List _applySplitToneRgba(_SplitToneArgs a) {
  final out = Uint8List.fromList(a.rgba);
  final (sr, sg, sb) = _hueToRgbUnit(a.shadowHue);
  final (mr, mg, mb) = _hueToRgbUnit(a.midHue);
  final (hr, hg, hb) = _hueToRgbUnit(a.highHue);
  final pivot = (0.5 - a.balance * 0.25).clamp(0.15, 0.85);
  final si = a.shadowIntensity * 0.45;
  final mi = a.midIntensity * 0.35;
  final hi = a.highIntensity * 0.45;

  for (var i = 0; i < out.length; i += 4) {
    final r = out[i] / 255.0;
    final g = out[i + 1] / 255.0;
    final b = out[i + 2] / 255.0;
    final lum = (0.2126 * r + 0.7152 * g + 0.0722 * b).clamp(0.0, 1.0);

    final wShadow = (1.0 - (lum / pivot)).clamp(0.0, 1.0);
    final wHigh = ((lum - pivot) / (1.0 - pivot)).clamp(0.0, 1.0);
    final wMid = (1.0 - wShadow - wHigh).clamp(0.0, 1.0);

    final nr =
        r +
        (sr - 0.5) * wShadow * si +
        (mr - 0.5) * wMid * mi +
        (hr - 0.5) * wHigh * hi;
    final ng =
        g +
        (sg - 0.5) * wShadow * si +
        (mg - 0.5) * wMid * mi +
        (hg - 0.5) * wHigh * hi;
    final nb =
        b +
        (sb - 0.5) * wShadow * si +
        (mb - 0.5) * wMid * mi +
        (hb - 0.5) * wHigh * hi;

    out[i] = (nr * 255.0).round().clamp(0, 255);
    out[i + 1] = (ng * 255.0).round().clamp(0, 255);
    out[i + 2] = (nb * 255.0).round().clamp(0, 255);
  }
  return out;
}

class _HealStrokeData {
  const _HealStrokeData(this.width, this.xs, this.ys);
  final double width;
  final List<double> xs;
  final List<double> ys;
}

class _HealArgs {
  const _HealArgs(this.rgba, this.w, this.h, this.strokes);
  final Uint8List rgba;
  final int w;
  final int h;
  final List<_HealStrokeData> strokes;
}

/// Multi-pass boundary-inward diffusion inpainting for painted heal strokes.
Uint8List _applyHealRgba(_HealArgs a) {
  final w = a.w;
  final h = a.h;
  final n = w * h;
  final mask = Uint8List(n);
  final out = Uint8List.fromList(a.rgba);

  void stampCircle(int cx, int cy, int r) {
    final r2 = r * r;
    final y0 = math.max(0, cy - r);
    final y1 = math.min(h - 1, cy + r);
    final x0 = math.max(0, cx - r);
    final x1 = math.min(w - 1, cx + r);
    for (var y = y0; y <= y1; y++) {
      final dy = y - cy;
      for (var x = x0; x <= x1; x++) {
        final dx = x - cx;
        if (dx * dx + dy * dy <= r2) {
          mask[y * w + x] = 1;
        }
      }
    }
  }

  for (final s in a.strokes) {
    final r = math.max(2, (s.width * w * 0.5).round());
    for (var i = 0; i < s.xs.length; i++) {
      final cx = (s.xs[i] * w).round().clamp(0, w - 1);
      final cy = (s.ys[i] * h).round().clamp(0, h - 1);
      stampCircle(cx, cy, r);
      if (i > 0) {
        final px = (s.xs[i - 1] * w).round().clamp(0, w - 1);
        final py = (s.ys[i - 1] * h).round().clamp(0, h - 1);
        final dist = math.max((cx - px).abs(), (cy - py).abs());
        final steps = math.max(1, dist ~/ math.max(1, r ~/ 2));
        for (var k = 1; k < steps; k++) {
          final t = k / steps;
          stampCircle(
            (px + (cx - px) * t).round(),
            (py + (cy - py) * t).round(),
            r,
          );
        }
      }
    }
  }

  final known = Uint8List(n);
  for (var i = 0; i < n; i++) {
    known[i] = mask[i] == 0 ? 1 : 0;
  }

  // Fill inward from known border pixels for up to 18 passes.
  final nextKnown = List<int>.empty(growable: true);
  for (var pass = 0; pass < 18; pass++) {
    nextKnown.clear();
    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        final idx = row + x;
        if (known[idx] == 1) continue;
        var sumR = 0;
        var sumG = 0;
        var sumB = 0;
        var cnt = 0;
        for (var dy = -1; dy <= 1; dy++) {
          final ny = y + dy;
          if (ny < 0 || ny >= h) continue;
          for (var dx = -1; dx <= 1; dx++) {
            final nx = x + dx;
            if (nx < 0 || nx >= w) continue;
            final nIdx = ny * w + nx;
            if (known[nIdx] == 1) {
              final p = nIdx * 4;
              sumR += out[p];
              sumG += out[p + 1];
              sumB += out[p + 2];
              cnt++;
            }
          }
        }
        if (cnt > 0) {
          final p = idx * 4;
          out[p] = sumR ~/ cnt;
          out[p + 1] = sumG ~/ cnt;
          out[p + 2] = sumB ~/ cnt;
          nextKnown.add(idx);
        }
      }
    }
    if (nextKnown.isEmpty) break;
    for (final idx in nextKnown) {
      known[idx] = 1;
    }
  }
  return out;
}

class _SegmentArgs {
  const _SegmentArgs(
    this.rgba,
    this.w,
    this.h,
    this.seedX,
    this.seedY,
    this.tolerance,
  );
  final Uint8List rgba;
  final int w;
  final int h;
  final double seedX;
  final double seedY;
  final double tolerance;
}

class _SegmentResult {
  const _SegmentResult({
    required this.rgba,
    required this.cropLeft,
    required this.cropTop,
    required this.cropRight,
    required this.cropBottom,
    required this.outlineXs,
    required this.outlineYs,
  });
  final Uint8List rgba;
  final int cropLeft;
  final int cropTop;
  final int cropRight;
  final int cropBottom;
  final List<double> outlineXs;
  final List<double> outlineYs;
}

/// Offline, edge-aware subject/object selection seeded at (seedX, seedY).
_SegmentResult _segmentSubjectRgba(_SegmentArgs a) {
  final w = a.w;
  final h = a.h;
  final src = a.rgba;
  final sx = (a.seedX * w).round().clamp(0, w - 1);
  final sy = (a.seedY * h).round().clamp(0, h - 1);

  var seedR = 0.0;
  var seedG = 0.0;
  var seedB = 0.0;
  var seedCnt = 0;
  for (var dy = -2; dy <= 2; dy++) {
    final ny = (sy + dy).clamp(0, h - 1);
    for (var dx = -2; dx <= 2; dx++) {
      final nx = (sx + dx).clamp(0, w - 1);
      final p = (ny * w + nx) * 4;
      seedR += src[p];
      seedG += src[p + 1];
      seedB += src[p + 2];
      seedCnt++;
    }
  }
  seedR /= seedCnt;
  seedG /= seedCnt;
  seedB /= seedCnt;

  final seedTol = (a.tolerance * 255.0 * 1.75).clamp(24.0, 260.0);
  final seedTol2 = seedTol * seedTol;
  final edgeTol = (a.tolerance * 255.0 * 0.90).clamp(16.0, 180.0);
  final edgeTol2 = edgeTol * edgeTol;

  final visited = Uint8List(w * h);
  var mask = Uint8List(w * h);
  final queue = <int>[sy * w + sx];
  visited[sy * w + sx] = 1;
  mask[sy * w + sx] = 1;

  var qHead = 0;
  var minX = sx;
  var maxX = sx;
  var minY = sy;
  var maxY = sy;

  while (qHead < queue.length) {
    final idx = queue[qHead++];
    final x = idx % w;
    final y = idx ~/ w;
    final p = idx * 4;
    final r0 = src[p];
    final g0 = src[p + 1];
    final b0 = src[p + 2];

    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;

    const dirs = [-1, 0, 1, 0, 0, -1, 0, 1];
    for (var d = 0; d < 8; d += 2) {
      final nx = x + dirs[d];
      final ny = y + dirs[d + 1];
      if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;
      final nIdx = ny * w + nx;
      if (visited[nIdx] == 1) continue;
      visited[nIdx] = 1;
      final np = nIdx * 4;
      final r1 = src[np];
      final g1 = src[np + 1];
      final b1 = src[np + 2];

      final dsr = r1 - seedR;
      final dsg = g1 - seedG;
      final dsb = b1 - seedB;
      final seedDist2 = dsr * dsr + dsg * dsg + dsb * dsb;

      final der = r1 - r0;
      final deg = g1 - g0;
      final deb = b1 - b0;
      final edgeDist2 = der * der + deg * deg + deb * deb;

      if (seedDist2 <= seedTol2 && edgeDist2 <= edgeTol2) {
        mask[nIdx] = 1;
        queue.add(nIdx);
      }
    }
  }

  // Morphological close (2x dilate then 2x erode) to bridge small boundary gaps.
  Uint8List morphStep(Uint8List srcMask, bool dilate) {
    final next = Uint8List.fromList(srcMask);
    final y0 = math.max(0, minY - 3);
    final y1 = math.min(h - 1, maxY + 3);
    final x0 = math.max(0, minX - 3);
    final x1 = math.min(w - 1, maxX + 3);
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final idx = y * w + x;
        if (dilate ? srcMask[idx] == 1 : srcMask[idx] == 0) continue;
        var hit = false;
        for (var dy = -1; dy <= 1 && !hit; dy++) {
          final ny = y + dy;
          if (ny < 0 || ny >= h) continue;
          for (var dx = -1; dx <= 1; dx++) {
            final nx = x + dx;
            if (nx < 0 || nx >= w) continue;
            final val = srcMask[ny * w + nx];
            if (dilate ? val == 1 : val == 0) {
              hit = true;
              break;
            }
          }
        }
        if (hit) next[idx] = dilate ? 1 : 0;
      }
    }
    return next;
  }

  mask = morphStep(mask, true);
  mask = morphStep(mask, true);
  mask = morphStep(mask, false);
  mask = morphStep(mask, false);

  // Flood-fill background strictly from the outer borders to fill all interior holes.
  final exterior = Uint8List(w * h);
  final bgQueue = <int>[];
  void enqueueBorder(int idx) {
    if (mask[idx] == 0 && exterior[idx] == 0) {
      exterior[idx] = 1;
      bgQueue.add(idx);
    }
  }

  for (var x = 0; x < w; x++) {
    enqueueBorder(x);
    enqueueBorder((h - 1) * w + x);
  }
  for (var y = 0; y < h; y++) {
    enqueueBorder(y * w);
    enqueueBorder(y * w + (w - 1));
  }
  var bgHead = 0;
  while (bgHead < bgQueue.length) {
    final idx = bgQueue[bgHead++];
    final x = idx % w;
    final y = idx ~/ w;
    if (x > 0) enqueueBorder(idx - 1);
    if (x < w - 1) enqueueBorder(idx + 1);
    if (y > 0) enqueueBorder(idx - w);
    if (y < h - 1) enqueueBorder(idx + w);
  }

  minX = w;
  maxX = -1;
  minY = h;
  maxY = -1;
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      final idx = row + x;
      if (exterior[idx] == 0) {
        mask[idx] = 1;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < minX || maxY < minY) {
    minX = sx;
    maxX = sx;
    minY = sy;
    maxY = sy;
  }

  // Trace strictly the outermost perimeter using exterior background pixels
  // directly adjacent to the filled mask (never inside the subject's pixels).
  final outlineXs = <double>[];
  final outlineYs = <double>[];
  final oy0 = math.max(0, minY - 1);
  final oy1 = math.min(h - 1, maxY + 1);
  final ox0 = math.max(0, minX - 1);
  final ox1 = math.min(w - 1, maxX + 1);
  for (var y = oy0; y <= oy1; y++) {
    for (var x = ox0; x <= ox1; x++) {
      final idx = y * w + x;
      if (exterior[idx] == 0) continue;
      final touchesMask =
          (x > 0 && mask[idx - 1] == 1) ||
          (x < w - 1 && mask[idx + 1] == 1) ||
          (y > 0 && mask[idx - w] == 1) ||
          (y < h - 1 && mask[idx + w] == 1);
      if (touchesMask && ((x + y) % 3 == 0)) {
        outlineXs.add((x + 0.5) / w);
        outlineYs.add((y + 0.5) / h);
      }
    }
  }

  final cw = math.max(1, maxX - minX + 1);
  final ch = math.max(1, maxY - minY + 1);
  final out = Uint8List(cw * ch * 4);
  for (var y = 0; y < ch; y++) {
    final syIdx = minY + y;
    for (var x = 0; x < cw; x++) {
      final sxIdx = minX + x;
      final mIdx = syIdx * w + sxIdx;
      if (mask[mIdx] == 0) continue;
      final sp = mIdx * 4;
      final dp = (y * cw + x) * 4;
      out[dp] = src[sp];
      out[dp + 1] = src[sp + 1];
      out[dp + 2] = src[sp + 2];
      final onEdge =
          sxIdx == 0 ||
          sxIdx == w - 1 ||
          syIdx == 0 ||
          syIdx == h - 1 ||
          exterior[mIdx - 1] == 1 ||
          exterior[mIdx + 1] == 1 ||
          exterior[mIdx - w] == 1 ||
          exterior[mIdx + w] == 1;
      out[dp + 3] = onEdge ? 215 : 255;
    }
  }

  return _SegmentResult(
    rgba: out,
    cropLeft: minX,
    cropTop: minY,
    cropRight: maxX,
    cropBottom: maxY,
    outlineXs: outlineXs,
    outlineYs: outlineYs,
  );
}
