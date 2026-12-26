import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/route_constants.dart';

/// Top-level navigation shell with Chats, People, and Settings tabs.
class AppShellScaffold extends StatelessWidget {
  const AppShellScaffold({
    super.key,
    required this.currentPath,
    required this.child,
  });

  final String currentPath;
  final Widget child;

  int get _selectedIndex {
    return switch (currentPath) {
      RouteConstants.chatsPath => 0,
      RouteConstants.peoplePath => 1,
      RouteConstants.settingsPath => 2,
      _ => 0,
    };
  }

  void _onDestinationSelected(BuildContext context, int index) {
    switch (index) {
      case 0:
        context.go(RouteConstants.chatsPath);
      case 1:
        context.go(RouteConstants.peoplePath);
      case 2:
        context.go(RouteConstants.settingsPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeColor =
        isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0B8468);
    final inactiveColor =
        isDark ? theme.colorScheme.onSurfaceVariant : const Color(0xFF6B7280);
    final indicatorColor =
        isDark ? const Color(0xFF134E4A) : const Color(0xFFDCFCE7);
    final barColor = isDark ? theme.colorScheme.surface : Colors.white;
    final borderColor =
        isDark ? theme.colorScheme.outline : const Color(0xFFEEF0F4);

    return Scaffold(
      body: child,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: barColor,
          border: Border(top: BorderSide(color: borderColor, width: 1)),
        ),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            backgroundColor: Colors.transparent,
            elevation: 0,
            height: 68,
            indicatorColor: indicatorColor,
            indicatorShape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            iconTheme: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return IconThemeData(color: activeColor, size: 22);
              }
              return IconThemeData(color: inactiveColor, size: 22);
            }),
            labelTextStyle: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return TextStyle(
                  color: activeColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                );
              }
              return TextStyle(
                color: inactiveColor,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              );
            }),
          ),
          child: NavigationBar(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (index) =>
                _onDestinationSelected(context, index),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline_rounded),
                selectedIcon: Icon(Icons.chat_bubble_outline_rounded),
                label: 'Chats',
              ),
              NavigationDestination(
                icon: Icon(Icons.people_outline_rounded),
                selectedIcon: Icon(Icons.people_outline_rounded),
                label: 'People',
              ),
              NavigationDestination(
                icon: Icon(Icons.wb_sunny_outlined),
                selectedIcon: Icon(Icons.wb_sunny_outlined),
                label: 'Settings',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
