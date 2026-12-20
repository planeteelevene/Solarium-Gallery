import 'package:material_ui/material_ui.dart';

import '../l10n/solarium_strings.dart';
import '../theme/solarium_theme.dart';
import 'solarium_logo.dart';

class SolariumFeatureEntry {
  const SolariumFeatureEntry({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;
}

const List<SolariumFeatureEntry> solariumFeatureEntries = [
  SolariumFeatureEntry(
    icon: Icons.palette_outlined,
    title: 'Expressive dark and AMOLED themes, accent colours, and custom fonts',
    description:
        'Switch between dark and pure black AMOLED surfaces, pick a custom accent colour, and apply typography using the app’s existing font or your own imported font file.',
  ),
  SolariumFeatureEntry(
    icon: Icons.grid_view_rounded,
    title: '2x-12x pinch-to-zoom mosaic grids with carousel scrubber and media badges',
    description:
        'Pinch directly on albums, Explore, or Trash to change column density from 2x up to 12x, scrub quickly through viewers with the carousel bar, and spot videos, GIFs, and favourites at a glance.',
  ),
  SolariumFeatureEntry(
    icon: Icons.photo_library_outlined,
    title: 'Albums: pin, group, reorder, multi-select hide with confirmation, and universal Delete album',
    description:
        'Pin favourites to the top, group related folders together, select multiple folders before confirming Hide, and delete any album directly from its overflow menu.',
  ),
  SolariumFeatureEntry(
    icon: Icons.drag_indicator_rounded,
    title: 'Omnidirectional album rearrangement and edge/centre grouping',
    description:
        'Drag any album left, right, up, or down with centre-locked hit testing to shift and swap grid positions smoothly across rows, or drop onto the centre of another album to group them together.',
  ),
  SolariumFeatureEntry(
    icon: Icons.folder_off_outlined,
    title: 'Excluded folders picker',
    description:
        'Tap the top-right folder icon inside Excluded Folders to scan and pick any unexcluded device directories with search and multi-select, keeping unwanted folders out of your gallery.',
  ),
  SolariumFeatureEntry(
    icon: Icons.visibility_off_outlined,
    title: 'Hidden Albums',
    description:
        'Hide folders from the main gallery with multi-select confirmation and restore them cleanly anytime from Hidden Albums.',
  ),
  SolariumFeatureEntry(
    icon: Icons.delete_sweep_outlined,
    title: 'Grouped Trash',
    description:
        'Deleted albums stay grouped together as album cards inside Trash so you can inspect their contents, restore an entire album back to its place, or permanently delete it whenever you are ready.',
  ),
  SolariumFeatureEntry(
    icon: Icons.lock_outline_rounded,
    title: 'Vault with PIN or fingerprint and morphing PIN indicators',
    description:
        'Protect private media with your choice of fingerprint (BiometricPrompt) or PIN fallback, complete with Google-style shape-morphing indicators as each digit is entered.',
  ),
  SolariumFeatureEntry(
    icon: Icons.search_rounded,
    title: 'Universal search across folders, images, GIFs, and videos',
    description:
        'Quickly filter your library by folder name or media type to jump straight to photos, GIFs, videos, or specific albums.',
  ),
  SolariumFeatureEntry(
    icon: Icons.play_circle_outline_rounded,
    title: 'Video player with Video Playback Settings',
    description:
        'Configure auto-play, starting mute state, background playback, swappable player buttons, subtitles, and subtitle fonts from a single Video Playback Settings card.',
  ),
  SolariumFeatureEntry(
    icon: Icons.slideshow_rounded,
    title: 'Slideshows with custom duration, transitions, shuffle, and loop',
    description:
        'Launch smooth photo slideshows with adjustable timing, fade or slide transitions, shuffle playback, and continuous looping.',
  ),
  SolariumFeatureEntry(
    icon: Icons.explore_outlined,
    title: 'Favourites, Explore, Highlights, and Vault tabs',
    description:
        'Jump effortlessly between your hearted items, full chronological timeline, curated highlights, albums, Trash, and private Vault.',
  ),
  SolariumFeatureEntry(
    icon: Icons.select_all_rounded,
    title: 'Drag/long-press multi-select, omnidirectional selection, and multi-renaming',
    description:
        'Long-press and drag in any direction to select batches of media quickly, then move, copy, share, delete, or batch-rename them cleanly.',
  ),
  SolariumFeatureEntry(
    icon: Icons.pie_chart_outline_rounded,
    title: 'Two-tier Storage Insights',
    description:
        'Open a compact breakdown from More options or the full Storage Insights page in Settings with adaptive MB/GB units, rounded bar caps, one-shot entry animations, solid buttons, free scrolling, and accurate folder drill-down.',
  ),
  SolariumFeatureEntry(
    icon: Icons.auto_awesome_outlined,
    title: 'Solarium Wrapped (2026)',
    description:
        'Relive your year in animated story slides featuring bubbly Material You motion, tighter spacing, raised text, and a single Collector-style summary card ready to share.',
  ),
  SolariumFeatureEntry(
    icon: Icons.swap_vert_rounded,
    title: 'Remember scroll position and reorderable navigation bar',
    description:
        'Return right where you left off in each tab and customise the bottom navigation bar order and visibility to suit how you browse.',
  ),
  SolariumFeatureEntry(
    icon: Icons.translate_rounded,
    title: 'App Language sheet matching Fonts styling',
    description:
        'Switch between built-in languages or import a custom .json language file using an adaptive-height bottom sheet that matches the Fonts inner-card design.',
  ),
  SolariumFeatureEntry(
    icon: Icons.settings_backup_restore_rounded,
    title: 'Permissions, directory discovery, Media Management, cache clearing, and backups',
    description:
        'Manage storage permissions, discover folders across your device, clear cached thumbnails safely, and export, import, restore, or auto-backup your settings and layout as JSON.',
  ),
];

Future<void> showSolariumFeaturesDialog(
  BuildContext context,
  SolariumPalette palette,
) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: palette.menuSurface,
      title: Row(
        children: [
          const SolariumLogo(size: 34),
          const SizedBox(width: 12),
          Text(
            SolariumStrings.tx('Features'),
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Text(
          solariumFeatureEntries
              .map((f) => '• ${SolariumStrings.tx(f.title)}')
              .join('\n'),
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
          child: Text(
            SolariumStrings.tx('OK'),
            style: TextStyle(color: palette.accentSoftText),
          ),
        ),
      ],
    ),
  );
}

class SolariumFeaturesScreen extends StatelessWidget {
  const SolariumFeaturesScreen({super.key, required this.palette});

  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    final bottomPad = 28 + MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
        foregroundColor: palette.textPrimary,
        title: Text(
          SolariumStrings.tx('Features'),
          style: TextStyle(
            color: palette.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: ListView.separated(
        padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPad),
        itemCount: solariumFeatureEntries.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: palette.elevated,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: palette.border.withValues(alpha: 0.7),
                  width: 0.8,
                ),
              ),
              child: Row(
                children: [
                  const SolariumLogo(size: 40),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          SolariumStrings.tx('Solarium Gallery'),
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          SolariumStrings.tx(
                            'Everything included in your gallery, explained.',
                          ),
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }

          final entry = solariumFeatureEntries[index - 1];
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: palette.elevated,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: palette.border.withValues(alpha: 0.65),
                width: 0.8,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: palette.pill,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    entry.icon,
                    color: palette.accentSoftText,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        SolariumStrings.tx(entry.title),
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        SolariumStrings.tx(entry.description),
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          height: 1.4,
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
    );
  }
}
