import 'package:material_ui/material_ui.dart';

/// Astryx token values mapped to Flutter (design §1).
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.success,
    required this.successMuted,
    required this.warning,
    required this.warningMuted,
    required this.neutral,
    required this.textDisabled,
  });

  final Color success;
  final Color successMuted;
  final Color warning;
  final Color warningMuted;
  final Color neutral;
  final Color textDisabled;

  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s6 = 24;
  static const double s8 = 32;

  static const double radiusInner = 4;
  static const double radiusElement = 8;
  static const double radiusContainer = 12;

  static const double controlHeight = 36;
  static const double minTouchTarget = 48;
  static const double statusDotSize = 8;
  static const double progressHeight = 8;
  static const double windowLeftColumn = 360;

  static const AppTokens light = AppTokens(
    success: Color(0xFF0D8626),
    successMuted: Color(0x330B991F),
    warning: Color(0xFFE9AF08),
    warningMuted: Color(0x33E2A400),
    neutral: Color(0x1A053659),
    textDisabled: Color(0xFFA4B0BC),
  );

  static const AppTokens dark = AppTokens(
    success: Color(0xFF0D8626),
    successMuted: Color(0x3F0B991F),
    warning: Color(0xFFF2C00B),
    warningMuted: Color(0x3FE2A400),
    neutral: Color(0x33DFE2E5),
    textDisabled: Color(0xFF6F747C),
  );

  @override
  AppTokens copyWith({
    Color? success,
    Color? successMuted,
    Color? warning,
    Color? warningMuted,
    Color? neutral,
    Color? textDisabled,
  }) =>
      AppTokens(
        success: success ?? this.success,
        successMuted: successMuted ?? this.successMuted,
        warning: warning ?? this.warning,
        warningMuted: warningMuted ?? this.warningMuted,
        neutral: neutral ?? this.neutral,
        textDisabled: textDisabled ?? this.textDisabled,
      );

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return AppTokens(
      success: Color.lerp(success, other.success, t)!,
      successMuted: Color.lerp(successMuted, other.successMuted, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningMuted: Color.lerp(warningMuted, other.warningMuted, t)!,
      neutral: Color.lerp(neutral, other.neutral, t)!,
      textDisabled: Color.lerp(textDisabled, other.textDisabled, t)!,
    );
  }
}

extension AppTokensX on BuildContext {
  AppTokens get tokens => Theme.of(this).extension<AppTokens>()!;
}

TextStyle tabularFigures(TextStyle style) =>
    style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

ThemeData buildAppTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final tokens = dark ? AppTokens.dark : AppTokens.light;
  final background = dark ? const Color(0xFF111112) : const Color(0xFFF1F4F7);
  final surface = dark ? const Color(0xFF1F1F22) : const Color(0xFFFFFFFF);
  final textPrimary = dark ? const Color(0xFFDFE2E5) : const Color(0xFF0A1317);
  final textSecondary = dark ? const Color(0xFFAAAFB5) : const Color(0xFF4E606F);
  final primary = dark ? const Color(0xFF0171E3) : const Color(0xFF0064E0);
  final error = dark ? const Color(0xFFF5394F) : const Color(0xFFE3193B);

  final scheme = ColorScheme(
    brightness: brightness,
    primary: primary,
    onPrimary: Colors.white,
    primaryContainer: dark ? const Color(0x3F0082FB) : const Color(0x330082FB),
    onPrimaryContainer: textPrimary,
    secondary: primary,
    onSecondary: Colors.white,
    surface: surface,
    onSurface: textPrimary,
    onSurfaceVariant: textSecondary,
    outlineVariant: tokens.neutral,
    error: error,
    onError: Colors.white,
    errorContainer: dark ? const Color(0x3FF5394F) : const Color(0x33E3193B),
    onErrorContainer: textPrimary,
    surfaceContainerLowest: background,
  );

  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: background,
    extensions: [tokens],
  );

  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 14),
      bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 12),
      titleMedium:
          base.textTheme.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
      titleLarge:
          base.textTheme.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w600),
      headlineSmall:
          base.textTheme.headlineSmall?.copyWith(fontSize: 24, fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
  );
}
