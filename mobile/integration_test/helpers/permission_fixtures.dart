import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'api.dart';
import 'env.dart';

/// Admin-API fixtures for the permission-gating e2e specs.
///
/// The permission gates (`receipt_edit_popup_menu.dart`, `receipt_list_item.dart`,
/// `group_activity_list_item.dart`, `receipt_entry_availability.dart`) read the caller's
/// *group-scoped* permissions, so to exercise them we need a logged-in user whose
/// group membership/role we control.
///
/// We provision a **fresh, uniquely-named user per spec** rather than reusing the
/// shared `e2e-user`: that account accumulates group memberships across runs
/// (other specs add it to groups and don't always clean up), which would poison
/// the "held in any group" add-menu fallback and the "user in no group" negative
/// case. A brand-new user is deterministically a member of zero groups until a
/// fixture adds it to exactly one.
///
/// All provisioning runs over the admin API (`e2e-admin` holds every app
/// permission and becomes Legacy Owner of any group it creates). Everything is
/// torn down via `addTearDown`.
class PermFixture {
  PermFixture({
    required this.username,
    required this.password,
    required this.userId,
    required this.displayName,
    this.groupId,
    this.groupName,
    this.receiptId,
    this.receiptName,
  });

  /// Credentials for the provisioned user — pass to
  /// `loginAs(tester, username: f.username, password: f.password)`.
  final String username;
  final String password;
  final int userId;

  /// The name the user dropdowns (paid-by, charged-to) render for this user.
  /// Carried here rather than derived in a spec because the fixture is the only
  /// thing that knows it — the `users.dart` lookup helpers only cover the two
  /// fixed `E2E_*` accounts.
  final String displayName;

  /// The fixture group the user belongs to (null when provisioned with no group,
  /// e.g. the "user in no group" add-menu negative case).
  final int? groupId;
  final String? groupName;

  /// A receipt seeded into [groupId] (null unless `withReceipt: true`).
  final int? receiptId;
  final String? receiptName;
}

const _password = 'perm-user-password';

Map<String, String> _jsonAuth(String jwt) => {
      'Content-Type': 'application/json',
      'Cookie': 'jwt=$jwt',
    };

Map<String, String> _auth(String jwt) => {'Cookie': 'jwt=$jwt'};

String _unique() => DateTime.now().microsecondsSinceEpoch.toString();

/// Fetches the full `RoleView` map for the system role [name] within [scope]
/// (`APP` or `GROUP`) via `GET /role`.
Future<Map<String, dynamic>> _findRole(
  String name,
  String scope, {
  required String jwt,
}) async {
  final res = await http
      .get(Uri.parse('${E2eEnv.baseUrl}/role'), headers: _auth(jwt))
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('GET /role failed: HTTP ${res.statusCode}: ${res.body}');
  }
  final roles = (jsonDecode(res.body) as List).cast<Map<String, dynamic>>();
  return roles.firstWhere(
    (r) => r['name'] == name && r['scope'] == scope,
    orElse: () => throw StateError(
      'No $scope role named "$name". Available: '
      '${roles.where((r) => r['scope'] == scope).map((r) => r['name']).toList()}',
    ),
  );
}

/// Resolves the id of a system role by [name] within [scope] (`APP` or `GROUP`)
/// via `GET /role`.
Future<int> _roleIdByName(String name, String scope, {required String jwt}) async =>
    (await _findRole(name, scope, jwt: jwt))['id'] as int;

/// Returns the permission strings held by the system role [name] within [scope].
/// Used by the negative-permission specs to derive a "Legacy role minus one
/// permission" set — the custom role is then identical to the Legacy baseline
/// except the single permission under test (robust against registry drift).
Future<List<String>> rolePermissionsByName(
  String name,
  String scope, {
  required String jwt,
}) async =>
    ((await _findRole(name, scope, jwt: jwt))['permissions'] as List)
        .cast<String>();

/// Resolves the id of a system group role by name (e.g. "Legacy Viewer",
/// "Legacy Editor", "Legacy Owner") via `GET /role`.
Future<int> groupRoleIdByName(String name, {required String jwt}) =>
    _roleIdByName(name, 'GROUP', jwt: jwt);

/// Resolves the id of a system app role by name (e.g. "Legacy User",
/// "Legacy Admin") via `GET /role`.
Future<int> appRoleIdByName(String name, {required String jwt}) =>
    _roleIdByName(name, 'APP', jwt: jwt);

/// Resolves a user's id by username via `GET /user/` (admin only).
Future<int> userIdByUsername(String username, {required String jwt}) async {
  final res = await http
      .get(Uri.parse('${E2eEnv.baseUrl}/user/'), headers: _auth(jwt))
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('GET /user/ failed: HTTP ${res.statusCode}: ${res.body}');
  }
  final users = (jsonDecode(res.body) as List).cast<Map<String, dynamic>>();
  final match = users.firstWhere(
    (u) => u['username'] == username,
    orElse: () =>
        throw StateError('No user with username "$username" in GET /user/'),
  );
  return match['id'] as int;
}

