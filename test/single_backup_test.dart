import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solarium_gallery_flutter/state/gallery_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Save a copy overwrites one backup that holds all preferences', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'albums.customTitles': '{"a":"Renamed"}',
      'hiddenAlbumIds': <String>['x'],
      'layout.albumColumns': 6,
      'settings.vaultPin': '1234',
      'scroll.settings': 12.0,
    });
    final dir = await Directory.systemTemp.createTemp('solarium_backup');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/solarium_gallery_backup_2020-01-01_00-00-00.json')
        .writeAsStringSync('{}');
    File('${dir.path}/solarium_settings_backup.json').writeAsStringSync('{}');

    final controller = GalleryController(autoLoad: false);
    addTearDown(controller.dispose);
    await controller.prepareBeforeFirstFrame();

    final first = await controller.exportBackupToDesignatedFolder(
      folderPath: dir.path,
    );
    final second = await controller.exportBackupToDesignatedFolder(
      folderPath: dir.path,
    );
    expect(first, second);
    final jsonFiles = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList();
    expect(jsonFiles, hasLength(1));

    final decoded = jsonDecode(File(first!).readAsStringSync()) as Map;
    final prefs = decoded['prefs'] as Map;
    expect(prefs.containsKey('albums.customTitles'), isTrue);
    expect(prefs.containsKey('hiddenAlbumIds'), isTrue);
    expect(prefs.containsKey('layout.albumColumns'), isTrue);
    expect(prefs.containsKey('settings.vaultPin'), isFalse);
    expect(prefs.containsKey('scroll.settings'), isFalse);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefsInstance = await SharedPreferences.getInstance();
    expect(prefsInstance.getKeys(), isEmpty);
    final restored = GalleryController(autoLoad: false);
    addTearDown(restored.dispose);
    await restored.prepareBeforeFirstFrame();
    expect(await restored.importBackupFromFile(File(first)), isTrue);
    final after = await SharedPreferences.getInstance();
    expect(after.getInt('layout.albumColumns'), 6);
    expect(after.getStringList('hiddenAlbumIds'), <String>['x']);
  });
}
