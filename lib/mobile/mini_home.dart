import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../db/hq_data.dart';
import 'mini_alerts.dart';
import 'mini_blogs.dart';
import 'mini_leads.dart';
import 'mini_lock.dart';
import 'mini_messages.dart';
import 'mini_person.dart';
import 'mini_settings.dart';
import 'mini_today.dart';

/// The unlocked app: 5 tabs at the bottom, Settings + Lock at the top.
class MiniHome extends StatefulWidget {
  const MiniHome({super.key, required this.lock});
  final MiniLock lock;
  @override
  State<MiniHome> createState() => _MiniHomeState();
}

class _MiniHomeState extends State<MiniHome> {
  final _data = HqData(); // every loaded number lives here — thrown away when the app locks
  int _tab = 0;

  static const _tabs = [
    (Icons.wb_sunny_outlined, 'Today'),
    (Icons.campaign_outlined, 'Messages'),
    (Icons.edit_note_outlined, 'Blogs'),
    (Icons.qr_code_2_outlined, 'Leads'),
    (Icons.person_search_outlined, 'Person'),
  ];

  @override
  void initState() {
    super.initState();
    MiniAlerts.isOn().then((on) {
      if (on) MiniAlerts.askPermission(); // Android asks "Allow notifications?" only the first time
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  Widget _page() => switch (_tab) {
        0 => MiniToday(data: _data, onOpen: (t) => setState(() => _tab = t)),
        1 => MiniMessages(data: _data),
        2 => const MiniBlogs(),
        3 => MiniLeads(data: _data),
        _ => const MiniPerson(),
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: HqColors.background,
        title: Text(_tabs[_tab].$2, style: jost(20, weight: 600)),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MiniSettings(data: _data))),
          ),
          IconButton(tooltip: 'Lock', icon: const Icon(Icons.lock_outline), onPressed: widget.lock.lock),
        ],
      ),
      body: SafeArea(child: _page()),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [for (final t in _tabs) NavigationDestination(icon: Icon(t.$1), label: t.$2)],
      ),
    );
  }
}
