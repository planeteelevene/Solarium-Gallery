import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../widgets/sample_artwork.dart';

class SolariumWrappedScreen extends StatefulWidget {
  const SolariumWrappedScreen({super.key, required this.controller});
  final GalleryController controller;

  @override
  State<SolariumWrappedScreen> createState() => _SolariumWrappedScreenState();
}

class _SolariumWrappedScreenState extends State<SolariumWrappedScreen> {
  static const orange = Color(0xFFFF8A1E);
  static const chartreuse = Color(0xFFECFF38);
  static const pink = Color(0xFFFF78D6);
  static const violet = Color(0xFF5E17EB);
  static const green = Color(0xFF17C964);
  static const charcoal = Color(0xFF161616);
  static const sonic = Color(0xFF121216);
  static const lime = Color(0xFFE4FF30);
  static const ink = Color(0xFF111111);
  static const blue = Color(0xFF4C8DFF);

  final PageController _pages = PageController();
  final GlobalKey _shareKey = GlobalKey();
  int _page = 0;
  int _month = 5;
  int _selectedColour = 0;
  bool _revealed = false;
  bool _cleanupQueued = false;

  List<MediaItem> get items => widget.controller.exploreMediaItems;
  int get videos => items.where((item) => item.isVideo).length;
  int get photos => math.max(0, widget.controller.totalMediaCount - videos);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ink,
      body: SafeArea(
        child: Stack(
          children: [
            PageView.builder(
              controller: _pages,
              physics: const ClampingScrollPhysics(),
              itemCount: 12,
              onPageChanged: (value) => setState(() => _page = value),
              itemBuilder: (_, index) => _poster(index),
            ),
            Positioned(
              top: 44,
              bottom: 0,
              left: 0,
              width: 72,
              child: GestureDetector(onTap: _previousPage),
            ),
            Positioned(
              top: 44,
              bottom: 0,
              right: 0,
              width: 72,
              child: GestureDetector(onTap: _nextPage),
            ),
            Positioned(
              top: 10,
              left: 14,
              right: 14,
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: List.generate(
                        12,
                        (index) => Expanded(
                          child: Container(
                            height: 3,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            color: index <= _page
                                ? Colors.white
                                : Colors.white24,
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _nextPage() {
    if (_page < 11) {
      _pages.nextPage(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _previousPage() {
    if (_page > 0) {
      _pages.previousPage(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Widget _poster(int index) {
    const labels = [
      'Your year in shots',
      'Busiest day',
      'Your rhythm',
      'Longest streak',
      'Where it all came from',
      'Colour of the year',
      "What you couldn't stop shooting",
      'Take 47',
      'Camera roll confessions',
      'The ones you returned to',
      'Then and now',
      'Your gallery persona',
    ];
    const backgrounds = [
      chartreuse,
      charcoal,
      sonic,
      green,
      orange,
      charcoal,
      sonic,
      charcoal,
      orange,
      pink,
      ink,
      orange,
    ];
    final light = index == 0 || index == 3 || index == 4 || index == 11;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: backgrounds[index]),
        CustomPaint(painter: WrappedPosterPainter(index: index)),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${(index + 1).toString().padLeft(2, '0')} · ${labels[index]}'
                    .toUpperCase(),
                style: TextStyle(
                  color: (light ? ink : Colors.white).withValues(alpha: .74),
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.1,
                ),
              ),
              Expanded(
                child: Center(
                  child: _content(index, light ? ink : Colors.white),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _content(int index, Color text) {
    switch (index) {
      case 0:
        return _shots(text);
      case 1:
        return _busiest();
      case 2:
        return _rhythm();
      case 3:
        return _streak();
      case 4:
        return _sources();
      case 5:
        return _colour();
      case 6:
        return _subjects();
      case 7:
        return _take47();
      case 8:
        return _confessions();
      case 9:
        return _returned();
      case 10:
        return _thenNow();
      default:
        return _persona();
    }
  }

  Widget _shots(Color text) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      _numberBlock(photos.toString()),
      Text(
        'PHOTOS',
        style: TextStyle(
          color: text,
          fontWeight: FontWeight.w900,
          letterSpacing: 2,
        ),
      ),
      const SizedBox(height: 15),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _stat('$videos', 'VIDEOS', text),
          _stat((videos * .4).toStringAsFixed(1), 'HOURS RECORDED', text),
        ],
      ),
      const SizedBox(height: 15),
      SizedBox(height: 80, child: _thumbGrid(orange)),
    ],
  );

  Widget _numberBlock(String value) => Column(
    children: [orange, pink, violet, ink]
        .map(
          (colour) => Container(
            height: 51,
            width: double.infinity,
            color: colour,
            alignment: Alignment.center,
            child: Text(
              value,
              style: TextStyle(
                color: colour == violet
                    ? chartreuse
                    : (colour == ink ? Colors.white : ink),
                fontSize: 49,
                height: .8,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        )
        .toList(),
  );
  Widget _stat(String value, String label, Color colour) => Column(
    children: [
      Text(
        value,
        style: TextStyle(
          color: colour,
          fontSize: 27,
          fontWeight: FontWeight.w900,
        ),
      ),
      Text(
        label,
        style: TextStyle(
          color: colour.withValues(alpha: .7),
          fontSize: 9,
          fontWeight: FontWeight.w900,
        ),
      ),
    ],
  );

  Widget _busiest() {
    final dates = const ['12 MAR', '18 JUL', '31 DEC'];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _revealed ? '18 JUL' : 'GUESS THE DATE',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFFFFCA6E),
            fontSize: 60,
            height: .84,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 18),
        if (!_revealed)
          for (final date in dates)
            _pill(date, () => setState(() => _revealed = true)),
        if (_revealed) ...[
          const Text(
            'YOUR BUSIEST DAY',
            style: TextStyle(
              color: Color(0xFFFFCA6E),
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(height: 145, child: _thumbGrid(const Color(0xFFFFCA6E))),
        ],
      ],
    );
  }

  Widget _rhythm() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        '5 PM',
        style: TextStyle(
          color: Color(0xFFB8AEFF),
          fontSize: 74,
          height: .8,
          fontWeight: FontWeight.w900,
        ),
      ),
      const Text(
        'GOLDEN HOUR CHASER',
        style: TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w900,
          letterSpacing: 1,
        ),
      ),
      const SizedBox(height: 22),
      SizedBox(
        height: 145,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: List.generate(
            12,
            (index) => Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _month = index),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  height: 24.0 + ((index * 31) % 110),
                  color: index == _month
                      ? const Color(0xFFB8AEFF)
                      : const Color(0xFF8FA81E),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'J F M A M J J A S O N D  ·  ${120 + _month * 17} shots',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w900,
        ),
      ),
    ],
  );

  Widget _streak() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        height: 190,
        width: 260,
        alignment: Alignment.center,
        decoration: const ShapeDecoration(color: pink, shape: StarburstShape()),
        child: const Text(
          '14',
          style: TextStyle(
            color: ink,
            fontSize: 90,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
      const Text(
        'CONSECUTIVE DAYS',
        style: TextStyle(
          color: ink,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.2,
        ),
      ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 4,
        runSpacing: 4,
        children: List.generate(
          84,
          (index) => Container(
            width: 17,
            height: 17,
            color: index % 7 == 0 ? pink : chartreuse,
          ),
        ),
      ),
    ],
  );

  Widget _sources() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      _source('CAMERA', '54%', ink, orange),
      _source('SCREENSHOTS', '20%', Colors.white, violet),
      _source('DOWNLOADS', '14%', ink, lime),
      _source('MESSAGING APPS', '12%', Colors.white, ink),
    ],
  );
  Widget _source(String label, String value, Color text, Color fill) =>
      Container(
        height: 57,
        width: double.infinity,
        color: fill,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                color: text,
                fontSize: 10,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              value,
              style: TextStyle(
                color: text,
                fontSize: 25,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      );

  Widget _colour() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 9,
        children: [orange, pink, violet, lime, blue]
            .asMap()
            .entries
            .map(
              (entry) => GestureDetector(
                onTap: () => setState(() => _selectedColour = entry.key),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: entry.value,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _selectedColour == entry.key
                          ? Colors.white
                          : Colors.transparent,
                      width: 4,
                    ),
                  ),
                ),
              ),
            )
            .toList(),
      ),
      const SizedBox(height: 12),
      Text(
        [
          '#FF8A1E',
          '#FF78D6',
          '#5E17EB',
          '#E4FF30',
          '#4C8DFF',
        ][_selectedColour],
        style: const TextStyle(
          color: Colors.white,
          fontSize: 24,
          fontWeight: FontWeight.w900,
        ),
      ),
      const SizedBox(height: 14),
      SizedBox(
        height: 190,
        child: _thumbGrid([orange, pink, violet, lime, blue][_selectedColour]),
      ),
    ],
  );

  Widget _subjects() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Transform.rotate(angle: -.035, child: _subject(0, blue)),
      Transform.rotate(angle: .035, child: _subject(1, lime)),
      const SizedBox(height: 10),
      ...List.generate(
        3,
        (index) => Text(
          '${index + 3}   ${['Food', 'Pets', 'Little details'][index]}',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ],
  );
  Widget _subject(int index, Color colour) => Container(
    height: 82,
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 4),
    padding: const EdgeInsets.all(12),
    color: colour,
    child: Row(
      children: [
        Container(
          width: 54,
          height: 54,
          decoration: const BoxDecoration(
            color: violet,
            shape: BoxShape.circle,
          ),
          child: items.isEmpty
              ? null
              : ClipOval(
                  child: MediaArtworkTile(
                    item: items[index % items.length],
                    thumbnailSize: 240,
                  ),
                ),
        ),
        const SizedBox(width: 12),
        Text(
          '${index + 1}   ${['People', 'Places'][index]}',
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
        ),
      ],
    ),
  );

  Widget _take47() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        '47 FRAMES · ONE MOMENT',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900),
      ),
      const SizedBox(height: 12),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: math.max(6, math.min(9, items.length)),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 4,
          mainAxisSpacing: 4,
        ),
        itemBuilder: (_, index) => Stack(
          fit: StackFit.expand,
          children: [
            Container(
              color: pink,
              foregroundDecoration: index == 4
                  ? BoxDecoration(border: Border.all(color: lime, width: 5))
                  : null,
            ),
            if (items.isNotEmpty)
              MediaArtworkTile(
                item: items[index % items.length],
                thumbnailSize: 240,
              ),
            Positioned(
              left: 3,
              top: 3,
              child: Text(
                '#${(index + 1).toString().padLeft(2, '0')}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            if (index == 4)
              const Positioned(
                right: 3,
                bottom: 3,
                child: Text(
                  'KEEPER',
                  style: TextStyle(
                    color: ink,
                    backgroundColor: lime,
                    fontSize: 8,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _confessions() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 250,
        height: 180,
        alignment: Alignment.center,
        decoration: const ShapeDecoration(
          color: green,
          shape: StarburstShape(),
        ),
        child: const Text(
          '23\nBLURRY SHOTS',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: ink,
            fontSize: 24,
            height: .9,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
      const SizedBox(height: 15),
      const Text(
        '8 DUPLICATES  ·  91 SCREENSHOTS',
        style: TextStyle(color: ink, fontSize: 10, fontWeight: FontWeight.w900),
      ),
      const SizedBox(height: 15),
      _pill(
        _cleanupQueued ? 'CLEANUP QUEUED' : 'CLEAN UP & SAVE 1.4 GB',
        () => setState(() => _cleanupQueued = true),
      ),
    ],
  );

  Widget _returned() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          _spotlight('MOST VIEWED', 0),
          const SizedBox(width: 5),
          _spotlight('MOST SHARED', 1),
          const SizedBox(width: 5),
          _spotlight('FAVOURITED', 2),
        ],
      ),
      const SizedBox(height: 15),
      const Wrap(
        spacing: 6,
        children: [_Badge('MOST FAVOURITED'), _Badge('TOP REVISIT')],
      ),
    ],
  );
  Widget _spotlight(String label, int index) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 180,
          child: Container(
            color: pink,
            child: items.isEmpty
                ? null
                : MediaArtworkTile(
                    item: items[index % items.length],
                    thumbnailSize: 240,
                  ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(
            color: ink,
            fontSize: 8,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    ),
  );

  Widget _thenNow() => Row(
    children: [
      _comparison('FIRST SHOT', 0, orange),
      const SizedBox(width: 5),
      _comparison('LATEST SHOT', items.isEmpty ? 0 : items.length - 1, pink),
    ],
  );
  Widget _comparison(String label, int index, Color colour) => Expanded(
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          height: 280,
          child: Container(
            color: colour,
            child: items.isEmpty
                ? null
                : MediaArtworkTile(
                    item: items[index % items.length],
                    thumbnailSize: 240,
                  ),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w900,
          ),
        ),
        Text(
          index == 0 ? '01 JAN' : '31 DEC',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    ),
  );

  Widget _persona() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        height: 390,
        child: RepaintBoundary(
          key: _shareKey,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              color: pink,
              borderRadius: BorderRadius.all(Radius.circular(22)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(
                  width: 82,
                  height: 82,
                  child: CustomPaint(painter: SparklePainter()),
                ),
                const Text(
                  'The Documentarian',
                  style: TextStyle(
                    color: ink,
                    fontSize: 30,
                    height: .9,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'You keep the details that make a year worth remembering.',
                  style: TextStyle(
                    color: ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 15),
                const Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    _Badge('CURATION'),
                    _Badge('DETAIL'),
                    _Badge('RHYTHM'),
                    _Badge('ARCHIVE'),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      _pill('SHARE CARD', _share),
    ],
  );

  Widget _pill(String label, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 13),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFFFCA6E),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: const TextStyle(color: ink, fontWeight: FontWeight.w900),
      ),
    ),
  );

  Widget _thumbGrid(Color colour) => GridView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    itemCount: math.max(6, math.min(9, items.length)),
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      crossAxisSpacing: 4,
      mainAxisSpacing: 4,
    ),
    itemBuilder: (_, index) => Container(
      color: colour,
      child: items.isEmpty
          ? null
          : MediaArtworkTile(
              item: items[index % items.length],
              thumbnailSize: 240,
            ),
    ),
  );

  Future<void> _share() async {
    final boundary =
        _shareKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return;
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/solarium_wrapped_card.png');
    await file.writeAsBytes(data.buffer.asUint8List());
    await const MethodChannel('solarium/device_storage')
        .invokeMethod<void>('shareFiles', {
          'paths': [file.path],
        });
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: _SolariumInk.value,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 8,
          fontWeight: FontWeight.w900,
        ),
      ),
    ),
  );
}

