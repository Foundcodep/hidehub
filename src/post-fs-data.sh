#!/system/bin/sh
# 接管被隐藏模块的 post-fs-data（Zygisk Next 与面板由 KSU 自己执行）
M=/data/adb/modules
STATE=/data/adb/hidehub
LOG=$STATE/boot.log
KS=
for c in /data/adb/ksud /data/adb/ksu/bin/ksud; do [ -x "$c" ] && KS=$c && break; done
mkdir -p "$STATE" 2>/dev/null
[ -e "$M/hidehub/disable" ] && exit 0
# 新刷入后管理器解压可能不保留 ZIP 的执行位；在面板和下载器被调用前修复
HB="$M/hidehub"
if [ -d "$HB" ]; then
  chmod 0755 "$HB/bin" "$HB"/*.sh "$HB/payload"/*.sh 2>/dev/null
  chmod 0755 "$HB/bin/hub.sh" "$HB/bin/curl" "$HB/bin/curl-core" 2>/dev/null
fi
echo "pf $(date +%H:%M:%S) start" >>"$LOG"
# 每次开机把 LSPosed 放回管理器列表，保证它自己的开机脚本能正常跑（不自动安装管理器 APK）
_lsp=/data/adb/modules/zygisk_lsposed
if [ -d "$_lsp" ] && [ -f "$_lsp/module.prop.hide" ] && [ ! -f "$_lsp/module.prop" ]; then
  mv -f "$_lsp/module.prop.hide" "$_lsp/module.prop" 2>/dev/null
  chown 0:0 "$_lsp/module.prop" 2>/dev/null
  chmod 0644 "$_lsp/module.prop" 2>/dev/null
  echo "pf zygisk_lsposed restored for boot" >>"$LOG"
fi
# Zygisk Next 绝不能在开机时处于隐藏状态，否则 KSU 不会执行它的脚本、Zygisk 不会启动
# 若上次卡片隐藏过它，这里先恢复 module.prop，再手动补跑一次 post-fs-data
_zn=/data/adb/modules/zygisksu
if [ -f "$_zn/module.prop.hide" ] && [ ! -f "$_zn/module.prop" ]; then
  mv -f "$_zn/module.prop.hide" "$_zn/module.prop" 2>/dev/null
  chown 0:0 "$_zn/module.prop" 2>/dev/null
  chmod 0644 "$_zn/module.prop" 2>/dev/null
  if [ -f "$_zn/sepolicy.rule" ] && [ -x "$KS" ]; then
    "$KS" sepolicy apply "$_zn/sepolicy.rule" >/dev/null 2>&1
  fi
  if [ -f "$_zn/post-fs-data.sh" ]; then
    ( export MODDIR="$_zn" BOOTMODE=true; cd "$_zn" 2>/dev/null; sh "$_zn/post-fs-data.sh" ) >/dev/null 2>&1
  fi
  echo "pf zygisksu recovered and restored" >>"$LOG"
fi

# NoMount 元模块：KernelSU 先通过 /data/adb/metamodule 软链定位，保留软链即可；
# 隐藏 module.prop，让管理器模块列表不显示，面板子模块区仍可管理/更新。
_nmd=$M/nomount
if [ -d "$_nmd" ]; then
  ln -sfn "$_nmd" /data/adb/metamodule 2>/dev/null
  if [ -f "$_nmd/module.prop" ]; then
    [ -f "$_nmd/module.prop.bak" ] || cp -f "$_nmd/module.prop" "$_nmd/module.prop.bak" 2>/dev/null
    mv -f "$_nmd/module.prop" "$_nmd/module.prop.hide" 2>/dev/null
  fi
  echo "pf nomount hidden (metamodule symlink kept)" >>"$LOG"
fi
rm -f "$STATE/hidden.nomount" 2>/dev/null
for id in zygisk_fusehide hma_oss_zygisk susfs_allinone rkp_mfr_auto susfs_guard_lkm fgetpriority-next UFCS zygisk_lsposed SingBox_For_Magisk ADK_MVP Aurora_clear cosa_injector OFreezer_Tombstone_Optimizer dsh-ksu-bridge; do
  d=$M/$id
  [ -d "$d" ] || continue
  [ -f "$d/module.prop.hide" ] || continue
  : > "$STATE/hidden.$id" 2>/dev/null
  if [ -e "$d/disable" ]; then echo "pf $id disabled" >>"$LOG"; continue; fi
  if [ -f "$d/sepolicy.rule" ] && [ -x "$KS" ]; then
    "$KS" sepolicy apply "$d/sepolicy.rule" >/dev/null 2>&1
    echo "pf $id sepolicy rc=$?" >>"$LOG"
  fi
  if [ -f "$d/post-fs-data.sh" ]; then
    ( export MODDIR="$d" BOOTMODE=true; cd "$d" 2>/dev/null; sh "$d/post-fs-data.sh" ) >/dev/null 2>&1
    echo "pf $id script rc=$?" >>"$LOG"
  fi
done
# StrongBox 重构版（nomount）的 shield 会改写/隐藏 /system/etc/vintf/compatibility_matrix*.xml，
# 导致 system_server 读不到兼容性矩阵，开机弹「你的设备内部出现问题」。这里把矩阵规则全部撤掉，
# 让原始矩阵恢复可见；顺便修正 shield 产物目录标签（否则被当 adb_data_file 拒绝读取）。
_NM=$M/nomount/bin/nm
if [ -x "$_NM" ]; then
  "$_NM" rule list 2>/dev/null | sed -n 's|^\(/system/etc/vintf/compatibility_matrix[^ ]*\) .*|\1|p' | while IFS= read -r _v; do
    [ -n "$_v" ] && "$_NM" rule del "$_v" >/dev/null 2>&1
  done
  echo "pf compatibility_matrix rules cleared" >>"$LOG"
fi
if [ -d /data/adb/nomount/shield ]; then
  chcon -R u:object_r:system_file:s0 /data/adb/nomount/shield/system 2>/dev/null
  chcon -R u:object_r:system_file:s0 /data/adb/nomount/shield/system_ext 2>/dev/null
  chcon -R u:object_r:vendor_configs_file:s0 /data/adb/nomount/shield/vendor 2>/dev/null
  chcon -R u:object_r:vendor_configs_file:s0 /data/adb/nomount/shield/odm 2>/dev/null
  echo "pf shield tree relabeled" >>"$LOG"
fi
if [ -d /data/adb/nomount/shield ]; then
  chcon -R u:object_r:system_file:s0 /data/adb/nomount/shield/system 2>/dev/null
  chcon -R u:object_r:system_file:s0 /data/adb/nomount/shield/system_ext 2>/dev/null
  chcon -R u:object_r:vendor_configs_file:s0 /data/adb/nomount/shield/vendor 2>/dev/null
  chcon -R u:object_r:vendor_configs_file:s0 /data/adb/nomount/shield/odm 2>/dev/null
  echo "pf shield tree relabeled" >>"$LOG"
fi
# ZygoteLoader / Zygisk 类模块（HMA-OSS、月虹 YHGames）必须在 zygote 启动前
# 存在 module.prop，否则 Zygisk 只加载 zygisk/*.so、读不到模块信息，系统服务起不来。
# 开机后期 service.sh 仍会把它改名隐藏。
for _zd in hma_oss_zygisk YHGames; do
  [ -d "$M/$_zd" ] || continue
  _zp="$M/$_zd/module.prop"
  if [ -f "$_zp.hide" ] && [ ! -f "$_zp.bak" ]; then
    cp -f "$_zp.hide" "$_zp.bak" 2>/dev/null
  fi
  if [ -f "$_zp.bak" ] && [ ! -f "$_zp" ]; then
    cp -f "$_zp.bak" "$_zp" 2>/dev/null
    chown 0:0 "$_zp" 2>/dev/null
    chmod 0644 "$_zp" 2>/dev/null
    chcon u:object_r:system_file:s0 "$_zp" 2>/dev/null
    echo "pf $_zd module.prop restored" >>"$LOG"
  fi
done
echo "pf done" >>"$LOG"
exit 0