/// Creates a regular account and returns its id. The admin create endpoint
/// requires an `appRoleId`; [appRoleId] assigns a specific app role (e.g. a
/// custom one minus a permission), defaulting to Legacy User (the default app
/// role, which carries no group permissions — the user only gets the group
/// permissions a fixture grants it).
Future<int> createUser({
  required String username,
  required String password,
  required String displayName,
  required String jwt,
  int? appRoleId,
}) async {
  final resolvedAppRoleId =
      appRoleId ?? await appRoleIdByName('Legacy User', jwt: jwt);
  final res = await http
      .post(
        Uri.parse('${E2eEnv.baseUrl}/user/'),
        headers: _jsonAuth(jwt),
        body: jsonEncode({
          'username': username,
          'password': password,
          'displayName': displayName,
          'appRoleId': resolvedAppRoleId,
          'isDummyUser': false,
        }),
      )
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('createUser($username) failed: '
        'HTTP ${res.statusCode}: ${res.body}');
  }
  return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as int;
}

/// Creates a custom role via `POST /role/` and returns its id. [scope] is `APP`
/// or `GROUP`; every entry in [permissions] must belong to that scope (validated
/// server-side against the registry). Used by the negative-permission specs to
/// mint a role mirroring a Legacy role minus the single permission under test.
Future<int> createRole({
  required String name,
  required String scope,
  required List<String> permissions,
  required String jwt,
  String description = 'e2e custom role',
  bool includeOwnPaidReceipts = false,
  List<int> paidByUserGrants = const [],
  bool requireReceiptComment = false,
  bool requireReceiptImage = false,
}) async {
  final body = <String, dynamic>{
    'name': name,
    'description': description,
    'scope': scope,
    'permissions': permissions,
  };
  // Group-role paid-by visibility (group scope only; empty/false = unrestricted,
  // i.e. members see every payer's receipts). Mirrors the desktop createRole
  // `paidByOwn` / `paidByUsers` options. Only sent when restricting, so APP-role
  // creates are unaffected.
  if (includeOwnPaidReceipts || paidByUserGrants.isNotEmpty) {
    body['includeOwnPaidReceipts'] = includeOwnPaidReceipts;
    body['paidByUserGrants'] = paidByUserGrants;
  }
  // Role-required receipt fields (group scope only; the server rejects them on
  // an APP role). Only sent when set, so every existing caller's body is
  // unchanged.
  if (requireReceiptComment || requireReceiptImage) {
    body['requireReceiptComment'] = requireReceiptComment;
    body['requireReceiptImage'] = requireReceiptImage;
  }
  final res = await http
      .post(
        Uri.parse('${E2eEnv.baseUrl}/role/'),
        headers: _jsonAuth(jwt),
        body: jsonEncode(body),
      )
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('createRole($name) failed: '
        'HTTP ${res.statusCode}: ${res.body}');
  }
  return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as int;
}

/// Best-effort `DELETE /role/{roleId}?scope=…`. The backend refuses to delete an
/// *assigned* role, so this must run only after the user/group that reference it
/// are gone — see the teardown ordering in [provisionUserWithoutAppPermission] /
/// [provisionGroupMemberWithoutPermission]. Swallows errors like [deleteUser].
Future<void> deleteRole(
  int roleId, {
  required String scope,
  required String jwt,
}) async {
  try {
    await http
        .delete(
          Uri.parse('${E2eEnv.baseUrl}/role/$roleId?scope=$scope'),
          headers: _auth(jwt),
        )
        .timeout(const Duration(seconds: 5));
  } catch (_) {
    // best-effort
  }
}

/// Best-effort `DELETE /user/{id}`. Swallows errors so a cleanup failure (e.g.
/// the user was already removed) doesn't mask the test result.
Future<void> deleteUser(int userId, {required String jwt}) async {
  try {
    await http
        .delete(Uri.parse('${E2eEnv.baseUrl}/user/$userId'), headers: _auth(jwt))
        .timeout(const Duration(seconds: 5));
  } catch (_) {
    // best-effort
  }
}

/// Creates a group whose creator (the admin behind [jwt]) is auto-added as
/// Owner, plus [memberUserId] with [groupRoleId]. Returns the created group id.
///
/// `CreateGroup` persists the command's `groupMembers` AND separately adds the
/// token user as Owner, so one POST yields admin-owner + the member-with-role —
/// no `PUT /group/{id}` member replacement needed.
Future<int> createGroupWithMember({
  required String name,
  required int memberUserId,
  required int groupRoleId,
  required String jwt,
}) async {
  final res = await http
      .post(
        Uri.parse('${E2eEnv.baseUrl}/group/'),
        headers: _jsonAuth(jwt),
        body: jsonEncode({
          'name': name,
          'status': 'ACTIVE',
          'groupMembers': [
            {'userId': memberUserId, 'groupRoleId': groupRoleId},
          ],
        }),
      )
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('createGroupWithMember($name) failed: '
        'HTTP ${res.statusCode}: ${res.body}');
  }
  return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as int;
}

/// Best-effort `DELETE /group/{id}` (cascades the group's receipts).
Future<void> deleteGroup(int groupId, {required String jwt}) async {
  try {
    await http
        .delete(Uri.parse('${E2eEnv.baseUrl}/group/$groupId'),
            headers: _auth(jwt))
        .timeout(const Duration(seconds: 5));
  } catch (_) {
    // best-effort
  }
}

/// A reference to an existing category or tag, for [createReceipt].
///
/// Both fields are carried because `POST /receipt/` takes an
/// `UpsertCategoryCommand` / `UpsertTagCommand`, whose validator requires a
/// non-empty `name` even when an `id` identifies an existing row.
typedef LabelRef = ({int id, String name});

