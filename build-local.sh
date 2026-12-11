#!/bin/bash
# Local unsigned IPA build for HomGram (macOS + Xcode 26/27).
# Usage:  bash build-local.sh
set -euo pipefail

cd "$(dirname "$0")"

echo "== Xcode =="
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version || true

echo "== Submodules =="
git submodule sync --recursive
git submodule update --init --recursive --depth 1 || git submodule update --init --recursive

echo "== Fake codesigning certificates =="
python3 build-system/Make/ImportCertificates.py --path build-system/fake-codesigning/certs

echo "== Building HomGram (release_arm64, unsigned) =="
set -o pipefail
python3 -u build-system/Make/Make.py \
  --overrideXcodeVersion \
  --overrideBazelVersion \
  build \
  --configurationPath=build-system/telegram-analytics-configuration.json \
  --codesigningInformationPath=build-system/fake-codesigning \
  --configuration=release_arm64 \
  --buildNumber=10000 2>&1 | tee build-local.log

echo "== Locating IPA =="
IPA="$(find bazel-out -name 'Telegram.ipa' -path '*applebin_ios*' -print -quit || true)"
if [ -z "$IPA" ]; then
  echo "IPA not found. Check build-local.log"
  exit 1
fi
cp "$IPA" ./HomGram-unsigned.ipa
ls -lh ./HomGram-unsigned.ipa
echo "Done: $(pwd)/HomGram-unsigned.ipa"
