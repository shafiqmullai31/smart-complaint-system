import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';
import 'local_ai.dart';

typedef Json = Map<String, dynamic>;

const _firstTicket = 1001;
const _overdueHours = {'High': 24, 'Medium': 72, 'Low': 168};
const _openStatuses = {
  'Submitted',
  'Under Review',
  'Assigned',
  'In Progress',
  'Reopened',
};
const _assignable = {
  'Submitted',
  'Under Review',
  'Assigned',
  'In Progress',
  'Reopened',
};
const _staffMoves = {
  'Assigned': {'In Progress'},
  'Reopened': {'In Progress'},
  'In Progress': {'Resolved'},
};
const _priorities = {'Low', 'Medium', 'High'};

class ApiException implements Exception {
  ApiException(this.message, [this.status = 0]);
  final String message;
  final int status;

  @override
  String toString() => message;
}

/// Firebase-only backend layer: keeps the exact route interface used by every
/// screen, executing directly against Cloud Firestore and Firebase Auth.
class Api {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final Random _random = Random.secure();

  Future<dynamic> get(String path) => _run('GET', path);
  Future<dynamic> post(String path, [Json? body]) => _run('POST', path, body);
  Future<dynamic> patch(String path, Json body) => _run('PATCH', path, body);
  Future<dynamic> put(String path, Json body) => _run('PUT', path, body);

  Future<List<Json>> list(String path) async =>
      (await get(path) as List).cast<Json>();

