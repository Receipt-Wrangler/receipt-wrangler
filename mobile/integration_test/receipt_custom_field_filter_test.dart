import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/groups/widgets/group_receipts_list.dart';
import 'package:receipt_wrangler_mobile/models/receipt-list-model.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter.dart';

import 'helpers/api.dart';
import 'helpers/form_actions.dart';
import 'helpers/login.dart';
import 'helpers/nav.dart';
import 'helpers/permission_fixtures.dart';
import 'helpers/platform_mocks.dart';
import 'helpers/pump.dart';
import 'helpers/receipt_custom_field_filter_actions.dart';
import 'helpers/receipt_filter_actions.dart';

/// End-to-end coverage for **custom field filtering**, against the real Go API.
///
/// The unit suite proves each condition through the real serializer, and the
/// widget suite drives the section, picker, editors and chip row against a
/// mocked `ReceiptApi`. Neither can prove the part most likely to break: that
/// the Go side **accepts** each type's encoding and narrows real rows by it.
/// The server validates every condition against the field's stored type, so a
/// wrong shape is a 400 on the whole list rather than an ignored condition
/// (see the root CLAUDE.md > "Custom Field Filtering").
///
/// **Seed set** (one fixture group, five custom fields, three receipts). The
/// fields are install-wide, so each name carries a per-test stamp.
///
/// | | project (TEXT) | dept (SELECT) | mileage (CURRENCY) | visit (DATE) | billable (BOOLEAN) |
/// |---|---|---|---|---|---|
/// | alpha   | `north-…` | Sales       | 42.50  | today (UTC) | Yes |
/// | bravo   | `south-…` | Engineering | 150.00 | 2024-04-02  | No  |
/// | charlie | -- | -- | -- | -- | -- |
///
/// Charlie carries no values at all, which is what lets the "No" case pin that
/// a missing value never matches -- not even `EQUALS false`.
///
/// **Visit is seeded relative to today**, because `WITHIN_CURRENT_MONTH` is
/// pinned server-side to the current month in the app zone (UTC by default),
/// so a fixed date would drift out of it. The runner must be UTC, as the
/// sibling filter specs already require.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    if (Platform.isLinux) {
      installLinuxDesktopMocks();
    }
  });

  testWidgets('a text condition narrows the list, and its chip removes it',
      (tester) async {
    final seed = await _seedAndEnterGroup(tester);

    await openFilterScreen(tester);
    await pumpUntilFound(tester, customFieldSection());
    await addCustomFieldCondition(tester,
        customFieldId: seed.projectId, fieldName: seed.projectName);

    // TEXT offers CONTAINS first, and it is preselected.
    await tester.enterText(
        find.byKey(const ValueKey('custom-field-filter-text')),
        'north-${seed.stamp}');
    await drainFrames(tester);
    await applyCustomFieldEditor(tester, seed.projectId);
    await applyFilter(tester);

    // Absence first: every row is on screen before the filter runs, so the
    // match alone would pass without a round trip.
    await pumpUntilGone(tester, receiptRow(seed.bravo));
    await pumpUntilFound(tester, receiptRow(seed.alpha));
    expect(receiptRow(seed.charlie), findsNothing);
    expect(customFieldChip(seed.projectId), findsOneWidget);
    expect(matchCount('1 receipt matches'), findsOneWidget,
        reason: 'the count is the server\'s total for the filtered set');
    expect(filterBadge('1'), findsOneWidget);

    // The chip's X is a single-field write: one refetch, without it.
    await settleTap(
      tester,
      find.descendant(
          of: customFieldChip(seed.projectId),
          matching: find.byIcon(Icons.close)),
    );
    await pumpUntilFound(tester, receiptRow(seed.charlie));
    expect(receiptRow(seed.alpha), findsOneWidget);
    expect(receiptRow(seed.bravo), findsOneWidget);
    expect(customFieldChip(seed.projectId), findsNothing);
    expect(filterBadge('1'), findsNothing);
  });

  testWidgets(
      'select, currency range, date and Yes/No conditions combine, '
      'and Clear filters drops them all', (tester) async {
    final seed = await _seedAndEnterGroup(tester);

    await openFilterScreen(tester);
    await pumpUntilFound(tester, customFieldSection());

    // SELECT: CONTAINS over option ids is the only operation.
    await addCustomFieldCondition(tester,
        customFieldId: seed.deptId, fieldName: seed.deptName);
    await settleTap(tester, customFieldOption(seed.salesOptionId));
    await applyCustomFieldEditor(tester, seed.deptId);

    // CURRENCY: BETWEEN goes out as a sorted pair of numbers.
    await addCustomFieldCondition(tester,
        customFieldId: seed.mileageId, fieldName: seed.mileageName);
    await settleTap(tester, customFieldOperationChip('BETWEEN'));
    await pumpUntilFound(tester, formField('valueEnd'));
    await drainFrames(tester);
    // CurrencyTextFieldController reads keystrokes as cents, so the full cents
    // form is required: '20' would enter 0.20.
    await tester.enterText(formField('valueStart'), '20.00');
    await drainFrames(tester);
    await tester.enterText(formField('valueEnd'), '60.00');
    await drainFrames(tester);
    await applyCustomFieldEditor(tester, seed.mileageId);

    // DATE: a bare yyyy-MM-dd, built from the picked day's parts.
    await addCustomFieldCondition(tester,
        customFieldId: seed.visitId, fieldName: seed.visitName);
    await settleTap(tester, customFieldOperationChip('GREATER_THAN'));
    await settleTap(
        tester, find.byKey(const ValueKey('custom-field-filter-date')));
    await pickSingleDate(tester, '01/01/2025');
    await applyCustomFieldEditor(tester, seed.visitId);

    // BOOLEAN: EQUALS is the only operation.
    await addCustomFieldCondition(tester,
        customFieldId: seed.billableId, fieldName: seed.billableName);
    await settleTap(
        tester, find.byKey(const ValueKey('custom-field-filter-boolean-yes')));
    await applyCustomFieldEditor(tester, seed.billableId);

    await applyFilter(tester);

    await pumpUntilGone(tester, receiptRow(seed.bravo));
    await pumpUntilFound(tester, receiptRow(seed.alpha));
    expect(receiptRow(seed.charlie), findsNothing,
        reason: 'a receipt with no value never matches');
    expect(matchCount('1 receipt matches'), findsOneWidget);
    expect(filterBadge('4'), findsOneWidget);
    for (final id in [
      seed.deptId,
      seed.mileageId,
      seed.visitId,
      seed.billableId,
    ]) {
      expect(customFieldChip(id), findsOneWidget);
    }

    await settleTap(tester, clearFiltersButton());
    await pumpUntilFound(tester, receiptRow(seed.charlie));
    expect(receiptRow(seed.bravo), findsOneWidget);
    expect(receiptRow(seed.alpha), findsOneWidget);
    expect(find.byKey(const ValueKey('receipt-active-filter-bar')),
        findsNothing,
        reason: 'the chip row collapses once nothing is applied');
    expect(filterBadge('4'), findsNothing);
  });

  testWidgets('"No" matches a false value, never a missing one',
      (tester) async {
    final seed = await _seedAndEnterGroup(tester);

    await openFilterScreen(tester);
    await pumpUntilFound(tester, customFieldSection());
    await addCustomFieldCondition(tester,
        customFieldId: seed.billableId, fieldName: seed.billableName);
    await settleTap(
        tester, find.byKey(const ValueKey('custom-field-filter-boolean-no')));
    await applyCustomFieldEditor(tester, seed.billableId);
    await applyFilter(tester);

    await pumpUntilGone(tester, receiptRow(seed.alpha));
    await pumpUntilFound(tester, receiptRow(seed.bravo));
    expect(
      receiptRow(seed.charlie),
      findsNothing,
      reason: 'false must reach the server as a value -- dropped as falsy, the '
          'condition would vanish and every row would match',
    );
    expect(matchCount('1 receipt matches'), findsOneWidget);
  });

  testWidgets('"This month" on a date field sends no value and still narrows',
      (tester) async {
    final seed = await _seedAndEnterGroup(tester);

    await openFilterScreen(tester);
    await pumpUntilFound(tester, customFieldSection());
    await addCustomFieldCondition(tester,
        customFieldId: seed.visitId, fieldName: seed.visitName);
    await settleTap(tester, customFieldOperationChip('WITHIN_CURRENT_MONTH'));
    await pumpUntilFound(
        tester,
        find.byKey(
            const ValueKey('custom-field-filter-within-current-month-note')));
    await applyCustomFieldEditor(tester, seed.visitId);
    await applyFilter(tester);

    await pumpUntilGone(tester, receiptRow(seed.bravo));
    await pumpUntilFound(tester, receiptRow(seed.alpha));
    expect(receiptRow(seed.charlie), findsNothing);
    expect(matchCount('1 receipt matches'), findsOneWidget);
  });

  testWidgets('a condition on a field deleted elsewhere is dropped',
      (tester) async {
    final seed = await _seedAndEnterGroup(tester);

    await openFilterScreen(tester);
    await pumpUntilFound(tester, customFieldSection());
    await addCustomFieldCondition(tester,
        customFieldId: seed.projectId, fieldName: seed.projectName);
    // Matches both seeded values, so only charlie (no value) drops out.
    await tester.enterText(
        find.byKey(const ValueKey('custom-field-filter-text')), seed.stamp);
    await drainFrames(tester);
    await applyCustomFieldEditor(tester, seed.projectId);
    await applyFilter(tester);

    await pumpUntilGone(tester, receiptRow(seed.charlie));
    expect(customFieldChip(seed.projectId), findsOneWidget);

    // An administrator deletes the field while the condition is applied.
    await deleteCustomField(seed.projectId, jwt: seed.jwt);

    // Opening the filter screen reloads the catalog, and a successful load
    // reconciles the applied filter against it: the row goes, and the list
    // refetches without the condition.
    //
    // Wait for the row itself to go. The catalog loaded on the first open still
    // lists the field, so the screen opens ready with its row and Add already
    // showing -- neither says the reload has landed.
    await openFilterScreen(tester);
    await pumpUntilFound(tester, customFieldSection());
    await pumpUntilGone(tester, customFieldRow(seed.projectId));
    await settleTap(tester, find.byKey(const ValueKey('receipt-filter-close')));
    await pumpUntilGone(tester, addFilterButton());

    await pumpUntilFound(tester, receiptRow(seed.charlie));
    expect(receiptRow(seed.alpha), findsOneWidget);
    expect(receiptRow(seed.bravo), findsOneWidget);
    expect(customFieldChip(seed.projectId), findsNothing);
    expect(filterBadge('1'), findsNothing);
  });

  testWidgets(
      'without app.custom-fields.read there is no section, and a custom '
      'condition is never sent', (tester) async {
    final seed = await _seedAndEnterGroup(tester, canFilterCustomFields: false);

    await openFilterScreen(tester);
    expect(customFieldSection(), findsNothing,
        reason: 'the section is hidden for a user who cannot read the catalog');
    await settleTap(tester, find.byKey(const ValueKey('receipt-filter-close')));
    await pumpUntilGone(tester, addFilterButton());

    // A condition can still be sitting on the model, e.g. applied before the
    // permission was revoked and an AppData refresh landed. Sending it would
    // 403 the whole list, so the request builder must strip it. Applied
    // together with a built-in condition, so the list visibly refetches.
    final context = tester.element(find.byType(GroupReceiptsList));
    Provider.of<ReceiptListModel>(context, listen: false).setFilter(
      {
        'name': ReceiptFilterCondition(
          operation: api.FilterOperation.CONTAINS,
          value: seed.alpha,
        ),
      },
      true,
      groupId: seed.groupId.toString(),
      customFields: {
        seed.projectId: CustomFieldFilterCondition(
          customFieldId: seed.projectId,
          type: api.CustomFieldType.TEXT,
          operation: api.FilterOperation.CONTAINS,
          value: 'south-${seed.stamp}',
        ),
      },
    );

    // Were the custom condition sent, the list would 403 and alpha -- which
    // the condition would also have excluded -- could never come back.
    await pumpUntilGone(tester, receiptRow(seed.bravo));
    await pumpUntilFound(tester, receiptRow(seed.alpha));
    expect(matchCount('1 receipt matches'), findsOneWidget);
    expect(filterBadge('1'), findsOneWidget,
        reason: 'only the built-in condition counts');
    expect(customFieldChip(seed.projectId), findsNothing);
  });
}

