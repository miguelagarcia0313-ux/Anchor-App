import 'data/finance_expense.dart';

/// A subscription the app expects to charge again, worked out from the
/// user's past `subscriptions` expenses.
///
/// Finance only *detects* these. It doesn't know Tasks exists: the
/// dashboard passes them to `TasksModule.syncBillReminders()`, the same
/// way Health medications become dose reminders.
class RecurringBill {
  const RecurringBill({
    required this.id,
    required this.name,
    required this.amount,
    required this.lastChargedOn,
    required this.nextDueOn,
  });

  /// Stable id built from the merchant name, e.g. `bill-netflix`.
  final String id;

  /// Merchant name as shown on the most recent charge.
  final String name;

  /// Amount of the most recent charge (the best guess for the next one).
  final double amount;

  final DateTime lastChargedOn;

  /// Expected date of the next charge (calendar date, no time).
  final DateTime nextDueOn;
}

/// Finds the subscriptions that should get a "bill coming up" reminder.
///
/// Rules (kept simple on purpose, like the rest of Finance):
///   * only expenses whose category is `subscriptions` count (the
///     auto-category from the merchant dictionary, or the user's override);
///   * charges are grouped by merchant name, ignoring case and spacing;
///   * refunds (amount <= 0) and charges with no merchant name are skipped;
///   * the next charge is one month after the latest one;
///   * if that date has already passed, the subscription is treated as
///     cancelled (or late) and gets no reminder. This is how a cancelled
///     Netflix drops off the task list on its own.
///
/// [today] exists for tests; the app leaves it null.
List<RecurringBill> detectRecurringBills(
  List<FinanceExpense> expenses, {
  DateTime? today,
}) {
  final now = today ?? DateTime.now();
  final todayDate = DateTime(now.year, now.month, now.day);

  final latestByMerchant = <String, FinanceExpense>{};
  for (final expense in expenses) {
    if (expense.category != 'subscriptions') continue;
    if (expense.amount <= 0) continue;
    final key = _merchantKey(expense.merchantName);
    if (key.isEmpty) continue;
    final current = latestByMerchant[key];
    if (current == null || expense.date.isAfter(current.date)) {
      latestByMerchant[key] = expense;
    }
  }

  final bills = <RecurringBill>[];
  latestByMerchant.forEach((key, latest) {
    final lastCharged = DateTime(
      latest.date.year,
      latest.date.month,
      latest.date.day,
    );
    final nextDue = addOneMonth(lastCharged);
    if (nextDue.isBefore(todayDate)) return;
    bills.add(
      RecurringBill(
        id: 'bill-${key.replaceAll(' ', '-')}',
        name: latest.merchantName!.trim(),
        amount: latest.amount,
        lastChargedOn: lastCharged,
        nextDueOn: nextDue,
      ),
    );
  });

  bills.sort((a, b) => a.nextDueOn.compareTo(b.nextDueOn));
  return bills;
}

/// Same day next month, clamped to the month's last day
/// (Jan 31 -> Feb 28/29, not Mar 3 like `DateTime` overflow would give).
DateTime addOneMonth(DateTime date) {
  final year = date.month == 12 ? date.year + 1 : date.year;
  final month = date.month == 12 ? 1 : date.month + 1;
  final lastDayOfMonth = DateTime(year, month + 1, 0).day;
  final day = date.day > lastDayOfMonth ? lastDayOfMonth : date.day;
  return DateTime(year, month, day);
}

String _merchantKey(String? merchantName) {
  if (merchantName == null) return '';
  return merchantName
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