/// Creates a receipt in [groupId] paid by [paidByUserId]. Returns its id.
///
/// [date] and [status] default to the values this helper used to hardcode, and
/// [categories] / [tags] are omitted from the body entirely when empty, so the
/// request every pre-existing caller sends is unchanged. They are parameters
/// because the filter specs need receipts that differ along the axes being
/// filtered on -- a fixed date and a fixed status cannot exercise a date range
/// or a status filter.
///
/// [customFields] are `UpsertCustomFieldValueCommand` bodies without a
/// `receiptId` (the receipt does not exist yet), e.g.
/// `{'customFieldId': 3, 'currencyValue': '42.50'}`.
Future<int> createReceipt({
  required int groupId,
  required int paidByUserId,
  required String jwt,
  required String name,
  String amount = '12.34',
  String date = '2026-06-11T00:00:00Z',
  String status = 'OPEN',
  List<LabelRef> categories = const [],
  List<LabelRef> tags = const [],
  List<Map<String, Object>> customFields = const [],
}) async {
  final res = await http
      .post(
        Uri.parse('${E2eEnv.baseUrl}/receipt/'),
        headers: _jsonAuth(jwt),
        body: jsonEncode({
          'name': name,
          'amount': amount,
          'date': date,
          'groupId': groupId,
          'paidByUserId': paidByUserId,
          'status': status,
          if (categories.isNotEmpty)
            'categories': [
              for (final c in categories) {'id': c.id, 'name': c.name}
            ],
          if (tags.isNotEmpty)
            'tags': [for (final t in tags) {'id': t.id, 'name': t.name}],
          if (customFields.isNotEmpty) 'customFields': customFields,
        }),
      )
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('createReceipt($name) failed: '
        'HTTP ${res.statusCode}: ${res.body}');
  }
  return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as int;
}

/// Seeds a saved report template over [groupIds] (via `POST /report/template`) and
/// returns its id. Uses the minimal valid config the Go command validator accepts
/// (records mode + one `dimension` column on `name`, csv format) — deliberately a
/// dimension column, which is the shape that exercises the mobile list's
/// deserialization path. Seed as admin (Legacy Admin holds `app.reports.createAll`,
/// so it can report over any group). Clean up with [deleteReportTemplate].
Future<int> createReportTemplate({
  required List<int> groupIds,
  required String jwt,
  required String name,
}) async {
  final res = await http
      .post(
        Uri.parse('${E2eEnv.baseUrl}/report/template'),
        headers: _jsonAuth(jwt),
        body: jsonEncode({
          'name': name,
          'groupIds': groupIds.map((g) => g.toString()).toList(),
          'period': {'preset': 'this_month'},
          'detail': {'mode': 'records'},
          'columns': [
            {'kind': 'dimension', 'name': 'Name', 'field': 'name'},
          ],
          'formats': ['csv'],
        }),
      )
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('createReportTemplate($name) failed: '
        'HTTP ${res.statusCode}: ${res.body}');
  }
  return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as int;
}

/// Best-effort `DELETE /report/template/{id}`. Swallows errors like [deleteUser].
Future<void> deleteReportTemplate(int id, {required String jwt}) async {
  try {
    await http
        .delete(
          Uri.parse('${E2eEnv.baseUrl}/report/template/$id'),
          headers: _auth(jwt),
        )
        .timeout(const Duration(seconds: 10));
  } catch (_) {
    // best-effort cleanup
  }
}

/// Seeds a dashboard in [groupId] holding a single view-only `REPORT` widget that
/// pins [reportTemplateId] (`POST /dashboard/`), and returns its id. The widget's
/// `configuration` is the same untyped blob the desktop authors — `{reportTemplateId}`
/// — which `report_widget.dart`'s `reportTemplateIdFromConfig` reads back.
///
/// Seed with the **viewing user's** jwt, not admin's: `getDashboardsForUserByGroup`
/// filters on `user_id`, so the dashboard is only visible to its creator. The
/// creator therefore needs `group.dashboards.create` in [groupId] (a Legacy Owner
/// group role grants it). Clean up with [deleteDashboard].
Future<int> createDashboard({
  required int groupId,
  required int reportTemplateId,
  required String jwt,
  required String name,
  required String widgetName,
}) async {
  final res = await http
      .post(
        Uri.parse('${E2eEnv.baseUrl}/dashboard/'),
        headers: _jsonAuth(jwt),
        body: jsonEncode({
          'name': name,
          'groupId': groupId.toString(),
          'widgets': [
            {
              'name': widgetName,
              'widgetType': 'REPORT',
              'configuration': {'reportTemplateId': reportTemplateId},
            },
          ],
        }),
      )
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('createDashboard($name) failed: '
        'HTTP ${res.statusCode}: ${res.body}');
  }
  return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as int;
}

/// Best-effort `DELETE /dashboard/{id}`. Swallows errors like [deleteUser].
Future<void> deleteDashboard(int id, {required String jwt}) async {
  try {
    await http
        .delete(
          Uri.parse('${E2eEnv.baseUrl}/dashboard/$id'),
          headers: _auth(jwt),
        )
        .timeout(const Duration(seconds: 10));
  } catch (_) {
    // best-effort cleanup
  }
}

