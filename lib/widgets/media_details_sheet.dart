import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../theme/solarium_theme.dart';

Future<void> showMediaDetailsSheet({
  required BuildContext context,
  required SolariumPalette palette,
  required MediaItem item,
  required String albumTitle,
  required String description,
  required ValueChanged<String> onDescriptionChanged,
  required Future<void> Function() onShare,
  required Future<void> Function() onCopyClipboard,
  required Future<void> Function() onHide,
  required Future<void> Function() onUseAs,
  required Future<void> Function() onCopy,
  required Future<void> Function() onMove,
  required Future<void> Function() onEdit,
  required Future<void> Function() onAddToCollection,
  required Future<void> Function(String value) onRename,
  required Future<void> Function(DateTime value) onDateChanged,
  required Future<void> Function() onLocation,
  required Future<void> Function() onExif,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => MediaDetailsSheet(
      palette: palette,
      item: item,
      albumTitle: albumTitle,
      description: description,
      onDescriptionChanged: onDescriptionChanged,
      onShare: onShare,
      onCopyClipboard: onCopyClipboard,
      onHide: onHide,
      onUseAs: onUseAs,
      onCopy: onCopy,
      onMove: onMove,
      onEdit: onEdit,
      onAddToCollection: onAddToCollection,
      onRename: onRename,
      onDateChanged: onDateChanged,
      onLocation: onLocation,
      onExif: onExif,
    ),
  );
}

class MediaDetailsSheet extends StatefulWidget {
  const MediaDetailsSheet({
    super.key,
    required this.palette,
    required this.item,
    required this.albumTitle,
    required this.description,
    required this.onDescriptionChanged,
    required this.onShare,
    required this.onCopyClipboard,
    required this.onHide,
    required this.onUseAs,
    required this.onCopy,
    required this.onMove,
    required this.onEdit,
    required this.onAddToCollection,
    required this.onRename,
    required this.onDateChanged,
    required this.onLocation,
    required this.onExif,
  });

  final SolariumPalette palette;
  final MediaItem item;
  final String albumTitle;
  final String description;
  final ValueChanged<String> onDescriptionChanged;
  final Future<void> Function() onShare;
  final Future<void> Function() onCopyClipboard;
  final Future<void> Function() onHide;
  final Future<void> Function() onUseAs;
  final Future<void> Function() onCopy;
  final Future<void> Function() onMove;
  final Future<void> Function() onEdit;
  final Future<void> Function() onAddToCollection;
  final Future<void> Function(String value) onRename;
  final Future<void> Function(DateTime value) onDateChanged;
  final Future<void> Function() onLocation;
  final Future<void> Function() onExif;

  @override
  State<MediaDetailsSheet> createState() => _MediaDetailsSheetState();
}

class _MediaDetailsSheetState extends State<MediaDetailsSheet> {
  late final TextEditingController _descriptionController;
  late DateTime _date;
  String? _path;
  int? _fileSize;

  Color get _surface =>
      widget.palette.isDark ? const Color(0xFF1D1A25) : widget.palette.elevated;

  @override
  void initState() {
    super.initState();
    _descriptionController = TextEditingController(text: widget.description);
    _date = widget.item.assetEntity?.createDateTime ?? DateTime.now();
    _loadFileMetadata();
  }

  Future<void> _loadFileMetadata() async {
    final file = await widget.item.assetEntity?.file;
    if (!mounted || file == null) return;
    final size = await file.length();
    if (!mounted) return;
    setState(() {
      _path = file.path;
      _fileSize = size;
    });
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  String _dateLabel(DateTime value, {bool includeYear = true}) {
    const months = [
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
    final hour = value.hour == 0
        ? 12
        : value.hour > 12
        ? value.hour - 12
        : value.hour;
    final minute = value.minute.toString().padLeft(2, '0');
    final meridiem = value.hour >= 12 ? 'pm' : 'am';
    return '${value.day} ${months[value.month - 1]} '
        '${includeYear ? '${value.year} • ' : ''}'
        '$hour:$minute $meridiem';
  }

  String _humanSize(int? bytes) {
    if (bytes == null || bytes <= 0) return widget.item.sizeLabel;
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).round()} KB';
  }

