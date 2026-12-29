import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';
import 'detail.dart';

Future<void> _push(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));

Future<Json> _analytics() async => await api.get('/admin/analytics') as Json;

class AdminDashboard extends StatelessWidget {
  const AdminDashboard({super.key});

  @override
  Widget build(BuildContext context) => Loader<Json>(
    load: _analytics,
    builder: (context, a, reload) => [
      const HeroBanner(
        badge: 'Administration',
        title: 'Admin Overview',
        subtitle: 'Monitor campus complaints, staff workload, and SLA status.',
        icon: Icons.admin_panel_settings_rounded,
      ),
      const SectionHeader('Complaint metrics'),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (label, key, icon, color) in [
            ('Total', 'total', Icons.receipt_long_rounded, AppColors.primary),
            ('New', 'new', Icons.fiber_new_rounded, const Color(0xFF475569)),
            (
              'Pending',
              'pending',
              Icons.pending_actions_rounded,
              AppColors.warning,
            ),
            (
              'Assigned',
              'assigned',
              Icons.assignment_ind_rounded,
              const Color(0xFF7C3AED),
            ),
            (
              'In progress',
              'inProgress',
              Icons.autorenew_rounded,
              AppColors.accent,
            ),
            ('Resolved', 'resolved', Icons.task_alt_rounded, AppColors.success),
            ('Reopened', 'reopened', Icons.replay_rounded, AppColors.danger),
            (
              'Overdue',
              'overdue',
              Icons.warning_amber_rounded,
              AppColors.danger,
            ),
          ])
            StatCard(label, a[key], icon: icon, color: color),
        ],
      ),
      const SectionHeader('Management'),
      Card(
        child: ListTile(
          leading: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.people_rounded, color: AppColors.primary),
          ),
          title: const Text(
            'View registered users',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: const Text('Browse students, staff, and admins'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _push(context, const UsersScreen()),
        ),
      ),
      Card(
        child: ListTile(
          leading: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: const Color(0xFF7C3AED).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.category_rounded,
              color: Color(0xFF7C3AED),
            ),
          ),
          title: const Text(
            'Manage categories',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: const Text('Add, enable, or disable issue categories'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _push(context, const CategoriesScreen()),
        ),
      ),
    ],
  );
}

class AllComplaintsScreen extends StatefulWidget {
  const AllComplaintsScreen({super.key});

  @override
  State<AllComplaintsScreen> createState() => _AllComplaintsScreenState();
}

class _AllComplaintsScreenState extends State<AllComplaintsScreen> {
  String filter = 'All';
  String search = '';

  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
    load: () => api.list('/complaints'),
    builder: (context, rows, reload) {
      final shown = rows.where((c) {
        final matches =
            filter == 'All' ||
            c['status'] == filter ||
            (filter == 'Overdue' && c['overdue'] == true);
        return matches &&
            '${c['ticketNumber']} ${c['title']}'.toLowerCase().contains(
              search.toLowerCase(),
            );
      }).toList();
      return [
        TextFormField(
          initialValue: search,
          decoration: const InputDecoration(
            labelText: 'Search ticket or title',
            prefixIcon: Icon(Icons.search_rounded),
          ),
          onChanged: (v) => setState(() => search = v),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final s in ['All', 'Overdue', ...StatusChip.colors.keys])
              ChoiceChip(
                label: Text(s),
                selected: filter == s,
                onSelected: (_) => setState(() => filter = s),
              ),
          ],
        ),
        SectionHeader('Results', trailing: '${shown.length}'),
        if (shown.isEmpty)
          const Empty(
            'No matching complaints found.',
            icon: Icons.search_off_rounded,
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

class AssignStaffScreen extends StatelessWidget {
  const AssignStaffScreen({super.key, required this.complaint});
  final Json complaint;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Assign ${complaint['ticketNumber']}')),
    body: Loader<List<Json>>(
      load: () => api.list('/admin/staff'),
      builder: (context, rows, _) {
        bool suits(Json s) =>
            (s['assignedCategories'] as List).contains(complaint['category']);
        final active = rows.where((s) => s['active'] == true).toList()
          ..sort((a, b) => (suits(b) ? 1 : 0) - (suits(a) ? 1 : 0));
        return [
          Card(
            color: const Color(0xFFEFF6FF),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: AppColors.primary.withValues(alpha: 0.2)),
            ),
            child: ListTile(
              leading: const Icon(
                Icons.confirmation_number_outlined,
                color: AppColors.primary,
              ),
              title: Text(
                '${complaint['title']}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text('Category: ${complaint['category']}'),
            ),
          ),
          const SectionHeader('Active staff members'),
          if (active.isEmpty)
            const Empty(
              'Add a staff member first.',
              icon: Icons.person_add_outlined,
            ),
          for (final s in active)
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                leading: CircleAvatar(
                  backgroundColor: suits(s)
                      ? AppColors.success.withValues(alpha: 0.14)
                      : AppColors.primary.withValues(alpha: 0.1),
                  child: Text(
                    initialsOf(s['name'] as String?),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: suits(s) ? AppColors.success : AppColors.primary,
                    ),
                  ),
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s['name'],
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (suits(s))
                      const PillTag(
                        'Recommended',
                        color: AppColors.success,
                        icon: Icons.verified_rounded,
                      ),
                  ],
                ),
                subtitle: Text(
                  '${s['department']}'
                  '${suits(s) ? ' • Handles ${complaint['category']}' : ''}',
                  style: const TextStyle(color: AppColors.muted),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  final navigator = Navigator.of(context);
                  if (!await confirmDialog(
                    context,
                    'Assign to ${s['name']}?',
                  )) {
                    return;
                  }
                  try {
                    await api.post(
                      '/complaints/${complaint['complaintId']}/assign',
                      {'staffId': s['staffId']},
                    );
                    navigator.pop();
                  } catch (e) {
                    if (context.mounted) toast(context, errorText(e));
                  }
                },
              ),
            ),
        ];
      },
    ),
  );
}

