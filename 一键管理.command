#!/bin/bash
# SiriAIUltra 原生 Swift 版：交互式安装 / 卸载管理工具。
# 在 Finder 双击或在终端运行 ./一键管理.command，然后按提示输入数字。
cd "$(dirname "$0")" || exit 1

NATIVE_BIN="./Native/bin/SiriAIUltraNative"
RESOURCES="./第三方源码/siri-llm/dist"

pause() {
	read -r -p "按回车返回菜单…" _ || true
}

show_summary() {
	local bin=""
	if [ -x "$NATIVE_BIN" ]; then
		bin="$NATIVE_BIN"
	elif [ -x /usr/local/bin/siriaiultra ]; then
		bin="/usr/local/bin/siriaiultra"
	fi
	if [ -z "$bin" ]; then
		echo "当前状态：找不到 Native/bin/SiriAIUltraNative"
		return
	fi
	printf '当前状态：'
	"$bin" status 2>/dev/null | grep -E '^(安装状态|服务状态|hosts 接管)：' | tr '\n' ' '
	echo
}

run_install() {
	if [ ! -x "$NATIVE_BIN" ]; then
		echo "找不到 $NATIVE_BIN，无法安装。"
		return 1
	fi
	echo
	if [ -d "$RESOURCES" ]; then
		"$NATIVE_BIN" install --resources "$RESOURCES"
	else
		"$NATIVE_BIN" install
	fi
	local rc=$?
	echo
	if [ "$rc" -eq 0 ]; then
		echo "操作完成：SiriAIUltra 已安装/更新。"
	else
		echo "安装/更新没有完成（退出码 $rc）。"
	fi
	return "$rc"
}

run_restore() {
	local answer=""
	read -r -p "确定卸载并还原吗？会移除 hosts 托管块、证书信任、后台服务和本地数据 [y/N]：" answer || return 0
	case "$answer" in
		y|Y|yes|YES)
			echo
			if [ -x "$NATIVE_BIN" ]; then
				"$NATIVE_BIN" restore
			elif [ -x /usr/local/bin/siriaiultra ]; then
				/usr/local/bin/siriaiultra restore
			else
				echo "找不到可用的 SiriAIUltra 程序，无法还原。"
				return 1
			fi
			local rc=$?
			echo
			if [ "$rc" -eq 0 ]; then
				echo "操作完成：SiriAIUltra 已卸载，系统已还原。"
			else
				echo "卸载/还原没有完成（退出码 $rc）。"
			fi
			return "$rc"
			;;
		*)
			echo "已取消卸载。"
			return 0
			;;
	esac
}

while true; do
	echo
	echo "================================================"
	echo "          SiriAIUltra 原生 Swift 版管理"
	echo "================================================"
	show_summary
	echo
	echo "  1) 安装 / 更新"
	echo "  2) 卸载 / 还原（停止服务并恢复系统设置）"
	echo "  3) 查看完整状态"
	echo "  4) 退出"
	echo
	read -r -p "请输入数字后按回车 [1-4]：" choice || { echo; echo "已退出。"; break; }
	case "$choice" in
		1)
			run_install
			pause
			;;
		2)
			run_restore
			pause
			;;
		3)
			echo
			if [ -x "$NATIVE_BIN" ]; then
				"$NATIVE_BIN" status
			elif [ -x /usr/local/bin/siriaiultra ]; then
				/usr/local/bin/siriaiultra status
			else
				echo "找不到可用的 SiriAIUltra 程序。"
			fi
			pause
			;;
		4|q|Q)
			echo "已退出。"
			break
			;;
		*)
			echo "无效输入，请输入 1、2、3 或 4。"
			;;
	esac
done
