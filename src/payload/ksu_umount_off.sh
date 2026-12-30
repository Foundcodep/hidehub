#!/system/bin/sh
# 安装/操作时执行：
#   只对「当前正在使用的 KernelSU 管理器」执行：
#     关闭「卸载模块（内核级）」 = kernel_umount 0
#     打开「隐藏 SELinux」      = selinux_hide 1
#   本机同时装了 FinaSU 也没关系：按当前实际使用的管理器识别，
#   不会因为多装一个 FinaSU 就跳过 KernelSU 的设置。
# 可选：DRY_RUN=1 只检测不修改

MODDIR=${0%/*}
say() {
    if command -v ui_print >/dev/null 2>&1; then ui_print "$1"; else echo "$1"; fi
}

AIN_MGR=""
AIN_MGR_NAME="未知"
LIB="$MODDIR/../lib.sh"
if [ -f "$LIB" ]; then
    . "$LIB"
    AIN_MODID=hidehub
    AIN_STATE_DIR=/data/adb/hidehub
    mkdir -p "$AIN_STATE_DIR" 2>/dev/null
    AIN_LOG=$AIN_STATE_DIR/install.log
    AIN_PAYLOAD="$MODDIR"
    ain_detect_manager
fi

if [ "$AIN_MGR" != "ksu" ]; then
    say "- 当前管理器：$AIN_MGR_NAME（不是 KernelSU），跳过内核特性修改"
    exit 0
fi
say "- 检测到 KernelSU 管理器：$AIN_MGR_NAME"

KS=""
for c in /data/adb/ksud /data/adb/ksu/bin/ksud /data/adb/ksu/bin/ksu; do
    if [ -x "$c" ]; then KS="$c"; break; fi
done
[ -n "$KS" ] || KS=$(command -v ksud 2>/dev/null)
if [ -z "$KS" ]; then
    say "! 未找到 ksud，跳过"
    exit 0
fi

if [ "$DRY_RUN" = "1" ]; then
    say "- DRY_RUN=1：将设置 kernel_umount=0、selinux_hide=1（不实际修改）"
    exit 0
fi

# 关闭 卸载模块（内核级）
if "$KS" feature set kernel_umount 0 >/dev/null 2>&1; then
    say "- 已关闭「卸载模块（内核级）」：kernel_umount=0"
else
    say "! kernel_umount 设置失败"
fi

# 打开 隐藏 SELinux
if "$KS" feature set selinux_hide 1 >/dev/null 2>&1; then
    say "- 已打开「隐藏 SELinux」：selinux_hide=1"
else
    say "! selinux_hide 设置失败（当前内核可能不支持）"
fi

"$KS" feature save >/dev/null 2>&1 && say "- 已保存内核特性配置（重启后保持）"

A=$(  "$KS" feature get kernel_umount 2>/dev/null | sed -n 's/^Value: *//p' | head -n 1 | tr -d '\r ')
B=$(  "$KS" feature get selinux_hide  2>/dev/null | sed -n 's/^Value: *//p' | head -n 1 | tr -d '\r ')
say "- 当前值：kernel_umount=${A:-未知}  selinux_hide=${B:-未知}"
say "- 完成，本模块不常驻，不需要可随时卸载"
exit 0