/// Creates a global category (categories are app-wide; group visibility is via
/// group-role grants) and returns its id. A group role with no category grants
/// is unrestricted, so a freshly-created category shows up in every member's
/// per-group catalog. Used to prove non-admins receive categories via the
/// per-group `groupCategories` map (not the admin-only flat list).
Future<int> createCategory({
  required String name,
  required String jwt,
  String description = 'e2e category',
}) async {
  final res = await http
      .post(
        Uri.parse('${E2eEnv.baseUrl}/category/'),
        headers: _jsonAuth(jwt),
        body: jsonEncode({'name': name, 'description': description}),
      )
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('createCategory($name) failed: '
        'HTTP ${res.statusCode}: ${res.body}');
  }
  return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as int;
}

/// Creates a comment on [receiptId] (as the caller behind [jwt]) and returns its
/// id. Seeds an existing comment so the comment swipe-to-delete gate
/// (`group.comments.delete`) has something to render.
Future<int> createComment({
  required int receiptId,
  required String jwt,
  String comment = 'e2e seeded comment',
}) async {
  final res = await http
      .post(
        Uri.parse('${E2eEnv.baseUrl}/comment/'),
        headers: _jsonAuth(jwt),
        body: jsonEncode({'comment': comment, 'receiptId': receiptId}),
      )
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('createComment($receiptId) failed: '
        'HTTP ${res.statusCode}: ${res.body}');
  }
  return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as int;
}

/// Best-effort `DELETE /category/{id}`. Swallows errors like the other cleanups.
Future<void> deleteCategory(int categoryId, {required String jwt}) async {
  try {
    await http
        .delete(Uri.parse('${E2eEnv.baseUrl}/category/$categoryId'),
            headers: _auth(jwt))
        .timeout(const Duration(seconds: 5));
  } catch (_) {
    // best-effort
  }
}

/// Creates a global tag (the tag analogue of [createCategory]) and returns its
/// id. Used to prove non-admins receive tags via the per-group `groupTags` map.
Future<int> createTag({
  required String name,
  required String jwt,
  String description = 'e2e tag',
}) async {
  final res = await http
      .post(
        Uri.parse('${E2eEnv.baseUrl}/tag/'),
        headers: _jsonAuth(jwt),
        body: jsonEncode({'name': name, 'description': description}),
      )
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('createTag($name) failed: '
        'HTTP ${res.statusCode}: ${res.body}');
  }
  return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as int;
}

/// Best-effort `DELETE /tag/{id}`. Swallows errors like the other cleanups.
Future<void> deleteTag(int tagId, {required String jwt}) async {
  try {
    await http
        .delete(Uri.parse('${E2eEnv.baseUrl}/tag/$tagId'), headers: _auth(jwt))
        .timeout(const Duration(seconds: 5));
  } catch (_) {
    // best-effort
  }
}

/// The admin's first non-"All" group (id + name), read via the API. Use to
/// target a group for config persistence + dropdown selection before login.
/// Every group `GET /group/` returns for the admin has the admin as a member, so
/// the group's paid-by dropdown always includes the admin.
Future<({int id, String name})> firstNonAllGroup(String jwt) async {
  final groups = await _adminGroups(jwt);
  final g = groups.firstWhere((x) => x['isAllGroup'] != true,
      orElse: () => throw StateError('no non-all group for the admin'));
  return (id: g['id'] as int, name: g['name'] as String);
}

Future<List<Map<String, dynamic>>> _adminGroups(String jwt) async {
  final res = await http
      .get(Uri.parse('${E2eEnv.baseUrl}/group/'), headers: _auth(jwt))
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('GET /group/ failed: HTTP ${res.statusCode}: ${res.body}');
  }
  return (jsonDecode(res.body) as List).cast<Map<String, dynamic>>();
}

/// Builds an `UpdateGroupReceiptSettingsCommand` from a settings map, applying
/// [overrides]. Only the hide* + quick-scan/ingest boolean flags are sent -- the
/// default enum fields (`quickScanDefaultPaidByType` / `...Status`) are omitted
/// because the backend keeps them and rejects an empty enum, so we never echo one
/// back. (This is why persisted configs keep paid-by/status *required*: making
/// them optional would need a persisted default the backend enforces.)
///
/// `defaultCustomFieldIds` is deliberately NOT in the list either: it is a list,
/// not a bool, and the command treats an omitted key as "leave unchanged", which
/// is exactly what every caller that isn't [setGroupDefaultCustomFields] wants.
/// The `?? false` fallback would otherwise send `false` for it.
///
/// The same rule covers all four RECEIPT SUMMARY keys -- `receiptSummaryEnabled`,
/// `receiptSummaryPosition`, `receiptSummaryCustomFieldIds` and
/// `receiptSummaryStatuses`. Every one of them is a POINTER on the Go command, so
/// omitting them leaves the stored value alone; `receiptSummaryEnabled` is a
/// pointer specifically to stop this bug shape. **Do not add them to the loop**:
/// `receiptSummaryPosition: false` fails the enum decode outright.
///
/// The consequence is that a teardown replaying this map does NOT restore them --
/// nil means "leave unchanged". [setGroupSummaryConfig] therefore captures the
/// originals and passes them back EXPLICITLY, the way
/// [setGroupDefaultCustomFields] does for its ids.
Map<String, dynamic> _settingsToCommand(
  Map<String, dynamic> s, {
  Map<String, dynamic> overrides = const {},
}) =>
    {
      for (final k in const [
        'hideImages', 'hideReceiptCategories', 'hideReceiptTags',
        'hideItemCategories', 'hideItemTags', 'hideComments',
        'hideShareCategories', 'hideShareTags',
        'quickScanPaidByEnabled', 'quickScanPaidByRequired',
        'quickScanStatusEnabled', 'quickScanStatusRequired',
        'quickScanCategoriesEnabled', 'quickScanCategoriesRequired',
        'quickScanTagsEnabled', 'quickScanTagsRequired',
        'quickScanCommentEnabled', 'quickScanCommentRequired',
        'applyDefaultCustomFieldsOnIngest',
      ])
        k: s[k] ?? false,
      ...overrides,
    };

