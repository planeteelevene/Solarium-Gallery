import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/solarium_strings.dart';
import '../models/gallery_models.dart';
import '../services/device_media_service.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/sample_artwork.dart';
import '../widgets/selection_bars.dart';
import 'album_detail_screen.dart';
import 'privacy_management_screen.dart';

const Color kStoragePhotoColor = Color(0xFF2CE5C6);
const Color kStorageVideoColor = Color(0xFFFF8B5E);
const Color kStorageGifColor = Color(0xFF9E86FF);
const Color kStorageScreenshotColor = Color(0xFF4ECBFF);
const Color kStorageHiddenColor = Color(0xFFFFD166);
const Color kStorageExcludedColor = Color(0xFFB0BEC5);
const Color kStorageTrashColor = Color(0xFFFF6B81);

const List<Color> _kFolderBadgeColors = [
  Color(0xFFFFA570),
  Color(0xFF9E86FF),
  Color(0xFFFFC845),
  Color(0xFFEC5EA8),
  Color(0xFF3CD4E6),
  Color(0xFF52D14F),
  Color(0xFF53A3FF),
  Color(0xFFFF8095),
];

const LinearGradient _kHeroGradient = LinearGradient(
  colors: [Color(0xFFFF9A62), Color(0xFFFF5FA2)],
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
);

/// Formats a size in megabytes using the most readable unit per value (KB, MB, GB, TB).
String formatStorageMb(double mb) {
  if (mb <= 0) return '—';
  if (mb >= 1024 * 1024) {
    return '${(mb / (1024 * 1024)).toStringAsFixed(2)} TB';
  }
  if (mb >= 1024) {
    return '${(mb / 1024).toStringAsFixed(1)} GB';
  }
  if (mb >= 1) {
    return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
  }
  final kb = (mb * 1024).round();
  return kb > 0 ? '$kb KB' : '<1 KB';
}

double _parseSizeLabelToMb(String label) {
  final m = RegExp(
    r'([\d.,]+)\s*(tb|gb|mb|kb|b)?',
    caseSensitive: false,
  ).firstMatch(label.trim());
  if (m == null) return 0.0;
  final raw = double.tryParse((m.group(1) ?? '').replaceAll(',', '')) ?? 0.0;
  final unit = (m.group(2) ?? 'mb').toLowerCase();
  return switch (unit) {
    'tb' => raw * 1024 * 1024,
    'gb' => raw * 1024,
    'kb' => raw / 1024,
    'b' => raw / (1024 * 1024),
    _ => raw,
  };
}

class MediaTypeStat {
  const MediaTypeStat({
    required this.label,
    required this.icon,
    required this.count,
    required this.sizeMb,
    required this.color,
    this.filterKey,
  });

  final String label;
  final IconData icon;
  final int count;
  final double sizeMb;
  final Color color;
  final String? filterKey;
}

class StorageBreakdown {
  const StorageBreakdown({
    required this.totalMb,
    required this.totalItems,
    required this.types,
    required this.extraCategories,
    required this.largestFolders,
    required this.smallestFolders,
    required this.top3SharePct,
    required this.insightLead,
    required this.insightRest,
  });

  final double totalMb;
  final int totalItems;
  final List<MediaTypeStat> types;
  final List<MediaTypeStat> extraCategories;
  final List<AlbumItem> largestFolders;
  final List<AlbumItem> smallestFolders;
  final int top3SharePct;
  final String insightLead;
  final String insightRest;

  static bool _isScreenshotAlbum(AlbumItem a) {
    final t = a.title.toLowerCase();
    final r = (a.relativePath ?? '').toLowerCase();
    return t.contains('screenshot') || r.contains('screenshot');
  }

