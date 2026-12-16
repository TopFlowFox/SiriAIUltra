#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

# 构建原生 Swift 版（Release）并复制到 Native/bin，供一键安装脚本使用。
xcodebuild \
	-project Native/SiriAIUltraNative.xcodeproj \
	-scheme SiriAIUltraNative \
	-configuration Release \
	-derivedDataPath Native/build \
	-arch arm64 -arch x86_64 \
	ONLY_ACTIVE_ARCH=NO \
	CODE_SIGNING_ALLOWED=NO \
	build

BIN="Native/build/Build/Products/Release/SiriAIUltraNative"
mkdir -p Native/bin
cp "$BIN" Native/bin/SiriAIUltraNative
chmod 755 Native/bin/SiriAIUltraNative
echo "已生成 Native/bin/SiriAIUltraNative"