Future<void> _putGroupReceiptSettings(
    int groupId, String jwt, Map<String, dynamic> command) async {
  final res = await http
      .put(Uri.parse('${E2eEnv.baseUrl}/group/$groupId/groupReceiptSettings'),
          headers: _jsonAuth(jwt), body: jsonEncode(command))
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError('PUT groupReceiptSettings($groupId) failed: '
        'HTTP ${res.statusCode}: ${res.body}');
  }
}

/// Persists quick-scan [overrides] (merged over the group's current settings) on
/// [groupId], restoring the original settings on teardown.
///
/// Submit tests must persist -- not client-mutate GroupModel -- because the
/// backend's `resolveQuickScanFields` validates the submit against the group's
/// *persisted* config, so client (via AppData at login) and server must agree, as
/// they do in production. Keep paid-by/status required in [overrides] (see
/// `_settingsToCommand`).
Future<void> setGroupQuickScanConfig({
  required int groupId,
  required String jwt,
  required Map<String, dynamic> overrides,
}) async {
  final groups = await _adminGroups(jwt);
  final original = ((groups.firstWhere((x) => x['id'] == groupId,
              orElse: () => throw StateError('group $groupId not found'))[
          'groupReceiptSettings']) as Map)
      .cast<String, dynamic>();
  await _putGroupReceiptSettings(
      groupId, jwt, _settingsToCommand(original, overrides: overrides));
  addTearDown(() async {
    final j = await apiLogin();
    await _putGroupReceiptSettings(groupId, j, _settingsToCommand(original));
  });
}

/// Persists [customFieldIds] as [groupId]'s default custom fields, restoring the
/// group's original set on teardown.
///
/// Like [setGroupQuickScanConfig] this goes through the real API rather than
/// mutating `GroupModel`: the client learns the set from AppData at login and the
/// backend enforces the submitted custom field set on save
/// (`enforceReceiptCustomFieldSelection`), so client and server have to agree, as
/// they do in production. Pass `[]` to clear the group's set.
Future<void> setGroupDefaultCustomFields({
  required int groupId,
  required String jwt,
  required List<int> customFieldIds,
}) async {
  final groups = await _adminGroups(jwt);
  final original = ((groups.firstWhere((x) => x['id'] == groupId,
              orElse: () => throw StateError('group $groupId not found'))[
          'groupReceiptSettings']) as Map)
      .cast<String, dynamic>();
  // `GET /group/` hydrates this (handlers/groups.go calls
  // LoadDefaultCustomFieldIdsForGroups), and the backend always serializes an
  // array rather than null -- the `?? const []` is belt and braces so a teardown
  // can never throw on a group that has none.
  final originalIds =
      ((original['defaultCustomFieldIds'] as List?) ?? const []).cast<int>();

  await _putGroupReceiptSettings(
      groupId,
      jwt,
      _settingsToCommand(original,
          overrides: {'defaultCustomFieldIds': customFieldIds}));
  addTearDown(() async {
    final j = await apiLogin();
    await _putGroupReceiptSettings(
        groupId,
        j,
        _settingsToCommand(original,
            overrides: {'defaultCustomFieldIds': originalIds}));
  });
}

/// Persists [groupId]'s receipt summary configuration, restoring the original on
/// teardown.
///
/// Like the two fixtures above this goes through the real API rather than mutating
/// `GroupModel`: the client decides whether to REQUEST the summary from the settings it
/// learned via AppData at login, and the server decides everything it renders, so the
/// two have to agree as they do in production.
///
/// The teardown restores all four keys explicitly. Replaying [_settingsToCommand] alone
/// would omit them, and an omitted key means "leave unchanged" -- so a spec that turned
/// the summary on for a shared group would leave it on for every later spec and every
/// later run.
Future<void> setGroupSummaryConfig({
  required int groupId,
  required String jwt,
  required bool enabled,
  String? position,
  List<String>? statuses,
  List<int>? customFieldIds,
}) async {
  final groups = await _adminGroups(jwt);
  final original = ((groups.firstWhere((x) => x['id'] == groupId,
              orElse: () => throw StateError('group $groupId not found'))[
          'groupReceiptSettings']) as Map)
      .cast<String, dynamic>();

  // `?? const []` / `?? 'BOTTOM'` are belt and braces: the backend always serializes
  // arrays rather than null and normalizes an empty position away, so a teardown can
  // never throw on a group that has nothing configured.
  final originalEnabled = original['receiptSummaryEnabled'] == true;
  final originalPosition =
      (original['receiptSummaryPosition'] as String?) ?? 'BOTTOM';
  final originalStatuses =
      ((original['receiptSummaryStatuses'] as List?) ?? const []).cast<String>();
  final originalFieldIds =
      ((original['receiptSummaryCustomFieldIds'] as List?) ?? const []).cast<int>();

  await _putGroupReceiptSettings(
      groupId,
      jwt,
      _settingsToCommand(original, overrides: {
        'receiptSummaryEnabled': enabled,
        if (position != null) 'receiptSummaryPosition': position,
        if (statuses != null) 'receiptSummaryStatuses': statuses,
        if (customFieldIds != null) 'receiptSummaryCustomFieldIds': customFieldIds,
      }));

  addTearDown(() async {
    final j = await apiLogin();
    await _putGroupReceiptSettings(
        groupId,
        j,
        _settingsToCommand(original, overrides: {
          'receiptSummaryEnabled': originalEnabled,
          'receiptSummaryPosition': originalPosition,
          'receiptSummaryStatuses': originalStatuses,
          'receiptSummaryCustomFieldIds': originalFieldIds,
        }));
  });
}

