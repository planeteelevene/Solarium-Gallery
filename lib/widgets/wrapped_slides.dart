import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import 'sample_artwork.dart';
import 'solarium_logo.dart';

class WrappedColors {
  static const yellow = Color(0xFFEEFF41);
  static const green = Color(0xFF14D861);
  static const orange = Color(0xFFFF8A1E);
  static const pink = Color(0xFFF673C2);
  static const purple = Color(0xFF6A00B8);
  static const coral = Color(0xFFFF6350);
  static const ink = Color(0xFF121212);
}

class WrappedSlideView extends StatefulWidget {
  const WrappedSlideView({
    super.key,
    required this.index,
    required this.heading,
    required this.heroNumber,
    required this.body,
    required this.facts,
    required this.photos,
    this.isSharing = false,
    this.onShare,
    this.onReplay,
  });

  final int index;
  final String heading;
  final String heroNumber;
  final String body;
  final List<String> facts;
  final List<MediaItem> photos;
  final bool isSharing;
  final VoidCallback? onShare;
  final VoidCallback? onReplay;

  static const _backgrounds = <Color>[
    Color(0xFF0E1114),
    WrappedColors.yellow,
    WrappedColors.orange,
    WrappedColors.pink,
    WrappedColors.green,
    WrappedColors.green,
    WrappedColors.coral,
    WrappedColors.green,
    WrappedColors.yellow,
    WrappedColors.orange,
    WrappedColors.yellow,
    WrappedColors.green,
  ];

  static Color backgroundFor(int index) => _backgrounds[index % 12];

  @override
  State<WrappedSlideView> createState() => _WrappedSlideViewState();
}

