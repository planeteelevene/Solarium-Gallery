import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../widgets/selection_bars.dart';

enum _EditorCategory {
  lighting('Lighting'),
  filters('Filters'),
  markup('Markup'),
  colour('Colour'),
  effects('Effects');

  const _EditorCategory(this.label);
  final String label;
}

enum _LightingTool {
  brightness('Brightness', Icons.brightness_low_rounded, -1.0, 1.0),
  tone('Tone', Icons.tonality_rounded, -1.0, 1.0),
  contrast('Contrast', Icons.contrast_rounded, -1.0, 1.0),
  blackpoint('Blackpoint', Icons.circle_outlined, -1.0, 1.0),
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
  sharpen('Sharpen', Icons.deblur_rounded),
  denoise('Denoise', Icons.grain_rounded),
  dehaze('Dehaze', Icons.dehaze_rounded);

  const _EffectTool(this.label, this.icon);
  final String label;
  final IconData icon;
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
  int _quarterTurns = 0;
  bool _flipHorizontal = false;
  _CropAspectPreset _aspect = _CropAspectPreset.free;
  _EditorCategory _category = _EditorCategory.lighting;
  String? _activeId;
  final Map<_ColourTool, double> _colour = {
    for (final t in _ColourTool.values) t: 0.0,
  };
  final Map<_EffectTool, double> _effects = {
    for (final t in _EffectTool.values) t: 0.0,
  };
  int _filterIdx = 0;
  double _filterStrength = 1.0;
  final List<_Stroke> _strokes = [];
  Color _penColor = Colors.white;
  double _penWidth = 0.008;
  final Map<_LightingTool, double> _lighting = {
    for (final tool in _LightingTool.values) tool: 0.0,
  };

  /// Normalized crop rect in displayed (post-rotate/flip) image space (0..1).
  Rect _cropRect = const Rect.fromLTWH(0, 0, 1, 1);
  _CropDragTarget _dragTarget = _CropDragTarget.none;
  Rect _dragStartRect = const Rect.fromLTWH(0, 0, 1, 1);
  Offset _dragStartLocal = Offset.zero;

  bool get _hasLightingChanges => _lighting.values.any((v) => v.abs() > 0.005);

  double _effectValue(_EffectTool t) => _effects[t] ?? 0.0;

  ui.Image? _sharpPreview;
  int _sharpToken = 0;

  Future<void> _updateSharpPreview() async {
    final token = ++_sharpToken;
    final amt = _effects[_EffectTool.sharpen] ?? 0.0;
    final src = _decodedImage;
    if (amt < 0.005 || src == null) {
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
      final out = await compute(
        _sharpenRgba,
        _SharpArgs(data.buffer.asUint8List(), w, h, amt),
      );
      final img = await _imageFromRgba(out, w, h);
      if (!mounted || token != _sharpToken) {
        img.dispose();
        return;
      }
      final old = _sharpPreview;
      setState(() => _sharpPreview = img);
      old?.dispose();
    } catch (_) {}
  }

  bool get _hasColorChanges =>
      _hasLightingChanges ||
      _filterIdx > 0 ||
      _colour.values.any((v) => v.abs() > 0.005) ||
      (_effects[_EffectTool.fade] ?? 0.0) > 0.005 ||
      (_effects[_EffectTool.dehaze] ?? 0.0) > 0.005;

  double get _blurFraction =>
      (_effects[_EffectTool.blur] ?? 0.0) * 0.012 +
      (_effects[_EffectTool.denoise] ?? 0.0) * 0.0025;

