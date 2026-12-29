import 'dart:math';

/// Built-in categories, troubleshooting tips, hazard filter, keyword
/// classification, and similarity matching ported from the Python backend so
/// the app runs entirely on Firebase without a separate server.
class LocalAI {
  static const List<String> defaultCategories = [
    'Hostel',
    'Classroom',
    'Laboratory',
    'Internet and Wi-Fi',
    'Electrical',
    'Plumbing',
    'Sanitation',
    'Transport',
    'Library',
    'Other',
  ];

  static const Set<String> _places = {
    'Hostel',
    'Classroom',
    'Laboratory',
    'Library',
  };

  static const Map<String, String> examples = {
    'Hostel':
        'hostel room bed cupboard warden mess food door lock window furniture',
    'Classroom':
        'classroom projector whiteboard bench desk lecture hall smart board speaker',
    'Laboratory':
        'lab laboratory computer system software equipment experiment microscope',
    'Internet and Wi-Fi':
        'wifi wi-fi internet network slow connection router lan signal',
    'Electrical':
        'electricity power fan light switch socket wiring short circuit bulb ac',
    'Plumbing':
        'water tap pipe leak leakage drain blocked flush washbasin tank',
    'Sanitation':
        'dirty garbage waste cleaning toilet smell hygiene mosquito dustbin',
    'Transport':
        'bus transport route driver pickup drop shuttle timing vehicle',
    'Library': 'library book librarian borrow return fine reading room journal',
  };

  static const Map<String, List<String>> tips = {
    'Internet and Wi-Fi': [
      'Turn Wi-Fi off and on again, or forget the network and reconnect.',
      'Check whether other students nearby have the same problem.',
      'Check whether it happens only in one room or building.',
    ],
    'Classroom': [
      'Check that the projector or device is switched on.',
      'Check that the HDMI/display cable is firmly connected and the right input is selected.',
      'If it continues, ask classroom support for help.',
    ],
    'Laboratory': [
      'Restart the computer or application once.',
      'Note the exact error message and the system number.',
      'Tell the lab in-charge; do not open or repair equipment yourself.',
    ],
    'Electrical': [
      'Check whether other rooms have power.',
      'Do not touch wiring, sockets or the fuse board.',
      'Register a complaint so an electrician can inspect it.',
    ],
    'Plumbing': [
      'Close the tap fully and keep belongings away from water.',
      'Do not try to open pipes or fittings.',
      'Register a complaint with the exact location.',
    ],
    'Sanitation': [
      'Note the exact location and since when the problem exists.',
      'Inform the floor housekeeping staff if they are available.',
    ],
    'Transport': [
      'Check the latest bus timing or route notice.',
      'Confirm your pickup point with the transport office.',
    ],
    'Library': [
      'Check your library account for due dates and fines.',
      'Ask the librarian at the help desk.',
    ],
    'Hostel': [
      'Check whether other rooms have the same problem.',
      'Inform the hostel warden with your room number.',
    ],
    'Other': ['Note what happened, where and when, then register a complaint.'],
  };

  static const String escalationReply =
      'This may be a safety or personal emergency, so I will not give '
      'troubleshooting steps. Move to a safe place and contact campus '
      'security, the warden or a doctor immediately. In India you can call '
      '112 for emergencies. Then register a complaint so staff have a '
      'written record.';

  static const Set<String> _stopWords = {
    'the',
    'is',
    'are',
    'my',
    'in',
    'on',
    'a',
    'an',
    'not',
    'and',
    'of',
    'to',
    'it',
    'working',
    'problem',
    'issue',
    'there',
    'no',
    'since',
  };

  static final RegExp _wordRe = RegExp(r'[a-z0-9]+');

  static final RegExp _hazardRe = RegExp(
    r'\b('
    r'fire|smoke|burning|spark\w*|electric(?:al)? shock|shocked|'
    r'short[- ]?circuit\w*|(?:exposed|naked|live) wire\w*|gas leak\w*|'
    r'injur\w*|bleeding|unconscious|faint\w*|medical emergency|'
    r'suicid\w*|kill (?:myself|me)|self[- ]?harm|harass\w*|ragg\w*|'
    r'assault\w*|threat\w*|violence|theft|stolen|snake|collapse\w*|electrocut\w*'
    r')\b',
    caseSensitive: false,
  );