/// Dialog for the administrator to correct the AI category and priority.
Future<void> editTriage(BuildContext context, Json c) async {
  final rows = await api.list('/categories');
  final categories = [
    for (final r in rows)
      if (r['active'] == true) r['name'] as String,
  ];
  if (!context.mounted) return;
  String? category = categories.contains(c['category']) ? c['category'] : null;
  String priority = c['priority'];
  final save = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Category and priority'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: category,
            decoration: const InputDecoration(
              labelText: 'Category',
              prefixIcon: Icon(Icons.folder_outlined),
            ),
            items: [
              for (final i in categories)
                DropdownMenuItem(value: i, child: Text(i)),
            ],
            onChanged: (v) => category = v,
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: priority,
            decoration: const InputDecoration(
              labelText: 'Priority',
              prefixIcon: Icon(Icons.flag_outlined),
            ),
            items: [
              for (final i in ['Low', 'Medium', 'High'])
                DropdownMenuItem(value: i, child: Text(i)),
            ],
            onChanged: (v) => priority = v!,
          ),
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (save == true) {
    await api.patch('/complaints/${c['complaintId']}/triage', {
      'category': category,
      'priority': priority,
    });
  }
}

class StaffManagementScreen extends StatelessWidget {
  const StaffManagementScreen({super.key});

  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
    load: () => api.list('/admin/staff'),
    builder: (context, rows, reload) => [
      BusyButton('Add staff account', () async {
        await _push(context, const StaffFormScreen());
        await reload();
      }, icon: Icons.person_add_alt_1),
      SectionHeader('Staff directory', trailing: '${rows.length}'),
      if (rows.isEmpty)
        const Empty(
          'No staff accounts yet.\nTap "Add staff account" to create one.',
          icon: Icons.badge_outlined,
        ),
      for (final s in rows)
        Builder(
          builder: (_) {
            final active = s['active'] == true;
            final cats = (s['assignedCategories'] as List).cast<String>();
            return Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () async {
                  await _push(context, StaffFormScreen(staff: s));
                  await reload();
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: active
                                ? AppColors.primary.withValues(alpha: 0.12)
                                : const Color(0xFFE2E8F0),
                            child: Text(
                              initialsOf(s['name'] as String?),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: active
                                    ? AppColors.primary
                                    : AppColors.muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s['name'],
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                ),
                                Text(
                                  '${s['email']} • ${s['department']}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: active,
                            onChanged: (v) async {
                              try {
                                if (!await confirmDialog(
                                  context,
                                  '${v ? 'Enable' : 'Disable'} ${s['name']}?',
                                )) {
                                  return;
                                }
                                await api.patch(
                                  '/admin/staff/${s['staffId']}',
                                  {'active': v},
                                );
                                await reload();
                              } catch (e) {
                                if (context.mounted) {
                                  toast(context, errorText(e));
                                }
                              }
                            },
                          ),
                        ],
                      ),
                      if (cats.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final cat in cats)
                              PillTag(cat, color: AppColors.primary),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
    ],
  );
}

/// Creates a staff account, or edits one when [staff] is given.
class StaffFormScreen extends StatefulWidget {
  const StaffFormScreen({super.key, this.staff});
  final Json? staff;

  @override
  State<StaffFormScreen> createState() => _StaffFormScreenState();
}

class _StaffFormScreenState extends State<StaffFormScreen> {
  final form = GlobalKey<FormState>();
  late final Set<String> chosen = {
    ...(widget.staff?['assignedCategories'] as List? ?? []).cast<String>(),
  };
  late String department = widget.staff?['department'] ?? '';
  String name = '', email = '', password = '';

