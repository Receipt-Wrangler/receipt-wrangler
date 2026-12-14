import 'package:material_ui/material_ui.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/constants/receipt_filter_fields.dart';
import 'package:receipt_wrangler_mobile/constants/receipts.dart';
import 'package:receipt_wrangler_mobile/groups/widgets/active_receipt_filter_bar.dart';
import 'package:receipt_wrangler_mobile/groups/widgets/receipt_list_item.dart';
import 'package:receipt_wrangler_mobile/models/custom_field_model.dart';
import 'package:receipt_wrangler_mobile/models/permissions_model.dart';
import 'package:receipt_wrangler_mobile/models/receipt-list-model.dart';
import 'package:receipt_wrangler_mobile/models/group_model.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/receipt_month_picker_sheet.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/receipt_month_stepper.dart';
import 'package:receipt_wrangler_mobile/shared/functions/permissions.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/paged_data_list.dart';
import 'package:receipt_wrangler_mobile/utils/group.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_date_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter_labels.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter_options.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_summary.dart';

import '../../client/client.dart';
import 'receipt_summary_bar.dart';

class GroupReceiptsList extends StatefulWidget {
  const GroupReceiptsList({super.key});

  @override
  State<GroupReceiptsList> createState() => _GroupReceiptsList();
}

/// What [_GroupReceiptsList._resolveSummaryRequest] decided: whether to ask at all, and
/// if so whose configuration to ask for. A bare `int?` cannot express this, because
/// `configurationGroupId: null` is MEANINGFUL on the wire -- it means "use the path
/// group" -- and would be read as "skip" at the call site.
typedef _SummaryRequest = ({bool shouldRequest, int? configurationGroupId});

class _GroupReceiptsList extends State<GroupReceiptsList> {
  VoidCallback? _refreshCallback;

  api.ReceiptSummary? _summary;

  /// The group [_summary] belongs to. didChangeDependencies fires for ANY inherited
  /// widget change and getGroupId makes GoRouterState one, so without this guard an
  /// unpaged aggregate -- the expensive request -- fires on incidental rebuilds.
  String? _summaryGroupId;

  /// Last-request-wins, the manual equivalent of the desktop's switchMap. Two filter
  /// applies in quick succession can land backwards and paint figures for a filter the
  /// user has already moved past.
  int _summaryRequestSeq = 0;

  /// Keeps the paged list's State across a reparent.
  ///
  /// The summary bar renders in one of two slots either side of this list, so the list's
  /// position among its siblings changes when the group's configured position does.
  /// Element.updateChildren walks the old and new child lists inward from both ends while
  /// Widget.canUpdate holds and reuses only KEYED children in the middle it cannot match
  /// -- so without a key PagedDataList is rebuilt from scratch, discarding its paging
  /// controller, every loaded page and _totalCount, and silently refetching page 1.
  ///
  /// A key rather than padding the Column with always-present placeholder slots: the key
  /// travels with the widget it protects, so adding any other conditional child here
  /// later cannot reintroduce the bug. Pinned by "flipping the position does not reset
  /// the paged list", which asserts State identity -- a request count does not catch it,
  /// because the reconstructed State refetches immediately and that looks exactly like
  /// the filter's own refetch.
  final GlobalKey _pagedListKey = GlobalKey();

  late final ReceiptListModel _receiptListModel =
      Provider.of<ReceiptListModel>(context, listen: false);

  late final CustomFieldModel _customFieldModel =
      Provider.of<CustomFieldModel>(context, listen: false);

  /// How many receipts the applied filter matches, as the list's last page
  /// reported it; null from the moment the filter changes until the first page
  /// of the new result lands, so a stale count never sits beside a new filter.
  int? _matchCount;

  /// Whether this State already asked for the custom field catalog to name a
  /// chip. Once per mount: a catalog that loaded without the field means the
  /// field is gone, which the prune after the load handles.
  bool _catalogRequested = false;

  late final PermissionsModel _permissionsModel =
      Provider.of<PermissionsModel>(context, listen: false);

