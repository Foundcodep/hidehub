#!/system/bin/sh
# KernelSU / Magisk 通用安装脚本（定制：刷入显示精简）
SKIPUNZIP=0
[ -n "$MODPATH" ] || MODPATH="${0%/*}"
[ -f "$MODPATH/module.prop" ] || { echo "! module.prop missing"; exit 1; }
say(){ if command -v ui_print >/dev/null 2>&1; then ui_print "$*"; else echo "$*"; fi; }
V=$(sed -n 's/^version=//p' "$MODPATH/module.prop" 2>/dev/null | head -n 1)

say "********************************************"
say " 一键隐藏 ${V:-v1.0} · 一体化隐藏环境"
say " Zygisk Next + LSPosed + SUSFS + FuseHide + HMA + fgetpriority + 充电加速 + NoMount 元模块（最后安装）"
say "********************************************"

# ---------- 1. 安装方式：音量键选择（全新安装 / 覆盖安装）----------
# 音量上键 → 全新安装：清空 /data/adb 旧残留（保留 root 管理器运行文件与当前安装目录）
# 音量下键 → 覆盖安装：只覆盖本模块，保留现有配置与其它模块
# 不按键 / 无输入设备 / 15 秒超时 → 自动检测（有本模块痕迹则覆盖安装，否则全新安装）
auto_fresh=1
if [ -f /data/adb/modules/hidehub/module.prop ] ||
   [ -f /data/adb/modules/hidehub/module.prop.hide ] ||
   [ -f /data/adb/modules_update/hidehub/module.prop ] ||
   [ -d /data/adb/hidehub ] ||
   [ -f "$MODPATH/update" ]; then
  auto_fresh=0
fi

_mode=""
choose_mode(){
  _ge=""
  for _c in getevent /system/bin/getevent /system/xbin/getevent /data/adb/ksu/bin/getevent; do
    command -v "$_c" >/dev/null 2>&1 && _ge="$_c" && break
  done
  [ -n "$_ge" ] || return 1

  _hasdev=0
  for _d in /dev/input/event*; do
    [ -r "$_d" ] && _hasdev=1 && break
  done
  [ "$_hasdev" = "1" ] || return 1

  say "----------------------------------------------"
  say " 请用音量键选择安装方式（15 秒内）"
  say "   音量上键 ↑ ：全新安装（清空 /data/adb 旧残留）"
  say "   音量下键 ↓ ：覆盖安装（保留现有配置与数据）"
  if [ "$auto_fresh" = "1" ]; then
    say "   不按键/超时 ：自动检测（当前判断：全新安装）"
  else
    say "   不按键/超时 ：自动检测（当前判断：覆盖安装）"
  fi
  say "----------------------------------------------"

  _evf="/data/local/tmp/.hidehub_key.$$"
  : > "$_evf" 2>/dev/null || return 1
  "$_ge" -l > "$_evf" 2>/dev/null &
  _gepid=$!
  _st=$(date +%s)
  while [ $(( $(date +%s) - _st )) -lt 15 ]; do
    _u=$(grep -n -m1 "KEY_VOLUMEUP.*DOWN" "$_evf" 2>/dev/null | cut -d: -f1)
    _dn=$(grep -n -m1 "KEY_VOLUMEDOWN.*DOWN" "$_evf" 2>/dev/null | cut -d: -f1)
    if [ -n "$_u" ] || [ -n "$_dn" ]; then
      if [ -n "$_u" ] && { [ -z "$_dn" ] || [ "$_u" -lt "$_dn" ]; }; then
        _mode="fresh"
      else
        _mode="overwrite"
      fi
      break
    fi
    sleep 0.2
  done
  kill "$_gepid" 2>/dev/null
  wait "$_gepid" 2>/dev/null
  rm -f "$_evf" 2>/dev/null
  [ -n "$_mode" ] && return 0
  return 1
}

choose_mode

