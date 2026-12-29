import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';
import 'detail.dart';

const _done = {'Resolved', 'Closed'};

class StaffDashboard extends StatelessWidget {
  const StaffDashboard({super.key});

  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
    load: () => api.list('/complaints'),
    builder: (context, rows, reload) {
      int count(Set<String> s) =>
          rows.where((c) => s.contains(c['status'])).length;
      return [
        HeroBanner(
          badge: 'Staff Portal',
          title: 'Welcome, ${session.user['name']}',
          subtitle: 'Manage assigned tickets and keep resolutions on track.',
          icon: Icons.engineering_rounded,
        ),
        const SectionHeader('Workload summary'),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            StatCard(
              'New',
              count({'Assigned', 'Reopened'}),
              icon: Icons.fiber_new_rounded,
              color: const Color(0xFF7C3AED),
            ),
            StatCard(
              'In progress',
              count({'In Progress'}),
              icon: Icons.construction_rounded,
              color: AppColors.warning,
            ),
            StatCard(
              'Completed',
              count(_done),
              icon: Icons.task_alt_rounded,
              color: AppColors.success,
            ),
            StatCard(
              'Overdue',
              rows.where((c) => c['overdue'] == true).length,
              icon: Icons.warning_amber_rounded,
              color: AppColors.danger,
            ),
          ],
        ),
      ];
    },
  );
}

class AssignedComplaintsScreen extends StatefulWidget {
  const AssignedComplaintsScreen({super.key});

  @override
  State<AssignedComplaintsScreen> createState() =>
      _AssignedComplaintsScreenState();
}

class _AssignedComplaintsScreenState extends State<AssignedComplaintsScreen> {
  bool history = false;

  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
    load: () => api.list('/complaints'),
    builder: (context, rows, reload) {
      final shown = rows
          .where((c) => _done.contains(c['status']) == history)
          .toList();
      return [
        Card(
          child: SwitchListTile(
            secondary: Icon(
              history ? Icons.history_rounded : Icons.assignment_outlined,
              color: AppColors.primary,
            ),
            title: const Text(
              'Show completed history',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            value: history,
            onChanged: (v) => setState(() => history = v),
          ),
        ),
        SectionHeader(
          history ? 'Completed complaints' : 'Active assignments',
          trailing: '${shown.length}',
        ),
        if (shown.isEmpty)
          Empty(
            history
                ? 'No completed complaints yet.'
                : 'No active complaints assigned right now.',
            icon: Icons.assignment_turned_in_outlined,
          ),
        for (final c in shown)
          ComplaintCard(
            c,
            onTap: () async {
              await openComplaint(context, c['complaintId']);
              await reload();
            },
          ),
      ];
    },
  );
}