  /// Read at request time rather than cached: the permission arrives with
  /// AppData, which is re-fetched during a session.
  bool get _canFilterCustomFields =>
      canFilterReceiptsByCustomFields(_permissionsModel);

  /// The permission as the loaded query was built with it. See
  /// [_refreshForPermissionChange].
  late bool _queriedWithCustomFields;

  @override
  void initState() {
    super.initState();
    // The sort setters deliberately pass notify: false and refresh the list
    // themselves, so a notification from this model means the applied filter
    // changed -- which is the one state change the list cannot see for itself.
    _receiptListModel.addListener(_refreshForFilterChange);
    _queriedWithCustomFields = _canFilterCustomFields;
    _permissionsModel.addListener(_refreshForPermissionChange);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // getGroupId reads GoRouterState, an inherited widget, so this cannot be
    // done from initState.
    final groupId = getGroupId(context);
    final filterGroupId = _receiptListModel.filterGroupId;
    if (filterGroupId != null && filterGroupId != groupId) {
      // A filter holds the previous group's category, tag and user ids, which
      // match nothing here -- and would leave the badge counting conditions the
      // user cannot see. Clearing everything is the predictable rule: switching
      // groups shows that group's receipts.
      //
      // The scope is read off the FILTER, not off a group this widget
      // remembered. The app offers no lateral group switch -- the app-bar arrow
      // goes to /groups, group cards go to /groups/<id>/dashboards -- so every
      // real group change leaves the group shell and this State is rebuilt with
      // no memory of where the user came from. A widget-local "last group I
      // saw" is null on arrival and the clear never fires, which is exactly the
      // leak that shipped. Asking the filter also keeps the case this must NOT
      // clear: a round trip to a receipt remounts this list just the same, but
      // the filter still belongs to the group we are returning to.
      //
      // Silently: this runs during a build, where notifying would rebuild the
      // badge mid-frame. The refresh below is the visible half -- and is null on
      // a first mount, where the clear simply lands before the first fetch.
      _receiptListModel.clearFilter(false);
      _matchCount = null;
      _refreshCallback?.call();
    }

    _loadCatalogForChips();

    // Guarded on the group, not run unconditionally: this method fires for any inherited
    // widget change, and the summary is an UNPAGED aggregate.
    if (_summaryGroupId != groupId) {
      // The All-group configuration pick belongs to the group being browsed, so it goes
      // with the group -- NOT inside the filter branch above, which is gated on there
      // having been a filter at all. A user who never filtered would otherwise carry a
      // pick from the All group into and back out of a real one.
      _receiptListModel.setSummaryConfigGroupId(null, false);
      _summaryGroupId = groupId;
      _fetchSummary(groupId);
    }
  }

  @override
  void dispose() {
    _receiptListModel.removeListener(_refreshForFilterChange);
    _permissionsModel.removeListener(_refreshForPermissionChange);
    super.dispose();
  }

  /// Refetches when an AppData refresh grants or revokes the custom field
  /// permission while custom conditions are applied. The permission decides
  /// whether those conditions go on the wire, so without this the next page
  /// would be built for a different query than the pages already loaded: after
  /// a revoke, unfiltered rows appended to filtered ones, with a count and a
  /// summary describing two different result sets.
  ///
  /// Compares the value because `storeAppData` notifies on every refresh, and
  /// twice, whether or not anything changed.
  void _refreshForPermissionChange() {
    final canFilter = _canFilterCustomFields;
    if (canFilter == _queriedWithCustomFields) {
      return;
    }
    _queriedWithCustomFields = canFilter;
    if (_receiptListModel.customFieldFilter.isNotEmpty) {
      _refreshForFilterChange();
    }
  }

  void _refreshForFilterChange() {
    if (!mounted) {
      return;
    }

    // setState as well as refetch: the empty-state text below reads the applied
    // filter, and the list is otherwise built with listen: false. Safe to call
    // here because every notifying writer is a user EVENT -- the filter screen's
    // Apply and the month stepper's tap (setFilterField) -- while the group reset
    // and the date-field re-point write silently.
    setState(() => _matchCount = null);
    _refreshCallback?.call();
    _loadCatalogForChips();
    // The filter changed, so the figures did too. Stepping the month reaches here and
    // must, since it narrows the result set. What does NOT is the sort setters and the
    // date-field re-point, which call _refreshCallback directly (or nothing at all) with
    // notify: false -- and that is what makes "only a real filter change refetches the
    // summary" true by construction rather than by a rule someone has to remember.
    // Paging never reaches here either.
    _fetchSummary(getGroupId(context));
  }

