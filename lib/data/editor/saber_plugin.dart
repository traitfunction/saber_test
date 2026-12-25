import 'dart:convert';

/// Metadata + self-contained HTML payload for a sandboxed L2 JS plugin.
///
/// Plugins run inside an isolated Android `WebView` dialog and talk to Saber
/// strictly through the injected `window.SaberAPI` bridge (`insertImage`,
/// `insertStrokes`, `insertText`, `addBookmark`, `toast`, `close`).
class SaberPlugin {
  const new({
    required this.id,
    required this.name,
    required this.html,
    this.description = '',
    this.version = '1.0',
  });

  final String id;
  final String name;
  final String description;
  final String version;
  final String html;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'version': version,
    'html': html,
  };

  static SaberPlugin? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] as String?)?.trim();
    final name = (raw['name'] as String?)?.trim();
    final html = raw['html'] as String?;
    if (id == null || id.isEmpty || name == null || name.isEmpty || html == null) {
      return null;
    }
    return SaberPlugin(
      id: id,
      name: name,
      description: (raw['description'] as String?)?.trim() ?? '',
      version: (raw['version'] as String?)?.trim() ?? '1.0',
      html: html,
    );
  }

  /// Extracts plugin metadata from an imported `.html` file (`<title>` and
  /// optional `<meta name="saber-description" content="...">`).
  static SaberPlugin fromHtmlFile({
    required String fileName,
    required String htmlContent,
  }) {
    final titleMatch = RegExp(
      r'<title[^>]*>([^<]+)</title>',
      caseSensitive: false,
    ).firstMatch(htmlContent);
    final descMatch = RegExp(
      r'<meta\s+name=["\x27]saber-description["\x27]\s+content=["\x27]([^"\x27]+)["\x27]',
      caseSensitive: false,
    ).firstMatch(htmlContent);
    final baseName = fileName.replaceAll(
      RegExp(r'\.(html?|saberplugin)$', caseSensitive: false),
      '',
    );
    final name = titleMatch?.group(1)?.trim();
    return SaberPlugin(
      id: 'plugin_${DateTime.now().millisecondsSinceEpoch}',
      name: (name != null && name.isNotEmpty) ? name : baseName,
      description: descMatch?.group(1)?.trim() ?? '本地导入的 HTML/JS 插件',
      html: htmlContent,
    );
  }

  static List<SaberPlugin> decodeList(String rawJson) {
    if (rawJson.trim().isEmpty) return <SaberPlugin>[];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return <SaberPlugin>[];
      return decoded
          .map(SaberPlugin.fromJson)
          .whereType<SaberPlugin>()
          .toList();
    } catch (_) {
      return <SaberPlugin>[];
    }
  }

  static String encodeList(List<SaberPlugin> list) =>
      jsonEncode([for (final p in list) p.toJson()]);
}
