import 'package:flutter/material.dart';

/// 全局图标常量。
/// 全部使用 Material 图标字体（纯色、可着色），不使用系统 emoji。
class AppIcons {
  static const IconData refresh = Icons.refresh;
  static const IconData download = Icons.download;
  static const IconData install = Icons.system_update_alt;
  static const IconData settings = Icons.settings;
  static const IconData globe = Icons.language;
  static const IconData folder = Icons.folder_open;
  static const IconData delete = Icons.delete_outline;
  static const IconData add = Icons.add;
  static const IconData check = Icons.check;
  static const IconData close = Icons.close;
  static const IconData arrowUp = Icons.arrow_upward;
  static const IconData arrowDown = Icons.arrow_downward;
  static const IconData arrowLeft = Icons.arrow_back;
  static const IconData arrowRight = Icons.arrow_forward;
  static const IconData search = Icons.search;
  static const IconData edit = Icons.edit;
  static const IconData template = Icons.bookmark_border;
  static const IconData group = Icons.folder_outlined;
  static const IconData warning = Icons.warning_amber;
  static const IconData success = Icons.check_circle_outline;
  static const IconData error = Icons.error_outline;
  static const IconData info = Icons.info_outline;
  static const IconData more = Icons.more_vert;
  static const IconData expand = Icons.expand_more;
  static const IconData collapse = Icons.expand_less;
}

class AppTheme {
  static const Color primary = Color(0xFF3B6CF0);
  static const Color success = Color(0xFF2E9E5B);
  static const Color warning = Color(0xFFE0A100);
  static const Color error = Color(0xFFD64545);

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: Brightness.light,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFF6F7F9),
      visualDensity: VisualDensity.standard,
      fontFamilyFallback: const ['Microsoft YaHei', 'PingFang SC', 'Noto Sans CJK SC'],
      textTheme: const TextTheme(
        bodySmall: TextStyle(fontSize: 12),
        bodyMedium: TextStyle(fontSize: 13),
        bodyLarge: TextStyle(fontSize: 14),
        titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      cardTheme: const CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
        ),
      ),
      dividerTheme: const DividerThemeData(
        space: 1,
        thickness: 1,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        isDense: true,
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
    );
  }
}
