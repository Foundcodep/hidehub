#!/system/bin/sh
# 接管被隐藏模块的 service；开机后多次重新隐藏（KSU 合并更新会写回 module.prop）
M=/data/adb/modules
STATE=/data/adb/hidehub
LOG=$STATE/boot.log
mkdir -p "$STATE" 2>/dev/null
[ -e "$M/hidehub/disable" ] && exit 0
# NoMount 元模块：保留软链，隐藏管理器列表条目
_nmd=$M/nomount
if [ -d "$_nmd" ]; then
  ln -sfn "$_nmd" /data/adb/metamodule 2>/dev/null
  if [ -f "$_nmd/module.prop" ]; then
    [ -f "$_nmd/module.prop.bak" ] || cp -f "$_nmd/module.prop" "$_nmd/module.prop.bak" 2>/dev/null
    mv -f "$_nmd/module.prop" "$_nmd/module.prop.hide" 2>/dev/null
  fi
fi
rm -f "$STATE/hidden.nomount" 2>/dev/null
echo "svc $(date +%H:%M:%S) start" >>"$LOG"
for id in zygisk_fusehide hma_oss_zygisk zygisksu susfs_allinone rkp_mfr_auto susfs_guard_lkm fgetpriority-next UFCS zygisk_lsposed YHGames SingBox_For_Magisk ADK_MVP Aurora_clear cosa_injector OFreezer_Tombstone_Optimizer dsh-ksu-bridge; do
  d=$M/$id
  [ -d "$d" ] || continue
  if [ ! -f "$STATE/hidden.$id" ] && [ ! -f "$d/module.prop.hide" ]; then continue; fi
  if [ -e "$d/disable" ]; then echo "svc $id disabled" >>"$LOG"; rm -f "$STATE/hidden.$id"; continue; fi
  if [ -f "$d/service.sh" ]; then
    # 充电加速的 service.sh 会 exec 常驻二进制，必须放到后台，不能阻塞后续模块
    if [ "$id" = "UFCS" ] || [ "$id" = "SingBox_For_Magisk" ] || [ "$id" = "dsh-ksu-bridge" ] || [ "$id" = "ADK_MVP" ] || [ "$id" = "Aurora_clear" ] || [ "$id" = "cosa_injector" ] || [ "$id" = "OFreezer_Tombstone_Optimizer" ]; then
      ( export MODDIR="$d" BOOTMODE=true; cd "$d" 2>/dev/null; sh "$d/service.sh" ) >/dev/null 2>&1 &
      echo "svc $id script started (bg)" >>"$LOG"
    else
      ( export MODDIR="$d" BOOTMODE=true; cd "$d" 2>/dev/null; sh "$d/service.sh" ) >/dev/null 2>&1
      echo "svc $id script rc=$?" >>"$LOG"
    fi
  fi
  rm -f "$STATE/hidden.$id" 2>/dev/null

# SUSFS Guard (LKM)：module.prop 被隐藏后由面板接管加载
if [ -d "$M/susfs_guard_lkm" ] && [ ! -e "$M/susfs_guard_lkm/disable" ] &&
   { [ -f "$M/susfs_guard_lkm/module.prop.hide" ] || [ -f "$STATE/hidden.susfs_guard_lkm" ]; } &&
   [ -f "$M/susfs_guard_lkm/post-fs-data.sh" ]; then
  ( export MODDIR="$M/susfs_guard_lkm" BOOTMODE=true; cd "$M/susfs_guard_lkm" 2>/dev/null; sh "$M/susfs_guard_lkm/post-fs-data.sh" ) >/dev/null 2>&1
  echo "svc susfs_guard_lkm load rc=$?" >>"$LOG"
fi
done