  Future<dynamic> _run(String method, String path, [Json? body]) async {
    try {
      return await _dispatch(method, path, body ?? const {});
    } on ApiException {
      rethrow;
    } on FirebaseAuthException catch (e) {
      throw ApiException(e.message ?? e.code, 400);
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        throw ApiException(
          'Permission denied. Make sure you published firebase/firestore.rules '
          'in your Firebase Console.',
          403,
        );
      }
      throw ApiException(e.message ?? 'Database error (${e.code})', 500);
    }
  }

  String _now() => DateTime.now().toUtc().toIso8601String();

  String _newId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  String _str(Json body, String key, {int min = 0, int max = 2000}) {
    final value = (body[key] as String? ?? '').trim();
    if (value.length < min) {
      throw ApiException('$key: enter at least $min characters', 400);
    }
    if (value.length > max) {
      throw ApiException('$key: must be at most $max characters', 400);
    }
    return value;
  }

  String? _optStr(Json body, String key) {
    final raw = body[key];
    if (raw == null) return null;
    final value = '$raw'.trim();
    return value.isEmpty ? null : value;
  }

  User _requireAuth() {
    final current = _auth.currentUser;
    if (current == null) throw ApiException('Please sign in first', 401);
    return current;
  }

  Future<Json> _currentUser() async {
    final current = _requireAuth();
    final snap = await _db.collection('users').doc(current.uid).get();
    if (!snap.exists) throw ApiException('Profile not found', 404);
    final user = Map<String, dynamic>.from(snap.data()!);
    if (user['role'] == 'staff') {
      final staffSnap = await _db.collection('staff').doc(current.uid).get();
      if (staffSnap.exists && staffSnap.data()?['active'] == false) {
        throw ApiException('Your account has been disabled', 403);
      }
    }
    return user;
  }

  void _requireRole(Json user, Set<String> roles) {
    if (!roles.contains(user['role'])) {
      throw ApiException('You do not have permission for this action', 403);
    }
  }

  Future<List<Json>> _categories({bool includeInactive = false}) async {
    final merged = <String, Json>{
      for (final name in LocalAI.defaultCategories)
        name: {'name': name, 'active': true},
    };
    final snap = await _db.collection('categories').get();
    for (final doc in snap.docs) {
      final data = doc.data();
      final name = data['name'] as String? ?? doc.id;
      merged[name] = {'name': name, 'active': data['active'] != false};
    }
    return [
      for (final item in merged.values)
        if (includeInactive || item['active'] == true) item,
    ];
  }

  Future<void> _checkCategory(String name) async {
    final valid = {
      for (final c in await _categories()) c['name'] as String,
    };
    if (!valid.contains(name)) {
      throw ApiException('Unknown or inactive category', 400);
    }
  }

  Json _decorate(Json complaint) {
    final openedAt = DateTime.parse(complaint['openedAt'] as String);
    final limitHours = _overdueHours[complaint['priority']] ?? 72;
    final age = DateTime.now().toUtc().difference(openedAt);
    final overdue =
        _openStatuses.contains(complaint['status']) &&
        age > Duration(hours: limitHours);
    return {...complaint, 'overdue': overdue};
  }

  Future<Json> _getFor(Json user, String cid) async {
    final snap = await _db.collection('complaints').doc(cid).get();
    if (!snap.exists) throw ApiException('Complaint not found', 404);
    final complaint = Map<String, dynamic>.from(snap.data()!);
    final role = user['role'];
    final allowed =
        role == 'admin' ||
        (role == 'student' && complaint['studentId'] == user['userId']) ||
        (role == 'staff' && complaint['assignedStaffId'] == user['userId']);
    if (!allowed) throw ApiException('Complaint not found', 404);
    return complaint;
  }

  Json _summaryFields(Json complaint) => {
    'title': complaint['title'] ?? '',
    'description': complaint['description'] ?? '',
    'category': complaint['category'] ?? 'Other',
    'status': complaint['status'] ?? 'Submitted',
    'resolutionNotes': complaint['resolutionNotes'] ?? '',
    'createdAt': complaint['createdAt'] ?? _now(),
  };

  void _addHistory(
    WriteBatch batch,
    String cid,
    String? oldStatus,
    String newStatus,
    Json user, [
    String comment = '',
  ]) {
    final hid = _newId();
    batch.set(
      _db.collection('complaints').doc(cid).collection('history').doc(hid),
      {
        'historyId': hid,
        'complaintId': cid,
        'oldStatus': oldStatus,
        'newStatus': newStatus,
        'updatedBy': user['userId'],
        'updatedByName': user['name'],
        'comment': comment,
        'timestamp': _now(),
      },
    );
  }

  void _addNotification(
    WriteBatch batch,
    String userId,
    String title,
    String message,
    String complaintId,
  ) {
    final nid = _newId();
    batch.set(_db.collection('notifications').doc(nid), {
      'notificationId': nid,
      'userId': userId,
      'title': title,
      'message': message,
      'complaintId': complaintId,
      'isRead': false,
      'createdAt': _now(),
    });
  }

  Future<int> _nextTicketNumber() {
    final ref = _db.collection('counters').doc('tickets');
    return _db.runTransaction<int>((tx) async {
      final snap = await tx.get(ref);
      final current = snap.exists
          ? ((snap.data()?['last'] as num?)?.toInt() ?? (_firstTicket - 1))
          : (_firstTicket - 1);
      final next = current + 1;
      tx.set(ref, {'last': next});
      return next;
    });
  }

  Future<void> _reopen(
    WriteBatch batch,
    Json student,
    Json complaint,
    String comment,
  ) async {
    final now = _now();
    final cid = complaint['complaintId'] as String;
    final changes = <String, dynamic>{
      'status': 'Reopened',
      'openedAt': now,
      'resolvedAt': null,
      'escalated': false,
      'updatedAt': now,
    };
    final oldStatus = complaint['status'] as String;
    complaint.addAll(changes);
    batch.update(_db.collection('complaints').doc(cid), changes);
    batch.set(
      _db.collection('complaint_summaries').doc(cid),
      _summaryFields(complaint),
    );
    _addHistory(batch, cid, oldStatus, 'Reopened', student, comment);

    final admins = await _db
        .collection('users')
        .where('role', isEqualTo: 'admin')
        .get();
    final targets = <String>{
      for (final doc in admins.docs)
        doc.data()['userId'] as String? ?? doc.id,
      if (complaint['assignedStaffId'] is String &&
          (complaint['assignedStaffId'] as String).isNotEmpty)
        complaint['assignedStaffId'] as String,
    };
    for (final uid in targets) {
      _addNotification(
        batch,
        uid,
        'Complaint reopened',
        '${complaint['ticketNumber']} was reopened.',
        cid,
      );
    }
  }

  Future<String> _createStaffAuthUser(String email, String password) async {
    const appName = 'staff_creator';
    FirebaseApp? existing;
    for (final app in Firebase.apps) {
      if (app.name == appName) {
        existing = app;
        break;
      }
    }
    final secondary =
        existing ??
        await Firebase.initializeApp(
          name: appName,
          options: DefaultFirebaseOptions.currentPlatform,
        );
    final secondaryAuth = FirebaseAuth.instanceFor(app: secondary);
    try {
      final credential = await secondaryAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      final uid = credential.user?.uid;
      if (uid == null) {
        throw ApiException('Could not create staff account', 500);
      }
      return uid;
    } finally {
      await secondaryAuth.signOut();
      if (existing == null) await secondary.delete();
    }
  }

  Future<dynamic> _dispatch(String method, String path, Json body) async {
    final segments = path
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .toList();

    // ---- profile ----------------------------------------------------------
    if (method == 'GET' && path == '/me') {
      return _currentUser();
    }

    if (method == 'POST' && path == '/auth/register') {
      final current = _requireAuth();
      final userRef = _db.collection('users').doc(current.uid);
      if ((await userRef.get()).exists) {
        throw ApiException('Profile already exists', 409);
      }
      final user = <String, dynamic>{
        'userId': current.uid,
        'email': current.email ?? '',
        'role': 'student',
        'name': _str(body, 'name', min: 2, max: 80),
        'department': _str(body, 'department', min: 2, max: 80),
        'studentId': _str(body, 'studentId', min: 2, max: 40),
        'createdAt': _now(),
      };
      await userRef.set(user);
      return user;
    }

    // ---- AI ---------------------------------------------------------------
    if (method == 'POST' && path == '/ai/chat') {
      final user = await _currentUser();
      _requireRole(user, {'student'});
      final message = _str(body, 'message', min: 2, max: 1000);
      final existingId = _optStr(body, 'sessionId');

      final String sid;
      final Json session;
      if (existingId != null) {
        final snap = await _db.collection('chat_sessions').doc(existingId).get();
        if (!snap.exists || snap.data()?['userId'] != user['userId']) {
          throw ApiException('Chat session not found', 404);
        }
        sid = existingId;
        session = Map<String, dynamic>.from(snap.data()!);
      } else {
        sid = _newId();
        session = {
          'sessionId': sid,
          'userId': user['userId'],
          'messages': <dynamic>[],
          'problemDescription': message,
          'suggestedSolutions': <String>[],
          'isResolved': null,
          'createdAt': _now(),
        };
      }

      final messages = [
        for (final m in (session['messages'] as List? ?? const []))
          Map<String, dynamic>.from(m as Map),
        <String, dynamic>{'role': 'user', 'content': message},
      ];
      final trimmed = messages.length > 30
          ? messages.sublist(messages.length - 30)
          : messages;
      final answer = LocalAI.reply(trimmed);
      trimmed.add({'role': 'assistant', 'content': answer['reply']});
      session['messages'] = trimmed;
      session['suggestedSolutions'] = answer['suggestions'];
      await _db.collection('chat_sessions').doc(sid).set(session);
      return {...answer, 'sessionId': sid};
    }

    if (method == 'POST' &&
        segments.length == 4 &&
        segments[0] == 'ai' &&
        segments[1] == 'chat' &&
        segments[3] == 'result') {
      final user = await _currentUser();
      _requireRole(user, {'student'});
      final sid = segments[2];
      final ref = _db.collection('chat_sessions').doc(sid);
      final snap = await ref.get();
      if (!snap.exists || snap.data()?['userId'] != user['userId']) {
        throw ApiException('Chat session not found', 404);
      }
      await ref.update({'isResolved': body['resolved'] == true});
      return {'ok': true};
    }

    if (method == 'POST' && path == '/ai/classify') {
      await _currentUser();
      final text = _str(body, 'text', min: 5, max: 2000);
      final result = LocalAI.classify(text);
      final activeNames = {
        for (final c in await _categories()) c['name'] as String,
      };
      if (!activeNames.contains(result['category'])) {
        result['category'] = 'Other';
      }
      return result;
    }

    if (method == 'POST' && path == '/ai/similar') {
      await _currentUser();
      final text = _str(body, 'text', min: 5, max: 2000);
      final snap = await _db.collection('complaint_summaries').get();
      final summaries = [
        for (final doc in snap.docs) Map<String, dynamic>.from(doc.data()),
      ];
      return LocalAI.similar(text, summaries);
    }

    // ---- categories -------------------------------------------------------
    if (method == 'GET' && path == '/categories') {
      final user = await _currentUser();
      return _categories(includeInactive: user['role'] == 'admin');
    }

    // ---- complaints -------------------------------------------------------
    if (method == 'GET' && path == '/complaints') {
      final user = await _currentUser();
      Query<Map<String, dynamic>> query = _db.collection('complaints');
      if (user['role'] == 'student') {
        query = query.where('studentId', isEqualTo: user['userId']);
      } else if (user['role'] == 'staff') {
        query = query.where('assignedStaffId', isEqualTo: user['userId']);
      }
      final snap = await query.get();
      final rows = [
        for (final doc in snap.docs)
          _decorate(Map<String, dynamic>.from(doc.data())),
      ];
      rows.sort(
        (a, b) =>
            (b['createdAt'] as String).compareTo(a['createdAt'] as String),
      );
      return rows;
    }

    if (method == 'POST' && path == '/complaints') {
      final student = await _currentUser();
      _requireRole(student, {'student'});

      final title = _str(body, 'title', min: 5, max: 120);
      final description = _str(body, 'description', min: 10, max: 2000);
      final location = _str(body, 'location', min: 2, max: 120);
      final block = _str(body, 'block', min: 1, max: 80);
      final guess = LocalAI.classify('$title. $description');
      final category = _optStr(body, 'category') ?? guess['category'] as String;
      await _checkCategory(category);

      final requestedPriority = _optStr(body, 'priority');
      if (requestedPriority != null && !_priorities.contains(requestedPriority)) {
        throw ApiException('Invalid priority', 400);
      }
      var priority = requestedPriority ?? guess['priority'] as String;
      if (guess['priority'] == 'High') priority = 'High';

      List<dynamic> suggestedSolutions = const [];
      final sessionId = _optStr(body, 'sessionId');
      if (sessionId != null) {
        final sSnap = await _db
            .collection('chat_sessions')
            .doc(sessionId)
            .get();
        if (!sSnap.exists || sSnap.data()?['userId'] != student['userId']) {
          throw ApiException('Chat session not found', 404);
        }
        suggestedSolutions =
            List<dynamic>.from(sSnap.data()?['suggestedSolutions'] as List? ?? []);
      }

      final cid = _newId();
      final now = _now();
      final ticket = 'CMP${await _nextTicketNumber()}';
      final complaint = <String, dynamic>{
        'complaintId': cid,
        'ticketNumber': ticket,
        'studentId': student['userId'],
        'studentName': student['name'],
        'title': title,
        'description': description,
        'location': location,
        'block': block,
        'category': category,
        'priority': priority,
        'aiCategory': guess['category'],
        'aiPriority': guess['priority'],
        'status': 'Submitted',
        'assignedStaffId': null,
        'assignedStaffName': null,
        'aiSuggestedSolution': suggestedSolutions,
        'resolutionNotes': '',
        'escalated': false,
        'createdAt': now,
        'openedAt': now,
        'updatedAt': now,
        'resolvedAt': null,
      };

      final batch = _db.batch();
      batch.set(_db.collection('complaints').doc(cid), complaint);
      batch.set(
        _db.collection('complaint_summaries').doc(cid),
        _summaryFields(complaint),
      );
      _addHistory(batch, cid, null, 'Submitted', student);
      _addNotification(
        batch,
        student['userId'] as String,
        'Complaint submitted',
        '$ticket was registered.',
        cid,
      );
      await batch.commit();
      return _decorate(complaint);
    }

    if (method == 'GET' &&
        segments.length == 2 &&
        segments[0] == 'complaints') {
      final user = await _currentUser();
      final cid = segments[1];
      final complaint = _decorate(await _getFor(user, cid));

      final historySnap = await _db
          .collection('complaints')
          .doc(cid)
          .collection('history')
          .get();
      final history = [
        for (final doc in historySnap.docs)
          Map<String, dynamic>.from(doc.data()),
      ]..sort(
          (a, b) =>
              (a['timestamp'] as String).compareTo(b['timestamp'] as String),
        );

      Query<Map<String, dynamic>> feedbackQuery = _db
          .collection('feedback')
          .where('complaintId', isEqualTo: cid);
      if (user['role'] == 'student') {
        feedbackQuery = feedbackQuery.where(
          'studentId',
          isEqualTo: user['userId'],
        );
      } else if (user['role'] == 'staff') {
        feedbackQuery = feedbackQuery.where(
          'staffId',
          isEqualTo: user['userId'],
        );
      }
      final feedbackSnap = await feedbackQuery.get();
      final feedback = [
        for (final doc in feedbackSnap.docs)
          Map<String, dynamic>.from(doc.data()),
      ];
      return {...complaint, 'history': history, 'feedback': feedback};
    }

    if (method == 'PATCH' &&
        segments.length == 3 &&
        segments[0] == 'complaints' &&
        segments[2] == 'triage') {
      final user = await _currentUser();
      _requireRole(user, {'admin'});
      final cid = segments[1];
      final complaint = await _getFor(user, cid);
      final changes = <String, dynamic>{};
      final category = _optStr(body, 'category');
      final priority = _optStr(body, 'priority');
      if (category != null) {
        await _checkCategory(category);
        changes['category'] = category;
      }
      if (priority != null) {
        if (!_priorities.contains(priority)) {
          throw ApiException('Invalid priority', 400);
        }
        changes['priority'] = priority;
      }
      if (changes.isNotEmpty) {
        changes['updatedAt'] = _now();
        complaint.addAll(changes);
        final note = changes.entries
            .where((e) => e.key != 'updatedAt')
            .map((e) => '${e.key} set to ${e.value}')
            .join(', ');
        final batch = _db.batch();
        batch.update(_db.collection('complaints').doc(cid), changes);
        batch.set(
          _db.collection('complaint_summaries').doc(cid),
          _summaryFields(complaint),
        );
        final status = complaint['status'] as String;
        _addHistory(batch, cid, status, status, user, note);
        await batch.commit();
      }
      return _decorate(complaint);
    }

    if (method == 'POST' &&
        segments.length == 3 &&
        segments[0] == 'complaints' &&
        segments[2] == 'assign') {
      final user = await _currentUser();
      _requireRole(user, {'admin'});
      final cid = segments[1];
      final complaint = await _getFor(user, cid);
      final currentStatus = complaint['status'] as String;
      if (!_assignable.contains(currentStatus)) {
        throw ApiException('A $currentStatus complaint cannot be assigned', 409);
      }
      final staffId = _str(body, 'staffId', min: 1, max: 128);
      final staffSnap = await _db.collection('staff').doc(staffId).get();
      if (!staffSnap.exists || staffSnap.data()?['active'] != true) {
        throw ApiException('Choose an active staff member', 400);
      }
      final staffName = staffSnap.data()!['name'] as String;
      final comment = _str(body, 'comment', max: 500);
      final changes = <String, dynamic>{
        'status': 'Assigned',
        'assignedStaffId': staffId,
        'assignedStaffName': staffName,
        'updatedAt': _now(),
      };
      complaint.addAll(changes);
      final batch = _db.batch();
      batch.update(_db.collection('complaints').doc(cid), changes);
      batch.set(
        _db.collection('complaint_summaries').doc(cid),
        _summaryFields(complaint),
      );
      _addHistory(
        batch,
        cid,
        currentStatus,
        'Assigned',
        user,
        comment.isNotEmpty ? comment : 'Assigned to $staffName',
      );
      _addNotification(
        batch,
        complaint['studentId'] as String,
        'Complaint assigned',
        '${complaint['ticketNumber']} was assigned to $staffName.',
        cid,
      );
      _addNotification(
        batch,
        staffId,
        'New assignment',
        '${complaint['ticketNumber']}: ${complaint['title']}',
        cid,
      );
      await batch.commit();
      return _decorate(complaint);
    }

    if (method == 'POST' &&
        segments.length == 3 &&
        segments[0] == 'complaints' &&
        segments[2] == 'status') {
      final user = await _currentUser();
      _requireRole(user, {'staff', 'admin'});
      final cid = segments[1];
      final complaint = await _getFor(user, cid);
      final current = complaint['status'] as String;
      final next = _str(body, 'status', min: 1, max: 40);
      final comment = _str(body, 'comment', max: 1000);

      final allowed = user['role'] == 'admin'
          ? (current == 'Submitted' && next == 'Under Review')
          : (_staffMoves[current]?.contains(next) ?? false);
      if (!allowed) {
        throw ApiException('Cannot change $current to $next', 409);
      }

      final now = _now();
      final changes = <String, dynamic>{'status': next, 'updatedAt': now};
      if (next == 'Resolved') {
        if (comment.length < 5) {
          throw ApiException(
            'Enter resolution details (at least 5 characters)',
            400,
          );
        }
        changes['resolutionNotes'] = comment;
        changes['resolvedAt'] = now;
      }
      complaint.addAll(changes);
      final batch = _db.batch();
      batch.update(_db.collection('complaints').doc(cid), changes);
      batch.set(
        _db.collection('complaint_summaries').doc(cid),
        _summaryFields(complaint),
      );
      _addHistory(batch, cid, current, next, user, comment);
      final title = next == 'Resolved' ? 'Complaint resolved' : 'Status updated';
      var message = '${complaint['ticketNumber']} is now $next.';
      if (comment.isNotEmpty) message += ' Note: $comment';
      _addNotification(
        batch,
        complaint['studentId'] as String,
        title,
        message,
        cid,
      );
      await batch.commit();
      return _decorate(complaint);
    }

    if (method == 'POST' &&
        segments.length == 3 &&
        segments[0] == 'complaints' &&
        segments[2] == 'comments') {
      final user = await _currentUser();
      _requireRole(user, {'staff', 'admin'});
      final cid = segments[1];
      final complaint = await _getFor(user, cid);
      final comment = _str(body, 'comment', min: 2, max: 1000);
      final now = _now();
      final status = complaint['status'] as String;
      complaint['updatedAt'] = now;
      final batch = _db.batch();
      batch.update(_db.collection('complaints').doc(cid), {'updatedAt': now});
      _addHistory(batch, cid, status, status, user, comment);
      _addNotification(
        batch,
        complaint['studentId'] as String,
        'New update',
        '${complaint['ticketNumber']}: $comment',
        cid,
      );
      await batch.commit();
      return _decorate(complaint);
    }

    if (method == 'POST' &&
        segments.length == 3 &&
        segments[0] == 'complaints' &&
        segments[2] == 'confirm') {
      final user = await _currentUser();
      _requireRole(user, {'student'});
      final cid = segments[1];
      final complaint = await _getFor(user, cid);
      final status = complaint['status'] as String;
      final resolved = body['resolved'] == true;
      final comment = _str(body, 'comment', max: 1000);
      final batch = _db.batch();

      if (resolved && status == 'Resolved') {
        final changes = {'status': 'Closed', 'updatedAt': _now()};
        complaint.addAll(changes);
        batch.update(_db.collection('complaints').doc(cid), changes);
        batch.set(
          _db.collection('complaint_summaries').doc(cid),
          _summaryFields(complaint),
        );
        _addHistory(
          batch,
          cid,
          status,
          'Closed',
          user,
          comment.isNotEmpty ? comment : 'Confirmed by student',
        );
      } else if (!resolved && (status == 'Resolved' || status == 'Closed')) {
        await _reopen(
          batch,
          user,
          complaint,
          comment.isNotEmpty ? comment : 'Issue still unresolved',
        );
      } else {
        throw ApiException(
          'Not possible while the complaint is $status',
          409,
        );
      }
      await batch.commit();
      return _decorate(complaint);
    }

    if (method == 'POST' &&
        segments.length == 3 &&
        segments[0] == 'complaints' &&
        segments[2] == 'feedback') {
      final user = await _currentUser();
      _requireRole(user, {'student'});
      final cid = segments[1];
      final complaint = await _getFor(user, cid);
      final status = complaint['status'] as String;
      if (status != 'Resolved' && status != 'Closed') {
        throw ApiException('Feedback is allowed after resolution', 409);
      }
      final rating = (body['rating'] as num?)?.toInt() ?? 0;
      if (rating < 1 || rating > 5) {
        throw ApiException('Choose a rating between 1 and 5', 400);
      }
      final comment = _str(body, 'comment', max: 1000);
      final isResolved = body['isResolved'] == true;
      final fid =
          '${cid}_${complaint['openedAt']}'.replaceAll(RegExp(r'[:+]'), '-');
      final fRef = _db.collection('feedback').doc(fid);
      if ((await fRef.get()).exists) {
        throw ApiException('Feedback already submitted', 409);
      }

      final record = <String, dynamic>{
        'feedbackId': fid,
        'complaintId': cid,
        'studentId': user['userId'],
        'staffId': complaint['assignedStaffId'],
        'rating': rating,
        'comment': comment,
        'isResolved': isResolved,
        'createdAt': _now(),
      };
      final batch = _db.batch();
      batch.set(fRef, record);
      if (!isResolved) {
        await _reopen(
          batch,
          user,
          complaint,
          comment.isNotEmpty ? comment : 'Marked unresolved in feedback',
        );
      } else if (status == 'Resolved') {
        final changes = {'status': 'Closed', 'updatedAt': _now()};
        complaint.addAll(changes);
        batch.update(_db.collection('complaints').doc(cid), changes);
        batch.set(
          _db.collection('complaint_summaries').doc(cid),
          _summaryFields(complaint),
        );
        _addHistory(
          batch,
          cid,
          status,
          'Closed',
          user,
          'Confirmed in feedback',
        );
      }
      await batch.commit();
      return record;
    }

    if (method == 'POST' &&
        segments.length == 3 &&
        segments[0] == 'complaints' &&
        segments[2] == 'escalate') {
      final user = await _currentUser();
      _requireRole(user, {'admin'});
      final cid = segments[1];
      final complaint = await _getFor(user, cid);
      if (_decorate(complaint)['overdue'] != true) {
        throw ApiException('Only overdue complaints can be escalated', 409);
      }
      if (complaint['escalated'] == true) {
        throw ApiException('Already escalated', 409);
      }
      final changes = {
        'escalated': true,
        'priority': 'High',
        'updatedAt': _now(),
      };
      complaint.addAll(changes);
      final batch = _db.batch();
      batch.update(_db.collection('complaints').doc(cid), changes);
      final status = complaint['status'] as String;
      _addHistory(batch, cid, status, status, user, 'Escalated as overdue');
      for (final target in [
        complaint['assignedStaffId'],
        complaint['studentId'],
      ]) {
        if (target is String && target.isNotEmpty) {
          _addNotification(
            batch,
            target,
            'Complaint escalated',
            '${complaint['ticketNumber']} was escalated.',
            cid,
          );
        }
      }
      await batch.commit();
      return _decorate(complaint);
    }

    // ---- notifications ----------------------------------------------------
    if (method == 'GET' && path == '/notifications') {
      final user = await _currentUser();
      final snap = await _db
          .collection('notifications')
          .where('userId', isEqualTo: user['userId'])
          .get();
      final rows = [
        for (final doc in snap.docs) Map<String, dynamic>.from(doc.data()),
      ]..sort(
          (a, b) =>
              (b['createdAt'] as String).compareTo(a['createdAt'] as String),
        );
      return rows.take(100).toList();
    }

    if (method == 'POST' &&
        segments.length == 3 &&
        segments[0] == 'notifications' &&
        segments[2] == 'read') {
      final user = await _currentUser();
      final ref = _db.collection('notifications').doc(segments[1]);
      final snap = await ref.get();
      if (!snap.exists || snap.data()?['userId'] != user['userId']) {
        throw ApiException('Notification not found', 404);
      }
      await ref.update({'isRead': true});
      return {'ok': true};
    }

    // ---- administration ---------------------------------------------------
    if (method == 'GET' && path == '/admin/users') {
      final user = await _currentUser();
      _requireRole(user, {'admin'});
      final snap = await _db.collection('users').get();
      return [
        for (final doc in snap.docs) Map<String, dynamic>.from(doc.data()),
      ]..sort(
          (a, b) => '${a['name']}'.toLowerCase().compareTo(
            '${b['name']}'.toLowerCase(),
          ),
        );
    }

    if (method == 'GET' && path == '/admin/staff') {
      final user = await _currentUser();
      _requireRole(user, {'admin'});
      final snap = await _db.collection('staff').get();
      return [
        for (final doc in snap.docs) Map<String, dynamic>.from(doc.data()),
      ]..sort(
          (a, b) => '${a['name']}'.toLowerCase().compareTo(
            '${b['name']}'.toLowerCase(),
          ),
        );
    }

    if (method == 'POST' && path == '/admin/staff') {
      final user = await _currentUser();
      _requireRole(user, {'admin'});
      final name = _str(body, 'name', min: 2, max: 80);
      final email = _str(body, 'email', min: 5, max: 120);
      final password = _str(body, 'password', min: 8, max: 64);
      final department = _str(body, 'department', min: 2, max: 80);
      final assignedCategories = [
        for (final c in (body['assignedCategories'] as List? ?? const []))
          '$c',
      ];
      final valid = {
        for (final c in await _categories()) c['name'] as String,
      };
      final unknown = assignedCategories.where((c) => !valid.contains(c));
      if (unknown.isNotEmpty) {
        throw ApiException('Unknown categories: ${unknown.join(', ')}', 400);
      }

      final uid = await _createStaffAuthUser(email, password);
      final record = <String, dynamic>{
        'staffId': uid,
        'name': name,
        'email': email,
        'department': department,
        'assignedCategories': assignedCategories,
        'active': true,
      };
      final batch = _db.batch();
      batch.set(_db.collection('staff').doc(uid), record);
      batch.set(_db.collection('users').doc(uid), {
        'userId': uid,
        'name': name,
        'email': email,
        'role': 'staff',
        'department': department,
        'createdAt': _now(),
      });
      await batch.commit();
      return record;
    }

    if (method == 'PATCH' &&
        segments.length == 3 &&
        segments[0] == 'admin' &&
        segments[1] == 'staff') {
      final user = await _currentUser();
      _requireRole(user, {'admin'});
      final uid = segments[2];
      final ref = _db.collection('staff').doc(uid);
      final snap = await ref.get();
      if (!snap.exists) throw ApiException('Staff member not found', 404);
      final changes = <String, dynamic>{};
      if (body.containsKey('department') && body['department'] != null) {
        changes['department'] = _str(body, 'department', min: 2, max: 80);
      }
      if (body.containsKey('assignedCategories') &&
          body['assignedCategories'] != null) {
        final cats = [
          for (final c in (body['assignedCategories'] as List)) '$c',
        ];
        final valid = {
          for (final c in await _categories()) c['name'] as String,
        };
        final unknown = cats.where((c) => !valid.contains(c));
        if (unknown.isNotEmpty) {
          throw ApiException('Unknown categories: ${unknown.join(', ')}', 400);
        }
        changes['assignedCategories'] = cats;
      }
      if (body.containsKey('active') && body['active'] != null) {
        changes['active'] = body['active'] == true;
      }
      if (changes.isNotEmpty) {
        final batch = _db.batch();
        batch.update(ref, changes);
        if (changes.containsKey('department')) {
          batch.update(_db.collection('users').doc(uid), {
            'department': changes['department'],
          });
        }
        await batch.commit();
      }
      final updated = await ref.get();
      return Map<String, dynamic>.from(updated.data()!);
    }

    if (method == 'PUT' && path == '/admin/categories') {
      final user = await _currentUser();
      _requireRole(user, {'admin'});
      final name = _str(body, 'name', min: 2, max: 50);
      final active = body['active'] != false;
      if (name.contains('/')) {
        throw ApiException("Category names cannot contain '/'", 400);
      }
      if (name == 'Other' && !active) {
        throw ApiException("'Other' cannot be disabled", 400);
      }
      final data = {'name': name, 'active': active};
      await _db.collection('categories').doc(name).set(data);
      return data;
    }

    if (method == 'GET' && path == '/admin/analytics') {
      final user = await _currentUser();
      _requireRole(user, {'admin'});
      final complaintsSnap = await _db.collection('complaints').get();
      final feedbackSnap = await _db.collection('feedback').get();
      final rows = [
        for (final doc in complaintsSnap.docs)
          _decorate(Map<String, dynamic>.from(doc.data())),
      ];
      final feedback = [
        for (final doc in feedbackSnap.docs)
          Map<String, dynamic>.from(doc.data()),
      ];

      Map<String, int> countBy(String key) {
        final counts = <String, int>{};
        for (final row in rows) {
          final value = '${row[key] ?? 'Other'}';
          counts[value] = (counts[value] ?? 0) + 1;
        }
        final sorted = counts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        return {for (final e in sorted) e.key: e.value};
      }

      final hours = <double>[];
      final workload = <String, int>{};
      for (final c in rows) {
        if (c['resolvedAt'] is String) {
          final diff = DateTime.parse(
            c['resolvedAt'] as String,
          ).difference(DateTime.parse(c['createdAt'] as String));
          hours.add(diff.inSeconds / 3600.0);
        }
        final staffName = c['assignedStaffName'];
        if (staffName is String &&
            staffName.isNotEmpty &&
            _openStatuses.contains(c['status'])) {
          workload[staffName] = (workload[staffName] ?? 0) + 1;
        }
      }

      final byStatus = countBy('status');
      final ratings = [
        for (final f in feedback)
          if (f['rating'] is num) (f['rating'] as num).toDouble(),
      ];

      return {
        'total': rows.length,
        'new': byStatus['Submitted'] ?? 0,
        'pending': rows.where((c) => _openStatuses.contains(c['status'])).length,
        'assigned': byStatus['Assigned'] ?? 0,
        'inProgress': byStatus['In Progress'] ?? 0,
        'resolved': (byStatus['Resolved'] ?? 0) + (byStatus['Closed'] ?? 0),
        'reopened': byStatus['Reopened'] ?? 0,
        'overdue': rows.where((c) => c['overdue'] == true).length,
        'byStatus': byStatus,
        'byCategory': countBy('category'),
        'staffWorkload': workload,
        'averageResolutionHours': hours.isEmpty
            ? null
            : double.parse(
                (hours.reduce((a, b) => a + b) / hours.length).toStringAsFixed(1),
              ),
        'averageRating': ratings.isEmpty
            ? null
            : double.parse(
                (ratings.reduce((a, b) => a + b) / ratings.length)
                    .toStringAsFixed(1),
              ),
        'ratingCount': ratings.length,
      };
    }

    throw ApiException('Unknown route: $method $path', 404);
  }
}

final api = Api();
