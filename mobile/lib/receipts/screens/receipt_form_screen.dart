import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/client/client.dart';
import 'package:receipt_wrangler_mobile/models/context_model.dart';
import 'package:receipt_wrangler_mobile/models/custom_field_model.dart';
import 'package:receipt_wrangler_mobile/models/receipt_model.dart';
import 'package:receipt_wrangler_mobile/receipts/nav/receipt_app_bar.dart';
import 'package:receipt_wrangler_mobile/receipts/nav/receipt_app_bar_action_builder.dart';
import 'package:receipt_wrangler_mobile/receipts/nav/receipt_bottom_sheet_builder.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/quick_scan_unavailable_banner.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/receipt_form.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/circular_loading_progress.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/screen_wrapper.dart';
import 'package:receipt_wrangler_mobile/utils/snackbar.dart';

class ReceiptFormScreen extends StatefulWidget {
  const ReceiptFormScreen({super.key});

  @override
  State<ReceiptFormScreen> createState() => _ReceiptFormScreen();
}

class _ReceiptFormScreen extends State<ReceiptFormScreen> {
  late final Future<List<dynamic>> _coordinatedFuture = _loadData();
  bool _errorHandled = false;

  Future<List<dynamic>> _loadData() async {
    var customFieldModel = Provider.of<CustomFieldModel>(context, listen: false);
    var state = GoRouterState.of(context);
    var receiptId = state.pathParameters['receiptId'] ?? "0";

    Future<void> customFieldsFuture = Future.value(null);
    if (!customFieldModel.isLoading) {
      customFieldsFuture = customFieldModel.loadCustomFields().catchError((error) {
        debugPrint('Custom fields loading failed: $error');
        return null; // Continue with empty custom fields
      });
    }

    Future<api.Receipt?> receiptFuture = Future.value(null);
    if (receiptId != "0") {
      receiptFuture = OpenApiClient.client
          .getReceiptApi()
          .getReceiptById(
              receiptId: int.parse(state.pathParameters['receiptId'] as String))
          .then((response) => response.data)
          .catchError((error) {
        debugPrint('Receipt loading failed: $error');
        throw error; // Receipt failure should trigger error state
      });
    }

    // Combine both futures - wait for both to complete
    // Custom field errors are handled gracefully, receipt errors bubble up
    return Future.wait([
      customFieldsFuture,
      receiptFuture,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    EdgeInsets? padding;

    var contextModel = Provider.of<ContextModel>(context, listen: false);
    var receiptModel = Provider.of<ReceiptModel>(context, listen: false);
    var customFieldModel = Provider.of<CustomFieldModel>(context, listen: false);

    var state = GoRouterState.of(context);
    var actionBuilder = ReceiptAppBarActionBuilder(context, receiptModel);
    var bottomSheetBuilder = ReceiptBottomSheetBuilder(context, receiptModel);

    contextModel.setShellContext(context);

    return FutureBuilder<List<dynamic>>(
        future: _coordinatedFuture,
        builder: (context, snapshot) {
          var isReady = snapshot.connectionState == ConnectionState.done;

          // Extract receipt data from combined result
          api.Receipt? receiptData;
          if (isReady && snapshot.hasData && snapshot.data!.length > 1) {
            receiptData = snapshot.data![1] as api.Receipt?;
          }

          // Hydrate the model from the fetched receipt only when the model
          // does not already hold THIS screen's receipt. This builder
          // re-runs on every screen rebuild (e.g. when a modal bottom sheet
          // above pops) with the SAME cached `receiptData` snapshot --
          // re-hydrating unconditionally clobbers in-progress model
          // mutations: Quick Actions split items were wiped back to the
          // fetched (empty) item list before the save could read them,
          // silently losing the entire split. Guarding on receipt identity
          // (not a hydrate-once flag) still restores consistent data when
          // something else swaps the model out from under a mounted screen:
          // the app bar's back arrow calls resetModel() BEFORE navigating
          // (receipt_app_bar.dart), and the departing form would otherwise
          // rebuild against the default receipt and trip dropdown
          // initialValue asserts. Same hazard class as the form-key guard
          // in receipt_model.dart's setReceipt.
          if (isReady &&
              receiptData != null &&
              receiptModel.receipt.id != receiptData.id) {
            receiptModel.setReceipt(receiptData, false);
          }

          if (isReady && snapshot.hasError && !_errorHandled) {
            _errorHandled = true;
            // showSnackBar and context.go cannot run during build — both
            // mutate framework state (ScaffoldMessenger, Navigator).
            // Defer to the next frame and gate on a flag so the sticky
            // error snapshot doesn't re-fire on subsequent rebuilds.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              showErrorSnackbar(context, 'Failed to load receipt');
              context.go('/');
            });
          }

          var showChild = isReady && !customFieldModel.isLoading;

          // Present only when the Scan entry point fell through to manual entry
          // because Quick Scan couldn't run -- it explains why.
          final quickScanBanner =
              QuickScanUnavailableBanner.fromRouteExtra(state.extra);

          return ScreenWrapper(
            appBarWidget:
                ReceiptAppBar(actions: actionBuilder.buildAppBarMenu(state)),
            bodyPadding: padding,
            bottomSheetWidget: bottomSheetBuilder.buildBottomSheet(state),
            child: showChild
                ? SingleChildScrollView(
                    child: Column(
                      children: [
                        if (quickScanBanner != null) quickScanBanner,
                        const ReceiptForm(),
                      ],
                    ),
                  )
                : const CircularLoadingProgress(),
          );
        });
  }
}
