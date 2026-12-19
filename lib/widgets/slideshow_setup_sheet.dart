import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';

Future<bool> showSlideshowSetupSheet({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
}) async {
  final started = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: palette.menuSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) =>
        _SlideshowSetupSheet(controller: controller, palette: palette),
  );
  return started ?? false;
}

class _SlideshowSetupSheet extends StatefulWidget {
  const _SlideshowSetupSheet({required this.controller, required this.palette});

  final GalleryController controller;
  final SolariumPalette palette;

  @override
  State<_SlideshowSetupSheet> createState() => _SlideshowSetupSheetState();
}

class _SlideshowSetupSheetState extends State<_SlideshowSetupSheet> {
  late int _seconds;
  late SlideshowTransition _transition;
  late bool _shuffle;
  late bool _loop;

  @override
  void initState() {
    super.initState();
    final settings = widget.controller.settings;
    _seconds = settings.slideshowIntervalSeconds.clamp(1, 30);
    _transition = settings.slideshowTransition;
    _shuffle = settings.slideshowShuffle;
    _loop = settings.slideshowLoop;
  }

  void _save() {
    widget.controller.setSlideshowIntervalSeconds(_seconds);
    widget.controller.setSlideshowTransition(_transition);
    widget.controller.setSlideshowShuffle(_shuffle);
    widget.controller.setSlideshowLoop(_loop);
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: ListView(
          shrinkWrap: true,
          children: [
            Center(
              child: Container(width: 42, height: 4, color: palette.border),
            ),
            const SizedBox(height: 16),
            Text(
              'Slideshow setup',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 18),
            _label('Slide duration · ${_seconds}s'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final value in [2, 3, 5, 8, 10, 15])
                  _pill(
                    '$value s',
                    _seconds == value,
                    () => setState(() => _seconds = value),
                  ),
              ],
            ),
            Slider(
              value: _seconds.toDouble(),
              min: 1,
              max: 30,
              divisions: 29,
              label: '${_seconds}s',
              onChanged: (value) => setState(() => _seconds = value.round()),
            ),
            _label('Transition style'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in {
                  SlideshowTransition.fade: 'Fade',
                  SlideshowTransition.slide: 'Slide',
                  SlideshowTransition.zoom: 'Zoom / Ken Burns',
                  SlideshowTransition.none: 'None (Cut)',
                }.entries)
                  _pill(
                    entry.value,
                    _transition == entry.key,
                    () => setState(() => _transition = entry.key),
                  ),
              ],
            ),
            SwitchListTile.adaptive(
              title: Text(
                'Shuffle',
                style: TextStyle(color: palette.textPrimary),
              ),
              value: _shuffle,
              onChanged: (value) => setState(() => _shuffle = value),
            ),
            SwitchListTile.adaptive(
              title: Text(
                'Loop slideshow',
                style: TextStyle(color: palette.textPrimary),
              ),
              value: _loop,
              onChanged: (value) => setState(() => _loop = value),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: () {
                _save();
                Navigator.of(context).pop(true);
              },
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 13),
                child: Text('Start Slideshow'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        color: widget.palette.accentSoftText,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _pill(String text, bool selected, VoidCallback onTap) => ChoiceChip(
    label: Text(text),
    selected: selected,
    onSelected: (_) => onTap(),
    selectedColor: widget.palette.accentPill,
    backgroundColor: widget.palette.pill,
    labelStyle: TextStyle(
      color: selected
          ? widget.palette.accentPillText
          : widget.palette.textPrimary,
      fontWeight: FontWeight.w700,
    ),
  );
}
