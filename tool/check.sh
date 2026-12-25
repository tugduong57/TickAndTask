#!/usr/bin/env bash
# Checks to run before opening or merging a PR (macOS/Linux): bash tool/check.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

echo '== flutter pub get'; flutter pub get
echo '== build_runner'; dart run build_runner build
echo '== generated database code is committed'
git diff --exit-code lib/data/db/database.g.dart
echo '== flutter analyze'; flutter analyze
echo '== flutter analyze packages/tick_bubble'; flutter analyze packages/tick_bubble
echo '== flutter test'; flutter test
echo 'All checks passed.'
