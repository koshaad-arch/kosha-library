import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/library_store.dart';
import '../widgets/reading_bar.dart';
import 'add_book_screen.dart';
import 'shelf_screen.dart';
import 'plan_screen.dart';
import 'stats_screen.dart';
import 'welcome_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LibraryStore>();
    if (!store.loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (store.books.isEmpty) return const WelcomeScreen();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: store.tab.clamp(0, 3),
          children: const [
            ShelfScreen(home: true),
            ShelfScreen(),
            PlanScreen(),
            StatsScreen(),
          ],
        ),
      ),
      floatingActionButton: store.tab >= 2
          ? null
          : FloatingActionButton.extended(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AddBookScreen(startScanning: true)),
              ),
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: const Text('Scan / add'),
            ),
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        const ReadingBar(),
        NavigationBar(
          selectedIndex: store.tab.clamp(0, 3),
          onDestinationSelected: store.setTab,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
            NavigationDestination(
                icon: Icon(Icons.auto_stories_outlined), selectedIcon: Icon(Icons.auto_stories), label: 'Library'),
            NavigationDestination(
                icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'Plan'),
            NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: 'Stats'),
          ],
        ),
      ]),
    );
  }
}