// ---------------------------------------------------------------------------
// Seeding
// ---------------------------------------------------------------------------

class _Seed {
  _Seed({
    required this.jwt,
    required this.stamp,
    required this.groupId,
    required this.projectId,
    required this.deptId,
    required this.mileageId,
    required this.visitId,
    required this.billableId,
    required this.salesOptionId,
    required this.alpha,
    required this.bravo,
    required this.charlie,
  });

  final String jwt;
  final String stamp;
  final int groupId;
  final int projectId;
  final int deptId;
  final int mileageId;
  final int visitId;
  final int billableId;
  final int salesOptionId;
  final String alpha;
  final String bravo;
  final String charlie;

  String get projectName => _fieldName(stamp, 'project');
  String get deptName => _fieldName(stamp, 'dept');
  String get mileageName => _fieldName(stamp, 'mileage');
  String get visitName => _fieldName(stamp, 'visit');
  String get billableName => _fieldName(stamp, 'billable');
}

String _fieldName(String stamp, String suffix) => 'e2e-cff-$stamp-$suffix';

/// Seeds the fields and receipts described in this file's header, logs in as
/// the fixture group's member and opens the receipts list with all three rows
/// on screen.
///
/// [canFilterCustomFields] false provisions the member with Legacy User minus
/// `app.custom-fields.read`.
Future<_Seed> _seedAndEnterGroup(
  WidgetTester tester, {
  bool canFilterCustomFields = true,
}) async {
  // One admin JWT for every write AND for our own teardowns; see
  // receipt_filter_test.dart for why teardowns must not log in again.
  final jwt = await apiLogin();
  final stamp = DateTime.now().microsecondsSinceEpoch.toString();

  Future<int> createField(
    String suffix,
    String type, {
    List<String> options = const [],
  }) async {
    final field = await createCustomField(
      jwt: jwt,
      name: _fieldName(stamp, suffix),
      type: type,
      options: options,
    );
    final id = field['id'] as int;
    // Registered BEFORE the fixture group, so LIFO runs it AFTER the group's
    // cascade has deleted the receipts holding this field's values.
    addTearDown(() async => deleteCustomField(id, jwt: jwt));
    return id;
  }

  final projectId = await createField('project', 'TEXT');
  final deptId = await createField(
    'dept',
    'SELECT',
    options: ['Engineering', 'Sales'],
  );
  final mileageId = await createField('mileage', 'CURRENCY');
  final visitId = await createField('visit', 'DATE');
  final billableId = await createField('billable', 'BOOLEAN');

  final dept = await getCustomField(deptId, jwt: jwt);
  int optionId(String value) => ((dept['options'] as List?) ?? const [])
      .cast<Map<String, dynamic>>()
      .firstWhere((option) => option['value'] == value)['id'] as int;

  final fixture = canFilterCustomFields
      ? await provisionPermUser(roleName: 'Legacy Editor')
      : await provisionUserWithoutAppPermission(
          'app.custom-fields.read',
          groupRoleName: 'Legacy Editor',
        );
  final groupId = fixture.groupId!;

  final alpha = 'e2e-cff-$stamp-alpha';
  final bravo = 'e2e-cff-$stamp-bravo';
  final charlie = 'e2e-cff-$stamp-charlie';

  final now = DateTime.now().toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  final today = '${now.year}-${two(now.month)}-${two(now.day)}T00:00:00Z';

  // No per-receipt teardown: DELETE /group/{id} cascades its receipts.
  await createReceipt(
    groupId: groupId,
    paidByUserId: fixture.userId,
    jwt: jwt,
    name: alpha,
    customFields: [
      {'customFieldId': projectId, 'stringValue': 'north-$stamp'},
      {'customFieldId': deptId, 'selectValue': optionId('Sales')},
      {'customFieldId': mileageId, 'currencyValue': '42.50'},
      {'customFieldId': visitId, 'dateValue': today},
      {'customFieldId': billableId, 'booleanValue': true},
    ],
  );
  await createReceipt(
    groupId: groupId,
    paidByUserId: fixture.userId,
    jwt: jwt,
    name: bravo,
    customFields: [
      {'customFieldId': projectId, 'stringValue': 'south-$stamp'},
      {'customFieldId': deptId, 'selectValue': optionId('Engineering')},
      {'customFieldId': mileageId, 'currencyValue': '150.00'},
      {'customFieldId': visitId, 'dateValue': '2024-04-02T00:00:00Z'},
      {'customFieldId': billableId, 'booleanValue': false},
    ],
  );
  await createReceipt(
    groupId: groupId,
    paidByUserId: fixture.userId,
    jwt: jwt,
    name: charlie,
  );

  await loginAs(
    tester,
    username: fixture.username,
    password: fixture.password,
  );
  await openGroupReceipts(tester, fixture.groupName!, alpha);
  await pumpUntilFound(tester, receiptRow(charlie));

  return _Seed(
    jwt: jwt,
    stamp: stamp,
    groupId: groupId,
    projectId: projectId,
    deptId: deptId,
    mileageId: mileageId,
    visitId: visitId,
    billableId: billableId,
    salesOptionId: optionId('Sales'),
    alpha: alpha,
    bravo: bravo,
    charlie: charlie,
  );
}
