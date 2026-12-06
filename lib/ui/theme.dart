import 'package:flutter/material.dart';

/// Rad Pro Link look: a cool graphite instrument panel. The radiation-sign
/// yellow is kept for one meaning only: "attention" (recording, wrong clock).
/// Steel blue carries the actions. Barlow Semi Condensed with tabular digits
/// so live numbers do not shift as they change.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.attention,
    required this.onAttention,
    required this.muted,
    required this.line,
  });

  /// Radiation-sign yellow: recording, wrong unit clock.
  final Color attention;
  final Color onAttention;

  /// Secondary text (labels, units).
  final Color muted;

  /// Hairlines and dividers.
  final Color line;

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>()!;

  @override
  AppColors copyWith({
    Color? attention,
    Color? onAttention,
    Color? muted,
    Color? line,
  }) => AppColors(
    attention: attention ?? this.attention,
    onAttention: onAttention ?? this.onAttention,
    muted: muted ?? this.muted,
    line: line ?? this.line,
  );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      attention: Color.lerp(attention, other.attention, t)!,
      onAttention: Color.lerp(onAttention, other.onAttention, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      line: Color.lerp(line, other.line, t)!,
    );
  }
}

// Palette
const _graphite = Color(0xFF1E2428); // dark background
const _graphiteRaised = Color(0xFF283036); // dark cards, bars
const _graphiteLine = Color(0xFF3A444B);
const _mist = Color(0xFFE4E8EB); // dark-mode text
const _steelLight = Color(0xFFA9C6D8); // dark-mode actions
const _steelDark = Color(0xFF2F5D78); // light-mode actions
const _paper = Color(0xFFEDF0F2); // light background
const _trefoil = Color(0xFFF2C230); // radiation-sign yellow

const tabular = [FontFeature.tabularFigures()];

/// Short floating message (swipe down to dismiss). Floats above the bottom
/// bar and the FAB; screens keep bottom room so their last button can be
/// scrolled clear of it (APK +8 report: it covered buttons).
void showMessage(ScaffoldMessengerState m, String text) {
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
  );
}

/// Bottom room under scrollable screens, about one floating message high.
const messageRoom = 88.0;

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final base = ColorScheme.fromSeed(seedColor: _steelDark, brightness: b);
  final scheme = base.copyWith(
    primary: dark ? _steelLight : _steelDark,
    onPrimary: dark ? _graphite : Colors.white,
    surface: dark ? _graphite : _paper,
    onSurface: dark ? _mist : _graphite,
    surfaceContainerLowest: dark ? _graphite : Colors.white,
    surfaceContainerLow: dark ? _graphiteRaised : const Color(0xFFF7F8F9),
    surfaceContainer: dark ? _graphiteRaised : const Color(0xFFF7F8F9),
    surfaceContainerHigh: dark ? const Color(0xFF30393F) : Colors.white,
    outlineVariant: dark ? _graphiteLine : const Color(0xFFCBD2D7),
    error: dark ? const Color(0xFFF08A7E) : const Color(0xFFB3261E),
  );
  final colors = AppColors(
    attention: dark ? _trefoil : const Color(0xFF8A6800),
    onAttention: _graphite,
    muted: dark ? const Color(0xFF98A3AB) : const Color(0xFF5B666E),
    line: scheme.outlineVariant,
  );
  final t = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: 'Barlow',
    scaffoldBackgroundColor: scheme.surface,
  );
  TextStyle? tab(TextStyle? s) => s?.copyWith(fontFeatures: tabular);
  final tt = t.textTheme;
  return t.copyWith(
    extensions: [colors],
    textTheme: tt.copyWith(
      displayLarge: tab(tt.displayLarge)
          ?.copyWith(fontWeight: FontWeight.w600, fontSize: 88, height: 1.0),
      displaySmall: tab(tt.displaySmall),
      headlineMedium: tab(tt.headlineMedium),
      headlineSmall: tab(tt.headlineSmall),
      titleLarge: tab(tt.titleLarge)?.copyWith(fontWeight: FontWeight.w600),
      titleMedium: tab(tt.titleMedium)?.copyWith(fontWeight: FontWeight.w500),
      titleSmall: tab(tt.titleSmall),
      bodyLarge: tab(tt.bodyLarge),
      bodyMedium: tab(tt.bodyMedium),
      bodySmall: tab(tt.bodySmall),
      labelLarge: tab(tt.labelLarge)?.copyWith(fontWeight: FontWeight.w600),
      labelMedium: tab(tt.labelMedium),
      labelSmall: tab(tt.labelSmall),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.primary.withValues(alpha: 0.22),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainer,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    dividerTheme: DividerThemeData(color: colors.line, space: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      dismissDirection: DismissDirection.down,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    ),
  );
}
