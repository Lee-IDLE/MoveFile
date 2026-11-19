import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'android/android_app.dart';
import 'android/client_controller.dart';
import 'common/crash_capture.dart';
import 'common/identity_store.dart';
import 'common/json_store.dart';
import 'common/settings_store.dart';
import 'common/trusted_store.dart';
import 'windows/server_controller.dart';
import 'windows/windows_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final support = await getApplicationSupportDirectory();
  await FdLog.init(
    Directory('${support.path}/logs'),
    minLevel: kDebugMode ? FdLevel.debug : FdLevel.info,
  );
  installCrashCapture();
  await CrashCapture.consumePrevious();
  FdLog.info('app', 'app_start', {
    'platform': Platform.operatingSystem,
    'pid': pid,
  });

  final identity = await loadOrCreateIdentity();

  if (Platform.isWindows) {
    final settings = WindowsSettingsStore(
      JsonStore(File('${support.path}/settings.json')),
    );
    final trusted = TrustedDeviceStore(
      JsonStore(File('${support.path}/trusted_devices.json')),
    );
    final controller = ServerController(
      identity: identity,
      settings: settings,
      trusted: trusted,
    );
    await controller.start();
    runApp(WindowsApp(controller: controller));
  } else {
    final settings = AndroidSettingsStore(
      JsonStore(File('${support.path}/settings.json')),
    );
    final trusted = TrustedHostStore(
      JsonStore(File('${support.path}/trusted_hosts.json')),
    );
    final controller = ClientController(
      identity: identity,
      settings: settings,
      trusted: trusted,
    );
    await controller.init();
    runApp(AndroidApp(controller: controller));
  }
}
