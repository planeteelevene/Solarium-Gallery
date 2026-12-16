import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/expressive_slider.dart';
import '../widgets/selection_bars.dart';
import '../widgets/solarium_logo.dart';
import '../widgets/slideshow_setup_sheet.dart';
import 'privacy_management_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
    this.initialSearchQuery,
  });

  final GalleryController controller;
  final String? initialSearchQuery;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final ScrollController _scrollController = ScrollController();
  late final TextEditingController _searchController;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchQuery = widget.initialSearchQuery ?? '';
    _searchController = TextEditingController(text: _searchQuery);
    _scrollController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final offset = widget.controller.settingsScrollOffset;
      if (widget.controller.settings.rememberScrollPosition &&
          offset > 0 &&
          _scrollController.hasClients) {
        _scrollController.jumpTo(offset);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    if (widget.controller.settings.rememberScrollPosition) {
      widget.controller.saveSettingsScrollOffset(_scrollController.offset);
    }
  }

  void _showSnack(String message) {
    showSolariumToast(context, message, bottom: 24);
  }

  Future<void> _setVaultPin(
    GalleryController ctrl,
    SolariumPalette palette,
  ) async {
    final pinController = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          ctrl.settings.vaultPin == null ? 'Set Vault PIN' : 'Change Vault PIN',
        ),
        content: TextField(
          controller: pinController,
          autofocus: true,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 8,
          decoration: const InputDecoration(hintText: 'Enter a PIN'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.pop(dialogContext, pinController.text);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    pinController.dispose();
    if (pin == null || pin.trim().isEmpty) return;
    ctrl.setVaultPin(pin);
    _showSnack('Vault PIN saved');
  }

  Future<void> _openVault(
    GalleryController ctrl,
    SolariumPalette palette,
  ) async {
    HapticFeedback.lightImpact();
    if (ctrl.settings.vaultProtectionEnabled &&
        ctrl.settings.vaultPin != null) {
      final pinController = TextEditingController();
      final entered = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Unlock Vault'),
          content: TextField(
            controller: pinController,
            autofocus: true,
            keyboardType: TextInputType.number,
            obscureText: true,
            decoration: const InputDecoration(hintText: 'Enter Vault PIN'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                HapticFeedback.selectionClick();
                Navigator.pop(dialogContext, pinController.text);
              },
              child: const Text('Unlock'),
            ),
          ],
        ),
      );
      pinController.dispose();
      if (entered != ctrl.settings.vaultPin) {
        _showSnack('Incorrect Vault PIN');
        return;
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => VaultScreen(controller: ctrl)),
    );
  }

  String _hexForColor(Color color) {
    return '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';
  }

  Future<void> _showAccentPicker(
    GalleryController ctrl,
    SolariumPalette palette,
  ) async {
    const swatches = [
      Color(0xFF7B61FF),
      Color(0xFF6E56CF),
      Color(0xFFEC4899),
      Color(0xFF3B82F6),
      Color(0xFF10B981),
      Color(0xFFF59E0B),
      Color(0xFFEF4444),
    ];

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.card,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _AccentPickerSheet(
        controller: ctrl,
        palette: palette,
        swatches: swatches,
      ),
    );
  }

  Future<void> _showChoiceSheet({
    required SolariumPalette palette,
    required String title,
    required List<String> options,
    required String current,
    required ValueChanged<String> onSelected,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.card,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.78,
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  title,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              for (final opt in options)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  title: Text(
                    opt,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontWeight: opt == current
                          ? FontWeight.w800
                          : FontWeight.w600,
                    ),
                  ),
                  trailing: opt == current
                      ? Icon(Icons.check_rounded, color: palette.accentSoftText)
                      : null,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onSelected(opt);
                    Navigator.pop(context);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showStorageInsights(
    GalleryController ctrl,
    SolariumPalette palette,
  ) async {
    final topAlbums = [...ctrl.allAlbums]
      ..sort((a, b) => b.sizeBytesMb.compareTo(a.sizeBytesMb));
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: palette.card,
        title: Text(
          'Storage Insights',
          style: TextStyle(
            color: palette.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${ctrl.formattedTotalMediaCount} items · ${ctrl.totalSizeLabel} used',
              style: TextStyle(
                color: palette.accentSoftText,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            ...topAlbums
                .take(4)
                .map(
                  (a) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            a.title,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          a.displaySize,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Close',
              style: TextStyle(color: palette.accentSoftText),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showSolariumWrapped(
    GalleryController ctrl,
    SolariumPalette palette,
  ) async {
    final sorted = [...ctrl.allAlbums]
      ..sort((a, b) => b.displayItemCount.compareTo(a.displayItemCount));
    final topAlbum = sorted.isNotEmpty ? sorted.first : null;
    final topLine = topAlbum != null
        ? '• Top album: ${topAlbum.title} (${topAlbum.formattedCount} items)\n'
        : '';
    final activeMonth = topAlbum != null && topAlbum.latestDate.isNotEmpty
        ? topAlbum.latestDate
        : 'Recent';

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: palette.card,
        title: Row(
          children: [
            Icon(Icons.auto_awesome_rounded, color: palette.accentSoftText),
            const SizedBox(width: 8),
            Text(
              'Solarium Wrapped',
              style: TextStyle(
                color: palette.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        content: Text(
          'Your photos & videos summary:\n\n'
          '$topLine'
          '• Most recent activity: $activeMonth\n'
          '• Total collection: ${ctrl.formattedTotalMediaCount} items across ${ctrl.allAlbums.length} albums',
          style: TextStyle(
            color: palette.textSecondary,
            height: 1.45,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Done',
              style: TextStyle(color: palette.accentSoftText),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showExportJsonDialog(
    GalleryController ctrl,
    SolariumPalette palette,
  ) async {
    final jsonText = ctrl.exportSettingsJson();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: palette.card,
        title: Text(
          'Exported Solarium JSON',
          style: TextStyle(
            color: palette.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.pill,
            borderRadius: BorderRadius.circular(14),
          ),
          child: SingleChildScrollView(
            child: Text(
              jsonText,
              style: TextStyle(
                color: palette.textSecondary,
                fontFamily: 'monospace',
                fontSize: 11.5,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Close',
              style: TextStyle(color: palette.accentSoftText),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showAboutFeaturesDialog(SolariumPalette palette) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: palette.card,
        title: Row(
          children: [
            const SolariumLogo(size: 34),
            const SizedBox(width: 12),
            Text(
              'Solarium Gallery',
              style: TextStyle(
                color: palette.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        content: Text(
          'Version 1.0.0\n\n'
          '• Expressive dark & AMOLED themes\n'
          '• Pinch-to-zoom 2x–12x mosaic grids\n'
          '• Fast slideshow & media badge overlays\n'
          '• JSON settings & layout export/restore',
          style: TextStyle(
            color: palette.textSecondary,
            height: 1.5,
            fontWeight: FontWeight.w600,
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

  bool _matchesQuery(String section, List<String> terms) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    final haystack = '$section ${terms.join(' ')}'.toLowerCase();
    final words = q.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
    return words.every(haystack.contains);
  }

  List<Widget> _withDividers(SolariumPalette palette, List<Widget> rows) {
    if (rows.isEmpty) return const [];
    final out = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) out.add(_CardDivider(palette: palette));
      out.add(rows[i]);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final settings = ctrl.settings;
        final palette = SolariumPalette.fromSettings(
          settings,
          MediaQuery.platformBrightnessOf(context),
        );

        final appearanceRows = <Widget>[
          if (_matchesQuery('Appearance & Grid', [
            'App Theme',
            'System',
            'Light',
            'Dark',
            'theme',
          ]))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _SettingsIconBox(
                        icon: Icons.palette_outlined,
                        palette: palette,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'App Theme',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SolariumSegmentedControl<AppThemeOption>(
                    options: const [
                      SolariumSegmentedOption(
                        value: AppThemeOption.system,
                        label: 'System',
                      ),
                      SolariumSegmentedOption(
                        value: AppThemeOption.light,
                        label: 'Light',
                      ),
                      SolariumSegmentedOption(
                        value: AppThemeOption.dark,
                        label: 'Dark',
                      ),
                    ],
                    selected: settings.themeOption,
                    palette: palette,
                    onSelected: ctrl.setThemeOption,
                  ),
                ],
              ),
            ),
          if (_matchesQuery('Appearance & Grid', [
            'Colour Theme & Accent',
            'accent',
            'color',
            'colour',
          ]))
            _ChevronSettingsRow(
              palette: palette,
              icon: Icons.palette_outlined,
              title: 'Colour Theme & Accent',
              subtitle: _hexForColor(settings.accentColor),
              onTap: () => _showAccentPicker(ctrl, palette),
            ),
          if (_matchesQuery('Appearance & Grid', [
            'AMOLED Pitch Black',
            'Use true #000000 backgrounds',
          ]))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.contrast_rounded,
              title: 'AMOLED Pitch Black',
              subtitle: 'Use true #000000 backgrounds in dark mode',
              value: settings.amoledPitchBlack,
              onChanged: ctrl.setAmoledPitchBlack,
            ),
          if (_matchesQuery('Appearance & Grid', [
            'Material You Dynamic Styling',
            'dynamic tonal palette',
          ]))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.auto_awesome_outlined,
              title: 'Material You Dynamic Styling',
              subtitle: settings.materialYouDynamic
                  ? 'Active · Dynamic tonal palette'
                  : 'Inactive · Classic dark theme design',
              value: settings.materialYouDynamic,
              onChanged: ctrl.setMaterialYouDynamic,
            ),
          if (_matchesQuery('Appearance & Grid', [
            'Font Style',
            settings.appFont,
          ]))
            _ChevronSettingsRow(
              palette: palette,
              icon: Icons.font_download_outlined,
              title: 'Font Style',
              subtitle: settings.appFont,
              onTap: () => _showChoiceSheet(
                palette: palette,
                title: 'Font Style',
                options: <String>[
                  'System Default',
                  ...ctrl.importedFonts.map(
                    (font) => 'Custom: ${font['name']}',
                  ),
                ],
                current: settings.appFont,
                onSelected: ctrl.setAppFont,
              ),
            ),
          if (_matchesQuery('Appearance & Grid', [
            'Upload custom font',
            'TTF',
            'OTF',
            settings.customFontName ?? '',
          ]))
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.file_upload_outlined,
              title: 'Upload custom font',
              subtitle: settings.customFontName == null
                  ? 'Choose a .ttf or .otf file for the whole app'
                  : 'Active: ${settings.customFontName}',
              buttonLabel: 'Choose file',
              onPressed: () async {
                final loaded = await ctrl.pickAndApplyCustomFont();
                if (mounted) {
                  _showSnack(
                    loaded
                        ? 'Custom font applied across the app'
                        : 'No valid font was selected',
                  );
                }
              },
            ),
          if (settings.customFontName != null)
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.refresh_rounded,
              title: 'Reset typography',
              subtitle: 'Return every screen to the system font',
              buttonLabel: 'Reset',
              onPressed: ctrl.resetToSystemFont,
            ),
          if (_matchesQuery('Appearance & Grid', [
            'Remember Scroll Position',
            'scroll',
            'position',
          ]))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.bookmark_outline_rounded,
              title: 'Remember Scroll Position',
              subtitle: settings.rememberScrollPosition
                  ? 'Restore album, tab, and viewer positions'
                  : 'Positions are not persisted',
              value: settings.rememberScrollPosition,
              onChanged: ctrl.setRememberScrollPosition,
            ),
          if (_matchesQuery('Appearance & Grid', [
            'Grid Columns',
            'pinch-to-zoom',
            'mosaic',
            'columns',
          ]))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      _SettingsIconBox(
                        icon: Icons.grid_view_rounded,
                        palette: palette,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Grid Columns',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${settings.gridColumns} columns · synced with pinch-to-zoom',
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _StepperCircleButton(
                        icon: Icons.remove_rounded,
                        palette: palette,
                        onTap: () =>
                            ctrl.setGridColumns(settings.gridColumns - 1),
                      ),
                      SizedBox(
                        width: 28,
                        child: Text(
                          '${settings.gridColumns}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      _StepperCircleButton(
                        icon: Icons.add_rounded,
                        palette: palette,
                        onTap: () =>
                            ctrl.setGridColumns(settings.gridColumns + 1),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ExpressiveColumnsSlider(
                    value: settings.gridColumns,
                    min: 2,
                    max: 12,
                    palette: palette,
                    onChanged: ctrl.setGridColumns,
                  ),
                ],
              ),
            ),
          if (_matchesQuery('Appearance & Grid', [
            'Show Media Badges',
            'GIF badges',
            'video duration',
          ]))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.label_outline_rounded,
              title: 'Show Media Badges',
              subtitle:
                  'Display video duration and GIF badges on grid thumbnails',
              value: settings.showMediaBadges,
              onChanged: ctrl.setShowMediaBadges,
            ),
        ];

        final languageRows = <Widget>[
          if (_matchesQuery('Language', ['App Language', settings.appLanguage]))
            _ChevronSettingsRow(
              palette: palette,
              icon: Icons.language_rounded,
              title: 'App Language',
              subtitle: settings.appLanguage,
              onTap: () => _showChoiceSheet(
                palette: palette,
                title: 'App Language',
                options: const [
                  'English (UK)',
                  'English (US)',
                  'French',
                  'Spanish',
                  'Japanese',
                ],
                current: settings.appLanguage,
                onSelected: ctrl.setAppLanguage,
              ),
            ),
        ];

        final viewerRows = <Widget>[
          if (_matchesQuery('Viewer & Playback', [
            'Auto-Play Videos',
            'playback',
            'videos',
          ]))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.play_circle_outline_rounded,
              title: 'Auto-Play Videos',
              subtitle: 'Start playback automatically when opening videos',
              value: settings.autoPlayVideos,
              onChanged: ctrl.setAutoPlayVideos,
            ),
          if (_matchesQuery('Viewer & Playback', [
            'Samsung-style Carousel',
            'scrubber',
            'carousel strip',
          ]))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.view_carousel_outlined,
              title: 'Samsung-style Carousel',
              subtitle: 'Continuous bottom scrubber when swiping media',
              value: settings.carouselEnabled,
              onChanged: ctrl.setCarouselEnabled,
            ),
          if (_matchesQuery('Viewer & Playback', [
            'Omnidirectional selection',
            'drag selection',
            'swipe selection',
          ]))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.open_with_rounded,
              title: 'Omnidirectional selection',
              subtitle: settings.omnidirectionalSelection
                  ? 'Drag-selection follows movement in every direction'
                  : 'Off · long-press selects only the touched item',
              value: settings.omnidirectionalSelection,
              onChanged: ctrl.setOmnidirectionalSelection,
            ),
          if (_matchesQuery('Viewer & Playback', [
            'Gesture Zone Width',
            'brightness zone',
            'volume zone',
            'edge gesture',
          ]))
            _GestureZoneWidthSettingsRow(
              palette: palette,
              value: settings.gestureZoneWidth,
              onChanged: ctrl.setGestureZoneWidth,
            ),
          if (_matchesQuery('Viewer & Playback', [
            'Gesture Zone Height',
            'vertical depth',
            'brightness height',
            'volume height',
          ]))
            _GestureZoneHeightSettingsRow(
              palette: palette,
              value: settings.gestureZoneHeight,
              onChanged: ctrl.setGestureZoneHeight,
            ),
          if (_matchesQuery('Viewer & Playback', [
            'Start Videos Muted',
            'sound',
            'mute',
          ]))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.volume_off_outlined,
              title: 'Start Videos Muted',
              subtitle: settings.startVideosMuted
                  ? 'Videos start muted by default'
                  : 'Videos open with sound on',
              value: settings.startVideosMuted,
              onChanged: ctrl.setStartVideosMuted,
            ),
        ];

        final slideshowRows = <Widget>[
          if (_matchesQuery('Slideshow', [
            'Default Slide Duration',
            '${settings.slideshowIntervalSeconds}s',
            'interval',
          ]))
            _ChevronSettingsRow(
              palette: palette,
              icon: Icons.timer_outlined,
              title: 'Default Slide Duration',
              subtitle: '${settings.slideshowIntervalSeconds}s per slide',
              onTap: () => showSlideshowSetupSheet(
                context: context,
                controller: ctrl,
                palette: palette,
              ),
            ),
          if (_matchesQuery('Slideshow', [
            'Transition Style',
            settings.slideshowTransition.name,
            'Fade',
            'Slide',
            'Zoom',
            'None',
          ]))
            _ChevronSettingsRow(
              palette: palette,
              icon: Icons.compare_arrows_rounded,
              title: 'Transition Style',
              subtitle: settings.slideshowTransition == SlideshowTransition.none
                  ? 'None (Cut)'
                  : settings.slideshowTransition.name,
              onTap: () => showSlideshowSetupSheet(
                context: context,
                controller: ctrl,
                palette: palette,
              ),
            ),
          if (_matchesQuery('Slideshow', [
            'Shuffle by Default',
            'random',
            'shuffle',
          ]))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.shuffle_rounded,
              title: 'Shuffle by Default',
              subtitle: 'Randomize slideshow order when started',
              value: settings.slideshowShuffle,
              onChanged: ctrl.setSlideshowShuffle,
            ),
          if (_matchesQuery('Slideshow', ['Loop Slideshow', 'repeat', 'loop']))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.repeat_rounded,
              title: 'Loop Slideshow',
              subtitle: 'Continue from the first item after the last',
              value: settings.slideshowLoop,
              onChanged: ctrl.setSlideshowLoop,
            ),
        ];

        final vaultRows = <Widget>[
          if (_matchesQuery('Vault & Privacy', [
            'Vault protection',
            'PIN protection',
            'biometric',
          ]))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.shield_rounded,
              title: 'Vault protection',
              subtitle: settings.vaultProtectionEnabled
                  ? 'PIN protection is enabled for vaulted media'
                  : 'Require PIN protection before opening Vault',
              value: settings.vaultProtectionEnabled,
              onChanged: ctrl.setVaultProtection,
            ),
          if (_matchesQuery('Vault & Privacy', [
            'Set Vault PIN',
            'Change Vault PIN',
          ]))
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.password_rounded,
              title: settings.vaultPin == null
                  ? 'Set Vault PIN'
                  : 'Change Vault PIN',
              subtitle: settings.vaultPin == null
                  ? 'Add a PIN for protected Vault access'
                  : 'Update the PIN used to unlock Vault',
              buttonLabel: settings.vaultPin == null ? 'Set' : 'Change',
              onPressed: () => _setVaultPin(ctrl, palette),
            ),
          if (_matchesQuery('Vault & Privacy', [
            'Vault',
            'vaulted',
            'restore',
            'unvault',
          ]))
            _ChevronSettingsRow(
              palette: palette,
              icon: Icons.lock_rounded,
              title: 'Vault',
              subtitle: ctrl.vaultItems.isEmpty
                  ? 'Empty'
                  : '${ctrl.vaultItems.length} item${ctrl.vaultItems.length == 1 ? '' : 's'} vaulted',
              onTap: () => _openVault(ctrl, palette),
            ),
          if (_matchesQuery('Vault & Privacy', [
            'Hidden Albums',
            'unhide',
            'restore hidden',
          ]))
            _ChevronSettingsRow(
              palette: palette,
              icon: Icons.visibility_off_rounded,
              title: 'Hidden Albums',
              subtitle: ctrl.hiddenAlbums.isEmpty
                  ? 'No hidden albums'
                  : '${ctrl.hiddenAlbums.length} album${ctrl.hiddenAlbums.length == 1 ? '' : 's'} hidden',
              onTap: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => HiddenAlbumsScreen(controller: ctrl),
                  ),
                );
              },
            ),
          if (_matchesQuery('Vault & Privacy', [
            'Excluded Folders',
            'excluded',
            'include folder',
          ]))
            _ChevronSettingsRow(
              palette: palette,
              icon: Icons.folder_off_rounded,
              title: 'Excluded Folders',
              subtitle: ctrl.excludedDirectories.isEmpty
                  ? 'No excluded folders'
                  : '${ctrl.excludedDirectories.length} folder${ctrl.excludedDirectories.length == 1 ? '' : 's'} excluded',
              onTap: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ExcludedFoldersScreen(controller: ctrl),
                  ),
                );
              },
            ),
        ];

        final navigationOrderMatches = _matchesQuery('Navigation Bar Order', [
          'reorder',
          'drag',
          'bottom navigation',
        ]);

        final permissionsAndDirRows = <Widget>[
          if (_matchesQuery('Permissions & Directories', [
            'Media Access',
            'photos',
            'videos',
            'permission',
          ]))
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.photo_library_outlined,
              title: 'Media Library Access',
              subtitle: ctrl.permissions.hasMediaAccess
                  ? (ctrl.isLimitedAccess
                        ? 'Limited access granted'
                        : 'Full media library access granted')
                  : 'Permission required to read device albums',
              buttonLabel: ctrl.permissions.hasMediaAccess ? 'Manage' : 'Grant',
              onPressed: () async {
                if (ctrl.permissions.hasMediaAccess) {
                  await ctrl.openPermissionSettings();
                } else {
                  await ctrl.loadDeviceMedia(forcePermissionPrompt: true);
                }
              },
            ),
          if (_matchesQuery('Permissions & Directories', [
            'Full Storage Access',
            'All files access',
            'delete files',
            'directories',
          ]))
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.sd_storage_outlined,
              title: 'Full Storage Access',
              subtitle: ctrl.permissions.fullStorageAccess
                  ? 'Granted · Clean file & directory deletion enabled'
                  : 'Allow all files access for direct folder & file cleanup',
              buttonLabel: ctrl.permissions.fullStorageAccess
                  ? 'Granted'
                  : 'Allow',
              onPressed: () async {
                await ctrl.openAllFilesAccessSettings();
              },
            ),
          if (_matchesQuery('Permissions & Directories', [
            'Show Hidden Items',
            'hidden',
            'private',
          ]))
            _SwitchSettingsRow(
              palette: palette,
              icon: Icons.visibility_off_outlined,
              title: 'Show Hidden Items',
              subtitle: settings.showHiddenItems
                  ? 'Hidden media is visible in album folders'
                  : 'Hidden media stays out of normal album views',
              value: settings.showHiddenItems,
              onChanged: ctrl.setShowHiddenItems,
            ),
          if (_matchesQuery('Permissions & Directories', [
            'Notification Permission',
            'notifications',
            'alerts',
          ]))
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.notifications_none_rounded,
              title: 'Notification Permission',
              subtitle: ctrl.permissions.notificationsGranted
                  ? 'Granted · Backup & cleanup notifications active'
                  : 'Allow notifications for background backup & trash alerts',
              buttonLabel: ctrl.permissions.notificationsGranted
                  ? 'Granted'
                  : 'Allow',
              onPressed: () async {
                final ok = await ctrl.requestNotificationPermission();
                if (mounted) {
                  _showSnack(
                    ok
                        ? 'Notifications enabled'
                        : 'Notification permission not granted',
                  );
                }
              },
            ),
          if (_matchesQuery('Permissions & Directories', [
            'Discover Device Directories',
            'directory discovery',
            'scan folders',
            'full-device',
          ]))
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.folder_open_rounded,
              title: 'Discover Device Directories',
              subtitle: ctrl.isDiscoveringDirectories
                  ? 'Scanning device storage...'
                  : (ctrl.discoveredDirectories.isEmpty
                        ? 'Scan storage for all media folders & directories'
                        : '${ctrl.discoveredDirectories.length} directories discovered'),
              buttonLabel: ctrl.isDiscoveringDirectories
                  ? 'Scanning...'
                  : 'Scan',
              onPressed: () {
                if (!ctrl.isDiscoveringDirectories) {
                  ctrl.discoverDeviceDirectories();
                }
              },
            ),
          ...ctrl.discoveredDirectories
              .where(
                (d) => _matchesQuery('Permissions & Directories', [
                  d.name,
                  d.path,
                  'directory',
                  'directory discovery',
                  'discover',
                  'folder',
                ]),
              )
              .map(
                (dir) => Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      _SettingsIconBox(
                        icon: Icons.folder_outlined,
                        palette: palette,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              dir.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${dir.mediaCount} files · ${dir.path}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Delete directory',
                        onPressed: () async {
                          final confirmed = await showSolariumDeleteConfirmation(
                            context: context,
                            palette: palette,
                            title: 'Delete directory?',
                            message:
                                'Delete "${dir.name}" and its contents from storage? This cannot be undone.',
                          );
                          if (!confirmed) return;
                          final ok = await ctrl.deleteDirectoryPath(dir.path);
                          if (mounted) {
                            _showSnack(
                              ok ? 'Deleted ${dir.name}' : 'Full storage access needed to delete directory',
                            );
                          }
                        },
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: Color(0xFFFF8A80),
                          size: 19,
                        ),
                      ),
                      Switch(
                        value: !dir.isExcluded,
                        onChanged: (_) =>
                            ctrl.toggleDirectoryExcluded(dir.path),
                        activeThumbColor: Colors.white,
                        activeTrackColor: palette.sliderActive,
                        inactiveThumbColor: palette.textSecondary,
                        inactiveTrackColor: palette.elevated,
                      ),
                    ],
                  ),
                ),
              ),
        ];

        final storageRows = <Widget>[
          if (_matchesQuery('Storage & Trash', [
            'Storage Insights',
            'storage used',
            'insights',
          ]))
            _ChevronSettingsRow(
              palette: palette,
              icon: Icons.pie_chart_outline_rounded,
              title: 'Storage Insights',
              subtitle:
                  '${ctrl.formattedTotalMediaCount} · ${ctrl.totalSizeLabel} used',
              onTap: () => _showStorageInsights(ctrl, palette),
            ),
          if (_matchesQuery('Storage & Trash', [
            'Solarium Wrapped',
            'year in photos & videos',
          ]))
            _ChevronSettingsRow(
              palette: palette,
              icon: Icons.auto_awesome_outlined,
              title: 'Solarium Wrapped',
              subtitle: 'Your year in photos & videos',
              onTap: () => _showSolariumWrapped(ctrl, palette),
            ),
          if (_matchesQuery('Storage & Trash', [
            'Auto-Delete Trash After',
            'trash',
            '7d',
            '15d',
            '30d',
          ]))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _SettingsIconBox(
                        icon: Icons.delete_outline_rounded,
                        palette: palette,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'Auto-Delete Trash After',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SolariumSegmentedControl<TrashAutoDeleteOption>(
                    options: const [
                      SolariumSegmentedOption(
                        value: TrashAutoDeleteOption.days7,
                        label: '7d',
                      ),
                      SolariumSegmentedOption(
                        value: TrashAutoDeleteOption.days15,
                        label: '15d',
                      ),
                      SolariumSegmentedOption(
                        value: TrashAutoDeleteOption.days30,
                        label: '30d',
                      ),
                      SolariumSegmentedOption(
                        value: TrashAutoDeleteOption.off,
                        label: 'Off',
                      ),
                    ],
                    selected: settings.trashAutoDelete,
                    palette: palette,
                    onSelected: ctrl.setTrashAutoDelete,
                  ),
                ],
              ),
            ),
          if (_matchesQuery('Storage & Trash', [
            'Clear App Cache',
            'temp storage',
            'thumbnails',
            'clear',
          ]))
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.cleaning_services_outlined,
              title: 'Clear App Cache',
              subtitle: settings.cacheSizeMb > 0
                  ? 'Free up temp storage and reload thumbnails'
                  : 'Cache cleared · 0 MB temp files',
              buttonLabel: 'Clear',
              onPressed: () async {
                await ctrl.clearCache();
                if (mounted) {
                  _showSnack('App cache cleared');
                }
              },
            ),
        ];

        final backupRows = <Widget>[
          if (_matchesQuery('Backup & Restore', [
            'Auto-copy to a folder',
            'backup folder',
          ]))
            _ChevronSettingsRow(
              palette: palette,
              icon: Icons.folder_outlined,
              title: 'Auto-copy to a folder',
              subtitle: settings.autoCopyEnabled
                  ? (settings.autoCopyFolder ?? '/Storage/SolariumBackup')
                  : 'Off',
              onTap: () {
                ctrl.enableAutoCopy('/Storage/SolariumBackup');
                _showSnack('Auto-copy set to /Storage/SolariumBackup');
              },
            ),
          if (_matchesQuery('Backup & Restore', [
            'Save a copy now',
            'backup file',
          ]))
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.cloud_upload_outlined,
              title: 'Save a copy now',
              subtitle:
                  'Overwrites that exact single backup file in the folder',
              buttonLabel: 'Save',
              onPressed: () => _showSnack('Backup copy saved successfully'),
            ),
          if (_matchesQuery('Backup & Restore', [
            'Turn off auto-copy',
            'disable backup',
          ]))
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.cloud_off_outlined,
              title: 'Turn off auto-copy',
              subtitle: 'The file in the folder will stay',
              buttonLabel: 'Turn off',
              onPressed: () {
                ctrl.disableAutoCopy();
                _showSnack('Auto-copy turned off');
              },
            ),
          if (_matchesQuery('Backup & Restore', [
            'Export settings & layout',
            'JSON',
            'export',
          ]))
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.cloud_upload_outlined,
              title: 'Export settings & layout',
              subtitle: 'Save theme, fonts, album groups, order, pins & favourites to JSON',
              buttonLabel: 'Export',
              onPressed: () => _showExportJsonDialog(ctrl, palette),
            ),
          if (_matchesQuery('Backup & Restore', [
            'Restore from a copy',
            'restore',
            'json',
          ]))
            _ActionPillSettingsRow(
              palette: palette,
              icon: Icons.cloud_download_outlined,
              title: 'Restore from a copy',
              subtitle: 'Restore settings & layout from a previously exported Solarium .json file',
              buttonLabel: 'Restore',
              onPressed: () {
                ctrl.restoreDefaultLayout();
                _showSnack('Settings & layout restored');
              },
            ),
        ];

        final aboutRows = <Widget>[
          if (_matchesQuery('About', [
            'Solarium Gallery',
            'Version 1.0.0',
            'features',
          ]))
            InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => _showAboutFeaturesDialog(palette),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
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
                            'Solarium Gallery',
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Version 1.0.0 · Tap to view features',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: palette.textSecondary,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
        ];

        final hasAnyMatches =
            appearanceRows.isNotEmpty ||
            languageRows.isNotEmpty ||
            viewerRows.isNotEmpty ||
            slideshowRows.isNotEmpty ||
            vaultRows.isNotEmpty ||
            navigationOrderMatches ||
            permissionsAndDirRows.isNotEmpty ||
            storageRows.isNotEmpty ||
            backupRows.isNotEmpty ||
            aboutRows.isNotEmpty;

        return Scaffold(
          backgroundColor: palette.background,
          body: SafeArea(
            bottom: false,
            child: Stack(
              children: [
                ListView(
                  controller: _scrollController,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    16,
                    16,
                    MediaQuery.paddingOf(context).bottom + 28,
                  ),
                  children: [
                    const SizedBox(height: 48),
                    Center(
                      child: Column(
                        children: [
                          Container(
                            width: 92,
                            height: 92,
                            decoration: BoxDecoration(
                              color: palette.elevated,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: palette.border.withValues(alpha: 0.8),
                              ),
                            ),
                            child: Icon(
                              Icons.settings_rounded,
                              size: 50,
                              color: palette.accentSoftText,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Settings',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              letterSpacing:
                                  SolariumTheme.letterSpacingAdjustment(
                                    settings.appFont,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                    const SizedBox(height: 26),
                    Container(
                      height: 44,
                      margin: const EdgeInsets.only(bottom: 20),
                      decoration: BoxDecoration(
                        color: palette.pill,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: palette.border),
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Search all settings...',
                          hintStyle: TextStyle(color: palette.textSecondary),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: palette.textSecondary,
                            size: 20,
                          ),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: Icon(
                                    Icons.clear_rounded,
                                    color: palette.textSecondary,
                                    size: 18,
                                  ),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    if (!hasAnyMatches)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: Text(
                            'No settings match "$_searchQuery"',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    if (appearanceRows.isNotEmpty) ...[
                      _SectionLabel(
                        title: 'Appearance & Typography',
                        palette: palette,
                      ),
                      _SettingsGroupCard(
                        palette: palette,
                        children: _withDividers(palette, appearanceRows),
                      ),
                      const SizedBox(height: 22),
                    ],
                    if (languageRows.isNotEmpty || navigationOrderMatches) ...[
                      _SectionLabel(
                        title: 'Navigation & Gestures',
                        palette: palette,
                      ),
                      if (languageRows.isNotEmpty)
                        _SettingsGroupCard(
                          palette: palette,
                          children: _withDividers(palette, languageRows),
                        ),
                      if (navigationOrderMatches) ...[
                        const SizedBox(height: 12),
                        _NavigationOrderCard(
                          palette: palette,
                          controller: ctrl,
                        ),
                      ],
                      const SizedBox(height: 22),
                    ],
                    if (viewerRows.isNotEmpty) ...[
                      _SectionLabel(
                        title: 'Viewer & Playback',
                        palette: palette,
                      ),
                      _SettingsGroupCard(
                        palette: palette,
                        children: _withDividers(palette, viewerRows),
                      ),
                      const SizedBox(height: 22),
                    ],
                    if (slideshowRows.isNotEmpty) ...[
                      _SectionLabel(title: 'Slideshow', palette: palette),
                      _SettingsGroupCard(
                        palette: palette,
                        children: _withDividers(palette, slideshowRows),
                      ),
                      const SizedBox(height: 22),
                    ],
                    if (vaultRows.isNotEmpty) ...[
                      _SectionLabel(title: 'Vault & Privacy', palette: palette),
                      _SettingsGroupCard(
                        palette: palette,
                        children: _withDividers(palette, vaultRows),
                      ),
                      const SizedBox(height: 22),
                    ],
                    if (permissionsAndDirRows.isNotEmpty) ...[
                      _SectionLabel(title: 'Media & Storage', palette: palette),
                      _SettingsGroupCard(
                        palette: palette,
                        children: _withDividers(palette, permissionsAndDirRows),
                      ),
                      const SizedBox(height: 22),
                    ],
                    if (storageRows.isNotEmpty) ...[
                      _SectionLabel(
                        title: 'Privacy & Hidden Folders',
                        palette: palette,
                      ),
                      _SettingsGroupCard(
                        palette: palette,
                        children: _withDividers(palette, storageRows),
                      ),
                      const SizedBox(height: 22),
                    ],
                    if (backupRows.isNotEmpty) ...[
                      _SectionLabel(
                        title: 'Backup & Restore',
                        palette: palette,
                      ),
                      _SettingsGroupCard(
                        palette: palette,
                        children: _withDividers(palette, backupRows),
                      ),
                      const SizedBox(height: 22),
                    ],
                    if (aboutRows.isNotEmpty) ...[
                      _SectionLabel(title: 'About', palette: palette),
                      _SettingsGroupCard(
                        palette: palette,
                        children: _withDividers(palette, aboutRows),
                      ),
                    ],
                  ],
                ),
                Positioned(
                  top: 4,
                  left: 8,
                  child: IconButton(
                    tooltip: 'Back',
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: palette.textPrimary,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AccentPickerSheet extends StatefulWidget {
  const _AccentPickerSheet({
    required this.controller,
    required this.palette,
    required this.swatches,
  });

  final GalleryController controller;
  final SolariumPalette palette;
  final List<Color> swatches;

  @override
  State<_AccentPickerSheet> createState() => _AccentPickerSheetState();
}

class _AccentPickerSheetState extends State<_AccentPickerSheet> {
  late HSVColor _hsv;
  late final TextEditingController _hexController;
  final GlobalKey _spectrumKey = GlobalKey();
  bool _showSpectrum = false;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.controller.settings.accentColor);
    _hexController = TextEditingController(text: _hexForColor(_hsv.toColor()));
  }

  String _hexForColor(Color color) {
    return '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  void _setHsv(HSVColor next, {bool haptic = true}) {
    setState(() {
      _hsv = next;
      _hexController.text = _hexForColor(next.toColor());
      _hexController.selection = TextSelection.collapsed(
        offset: _hexController.text.length,
      );
    });
    if (haptic) HapticFeedback.selectionClick();
  }

  void _applyHex(String value) {
    final normalized = value.trim().replaceFirst('#', '');
    if (normalized.length != 6) return;
    final parsed = int.tryParse(normalized, radix: 16);
    if (parsed == null) return;
    _setHsv(HSVColor.fromColor(Color(0xFF000000 | parsed)), haptic: false);
  }

  void _apply() {
    HapticFeedback.lightImpact();
    widget.controller.setAccentColor(_hsv.toColor());
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Colour Theme & Accent',
                style: TextStyle(
                  color: widget.palette.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: widget.swatches.map((swatch) {
                  final selected = color.toARGB32() == swatch.toARGB32();
                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      widget.controller.setAccentColor(swatch);
                      Navigator.of(context).pop();
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: swatch,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? Colors.white : Colors.transparent,
                          width: 3,
                        ),
                      ),
                      child: selected
                          ? const Icon(Icons.check_rounded, color: Colors.white)
                          : null,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () => setState(() => _showSpectrum = !_showSpectrum),
                icon: const Icon(Icons.gradient_rounded),
                label: Text(
                  _showSpectrum ? 'Hide custom spectrum' : 'Custom spectrum',
                ),
              ),
              if (_showSpectrum) ...[
                const SizedBox(height: 14),
                GestureDetector(
                  onPanDown: (details) =>
                      _updateSpectrum(details.localPosition),
                  onPanUpdate: (details) =>
                      _updateSpectrum(details.localPosition),
                  child: SizedBox(
                    key: _spectrumKey,
                    height: 190,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _SaturationValuePainter(hue: _hsv.hue),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Hue',
                  style: TextStyle(
                    color: widget.palette.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Slider(
                  value: _hsv.hue.clamp(0, 360),
                  min: 0,
                  max: 360,
                  activeColor: color,
                  onChanged: (value) => _setHsv(_hsv.withHue(value)),
                ),
                Text(
                  'Brightness',
                  style: TextStyle(
                    color: widget.palette.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Slider(
                  value: _hsv.value,
                  min: 0,
                  max: 1,
                  activeColor: color,
                  onChanged: (value) => _setHsv(_hsv.withValue(value)),
                ),
                TextField(
                  controller: _hexController,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: _applyHex,
                  decoration: const InputDecoration(
                    labelText: '#RRGGBB',
                    prefixIcon: Icon(Icons.tag_rounded),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0B0B0D),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: color),
                  ),
                  child: Text(
                    'Preview accent  ${_hexForColor(color)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: color, fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _apply,
                    child: const Text('Apply custom colour'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _updateSpectrum(Offset position) {
    final box = _spectrumKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || box.size.width <= 0 || box.size.height <= 0) return;
    final saturation = (position.dx / box.size.width).clamp(0.0, 1.0);
    final value = (1 - position.dy / box.size.height).clamp(0.0, 1.0);
    _setHsv(_hsv.withSaturation(saturation).withValue(value));
  }
}

class _SaturationValuePainter extends CustomPainter {
  const _SaturationValuePainter({required this.hue});

  final double hue;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final hueColor = HSVColor.fromAHSV(1, hue, 1, 1).toColor();
    canvas.drawRect(rect, Paint()..color = hueColor);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Colors.white, Colors.transparent],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _SaturationValuePainter oldDelegate) =>
      oldDelegate.hue != hue;
}

class _NavigationOrderCard extends StatelessWidget {
  const _NavigationOrderCard({required this.palette, required this.controller});

  final SolariumPalette palette;
  final GalleryController controller;

  String _label(MainNavTab tab) => switch (tab) {
    MainNavTab.trash => 'Trash',
    MainNavTab.highlights => 'Highlights',
    MainNavTab.explore => 'Explore',
    MainNavTab.albums => 'Albums',
    MainNavTab.favourites => 'Favourites',
    MainNavTab.vault => 'Vault',
  };

  IconData _icon(MainNavTab tab) => switch (tab) {
    MainNavTab.trash => Icons.delete_outline_rounded,
    MainNavTab.highlights => Icons.auto_awesome_rounded,
    MainNavTab.explore => Icons.public_rounded,
    MainNavTab.albums => Icons.folder_copy_outlined,
    MainNavTab.favourites => Icons.favorite_rounded,
    MainNavTab.vault => Icons.lock_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final order = controller.settings.navigationOrder;
    return _SettingsGroupCard(
      palette: palette,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Text(
            'Drag destinations to reorder the bottom navigation bar',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: order.length,
          buildDefaultDragHandles: true,
          onReorder: (oldIndex, newIndex) {
            HapticFeedback.mediumImpact();
            if (newIndex > oldIndex) newIndex -= 1;
            final next = [...order]..removeAt(oldIndex);
            next.insert(newIndex, order[oldIndex]);
            HapticFeedback.lightImpact();
            controller.setNavigationOrder(next);
          },
          itemBuilder: (context, index) {
            final tab = order[index];
            return ListTile(
              key: ValueKey(tab),
              leading: Icon(_icon(tab), color: palette.textSecondary),
              title: Text(
                _label(tab),
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              trailing: Icon(
                Icons.drag_handle_rounded,
                color: palette.textSecondary,
              ),
            );
          },
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title, required this.palette});

  final String title;
  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10),
      child: Text(
        title,
        style: TextStyle(
          color: palette.accentSoftText,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SettingsGroupCard extends StatelessWidget {
  const _SettingsGroupCard({required this.palette, required this.children});

  final SolariumPalette palette;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: palette.divider.withValues(alpha: 0.7),
          width: 0.6,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _CardDivider extends StatelessWidget {
  const _CardDivider({required this.palette});

  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Divider(height: 1, thickness: 0.8, color: palette.divider),
    );
  }
}

class _SettingsIconBox extends StatelessWidget {
  const _SettingsIconBox({required this.icon, required this.palette});

  final IconData icon;
  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: palette.accentIconBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: palette.accentSoftText, size: 20),
    );
  }
}

class _ChevronSettingsRow extends StatelessWidget {
  const _ChevronSettingsRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            _SettingsIconBox(icon: icon, palette: palette),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: palette.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

class _GestureZoneWidthSettingsRow extends StatelessWidget {
  const _GestureZoneWidthSettingsRow({
    required this.palette,
    required this.value,
    required this.onChanged,
  });

  final SolariumPalette palette;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final percent = (value * 100).round();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _SettingsIconBox(
                icon: Icons.swap_horiz_rounded,
                palette: palette,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gesture Zone Width',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '$percent% left brightness · $percent% right volume',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Slider(
            value: value,
            min: 0.10,
            max: 0.40,
            divisions: 12,
            activeColor: palette.accent,
            onChanged: (next) {
              HapticFeedback.selectionClick();
              onChanged(next);
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Narrow edge',
                style: TextStyle(color: palette.textSecondary, fontSize: 10),
              ),
              Container(
                height: 24,
                width: 120,
                decoration: BoxDecoration(
                  color: palette.elevated,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Flexible(
                      flex: (value * 100).round(),
                      child: ColoredBox(color: palette.accent),
                    ),
                    const Spacer(),
                    Flexible(
                      flex: (value * 100).round(),
                      child: ColoredBox(color: palette.accent),
                    ),
                  ],
                ),
              ),
              Text(
                'Wide edge',
                style: TextStyle(color: palette.textSecondary, fontSize: 10),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GestureZoneHeightSettingsRow extends StatelessWidget {
  const _GestureZoneHeightSettingsRow({
    required this.palette,
    required this.value,
    required this.onChanged,
  });

  final SolariumPalette palette;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final percent = (value * 100).round();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _SettingsIconBox(icon: Icons.height_rounded, palette: palette),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Gesture Zone Height',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '$percent% active height',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Slider(
            value: value,
            min: 0.20,
            max: 0.90,
            divisions: 14,
            activeColor: palette.accent,
            onChanged: (next) {
              HapticFeedback.selectionClick();
              onChanged(next);
            },
          ),
          Container(
            height: 24,
            decoration: BoxDecoration(
              color: palette.elevated,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Align(
              alignment: Alignment.center,
              child: FractionallySizedBox(
                heightFactor: value,
                widthFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.accent.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SwitchSettingsRow extends StatelessWidget {
  const _SwitchSettingsRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            _SettingsIconBox(icon: icon, palette: palette),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: Colors.white,
              activeTrackColor: palette.sliderActive,
              inactiveThumbColor: palette.textSecondary,
              inactiveTrackColor: palette.elevated,
              trackOutlineColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? Colors.transparent
                    : palette.border,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionPillSettingsRow extends StatelessWidget {
  const _ActionPillSettingsRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.onPressed,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          _SettingsIconBox(icon: icon, palette: palette),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Material(
            color: palette.accentIconBg,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onPressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Text(
                  buttonLabel,
                  style: TextStyle(
                    color: palette.isDark
                        ? palette.textPrimary
                        : palette.accentSoftText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepperCircleButton extends StatelessWidget {
  const _StepperCircleButton({
    required this.icon,
    required this.palette,
    required this.onTap,
  });

  final IconData icon;
  final SolariumPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: palette.accentIconBg,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(
            icon,
            color: palette.isDark
                ? palette.textPrimary
                : palette.accentSoftText,
            size: 18,
          ),
        ),
      ),
    );
  }
}
