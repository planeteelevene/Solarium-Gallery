import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';

class SampleGalleryData {
  static const List<List<Color>> _mosaicPalettes = [
    [Color(0xFF9F1D24), Color(0xFF28060A), Color(0xFFFF6D5A)],
    [Color(0xFFF6D32D), Color(0xFF1A1614), Color(0xFFFFEA70)],
    [Color(0xFFE9E2D4), Color(0xFF425951), Color(0xFFD68D5E)],
    [Color(0xFF42275A), Color(0xFF734B6D), Color(0xFFFF758C)],
    [Color(0xFF213C6B), Color(0xFFE68A5C), Color(0xFF9CD3D9)],
    [Color(0xFF1E173B), Color(0xFF8C46A6), Color(0xFFFC9CE5)],
    [Color(0xFF14243B), Color(0xFF3E6C9A), Color(0xFFAAD8FF)],
    [Color(0xFF311E5E), Color(0xFF6247AA), Color(0xFFE2CFEA)],
    [Color(0xFFDB7F24), Color(0xFF4F2307), Color(0xFFF7CE68)],
    [Color(0xFFB31919), Color(0xFF160B0B), Color(0xFFF3725B)],
    [Color(0xFF1F7A8C), Color(0xFF0E2C36), Color(0xFFA8DADC)],
    [Color(0xFF2A7D74), Color(0xFF162C29), Color(0xFFD2F3E0)],
    [Color(0xFF3D5A80), Color(0xFF98C1D9), Color(0xFFE0FBFC)],
    [Color(0xFF6B705C), Color(0xFFA5A58D), Color(0xFFFFE8D6)],
    [Color(0xFFF48C06), Color(0xFF9D0208), Color(0xFFFFBA08)],
    [Color(0xFF1B4332), Color(0xFF52B788), Color(0xFFD8F3DC)],
    [Color(0xFF1D3557), Color(0xFF457B9D), Color(0xFFE63946)],
    [Color(0xFF2B2D42), Color(0xFF8D99AE), Color(0xFFEF233C)],
    [Color(0xFF7F5539), Color(0xFFB08968), Color(0xFFEDE0D4)],
    [Color(0xFF3A0CA3), Color(0xFF7209B7), Color(0xFFF72585)],
    [Color(0xFF005F73), Color(0xFF0A9396), Color(0xFFE9D8A6)],
    [Color(0xFF540B0E), Color(0xFF9E2A2B), Color(0xFFE09F3E)],
    [Color(0xFF22223B), Color(0xFF4A4E69), Color(0xFFC9ADA7)],
    [Color(0xFF264653), Color(0xFF2A9D8F), Color(0xFFE9C46A)],
  ];

  static const List<String> _months = [
    'Dec 2026',
    'Nov 2026',
    'Oct 2026',
    'Sep 2026',
    'Aug 2026',
    'Jun 2026',
    'Mar 2026',
    'Jan 2026',
    'Nov 2025',
    'Jul 2025',
    'Feb 2025',
    'Aug 2024',
    'May 2023',
    'Oct 2021',
    'Jul 2018',
  ];

  static List<MediaItem> buildSampleMedia({
    required String albumId,
    required int count,
    bool mostlyVideo = false,
  }) {
    final seed = albumId.hashCode.abs();
    return List<MediaItem>.generate(count, (i) {
      final palette = _mosaicPalettes[(seed + i * 7) % _mosaicPalettes.length];
      final isVideo = mostlyVideo ? (i % 5 != 0) : (i % 14 == 3);
      final isGif = !isVideo && (i % 19 == 7);
      final month =
          _months[(i * _months.length ~/ count).clamp(0, _months.length - 1)];
      final secs = 8 + ((i * 13 + seed) % 52);
      final mins = (i % 4);
      final duration = isVideo
          ? '$mins:${secs.toString().padLeft(2, '0')}'
          : null;

      return MediaItem(
        id: '${albumId}_item_$i',
        title: '${albumId.toUpperCase()}_${(1000 + i)}',
        dateLabel: '${(i % 28) + 1} $month',
        monthYear: month,
        palette: palette,
        artVariant: (seed + i) % 18,
        isVideo: isVideo,
        isGif: isGif,
        durationLabel: duration,
        isFavorite: i % 11 == 0,
        aspectRatio: switch (i % 5) {
          0 => 1.0,
          1 => 0.8,
          2 => 1.25,
          3 => 0.9,
          _ => 1.15,
        },
      );
    });
  }

