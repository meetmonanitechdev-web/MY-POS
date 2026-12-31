import 'package:flutter/material.dart';
import 'core/state/app_state.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/app_shell.dart';
import 'features/auth/login_screen.dart';

void main() {
  runApp(const LiveRestroApp());
}

/// Root widget for LiveRestro Admin & POS.
class LiveRestroApp extends StatefulWidget {
  const LiveRestroApp({
    super.key,
    this.appState,
  });

  final AppState? appState;

  @override
  State<LiveRestroApp> createState() => _LiveRestroAppState();
}

class _LiveRestroAppState extends State<LiveRestroApp> {
  late final AppState _appState;
  late final bool _ownsState;

  @override
  void initState() {
    super.initState();
    _ownsState = widget.appState == null;
    _appState = widget.appState ?? AppState();
  }

  @override
  void dispose() {
    if (_ownsState) {
      _appState.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppStateScope(
      state: _appState,
      child: ListenableBuilder(
        listenable: _appState,
        builder: (context, _) => MaterialApp(
          // Logging out also closes the pages that are open on top
          key: ValueKey(_appState.isAuthenticated),
          title: 'LiveRestro POS',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme(),
          home: _appState.isAuthenticated
              ? const AppShell()
              : const LoginScreen(),
        ),
      ),
    );
  }
}
