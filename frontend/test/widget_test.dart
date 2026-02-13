import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frontend/main.dart';

void main() {
  testWidgets('App renders role selection screen', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: ClassPulseApp()),
    );

    expect(find.text('ClassPulse'), findsOneWidget);
    expect(find.text('I am the Professor'), findsOneWidget);
    expect(find.text('I am a Student'), findsOneWidget);
  });
}
