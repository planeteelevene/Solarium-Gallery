import 'package:material_ui/material_ui.dart';

import '../theme/solarium_theme.dart';
import 'solarium_logo.dart';

const _features = <String>[
  'Expressive dark & AMOLED themes, accent colours and custom fonts',
  'Pinch-to-zoom 2x–12x mosaic grids',
  'Albums: pin, group, hide, exclude and reorder folders',
  'Universal search across folders, images, GIFs and videos',
  'Photo & video viewer with carousel scrubber and media badges',
  'Video player with auto-play, mute, background playback, swappable buttons, subtitles and fonts',
  'Slideshow with custom duration, transitions, shuffle and loop',
  'Favourites, Explore, Highlights and Vault tabs',
  'Trash with restore and permanent delete',
  'PIN-protected Vault for private media',
  'Move, copy, rename and share with drag/long-press multi-select',
  'Omnidirectional selection',
  'Multi-renaming',
  'Storage Insights',
  'Solarium Wrapped: your yearly recap in animated story slides',
  'Hidden albums & items, excluded folders and Privacy controls',
  'Delete instantly option and Trash restore from the viewer',
  'Remember scroll position and reorderable navigation bar',
  'App language, custom font upload and typography reset',
  'Permissions & directory discovery, Media Management and cache clearing',
  'JSON settings & layout export/restore and auto-backup',
];

Future<void> showSolariumFeaturesDialog(
  BuildContext context,
  SolariumPalette palette,
) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Row(
        children: [
          const SolariumLogo(size: 34),
          const SizedBox(width: 12),
          Text(
            'Features',
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Text(
          '${_features.map((f) => '• $f').join('\n')}',
          style: TextStyle(
            color: palette.textSecondary,
            height: 1.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('OK', style: TextStyle(color: palette.accentSoftText)),
        ),
      ],
    ),
  );
}