Future<Map<String, dynamic>> _getUserPreferences(String jwt) async {
  final res = await http
      .get(Uri.parse('${E2eEnv.baseUrl}/userPreferences'), headers: _auth(jwt))
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError(
        'GET /userPreferences failed: HTTP ${res.statusCode}: ${res.body}');
  }
  return (jsonDecode(res.body) as Map).cast<String, dynamic>();
}

Future<void> _putUserPreferences(String jwt, Map<String, dynamic> body) async {
  final res = await http
      .put(Uri.parse('${E2eEnv.baseUrl}/userPreferences'),
          headers: _jsonAuth(jwt), body: jsonEncode(body))
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != 200) {
    throw StateError(
        'PUT /userPreferences failed: HTTP ${res.statusCode}: ${res.body}');
  }
}

/// Sets the caller's quick-scan default preferences (the per-image prefill
/// source: `quickScanDefault{GroupId,PaidById,Status}`), restoring the original
/// preferences on teardown. [status] is a `ReceiptStatus` wire value (e.g.
/// 'OPEN'); omit a field to leave it at its current value.
Future<void> setUserQuickScanPrefs({
  required String jwt,
  int? groupId,
  int? paidById,
  String? status,
}) async {
  final original = await _getUserPreferences(jwt);
  final updated = Map<String, dynamic>.from(original)
    ..['quickScanDefaultGroupId'] = groupId ?? original['quickScanDefaultGroupId']
    ..['quickScanDefaultPaidById'] =
        paidById ?? original['quickScanDefaultPaidById']
    ..['quickScanDefaultStatus'] = status ?? original['quickScanDefaultStatus'];
  await _putUserPreferences(jwt, updated);
  addTearDown(() async => _putUserPreferences(await apiLogin(), original));
}

/// Provisions a fresh user and (optionally) a fixture group it belongs to,
/// registering `addTearDown` to delete the group and user afterwards.
///
/// - [groupRoleId] (wins over [roleName]) / [roleName] → a group is created with
///   the user holding that group role. [groupRoleId] takes an explicit role id
///   (e.g. a custom role from [createRole]); [roleName] resolves a system role
///   ("Legacy Viewer" / "Legacy Editor" / "Legacy Owner") by name. Both null →
///   the user belongs to no group (the add-menu "no permission" negative case).
/// - [appRoleId] assigns a specific app role (default: Legacy User).
/// - [withReceipt] seeds one receipt into the group (for the receipt-edit /
///   swipe gates). Ignored when the user belongs to no group.
///
/// Provision BEFORE `loginAs` so the user's permissions hydrate from AppData at
/// login. The returned [PermFixture] carries the login credentials.
Future<PermFixture> provisionPermUser({
  String? roleName,
  int? groupRoleId,
  int? appRoleId,
  bool withReceipt = false,
}) async {
  final jwt = await apiLogin(); // admin
  final suffix = _unique();
  final username = 'perm-$suffix';

  final displayName = 'Perm $suffix';

  final adminId = await userIdByUsername(E2eEnv.adminUsername, jwt: jwt);
  final userId = await createUser(
    username: username,
    password: _password,
    displayName: displayName,
    jwt: jwt,
    appRoleId: appRoleId,
  );
  addTearDown(() async => deleteUser(userId, jwt: await apiLogin()));

  // An explicit group role id wins; otherwise resolve a system role by name.
  int? resolvedGroupRoleId = groupRoleId;
  if (resolvedGroupRoleId == null && roleName != null) {
    resolvedGroupRoleId = await groupRoleIdByName(roleName, jwt: jwt);
  }

  int? groupId;
  String? groupName;
  int? receiptId;
  String? receiptName;

  if (resolvedGroupRoleId != null) {
    groupName = 'e2e-perm-$suffix';
    groupId = await createGroupWithMember(
      name: groupName,
      memberUserId: userId,
      groupRoleId: resolvedGroupRoleId,
      jwt: jwt,
    );
    addTearDown(() async => deleteGroup(groupId!, jwt: await apiLogin()));

    if (withReceipt) {
      receiptName = 'e2e-perm-rcpt-$suffix';
      receiptId = await createReceipt(
        groupId: groupId,
        paidByUserId: adminId,
        jwt: jwt,
        name: receiptName,
      );
    }
  }

  return PermFixture(
    username: username,
    password: _password,
    userId: userId,
    displayName: displayName,
    groupId: groupId,
    groupName: groupName,
    receiptId: receiptId,
    receiptName: receiptName,
  );
}