(
  sleep 5
  for _id in hma_oss_zygisk zygisk_fusehide susfs_allinone rkp_mfr_auto susfs_guard_lkm fgetpriority-next UFCS zygisk_lsposed YHGames SingBox_For_Magisk ADK_MVP Aurora_clear cosa_injector OFreezer_Tombstone_Optimizer dsh-ksu-bridge; do
    _d=$M/$_id
    [ -f "$_d/module.prop" ] && [ ! -f "$_d/module.prop.bak" ] && cp -f "$_d/module.prop" "$_d/module.prop.bak"; [ -f "$_d/module.prop" ] && mv -f "$_d/module.prop" "$_d/module.prop.hide" 2>/dev/null
  done
  sleep 15
  for _id in hma_oss_zygisk zygisk_fusehide susfs_allinone rkp_mfr_auto susfs_guard_lkm fgetpriority-next UFCS zygisk_lsposed YHGames SingBox_For_Magisk ADK_MVP Aurora_clear cosa_injector OFreezer_Tombstone_Optimizer dsh-ksu-bridge; do
    _d=$M/$_id
    [ -f "$_d/module.prop" ] && [ ! -f "$_d/module.prop.bak" ] && cp -f "$_d/module.prop" "$_d/module.prop.bak"; [ -f "$_d/module.prop" ] && mv -f "$_d/module.prop" "$_d/module.prop.hide" 2>/dev/null
  done
) >/dev/null 2>&1 &
# 面板状态快照：个别管理器的 WebUI 执行接口受限时，前端用 webroot/status.json 兜底渲染卡片
( sleep 5; sh "$M/hidehub/bin/hub.sh" snapshot >/dev/null 2>&1 ) >/dev/null 2>&1 &
# 安装时留下的标记：开机完成后清空 /data/local/tmp 里的全部内容（只执行一次，保留文件夹）
if [ -f "$STATE/clean_tmp_once" ]; then
  rm -f "$STATE/clean_tmp_once" 2>/dev/null
  (
    n=0
    while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$n" -lt 150 ]; do
      sleep 2
      n=$((n + 2))
    done
    sleep 3
    rm -rf /data/local/tmp/* /data/local/tmp/.[!.]* 2>/dev/null
  ) >/dev/null 2>&1 &
fi


# 开机完成后自动执行一次 LKM SUSFS 管理器的「执行」（action.sh），每个 boot 只跑一次
(
  n=0
  while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$n" -lt 300 ]; do
    sleep 2
    n=$((n + 2))
  done
  sleep 8
  bid=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
  mark="$STATE/autoexec_boot_id"
  [ -n "$bid" ] || exit 0
  [ "$(cat "$mark" 2>/dev/null)" = "$bid" ] && exit 0
  d=$M/susfs_allinone
  [ -d "$d" ] || exit 0
  [ -f "$d/action.sh" ] || exit 0
  [ -e "$d/disable" ] && exit 0
  printf '%s' "$bid" > "$mark" 2>/dev/null
  ( export MODDIR="$d" BOOTMODE=true; cd "$d" 2>/dev/null; sh "$d/action.sh" ) >/dev/null 2>&1
  echo "svc auto-exec susfs_allinone rc=$?" >>"$LOG"
) >/dev/null 2>&1 &


# RKP Manufacturer Auto-Match：首次开机若配置缺失，补上自动打开的开关
_rc=/data/adb/rkp_mfr_auto.conf
if [ -d /data/adb/modules/rkp_mfr_auto ]; then
  if [ ! -f "$_rc" ]; then
    printf 'SPOOF_VENDOR_MFR=1
STOCK_GLOBAL_MFR=0
DEBUG_LOG=0
' > "$_rc"
    chmod 0644 "$_rc" 2>/dev/null
  elif ! grep -q '^SPOOF_VENDOR_MFR=' "$_rc"; then
    echo 'SPOOF_VENDOR_MFR=1' >> "$_rc"
  fi
fi
# RKP 白名单补齐：微信、春秋检测、maple
_ex=/data/adb/rkp_mfr_auto.exclude
if [ -d /data/adb/modules/rkp_mfr_auto ]; then
  touch "$_ex" 2>/dev/null
  for _p in com.tencent.mm com.chunqiunativecheck com.maple.detect; do
    grep -qxF "$_p" "$_ex" 2>/dev/null || echo "$_p" >> "$_ex"
  done
  chmod 0644 "$_ex" 2>/dev/null
fi

# Zygisk Next：守护进程就绪后补应用一次设置（安装时守护进程未运行时由这里补上）
(
  if [ -f "$M/hidehub/lib.sh" ] && [ -e "$M/zygisksu/bin/zygiskd" ] && [ ! -e "$M/zygisksu/disable" ]; then
    ln=0
    while [ "$ln" -lt 60 ]; do
      ( pidof zn-daemon >/dev/null 2>&1 || pidof zygiskd64 >/dev/null 2>&1 ) && break
      sleep 2
      ln=$((ln + 2))
    done
    if pidof zn-daemon >/dev/null 2>&1 || pidof zygiskd64 >/dev/null 2>&1; then
      . "$M/hidehub/lib.sh"
      AIN_MODID=hidehub
      AIN_STATE_DIR="$STATE"
      AIN_LOG="$STATE/install.log"
      AIN_PAYLOAD="$M/hidehub/payload"
      ain_apply_zynext >/dev/null 2>&1
      echo "svc zynext apply rc=$?" >>"$LOG"
    fi
  fi
) >/dev/null 2>&1 &

echo "svc done" >>"$LOG"
exit 0


# 检测面一致性：keystore2 开机比模块遮蔽更早启动，会缓存过时的 StrongBox 判断，
# 这里开机约 20 秒后重启一次（每次开机只做一次）
(
  sleep 20
  _bid=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
  _mark="$STATE/.ks2.${_bid:-x}"
  if [ ! -f "$_mark" ]; then
    : > "$_mark" 2>/dev/null
    stop keystore2 >/dev/null 2>&1
    sleep 1
    start keystore2 >/dev/null 2>&1
    echo "svc keystore2 restarted (cache refresh)" >>"$LOG"
  fi
) >/dev/null 2>&1 &
