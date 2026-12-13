import 'package:flutter/material.dart';

/// Grafite neutro e uma única cor, o âmbar de poste.
class Cores {
  static const fundo = Color(0xFF101113);
  static const painel = Color(0xFF16171A);
  static const elevado = Color(0xFF1E2023);
  static const linha = Color(0x14FFFFFF);
  static const texto = Color(0xFFECEDEE);
  static const texto2 = Color(0xFFB4B7BC);
  static const apagado = Color(0xFF80848B);
  static const ambar = Color(0xFFE8A33D);
  static const noAmbar = Color(0xFF1A1307);
  static const gravando = Color(0xFFE5645A);
}

ThemeData tema() {
  const esquema = ColorScheme.dark(
    primary: Cores.ambar,
    onPrimary: Cores.noAmbar,
    secondary: Cores.ambar,
    onSecondary: Cores.noAmbar,
    surface: Cores.fundo,
    onSurface: Cores.texto,
    onSurfaceVariant: Cores.texto2,
    surfaceContainerHighest: Cores.elevado,
    surfaceContainerHigh: Cores.elevado,
    outline: Color(0x33FFFFFF),
    outlineVariant: Cores.linha,
    error: Cores.gravando,
  );
  final raio = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  return ThemeData(
    colorScheme: esquema,
    scaffoldBackgroundColor: Cores.fundo,
    splashFactory: InkRipple.splashFactory,
    focusColor: Cores.ambar.withValues(alpha: .24),
    textSelectionTheme: TextSelectionThemeData(
        cursorColor: Cores.ambar, selectionColor: Cores.ambar.withValues(alpha: .32), selectionHandleColor: Cores.ambar),
    scrollbarTheme: const ScrollbarThemeData(thumbColor: WidgetStatePropertyAll(Color(0x33FFFFFF))),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
          shape: raio, foregroundColor: Cores.texto2, selectedForegroundColor: Cores.noAmbar,
          selectedBackgroundColor: Cores.ambar, side: const BorderSide(color: Cores.linha)),
    ),
    // sem isto o fundo da barra fica âmbar e ela parece sempre cheia
    progressIndicatorTheme: const ProgressIndicatorThemeData(linearTrackColor: Cores.elevado),
    appBarTheme: const AppBarTheme(backgroundColor: Cores.fundo, surfaceTintColor: Colors.transparent),
    iconTheme: const IconThemeData(size: 20, color: Cores.texto2),
    dividerTheme: const DividerThemeData(color: Cores.linha, space: 1, thickness: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: raio, minimumSize: const Size(64, 44)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          shape: raio, foregroundColor: Cores.texto, side: const BorderSide(color: Cores.linha), minimumSize: const Size(44, 40)),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: raio)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Cores.painel,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Cores.linha)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Cores.linha)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Cores.elevado,
      contentTextStyle: const TextStyle(color: Cores.texto),
      shape: raio,
    ),
    sliderTheme: const SliderThemeData(trackHeight: 3, inactiveTrackColor: Cores.elevado),
  );
}