  /// Which configuration the summary should be asked for, or that it should not be
  /// asked at all.
  ///
  /// The cached group settings decide only WHETHER to send the request -- the one thing
  /// that has to be decided before there is a response. Everything the block renders
  /// (enabled, position, the rows) is read off the response, which stays authoritative.
  /// A group that never opted in therefore costs nothing, exactly as on desktop.
  _SummaryRequest _resolveSummaryRequest(String groupId) {
    final groupModel = Provider.of<GroupModel>(context, listen: false);

    if (!isAllGroupId(groupModel, groupId)) {
      // A real group configures itself, so the command OMITS configurationGroupId --
      // naming a different group is a 400, and naming its own is merely redundant.
      final settings =
          groupModel.getGroupReceiptSettings(int.tryParse(groupId) ?? 0);
      return (
        shouldRequest: settings?.receiptSummaryEnabled == true,
        configurationGroupId: null,
      );
    }

    // The All group has no configuration of its own, so it borrows one.
    final enabled = summaryConfigGroups(groupModel);
    final resolved =
        resolveSummaryConfigGroup(enabled, _receiptListModel.summaryConfigGroupId);
    return (shouldRequest: resolved != null, configurationGroupId: resolved?.id);
  }

  Future<void> _fetchSummary(String groupId) async {
    // Bumped BEFORE the skip branch, not only before a request: a decision not to ask
    // still supersedes whatever is in flight. Without it, leaving a summary-enabled group
    // for one without a summary lets the old group's response land after the block was
    // cleared and repaint its figures over the new group's list.
    final seq = ++_summaryRequestSeq;

    final request = _resolveSummaryRequest(groupId);
    if (!request.shouldRequest) {
      if (mounted && _summary != null) {
        setState(() => _summary = null);
      }
      return;
    }

    try {
      final response =
          await OpenApiClient.client.getReceiptApi().getReceiptSummaryForGroup(
                groupId: int.parse(groupId),
                receiptSummaryCommand: _receiptListModel.receiptSummaryCommand(
                  configurationGroupId: request.configurationGroupId,
                  canFilterCustomFields: _canFilterCustomFields,
                ),
              );
      // A response that is no longer the latest is dropped rather than painted.
      if (!mounted || seq != _summaryRequestSeq) {
        return;
      }
      setState(() => _summary = response.data);
    } catch (_) {
      // Swallowed rather than rethrown: an unhandled DioException from a setState-driven
      // fetch takes the whole receipts screen down, and a block of totals is not worth
      // interrupting someone browsing receipts over.
      //
      // But the figures are CLEARED, not kept -- and this is where mobile deliberately
      // DIVERGES from the desktop. Desktop's catchError leaves the last good figures on
      // screen because its HTTP interceptor tells the user the refresh failed; mobile
      // installs no interceptor, so keeping them would render the PREVIOUS filter's
      // totals beside the new filter's list with nothing to say they are stale.
      // "Covers the whole current filter result set" is the block's entire contract, so
      // showing nothing is the honest degradation and showing wrong numbers is not.
      //
      // Guarded exactly like the success path: a response that is no longer the latest
      // must not clear a newer one's figures. The group latch is released with it, so a
      // fetch that did not happen is never recorded as "this group is done".
      if (!mounted || seq != _summaryRequestSeq) {
        return;
      }
      setState(() {
        _summary = null;
        _summaryGroupId = null;
      });
    }
  }