  Future<void> _editName() async {
    HapticFeedback.selectionClick();
    final controller = TextEditingController(
      text: _baseName(widget.item.title),
    );
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _surface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: const Text('Rename file'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SizedBox(
            width: double.infinity,
            child: TextField(
              controller: controller,
              autofocus: true,
              maxLines: 2,
              minLines: 1,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'File name',
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
              onSubmitted: (value) => Navigator.pop(dialogContext, value),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.trim().isEmpty) return;
    await widget.onRename(value.trim());
  }

  Future<void> _editDate() async {
    HapticFeedback.selectionClick();
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1970),
      lastDate: DateTime(2100),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme
              .copyWith(surface: _surface),
        ),
        child: child!,
      ),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_date),
    );
    if (time == null) return;
    final next = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    setState(() => _date = next);
    await widget.onDateChanged(next);
  }

  String _baseName(String title) {
    final dot = title.lastIndexOf('.');
    return dot > 0 ? title.substring(0, dot) : title;
  }

  @override
  Widget build(BuildContext context) {
    final entity = widget.item.assetEntity;
    final mime =
        entity?.mimeType ?? (widget.item.isVideo ? 'video/*' : 'image/*');
    final resolution = entity == null || entity.width <= 0 || entity.height <= 0
        ? 'Unavailable'
        : '${entity.width} × ${entity.height} '
              '(${(entity.width * entity.height / 1000000).toStringAsFixed(1)} MP)';
    final dateTitle = _dateLabel(_date);

    return Material(
      color: widget.palette.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.94,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: widget.palette.textSecondary,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dateTitle,
                          style: TextStyle(
                            color: widget.palette.textPrimary,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        TextField(
                          controller: _descriptionController,
                          onChanged: widget.onDescriptionChanged,
                          onTap: HapticFeedback.selectionClick,
                          style: TextStyle(
                            color: widget.palette.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Add a description',
                            hintStyle: TextStyle(
                              color: widget.palette.textSecondary,
                              fontWeight: FontWeight.w700,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _CircleAction(
                    palette: widget.palette,
                    icon: Icons.calendar_today_rounded,
                    onTap: _editDate,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                'Details',
                style: TextStyle(
                  color: widget.palette.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              _MetadataCard(
                palette: widget.palette,
                icon: Icons.image_outlined,
                title: 'File name',
                value: widget.item.title,
                action: Icons.edit_rounded,
                onTap: _editName,
              ),
              _MetadataCard(
                palette: widget.palette,
                icon: Icons.calendar_month_rounded,
                title: 'Date & time taken',
                value: dateTitle,
                action: Icons.edit_rounded,
                onTap: _editDate,
              ),
              _MetadataCard(
                palette: widget.palette,
                icon: Icons.photo_size_select_large_rounded,
                title: 'Resolution',
                value: resolution,
              ),
              _MetadataCard(
                palette: widget.palette,
                icon: Icons.info_outline_rounded,
                title: 'File size',
                value: '${_humanSize(_fileSize)} • $mime',
              ),
              _MetadataCard(
                palette: widget.palette,
                icon: Icons.folder_outlined,
                title: 'Storage path',
                value: _path ?? 'Loading path…',
                onTap: _path == null
                    ? null
                    : () async {
                        HapticFeedback.lightImpact();
                        final path = _path;
                        if (path == null) return;
                        await Clipboard.setData(ClipboardData(text: path));
                        if (mounted) Navigator.pop(context);
                      },
              ),
              _MetadataCard(
                palette: widget.palette,
                icon: Icons.camera_alt_outlined,
                title: 'EXIF info',
                value: '$mime • No embedded camera EXIF tags',
                action: Icons.chevron_right_rounded,
                onTap: widget.onExif,
              ),
              _MetadataCard(
                palette: widget.palette,
                icon: Icons.location_on_outlined,
                title: 'Location',
                value: 'No GPS coordinates embedded',
                action: Icons.chevron_right_rounded,
                onTap: widget.onLocation,
              ),
              const SizedBox(height: 12),
              _ActionGrid(
                palette: widget.palette,
                actions: [
                  _SheetAction('Share', Icons.share_outlined, widget.onShare),
                  _SheetAction(
                    'Copy to clipboard',
                    Icons.copy_all_rounded,
                    widget.onCopyClipboard,
                  ),
                  _SheetAction(
                    'Hide',
                    Icons.visibility_off_outlined,
                    widget.onHide,
                  ),
                  _SheetAction(
                    'Use as',
                    Icons.open_in_new_rounded,
                    widget.onUseAs,
                  ),
                  _SheetAction('Copy', Icons.copy_outlined, widget.onCopy),
                  _SheetAction(
                    'Move',
                    Icons.drive_file_move_outlined,
                    widget.onMove,
                  ),
                  _SheetAction('Edit', Icons.edit_rounded, widget.onEdit),
                  _SheetAction(
                    'Add to collection',
                    Icons.add_photo_alternate_outlined,
                    widget.onAddToCollection,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetAction {
  const _SheetAction(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final Future<void> Function() onTap;
}

class _ActionGrid extends StatelessWidget {
  const _ActionGrid({required this.palette, required this.actions});
  final SolariumPalette palette;
  final List<_SheetAction> actions;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: actions.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        mainAxisExtent: 66,
      ),
      itemBuilder: (context, index) {
        final action = actions[index];
        return Material(
          color: palette.isDark ? const Color(0xFF1D1A25) : palette.card,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              HapticFeedback.lightImpact();
              Navigator.of(context).pop();
              await action.onTap();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Icon(action.icon, color: palette.textSecondary, size: 21),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      action.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MetadataCard extends StatelessWidget {
  const _MetadataCard({
    required this.palette,
    required this.icon,
    required this.title,
    required this.value,
    this.action,
    this.onTap,
  });
  final SolariumPalette palette;
  final IconData icon;
  final String title;
  final String value;
  final IconData? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Material(
        color: palette.isDark ? const Color(0xFF1D1A25) : palette.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.lightImpact();
                  onTap!();
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(icon, color: palette.textSecondary, size: 22),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        value,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (action != null)
                  Icon(action, color: palette.textSecondary, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({
    required this.palette,
    required this.icon,
    required this.onTap,
  });
  final SolariumPalette palette;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: palette.elevated,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Icon(icon, color: palette.textPrimary, size: 24),
        ),
      ),
    );
  }
}
