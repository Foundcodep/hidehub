#!/system/bin/sh
# 「执行」按钮：重新写入全部配置（HMA / Zygisk Next / FuseHide / KSU / SUSFS 等）
# 子模块统一在面板的「子模块」区安装/更新：版本相同跳过，版本较新提示更新
MODDIR=${0%/*}
if [ "$(id -u)" != "0" ]; then
  echo "! 需要 root 权限"
  exit 1
fi
[ -f "$MODDIR/lib.sh" ] || { echo "! 缺少 lib.sh，模块可能已损坏"; exit 1; }
[ -d "$MODDIR/payload" ] || { echo "! 缺少 payload，模块可能已损坏"; exit 1; }
# 恢复可能被隐藏的模块，保证本包装好即可用
for _rd in /data/adb/modules/*; do
  _rdid=$(basename "$_rd")
  case "$_rdid" in nomount|dsh-ksu-bridge) continue ;; esac
  [ -f "$_rd/module.prop.hide" ] && mv -f "$_rd/module.prop.hide" "$_rd/module.prop" 2>/dev/null
done


. "$MODDIR/lib.sh"
AIN_MODID=hidehub
AIN_STATE_DIR=/data/adb/hidehub
AIN_LOG=$AIN_STATE_DIR/install.log
AIN_PAYLOAD="$MODDIR/payload"
ain_main config

if [ -f "$AIN_PAYLOAD/autoconfig.sh" ]; then
  echo "- 执行附加自动配置（MT 管理器 + FinaSU 功能页）"
  sh "$AIN_PAYLOAD/autoconfig.sh"
fi
[ -f "$AIN_PAYLOAD/ksu_umount_off.sh" ] && sh "$AIN_PAYLOAD/ksu_umount_off.sh"



# 只隐藏这些模块（面板 + Zygisk Next 保持显示；它们的脚本由本模块接管）
for _id in hma_oss_zygisk zygisk_fusehide susfs_allinone fgetpriority-next UFCS zygisk_lsposed YHGames SingBox_For_Magisk dsh-ksu-bridge ADK_MVP Aurora_clear cosa_injector OFreezer_Tombstone_Optimizer; do
  _d=/data/adb/modules/$_id
  [ -d "$_d" ] || continue
  [ -f "$_d/module.prop" ] && [ ! -f "$_d/module.prop.bak" ] && cp -f "$_d/module.prop" "$_d/module.prop.bak"; [ -f "$_d/module.prop" ] && mv -f "$_d/module.prop" "$_d/module.prop.hide" 2>/dev/null
done
# Zygisk Next 必须显示
if [ -f /data/adb/modules/zygisksu/module.prop.hide ]; then
  mv -f /data/adb/modules/zygisksu/module.prop.hide /data/adb/modules/zygisksu/module.prop 2>/dev/null
fi
# NoMount 元模块：保持软链有效，隐藏管理器列表条目
_nmd=/data/adb/modules/nomount
if [ -d "$_nmd" ]; then
  ln -sfn "$_nmd" /data/adb/metamodule 2>/dev/null
  [ -f "$_nmd/module.prop" ] && mv -f "$_nmd/module.prop" "$_nmd/module.prop.hide" 2>/dev/null
fi
# DSH Root Bridge：module.prop 隐藏后，重新拉起它的 root 服务
_dsb=/data/adb/modules/dsh-ksu-bridge
if [ -d "$_dsb" ] && [ ! -e "$_dsb/disable" ] && [ -f "$_dsb/action.sh" ]; then
  ( export MODDIR="$_dsb"; cd "$_dsb" 2>/dev/null; sh "$_dsb/action.sh" ) >/dev/null 2>&1
fi

echo "- 自动配置已重新执行完成（部分项重启后生效）"
exit 0
