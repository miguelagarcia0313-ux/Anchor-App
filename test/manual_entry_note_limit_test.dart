import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anchor_app/modules/finance/finance_limits.dart';
import 'package:anchor_app/modules/finance/manual_entry_form.dart';
import 'package:anchor_app/shared/trackable_entry.dart';

/// The 379-character note entered during the staff final review.
const _staffReviewNote =
    'alsdkfjal;skfj;aklsdfj;alskdjf;alsdkfj;alskfj;alskfjl;asdkfjl;askfj;'
    'alskdjfl;askdfjl;askjfl;akjf;laksjfl;askjfl;askdjfl;askdjf;lkasdjfl;'
    'asjkdfl;kasdjf;lkasjf;laskjf;klasjf;laksjfl;askjf;klasjf;laksfj;'
    'laskfjl;aksdfjl;aksfjl;aksjf;laksdjf;laksfj;laskjfl;aksjfl;kasjf;'
    'lavhklasfjhgvolaeruifghjoleruifghioauefgh;olasifhjgilaushfloaushglui'
    'ashfvlsdfhgliuserhgiluaerhfgioyuqawghfoiuwerfh';

/// Opens the form in a bottom sheet (it pops itself on save) and returns
/// a getter for whatever it submitted.
Future<TrackableEntry? Function()> _openForm(WidgetTester tester) async {
  TrackableEntry? submitted;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) =>
                  ManualEntryForm(onSubmit: (entry) => submitted = entry),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => submitted;
}

void main() {
  test('the staff review note really is over the limit', () {
    expect(_staffReviewNote.length, greaterThan(kMaxExpenseNoteLength));
  });

  testWidgets('a note longer than the limit is cut off at the limit', (
    tester,
  ) async {
    final submitted = await _openForm(tester);

    await tester.enterText(
      find.byKey(const Key('manual_entry_amount_field')),
      '25',
    );
    await tester.enterText(
      find.byKey(const Key('manual_entry_note_field')),
      _staffReviewNote,
    );
    await tester.pump();
    expect(find.text('$kMaxExpenseNoteLength/$kMaxExpenseNoteLength'),
        findsOneWidget);

    await tester.tap(find.byKey(const Key('manual_entry_save_button')));
    await tester.pumpAndSettle();

    expect(submitted(), isNotNull);
    expect(submitted()!.note, hasLength(kMaxExpenseNoteLength));
    expect(submitted()!.note, _staffReviewNote.substring(0, 120));
  });

  testWidgets('a note of only spaces is saved as no note', (tester) async {
    final submitted = await _openForm(tester);

    await tester.enterText(
      find.byKey(const Key('manual_entry_amount_field')),
      '25',
    );
    await tester.enterText(
      find.byKey(const Key('manual_entry_note_field')),
      '     ',
    );
    await tester.tap(find.byKey(const Key('manual_entry_save_button')));
    await tester.pumpAndSettle();

    expect(submitted(), isNotNull);
    expect(submitted()!.note, isNull);
  });
}
