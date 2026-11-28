import 'package:anchor_app/shared/advice_service.dart';
import 'package:anchor_app/shared/module_advice_action.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdviceService implements AdviceService {
  _FakeAdviceService(this.response);

  final String response;
  int calls = 0;

  @override
  Future<String> getAdvice() async {
    calls++;
    return response;
  }
}

void main() {
  testWidgets('keeps each module response in its own dialog', (tester) async {
    final taskService = _FakeAdviceService('Prioritize the due task.');
    await tester.pumpWidget(_appBarFor('Tasks', taskService));

    await tester.tap(find.byKey(const Key('tasks_advice_button')));
    await tester.pumpAndSettle();

    expect(taskService.calls, 1);
    expect(find.text('Prioritize the due task.'), findsOneWidget);
    expect(find.byKey(const Key('tasks_advice_dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('tasks_advice_close_button')));
    await tester.pumpAndSettle();

    final nutritionService = _FakeAdviceService('Log a balanced meal.');
    await tester.pumpWidget(_appBarFor('Nutrition', nutritionService));

    expect(find.text('Prioritize the due task.'), findsNothing);
    await tester.tap(find.byKey(const Key('nutrition_advice_button')));
    await tester.pumpAndSettle();

    expect(nutritionService.calls, 1);
    expect(find.text('Log a balanced meal.'), findsOneWidget);
    expect(find.text('Prioritize the due task.'), findsNothing);
    expect(find.byKey(const Key('nutrition_advice_dialog')), findsOneWidget);
  });
}

Widget _appBarFor(String moduleName, AdviceService service) {
  return MaterialApp(
    home: Scaffold(
      appBar: AppBar(
        title: Text(moduleName),
        actions: [ModuleAdviceAction(moduleName: moduleName, service: service)],
      ),
    ),
  );
}