class _SolariumInk {
  static const value = Color(0xFF111111);
}

class StarburstShape extends ShapeBorder {
  const StarburstShape();

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;
  Path _path(Rect rect) {
    final centre = rect.center;
    final radius = math.min(rect.width, rect.height) / 2;
    final path = Path();
    for (var index = 0; index < 32; index++) {
      final angle = -math.pi / 2 + index * math.pi / 16;
      final current = index.isEven ? radius : radius * .68;
      final point =
          centre + Offset(math.cos(angle) * current, math.sin(angle) * current);
      if (index == 0)
        path.moveTo(point.dx, point.dy);
      else
        path.lineTo(point.dx, point.dy);
    }
    return path..close();
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect.deflate(1));
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}
  @override
  ShapeBorder scale(double t) => const StarburstShape();
}

class SparklePainter extends CustomPainter {
  const SparklePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final path = Path();
    for (var index = 0; index < 8; index++) {
      final angle = -math.pi / 2 + index * math.pi / 4;
      final radius = index.isEven
          ? size.shortestSide / 2
          : size.shortestSide / 7;
      final point =
          centre + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
      if (index == 0)
        path.moveTo(point.dx, point.dy);
      else
        path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = const Color(0xFF111111));
  }

  @override
  bool shouldRepaint(covariant SparklePainter oldDelegate) => false;
}