  static List<AlbumItem> initialAlbums() {
    return [
      AlbumItem(
        id: 'softgrey',
        title: '✦ SoftGrey Wallpapers',
        displayItemCount: 1196,
        displaySize: '1.4 GB',
        sizeBytesMb: 1433.6,
        dateRange: 'Mar 2021 – Dec 2026',
        latestDate: 'Dec 2026',
        coverStyle: 0,
        coverPalette: const [
          Color(0xFF931A15),
          Color(0xFF1F0303),
          Color(0xFFFF5C47),
        ],
        items: buildSampleMedia(albumId: 'softgrey', count: 120),
      ),
      AlbumItem(
        id: 'vintage_radar',
        title: 'x Vintage Radar',
        displayItemCount: 10973,
        displaySize: '2.6 GB',
        sizeBytesMb: 2662.4,
        dateRange: 'Jan 2019 – Dec 2026',
        latestDate: 'Dec 2026',
        coverStyle: 1,
        coverPalette: const [
          Color(0xFF1D6217),
          Color(0xFF0A2107),
          Color(0xFFE74C2A),
        ],
        items: buildSampleMedia(albumId: 'vintage_radar', count: 144),
      ),
      AlbumItem(
        id: 'universal_studios',
        title: 'Universal Studios',
        displayItemCount: 4073,
        displaySize: '10.6 GB',
        sizeBytesMb: 10854.4,
        dateRange: 'Feb 2020 – Nov 2026',
        latestDate: 'Nov 2026',
        coverStyle: 2,
        coverPalette: const [
          Color(0xFF1951A5),
          Color(0xFF08224A),
          Color(0xFFE9F2FF),
        ],
        items: buildSampleMedia(albumId: 'universal_studios', count: 126),
      ),
      AlbumItem(
        id: 'tumblr_universe',
        title: 'Tumblr Universe',
        displayItemCount: 5849,
        displaySize: '2.4 GB',
        sizeBytesMb: 2457.6,
        dateRange: 'Jul 2018 – Dec 2026',
        latestDate: 'Dec 2026',
        coverStyle: 3,
        coverPalette: const [
          Color(0xFFF3ECE1),
          Color(0xFFB52B25),
          Color(0xFF2B211E),
        ],
        items: buildSampleMedia(albumId: 'tumblr_universe', count: 180),
        isPinned: true,
      ),
      AlbumItem(
        id: 'screenshots',
        title: 'Screenshots',
        displayItemCount: 863,
        displaySize: '611 MB',
        sizeBytesMb: 611.0,
        dateRange: 'May 2022 – Dec 2026',
        latestDate: 'Dec 2026',
        coverStyle: 4,
        coverPalette: const [
          Color(0xFF6B5343),
          Color(0xFF1E1916),
          Color(0xFFE7DFD8),
        ],
        items: buildSampleMedia(albumId: 'screenshots', count: 90),
      ),
      AlbumItem(
        id: 'random_radar',
        title: 'Random Radar',
        displayItemCount: 1741,
        displaySize: '916 MB',
        sizeBytesMb: 916.0,
        dateRange: 'Sep 2020 – Nov 2026',
        latestDate: 'Nov 2026',
        coverStyle: 5,
        coverPalette: const [
          Color(0xFF194B3E),
          Color(0xFF071B17),
          Color(0xFF6CB59A),
        ],
        items: buildSampleMedia(albumId: 'random_radar', count: 108),
      ),
      AlbumItem(
        id: 'guest',
        title: 'GUEST',
        displayItemCount: 383,
        displaySize: '1.9 GB',
        sizeBytesMb: 1945.6,
        dateRange: 'Aug 2023 – Oct 2026',
        latestDate: 'Oct 2026',
        coverStyle: 6,
        coverPalette: const [
          Color(0xFFE0B428),
          Color(0xFF33240C),
          Color(0xFFCB342E),
        ],
        items: buildSampleMedia(albumId: 'guest', count: 72),
      ),
      AlbumItem(
        id: 'family_shoots',
        title: 'FAMILY SHOOTS',
        displayItemCount: 74,
        displaySize: '424 MB',
        sizeBytesMb: 424.0,
        dateRange: 'Dec 2021 – Dec 2026',
        latestDate: 'Dec 2026',
        coverStyle: 7,
        coverPalette: const [
          Color(0xFF1A6FA8),
          Color(0xFF281915),
          Color(0xFFE8A44A),
        ],
        items: buildSampleMedia(albumId: 'family_shoots', count: 74),
      ),
      AlbumItem(
        id: 'documents',
        title: 'Documents',
        displayItemCount: 1,
        displaySize: '8.7 MB',
        sizeBytesMb: 8.7,
        dateRange: 'Dec 2026',
        latestDate: 'Dec 2026',
        coverStyle: 8,
        coverPalette: const [
          Color(0xFF303030),
          Color(0xFF0A0A0A),
          Color(0xFFC8C8C8),
        ],
        items: buildSampleMedia(albumId: 'documents', count: 1),
      ),
      AlbumItem(
        id: 'canva',
        title: 'Canva',
        displayItemCount: 386,
        displaySize: '589 MB',
        sizeBytesMb: 589.0,
        dateRange: 'Apr 2022 – Nov 2026',
        latestDate: 'Nov 2026',
        coverStyle: 9,
        coverPalette: const [
          Color(0xFF2A4A1F),
          Color(0xFF0B1708),
          Color(0xFFC8E39A),
        ],
        items: buildSampleMedia(albumId: 'canva', count: 81),
      ),
      AlbumItem(
        id: 'book_covers',
        title: 'BOOK COVERS',
        displayItemCount: 14,
        displaySize: '20.9 MB',
        sizeBytesMb: 20.9,
        dateRange: 'Jan 2024 – Aug 2026',
        latestDate: 'Aug 2026',
        coverStyle: 10,
        coverPalette: const [
          Color(0xFFA82C1B),
          Color(0xFF1E0B0C),
          Color(0xFFF37D4C),
        ],
        items: buildSampleMedia(albumId: 'book_covers', count: 14),
      ),
      // Video albums (shown under "Video albums" and "All")
      AlbumItem(
        id: 'cinema_reels',
        title: 'Cinema Reels',
        displayItemCount: 142,
        displaySize: '4.8 GB',
        sizeBytesMb: 4915.2,
        dateRange: 'Mar 2022 – Dec 2026',
        latestDate: 'Dec 2026',
        coverStyle: 0,
        coverPalette: const [
          Color(0xFF3D1D72),
          Color(0xFF120826),
          Color(0xFFD68FFF),
        ],
        items: buildSampleMedia(
          albumId: 'cinema_reels',
          count: 54,
          mostlyVideo: true,
        ),
        hasPhotos: false,
        hasVideos: true,
        isVideoAlbum: true,
      ),
      AlbumItem(
        id: 'travel_clips',
        title: 'Travel Clips',
        displayItemCount: 89,
        displaySize: '3.1 GB',
        sizeBytesMb: 3174.4,
        dateRange: 'Jun 2023 – Nov 2026',
        latestDate: 'Nov 2026',
        coverStyle: 2,
        coverPalette: const [
          Color(0xFF155C69),
          Color(0xFF071F26),
          Color(0xFF7BE2EA),
        ],
        items: buildSampleMedia(
          albumId: 'travel_clips',
          count: 45,
          mostlyVideo: true,
        ),
        hasPhotos: false,
        hasVideos: true,
        isVideoAlbum: true,
      ),
      AlbumItem(
        id: 'music_visuals',
        title: 'Music Visuals',
        displayItemCount: 36,
        displaySize: '1.2 GB',
        sizeBytesMb: 1228.8,
        dateRange: 'Oct 2024 – Dec 2026',
        latestDate: 'Dec 2026',
        coverStyle: 5,
        coverPalette: const [
          Color(0xFF7D1B54),
          Color(0xFF21071A),
          Color(0xFFFF88CA),
        ],
        items: buildSampleMedia(
          albumId: 'music_visuals',
          count: 36,
          mostlyVideo: true,
        ),
        hasPhotos: false,
        hasVideos: true,
        isVideoAlbum: true,
      ),
    ];
  }

  static List<MediaItem> initialTrashItems() {
    return buildSampleMedia(albumId: 'trash', count: 12);
  }
}
