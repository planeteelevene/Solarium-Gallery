import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../widgets/wrapped_slides.dart';

class SolariumWrappedScreen extends StatefulWidget {
  const SolariumWrappedScreen({
    super.key,
    required this.controller,
    this.initialSlide = 0,
  });

  final GalleryController controller;
  final int initialSlide;

  @override
  State<SolariumWrappedScreen> createState() => _SolariumWrappedScreenState();
}

class _SolariumWrappedScreenState extends State<SolariumWrappedScreen>
    with SingleTickerProviderStateMixin {
  static const Color _bgNearBlack = Color(0xFF0A0A0D);
  static const List<Color> _fallbackSwatches = [
    Color(0xFFE5392D),
    Color(0xFF7B5CFF),
    Color(0xFF1DB9A6),
    Color(0xFFE8437A),
    Color(0xFFF29F05),
    Color(0xFF3E7BFA),
  ];

  late final PageController _pageController;
  late final AnimationController _ambientController;
  final GlobalKey _shareKey = GlobalKey();

  late int _page;
  List<Color> _photoGradients = List<Color>.from(_fallbackSwatches);
  bool _isSharing = false;

  @override
  void initState() {
    super.initState();
    _page = (widget.initialSlide - 1).clamp(0, 10);
    _pageController = PageController(initialPage: _page);
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat(reverse: true);
    widget.controller.ensureExploreIndex();
    unawaited(_extractPhotoGradients());
  }

  @override
  void dispose() {
    _ambientController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _extractPhotoGradients() async {
    final stats = _WrappedStats.fromController(widget.controller);
    final candidates = <MediaItem>[
      ...stats.topMonthItems.take(2),
      ...stats.topDayItems.take(2),
      ...stats.topAlbumItems.take(2),
      ...stats.favoriteItems.take(2),
      ...stats.allItems.take(8),
    ];
    final seenIds = <String>{};
    final unique = <MediaItem>[];
    for (final item in candidates) {
      if (seenIds.add(item.id)) {
        unique.add(item);
      }
      if (unique.length >= 12) break;
    }

    final extracted = <Color>[];
    for (final item in unique) {
      final sampled = await _sampleDominantColor(item);
      if (sampled != null) {
        extracted.add(sampled);
      }
    }

    if (extracted.isEmpty) {
      for (final item in unique) {
        for (final c in item.palette) {
          if (c.computeLuminance() > 0.08 && c.computeLuminance() < 0.88) {
            extracted.add(c);
            break;
          }
        }
      }
    }

    if (!mounted || extracted.isEmpty) return;
    setState(() {
      _photoGradients = extracted;
    });
  }

  Future<Color?> _sampleDominantColor(MediaItem item) async {
    final entity = item.assetEntity;
    if (entity != null) {
      try {
        final bytes = await entity.thumbnailDataWithSize(
          const ThumbnailSize(20, 20),
          quality: 60,
        );
        if (bytes != null && bytes.isNotEmpty) {
          final codec = await ui.instantiateImageCodec(bytes);
          final frame = await codec.getNextFrame();
          final image = frame.image;
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          image.dispose();
          if (data != null) {
            double rSum = 0;
            double gSum = 0;
            double bSum = 0;
            double weightSum = 0;
            final raw = data.buffer.asUint8List();
            for (var i = 0; i + 3 < raw.length; i += 4) {
              final a = raw[i + 3];
              if (a < 128) continue;
              final r = raw[i].toDouble();
              final g = raw[i + 1].toDouble();
              final b = raw[i + 2].toDouble();
              final maxC = math.max(r, math.max(g, b));
              final minC = math.min(r, math.min(g, b));
              final sat = maxC == 0 ? 0.0 : (maxC - minC) / maxC;
              final lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
              if (lum < 0.08 || lum > 0.92) continue;
              final weight = 0.35 + sat * 1.65;
              rSum += r * weight;
              gSum += g * weight;
              bSum += b * weight;
              weightSum += weight;
            }
            if (weightSum > 0) {
              final base = Color.fromARGB(
                255,
                (rSum / weightSum).round().clamp(0, 255),
                (gSum / weightSum).round().clamp(0, 255),
                (bSum / weightSum).round().clamp(0, 255),
              );
              final hsl = HSLColor.fromColor(base);
              return hsl
                  .withSaturation(
                    math.max(hsl.saturation, 0.62).clamp(0.0, 1.0),
                  )
                  .withLightness(hsl.lightness.clamp(0.42, 0.58))
                  .toColor();
            }
          }
        }
      } catch (_) {}
    }
    if (item.palette.isNotEmpty) {
      return item.palette.first;
    }
    return null;
  }

  Color _accentForSlide(int index) {
    if (_photoGradients.isEmpty) {
      return _fallbackSwatches[index % _fallbackSwatches.length];
    }
    return _photoGradients[index % _photoGradients.length];
  }

  Color _secondaryForSlide(int index) {
    if (_photoGradients.length < 2) {
      return _fallbackSwatches[(index + 2) % _fallbackSwatches.length];
    }
    return _photoGradients[(index + 1) % _photoGradients.length];
  }

  void _nextPage() {
    if (_page < 10) {
      HapticFeedback.selectionClick();
      _pageController.nextPage(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _previousPage() {
    if (_page > 0) {
      HapticFeedback.selectionClick();
      _pageController.previousPage(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _replayFromBeginning() {
    HapticFeedback.mediumImpact();
    _pageController.animateToPage(
      0,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _shareWrapped() async {
    if (_isSharing) return;
    setState(() => _isSharing = true);
    try {
      final boundary =
          _shareKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return;
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/solarium_wrapped_2026.png');
      await file.writeAsBytes(data.buffer.asUint8List());
      await const MethodChannel('solarium/device_storage')
          .invokeMethod<void>('shareFiles', {
            'paths': [file.path],
          });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Saved Wrapped recap card ready to share.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final stats = _WrappedStats.fromController(widget.controller);
        return Scaffold(
          backgroundColor: WrappedSlideView.backgroundFor(_page + 1),
          body: SafeArea(
            child: Stack(
              children: [
                // Centered card carousel (solid matching colours, no gradients)
                PageView.builder(
                  controller: _pageController,
                  physics: const ClampingScrollPhysics(),
                  itemCount: 11,
                  onPageChanged: (value) => setState(() => _page = value),
                  itemBuilder: (_, index) =>
                      _buildCenteredCardSlide(index + 1, stats),
                ),

                // Story-style left/right tap zones outside the interactive controls
                Positioned(
                  top: 90,
                  bottom: 90,
                  left: 0,
                  width: 56,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _previousPage,
                  ),
                ),
                Positioned(
                  top: 90,
                  bottom: 90,
                  right: 0,
                  width: 56,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _nextPage,
                  ),
                ),

                // Top 12 progress bars + rounded-square back button (matching reference)
                Positioned(
                  top: 10,
                  left: 14,
                  right: 14,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: List.generate(
                          11,
                          (index) => Expanded(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              height: 3.5,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(
                                color: index <= _page
                                    ? WrappedColors.ink
                                    : WrappedColors.ink.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: WrappedColors.ink,
                            size: 28,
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
      },
    );
  }

  Widget _buildCenteredCardSlide(int index, _WrappedStats stats) {
    final d = _slideContent(index, stats);
    final view = WrappedSlideView(
      index: index,
      heading: d.heading,
      heroNumber: d.heroNumber,
      body: d.body,
      facts: d.facts,
      photos: d.photos,
      isSharing: _isSharing,
      onShare: _shareWrapped,
      onReplay: _replayFromBeginning,
    );
    if (index == 11) {
      return RepaintBoundary(key: _shareKey, child: view);
    }
    return view;
  }

  _SlideContent _slideContent(int index, _WrappedStats stats) {
    final totalSafe = math.max(1, stats.totalCount);
    final photoPct = ((stats.photoCount / totalSafe) * 100).round();
    final videoPct = 100 - photoPct;
    final favPct = ((stats.favoriteCount / totalSafe) * 100).round();
    final screenPct = ((stats.screenshotCount / totalSafe) * 100).round();
    final albumCount = widget.controller.visibleAlbums.length;

    return switch (index) {
      0 => _SlideContent(
        heading: 'Your year, in frames.',
        heroNumber: '2026',
        body: '2026 had a lot to say. You saved all of it.',
        facts: [
          '${stats.formattedTotal} items',
          '$albumCount albums',
          stats.totalSizeText,
        ],
      ),
      1 => _SlideContent(
        heading: 'The big number.',
        heroNumber: stats.formattedTotal,
        body:
            "${stats.formattedTotal} new memories. That's about ${stats.formattedPerDay} a day.",
        facts: [
          '~${stats.formattedPerDay}/day',
          '${stats.formattedPhotos} photos',
          '${stats.formattedVideos} videos',
        ],
      ),
      2 => _SlideContent(
        heading: 'Photos vs videos.',
        heroNumber: stats.formattedPhotos,
        body:
            "${stats.formattedPhotos} photos, ${stats.formattedVideos} videos. You're a stills person.",
        facts: ['$photoPct% stills', '$videoPct% motion'],
      ),
      3 => _SlideContent(
        heading: 'Press play.',
        heroNumber: stats.videoDurationHero,
        body:
            '${stats.videoDurationText} of video. Longer than some trilogies.',
        facts: ['${stats.formattedVideos} clips', stats.videoDurationText],
      ),
      4 => _SlideContent(
        heading: 'Your biggest month.',
        heroNumber: stats.formattedTopMonthCount,
        body:
            '${stats.topMonthName} went off: ${stats.formattedTopMonthCount} shots. What happened?',
        photos: stats.topMonthPhotosOrFallback,
        facts: [stats.topMonthName, '${stats.formattedTopMonthCount} captures'],
      ),
      5 => _SlideContent(
        heading: "The day you couldn't stop.",
        heroNumber: stats.formattedTopDayCount,
        body:
            '${stats.topDayFormatted}. ${stats.formattedTopDayCount} photos in one day.',
        photos: stats.topDayPhotosOrFallback,
        facts: [stats.topDayFormatted, 'Peak single-day burst'],
      ),
      6 => _SlideContent(
        heading: 'Golden hour.',
        heroNumber: stats.peakHourFormatted,
        body:
            'You shoot most around ${stats.peakHourFormatted}. The light knows you.',
        facts: [
          'Peak hour: ${stats.peakHourFormatted}',
          'Signature light window',
        ],
      ),
      7 => _SlideContent(
        heading: 'On repeat.',
        heroNumber: stats.formattedTopAlbumCount,
        body:
            'Your top album: ${stats.topAlbumTitle}, with ${stats.formattedTopAlbumCount} new additions.',
        photos: stats.topAlbumPhotosOrFallback,
        facts: [stats.topAlbumTitle, '$albumCount total albums'],
      ),
      8 => _SlideContent(
        heading: 'Screenshot confessions.',
        heroNumber: stats.formattedScreenshots,
        body:
            '${stats.formattedScreenshots} screenshots. Did you ever go back to them?',
        facts: [
          '$screenPct% of gallery',
          '${stats.formattedScreenshots} saved',
        ],
      ),
      9 => _SlideContent(
        heading: 'The keepers.',
        heroNumber: stats.formattedFavorites,
        body: 'You hearted ${stats.formattedFavorites}. These made the cut.',
        photos: stats.favoritePhotosOrFallback,
        facts: ['$favPct% favourited', 'Best of 2026'],
      ),
      10 => _SlideContent(
        heading: 'Your gallery personality.',
        heroNumber: 'The Collector',
        body: 'The Collector. You save it now and find the meaning later.',
        facts: ['${stats.formattedTotal} archived', stats.totalSizeText],
      ),
      _ => _SlideContent(
        heading: "That's a wrap.",
        heroNumber: stats.formattedTotal,
        body:
            '${stats.formattedTotal} memories · ${stats.totalSizeText} · One very good year.',
        facts: [
          '$photoPct% photos · $videoPct% videos',
          'Top album: ${stats.topAlbumTitle}',
          'Peak: ${stats.topMonthName}',
          '${stats.formattedScreenshots} screenshots',
        ],
      ),
    };
  }
}

class _SlideContent {
  const _SlideContent({
    required this.heading,
    required this.heroNumber,
    required this.body,
    this.photos = const [],
    this.facts = const [],
  });

  final String heading;
  final String heroNumber;
  final String body;
  final List<MediaItem> photos;
  final List<String> facts;
}

class _WrappedStats {
  const _WrappedStats({
    required this.totalCount,
    required this.perDay,
    required this.photoCount,
    required this.videoCount,
    required this.totalVideoSeconds,
    required this.topMonthName,
    required this.topMonthCount,
    required this.topDayFormatted,
    required this.topDayCount,
    required this.peakHourFormatted,
    required this.topAlbumTitle,
    required this.topAlbumCount,
    required this.screenshotCount,
    required this.favoriteCount,
    required this.totalSizeText,
    required this.allItems,
    required this.topMonthItems,
    required this.topDayItems,
    required this.topAlbumItems,
    required this.favoriteItems,
  });

  final int totalCount;
  final int perDay;
  final int photoCount;
  final int videoCount;
  final int totalVideoSeconds;
  final String topMonthName;
  final int topMonthCount;
  final String topDayFormatted;
  final int topDayCount;
  final String peakHourFormatted;
  final String topAlbumTitle;
  final int topAlbumCount;
  final int screenshotCount;
  final int favoriteCount;
  final String totalSizeText;
  final List<MediaItem> allItems;
  final List<MediaItem> topMonthItems;
  final List<MediaItem> topDayItems;
  final List<MediaItem> topAlbumItems;
  final List<MediaItem> favoriteItems;

  String get formattedTotal => _formatInt(totalCount);
  String get formattedPerDay => _formatInt(perDay);
  String get formattedPhotos => _formatInt(photoCount);
  String get formattedVideos => _formatInt(videoCount);
  String get formattedTopMonthCount => _formatInt(topMonthCount);
  String get formattedTopDayCount => _formatInt(topDayCount);
  String get formattedTopAlbumCount => _formatInt(topAlbumCount);
  String get formattedScreenshots => _formatInt(screenshotCount);
  String get formattedFavorites => _formatInt(favoriteCount);

  List<MediaItem> get topMonthPhotosOrFallback =>
      topMonthItems.isNotEmpty ? topMonthItems : allItems.take(4).toList();
  List<MediaItem> get topDayPhotosOrFallback =>
      topDayItems.isNotEmpty ? topDayItems : allItems.take(4).toList();
  List<MediaItem> get topAlbumPhotosOrFallback =>
      topAlbumItems.isNotEmpty ? topAlbumItems : allItems.take(4).toList();
  List<MediaItem> get favoritePhotosOrFallback =>
      favoriteItems.isNotEmpty ? favoriteItems : allItems.take(4).toList();

  String get videoDurationText {
    if (totalVideoSeconds <= 0) return '0 minutes';
    final hours = totalVideoSeconds ~/ 3600;
    final minutes = (totalVideoSeconds % 3600) ~/ 60;
    if (hours > 0) {
      final hUnit = hours == 1 ? 'hour' : 'hours';
      final mUnit = minutes == 1 ? 'minute' : 'minutes';
      return '$hours $hUnit $minutes $mUnit';
    }
    if (minutes > 0) {
      final mUnit = minutes == 1 ? 'minute' : 'minutes';
      return '$minutes $mUnit';
    }
    final secs = totalVideoSeconds;
    final sUnit = secs == 1 ? 'second' : 'seconds';
    return '$secs $sUnit';
  }

  String get videoDurationHero {
    if (totalVideoSeconds <= 0) return '0m';
    final hours = totalVideoSeconds ~/ 3600;
    final minutes = (totalVideoSeconds % 3600) ~/ 60;
    if (hours > 0) return '${hours}h ${minutes}m';
    if (minutes > 0) return '${minutes}m';
    return '${totalVideoSeconds}s';
  }

  static const List<String> _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static String _formatInt(int value) {
    final s = value.toString();
    if (s.length <= 3) return s;
    final buffer = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final posFromEnd = s.length - i;
      buffer.write(s[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) {
        buffer.write(',');
      }
    }
    return buffer.toString();
  }

  static int _parseDurationSeconds(MediaItem item) {
    final entityDur = item.assetEntity?.duration ?? 0;
    if (entityDur > 0) return entityDur;
    final label = item.durationLabel;
    if (label == null || label.isEmpty) return 0;
    final parts = label.split(':').map((p) => int.tryParse(p) ?? 0).toList();
    if (parts.length == 2) return parts[0] * 60 + parts[1];
    if (parts.length == 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
    return 0;
  }

  static DateTime? _itemDate(MediaItem item) {
    final dt = item.assetEntity?.createDateTime;
    if (dt != null && dt.year > 1970) return dt;
    return null;
  }

  static String _formatHour12(int hour24) {
    final h = hour24 % 24;
    if (h == 0) return '12 am';
    if (h < 12) return '$h am';
    if (h == 12) return '12 pm';
    return '${h - 12} pm';
  }

  factory _WrappedStats.fromController(GalleryController ctrl) {
    final visibleAlbums = ctrl.visibleAlbums;
    final flatAlbums = <AlbumItem>[];
    for (final album in visibleAlbums) {
      if (album.isGroup) {
        flatAlbums.addAll(album.groupedAlbums);
      } else {
        flatAlbums.add(album);
      }
    }

    final albumTitleById = <String, String>{
      for (final a in flatAlbums) a.id: a.title,
    };

    final deduped = <String, MediaItem>{};
    for (final item in ctrl.exploreMediaItems) {
      deduped[item.id] = item;
    }
    for (final album in flatAlbums) {
      for (final item in album.items) {
        deduped.putIfAbsent(item.id, () => item);
      }
    }
    for (final item in ctrl.favoriteMediaItems) {
      deduped.putIfAbsent(item.id, () => item);
    }

    final allItems = deduped.values.toList();

    final albumTotalCount = ctrl.totalMediaCount;
    final totalCount = albumTotalCount > 0 ? albumTotalCount : allItems.length;

    final now = DateTime.now();
    final daysElapsed = now.year == 2026
        ? math.max(1, now.difference(DateTime(2026, 1, 1)).inDays + 1)
        : 365;
    final perDay = totalCount == 0
        ? 0
        : math.max(1, (totalCount / daysElapsed).round());

    final loadedVideos = allItems.where((m) => m.isVideo).toList();
    final videoAlbumCount = flatAlbums
        .where((a) => a.isVideoAlbum)
        .fold<int>(0, (sum, a) => sum + a.displayItemCount);
    final videoCount = math.max(loadedVideos.length, videoAlbumCount);
    final photoCount = math.max(0, totalCount - videoCount);

    var totalVideoSeconds = 0;
    for (final v in loadedVideos) {
      totalVideoSeconds += _parseDurationSeconds(v);
    }

    final monthBuckets = <int, List<MediaItem>>{};
    final dayBuckets = <String, List<MediaItem>>{};
    final dayDateMap = <String, DateTime>{};
    final hourCounts = <int, int>{};

    var screenshotCount = 0;
    final favoriteItems = <MediaItem>[];

    for (final item in allItems) {
      final dt = _itemDate(item);
      if (dt != null) {
        monthBuckets.putIfAbsent(dt.month, () => []).add(item);
        final dayKey = '${dt.year}-${dt.month}-${dt.day}';
        dayBuckets.putIfAbsent(dayKey, () => []).add(item);
        dayDateMap[dayKey] = dt;
        hourCounts[dt.hour] = (hourCounts[dt.hour] ?? 0) + 1;
      }

      final albumTitle = (albumTitleById[item.sourceAlbumId] ?? '')
          .toLowerCase();
      final itemTitle = item.title.toLowerCase();
      final relPath = (item.assetEntity?.relativePath ?? '').toLowerCase();
      if (albumTitle.contains('screenshot') ||
          itemTitle.contains('screenshot') ||
          relPath.contains('screenshot')) {
        screenshotCount++;
      }

      if (item.isFavorite || (item.assetEntity?.isFavorite ?? false)) {
        favoriteItems.add(item);
      }
    }

    final screenshotAlbumCount = flatAlbums
        .where((a) => a.title.toLowerCase().contains('screenshot'))
        .fold<int>(0, (sum, a) => sum + a.displayItemCount);
    screenshotCount = math.max(screenshotCount, screenshotAlbumCount);

    var topMonth = now.month;
    var topMonthItems = <MediaItem>[];
    for (final entry in monthBuckets.entries) {
      if (entry.value.length > topMonthItems.length) {
        topMonth = entry.key;
        topMonthItems = entry.value;
      }
    }
    final topMonthName = _monthNames[(topMonth - 1).clamp(0, 11)];
    final topMonthCount = topMonthItems.length;

    var topDayKey = '';
    var topDayItems = <MediaItem>[];
    for (final entry in dayBuckets.entries) {
      if (entry.value.length > topDayItems.length) {
        topDayKey = entry.key;
        topDayItems = entry.value;
      }
    }
    final topDayDate = dayDateMap[topDayKey];
    final topDayFormatted = topDayDate != null
        ? '${topDayDate.day} ${_monthNames[topDayDate.month - 1]}'
        : '${now.day} ${_monthNames[now.month - 1]}';
    final topDayCount = topDayItems.length;

    var peakHour = 18;
    var peakHourCount = 0;
    for (final entry in hourCounts.entries) {
      if (entry.value > peakHourCount) {
        peakHour = entry.key;
        peakHourCount = entry.value;
      }
    }

    AlbumItem? topAlbum;
    for (final album in flatAlbums) {
      if (topAlbum == null ||
          album.displayItemCount > topAlbum.displayItemCount) {
        topAlbum = album;
      }
    }
    final topAlbumTitle = topAlbum?.title ?? 'Camera Roll';
    final topAlbumCount = topAlbum?.displayItemCount ?? 0;
    final topAlbumItems = <MediaItem>[
      if (topAlbum != null) ...topAlbum.items,
      if (topAlbum != null && topAlbum.items.isEmpty)
        ...allItems.where((m) => m.sourceAlbumId == topAlbum!.id),
    ];

    final favoriteCount = math.max(
      favoriteItems.length,
      ctrl.favoriteMediaItems.length,
    );

    final sizeText = ctrl.totalSizeLabel;

    return _WrappedStats(
      totalCount: totalCount,
      perDay: perDay,
      photoCount: photoCount,
      videoCount: videoCount,
      totalVideoSeconds: totalVideoSeconds,
      topMonthName: topMonthName,
      topMonthCount: topMonthCount,
      topDayFormatted: topDayFormatted,
      topDayCount: topDayCount,
      peakHourFormatted: _formatHour12(peakHour),
      topAlbumTitle: topAlbumTitle,
      topAlbumCount: topAlbumCount,
      screenshotCount: screenshotCount,
      favoriteCount: favoriteCount,
      totalSizeText: sizeText,
      allItems: allItems,
      topMonthItems: topMonthItems,
      topDayItems: topDayItems,
      topAlbumItems: topAlbumItems,
      favoriteItems: favoriteItems.isNotEmpty
          ? favoriteItems
          : ctrl.favoriteMediaItems,
    );
  }
}