  /// Changing the configuration changes the breakdown's shape, never the data -- so this
  /// refreshes the summary ONLY, and must not go through _refreshCallback.
  void _onConfigGroupSelected(int groupId) {
    // setState, not a notifying write. The model write stays silent so it cannot reach
    // _refreshForFilterChange and refetch the LIST as well -- but something still has to
    // repaint, because ReceiptSummaryBar reads selectedConfigGroupId off its widget and
    // nothing else rebuilds this State until the response lands. Without it the tapped
    // chip stays unhighlighted for the whole round trip, and forever if the request fails.
    setState(() => _receiptListModel.setSummaryConfigGroupId(groupId, false));
    _fetchSummary(getGroupId(context));
  }

  /// Loads the custom field catalog when an applied custom condition names a
  /// field it does not list, so its chip can show the field's name rather than
  /// "Custom field 12". The filter screen loads the catalog whenever it opens,
  /// so this only runs when the list is reached without it -- after a restart
  /// of the screen stack, say.
  ///
  /// After a SUCCESSFUL load the applied conditions are pruned against it: a
  /// field that is still missing was deleted, and its condition would match
  /// nothing. A failed load reads as an empty catalog, so it prunes nothing.
  Future<void> _loadCatalogForChips() async {
    if (_catalogRequested ||
        _customFieldModel.isLoading ||
        !_canFilterCustomFields) {
      return;
    }

    final known = {for (final field in _customFieldModel.customFields) field.id};
    final missing = _receiptListModel.customFieldFilter.keys
        .any((id) => !known.contains(id));
    if (!missing) {
      return;
    }

    _catalogRequested = true;
    await _customFieldModel.loadCustomFields();
    if (!mounted) {
      return;
    }

    if (!_customFieldModel.loadFailed) {
      // Notifies only when it drops something, which refetches the list.
      _receiptListModel.pruneCustomFieldFilter(_customFieldModel.customFields);
    }
    setState(() {});
  }

  List<ReceiptFilterChip> _buildFilterChips() {
    return [
      ...buildReceiptFilterChips(_receiptListModel.filter),
      if (_canFilterCustomFields)
        ...buildCustomFieldFilterChips(_receiptListModel.customFieldFilter,
            _customFieldModel.customFields),
    ];
  }

  /// A chip's X: removes that one condition, which notifies and so refetches
  /// once through [_refreshForFilterChange].
  void _removeFilterChip(String key) {
    final groupId = getGroupId(context);
    final customFieldId = customFieldIdFromChipKey(key);

    if (customFieldId != null) {
      _receiptListModel.setCustomFieldFilter(customFieldId, null,
          groupId: groupId);
    } else {
      _receiptListModel.setFilterField(key, null, groupId: groupId);
    }
  }

  /// "Clear filters": every condition, built-in and custom, in ONE write so the
  /// list refetches once. Deliberately not [ReceiptListModel.clearFilter],
  /// which also re-points the month stepper at its default date field -- a
  /// view choice, not a condition, and not the user's to lose here.
  void _clearAllFilters() {
    _receiptListModel.setFilter({}, true,
        groupId: getGroupId(context), customFields: {});
  }

  /// The quick date control: a month stepper over the date field the chip row
  /// below points it at.
  ///
  /// Mirrors desktop's `.receipts-quick-date`, which reads left to right as
  /// "September 2026 ... on Receipt Date"; on a phone the two stack instead, so
  /// it reads top to bottom.
  Widget buildMonthStepper() {
    final month = monthFromCondition(_receiptListModel.quickDateCondition);

    return ReceiptMonthStepper(
      month: month,
      label: buildMonthStepperLabel(month),
      // Not `month != null`: a condition the stepper cannot describe is still
      // one the user needs a way out of.
      hasCondition: _receiptListModel.quickDateCondition != null,
      onMonthSelected: applyMonth,
      onAllTimeSelected: () => applyMonth(null),
      onLabelPressed: openMonthPicker,
    );
  }

  /// "September 2026" for a whole calendar month, "Custom" for a condition the
  /// stepper cannot describe, "All time" for no condition at all.
  ///
  /// A condition it cannot describe still has to read as a filter -- the
  /// stepper never hides and never silently drops one.
  String buildMonthStepperLabel(FilterMonth? month) {
    if (month != null) {
      return filterMonthLabel(month);
    }

    return _receiptListModel.quickDateCondition == null ? "All time" : "Custom";
  }