  factory StorageBreakdown.compute(
    GalleryController controller,
    SolariumPalette palette,
  ) {
    final albums = controller.visibleAlbums.toList();
    var photoCount = 0;
    var videoCount = 0;
    var gifCount = 0;
    var screenshotCount = 0;

    var photoMb = 0.0;
    var videoMb = 0.0;
    var gifMb = 0.0;
    var screenshotMb = 0.0;

    for (final album in albums) {
      final isShot = _isScreenshotAlbum(album);
      final items = album.items;
      if (isShot) {
        screenshotCount += album.displayItemCount;
        screenshotMb += album.sizeBytesMb;
      }
      if (items.isNotEmpty) {
        var aPhoto = 0;
        var aVideo = 0;
        var aGif = 0;
        for (final item in items) {
          if (item.isVideo) {
            aVideo++;
          } else if (item.isGif) {
            aGif++;
          } else {
            aPhoto++;
          }
        }
        photoCount += aPhoto;
        videoCount += aVideo;
        gifCount += aGif;

        final counted = aPhoto + aVideo + aGif;
        final share = counted > 0 ? album.sizeBytesMb / counted : 0.0;
        photoMb += aPhoto * share;
        videoMb += aVideo * share;
        gifMb += aGif * share;
      } else {
        if (album.isVideoAlbum) {
          videoCount += album.displayItemCount;
          videoMb += album.sizeBytesMb;
        } else {
          photoCount += album.displayItemCount;
          photoMb += album.sizeBytesMb;
        }
      }
    }

    final hiddenAlbums = controller.hiddenAlbums;
    final hiddenCount = hiddenAlbums.fold<int>(
      0,
      (s, a) => s + a.displayItemCount,
    );
    final hiddenMb = hiddenAlbums.fold<double>(0, (s, a) => s + a.sizeBytesMb);

    final excludedDirs = controller.excludedDirectories;
    final excludedCount = excludedDirs.fold<int>(0, (s, d) => s + d.mediaCount);

    final trashItems = controller.trashItems;
    final trashCount = trashItems.length;
    final trashMb = trashItems.fold<double>(
      0,
      (s, t) => s + _parseSizeLabelToMb(t.sizeLabel),
    );

    final totalMb = albums.fold<double>(0, (s, a) => s + a.sizeBytesMb);
    final totalItems = photoCount + videoCount + gifCount;

    final types = <MediaTypeStat>[
      MediaTypeStat(
        label: SolariumStrings.tx('Photos'),
        icon: Icons.photo_outlined,
        count: photoCount,
        sizeMb: photoMb,
        color: kStoragePhotoColor,
        filterKey: 'photos',
      ),
      MediaTypeStat(
        label: SolariumStrings.tx('Videos'),
        icon: Icons.movie_outlined,
        count: videoCount,
        sizeMb: videoMb,
        color: kStorageVideoColor,
        filterKey: 'videos',
      ),
      MediaTypeStat(
        label: 'GIFs',
        icon: Icons.gif_box_outlined,
        count: gifCount,
        sizeMb: gifMb,
        color: kStorageGifColor,
        filterKey: 'gifs',
      ),
      MediaTypeStat(
        label: SolariumStrings.tx('Screenshots'),
        icon: Icons.screenshot_rounded,
        count: screenshotCount,
        sizeMb: screenshotMb,
        color: kStorageScreenshotColor,
        filterKey: 'screenshots',
      ),
    ];

    final extraCategories = <MediaTypeStat>[
      MediaTypeStat(
        label: 'Hidden folders',
        icon: Icons.visibility_off_outlined,
        count: hiddenCount,
        sizeMb: hiddenMb,
        color: kStorageHiddenColor,
        filterKey: 'hidden',
      ),
      MediaTypeStat(
        label: 'Excluded folders',
        icon: Icons.folder_off_outlined,
        count: excludedCount,
        sizeMb: 0.0,
        color: kStorageExcludedColor,
        filterKey: 'excluded',
      ),
      MediaTypeStat(
        label: 'Deleted / Trash',
        icon: Icons.delete_outline_rounded,
        count: trashCount,
        sizeMb: trashMb,
        color: kStorageTrashColor,
        filterKey: 'trash',
      ),
    ];

    final sized = albums.where((a) => a.sizeBytesMb > 0).toList();
    final largest = [...sized]
      ..sort((a, b) => b.sizeBytesMb.compareTo(a.sizeBytesMb));
    final smallest = [...sized]
      ..sort((a, b) => a.sizeBytesMb.compareTo(b.sizeBytesMb));

    final top3Mb = largest
        .take(3)
        .fold<double>(0, (s, a) => s + a.sizeBytesMb);
    final top3Pct = totalMb > 0 ? (top3Mb / totalMb * 100).round() : 0;

    final videoPct = totalMb > 0 ? (videoMb / totalMb * 100).round() : 0;
    final photoPct = totalMb > 0 ? (photoMb / totalMb * 100).round() : 0;
    String lead;
    String rest;
    if (totalMb <= 0) {
      lead = 'Ready to analyse.';
      rest = ' Scan folders to see what takes up the most room.';
    } else if (videoPct >= 60) {
      lead = '$videoPct% video.';
      rest = ' Your library is basically a cinema with a photo album attached.';
    } else if (photoPct >= 70) {
      lead = '$photoPct% photos.';
      rest = ' Mostly snapshots and memories taking up your space.';
    } else {
      lead = '$photoPct% photo · $videoPct% video.';
      rest = ' A balanced mix of memories and clips.';
    }

    return StorageBreakdown(
      totalMb: totalMb,
      totalItems: totalItems,
      types: types,
      extraCategories: extraCategories,
      largestFolders: largest,
      smallestFolders: smallest,
      top3SharePct: top3Pct,
      insightLead: lead,
      insightRest: rest,
    );
  }
}

