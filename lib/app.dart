import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers/library_providers.dart';
import 'ui/library/library_screen.dart';
import 'ui/theme/app_theme.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

class MyLibraryApp extends ConsumerWidget {
  const MyLibraryApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appThemeMode = ref.watch(
      libraryFilterProvider.select((s) => s.appThemeMode),
    );

    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'NiteBooks',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightLibraryTheme(),
      darkTheme: AppTheme.darkLibraryTheme(),
      themeMode: appThemeMode == AppThemeMode.light
          ? ThemeMode.light
          : ThemeMode.dark,
      home: const LibraryScreen(),
    );
  }
}