  /// Writes [month] onto the field the control is pointed at, or clears it.
  ///
  /// The quick control IS its field's filter, so it overwrites whatever was
  /// there. `setFilterField` notifies, which refetches once through
  /// [_refreshForFilterChange].
  void applyMonth(FilterMonth? month) {
    _receiptListModel.setFilterField(
      _receiptListModel.quickDateField,
      month == null ? null : monthFilterCondition(month),
      groupId: getGroupId(context),
    );
  }

  Future<void> openMonthPicker() async {
    final result = await showReceiptMonthPickerSheet(
      context,
      selected: monthFromCondition(_receiptListModel.quickDateCondition),
    );

    // A dismissal changes nothing. `applyMonth` reads the route for the group
    // id, so bail if the sheet outlived this widget.
    if (result == null || !mounted) {
      return;
    }

    applyMonth(result.isAllTime ? null : result.month);
  }

  /// Horizontally scrollable: three chips do not fit a narrow phone, and an
  /// unscrollable `Row` overflows rather than truncating.
  Widget buildSortFilterBar() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          buildQuickDateFieldChip(),
          SizedBox(
            width: 4,
          ),
          buildSortChip(),
          SizedBox(
            width: 4,
          ),
          buildSortDirectionChip()
        ],
      ),
    );
  }

  /// Which date field the stepper reads and writes.
  ///
  /// Switching is deliberately non-destructive and refetches nothing: it
  /// changes no condition, only which one the stepper describes, so a Receipt
  /// Date filter survives a move to Resolved Date and stays applied. The
  /// `setState` is only to repaint this bar and the label above it.
  ///
  /// The label is prefixed with "On" because [receiptSortOptions] names the
  /// same three columns identically -- sorting by Receipt Date would otherwise
  /// put two chips reading "Receipt Date" side by side, meaning different
  /// things. Desktop needs no prefix: its picker sits against the stepper and
  /// reads "September 2026 ... on Receipt Date" in one line, which the two rows
  /// here cannot.
  Widget buildQuickDateFieldChip() {
    final selected = _receiptListModel.quickDateField;
    final label = receiptDateFilterFields
        .firstWhere((field) => field.key == selected,
            orElse: () => receiptDateFilterFields.first)
        .label;

    return PopupMenuButton<String>(
      key: const ValueKey("receipt-quick-date-field"),
      tooltip: "Choose which date field to filter on",
      child: Chip(
        avatar: Icon(Icons.event, size: 18),
        label: Text("On $label"),
      ),
      itemBuilder: (context) => receiptDateFilterFields.map((field) {
        return PopupMenuItem(
          key: ValueKey("receipt-quick-date-field-${field.key}"),
          value: field.key,
          child: Row(
            children: [
              Icon(field.key == selected ? Icons.check : null, size: 18),
              SizedBox(width: 8),
              Text(field.label),
            ],
          ),
        );
      }).toList(),
      onSelected: (value) {
        _receiptListModel.setQuickDateField(value, false,
            groupId: getGroupId(context));
        setState(() {});
      },
    );
  }

  Widget buildSortDirectionChip() {
    var direction =
        Provider.of<ReceiptListModel>(context, listen: false).sortDirection;
    return PopupMenuButton(
      child: Chip(
        label: Text(
            direction == api.SortDirection.asc ? "Ascending" : "Descending"),
      ),
      itemBuilder: (context) {
        return [
          PopupMenuItem(
            child: Text("Sort Ascending"),
            value: api.SortDirection.asc,
          ),
          PopupMenuItem(
            child: Text("Sort Descending"),
            value: api.SortDirection.desc,
          ),
        ];
      },
      onSelected: (value) {
        var model = Provider.of<ReceiptListModel>(context, listen: false);
        model.setSortDirection(value, false);
        _refreshCallback?.call();
      },
    );
  }

  Widget buildSortChip() {
    return PopupMenuButton(
      child: Chip(
        label: Text(getSortChipText()),
      ),
      itemBuilder: (context) => receiptSortOptions.map((option) {
        return PopupMenuItem(
          child: Text("Sort by ${option.displayLabel}"),
          value: option.columnName,
        );
      }).toList(),
      onSelected: (value) {
        var model = Provider.of<ReceiptListModel>(context, listen: false);
        model.setOrderBy(value, false);
        _refreshCallback?.call();
      },
    );
  }

  String getSortChipText() {
    var model = Provider.of<ReceiptListModel>(context, listen: false);
    var orderBy = model.orderBy;

    var option = receiptSortOptions.firstWhere(
      (element) => element.columnName == orderBy,
      orElse: () => receiptSortOptions.first,
    );

    return option.displayLabel;
  }

  /// Null unless the server says the configuration group has the summary turned on.
  /// `enabled: false` arrives as a normal 200 with zeroed rows, so a client with stale
  /// group settings renders nothing rather than surfacing an error.
  Widget? _buildSummaryBar() {
    final summary = _summary;
    if (summary == null || !summary.enabled) {
      return null;
    }

    final groupId = getGroupId(context);
    final groupModel = Provider.of<GroupModel>(context, listen: false);
    // Chips only where there is a choice to make: the All group, which borrows a
    // configuration. A real group configures itself.
    final configGroups =
        isAllGroupId(groupModel, groupId) ? summaryConfigGroups(groupModel) : <api.Group>[];

    return ReceiptSummaryBar(
      summary: summary,
      atTop: isReceiptSummaryAtTop(summary.position),
      configGroups: configGroups,
      // The pick, not the last response's configurationGroupId: otherwise a tap leaves the
      // previous chip highlighted for the whole round trip, and stays there forever if the
      // request fails -- with the model and the UI silently disagreeing.
      selectedConfigGroupId:
          _receiptListModel.summaryConfigGroupId ?? summary.configurationGroupId,
      onConfigGroupSelected: _onConfigGroupSelected,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bar = _buildSummaryBar();
    final atTop = bar != null && isReceiptSummaryAtTop(_summary?.position);

    return Column(
      children: [
        buildMonthStepper(),
        buildSortFilterBar(),
        // Always mounted, collapsing to nothing without chips, so the paged list
        // keeps its place among its siblings as filters come and go. Listens to
        // the catalog on its own: a rename changes a chip's label but no
        // condition, so nothing else would rebuild it -- and only the bar
        // rebuilds, so the list does not refetch.
        Consumer<CustomFieldModel>(
          builder: (context, _, __) => ActiveReceiptFilterBar(
            chips: _buildFilterChips(),
            matchCount: _matchCount,
            onRemove: _removeFilterChip,
            onClearAll: _clearAllFilters,
          ),
        ),
        // Both slots are PINNED for free: PagedDataList returns an Expanded, so it takes
        // the remaining height and the bar never scrolls with the list. That is what
        // makes the bottom position reachable at all under infinite scroll -- and it is
        // why _pagedListKey exists; see its doc comment.
        if (atTop) bar,
        PagedDataList(
          key: _pagedListKey,
          onRefreshCallbackSet: (callback) {
            _refreshCallback = callback;
          },
          onTotalCountChanged: (count) {
            if (mounted && count != _matchCount) {
              setState(() => _matchCount = count);
            }
          },
          noItemsFoundText: _receiptListModel.hasActiveFilter(
                  canFilterCustomFields: _canFilterCustomFields)
              ? "No receipts match this filter"
              : "No receipts found",
          listItemBuilder: (context, receipt, index) {
            return ReceiptListItem(
                receipt: receipt.anyOf.values[0] as api.Receipt);
          },
          getPagedDataFuture: (pageKey) {
            var model = Provider.of<ReceiptListModel>(context, listen: false);
            model.setPage(pageKey, false);
            var command = model.receiptPagedRequestCommand(
                canFilterCustomFields: _canFilterCustomFields);

            return OpenApiClient.client.getReceiptApi().getReceiptsForGroup(
                  groupId: int.parse(getGroupId(context)),
                  receiptPagedRequestCommand: command,
                );
          },
        ),
        if (bar != null && !atTop) bar,
      ],
    );
  }
}
