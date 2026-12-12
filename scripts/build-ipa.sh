#!/usr/bin/env bash
# 在有 Xcode 的 Mac 上运行：一条命令出 IPA
# 用法：
#   TEAM_ID=你的10位TeamID METHOD=development bash scripts/build-ipa.sh
#   METHOD 可选：development（真机调试）/ ad-hoc（加过 UDID 的设备）/ app-store（上传用）
set -euo pipefail
cd "$(dirname "$0")/.."

command -v xcodegen >/dev/null 2>&1 || { echo "缺少 xcodegen：先 brew install xcodegen"; exit 1; }
: "${TEAM_ID:?请设置 TEAM_ID，例如 TEAM_ID=ABCDE12345}"
METHOD="${METHOD:-development}"

xcodegen generate

xcodebuild \
  -project ServerOps.xcodeproj \
  -scheme ServerOps \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath build/ServerOps.xcarchive \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_STYLE=Automatic \
  -allowProvisioningUpdates \
  archive

sed "s/__METHOD__/${METHOD}/; s/__TEAM_ID__/${TEAM_ID}/" scripts/ExportOptions.plist > build/ExportOptions.plist

xcodebuild -exportArchive \
  -archivePath build/ServerOps.xcarchive \
  -exportPath build/ipa \
  -exportOptionsPlist build/ExportOptions.plist \
  -allowProvisioningUpdates

echo
echo "✅ IPA 在这里：build/ipa/ServerOps.ipa"
