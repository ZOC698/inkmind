import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'screens/workspace_screen.dart';
import 'services/database_service.dart';
import 'theme/inkmind_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Use bundled SQLite via FFI (package:sqlite3) uniformly on Android, iOS,
  // Windows, macOS, and Linux so FTS5 and modern SQLite semantics are
  // guaranteed everywhere (Android system SQLite typically omits FTS5).
  if (!kIsWeb) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  await DatabaseService.instance.init();
  await InkMindThemeController.instance.load();
  runApp(const InkMindApp());
}

class InkMindApp extends StatelessWidget {
  const InkMindApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: InkMindThemeController.instance.mode,
      builder: (_, themeMode, _) {
        return MaterialApp(
          title: 'InkMind',
          debugShowCheckedModeBanner: false,
          theme: InkMindTheme.light(),
          darkTheme: InkMindTheme.dark(),
          themeMode: themeMode,
          home: const WorkspaceScreen(),
        );
      },
    );
  }
}