  Widget field(
    String label,
    ValueChanged<String> onChanged, {
    int min = 2,
    bool secret = false,
    String initial = '',
    IconData? icon,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      initialValue: initial,
      obscureText: secret,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: icon == null ? null : Icon(icon),
      ),
      validator: (v) => minLength(v, min),
      onChanged: (v) => onChanged(v.trim()),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final editing = widget.staff != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Edit staff' : 'New staff account')),
      body: Form(
        key: form,
        child: Loader<List<Json>>(
          load: () => api.list('/categories'),
          builder: (context, categories, _) => [
            const SectionHeader('Account details'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    if (!editing)
                      field(
                        'Name',
                        (v) => name = v,
                        icon: Icons.person_outline,
                      ),
                    if (!editing)
                      field(
                        'Email',
                        (v) => email = v,
                        min: 5,
                        icon: Icons.email_outlined,
                      ),
                    if (!editing)
                      field(
                        'Temporary password',
                        (v) => password = v,
                        min: 8,
                        secret: true,
                        icon: Icons.lock_outline,
                      ),
                    field(
                      'Department',
                      (v) => department = v,
                      initial: department,
                      icon: Icons.apartment_rounded,
                    ),
                  ],
                ),
              ),
            ),
            const SectionHeader('Assigned categories'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final c in categories)
                      if (c['active'] == true)
                        FilterChip(
                          label: Text(c['name']),
                          selected: chosen.contains(c['name']),
                          onSelected: (on) => setState(
                            () => on
                                ? chosen.add(c['name'])
                                : chosen.remove(c['name']),
                          ),
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            BusyButton('Save', () async {
              if (!form.currentState!.validate()) return;
              final navigator = Navigator.of(context);
              final body = <String, dynamic>{
                'department': department,
                'assignedCategories': chosen.toList(),
              };
              if (editing) {
                await api.patch(
                  '/admin/staff/${widget.staff!['staffId']}',
                  body,
                );
              } else {
                await api.post('/admin/staff', {
                  ...body,
                  'name': name,
                  'email': email,
                  'password': password,
                });
              }
              navigator.pop();
            }, icon: Icons.save_outlined),
          ],
        ),
      ),
    );
  }
}

class UsersScreen extends StatelessWidget {
  const UsersScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Registered users')),
    body: Loader<List<Json>>(
      load: () => api.list('/admin/users'),
      builder: (context, rows, _) => [
        SectionHeader('All accounts', trailing: '${rows.length}'),
        for (final u in rows)
          Builder(
            builder: (_) {
              final role = '${u['role']}';
              final color = switch (role) {
                'admin' => const Color(0xFF7C3AED),
                'staff' => const Color(0xFF0F766E),
                _ => AppColors.primary,
              };
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: color.withValues(alpha: 0.12),
                    child: Text(
                      initialsOf(u['name'] as String?),
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(
                    u['name'],
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${u['email']}',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                  trailing: PillTag(role.toUpperCase(), color: color),
                ),
              );
            },
          ),
      ],
    ),
  );
}

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Categories')),
    body: Loader<List<Json>>(
      load: () => api.list('/categories'),
      builder: (context, rows, reload) {
        Future<void> save(String name, bool active) async {
          await api.put('/admin/categories', {'name': name, 'active': active});
          await reload();
        }

        return [
          BusyButton('Add category', () async {
            final name = await askText(context, 'Category name', min: 2);
            if (name != null) await save(name, true);
          }, icon: Icons.add_rounded),
          SectionHeader('Configured categories', trailing: '${rows.length}'),
          for (final c in rows)
            Card(
              child: SwitchListTile(
                secondary: Icon(
                  Icons.label_outline_rounded,
                  color: c['active'] == true
                      ? AppColors.primary
                      : AppColors.muted,
                ),
                title: Text(
                  c['name'],
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: c['name'] == 'Other'
                    ? const Text('Default fallback (always active)')
                    : null,
                value: c['active'] == true,
                onChanged: c['name'] == 'Other'
                    ? null
                    : (v) async {
                        try {
                          await save(c['name'], v);
                        } catch (e) {
                          if (context.mounted) toast(context, errorText(e));
                        }
                      },
              ),
            ),
        ];
      },
    ),
  );
}

class AnalyticsScreen extends StatelessWidget {
  const AnalyticsScreen({super.key});

  @override
  Widget build(BuildContext context) => Loader<Json>(
    load: _analytics,
    builder: (context, a, _) => [
      const HeroBanner(
        badge: 'Insights',
        title: 'Reports & Analytics',
        subtitle: 'Resolution speed, ratings, and live ticket distribution.',
        icon: Icons.bar_chart_rounded,
      ),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          StatCard(
            'Avg. resolution (hours)',
            a['averageResolutionHours'],
            icon: Icons.timer_outlined,
            color: AppColors.primary,
          ),
          StatCard(
            'Avg. rating (of 5)',
            a['averageRating'],
            icon: Icons.star_rounded,
            color: AppColors.warning,
          ),
          StatCard(
            'Ratings received',
            a['ratingCount'],
            icon: Icons.reviews_outlined,
            color: AppColors.success,
          ),
        ],
      ),
      const SizedBox(height: 12),
      Bars('Complaints by category', a['byCategory']),
      Bars('Complaints by status', a['byStatus']),
      Bars('Open complaints per staff member', a['staffWorkload']),
    ],
  );
}
