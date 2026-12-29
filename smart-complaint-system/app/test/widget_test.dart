import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_complaint/widgets.dart';

void main() {
  test('minLength rejects short input', () {
    expect(minLength(' a '), isNotNull);
    expect(minLength('CSE'), isNull);
  });

  testWidgets('status chip shows the status', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: StatusChip('In Progress'))),
    );
    expect(find.text('In Progress'), findsOneWidget);
  });
}
