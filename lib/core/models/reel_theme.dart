/// Pure-Dart color palette presets for 9:16 Broadcast Reel exports.
class ReelVisualTheme {
  final String id;
  final String nameEn;
  final String nameZh;
  final bool isProOnly;

  final int backgroundHex;
  final int surfaceHex;
  final int borderHex;
  final int primaryHex;
  final int secondaryHex;
  final List<int> arcColorHexes;

  const ReelVisualTheme({
    required this.id,
    required this.nameEn,
    required this.nameZh,
    required this.isProOnly,
    required this.backgroundHex,
    required this.surfaceHex,
    required this.borderHex,
    required this.primaryHex,
    required this.secondaryHex,
    required this.arcColorHexes,
  });

  String name(bool isZh) => isZh ? nameZh : nameEn;

  static const ReelVisualTheme broadcastOrange = ReelVisualTheme(
    id: 'broadcast_orange',
    nameEn: 'Broadcast Orange',
    nameZh: '转播燃橙',
    isProOnly: false,
    backgroundHex: 0xFF0B0D10,
    surfaceHex: 0xFF141820,
    borderHex: 0xFF2A313D,
    primaryHex: 0xFFFF5C1A,
    secondaryHex: 0xFF00E5A0,
    arcColorHexes: [0xFFFF5C1A, 0xFFFBBF24, 0xFF00E5A0],
  );

  static const ReelVisualTheme cyberCyan = ReelVisualTheme(
    id: 'cyber_cyan',
    nameEn: 'Cyber Cyan',
    nameZh: '赛博霓虹',
    isProOnly: true,
    backgroundHex: 0xFF060B16,
    surfaceHex: 0xFF0E1729,
    borderHex: 0xFF1D3557,
    primaryHex: 0xFF38BDF8,
    secondaryHex: 0xFFA855F7,
    arcColorHexes: [0xFF38BDF8, 0xFF818CF8, 0xFFE879F9],
  );

  static const ReelVisualTheme minimalGold = ReelVisualTheme(
    id: 'minimal_gold',
    nameEn: 'Black & Gold',
    nameZh: '极简黑金',
    isProOnly: true,
    backgroundHex: 0xFF09090B,
    surfaceHex: 0xFF141417,
    borderHex: 0xFF2C2A24,
    primaryHex: 0xFFF59E0B,
    secondaryHex: 0xFFFEF3C7,
    arcColorHexes: [0xFFD97706, 0xFFFBBF24, 0xFFFEF3C7],
  );

  static const List<ReelVisualTheme> all = [
    broadcastOrange,
    cyberCyan,
    minimalGold,
  ];

  static ReelVisualTheme byId(String? id) {
    for (final theme in all) {
      if (theme.id == id) return theme;
    }
    return broadcastOrange;
  }
}
