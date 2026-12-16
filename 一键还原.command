#!/bin/bash
# 双击运行：还原 hosts、证书信任、LaunchDaemon、命令和本地数据。
cd "$(dirname "$0")"
if [ -x /usr/local/bin/siriaiultra ]; then
	/usr/local/bin/siriaiultra restore
	status=$?
	echo "按回车关闭窗口…"
	read -r _
	exit "$status"
fi
if command -v node >/dev/null 2>&1; then
	NODE="$(command -v node)"
elif [ -x /usr/local/bin/node ]; then
	NODE=/usr/local/bin/node
else
	echo "找不到 Node.js，也找不到已安装的 siriaiultra 命令。"
	read -r -p "按回车关闭窗口…" _
	exit 1
fi
"$NODE" ./bin/siriaiultra.mjs restore
status=$?
echo "按回车关闭窗口…"
read -r _
exit "$status"
