import 'package:flutter/material.dart';

import 'screens/home_shell.dart';

/// Aplicación raíz de Carreras de Trineos (Offline-First + Motor 3D Blender).
class CarrerasTrineosApp extends StatelessWidget {
  const CarrerasTrineosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Carreras de Trineos',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0284C7),
        scaffoldBackgroundColor: const Color(0xFF020617),
        navigationBarTheme: const NavigationBarThemeData(
          labelTextStyle: WidgetStatePropertyAll(
            TextStyle(color: Colors.white, fontSize: 12),
          ),
        ),
      ),
      home: const HomeShell(),
    );
  }
}
