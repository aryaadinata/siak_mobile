import 'package:flutter_test/flutter_test.dart';
import 'package:siak_mobile/main.dart';

void main() {
  testWidgets('SiakMobileApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const SiakMobileApp());
    expect(find.text('SIAKAD Mobile'), findsOneWidget);
  });
}
