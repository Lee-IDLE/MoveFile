import 'package:material_ui/material_ui.dart';

import '../ui/theme.dart';
import 'main_screen.dart';
import 'server_controller.dart';

class WindowsApp extends StatelessWidget {
  const WindowsApp({super.key, required this.controller});

  final ServerController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FolderDownload',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: WindowsMainScreen(controller: controller),
    );
  }
}