  static final RegExp _highPriorityRe = RegExp(
    r'\b(urgent|emergency|flood\w*|exam)\b',
    caseSensitive: false,
  );

  static final RegExp _lowPriorityRe = RegExp(
    r'\b(suggestion|request|minor|whenever|would like)\b',
    caseSensitive: false,
  );

  static final RegExp _othersAffectedRe = RegExp(
    r'\b(other|everyone|all of|friends|whole)\b',
    caseSensitive: false,
  );

  static bool isHazard(String text) => _hazardRe.hasMatch(text);

  static Set<String> words(String text) {
    final normalized = text.toLowerCase().replaceAll('wi-fi', 'wifi');
    return _wordRe
        .allMatches(normalized)
        .map((m) => m.group(0)!)
        .where((w) => !_stopWords.contains(w))
        .toSet();
  }

  static String priority(String text) {
    final low = text.toLowerCase();
    if (isHazard(low) || _highPriorityRe.hasMatch(low)) return 'High';
    if (_lowPriorityRe.hasMatch(low)) return 'Low';
    return 'Medium';
  }

  static (String, double) _category(String text) {
    final tokens = words(text);
    final counts = <String, int>{};
    var total = 0;
    for (final entry in examples.entries) {
      final exWords = words(entry.value);
      final overlap = tokens.intersection(exWords).length;
      counts[entry.key] = overlap;
      total += overlap;
    }

    String best = examples.keys.first;
    var bestCount = -1;
    var bestIsFault = false;
    for (final entry in counts.entries) {
      final isFault = !_places.contains(entry.key);
      if (entry.value > bestCount ||
          (entry.value == bestCount && isFault && !bestIsFault)) {
        best = entry.key;
        bestCount = entry.value;
        bestIsFault = isFault;
      }
    }

    if (bestCount <= 0 || total == 0) return ('Other', 0.0);
    return (best, bestCount / total);
  }

  static Map<String, dynamic> classify(String text) {
    final (category, confidence) = _category(text);
    return {
      'category': category,
      'priority': priority(text),
      'confidence': double.parse(confidence.toStringAsFixed(2)),
      'method': 'keywords',
    };
  }

  static Map<String, dynamic> reply(List<Map<String, dynamic>> history) {
    final studentText = history
        .where((m) => m['role'] == 'user')
        .map((m) => '${m['content'] ?? ''}')
        .join(' ');
    final latest = history.isNotEmpty ? '${history.last['content'] ?? ''}' : '';
    final (category, _) = _category(studentText);

    if (isHazard(studentText)) {
      return {
        'reply': escalationReply,
        'category': category,
        'suggestions': <String>[],
        'escalate': true,
        'source': 'safety-rule',
      };
    }

    final categoryTips = tips[category] ?? tips['Other']!;
    final String answer;
    if (_othersAffectedRe.hasMatch(latest)) {
      answer =
          'Since others are affected too, this likely needs staff attention. '
          "Please tap 'Register Complaint'.";
    } else {
      final steps = categoryTips.map((t) => '- $t').join('\n');
      answer =
          'Please try these steps:\n$steps\n'
          'Is anyone else affected? Did this solve the problem?';
    }

    return {
      'reply': answer.substring(0, min(answer.length, 1500)),
      'category': category,
      'suggestions': List<String>.from(categoryTips),
      'escalate': false,
      'source': 'knowledge-base',
    };
  }

  static List<Map<String, dynamic>> similar(
    String text,
    List<Map<String, dynamic>> summaries, {
    int limit = 3,
  }) {
    if (summaries.isEmpty) return [];
    final query = words(text);
    if (query.isEmpty) return [];

    final scored = <(double, Map<String, dynamic>)>[];
    for (final item in summaries) {
      final candidate = words(
        '${item['title'] ?? ''}. ${item['description'] ?? ''}',
      );
      final union = query.union(candidate).length;
      final score = union == 0
          ? 0.0
          : query.intersection(candidate).length / union;
      if (score >= 0.15) {
        scored.add((score, item));
      }
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));

    return [
      for (final (score, c) in scored.take(limit))
        {
          'description': c['title'] ?? '',
          'category': c['category'] ?? 'Other',
          'status': c['status'] ?? 'Submitted',
          'resolution': c['resolutionNotes'] ?? '',
          'score': double.parse(score.toStringAsFixed(2)),
        },
    ];
  }
}
