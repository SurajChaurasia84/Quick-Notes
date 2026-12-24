import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes/main.dart';

void main() {
  testWidgets('App renders Notes and Tasks tabs', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text('Notes'), findsWidgets);
    expect(find.text('Tasks'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.task_alt_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Tasks'), findsWidgets);
  });
}
