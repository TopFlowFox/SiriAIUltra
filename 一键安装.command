#!/bin/bash
# 双击运行：进入项目目录并安装 SiriAIUltra。会要求输入 Mac 管理员密码。
cd "$(dirname "$0")"
if command -v node >/dev/null 2>&1; then
	NODE="$(command -v node)"
elif [ -x /usr/local/bin/node ]; then
	NODE=/usr/local/bin/node
else
	echo "找不到 Node.js。请先安装 Node 20.3 或更高版本。"
	read -r -p "按回车关闭窗口…" _
	exit 1
fi
if "$NODE" ./bin/siriaiultra.mjs install "$@"; then
	echo "安装完成。按回车关闭窗口…"
	read -r _
else
	status=$?
	echo "安装失败。按回车关闭窗口…"
	read -r _
	exit "$status"
fi
