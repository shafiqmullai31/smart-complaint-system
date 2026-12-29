import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';
import 'detail.dart';

Future<void> _push(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));

class StudentDashboard extends StatelessWidget {
  const StudentDashboard({super.key});

  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
    load: () => api.list('/complaints'),
    builder: (context, rows, reload) {
      int count(Set<String> s) =>
          rows.where((c) => s.contains(c['status'])).length;
      return [
        HeroBanner(
          badge: 'Student Portal',
          title: 'Hello, ${session.user['name']}',
          subtitle: 'Get instant troubleshooting help or track your complaints.',
          icon: Icons.school_rounded,
        ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            StatCard(
              'Total',
              rows.length,
              icon: Icons.receipt_long_rounded,
              color: AppColors.primary,
            ),
            StatCard(
              'Open',
              rows.length - count({'Resolved', 'Closed'}),
              icon: Icons.pending_actions_rounded,
              color: AppColors.warning,
            ),
            StatCard(
              'Waiting for you',
              count({'Resolved'}),
              icon: Icons.mark_chat_read_rounded,
              color: AppColors.success,
            ),
          ],
        ),
        const SectionHeader('Quick actions'),
        BusyButton('Ask the AI assistant', () async {
          await _push(
            context,
            Scaffold(
              appBar: AppBar(title: const Text('AI assistant')),
              body: const ChatScreen(),
            ),
          );
          await reload();
        }, icon: Icons.smart_toy_rounded),
        BusyButton(
          'Register a complaint directly',
          () async {
            await _push(context, const ComplaintFormScreen());
            await reload();
          },
          icon: Icons.add_circle_outline_rounded,
          outlined: true,
        ),
        SectionHeader(
          'Recent complaints',
          trailing: rows.isEmpty ? null : '${rows.length} total',
        ),
        if (rows.isEmpty)
          const Empty(
            'You have no complaints yet.\nTap "Ask the AI assistant" or register one directly.',
            icon: Icons.assignment_outlined,
          ),
        for (final c in rows.take(3))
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

class MyComplaintsScreen extends StatelessWidget {
  const MyComplaintsScreen({super.key});

  @override
  Widget build(BuildContext context) => Loader<List<Json>>(
    load: () => api.list('/complaints'),
    builder: (context, rows, reload) => [
      SectionHeader('My complaints', trailing: '${rows.length}'),
      if (rows.isEmpty)
        const Empty(
          'You have no complaints yet.',
          icon: Icons.list_alt_rounded,
        ),
      for (final c in rows)
        ComplaintCard(
          c,
          onTap: () async {
            await openComplaint(context, c['complaintId']);
            await reload();
          },
        ),
    ],
  );
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final input = TextEditingController();
  final messages = <(bool, String)>[];
  String? sessionId;
  String problem = '';
  Json? last;
  bool busy = false;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (text.length < 2 || busy) return;
    setState(() {
      busy = true;
      messages.add((true, text));
      input.clear();
    });
    try {
      final answer =
          await api.post('/ai/chat', {
                'message': text,
                if (sessionId != null) 'sessionId': sessionId,
              })
              as Json;
      if (!mounted) return;
      setState(() {
        if (problem.isEmpty) problem = text;
        sessionId = answer['sessionId'];
        last = answer;
        messages.add((false, answer['reply']));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        messages.removeLast();
        input.text = text;
      });
      toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void restart() => setState(() {
    messages.clear();
    sessionId = null;
    problem = '';
    last = null;
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: messages.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Icon(
                              Icons.smart_toy_rounded,
                              size: 34,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Help-Desk Assistant',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Describe your problem and I will suggest safe troubleshooting steps before you raise a ticket.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.muted,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              'Example: "My hostel Wi-Fi is not working."',
                              style: TextStyle(
                                color: AppColors.ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
                children: [
                  for (final (mine, text) in messages)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        mainAxisAlignment: mine
                            ? MainAxisAlignment.end
                            : MainAxisAlignment.start,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!mine) ...[
                            Container(
                              width: 32,
                              height: 32,
                              margin: const EdgeInsets.only(right: 8, top: 2),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.smart_toy_rounded,
                                size: 18,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                          Flexible(
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 460),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              decoration: BoxDecoration(
                                color: mine ? AppColors.primary : Colors.white,
                                borderRadius: BorderRadius.only(
                                  topLeft: const Radius.circular(16),
                                  topRight: const Radius.circular(16),
                                  bottomLeft: Radius.circular(mine ? 16 : 4),
                                  bottomRight: Radius.circular(mine ? 4 : 16),
                                ),
                                border: mine
                                    ? null
                                    : Border.all(color: AppColors.border),
                              ),
                              child: Text(
                                text,
                                style: TextStyle(
                                  color: mine ? Colors.white : AppColors.ink,
                                  fontSize: 14.2,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: LinearProgressIndicator(borderRadius: BorderRadius.all(Radius.circular(8))),
                    ),
                ],
              ),
      ),
      if (last != null)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: const BoxDecoration(
            color: Color(0xFFF1F5F9),
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => _push(
                  context,
                  SolutionScreen(
                    sessionId: sessionId!,
                    problem: problem,
                    answer: last!,
                  ),
                ),
                icon: const Icon(Icons.lightbulb_outline, size: 18),
                label: const Text('View solution / Not solved?'),
              ),
              TextButton.icon(
                onPressed: restart,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('New chat'),
              ),
            ],
          ),
        ),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: input,
                maxLength: 1000,
                onSubmitted: (_) => send(),
                decoration: InputDecoration(
                  hintText: 'Describe your issue...',
                  counterText: '',
                  fillColor: AppColors.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 46,
              height: 46,
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.primary,
                ),
                onPressed: busy ? null : send,
                icon: const Icon(Icons.send_rounded, size: 20),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class SolutionScreen extends StatelessWidget {
  const SolutionScreen({
    super.key,
    required this.sessionId,
    required this.problem,
    required this.answer,
  });
  final String sessionId;
  final String problem;
  final Json answer;

  @override
  Widget build(BuildContext context) {
    final escalate = answer['escalate'] == true;
    final accent = escalate ? AppColors.danger : AppColors.primary;
    final tipsList = answer['suggestions'] as List;

    return Scaffold(
      appBar: AppBar(title: const Text('Suggested solution')),
      body: Loader<List<Json>>(
        load: () async =>
            (await api.post('/ai/similar', {
                      'text': problem.length < 5 ? '$problem problem' : problem,
                    })
                    as List)
                .cast<Json>(),
        builder: (context, similar, _) => [
          Card(
            color: escalate ? const Color(0xFFFEF2F2) : const Color(0xFFEFF6FF),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: accent.withValues(alpha: 0.3)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        escalate
                            ? Icons.warning_amber_rounded
                            : Icons.auto_awesome_rounded,
                        color: accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          escalate
                              ? 'Safety Notice'
                              : 'Category: ${answer['category']}',
                          style: TextStyle(
                            color: accent,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '${answer['reply']}',
                    style: const TextStyle(color: AppColors.ink, height: 1.45),
                  ),
                ],
              ),
            ),
          ),
          if (tipsList.isNotEmpty) ...[
            const SectionHeader('Troubleshooting steps'),
            Card(
              child: Column(
                children: [
                  for (var i = 0; i < tipsList.length; i++)
                    ListTile(
                      leading: CircleAvatar(
                        radius: 14,
                        backgroundColor: AppColors.primary.withValues(
                          alpha: 0.12,
                        ),
                        child: Text(
                          '${i + 1}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      title: Text(
                        '${tipsList[i]}',
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (similar.isNotEmpty) ...[
            SectionHeader('Similar complaints', trailing: '${similar.length}'),
            for (final s in similar)
              Card(
                child: ListTile(
                  title: Text(
                    s['description'],
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${s['category']}\n'
                      '${(s['resolution'] as String).isEmpty ? 'No resolution yet' : 'Fixed by: ${s['resolution']}'}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        height: 1.35,
                      ),
                    ),
                  ),
                  isThreeLine: true,
                  trailing: StatusChip(s['status']),
                ),
              ),
          ],
          const SizedBox(height: 12),
          if (!escalate)
            BusyButton('Yes, my problem is solved', () async {
              final navigator = Navigator.of(context);
              await api.post('/ai/chat/$sessionId/result', {'resolved': true});
              if (context.mounted) toast(context, 'Great! No complaint needed.');
              navigator.pop();
            }, icon: Icons.check_circle_outline),
          BusyButton(
            'Register Complaint',
            () async {
              await api.post('/ai/chat/$sessionId/result', {'resolved': false});
              if (context.mounted) {
                await _push(
                  context,
                  ComplaintFormScreen(
                    sessionId: sessionId,
                    description: problem,
                  ),
                );
              }
            },
            icon: Icons.report_outlined,
            outlined: true,
          ),
        ],
      ),
    );
  }
}

class ComplaintFormScreen extends StatefulWidget {
  const ComplaintFormScreen({super.key, this.sessionId, this.description = ''});
  final String? sessionId;
  final String description;

  @override
  State<ComplaintFormScreen> createState() => _ComplaintFormScreenState();
}

class _ComplaintFormScreenState extends State<ComplaintFormScreen> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController();
  late final description = TextEditingController(text: widget.description);
  final location = TextEditingController();
  final block = TextEditingController();
  String? category;
  String? priority;
  List<String> categories = [];
  String? loadError;

  @override
  void initState() {
    super.initState();
    loadCategories();
  }

  Future<void> loadCategories() async {
    try {
      final rows = await api.list('/categories');
      if (!mounted) return;
      setState(() => categories = [for (final r in rows) r['name'] as String]);
      if (widget.description.length >= 5) await suggest();
    } catch (e) {
      if (mounted) setState(() => loadError = errorText(e));
    }
  }

  Future<void> suggest() async {
    final text = '${title.text} ${description.text}'.trim();
    if (text.length < 5) return toast(context, 'Describe the problem first');
    final guess = await api.post('/ai/classify', {'text': text}) as Json;
    if (!mounted) return;
    setState(() {
      category = guess['category'];
      priority = guess['priority'];
    });
  }

  @override
  void dispose() {
    for (final c in [title, description, location, block]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    final navigator = Navigator.of(context);
    final c =
        await api.post('/complaints', {
              'title': title.text.trim(),
              'description': description.text.trim(),
              'location': location.text.trim(),
              'block': block.text.trim(),
              'category': category,
              'priority': priority,
              'sessionId': widget.sessionId,
            })
            as Json;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        icon: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.success.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.check_circle_rounded,
            color: AppColors.success,
            size: 36,
          ),
        ),
        title: Text('${c['ticketNumber']} submitted'),
        content: Text(
          'Category: ${c['category']}\nPriority: ${c['priority']}',
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.muted, height: 1.5),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    navigator.popUntil((r) => r.isFirst);
  }

  Widget field(
    TextEditingController c,
    String label,
    int min,
    int max, {
    int lines = 1,
    IconData? icon,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: c,
      maxLines: lines,
      maxLength: max,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: icon == null ? null : Icon(icon),
      ),
      validator: (v) => minLength(v, min),
    ),
  );

  Widget dropdown(
    String label,
    String? value,
    List<String> items,
    ValueChanged<String?> onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label-$value-${items.length}'),
      initialValue: items.contains(value) ? value : null,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final i in items) DropdownMenuItem(value: i, child: Text(i)),
      ],
      onChanged: onChanged,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Register complaint')),
    body: Form(
      key: form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (loadError != null)
              Card(
                color: const Color(0xFFFEF2F2),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    loadError!,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
              ),
            const SectionHeader('Issue details'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    field(title, 'Title', 5, 120, icon: Icons.title_rounded),
                    field(
                      description,
                      'Description',
                      10,
                      2000,
                      lines: 4,
                      icon: Icons.description_outlined,
                    ),
                  ],
                ),
              ),
            ),
            const SectionHeader('Location'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    field(
                      location,
                      'Location (e.g. Hostel room 204)',
                      2,
                      120,
                      icon: Icons.location_on_outlined,
                    ),
                    field(
                      block,
                      'Block or department',
                      1,
                      80,
                      icon: Icons.apartment_rounded,
                    ),
                  ],
                ),
              ),
            ),
            const SectionHeader('Classification'),
            Card(
              color: const Color(0xFFF0F9FF),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: AppColors.accent.withValues(alpha: 0.3)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BusyButton(
                      'Suggest category and priority',
                      suggest,
                      icon: Icons.auto_awesome_rounded,
                      outlined: true,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Leave blank to let the AI decide. These are only suggestions.',
                      style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                    ),
                    const SizedBox(height: 12),
                    dropdown(
                      'Category',
                      category,
                      categories,
                      (v) => setState(() => category = v),
                    ),
                    dropdown('Priority', priority, const [
                      'Low',
                      'Medium',
                      'High',
                    ], (v) => setState(() => priority = v)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            BusyButton('Submit complaint', submit, icon: Icons.send_rounded),
          ],
        ),
      ),
    ),
  );
}

class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key, required this.complaintId});
  final String complaintId;

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  int rating = 0;
  bool resolved = true;
  String comment = '';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Feedback')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Text(
                  'How was the resolution?',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Tap a star to rate your experience',
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 1; i <= 5; i++)
                      IconButton(
                        onPressed: () => setState(() => rating = i),
                        icon: Icon(
                          i <= rating
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          color: Colors.amber.shade600,
                          size: 40,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Card(
          child: SwitchListTile(
            title: const Text(
              'The issue is actually resolved',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Turn off to reopen the complaint'),
            value: resolved,
            onChanged: (v) => setState(() => resolved = v),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              maxLines: 3,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'Comment',
                hintText: 'Share any additional details...',
              ),
              onChanged: (v) => comment = v,
            ),
          ),
        ),
        const SizedBox(height: 8),
        BusyButton('Submit feedback', () async {
          if (rating == 0) return toast(context, 'Choose a rating');
          final navigator = Navigator.of(context);
          await api.post('/complaints/${widget.complaintId}/feedback', {
            'rating': rating,
            'comment': comment,
            'isResolved': resolved,
          });
          navigator.pop();
        }, icon: Icons.send_rounded),
      ],
    ),
  );
}
