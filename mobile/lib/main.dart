import 'package:flutter/material.dart';

import 'app/app.dart';
import 'i18n/i18n.dart';
import 'theme/appearance_themes.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeController.instance.load();
  await LocaleController.instance.load();
  runApp(const TerminalSshApp());
}