class StorageInsightsScreen extends StatefulWidget {
  const StorageInsightsScreen({super.key, required this.controller});

  final GalleryController controller;

  @override
  State<StorageInsightsScreen> createState() => _StorageInsightsScreenState();
}

class _StorageInsightsScreenState extends State<StorageInsightsScreen>
    with TickerProviderStateMixin {
  bool _showAllFolders = false;
  late final AnimationController _entryController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 780),
  )..forward();
  late final Animation<double> _entryCurve = CurvedAnimation(
    parent: _entryController,
    curve: Curves.easeOutCubic,
  );
  late final AnimationController _barsController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..forward();
  late final Animation<double> _barsCurve = CurvedAnimation(
    parent: _barsController,
    curve: Curves.easeOutCubic,
  );

  @override
  void dispose() {
    _barsController.dispose();
    _entryController.dispose();
    super.dispose();
  }

  void _openAlbum(AlbumItem album) {
    final totalMb = widget.controller.visibleAlbums.fold<double>(
      0,
      (s, a) => s + a.sizeBytesMb,
    );
    _openInsightAlbum(context, widget.controller, album, totalMb);
  }

  void _openFolderList({
    required String title,
    required List<AlbumItem> folders,
    required double totalMb,
  }) {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _StorageFolderListScreen(
          controller: widget.controller,
          title: title,
          folders: folders,
          totalMb: totalMb,
        ),
      ),
    );
  }

  void _openCategory(MediaTypeStat stat, List<AlbumItem> allLargest) {
    HapticFeedback.lightImpact();
    switch (stat.filterKey) {
      case 'hidden':
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => HiddenAlbumsScreen(controller: widget.controller),
          ),
        );
        return;
      case 'excluded':
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                ExcludedFoldersScreen(controller: widget.controller),
          ),
        );
        return;
      case 'trash':
        showSolariumToast(
          context,
          '${widget.controller.trashItems.length} item(s) in Trash',
        );
        return;
    }
    final filtered = switch (stat.filterKey) {
      'videos' => allLargest.where((a) => a.isVideoAlbum).toList(),
      'photos' => allLargest.where((a) => !a.isVideoAlbum).toList(),
      'gifs' =>
        allLargest.where((a) => a.items.any((i) => i.isGif)).toList(),
      'screenshots' =>
        allLargest.where((a) => StorageBreakdown._isScreenshotAlbum(a)).toList(),
      _ => allLargest,
    };
    final totalMb = widget.controller.visibleAlbums.fold<double>(
      0,
      (s, a) => s + a.sizeBytesMb,
    );
    _openFolderList(
      title: stat.label,
      folders: filtered,
      totalMb: totalMb,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final palette = SolariumPalette.fromSettings(
          ctrl.settings,
          Theme.of(context).brightness,
        );
        final data = StorageBreakdown.compute(ctrl, palette);
        final largest = data.largestFolders;
        final biggest = largest.isNotEmpty ? largest.first : null;
        final smallest = data.smallestFolders.isNotEmpty
            ? data.smallestFolders.first
            : null;
        final maxMb = biggest?.sizeBytesMb ?? 1.0;
        final visibleCount = _showAllFolders ? largest.length : 8;
        final displayed = largest.take(visibleCount).toList();
        final remainingCount = largest.length - displayed.length;
        final top3Names = largest
            .take(3)
            .map((a) => a.title.split(' ').first)
            .join(', ');
        final largestVideoAlbum =
            largest.where((a) => a.isVideoAlbum).firstOrNull ?? biggest;

        return AnimatedBuilder(
          animation: Listenable.merge([_entryCurve, _barsCurve]),
          builder: (context, _) {
            final t = _entryCurve.value;
            final barBase = _barsCurve.value;
            double barProgressForRow(int index) {
              final start = (index * 0.05).clamp(0.0, 0.35);
              final raw = ((_barsController.value - start) / (1.0 - start))
                  .clamp(0.0, 1.0);
              return Curves.easeOutCubic.transform(raw);
            }
            return Scaffold(
              backgroundColor: palette.background,
              body: SafeArea(
                child: Column(
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                      child: Row(
                        children: [
                          Material(
                            color: palette.elevated,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => Navigator.of(context).pop(),
                              child: SizedBox(
                                width: 40,
                                height: 40,
                                child: Icon(
                                  Icons.chevron_left_rounded,
                                  color: palette.textPrimary,
                                  size: 24,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'SETTINGS',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 10.5,
                                  letterSpacing: 1.1,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                SolariumStrings.tx('Storage Insights'),
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  height: 1.15,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Scrollable body
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                        children: [
                          // Hero Summary Card
                          Opacity(
                            opacity: t.clamp(0.0, 1.0),
                            child: Transform.translate(
                              offset: Offset(0, (1.0 - t) * 14),
                              child: Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: palette.card,
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                    color: palette.divider.withValues(
                                      alpha: 0.7,
                                    ),
                                    width: 0.7,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ShaderMask(
                                      shaderCallback: (bounds) =>
                                          _kHeroGradient.createShader(bounds),
                                      child: Text(
                                        formatStorageMb(data.totalMb * t),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 38,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -0.5,
                                          height: 1.05,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '${ctrl.formattedTotalMediaCount} items across ${ctrl.visibleAlbums.length} folders',
                                      style: TextStyle(
                                        color: palette.textSecondary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(99),
                                      child: SizedBox(
                                        height: 10,
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: FractionallySizedBox(
                                            widthFactor: barBase.clamp(0.0, 1.0),
                                            child: data.totalMb > 0
                                                ? Row(
                                                    children: [
                                                      for (final type
                                                          in data.types)
                                                        if (type.sizeMb > 0 &&
                                                            type.filterKey !=
                                                                'screenshots')
                                                          Expanded(
                                                            flex:
                                                                (type.sizeMb *
                                                                        100)
                                                                    .round()
                                                                    .clamp(
                                                                      1,
                                                                      1 << 30,
                                                                    ),
                                                            child: ColoredBox(
                                                              color: type.color,
                                                            ),
                                                          ),
                                                    ],
                                                  )
                                                : ColoredBox(
                                                    color: palette.pill,
                                                  ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Text.rich(
                                      TextSpan(
                                        style: TextStyle(
                                          color: palette.textPrimary.withValues(
                                            alpha: 0.82,
                                          ),
                                          fontSize: 13,
                                          height: 1.38,
                                          fontWeight: FontWeight.w500,
                                        ),
                                        children: [
                                          TextSpan(
                                            text: data.insightLead,
                                            style: const TextStyle(
                                              color: kStorageHiddenColor,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          TextSpan(text: data.insightRest),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),

                          // BY FILE TYPE 2x2 grid
                          _EyebrowLabel('BY FILE TYPE', palette),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _FileTypeCard(
                                  stat: data.types[0],
                                  totalMb: data.totalMb,
                                  progress: t,
                                  palette: palette,
                                  onTap: () =>
                                      _openCategory(data.types[0], largest),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _FileTypeCard(
                                  stat: data.types[1],
                                  totalMb: data.totalMb,
                                  progress: t,
                                  palette: palette,
                                  onTap: () =>
                                      _openCategory(data.types[1], largest),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _FileTypeCard(
                                  stat: data.types[2],
                                  totalMb: data.totalMb,
                                  progress: t,
                                  palette: palette,
                                  onTap: () =>
                                      _openCategory(data.types[2], largest),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _FileTypeCard(
                                  stat: data.types[3],
                                  totalMb: data.totalMb,
                                  progress: t,
                                  palette: palette,
                                  onTap: () =>
                                      _openCategory(data.types[3], largest),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),

                          // LIBRARY SECTIONS (Hidden, Excluded, Trash)
                          _EyebrowLabel('LIBRARY & CLEANUP', palette),
                          const SizedBox(height: 10),
                          Container(
                            decoration: BoxDecoration(
                              color: palette.card,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: palette.divider.withValues(alpha: 0.6),
                                width: 0.6,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                for (
                                  var i = 0;
                                  i < data.extraCategories.length;
                                  i++
                                ) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 1,
                                      thickness: 0.6,
                                      color: palette.divider,
                                      indent: 50,
                                    ),
                                  _ExtraCategoryRow(
                                    stat: data.extraCategories[i],
                                    palette: palette,
                                    onTap: () => _openCategory(
                                      data.extraCategories[i],
                                      largest,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),

                          // HIGHLIGHTS 3-column strip
                          _EyebrowLabel('HIGHLIGHTS', palette),
                          const SizedBox(height: 10),
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _HighlightTile(
                                    label: 'BIGGEST',
                                    value: biggest?.title ?? '—',
                                    valueColor: kStorageVideoColor,
                                    subtitle:
                                        biggest != null && data.totalMb > 0
                                        ? '${formatStorageMb(biggest.sizeBytesMb)}, ${(biggest.sizeBytesMb / data.totalMb * 100).round()}% of all'
                                        : 'No data',
                                    palette: palette,
                                    onTap: () => _openFolderList(
                                      title: 'Top 3 Folders',
                                      folders: largest.take(3).toList(),
                                      totalMb: data.totalMb,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _HighlightTile(
                                    label: 'SMALLEST',
                                    value: smallest?.title ?? '—',
                                    valueColor: kStorageScreenshotColor,
                                    subtitle: smallest != null
                                        ? '${formatStorageMb(smallest.sizeBytesMb)}, ${smallest.displayItemCount} items'
                                        : 'No data',
                                    palette: palette,
                                    onTap: smallest == null
                                        ? null
                                        : () => _openAlbum(smallest),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _HighlightTile(
                                    label: 'TOP 3',
                                    value: '${(data.top3SharePct * t).round()}%',
                                    valueColor: const Color(0xFF52D14F),
                                    subtitle: top3Names.isEmpty
                                        ? '—'
                                        : top3Names,
                                    palette: palette,
                                    onTap: () => _openFolderList(
                                      title: 'Top 3 Folders',
                                      folders: largest.take(3).toList(),
                                      totalMb: data.totalMb,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),

                          // ALL FOLDERS · BIGGEST TO SMALLEST
                          _EyebrowLabel(
                            'ALL FOLDERS · BIGGEST TO SMALLEST',
                            palette,
                          ),
                          const SizedBox(height: 10),
                          for (var i = 0; i < displayed.length; i++)
                            _FolderBreakdownRow(
                              album: displayed[i],
                              badgeColor:
                                  _kFolderBadgeColors[i %
                                      _kFolderBadgeColors.length],
                              totalMb: data.totalMb,
                              maxMb: maxMb,
                              progress: barProgressForRow(i),
                              palette: palette,
                              onTap: () => _openAlbum(displayed[i]),
                            ),
                          if (remainingCount > 0)
                            Center(
                              child: TextButton(
                                onPressed: () =>
                                    setState(() => _showAllFolders = true),
                                child: Text(
                                  '+ $remainingCount more folder${remainingCount == 1 ? '' : 's'}',
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Bottom solid theme CTA (no gradients)
                    if (largestVideoAlbum != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: palette.accentPill,
                              foregroundColor: palette.accentPillText,
                              disabledBackgroundColor: palette.pill,
                              disabledForegroundColor: palette.textSecondary,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              elevation: 0,
                            ),
                            onPressed: () => _openFolderList(
                              title: largestVideoAlbum.isVideoAlbum
                                  ? 'Large Videos'
                                  : 'Largest Folders',
                              folders: largestVideoAlbum.isVideoAlbum
                                  ? largest
                                        .where((a) => a.isVideoAlbum)
                                        .toList()
                                  : largest,
                              totalMb: data.totalMb,
                            ),
                            child: Text(
                              largestVideoAlbum.isVideoAlbum
                                  ? 'Review large videos'
                                  : 'Review largest folder',
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _EyebrowLabel extends StatelessWidget {
  const _EyebrowLabel(this.text, this.palette);

  final String text;
  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Text(
        text,
        style: TextStyle(
          color: palette.textSecondary,
          fontSize: 11,
          letterSpacing: 1.0,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}


class _FileTypeCard extends StatelessWidget {
  const _FileTypeCard({
    required this.stat,
    required this.totalMb,
    required this.progress,
    required this.palette,
    required this.onTap,
  });

  final MediaTypeStat stat;
  final double totalMb;
  final double progress;
  final SolariumPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasData = stat.sizeMb > 0;
    final pct = totalMb > 0 ? (stat.sizeMb / totalMb * 100).round() : 0;
    return Material(
      color: palette.card,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: palette.divider.withValues(alpha: 0.6),
              width: 0.6,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: stat.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      stat.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                hasData ? formatStorageMb(stat.sizeMb * progress) : '—',
                style: TextStyle(
                  color: hasData
                      ? palette.textPrimary
                      : palette.textSecondary.withValues(alpha: 0.55),
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${stat.count} item${stat.count == 1 ? '' : 's'}${hasData ? ' · $pct%' : ''}',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class _ExtraCategoryRow extends StatelessWidget {
  const _ExtraCategoryRow({
    required this.stat,
    required this.palette,
    required this.onTap,
  });

  final MediaTypeStat stat;
  final SolariumPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: stat.color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(stat.icon, color: stat.color, size: 16),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                stat.label,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              stat.sizeMb > 0
                  ? '${stat.count} · ${formatStorageMb(stat.sizeMb)}'
                  : '${stat.count} item${stat.count == 1 ? '' : 's'}',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              color: palette.textSecondary,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}


class _HighlightTile extends StatelessWidget {
  const _HighlightTile({
    required this.label,
    required this.value,
    required this.valueColor,
    required this.subtitle,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final String value;
  final Color valueColor;
  final String subtitle;
  final SolariumPalette palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: palette.card,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: palette.divider.withValues(alpha: 0.6),
              width: 0.6,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 9.5,
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: valueColor,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class _FolderBreakdownRow extends StatelessWidget {
  const _FolderBreakdownRow({
    required this.album,
    required this.badgeColor,
    required this.totalMb,
    required this.maxMb,
    required this.progress,
    required this.palette,
    required this.onTap,
  });

  final AlbumItem album;
  final Color badgeColor;
  final double totalMb;
  final double maxMb;
  final double progress;
  final SolariumPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pct = totalMb > 0 ? (album.sizeBytesMb / totalMb * 100).round() : 0;
    final initial = album.title.trim().isNotEmpty
        ? album.title.trim().characters.first.toUpperCase()
        : '?';
    final rightLabel = pct >= 1
        ? '${formatStorageMb(album.sizeBytesMb)} · $pct%'
        : '${formatStorageMb(album.sizeBytesMb)} · ${album.displayItemCount} items';
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: badgeColor,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: const TextStyle(
                  color: Colors.black,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          album.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        rightLabel,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: maxMb > 0
                          ? (album.sizeBytesMb / maxMb) * progress
                          : 0,
                      minHeight: 5,
                      color: Colors.white,
                      backgroundColor: palette.elevated,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _openInsightAlbum(
  BuildContext context,
  GalleryController controller,
  AlbumItem album,
  double totalMb,
) {
  HapticFeedback.lightImpact();
  if (album.isGroup && album.groupedAlbums.isNotEmpty) {
    final children = [...album.groupedAlbums]
      ..sort((a, b) => b.sizeBytesMb.compareTo(a.sizeBytesMb));
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _StorageFolderListScreen(
          controller: controller,
          title: album.title,
          folders: children,
          totalMb: totalMb > 0 ? totalMb : album.sizeBytesMb,
          looseItems: album.items,
        ),
      ),
    );
    return;
  }
  unawaited(controller.ensureAlbumItemsLoaded(album.id, loadAllPages: true));
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AlbumDetailScreen(
        controller: controller,
        albumId: album.id,
        ignoreGlobalFilter: true,
      ),
    ),
  );
}

/// Dedicated scrollable folder list opened from Storage Insights categories
/// and parent/group folders — displays child subfolders sorted by size
/// descending (with cover thumbnails, item counts, and sizes) without jamming
/// them into the album-cover header.
class _StorageFolderListScreen extends StatelessWidget {
  const _StorageFolderListScreen({
    required this.controller,
    required this.title,
    required this.folders,
    required this.totalMb,
    this.looseItems = const [],
  });

  final GalleryController controller;
  final String title;
  final List<AlbumItem> folders;
  final double totalMb;
  final List<MediaItem> looseItems;

  @override
  Widget build(BuildContext context) {
    final palette = SolariumPalette.fromSettings(
      controller.settings,
      Theme.of(context).brightness,
    );
    final sorted = [...folders]
      ..sort((a, b) => b.sizeBytesMb.compareTo(a.sizeBytesMb));
    final maxMb = sorted.isEmpty ? 1.0 : sorted.first.sizeBytesMb;
    final sectionTotalMb = sorted.fold<double>(
      0,
      (s, a) => s + a.sizeBytesMb,
    );
    final sectionItems = sorted.fold<int>(
      0,
      (s, a) => s + a.displayItemCount,
    );

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: palette.background,
        foregroundColor: palette.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              '${sorted.length} folder${sorted.length == 1 ? '' : 's'} · $sectionItems items · ${formatStorageMb(sectionTotalMb)}',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      body: sorted.isEmpty && looseItems.isEmpty
          ? Center(
              child: Text(
                'No folders found for $title',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                for (var i = 0; i < sorted.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _SubfolderStorageCard(
                    album: sorted[i],
                    badgeColor:
                        _kFolderBadgeColors[i % _kFolderBadgeColors.length],
                    totalMb: totalMb,
                    maxMb: maxMb,
                    palette: palette,
                    onTap: () => _openInsightAlbum(
                      context,
                      controller,
                      sorted[i],
                      totalMb,
                    ),
                  ),
                ],
                if (looseItems.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _EyebrowLabel('ITEMS IN THIS FOLDER', palette),
                  const SizedBox(height: 8),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          crossAxisSpacing: 2,
                          mainAxisSpacing: 2,
                        ),
                    itemCount: looseItems.length,
                    itemBuilder: (_, idx) => MediaArtworkTile(
                      item: looseItems[idx],
                      showBadges: true,
                      thumbnailSize: 240,
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _SubfolderStorageCard extends StatelessWidget {
  const _SubfolderStorageCard({
    required this.album,
    required this.badgeColor,
    required this.totalMb,
    required this.maxMb,
    required this.palette,
    required this.onTap,
  });

  final AlbumItem album;
  final Color badgeColor;
  final double totalMb;
  final double maxMb;
  final SolariumPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pct = totalMb > 0 ? (album.sizeBytesMb / totalMb * 100).round() : 0;
    final initial = album.title.trim().isNotEmpty
        ? album.title.trim().characters.first.toUpperCase()
        : '?';
    final cover = album.coverAsset;
    return Material(
      color: palette.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: cover != null
                      ? DeviceAssetThumbnail(
                          asset: cover,
                          size: 120,
                          fit: BoxFit.cover,
                        )
                      : Container(
                          color: badgeColor,
                          alignment: Alignment.center,
                          child: Text(
                            initial,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            album.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          pct >= 1
                              ? '${formatStorageMb(album.sizeBytesMb)} · $pct%'
                              : formatStorageMb(album.sizeBytesMb),
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      album.isGroup
                          ? '${album.groupedAlbums.length} folder${album.groupedAlbums.length == 1 ? '' : 's'} · ${album.displayItemCount} items'
                          : '${album.displayItemCount} item${album.displayItemCount == 1 ? '' : 's'}',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: maxMb > 0 ? album.sizeBytesMb / maxMb : 0,
                        minHeight: 4,
                        color: Colors.white,
                        backgroundColor: palette.elevated,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: palette.textSecondary,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
