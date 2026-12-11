import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:openapi/openapi.dart' as api;

class PagedDataList extends StatefulWidget {
  const PagedDataList({
    super.key,
    required this.getPagedDataFuture,
    required this.listItemBuilder,
    required this.noItemsFoundText,
    this.onRefreshCallbackSet,
    this.onTotalCountChanged,
  });

  final Future<Response<api.PagedData>> Function(int) getPagedDataFuture;

  final Widget Function(BuildContext, api.PagedDataDataInner, int)
      listItemBuilder;

  final String noItemsFoundText;

  final void Function(VoidCallback)? onRefreshCallbackSet;

  /// Called with the server's `totalCount` for the current query, each time a
  /// page of it arrives. A response to a query that has since been refreshed
  /// away is never reported.
  final void Function(int totalCount)? onTotalCountChanged;

  @override
  _PagedDataListState createState() {
    return _PagedDataListState();
  }
}

class _PagedDataListState extends State<PagedDataList> {
  late final PagingController<int, api.PagedDataDataInner> _pagingController;
  int? _totalCount;

  /// Bumped by every refresh, so a page requested before it can tell, when it
  /// lands, that it answers a query that is no longer showing. The controller
  /// already drops such a page's items; this keeps its total out of
  /// [_totalCount] and away from [PagedDataList.onTotalCountChanged] as well.
  int _generation = 0;

  @override
  void initState() {
    super.initState();

    _pagingController = PagingController<int, api.PagedDataDataInner>(
      getNextPageKey: (state) {
        if (_totalCount == null) return state.nextIntPageKey;
        final itemsLength = state.items?.length ?? 0;
        if (itemsLength >= _totalCount!) return null;
        return state.nextIntPageKey;
      },
      fetchPage: (pageKey) async {
        final generation = _generation;
        final response = await widget.getPagedDataFuture(pageKey);
        if (generation != _generation || !mounted) {
          return [];
        }
        if (response.data != null) {
          _totalCount = response.data!.totalCount;
          widget.onTotalCountChanged?.call(response.data!.totalCount);
          return response.data!.data.toList();
        }
        return [];
      },
    );

    // Provide refresh callback to parent widget
    widget.onRefreshCallbackSet?.call(() {
      // A refresh re-derives the total from the first page, so the old one must
      // not outlive it. getNextPageKey stops paging once the loaded items reach
      // _totalCount -- and after a refresh clears the items, a stale total of 0
      // still satisfies `0 >= 0`, so NO page is ever requested again and the
      // list stays permanently empty. Sorting cannot reach a zero total, which
      // is why this only surfaced once the list could be filtered.
      _generation++;
      _totalCount = null;
      _pagingController.refresh();

      // The layout refetches only when the state it is handed differs from the
      // one it last built. A refresh landing after the first fetch started but
      // before any frame showed it loading resets to exactly that built state,
      // so nothing would restart page 1 and the dropped fetch never ends it.
      // Normally the layout's own fetch is already in flight by now; the guard
      // makes this a no-op then (as does fetchNextPage's own in-flight check),
      // and it can never fetch past page 1.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final state = _pagingController.value;
        if (mounted && state.pages == null && !state.isLoading) {
          _pagingController.fetchNextPage();
        }
      });
    });
  }

  @override
  void dispose() {
    _pagingController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: PagingListener<int, api.PagedDataDataInner>(
        controller: _pagingController,
        builder: (context, state, fetchNextPage) {
          return PagedListView<int, api.PagedDataDataInner>(
            state: state,
            fetchNextPage: fetchNextPage,
            builderDelegate: PagedChildBuilderDelegate<api.PagedDataDataInner>(
              itemBuilder: (context, item, index) {
                return widget.listItemBuilder(context, item, index);
              },
              noItemsFoundIndicatorBuilder: (context) => Center(
                child: Text(widget.noItemsFoundText),
              ),
              invisibleItemsThreshold: 5,
            ),
          );
        },
      ),
    );
  }
}
