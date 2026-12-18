import 'dart:convert';
import 'dart:ui';

class SolariumStrings {
  SolariumStrings._();

  static String _activeLanguage = 'English (UK)';
  static Map<String, String> _customOverrides = const {};

  static void setActive(
    String language, {
    Map<String, String> customOverrides = const {},
  }) {
    _activeLanguage = language;
    _customOverrides = customOverrides;
  }

  static Locale localeFor(String language) {
    return switch (language) {
      'English (US)' => const Locale('en', 'US'),
      'French' => const Locale('fr'),
      'Spanish' => const Locale('es'),
      'Japanese' => const Locale('ja'),
      _ => const Locale('en', 'GB'),
    };
  }

  static String tr(String key) {
    if (_activeLanguage.startsWith('Custom:')) {
      final custom = _customOverrides[key];
      if (custom != null && custom.isNotEmpty) return custom;
    }
    final table = _tables[_activeLanguage] ?? _tables['English (UK)']!;
    return table[key] ?? _tables['English (UK)']![key] ?? key;
  }

  static Map<String, String> parseLanguageJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    final source = decoded['strings'] is Map
        ? decoded['strings'] as Map
        : decoded;
    final out = <String, String>{};
    for (final entry in source.entries) {
      final k = entry.key.toString().trim();
      final v = entry.value?.toString().trim() ?? '';
      if (k.isNotEmpty && v.isNotEmpty && k != 'name') {
        out[k] = v;
      }
    }
    return out;
  }

  static const Map<String, Map<String, String>> _tables = {
    'English (UK)': {
      'albums': 'Albums',
      'explore': 'Explore',
      'highlights': 'Highlights',
      'trash': 'Trash',
      'favourites': 'Favourites',
      'vault': 'Vault',
      'settings': 'Settings',
      'search': 'Search',
      'all': 'All',
      'photos': 'Photos',
      'videos': 'Videos',
      'collections': 'Collections',
      'all_media': 'All media',
      'app_language': 'App Language',
      'upload_language': 'Upload language',
      'appearance_grid': 'Appearance & Grid',
      'language': 'Language',
      'viewer_playback': 'Viewer & Playback',
      'privacy_vault': 'Privacy & Vault',
      'backup_restore': 'Backup & Restore',
      'about': 'About',
      'delete_instantly': 'Delete instantly',
      'grey_colour': 'Grey surface colour',
    },
    'English (US)': {
      'albums': 'Albums',
      'explore': 'Explore',
      'highlights': 'Highlights',
      'trash': 'Trash',
      'favourites': 'Favorites',
      'vault': 'Vault',
      'settings': 'Settings',
      'search': 'Search',
      'all': 'All',
      'photos': 'Photos',
      'videos': 'Videos',
      'collections': 'Collections',
      'all_media': 'All media',
      'app_language': 'App Language',
      'upload_language': 'Upload language',
      'appearance_grid': 'Appearance & Grid',
      'language': 'Language',
      'viewer_playback': 'Viewer & Playback',
      'privacy_vault': 'Privacy & Vault',
      'backup_restore': 'Backup & Restore',
      'about': 'About',
      'delete_instantly': 'Delete instantly',
      'grey_colour': 'Gray surface color',
    },
    'French': {
      'albums': 'Albums',
      'explore': 'Explorer',
      'highlights': 'Temps forts',
      'trash': 'Corbeille',
      'favourites': 'Favoris',
      'vault': 'Coffre',
      'settings': 'Paramètres',
      'search': 'Rechercher',
      'all': 'Tout',
      'photos': 'Photos',
      'videos': 'Vidéos',
      'collections': 'Collections',
      'all_media': 'Tous les médias',
      'app_language': 'Langue de l’application',
      'upload_language': 'Importer une langue',
      'appearance_grid': 'Apparence et grille',
      'language': 'Langue',
      'viewer_playback': 'Visionneuse et lecture',
      'privacy_vault': 'Confidentialité et coffre',
      'backup_restore': 'Sauvegarde et restauration',
      'about': 'À propos',
      'delete_instantly': 'Supprimer instantanément',
      'grey_colour': 'Couleur grise de surface',
    },
    'Spanish': {
      'albums': 'Álbumes',
      'explore': 'Explorar',
      'highlights': 'Destacados',
      'trash': 'Papelera',
      'favourites': 'Favoritos',
      'vault': 'Bóveda',
      'settings': 'Ajustes',
      'search': 'Buscar',
      'all': 'Todo',
      'photos': 'Fotos',
      'videos': 'Vídeos',
      'collections': 'Colecciones',
      'all_media': 'Todos los medios',
      'app_language': 'Idioma de la app',
      'upload_language': 'Subir idioma',
      'appearance_grid': 'Apariencia y cuadrícula',
      'language': 'Idioma',
      'viewer_playback': 'Visor y reproducción',
      'privacy_vault': 'Privacidad y bóveda',
      'backup_restore': 'Copia y restauración',
      'about': 'Acerca de',
      'delete_instantly': 'Eliminar al instante',
      'grey_colour': 'Color gris de superficie',
    },
    'Japanese': {
      'albums': 'アルバム',
      'explore': '探索',
      'highlights': 'ハイライト',
      'trash': 'ゴミ箱',
      'favourites': 'お気に入り',
      'vault': '保管庫',
      'settings': '設定',
      'search': '検索',
      'all': 'すべて',
      'photos': '写真',
      'videos': '動画',
      'collections': 'コレクション',
      'all_media': 'すべてのメディア',
      'app_language': 'アプリの言語',
      'upload_language': '言語をアップロード',
      'appearance_grid': '外観とグリッド',
      'language': '言語',
      'viewer_playback': 'ビューアと再生',
      'privacy_vault': 'プライバシーと保管庫',
      'backup_restore': 'バックアップと復元',
      'about': '情報',
      'delete_instantly': '確認なしで削除',
      'grey_colour': 'グレーのサーフェス色',
    },
  };
}
