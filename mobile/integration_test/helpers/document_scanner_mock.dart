import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'platform_mocks.dart';

/// Stubs the `cunning_document_scanner` method channel so Quick Scan's
/// "add a photo" action (`scanImagesMultiPart` → `CunningDocumentScanner.scanDocuments`)
/// returns a fixed on-disk image instead of driving the native camera scanner.
///
/// This used to be the *only* way to feed an image into the Quick Scan sheet on
/// Linux desktop, because the sheet's upload icon hard-threw "Unsupported
/// platform" before it reached `file_selector`. That switch is gone (see
/// `mobile/CLAUDE.md` → "Picking receipt files"), so `installFileSelectorMock`
/// now works on desktop too. Reach for this one when a spec wants the scanner
/// specifically, or a source neither picker mock covers.
///
/// We also grant camera/gallery permission here via
/// [installCameraGalleryPermissionMocks] on **every** platform, so no native
/// permission dialog can open in a headless test. On Linux
/// `installLinuxDesktopMocks` already grants it. The grant dates from
/// cunning_document_scanner 2.x, whose `getPictures` requested
/// `Permission.camera` Dart-side and collided with an app-init request
/// (`ERROR_ALREADY_REQUESTING_PERMISSIONS`); 3.x checks the camera natively, and
/// the channel mock below bypasses that entirely, but granting up front still
/// keeps every permission_handler call on these paths instant.
///
/// A real temp file is written to disk (not `XFile.fromData`) so `MultipartFile.fromPath`
/// / `File.readAsBytes` behave exactly like the production picker. The bundled
/// `assets/test/sample.png` (16x16 RGBA PNG) ships with the app, so `rootBundle.load`
/// works on every target; the process-scoped tempdir is cleaned up by the OS.
Future<void> installDocumentScannerMock({
  Uint8List? bytes,
  String name = 'sample.png',
}) async {
  installCameraGalleryPermissionMocks();

  final pngBytes = bytes ??
      (await rootBundle.load('assets/test/sample.png')).buffer.asUint8List();
  final tempDir = await Directory.systemTemp.createTemp('doc_scanner_mock_');
  final tempFile = File('${tempDir.path}/$name');
  await tempFile.writeAsBytes(pngBytes, flush: true);

  installDocumentScannerChannelMock(<String>[tempFile.path]);
}