/// Provisions a user whose APP role is "Legacy User" **minus** [permission],
/// registering teardown for both the user and the custom role. Use for negative
/// app-permission specs (e.g. `app.receipts.search`). By default the user
/// belongs to no fixture group — the custom app role is the only thing under
/// test. Pass [groupRoleName] (e.g. "Legacy Editor") when the scenario needs a
/// group to browse, as the custom-field filter's permission case does.
///
/// The custom role is the Legacy User permission set with exactly [permission]
/// removed, so the only behavioral difference from a Legacy User is that single
/// missing permission. The backend refuses to delete an assigned role, so the
/// role-delete teardown is registered **before** [provisionPermUser] — with
/// LIFO teardown that makes it run **after** the user delete, when the role is
/// unassigned and deletable.
Future<PermFixture> provisionUserWithoutAppPermission(
  String permission, {
  String? groupRoleName,
}) async {
  final jwt = await apiLogin(); // admin
  final perms = (await rolePermissionsByName('Legacy User', 'APP', jwt: jwt))
      .where((p) => p != permission)
      .toList();
  final roleId = await createRole(
    name: 'e2e-app-${_unique()}',
    scope: 'APP',
    permissions: perms,
    jwt: jwt,
  );
  addTearDown(() async => deleteRole(roleId, scope: 'APP', jwt: await apiLogin()));

  return provisionPermUser(appRoleId: roleId, roleName: groupRoleName);
}

/// Provisions a user whose APP role is "Legacy User" **plus** [extraAppPermissions]
/// (the inverse of [provisionUserWithoutAppPermission]). Use for positive specs
/// that need an app permission a Legacy User lacks — e.g. `app.reports.read` /
/// `app.reports.readAll` to reveal the Reports menu and list. Pass [groupRoleName]
/// (e.g. "Legacy Owner") to also place the user in a fixture group with that group
/// role — needed when the scenario requires a group-scoped grant such as
/// `group.reports.read`.
///
/// Same LIFO teardown ordering as [provisionUserWithoutAppPermission]: the
/// role-delete is registered before [provisionPermUser] so it runs after the
/// user/group (and thus the assignment) are gone.
Future<PermFixture> provisionUserWithAppPermissions(
  List<String> extraAppPermissions, {
  String? groupRoleName,
}) async {
  final jwt = await apiLogin(); // admin
  final base = await rolePermissionsByName('Legacy User', 'APP', jwt: jwt);
  final perms = {...base, ...extraAppPermissions}.toList();
  final roleId = await createRole(
    name: 'e2e-app-${_unique()}',
    scope: 'APP',
    permissions: perms,
    jwt: jwt,
  );
  addTearDown(() async => deleteRole(roleId, scope: 'APP', jwt: await apiLogin()));

  return provisionPermUser(appRoleId: roleId, roleName: groupRoleName);
}

/// Provisions a user in a fixture group whose GROUP role is [baselineRole]
/// **minus** [permission], registering teardown for the user, group and custom
/// role. Use for negative group-permission specs (e.g. `group.dashboards.read`).
///
/// [baselineRole] defaults to "Legacy Viewer". Pass "Legacy Editor" when the
/// scenario needs a permission the Viewer lacks — e.g. the comment-gate specs
/// reach the edit-state comment screen, which requires `group.receipts.update`
/// (Viewer is read-only).
///
/// Same minus-one rationale and LIFO teardown ordering as
/// [provisionUserWithoutAppPermission]: the role-delete is registered first so
/// it runs after the group (and its membership) and the user are gone.
Future<PermFixture> provisionGroupMemberWithoutPermission(
  String permission, {
  bool withReceipt = false,
  String baselineRole = 'Legacy Viewer',
}) async {
  final jwt = await apiLogin(); // admin
  final perms = (await rolePermissionsByName(baselineRole, 'GROUP', jwt: jwt))
      .where((p) => p != permission)
      .toList();
  final roleId = await createRole(
    name: 'e2e-group-${_unique()}',
    scope: 'GROUP',
    permissions: perms,
    jwt: jwt,
  );
  addTearDown(
      () async => deleteRole(roleId, scope: 'GROUP', jwt: await apiLogin()));

  return provisionPermUser(groupRoleId: roleId, withReceipt: withReceipt);
}

/// Provisions a user in a fixture group whose GROUP role is [baselineRole]
/// **plus** [extraPermissions] (the inverse of
/// [provisionGroupMemberWithoutPermission]). Use for positive specs that need a
/// group permission the baseline lacks — e.g. `group.receipts.history.read` on a
/// read-only Legacy Viewer.
///
/// Same LIFO teardown ordering as [provisionGroupMemberWithoutPermission].
Future<PermFixture> provisionGroupMemberWithPermissions(
  List<String> extraPermissions, {
  bool withReceipt = false,
  String baselineRole = 'Legacy Viewer',
}) async {
  final jwt = await apiLogin(); // admin
  final base = await rolePermissionsByName(baselineRole, 'GROUP', jwt: jwt);
  final roleId = await createRole(
    name: 'e2e-group-${_unique()}',
    scope: 'GROUP',
    permissions: {...base, ...extraPermissions}.toList(),
    jwt: jwt,
  );
  addTearDown(
      () async => deleteRole(roleId, scope: 'GROUP', jwt: await apiLogin()));

  return provisionPermUser(groupRoleId: roleId, withReceipt: withReceipt);
}

