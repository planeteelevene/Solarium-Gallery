import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';

class TransferProgressOverlay extends StatelessWidget {
  const TransferProgressOverlay({super.key, required this.controller});

  final GalleryController controller;

  @override
  Widget build(BuildContext context) {
    final palette = SolariumPalette.fromSettings(
      controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    return ValueListenableBuilder<TransferProgress?>(
      valueListenable: controller.transferProgress,
      builder: (context, progress, _) {
        if (progress == null) return const SizedBox.shrink();
        final fraction = progress.total == 0
            ? 0.0
            : (progress.completed / progress.total).clamp(0.0, 1.0);
        return Positioned(
          left: 16,
          right: 16,
          bottom: MediaQuery.paddingOf(context).bottom + 86,
          child: Material(
            color: Colors.transparent,
            child: GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                controller.expandTransfer();
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: EdgeInsets.all(controller.transferMinimized ? 12 : 16),
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: palette.border),
                ),
                child: controller.transferMinimized
                    ? Row(
                        children: [
                          Icon(
                            Icons.sync_rounded,
                            color: palette.accentSoftText,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${(fraction * 100).round()}% · ${progress.title}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Icon(Icons.keyboard_arrow_up_rounded),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${progress.title}...',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Run in background',
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  controller.minimizeTransfer();
                                },
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${progress.completed} / ${progress.total} files · ${(fraction * 100).round()}%',
                            style: TextStyle(color: palette.textSecondary),
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: fraction,
                              minHeight: 6,
                              backgroundColor: palette.elevated,
                              valueColor: AlwaysStoppedAnimation(
                                palette.accent,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}
