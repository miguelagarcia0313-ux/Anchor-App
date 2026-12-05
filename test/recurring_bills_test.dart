import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:anchor_app/modules/finance/data/finance_expense.dart';
import 'package:anchor_app/modules/finance/recurring_bills.dart';
import 'package:anchor_app/modules/tasks/tasks_module.dart';

FinanceExpense _charge(
  String id,
  String merchant,
  double amount,
  DateTime date, {
  String category = 'subscriptions',
}) {
  return FinanceExpense(
    id: id,
    amount: amount,
    date: date,
    autoCategory: category,
    source: 'plaid',
    merchantName: merchant,
  );
}

void main() {
  final today = DateTime(2026, 12, 4);

  group('detectRecurringBills', () {
    test('next charge is one month after the latest charge', () {
      final bills = detectRecurringBills([
        _charge('1', 'Netflix', 15.49, DateTime(2026, 10, 12)),
        _charge('2', 'Netflix', 15.49, DateTime(2026, 11, 12)),
      ], today: today);

      expect(bills, hasLength(1));
      expect(bills.single.id, 'bill-netflix');
      expect(bills.single.nextDueOn, DateTime(2026, 12, 12));
      expect(bills.single.amount, 15.49);
    });

    test('groups merchant names ignoring case and spacing', () {
      final bills = detectRecurringBills([
        _charge('1', 'SPOTIFY', 11.99, DateTime(2026, 11, 20)),
        _charge('2', ' spotify ', 11.99, DateTime(2026, 11, 25)),
      ], today: today);

      expect(bills, hasLength(1));
      expect(bills.single.nextDueOn, DateTime(2026, 12, 25));
    });

    test('a subscription with no charge in over a month is dropped', () {
      final bills = detectRecurringBills([
        _charge('1', 'Hulu', 7.99, DateTime(2026, 10, 1)),
      ], today: today);

      expect(bills, isEmpty);
    });

    test('ignores other categories and refunds', () {
      final bills = detectRecurringBills([
        _charge('1', 'HEB', 80, DateTime(2026, 11, 30), category: 'groceries'),
        _charge('2', 'Netflix', -15.49, DateTime(2026, 11, 30)),
      ], today: today);

      expect(bills, isEmpty);
    });

    test('a user re-categorized expense counts as a subscription', () {
      final expense = FinanceExpense(
        id: '1',
        amount: 30,
        date: DateTime(2026, 11, 15),
        autoCategory: 'miscellaneous',
        userCategory: 'subscriptions',
        source: 'plaid',
        merchantName: 'Planet Fitness',
      );

      expect(detectRecurringBills([expense], today: today), hasLength(1));
    });

    test('addOneMonth clamps to the end of shorter months', () {
      expect(addOneMonth(DateTime(2026, 1, 31)), DateTime(2026, 2, 28));
      expect(addOneMonth(DateTime(2026, 12, 15)), DateTime(2027, 1, 15));
    });
  });

  testWidgets('bills become Tasks reminders and go away when cancelled', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final tasks = TasksModule(userId: 'bill-link-user');
    await tasks.ready;

    final dueOn = DateTime.now().add(const Duration(days: 5));
    final netflix = (
      billId: 'bill-netflix',
      name: 'Netflix',
      amount: 15.49,
      dueOn: dueOn,
    );

    await tasks.syncBillReminders([netflix]);
    // Syncing the same bill twice must not create a duplicate.
    await tasks.syncBillReminders([netflix]);

    await tester.pumpWidget(
      MaterialApp(home: Builder(builder: tasks.buildDetailView)),
    );
    await tester.pumpAndSettle();
    expect(find.text(r'Netflix bill - $15.49'), findsOneWidget);
    expect(find.textContaining('From Finance'), findsOneWidget);

    // Subscription cancelled: Finance stops reporting it.
    await tasks.syncBillReminders([]);
    await tester.pumpWidget(
      MaterialApp(home: Builder(builder: tasks.buildDetailView)),
    );
    await tester.pumpAndSettle();
    expect(find.text('No tasks or reminders yet!'), findsOneWidget);
  });
}
