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
  required Future<void> Function() onAddToFolder,
  required Future<String?> Function(String value) onRename,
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
      onAddToFolder: onAddToFolder,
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
    required this.onAddToFolder,
    required this.onRename,
    required this.onDateChanged,
    required this.onLocation,
    required this.onExif,
    this.onClose,
    this.scrollController,
    this.scrollEnabled = true,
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
  final Future<void> Function() onAddToFolder;
  final Future<String?> Function(String value) onRename;
  final Future<void> Function(DateTime value) onDateChanged;
  final Future<void> Function() onLocation;
  final Future<void> Function() onExif;
  final VoidCallback? onClose;
  final ScrollController? scrollController;
  final bool scrollEnabled;

  @override
  State<MediaDetailsSheet> createState() => _MediaDetailsSheetState();
}

class _MediaDetailsSheetState extends State<MediaDetailsSheet> {
  late final TextEditingController _descriptionController;
  late DateTime _date;
  late String _title;
  String? _path;
  int? _fileSize;

  Color get _surface =>
      widget.palette.isDark ? const Color(0xFF1B1B1E) : widget.palette.elevated;

  @override
  void initState() {
    super.initState();
    _descriptionController = TextEditingController(text: widget.description);
    _date = widget.item.assetEntity?.createDateTime ?? DateTime.now();
    _title = widget.item.title;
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
    final controller = TextEditingController(text: _baseName(_title));
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          backgroundColor: colorScheme.surfaceContainerHigh,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          title: Text(
            'Rename file',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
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
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (value == null || value.trim().isEmpty) return;
    final updatedTitle = await widget.onRename(value.trim());
    if (!mounted || updatedTitle == null || updatedTitle.trim().isEmpty) {
      return;
    }
    setState(() {
      _title = updatedTitle;
      if (_path != null) {
        final sep = _path!.lastIndexOf('/');
        if (sep >= 0) {
          _path = '${_path!.substring(0, sep + 1)}$updatedTitle';
        }
      }
    });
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
    final bottomInset =
        MediaQuery.paddingOf(context).bottom +
        MediaQuery.viewInsetsOf(context).bottom;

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
          controller: widget.scrollController,
          physics: widget.scrollEnabled
              ? const ClampingScrollPhysics()
              : const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 8, 16, 20 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onClose,
                onVerticalDragEnd: (details) {
                  if (widget.onClose != null &&
                      (details.velocity.pixelsPerSecond.dy > 200)) {
                    widget.onClose!();
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Center(
                    child: Container(
                      width: 42,
                      height: 5,
                      decoration: BoxDecoration(
                        color: widget.palette.textSecondary,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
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
              const SizedBox(height: 8),
              Text(
                'Details',
                style: TextStyle(
                  color: widget.palette.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              _MetadataCard(
                palette: widget.palette,
                icon: Icons.image_outlined,
                title: 'File name',
                value: _title,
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
              const SizedBox(height: 6),
              _ActionGrid(
                palette: widget.palette,
                onClose: widget.onClose,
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
                    'Add to folder',
                    Icons.create_new_folder_outlined,
                    widget.onAddToFolder,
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
  const _ActionGrid({
    required this.palette,
    required this.actions,
    this.onClose,
  });
  final SolariumPalette palette;
  final List<_SheetAction> actions;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: actions.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 6,
        mainAxisSpacing: 6,
        mainAxisExtent: 46,
      ),
      itemBuilder: (context, index) {
        final action = actions[index];
        return Material(
          color: palette.isDark ? const Color(0xFF1B1B1E) : palette.card,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              HapticFeedback.lightImpact();
              if (onClose != null) {
                onClose!();
              } else {
                Navigator.of(context).pop();
              }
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
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: palette.isDark ? const Color(0xFF1B1B1E) : palette.card,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.lightImpact();
                  onTap!();
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              children: [
                Icon(icon, color: palette.textSecondary, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontWeight: FontWeight.w600,
                          fontSize: 11.5,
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
          padding: const EdgeInsets.all(12),
          child: Icon(icon, color: palette.textPrimary, size: 22),
        ),
      ),
    );
  }
}