class _WrappedSlideViewState extends State<WrappedSlideView>
    with TickerProviderStateMixin {
  int get index => widget.index;
  String get heading => widget.heading;
  String get heroNumber => widget.heroNumber;
  String get body => widget.body;
  List<String> get facts => widget.facts;
  List<MediaItem> get photos => widget.photos;
  bool get isSharing => widget.isSharing;
  VoidCallback? get onShare => widget.onShare;
  VoidCallback? get onReplay => widget.onReplay;

  static Color backgroundFor(int index) => WrappedSlideView.backgroundFor(index);

  static const _ink = WrappedColors.ink;

  late final AnimationController _entryCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );
  late final AnimationController _ambientCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 6000),
  );
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion || isSharing) {
      _entryCtrl.value = 1.0;
      _ambientCtrl.stop();
    } else {
      if (!_entryCtrl.isAnimating && _entryCtrl.value == 0.0) {
        _entryCtrl.forward();
      }
      if (!_ambientCtrl.isAnimating) {
        _ambientCtrl.repeat();
      }
    }
  }

  @override
  void didUpdateWidget(covariant WrappedSlideView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index && !_reduceMotion && !isSharing) {
      _entryCtrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _entryCtrl.dispose();
    _ambientCtrl.dispose();
    super.dispose();
  }

  double get _ambientRad => _ambientCtrl.value * 2 * math.pi;

  Widget _bubblyPop(Widget child, {double dy = 14, double startScale = 0.94}) {
    if (_reduceMotion || isSharing) return child;
    return AnimatedBuilder(
      animation: _entryCtrl,
      builder: (context, c) {
        final t = Curves.easeOutBack.transform(_entryCtrl.value);
        final op = Curves.easeOutCubic.transform(_entryCtrl.value).clamp(0.0, 1.0);
        return Opacity(
          opacity: op,
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * dy),
            child: Transform.scale(
              scale: startScale + (1.0 - startScale) * t,
              child: c,
            ),
          ),
        );
      },
      child: child,
    );
  }

  Widget _ambientPulse(Widget child, {double amount = 0.025, double phase = 0}) {
    if (_reduceMotion || isSharing) return child;
    return AnimatedBuilder(
      animation: _ambientCtrl,
      builder: (context, c) => Transform.scale(
        scale: 1.0 + math.sin(_ambientRad + phase) * amount,
        child: c,
      ),
      child: child,
    );
  }

  Widget _ambientSpin(Widget child, {double amplitude = 0.08, double phase = 0}) {
    if (_reduceMotion || isSharing) return child;
    return AnimatedBuilder(
      animation: _ambientCtrl,
      builder: (context, c) => Transform.rotate(
        angle: math.sin(_ambientRad + phase) * amplitude,
        child: c,
      ),
      child: child,
    );
  }

  TextStyle _t(double size, {FontWeight w = FontWeight.w500, Color? c}) =>
      TextStyle(
        color: c ?? _ink,
        fontSize: size * 1.18,
        fontWeight: w,
        height: 1.18,
        letterSpacing: -0.3,
      );

  @override
  Widget build(BuildContext context) {
    final bg = backgroundFor(index);
    return ColoredBox(
      color: bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (index == 0)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF3FA9F5),
                    Color(0xFF5CCFB4),
                    Color(0xFF1B2A2E),
                    Color(0xFF0E1114),
                  ],
                  stops: [0, 0.3, 0.62, 1],
                ),
              ),
            ),
          if (index == 5)
            const CustomPaint(
              painter: _CheckerPainter(
                WrappedColors.green,
                WrappedColors.yellow,
                cell: 56,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 68, 24, 0),
            child: Column(
              children: [
                Expanded(child: _content(context)),
                _footer(index == 0 ? Colors.white : _ink),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _footer(Color fc) => SafeArea(
    top: false,
    minimum: const EdgeInsets.only(bottom: 14),
    child: Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          const SolariumLogo(size: 34),
          const SizedBox(width: 8),
          Text('Solarium', style: _t(24, w: FontWeight.w800, c: fc)),
          const Spacer(),
          Text(
            'SOLARIUM WRAPPED 2026',
            style: _t(13.5, w: FontWeight.w800, c: fc).copyWith(letterSpacing: 0.2),
          ),
        ],
      ),
    ),
  );

  Widget _content(BuildContext context) {
    switch (index) {
      case 0:
        return _intro();
      case 1:
        return _bands(
          label: 'My Memories Saved',
          schemes: _schemeA,
          bandText: heroNumber,
        );
      case 2:
        return _burstText(
          checker: true,
          outer: WrappedColors.yellow,
          inner: WrappedColors.green,
        );
      case 3:
        return _bands(
          label: 'My Time On Video',
          schemes: _schemeB,
          bandText: heroNumber,
        );
      case 4:
        return _polaroid(label: heading);
      case 5:
        return _blackBurst();
      case 6:
        return _coral();
      case 7:
        return _polaroid(label: heading);
      case 8:
        return _bands(
          label: 'My Screenshots',
          schemes: _schemeA,
          bandText: heroNumber,
        );
      case 9:
        return _burstText(
          checker: true,
          outer: WrappedColors.pink,
          inner: WrappedColors.yellow,
          showPhotos: true,
        );
      case 10:
        return _personality();
      default:
        return _finale();
    }
  }

  static const _schemeA = <(Color, Color)>[
    (WrappedColors.orange, WrappedColors.ink),
    (WrappedColors.pink, WrappedColors.ink),
    (WrappedColors.purple, WrappedColors.yellow),
    (WrappedColors.ink, WrappedColors.orange),
    (WrappedColors.green, WrappedColors.ink),
  ];

  static const _schemeB = <(Color, Color)>[
    (WrappedColors.purple, WrappedColors.yellow),
    (WrappedColors.yellow, WrappedColors.ink),
    (WrappedColors.orange, WrappedColors.ink),
    (WrappedColors.ink, WrappedColors.pink),
    (WrappedColors.green, WrappedColors.ink),
  ];

  Widget _bands({
    required String label,
    required List<(Color, Color)> schemes,
    required String bandText,
  }) {
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(box.maxWidth * 0.88, box.maxHeight * 0.48);
        return Column(
          children: [
            const Spacer(flex: 1),
            _bubblyPop(
              SizedBox(
                width: side,
                height: side,
                child: ClipRect(
                  child: Column(
                    children: [
                      for (var i = 0; i < schemes.length; i++)
                        Expanded(
                          child: ColoredBox(
                            color: schemes[i].$1,
                            child: SizedBox.expand(
                              child: OverflowBox(
                                maxHeight: double.infinity,
                                child: AnimatedBuilder(
                                  animation: _ambientCtrl,
                                  builder: (context, c) {
                                    final drift = _reduceMotion || isSharing
                                        ? 0.0
                                        : math.sin(_ambientRad + i * 0.85) *
                                              (i.isEven ? 6.0 : -6.0);
                                    return Transform.translate(
                                      offset: Offset(drift, 0),
                                      child: c,
                                    );
                                  },
                                  child: FittedBox(
                                    fit: BoxFit.fitWidth,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      child: Text(
                                        bandText,
                                        maxLines: 1,
                                        style: TextStyle(
                                          color: schemes[i].$2,
                                          fontWeight: FontWeight.w800,
                                          height: 0.95,
                                          letterSpacing: -4,
                                          fontSize: 120,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            _bubblyPop(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: _t(17)),
                  const SizedBox(height: 5),
                  Text(bandText, style: _t(26, w: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(
                    body,
                    textAlign: TextAlign.center,
                    style: _t(19, w: FontWeight.w500),
                  ),
                ],
              ),
              dy: 18,
              startScale: 0.96,
            ),
            const Spacer(flex: 2),
          ],
        );
      },
    );
  }

  Widget _intro() {
    const lime = Color(0xFFC6F24E);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          right: -90,
          top: -40,
          width: 300,
          height: 300,
          child: const CustomPaint(painter: _IntroOrbPainter()),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Spacer(),
            Text(
              'SOLARIUM GALLERY / 2026 RECAP',
              style: _t(
                11,
                w: FontWeight.w900,
                c: Colors.white70,
              ).copyWith(letterSpacing: 1.2),
            ),
            const SizedBox(height: 14),
            Text(
              'Solarium\nWrapped',
              style: _t(
                40,
                w: FontWeight.w900,
                c: Colors.white,
              ).copyWith(height: 1.0, letterSpacing: -1.4),
            ),
            const SizedBox(height: 14),
            Text(
              'Are you ready?',
              style: _t(20, w: FontWeight.w800, c: Colors.white),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              style: _t(15, w: FontWeight.w600, c: Colors.white70),
            ),
            const SizedBox(height: 26),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              decoration: BoxDecoration(
                color: lime,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Get your Recap', style: _t(14, w: FontWeight.w900)),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    size: 20,
                    color: _ink,
                  ),
                ],
              ),
            ),
            const Spacer(flex: 2),
          ],
        ),
      ],
    );
  }

  Widget _burstText({
    required bool checker,
    required Color outer,
    required Color inner,
    bool showPhotos = false,
  }) {
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(
          box.maxWidth * 0.92,
          box.maxHeight * (showPhotos ? 0.44 : 0.50),
        );
        return Column(
          children: [
            const Spacer(flex: 1),
            SizedBox(
              width: side,
              height: side,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (checker)
                    const CustomPaint(
                      size: Size.infinite,
                      painter: _CheckerPainter(
                        WrappedColors.orange,
                        WrappedColors.ink,
                        cell: 40,
                        inset: 0.04,
                      ),
                    ),
                  FractionallySizedBox(
                    widthFactor: 0.9,
                    heightFactor: 0.9,
                    child: _ambientPulse(
                      CustomPaint(
                        painter: _ScallopPainter(outer, lobes: 8),
                      ),
                      amount: 0.028,
                    ),
                  ),
                  FractionallySizedBox(
                    widthFactor: 0.78,
                    heightFactor: 0.78,
                    child: _ambientSpin(
                      CustomPaint(
                        painter: _StarburstPainter(
                          inner,
                          points: 13,
                          inner: 0.6,
                          rotation: 0.2,
                        ),
                      ),
                      amplitude: 0.07,
                    ),
                  ),
                  FractionallySizedBox(
                    widthFactor: 0.56,
                    child: _bubblyPop(
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            heroNumber,
                            maxLines: 1,
                            style: _t(34, w: FontWeight.w900),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            body,
                            textAlign: TextAlign.center,
                            style: _t(15.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (showPhotos && photos.isNotEmpty) ...[
              const SizedBox(height: 20),
              SizedBox(height: 92, child: _photoRow(84)),
            ],
            const SizedBox(height: 24),
            _bubblyPop(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(heading, style: _t(20, w: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(facts.join('  ·  '), style: _t(13, w: FontWeight.w700)),
                ],
              ),
              dy: 16,
            ),
            const Spacer(flex: 2),
          ],
        );
      },
    );
  }

  Widget _photoRow(double size) {
    final list = photos.take(3).toList();
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < list.length; i++)
          Transform.rotate(
            angle: (i - (list.length - 1) / 2) * 0.12,
            child: Container(
              width: size * 0.8,
              height: size,
              margin: const EdgeInsets.symmetric(horizontal: 5),
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
              color: Colors.white,
              child: MediaArtworkTile(
                item: list[i],
                showBadges: false,
                thumbnailSize: 240,
              ),
            ),
          ),
      ],
    );
  }

  Widget _polaroid({required String label}) {
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(box.maxWidth * 0.90, box.maxHeight * 0.48);
        return Column(
          children: [
            const Spacer(flex: 1),
            SizedBox(
              width: side,
              height: side,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _ambientPulse(
                    const CustomPaint(
                      size: Size.infinite,
                      painter: _StarburstPainter(
                        WrappedColors.yellow,
                        points: 8,
                        inner: 0.58,
                        rotation: math.pi / 8,
                      ),
                    ),
                    amount: 0.025,
                  ),
                  _ambientSpin(
                    const CustomPaint(
                      size: Size.infinite,
                      painter: _SpikeRingPainter(WrappedColors.ink),
                    ),
                    amplitude: 0.06,
                  ),
                  FractionallySizedBox(
                    widthFactor: 0.62,
                    heightFactor: 0.62,
                    child: Transform.rotate(
                      angle: math.pi / 4,
                      child: const ColoredBox(color: WrappedColors.pink),
                    ),
                  ),
                  FractionallySizedBox(
                    widthFactor: 0.58,
                    heightFactor: 0.62,
                    child: _bubblyPop(
                      Container(
                        color: Colors.white,
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 26),
                        child: photos.isEmpty
                            ? const ColoredBox(color: Color(0xFFE3E3E3))
                            : MediaArtworkTile(
                                item: photos.first,
                                showBadges: false,
                                thumbnailSize: 480,
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _bubblyPop(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: _t(17)),
                  const SizedBox(height: 3),
                  Text(
                    heroNumber,
                    maxLines: 1,
                    style: _t(40, w: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(body, textAlign: TextAlign.center, style: _t(18)),
                  const SizedBox(height: 6),
                  Text(facts.join('  ·  '), style: _t(13, w: FontWeight.w700)),
                ],
              ),
              dy: 18,
            ),
            const Spacer(flex: 2),
          ],
        );
      },
    );
  }

  Widget _blackBurst() {
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(box.maxWidth * 0.94, box.maxHeight * 0.56);
        return Column(
          children: [
            const Spacer(flex: 1),
            SizedBox(
              width: side,
              height: side,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _ambientPulse(
                    const CustomPaint(
                      size: Size.infinite,
                      painter: _ScallopPainter(WrappedColors.ink, lobes: 6),
                    ),
                    amount: 0.024,
                  ),
                  FractionallySizedBox(
                    widthFactor: 0.88,
                    heightFactor: 0.88,
                    child: _ambientSpin(
                      const CustomPaint(
                        painter: _StarburstPainter(
                          WrappedColors.pink,
                          points: 11,
                          inner: 0.62,
                          rotation: 0.35,
                        ),
                      ),
                      amplitude: 0.07,
                    ),
                  ),
                  FractionallySizedBox(
                    widthFactor: 0.54,
                    child: _bubblyPop(
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            heroNumber,
                            maxLines: 1,
                            style: _t(38, w: FontWeight.w900),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            heading,
                            textAlign: TextAlign.center,
                            style: _t(19, w: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            body,
                            textAlign: TextAlign.center,
                            style: _t(14),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(facts.join('  ·  '), style: _t(13, w: FontWeight.w700)),
            const Spacer(flex: 2),
          ],
        );
      },
    );
  }

  Widget _coral() {
    return Stack(
      children: [
        const Positioned.fill(
          child: CustomPaint(painter: _RibbonPainter()),
        ),
        Positioned(
          left: -24,
          top: -8,
          width: 130,
          height: 130,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  WrappedColors.green,
                  Color(0xFF6FA8FF),
                  Color(0xFFD7E6FF),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: -50,
          top: 150,
          width: 210,
          height: 210,
          child: _ambientSpin(
            const CustomPaint(
              painter: _StarburstPainter(
                WrappedColors.purple,
                points: 14,
                inner: 0.28,
              ),
            ),
            amplitude: 0.08,
          ),
        ),
        Column(
          children: [
            const Spacer(),
            Container(
              color: WrappedColors.coral,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Text(heading, style: _t(22, w: FontWeight.w800)),
            ),
            const SizedBox(height: 18),
            Container(
              color: WrappedColors.coral,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: FittedBox(
                child: Text(
                  heroNumber,
                  style: _t(96, w: FontWeight.w800).copyWith(letterSpacing: -4),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              color: WrappedColors.coral,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Text(
                body,
                textAlign: TextAlign.center,
                style: _t(16),
              ),
            ),
            const Spacer(),
          ],
        ),
      ],
    );
  }

  Widget _personality() {
    return LayoutBuilder(
      builder: (context, box) {
        return Column(
          children: [
            Text('My Gallery Personality', style: _t(24, w: FontWeight.w800)),
            const SizedBox(height: 18),
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Transform.rotate(
                    angle: 0.1,
                    child: _cardBox(WrappedColors.pink, 0.9, 0.93),
                  ),
                  Transform.rotate(
                    angle: -0.07,
                    child: _cardBox(WrappedColors.orange, 0.93, 0.95),
                  ),
                  _cardBox(WrappedColors.green, 0.9, 1.0, content: true),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _cardBox(
    Color color,
    double wf,
    double hf, {
    bool content = false,
  }) {
    return FractionallySizedBox(
      widthFactor: wf,
      heightFactor: hf,
      child: Container(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(22),
        ),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: content
            ? Column(
                children: [
                  Expanded(
                    flex: 5,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        const Positioned.fill(
                          child: CustomPaint(
                            painter: _PetalFlowerPainter(
                              petals: 8,
                              inner: WrappedColors.pink,
                              outer: WrappedColors.yellow,
                            ),
                          ),
                        ),
                        Positioned(
                          left: 4,
                          top: 10,
                          child: _ambientPulse(
                            const _Sparkle(WrappedColors.yellow, 22),
                            amount: 0.14,
                            phase: 0.0,
                          ),
                        ),
                        Positioned(
                          right: 6,
                          bottom: 14,
                          child: _ambientPulse(
                            const _Sparkle(WrappedColors.yellow, 16),
                            amount: 0.16,
                            phase: 1.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    heroNumber,
                    maxLines: 1,
                    style: _t(30, w: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    body,
                    textAlign: TextAlign.center,
                    style: _t(15),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: WrappedColors.yellow,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: _ink, width: 1.4),
                    ),
                    child: Text(
                      '✦ SAVE ✦',
                      style: _t(14, w: FontWeight.w900),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Saving · Archiving · Volume · Everything',
                    textAlign: TextAlign.center,
                    style: _t(11.5, w: FontWeight.w600),
                  ),
                  const Spacer(flex: 2),
                ],
              )
            : null,
      ),
    );
  }

  Widget _finale() {
    return Column(
      children: [
        const SizedBox(height: 8),
        Expanded(
          flex: 6,
          child: Center(
            child: _bubblyPop(
              FractionallySizedBox(
                widthFactor: 0.88,
                heightFactor: 0.96,
                child: Container(
                  decoration: BoxDecoration(
                    color: WrappedColors.ink,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  padding: const EdgeInsets.all(18),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: _ambientPulse(
                          const CustomPaint(
                            painter: _PetalFlowerPainter(
                              petals: 8,
                              inner: WrappedColors.pink,
                              outer: WrappedColors.yellow,
                            ),
                          ),
                          amount: 0.024,
                        ),
                      ),
                      Positioned(
                        left: 4,
                        top: 8,
                        child: _ambientPulse(
                          const _Sparkle(WrappedColors.yellow, 20),
                          amount: 0.14,
                          phase: 0.0,
                        ),
                      ),
                      Positioned(
                        right: 6,
                        bottom: 10,
                        child: _ambientPulse(
                          const _Sparkle(WrappedColors.yellow, 15),
                          amount: 0.16,
                          phase: 1.6,
                        ),
                      ),
                      FractionallySizedBox(
                        widthFactor: 0.44,
                        child: FittedBox(
                          child: Text(
                            'Wrapped',
                            style: TextStyle(
                              color: _ink,
                              fontWeight: FontWeight.w800,
                              fontSize: 64,
                              letterSpacing: -2.2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              dy: 14,
              startScale: 0.90,
            ),
          ),
        ),
        const SizedBox(height: 16),
        _bubblyPop(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  heroNumber,
                  maxLines: 1,
                  style: _t(58, w: FontWeight.w800).copyWith(
                    letterSpacing: -2.2,
                    height: 1.0,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                body,
                textAlign: TextAlign.center,
                style: _t(14.5, w: FontWeight.w600).copyWith(height: 1.25),
              ),
              if (facts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 5,
                  children: [
                    for (final fact in facts.take(4))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _ink.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          fact,
                          style: _t(11.5, w: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
          dy: 16,
          startScale: 0.95,
        ),
        const Spacer(flex: 1),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: isSharing ? null : onShare,
                style: FilledButton.styleFrom(
                  backgroundColor: _ink,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: const StadiumBorder(),
                ),
                child: isSharing
                    ? const SolariumExpressiveLoader(
                        size: 18,
                        color: Colors.white,
                      )
                    : const Text(
                        'Share',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: onReplay,
              style: OutlinedButton.styleFrom(
                foregroundColor: _ink,
                side: const BorderSide(color: _ink, width: 1.6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 14,
                ),
                shape: const StadiumBorder(),
              ),
              child: const Text(
                'Replay',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Sparkle extends StatelessWidget {
  const _Sparkle(this.color, this.size);
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _SparklePainter(color),
  );
}

class _SparklePainter extends CustomPainter {
  const _SparklePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final k = r * 0.14;
    final p = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + k, c.dy - k, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + k, c.dy + k, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - k, c.dy + k, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - k, c.dy - k, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SparklePainter old) => old.color != color;
}

class _StarburstPainter extends CustomPainter {
  const _StarburstPainter(
    this.color, {
    this.points = 12,
    this.inner = 0.6,
    this.rotation = 0,
  });
  final Color color;
  final int points;
  final double inner;
  final double rotation;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final outer = i.isEven;
      final rr = outer
          ? r * (0.93 + 0.07 * math.sin(i * 2.3))
          : r * inner * (0.92 + 0.14 * math.cos(i * 1.7));
      final a = rotation + i * math.pi / points - math.pi / 2;
      final pt = Offset(c.dx + rr * math.cos(a), c.dy + rr * math.sin(a));
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _StarburstPainter old) =>
      old.color != color ||
      old.points != points ||
      old.inner != inner ||
      old.rotation != rotation;
}

class _ScallopPainter extends CustomPainter {
  const _ScallopPainter(this.color, {this.lobes = 8});
  final Color color;
  final int lobes;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final ring = r * 0.64;
    final lobe = r * 0.36;
    final paint = Paint()..color = color;
    for (var i = 0; i < lobes; i++) {
      final a = i * 2 * math.pi / lobes - math.pi / 2;
      canvas.drawCircle(
        Offset(c.dx + ring * math.cos(a), c.dy + ring * math.sin(a)),
        lobe,
        paint,
      );
    }
    canvas.drawCircle(c, ring, paint);
  }

  @override
  bool shouldRepaint(covariant _ScallopPainter old) =>
      old.color != color || old.lobes != lobes;
}

class _SpikeRingPainter extends CustomPainter {
  const _SpikeRingPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final paint = Paint()..color = color;
    const n = 16;
    for (var i = 0; i < n; i++) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(i * 2 * math.pi / n + math.pi / n);
      final p = Path()
        ..moveTo(-r * 0.05, -r * 0.7)
        ..quadraticBezierTo(0, -r * 1.02, r * 0.05, -r * 0.7)
        ..quadraticBezierTo(0, -r * 0.62, -r * 0.05, -r * 0.7)
        ..close();
      canvas.drawPath(p, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SpikeRingPainter old) => old.color != color;
}

class _PetalFlowerPainter extends CustomPainter {
  const _PetalFlowerPainter({
    required this.petals,
    required this.inner,
    required this.outer,
    this.flat = false,
  });
  final int petals;
  final Color inner;
  final Color outer;
  final bool flat;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    void ring(double scale, double rot) {
      final l = r * scale;
      final w = l * 0.36;
      final path = Path()
        ..moveTo(0, 0)
        ..cubicTo(-w * 1.3, -l * 0.3, -w * 1.25, -l, 0, -l)
        ..cubicTo(w * 1.25, -l, w * 1.3, -l * 0.3, 0, 0)
        ..close();
      final paint = Paint();
      if (flat) {
        paint.color = outer;
      } else {
        paint.shader = RadialGradient(
          colors: [inner, outer],
          stops: const [0.0, 0.85],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: l));
      }
      for (var k = 0; k < petals; k++) {
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(rot + k * 2 * math.pi / petals);
        canvas.drawPath(path, paint);
        canvas.restore();
      }
    }

    ring(1.0, 0);
    ring(0.55, math.pi / petals);
  }

  @override
  bool shouldRepaint(covariant _PetalFlowerPainter old) =>
      old.petals != petals || old.inner != inner || old.outer != outer;
}

class _CheckerPainter extends CustomPainter {
  const _CheckerPainter(this.a, this.b, {this.cell = 48, this.inset = 0});
  final Color a;
  final Color b;
  final double cell;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    final dx = size.width * inset;
    final dy = size.height * inset;
    final rect = Rect.fromLTWH(dx, dy, size.width - 2 * dx, size.height - 2 * dy);
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(rect, Paint()..color = a);
    final paint = Paint()..color = b;
    final cols = (rect.width / cell).ceil() + 1;
    final rows = (rect.height / cell).ceil() + 1;
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        if ((x + y).isOdd) {
          canvas.drawRect(
            Rect.fromLTWH(rect.left + x * cell, rect.top + y * cell, cell, cell),
            paint,
          );
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CheckerPainter old) =>
      old.a != a || old.b != b || old.cell != cell || old.inset != inset;
}

class _RibbonPainter extends CustomPainter {
  const _RibbonPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p = Path()
      ..moveTo(w * 0.55, -10)
      ..cubicTo(w * 1.25, h * 0.04, w * 0.9, h * 0.3, w * 0.55, h * 0.26)
      ..moveTo(-20, h * 0.62)
      ..cubicTo(w * 0.1, h * 0.8, w * 0.6, h * 0.5, w * 0.7, h * 0.78)
      ..cubicTo(w * 0.8, h * 1.0, w * 0.4, h * 1.1, w * 0.5, h * 1.1);
    final layers = <(Color, double)>[
      (WrappedColors.ink, 44),
      (const Color(0xFFD7E6FF), 32),
      (WrappedColors.green, 20),
      (const Color(0xFF8FB8FF), 12),
      (const Color(0xFFD7E6FF), 5),
    ];
    for (final (color, width) in layers) {
      canvas.drawPath(
        p,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _IntroOrbPainter extends CustomPainter {
  const _IntroOrbPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(
      c,
      r,
      Paint()..color = const Color(0xFFD9F27A).withValues(alpha: 0.5),
    );
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(c, r * 0.72, line);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 1.15),
      math.pi * 0.55,
      math.pi * 0.7,
      false,
      line,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
