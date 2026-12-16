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
if [ -x "./Native/bin/SiriAIUltraNative" ]; then
	./Native/bin/SiriAIUltraNative restore
	status=$?
	echo "按回车关闭窗口…"
	read -r _
	exit "$status"
fi
echo "找不到已安装的 siriaiultra，也找不到 Native/bin/SiriAIUltraNative。"
read -r -p "按回车关闭窗口…" _
exit 1