if [ "$_mode" = "fresh" ]; then
  FRESH=1
elif [ "$_mode" = "overwrite" ]; then
  FRESH=0
else
  FRESH="$auto_fresh"
fi
if [ "$FRESH" = "1" ]; then
  say "· 安装方式：全新安装 → 将清空 /data/adb 旧残留"
else
  say "· 安装方式：覆盖安装 → 保留 /data/adb 现有内容"
fi

# ---------- 1.5 全新安装才清空 /data/adb 旧残留 ----------
# 保留 root 管理器运行文件、DSH Root Bridge 状态目录（删掉会中断当前 root 会话）和当前安装目录。
_mp_orig="$MODPATH"
_clean_stage="/data/local/tmp/.hidehub_stage.$$"
_do_clean=0
if [ "$FRESH" = "1" ]; then
  rm -rf "$_clean_stage" 2>/dev/null
  mkdir -p "$_clean_stage/pkg" 2>/dev/null
  if cp -af "$_mp_orig"/. "$_clean_stage/pkg"/ 2>/dev/null && [ -f "$_clean_stage/pkg/module.prop" ]; then
    _do_clean=1
  fi
fi
if [ "$_do_clean" = "1" ]; then
  _keep=""
  for _kp in /data/adb/ksud /data/adb/ksu /data/adb/magisk /data/adb/ap /data/adb/apd /data/adb/metamodule /data/adb/dsh-ksu-bridge; do
    [ -e "$_kp" ] && _keep="$_keep $_kp"
  done
  for _x in /data/adb/* /data/adb/.[!.]* /data/adb/..?*; do
    [ -e "$_x" ] || continue
    _k=0
    for _kf in $_keep; do
      [ "$_x" = "$_kf" ] && _k=1 && break
    done
    [ "$_k" = "1" ] || rm -rf "$_x" 2>/dev/null
  done
  mkdir -p "$_mp_orig" 2>/dev/null
  cp -af "$_clean_stage/pkg"/. "$_mp_orig"/ 2>/dev/null
  rm -rf "$_clean_stage" 2>/dev/null
  if [ -f "$_mp_orig/module.prop" ]; then
    say "· 已清空 /data/adb 旧残留（保留管理器运行文件与当前安装目录）"
  else
    say "! 清空后恢复安装目录失败，停止安装"
    exit 1
  fi
elif [ "$FRESH" = "1" ]; then
  rm -rf "$_clean_stage" 2>/dev/null
  say "! 暂存安装包失败，跳过 /data/adb 清理"
fi

# ---------- 2. 面板先就位 ----------
LIVE=/data/adb/modules/hidehub
NEWL="$LIVE.new.$$"
rm -rf "$NEWL" 2>/dev/null
mkdir -p "$NEWL" 2>/dev/null
cp -af "$MODPATH"/. "$NEWL"/ 2>/dev/null
rm -rf "$NEWL/META-INF" "$NEWL/update" 2>/dev/null
chmod 0755 "$NEWL" "$NEWL/bin" "$NEWL/webroot" 2>/dev/null
chmod 0755 "$NEWL/action.sh" "$NEWL/lib.sh" "$NEWL/bin/hub.sh" "$NEWL/boot-completed.sh" 2>/dev/null
chmod 0644 "$NEWL/module.prop" "$NEWL/uninstall.sh" "$NEWL/webroot/index.html" 2>/dev/null
if [ -f "$NEWL/module.prop" ]; then
  rm -rf "$LIVE" 2>/dev/null
  mv "$NEWL" "$LIVE" 2>/dev/null || cp -af "$NEWL"/. "$LIVE"/ 2>/dev/null
  rm -rf "$NEWL" 2>/dev/null
  chmod 0755 "$LIVE" 2>/dev/null
  say "· 面板已就位（无需重启即可打开）"
else
  rm -rf "$NEWL" 2>/dev/null
  say "! 面板写入失败，重启后再打开试试"
fi

# ---------- 3. 子模块 + 配置 ----------
if [ -f "$MODPATH/lib.sh" ] && [ -d "$MODPATH/payload" ]; then
  . "$MODPATH/lib.sh"
  AIN_MODID=hidehub
  AIN_STATE_DIR=/data/adb/hidehub
  AIN_LOG=$AIN_STATE_DIR/install.log
  AIN_PAYLOAD="$MODPATH/payload"
  ain_prepare >/dev/null 2>&1
  { ain_setup_unzip; ain_env_check; } >>"$AIN_LOG" 2>&1
  say "· 环境：Android API ${AIN_API:-?} / $(getprop ro.product.cpu.abi 2>/dev/null)"

  if ain_fetch_subs_manifest; then
    say "· 已获取子模块清单（GitHub）"
  else
    say "! 子模块清单获取失败，尝试使用本地缓存"
  fi

  n=0
  total=0
  for _id in $AIN_SUBS; do total=$((total + 1)); done
  say "· 下载并安装子模块（$total 个，从 GitHub 拉取）"
  for _id in $AIN_SUBS; do
    n=$((n + 1))
    _nm=$(ain_label "$_id")
    printf '  [%s/%s] %s … ' "$n" "$total" "$_nm"
    if ! ain_get_sub_zip "$_id"; then
      echo "✗ 获取失败"
      AIN_FAILED="$AIN_FAILED $_id"
      continue
    fi
    _zip="$AIN_SUB_ZIP"
    _ver=$(ain_payload_ver "$_zip" 2>/dev/null)
    [ -n "$_ver" ] || _ver="?"
    echo "v$_ver"
    if ain_install_zip "$_zip" >>"$AIN_LOG" 2>&1; then
      echo "          ✓ 已安装"
    else
      echo "          ✗ 安装失败"
      AIN_FAILED="$AIN_FAILED $_id"
    fi
  done

  say "· 写入配置"
  ain_apply_config >>"$AIN_LOG" 2>&1
  [ -n "${AIN_HMA_N:-}" ] && say "  HMA 隐藏规则 ……………… ${AIN_HMA_N} 条"
  [ -n "${AIN_FH_N:-}" ] && say "  FuseHide 勾选 ……………… ${AIN_FH_N} 个应用"
  [ -n "${AIN_KSU_N:-}" ] && say "  内核特性 …………………… ${AIN_KSU_N} 项"
  if [ -f "$AIN_PAYLOAD/autoconfig.sh" ]; then
    sh "$AIN_PAYLOAD/autoconfig.sh" >>"$AIN_LOG" 2>&1
    say "  附加自动配置（MT/FinaSU）… ✓"
  fi
  [ -f "$AIN_PAYLOAD/ksu_umount_off.sh" ] && sh "$AIN_PAYLOAD/ksu_umount_off.sh" >>"$AIN_LOG" 2>&1
else
  say "! 缺少 lib.sh / payload，跳过自动配置"
fi

# ---------- 4. 隐藏子模块 + 收尾 ----------
HIDE_IDS="hma_oss_zygisk fuckgetpriority zygisk_fusehide susfs_allinone rkp_mfr_auto susfs_guard_lkm fgetpriority-next UFCS zygisk_lsposed YHGames"
for _hid in $HIDE_IDS; do
  _d=/data/adb/modules/$_hid
  [ -d "$_d" ] || continue
  [ -f "$_d/module.prop" ] && [ ! -f "$_d/module.prop.bak" ] && cp -f "$_d/module.prop" "$_d/module.prop.bak"
  [ -f "$_d/module.prop" ] && mv -f "$_d/module.prop" "$_d/module.prop.hide" 2>/dev/null
done
[ -f /data/adb/modules/zygisksu/module.prop.hide ] && mv -f /data/adb/modules/zygisksu/module.prop.hide /data/adb/modules/zygisksu/module.prop 2>/dev/null
say "· 子模块已设为隐藏（Zygisk Next 保持显示）"

# Strongbox重构版（nomount / 元模块）例外：保持显示在管理器列表
_nmd=/data/adb/modules/nomount
if [ -f "$_nmd/module.prop.hide" ] && [ ! -f "$_nmd/module.prop" ]; then
  mv -f "$_nmd/module.prop.hide" "$_nmd/module.prop" 2>/dev/null
fi
rm -f /data/adb/hidehub/hidden.nomount 2>/dev/null
if [ -d "$_nmd" ]; then
  ln -sfn "$_nmd" /data/adb/metamodule 2>/dev/null
  say "· NoMount 元模块已就位（/data/adb/metamodule → $_nmd）"
fi

# RKP 配置（模块未装时仅留空配置）
_rc=/data/adb/rkp_mfr_auto.conf
if [ -f "$_rc" ]; then
  sed -i 's/^SPOOF_VENDOR_MFR=.*/SPOOF_VENDOR_MFR=1/' "$_rc" 2>/dev/null
  grep -q '^SPOOF_VENDOR_MFR=' "$_rc" || echo 'SPOOF_VENDOR_MFR=1' >> "$_rc"
