import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'services/notification_service.dart';
import 'services/outage_repository.dart';
import 'services/prefs_store.dart';
import 'services/status_bar_bridge.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = PrefsStore();
  final notifications = NotificationService();
  await notifications.init();
  final isDark = await prefs.loadDarkTheme();
  runApp(
    LutskOutagesApp(
      repository: OutageRepository(),
      prefs: prefs,
      statusBar: StatusBarBridge(),
      notifications: notifications,
      initialDark: isDark,
    ),
  );
}

class LutskOutagesApp extends StatefulWidget {
  const LutskOutagesApp({
    super.key,
    required this.repository,
    required this.prefs,
    required this.statusBar,
    required this.notifications,
    required this.initialDark,
  });

  final OutageRepository repository;
  final PrefsStore prefs;
  final StatusBarBridge statusBar;
  final NotificationService notifications;
  final bool initialDark;

  @override
  State<LutskOutagesApp> createState() => _LutskOutagesAppState();
}

class _LutskOutagesAppState extends State<LutskOutagesApp> {
  late bool _isDark = widget.initialDark;

  Future<void> _setDark(bool value) async {
    setState(() => _isDark = value);
    await widget.prefs.saveDarkTheme(value);
  }

  @override
  Widget build(BuildContext context) {
    final seed = const Color(0xFF2F9E64);
    return MaterialApp(
      title: 'Луцьк — графік відключень',
      debugShowCheckedModeBanner: false,
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        fontFamily: '.SF Pro Text',
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
          surface: const Color(0xFF1A1D21),
        ),
        scaffoldBackgroundColor: const Color(0xFF1A1D21),
        useMaterial3: true,
        fontFamily: '.SF Pro Text',
      ),
      home: HomeScreen(
        repository: widget.repository,
        prefs: widget.prefs,
        statusBar: widget.statusBar,
        notifications: widget.notifications,
        isDark: _isDark,
        onThemeChanged: _setDark,
      ),
    );
  }
}