  bool get _hasChanges =>
      _strokes.isNotEmpty ||
      (_effects[_EffectTool.sharpen] ?? 0.0) > 0.005 ||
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
  }

  @override
  void dispose() {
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
    });
  }

  void _flip() {
    HapticFeedback.selectionClick();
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
    });
  }

  void _resetCrop() {
    HapticFeedback.lightImpact();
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

  void _onPanStart(DragStartDetails details, Rect imageBox) {
    if (_category == _EditorCategory.markup) {
      if (!imageBox.inflate(12).contains(details.localPosition)) return;
      setState(() {
        _strokes.add(
          _Stroke(_penColor, _penWidth)
            ..points.add(_norm(details.localPosition, imageBox)),
        );
      });
      return;
    }
    final pixelRect = Rect.fromLTRB(
      imageBox.left + _cropRect.left * imageBox.width,
      imageBox.top + _cropRect.top * imageBox.height,
      imageBox.left + _cropRect.right * imageBox.width,
      imageBox.top + _cropRect.bottom * imageBox.height,
    );
    _dragTarget = _hitTestHandle(details.localPosition, pixelRect);
    _dragStartRect = _cropRect;
    _dragStartLocal = details.localPosition;
  }

  void _onPanUpdate(DragUpdateDetails details, Rect imageBox) {
    if (_category == _EditorCategory.markup) {
      if (_strokes.isEmpty || imageBox.width <= 0) return;
      setState(() {
        _strokes.last.points.add(_norm(details.localPosition, imageBox));
      });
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
      if (sharpAmt > 0.005) {
        final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (raw != null) {
          final out = await compute(
            _sharpenRgba,
            _SharpArgs(raw.buffer.asUint8List(), img.width, img.height, sharpAmt),
          );
          drawSrc = await _imageFromRgba(out, img.width, img.height);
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
            // Top bar: Close (X) and Save Copy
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
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black,
                                ),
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
                    color: const Color(0xFF2D2B34),
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: _resetCrop,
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
                      child: CircularProgressIndicator(color: Colors.white),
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
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanStart: (d) => _onPanStart(d, imageBox),
                            onPanUpdate: (d) => _onPanUpdate(d, imageBox),
                            onPanEnd: (_) => _dragTarget = _CropDragTarget.none,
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
                                handleColor: _handleColor,
                                colorFilter: _hasColorChanges
                                    ? ColorFilter.matrix(_buildFullMatrix())
                                    : null,
                                blur: _blurFraction,
                                strokes: _strokes,
                                vignette:
                                    _lighting[_LightingTool.vignette] ?? 0.0,
                              ),
                            ),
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
      case _EditorCategory.lighting:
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
        return _sliderPanel([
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
        ]);
      case _EditorCategory.effects:
        return _sliderPanel([
          for (final t in _EffectTool.values)
            _ToolSpec('e_${t.name}', t.label, t.icon, _effectValue(t), 0.0, 1.0,
                (v) => _effects[t] = v),
        ]);
      case _EditorCategory.filters:
        return _filtersPanel();
      case _EditorCategory.markup:
        return _markupPanel();
    }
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
              setState(() => active!.set(0.0));
              if (active!.id == 'e_sharpen') _updateSharpPreview();
            },
            onEnd: active.id == 'e_sharpen' ? _updateSharpPreview : null,
          ),
        SizedBox(
          height: 92,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: specs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              final sp = specs[index];
              final isSelected = _activeId == sp.id;
              final isEdited = sp.value.abs() > 0.005;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _activeId = isSelected ? null : sp.id);
                },
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      sp.label,
                      style: TextStyle(
                        color: isSelected || isEdited
                            ? Colors.white
                            : Colors.white70,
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
                              : (isEdited
                                    ? Colors.white38
                                    : Colors.transparent),
                          width: 1.5,
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Icon(sp.icon, color: Colors.white, size: 22),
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
            () => setState(() => _filterStrength = 1.0),
            percentOnly: true,
          ),
        SizedBox(
          height: 100,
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
                  HapticFeedback.selectionClick();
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
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                _CropCircleButton(
                  icon: Icons.undo_rounded,
                  onTap: () {
                    if (_strokes.isEmpty) return;
                    HapticFeedback.selectionClick();
                    setState(_strokes.removeLast);
                  },
                ),
                const SizedBox(width: 8),
                _CropCircleButton(
                  icon: Icons.delete_sweep_rounded,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(_strokes.clear);
                  },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final c in _penColors)
                          GestureDetector(
                            onTap: () => setState(() => _penColor = c),
                            child: Container(
                              width: 30,
                              height: 30,
                              margin: const EdgeInsets.only(right: 10),
                              decoration: BoxDecoration(
                                color: c,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _penColor == c
                                      ? _handleColor
                                      : Colors.white24,
                                  width: _penColor == c ? 3 : 1,
                                ),
                              ),
                            ),
                          ),
                      ],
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
    VoidCallback? onEnd,
  }) {
    final displayInt = (value * 100).round();
    final formatted = displayInt > 0 && !percentOnly
        ? '+$displayInt'
        : '$displayInt';
    final showReset = percentOnly ? value < 0.995 : value.abs() > 0.005;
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

class _CropCircleButton extends StatelessWidget {
  const _CropCircleButton({
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? const Color(0xFF3A3548) : const Color(0xFF1E1E24),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(icon, color: Colors.white, size: 20),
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
    required this.handleColor,
    this.colorFilter,
    this.vignette = 0.0,
    this.blur = 0.0,
    this.strokes = const [],
  });

  final double blur;
  final List<_Stroke> strokes;
  final ui.Image image;
  final Rect imageBox;
  final Rect cropRect;
  final int quarterTurns;
  final bool flipHorizontal;
  final bool showGrid;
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
