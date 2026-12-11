#!/usr/bin/env bash
# Regenerates the custom-field-filter demo: one PNG still per screen, in light
# and dark, under build/custom-field-filter-shots/, and the committed GIF
# tool/custom-field-filter.gif.
# See mobile/CLAUDE.md -> "Recording a demo GIF" -> Route 2.
#
# Like record_quick_date_demo.sh this needs no ffmpeg, xdotool, Xvfb or a Linux
# desktop build: the frames are captured inside a widget test and encoded in
# pure Dart. The receipts endpoint is a filter-aware fake, so the list narrows
# because of what the client actually encoded.
#
# The explicit path is what keeps this out of CI: `flutter test` with no
# arguments scans only test/, so the demo never runs (and never rewrites the
# committed GIF) on a normal push.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter test tool/demo_capture/custom_field_filter_demo_test.dart

ls -la tool/custom-field-filter.gif "${CUSTOM_FIELD_FILTER_SHOT_DIR:-build/custom-field-filter-shots}"
