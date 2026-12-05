/// Maximum allowed amount for a single manually entered expense.
///
/// MUST match firestore.rules (users/{uid}/expenses create rule):
///   request.resource.data.amount <= <100000>
/// If you change one, change the other, then redeploy the rules.
const double kMaxManualExpense = 100000; // set to your final cap

/// Maximum length of the optional note on a manual expense (stored as
/// `merchantName`).
///
/// MUST match firestore.rules (users/{uid}/expenses create rule):
///   request.resource.data.merchantName.size() <= 120
/// The app enforces it so the user gets clear feedback; the rule enforces
/// it for anything that skips the app.
const int kMaxExpenseNoteLength = 120;