#!/system/bin/sh
# 接管被隐藏模块的 boot-completed（隐藏 module.prop 后管理器不会执行它们的脚本）
M=/data/adb/modules
STATE=/data/adb/hidehub
LOG=$STATE/boot.log
[ -e "$M/hidehub/disable" ] && exit 0
mkdir -p "$STATE" 2>/dev/null
for id in susfs_allinone; do
  d=$M/$id
  [ -d "$d" ] || continue
  [ -f "$d/module.prop.hide" ] || continue
  [ -e "$d/disable" ] && continue
  if [ -f "$d/boot-completed.sh" ]; then
    ( export MODDIR="$d" BOOTMODE=true; cd "$d" 2>/dev/null; sh "$d/boot-completed.sh" ) >/dev/null 2>&1
    echo "bc $id rc=$?" >>"$LOG"
  fi
done


# SUSFS 管理器：开机后再对一遍自动配置（模块被更新覆盖、或 config.ini 被重置成默认值时补回来）
if [ -d "$M/susfs_allinone" ] && [ ! -e "$M/susfs_allinone/disable" ] && [ -f "$M/hidehub/lib.sh" ] &&
   [ -f "$M/hidehub/payload/config/susfs.conf" ]; then
  (
    sleep 2
    . "$M/hidehub/lib.sh"
    AIN_MODID=hidehub
    AIN_STATE_DIR=$STATE
    AIN_LOG=$STATE/install.log
    AIN_PAYLOAD=$M/hidehub/payload
    ain_apply_susfs >/dev/null 2>&1
    echo "bc susfs apply rc=$?" >>"$LOG"
  ) >/dev/null 2>&1 &
fi
exit 0