class WrappedPosterPainter extends CustomPainter {
  const WrappedPosterPainter({required this.index});
  final int index;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (index == 2) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      for (var ring = 0; ring < 7; ring++) {
        paint.color =
            (ring.isEven ? const Color(0xFF7B61FF) : const Color(0xFF8FA81E))
                .withValues(alpha: .35);
        canvas.drawOval(
          Rect.fromCenter(
            center: rect.center,
            width: size.width * (.4 + ring * .2),
            height: size.height * (.12 + ring * .08),
          ),
          paint,
        );
      }
    }
    if (index == 3 || index == 8) {
      final colours = index == 3
          ? [const Color(0xFF17C964), const Color(0xFFECFF38)]
          : [const Color(0xFFFF8A1E), const Color(0xFF111111)];
      final cell = size.width / 8;
      for (var y = 0; y < 16; y++) {
        for (var x = 0; x < 8; x++) {
          canvas.drawRect(
            Rect.fromLTWH(x * cell, y * cell, cell, cell),
            Paint()..color = colours[(x + y) % 2],
          );
        }
      }
    }
    if (index == 1) {
      final shader = const SweepGradient(
        colors: [
          Color(0xFFFFCA6E),
          Color(0xFFFF78D6),
          Color(0xFF5E17EB),
          Color(0xFFFF8A1E),
        ],
      ).createShader(rect);
      canvas.drawCircle(
        Offset(size.width, 0),
        size.width * .6,
        Paint()
          ..shader = shader
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 55),
      );
    }
  }

  @override
  bool shouldRepaint(covariant WrappedPosterPainter oldDelegate) =>
      oldDelegate.index != index;
}
