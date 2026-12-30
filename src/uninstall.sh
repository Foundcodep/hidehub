#!/system/bin/sh
# 卸载：恢复被隐藏模块的 module.prop，并清理面板日志目录
for d in /data/adb/modules/*; do
  [ -f "$d/module.prop.hide" ] && mv -f "$d/module.prop.hide" "$d/module.prop" 2>/dev/null
done
rm -rf /data/adb/hidehub
exit 0
