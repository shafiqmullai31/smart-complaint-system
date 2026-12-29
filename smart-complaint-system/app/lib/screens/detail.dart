import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';
import 'admin.dart';
import 'student.dart';

Future<void> openComplaint(BuildContext context, String id) => Navigator.push(
  context,
  MaterialPageRoute(builder: (_) => ComplaintDetailScreen(id: id)),
);

/// Details and timeline for all roles. The buttons depend on role and status;
/// the server checks every action again.
class ComplaintDetailScreen extends StatelessWidget {
  const ComplaintDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Complaint details')),
    body: Loader<Json>(
      load: () async => await api.get('/complaints/$id') as Json,
      builder: (context, c, reload) {
        final overdue = c['overdue'] == true;
        final history = (c['history'] as List);
        final feedback = (c['feedback'] as List);
        final resolution = '${c['resolutionNotes'] ?? ''}';
        final actions = _actions(context, c, reload);

        return [
          if (overdue)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.3),
                ),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.danger,
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'This complaint is overdue',
                      style: TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      PillTag('${c['ticketNumber']}', color: AppColors.primary),
                      PriorityBadge('${c['priority']}'),
                      StatusChip('${c['status']}'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${c['title']}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${c['description']}',
                    style: const TextStyle(
                      fontSize: 14.5,
                      color: Color(0xFF334155),
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (resolution.isNotEmpty)
            Card(
              color: const Color(0xFFECFDF5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: AppColors.success.withValues(alpha: 0.3),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.success,
                          size: 20,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Resolution',
                          style: TextStyle(
                            color: AppColors.success,
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      resolution,
                      style: const TextStyle(
                        color: AppColors.ink,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SectionHeader('Details'),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  for (final (icon, label, value) in [
                    (Icons.folder_outlined, 'Category', '${c['category']}'),
                    (Icons.flag_outlined, 'Priority', '${c['priority']}'),
                    (
                      Icons.auto_awesome_outlined,
                      'AI suggested',
                      '${c['aiCategory']} / ${c['aiPriority']}',
                    ),
                    (
                      Icons.location_on_outlined,
                      'Location',
                      '${c['location']}, ${c['block']}',
                    ),
                    (Icons.person_outline, 'Raised by', '${c['studentName']}'),
                    (
                      Icons.engineering_outlined,
                      'Assigned to',
                      '${c['assignedStaffName'] ?? 'Not assigned'}',
                    ),
                    (Icons.schedule, 'Created', when(c['createdAt'])),
                    (
                      Icons.event_available_outlined,
                      'Resolved',
                      when(c['resolvedAt']),
                    ),
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          Icon(icon, size: 18, color: AppColors.muted),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 108,
                            child: Text(
                              label,
                              style: const TextStyle(
                                color: AppColors.muted,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              value,
                              style: const TextStyle(
                                color: AppColors.ink,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SectionHeader('Actions'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: actions,
                ),
              ),
            ),
          ],
          const SectionHeader('Timeline'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  for (var i = 0; i < history.length; i++)
                    Builder(
                      builder: (_) {
                        final h = history[i];
                        final isUpdate = h['oldStatus'] == h['newStatus'];
                        final label = isUpdate ? 'Update' : '${h['newStatus']}';
                        final dotColor = isUpdate
                            ? AppColors.primary
                            : (StatusChip.colors[h['newStatus']] ??
                                  AppColors.primary);
                        final isLast = i == history.length - 1;
                        return IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Column(
                                children: [
                                  Container(
                                    width: 12,
                                    height: 12,
                                    margin: const EdgeInsets.only(top: 4),
                                    decoration: BoxDecoration(
                                      color: dotColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  if (!isLast)
                                    Expanded(
                                      child: Container(
                                        width: 2,
                                        color: AppColors.border,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    bottom: isLast ? 0 : 16,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        label,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14.5,
                                          color: AppColors.ink,
                                        ),
                                      ),
                                      if ('${h['comment'] ?? ''}'.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 2,
                                          ),
                                          child: Text(
                                            '${h['comment']}',
                                            style: const TextStyle(
                                              color: Color(0xFF334155),
                                              height: 1.4,
                                            ),
                                          ),
                                        ),
                                      Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Text(
                                          '${h['updatedByName']} • ${when(h['timestamp'])}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.muted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
          if (feedback.isNotEmpty) ...[
            const SectionHeader('Feedback'),
            for (final f in feedback)
              Card(
                child: ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.star_rounded,
                      color: Colors.amber.shade700,
                    ),
                  ),
                  title: Text(
                    'Rating ${f['rating']}/5',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text('${f['comment']}'),
                ),
              ),
          ],
        ];
      },
    ),
  );

  List<Widget> _actions(
    BuildContext context,
    Json c,
    Future<void> Function() reload,
  ) {
    final status = c['status'] as String;
    final base = '/complaints/$id';

    Future<void> send(String path, Json body) async {
      await api.post('$base/$path', body);
      await reload();
    }

    Widget progress() => BusyButton(
      'Add progress comment',
      () async {
        final text = await askText(context, 'Progress comment', min: 2);
        if (text != null) await send('comments', {'comment': text});
      },
      icon: Icons.comment_outlined,
      outlined: true,
    );

    switch (session.role) {
      case 'student':
        final rated = (c['feedback'] as List).any(
          (f) => DateTime.parse(
            f['createdAt'],
          ).isAfter(DateTime.parse(c['openedAt'])),
        );
        return [
          if (status == 'Resolved')
            BusyButton('Yes, it is fixed', () async {
              if (await confirmDialog(context, 'Close this complaint?')) {
                await send('confirm', {'resolved': true});
              }
            }, icon: Icons.check_circle_outline),
          if (status == 'Resolved' || status == 'Closed')
            BusyButton(
              'Reopen complaint',
              () async {
                final text = await askText(
                  context,
                  'What is still wrong?',
                  min: 5,
                );
                if (text != null) {
                  await send('confirm', {'resolved': false, 'comment': text});
                }
              },
              icon: Icons.replay_rounded,
              outlined: true,
            ),
          if ((status == 'Resolved' || status == 'Closed') && !rated)
            BusyButton(
              'Give feedback',
              () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => FeedbackScreen(complaintId: id),
                  ),
                );
                await reload();
              },
              icon: Icons.star_outline_rounded,
              outlined: true,
            ),
        ];
      case 'staff':
        return [
          if (status == 'Assigned' || status == 'Reopened')
            BusyButton(
              'Start work',
              () => send('status', {'status': 'In Progress'}),
              icon: Icons.play_arrow_rounded,
            ),
          if (status == 'In Progress')
            BusyButton('Mark resolved', () async {
              final text = await askText(context, 'Resolution details', min: 5);
              if (text != null) {
                await send('status', {'status': 'Resolved', 'comment': text});
              }
            }, icon: Icons.task_alt_rounded),
          progress(),
        ];
      default:
        return [
          if (status == 'Submitted')
            BusyButton(
              'Mark under review',
              () => send('status', {'status': 'Under Review'}),
              icon: Icons.rate_review_outlined,
            ),
          if (status != 'Resolved' && status != 'Closed')
            BusyButton('Assign staff', () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AssignStaffScreen(complaint: c),
                ),
              );
              await reload();
            }, icon: Icons.person_add_alt_1),
          BusyButton(
            'Change category / priority',
            () async {
              await editTriage(context, c);
              await reload();
            },
            icon: Icons.tune_rounded,
            outlined: true,
          ),
          if (c['overdue'] == true && c['escalated'] != true)
            BusyButton(
              'Escalate',
              () async {
                if (await confirmDialog(
                  context,
                  'Escalate to High priority?',
                )) {
                  await send('escalate', {});
                }
              },
              icon: Icons.warning_amber_rounded,
              outlined: true,
            ),
          progress(),
        ];
    }
  }
}