/// Provisions a user in a fixture group whose GROUP role is a copy of "Legacy
/// Editor" (create, update and both comment permissions) that additionally
/// requires a comment ([comment]) and/or an image ([image]) on the group's
/// receipts. The admin that owns the group keeps Legacy Owner, which requires
/// nothing, so admin-API seeding (e.g. [createReceipt]) is unaffected.
///
/// Same LIFO teardown ordering as [provisionGroupMemberWithoutPermission]: the
/// role-delete is registered first so it runs after the group and user are gone.
Future<PermFixture> provisionMemberWithReceiptRequirements({
  bool comment = false,
  bool image = false,
  bool withReceipt = false,
}) async {
  final jwt = await apiLogin(); // admin
  final roleId = await createRole(
    name: 'e2e-req-${_unique()}',
    scope: 'GROUP',
    permissions: await rolePermissionsByName('Legacy Editor', 'GROUP', jwt: jwt),
    jwt: jwt,
    requireReceiptComment: comment,
    requireReceiptImage: image,
  );
  addTearDown(
      () async => deleteRole(roleId, scope: 'GROUP', jwt: await apiLogin()));

  return provisionPermUser(groupRoleId: roleId, withReceipt: withReceipt);
}

/// A [PermFixture] plus the two receipts seeded for a paid-by-visibility spec:
/// [ownReceiptName] is paid by the member (visible to them) and
/// [hiddenReceiptName] is paid by the admin (filtered out by the role's
/// "their own receipts" paid-by grant).
class PaidByFixture {
  PaidByFixture({
    required this.fixture,
    required this.ownReceiptId,
    required this.ownReceiptName,
    required this.hiddenReceiptId,
    required this.hiddenReceiptName,
  });

  final PermFixture fixture;
  final int ownReceiptId;
  final String ownReceiptName;
  final int hiddenReceiptId;
  final String hiddenReceiptName;
}

/// Provisions a group member whose GROUP role holds the full Legacy Viewer
/// permission set (so `group.receipts.read` is held — the denial is paid-by, not
/// a missing permission) but is restricted to **their own receipts** on the
/// paid-by axis. Seeds two receipts in the group: one paid by the member (own,
/// visible) and one paid by the admin (hidden). Mirrors the desktop
/// `paid-by-visibility.spec.ts` provisioning.
///
/// Teardown follows the same LIFO ordering as the other negative-permission
/// fixtures: the role delete is registered before [provisionPermUser]'s
/// user/group deletes, so it runs last (once the assignment is gone). The seeded
/// receipts are cascade-deleted with the group.
Future<PaidByFixture> provisionPaidByOwnMember() async {
  final jwt = await apiLogin(); // admin
  final adminId = await userIdByUsername(E2eEnv.adminUsername, jwt: jwt);
  final viewerPerms =
      await rolePermissionsByName('Legacy Viewer', 'GROUP', jwt: jwt);
  final roleId = await createRole(
    name: 'e2e-paidby-${_unique()}',
    scope: 'GROUP',
    permissions: viewerPerms,
    jwt: jwt,
    includeOwnPaidReceipts: true,
  );
  addTearDown(
      () async => deleteRole(roleId, scope: 'GROUP', jwt: await apiLogin()));

  final fixture = await provisionPermUser(groupRoleId: roleId);

  final suffix = _unique();
  final ownReceiptName = 'e2e-paidby-own-$suffix';
  final hiddenReceiptName = 'e2e-paidby-hidden-$suffix';
  final seedJwt = await apiLogin();
  final hiddenReceiptId = await createReceipt(
    groupId: fixture.groupId!,
    paidByUserId: adminId,
    jwt: seedJwt,
    name: hiddenReceiptName,
  );
  final ownReceiptId = await createReceipt(
    groupId: fixture.groupId!,
    paidByUserId: fixture.userId,
    jwt: seedJwt,
    name: ownReceiptName,
  );

  return PaidByFixture(
    fixture: fixture,
    ownReceiptId: ownReceiptId,
    ownReceiptName: ownReceiptName,
    hiddenReceiptId: hiddenReceiptId,
    hiddenReceiptName: hiddenReceiptName,
  );
}

/// A [PermFixture] plus a **second** fixture group the same user belongs to,
/// with the same group role.
///
/// [provisionPermUser] creates exactly one group, and the filter's
/// group-change behaviour needs two *real* ones the user can switch between on
/// `/groups`. Neither of the groups a single-group user already has will do: the
/// synthetic "All" group is a different code path (`isAllGroupId`), and the
/// personal "My Receipts" group's id is not something a fixture hands back.
class TwoGroupFixture {
  TwoGroupFixture({
    required this.fixture,
    required this.secondGroupId,
    required this.secondGroupName,
  });

  final PermFixture fixture;
  final int secondGroupId;
  final String secondGroupName;
}

/// Provisions a user belonging to two fixture groups with the same role.
Future<TwoGroupFixture> provisionPermUserWithTwoGroups({
  String roleName = 'Legacy Editor',
}) async {
  final fixture = await provisionPermUser(roleName: roleName);

  final jwt = await apiLogin();
  final name = 'e2e-perm2-${_unique()}';
  final groupId = await createGroupWithMember(
    name: name,
    memberUserId: fixture.userId,
    groupRoleId: await groupRoleIdByName(roleName, jwt: jwt),
    jwt: jwt,
  );
  // Registered AFTER provisionPermUser's own teardowns, so LIFO runs it FIRST
  // -- this group goes before the user that belongs to it, matching the
  // ordering rule documented on provisionUserWithoutAppPermission.
  addTearDown(() async => deleteGroup(groupId, jwt: await apiLogin()));

  return TwoGroupFixture(
    fixture: fixture,
    secondGroupId: groupId,
    secondGroupName: name,
  );
}
