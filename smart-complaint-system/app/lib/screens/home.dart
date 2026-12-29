import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';
import 'admin.dart';
import 'detail.dart';
import 'staff.dart';
import 'student.dart';

/// Bottom navigation that changes with the role.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int index = 0;
  int unread = 0;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    poll();
    timer = Timer.periodic(const Duration(seconds: 30), (_) => poll());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> poll() async {
    try {
      final rows = await api.list('/notifications');
      if (mounted) {
        setState(() => unread = rows.where((n) => n['isRead'] != true).length);
      }
    } catch (_) {
      // The badge simply updates on the next successful poll.
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = switch (session.role) {
      'admin' => [
        ('Dashboard', Icons.dashboard_rounded, const AdminDashboard()),
        ('Complaints', Icons.list_alt_rounded, const AllComplaintsScreen()),
        ('Staff', Icons.badge_rounded, const StaffManagementScreen()),
        ('Reports', Icons.bar_chart_rounded, const AnalyticsScreen()),
      ],
      'staff' => [
        ('Dashboard', Icons.dashboard_rounded, const StaffDashboard()),
        ('Assigned', Icons.assignment_rounded, const AssignedComplaintsScreen()),
      ],
      _ => [
        ('Home', Icons.home_rounded, const StudentDashboard()),
        ('Assistant', Icons.smart_toy_rounded, const ChatScreen()),
        ('My complaints', Icons.list_alt_rounded, const MyComplaintsScreen()),
      ],
    };
    final (title, _, page) = pages[index];
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(
                Icons.support_agent_rounded,
                size: 18,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 10),
            Text(title),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            icon: Badge(
              isLabelVisible: unread > 0,
              backgroundColor: AppColors.danger,
              label: Text('$unread'),
              child: const Icon(Icons.notifications_outlined),
            ),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const NotificationsScreen()),
              );
              poll();
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10, left: 2),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ProfileScreen()),
              ),
              child: Tooltip(
                message: 'Profile',
                child: CircleAvatar(
                  radius: 17,
                  backgroundColor: AppColors.primary,
                  child: Text(
                    initialsOf(session.user['name'] as String?),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: page,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() => index = i),
          destinations: [
            for (final (label, icon, _) in pages)
              NavigationDestination(icon: Icon(icon), label: label),
          ],
        ),
      ),
    );
  }
}

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifications')),
    body: Loader<List<Json>>(
      load: () => api.list('/notifications'),
      builder: (context, rows, reload) => [
        if (rows.isEmpty)
          const Empty(
            'No notifications yet.\nUpdates on your complaints will appear here.',
            icon: Icons.notifications_none_rounded,
          ),
        for (final n in rows)
          Builder(
            builder: (_) {
              final unread = n['isRead'] != true;
              return Card(
                color: unread ? const Color(0xFFEFF6FF) : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: unread
                        ? AppColors.primary.withValues(alpha: 0.28)
                        : AppColors.border,
                  ),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: unread
                          ? AppColors.primary.withValues(alpha: 0.14)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      unread
                          ? Icons.notifications_active_rounded
                          : Icons.notifications_none_rounded,
                      color: unread ? AppColors.primary : AppColors.muted,
                      size: 20,
                    ),
                  ),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          n['title'],
                          style: TextStyle(
                            fontWeight: unread
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      if (unread)
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${n['message']}',
                          style: const TextStyle(color: AppColors.ink),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          when(n['createdAt']),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  onTap: () async {
                    try {
                      await api.post(
                        '/notifications/${n['notificationId']}/read',
                      );
                      if (context.mounted) {
                        await openComplaint(context, n['complaintId']);
                      }
                      await reload();
                    } catch (e) {
                      if (context.mounted) toast(context, errorText(e));
                    }
                  },
                ),
              );
            },
          ),
      ],
    ),
  );
}

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final u = session.user;
    final role = '${u['role'] ?? ''}';
    final roleColor = switch (role) {
      'admin' => const Color(0xFF7C3AED),
      'staff' => const Color(0xFF0F766E),
      _ => AppColors.primary,
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.primaryDark, AppColors.primary],
              ),
            ),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 36,
                  backgroundColor: Colors.white.withValues(alpha: 0.2),
                  child: Text(
                    initialsOf(u['name'] as String?),
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '${u['name'] ?? ''}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${u['email'] ?? ''}',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    role.toUpperCase(),
                    style: TextStyle(
                      color: roleColor,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SectionHeader('Account details'),
          Card(
            child: Column(
              children: [
                for (final entry in [
                  ('Name', 'name', Icons.person_outline),
                  ('Email', 'email', Icons.email_outlined),
                  ('Role', 'role', Icons.verified_user_outlined),
                  ('Department', 'department', Icons.school_outlined),
                  ('Student ID', 'studentId', Icons.badge_outlined),
                ])
                  if (u[entry.$2] != null)
                    ListTile(
                      leading: Icon(entry.$3, color: AppColors.primary),
                      title: Text(
                        entry.$1,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        '${u[entry.$2]}',
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppColors.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          BusyButton('Log out', () async {
            final navigator = Navigator.of(context);
            if (!await confirmDialog(context, 'Log out now?')) return;
            navigator.popUntil((r) => r.isFirst);
            await session.logout();
          }, icon: Icons.logout_rounded, outlined: true),
        ],
      ),
    );
  }
}
