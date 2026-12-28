#!/bin/sh
# 编一个 iOS 17 可用的未签名安装包：build/Awe-ios17.ipa
set -e
cd "$(dirname "$0")/.."
xcodegen generate -q
mkdir -p build
xcodebuild -project Awe.xcodeproj -scheme Awe -configuration Release -destination "generic/platform=iOS" \
  -derivedDataPath build/derived CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  COMPILER_INDEX_STORE_ENABLE=NO build 2>&1 | tee build/xcodebuild.log
# xcodebuild 在管道里会吞掉失败码，按日志判定
if grep -q '^** BUILD FAILED **' build/xcodebuild.log; then exit 1; fi
rm -rf build/Payload build/Awe-ios17.ipa
mkdir build/Payload
cp -R build/derived/Build/Products/Release-iphoneos/Awe.app build/Payload/
(cd build && zip -qry Awe-ios17.ipa Payload && rm -r Payload)
echo "build/Awe-ios17.ipa"