else
  printf 'SPOOF_VENDOR_MFR=1\nSTOCK_GLOBAL_MFR=0\nDEBUG_LOG=0\n' > "$_rc"
fi
chmod 0644 "$_rc" 2>/dev/null
_ex=/data/adb/rkp_mfr_auto.exclude
touch "$_ex" 2>/dev/null
for _p in com.tencent.mm com.chunqiunativecheck com.maple.detect; do
  grep -qxF "$_p" "$_ex" 2>/dev/null || echo "$_p" >> "$_ex"
done
chmod 0644 "$_ex" 2>/dev/null

# 后台收尾：清暂存 + 再隐藏两次
( sleep 6
  if [ -f /data/adb/modules/hidehub/webroot/index.html ]; then
    rm -rf /data/adb/modules_update/hidehub 2>/dev/null
    rm -f /data/adb/modules/hidehub/update 2>/dev/null
  fi
) >/dev/null 2>&1 &
for _delay in 6 20; do
  ( sleep "$_delay"
    for _hid in $HIDE_IDS; do
      _d=/data/adb/modules/$_hid
      [ -f "$_d/module.prop" ] && [ ! -f "$_d/module.prop.bak" ] && cp -f "$_d/module.prop" "$_d/module.prop.bak"
      [ -f "$_d/module.prop" ] && mv -f "$_d/module.prop" "$_d/module.prop.hide" 2>/dev/null
    done
  ) >/dev/null 2>&1 &
done

# 关闭 USB 调试 / 开发者模式（仅本次刷入）
if [ -x /system/bin/settings ]; then
  settings put global adb_enabled 0 >/dev/null 2>&1
  settings put global development_settings_enabled 0 >/dev/null 2>&1
  say "· 已关闭 USB 调试 / 开发者选项（可在面板里开回来）"
fi

mkdir -p /data/adb/hidehub 2>/dev/null
: > /data/adb/hidehub/clean_tmp_once 2>/dev/null
if [ "$FRESH" = "1" ]; then
  printf 'fresh\n' > /data/adb/hidehub/install_type 2>/dev/null
else
  printf 'overwrite\n' > /data/adb/hidehub/install_type 2>/dev/null
fi

chmod 0755 "$MODPATH"/*.sh "$MODPATH/bin"/* "$MODPATH/payload"/*.sh 2>/dev/null

say "========== 完成 =========="
[ -n "${AIN_FAILED:-}" ] && say "! 未完成：$AIN_FAILED（可在面板点「执行」重跑）"
say "▸ 重启手机后隐藏环境生效"
say "▸ 详细日志：/data/adb/hidehub/install.log"
