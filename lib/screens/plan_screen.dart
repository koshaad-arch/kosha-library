import 'package:flutter/material.dart';

import '../theme.dart';
import 'suggest_screen.dart';
import 'tbr_screen.dart';

/// Plan tab: Monthly TBR and "What should I read next?".
class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Align(alignment: Alignment.centerLeft, child: Text('Plan your reading', style: serif(26))),
        ),
        const TabBar(tabs: [Tab(text: '🗓️  Monthly TBR'), Tab(text: '✨  What next?')]),
        const Expanded(
          child: TabBarView(children: [TbrScreen(embedded: true), SuggestScreen(embedded: true)]),
        ),
      ]),
    );
  }
}
