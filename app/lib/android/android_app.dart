import 'package:material_ui/material_ui.dart';

import '../ui/theme.dart';
import 'client_controller.dart';
import 'screens/home_screen.dart';

class AndroidApp extends StatelessWidget {
  const AndroidApp({super.key, required this.controller});

  final ClientController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FolderDownload',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: HomeScreen(controller: controller),
    );
  }
}
