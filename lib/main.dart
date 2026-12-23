import 'package:flutter/material.dart';

import 'app_state.dart';
import 'services/keep_alive.dart';
import 'ui/data_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/survey_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  BackgroundService.init();
  final state = AppState();
  await state.init();
  runApp(ReformerLoggerApp(state: state));
}

class ReformerLoggerApp extends StatelessWidget {
  final AppState state;
  const ReformerLoggerApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Reformer Logger',
      theme: ThemeData(colorSchemeSeed: Colors.deepOrange, useMaterial3: true),
      home: HomePage(state: state),
    );
  }
}

class HomePage extends StatefulWidget {
  final AppState state;
  const HomePage({super.key, required this.state});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;

  void _goTo(int i) {
    setState(() => _tab = i);
    if (i == 1) widget.state.survey.reloadList();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return Scaffold(
      appBar: AppBar(title: const Text('Reformer Logger')),
      body: SafeArea(
        child: IndexedStack(
          index: _tab,
          children: [
            SurveyScreen(s, onOpenData: () => _goTo(1)),
            DataScreen(s),
            SettingsScreen(s),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _goTo,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.thermostat), label: 'صفحه اصلی'),
          NavigationDestination(icon: Icon(Icons.table_chart), label: 'داده‌ها'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'تنظیمات'),
        ],
      ),
    );
  }
}
