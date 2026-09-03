import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:invoicesnap/services/notification_service.dart';
import 'package:invoicesnap/services/offline_queue_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _offlineEnabled = false;
  bool _notificationsEnabled = true;
  final NotificationService _notificationService = NotificationService();

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _offlineEnabled = prefs.getBool('offline_enabled') ?? false;
      _notificationsEnabled = prefs.getBool('notifications_enabled') ?? true;
    });
  }

  Future<void> _toggleOffline(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('offline_enabled', value);
    setState(() {
      _offlineEnabled = value;
    });
    if (value) {
      // Trigger a sync check when enabled
      await OfflineQueueService.processQueue();
    }
  }

  Future<void> _toggleNotifications(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notifications_enabled', value);
    setState(() {
      _notificationsEnabled = value;
    });
    if (value) {
      await _notificationService.initialize();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
      ),
      body: ListView(
        children: [
          const Padding(
            padding: EdgeInsets.all(16.0),
            child: Text(
              'App Capabilities',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          SwitchListTile(
            title: const Text('Offline Capability'),
            subtitle: const Text(
                'Save invoices locally when offline and sync when back online'),
            value: _offlineEnabled,
            onChanged: _toggleOffline,
            secondary: const Icon(Icons.cloud_off),
          ),
          const Divider(),
          SwitchListTile(
            title: const Text('Notifications'),
            subtitle: const Text(
                'Receive reminders for invoice due dates and sync status'),
            value: _notificationsEnabled,
            onChanged: _toggleNotifications,
            secondary: const Icon(Icons.notifications_active),
          ),
          const Divider(),
          ListTile(
            title: const Text('Clear Sync Queue'),
            subtitle: const Text('Remove all pending offline invoices'),
            leading: const Icon(Icons.delete_sweep),
            onTap: () {
              // Implementation for clearing queue if needed
              showDialog(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Clear Queue'),
                  content: const Text(
                      'Are you sure you want to clear the offline sync queue?'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('CANCEL')),
                    TextButton(
                      onPressed: () async {
                        Navigator.pop(context); // Close dialog
                        await OfflineQueueService.clearQueue();
                        if (!context.mounted) return;

                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Sync queue cleared')),
                        );
                      },
                      child: const Text('CLEAR'),
                    ),
                  ],
                ),
              );
            },
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.all(16.0),
            child: Text(
              'About',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          const ListTile(
            title: Text('Version'),
            subtitle: Text('1.0.0'),
            leading: Icon(Icons.info_outline),
          ),
        ],
      ),
    );
  }
}
