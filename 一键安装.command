#!/bin/bash
# 双击运行：用原生 Swift 的 SiriAIUltraNative 安装。会要求输入 Mac 管理员密码。
cd "$(dirname "$0")"
NATIVE_BIN="./Native/bin/SiriAIUltraNative"
RESOURCES="./第三方源码/siri-llm/dist"
if [ ! -x "$NATIVE_BIN" ]; then
	echo "找不到 Native/bin/SiriAIUltraNative。"
	echo "请在 Xcode 里构建 SiriAIUltraNative，或先运行 scripts/build-native.sh。"
	read -r -p "按回车关闭窗口…" _
	exit 1
fi
if [ -d "$RESOURCES" ]; then
	"$NATIVE_BIN" install --resources "$RESOURCES" "$@"
else
	"$NATIVE_BIN" install "$@"
fi
status=$?
echo "按回车关闭窗口…"
read -r _
exit "$status"
