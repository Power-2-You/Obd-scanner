#!/usr/bin/env bash
# Puts the right privacy manifest in the iOS app before an archive.
#   tool/privacy_manifest.sh a      App Store 1.0 build (no accounts, no AI):
#                                   collects nothing. This is the committed one.
#   tool/privacy_manifest.sh full   A build with SUPABASE_URL (accounts,
#                                   backup, marketing): declares everything.
# The App Store Connect "App Privacy" answers must match the one you ship
# (docs/APP_STORE.md, "App Privacy").
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
  a) src=ios/privacy/PrivacyInfo.build-a.xcprivacy ;;
  full) src=ios/privacy/PrivacyInfo.full.xcprivacy ;;
  *) echo "usage: $0 a|full" >&2; exit 2 ;;
esac
cp "$src" ios/Runner/PrivacyInfo.xcprivacy
echo "ios/Runner/PrivacyInfo.xcprivacy is now $(basename "$src")"
