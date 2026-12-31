#!/system/bin/sh
# 隐藏环境 · 统一面板 —— 后端
# 只做三件事：报告状态 / 按原方式打开模块自己的界面 / 启用停用（写 disable 文件）
set -u
export PATH=/system/bin:/system/xbin:/system/sbin:$PATH

MODDIR=${0%/*}
MODDIR=${MODDIR%/*}
[ -f "$MODDIR/module.prop" ] || MODDIR=/data/adb/modules/hidehub
M=/data/adb/modules
STATE=/data/adb/hidehub
LOG=$STATE/last.log



log(){ mkdir -p "$STATE" 2>/dev/null; chmod 700 "$STATE" 2>/dev/null; printf '%s %s\n' "$(date '+%m-%d %H:%M:%S')" "$*" >>"$LOG" 2>/dev/null; }

prop(){ f="$1/module.prop"; [ -f "$f" ] || f="$1/module.prop.hide"; sed -n "s/^$2=//p" "$f" 2>/dev/null | head -1; }
has_webui(){ [ -f "$1/webroot/index.html" ]; }

# 已知的“原生 App”型模块：id -> 包名/Activity
app_comp(){
  case "$1" in
    hma_oss_zygisk) printf '%s' 'org.frknkrc44.hma_oss/org.frknkrc44.hma_oss.ui.activity.MainActivity' ;;
    zygisk_fusehide) printf '%s' 'io.github.xiaotong6666.fusehide/.ui.app.MainActivity' ;;
    zygisk_lsposed) printf '%s' 'org.lsposed.manager/org.lsposed.manager.ui.activity.MainActivity' ;;
    Aurora_clear) printf '%s' 'com.aurora.cleanup/.MainActivity' ;;
  esac
}
app_pkg(){
  case "$1" in
    hma_oss_zygisk) printf '%s' 'org.frknkrc44.hma_oss' ;;
    zygisk_fusehide) printf '%s' 'io.github.xiaotong6666.fusehide' ;;
    zygisk_lsposed) printf '%s' 'org.lsposed.manager' ;;
    Aurora_clear) printf '%s' 'com.aurora.cleanup' ;;
  esac
}
app_installed(){
  [ -n "$1" ] || return 1
  _ic="$STATE/inst.$1"
  if [ -f "$_ic" ]; then
    _its=''; _ival=''
    { read -r _its; read -r _ival; } < "$_ic" 2>/dev/null
    case "$_its" in ''|*[!0-9]*) _its=0 ;; esac
    if [ "$_ival" = "1" ] && [ $(( $(date +%s) - _its )) -lt 300 ]; then return 0; fi
  fi
  if pm path "$1" >/dev/null 2>&1; then
    mkdir -p "$STATE" 2>/dev/null
    { date +%s; echo 1; } > "$_ic" 2>/dev/null
    return 0
  fi
  rm -f "$_ic" 2>/dev/null
  return 1
}
# ---------------- root 管理器识别：KernelSU / SukiSU / FinaSU 混装时认对那个 ----------------
# 管理器名（面板上显示的文字）或包名 -> 包名
mgr_pkg_of(){
  case "$1" in
    KernelSU)        printf '%s' me.weishu.kernelsu ;;
    FinaSU)          printf '%s' me.yuki.fina ;;
    "KernelSU Next") printf '%s' com.rifsxd.ksunext ;;
    "SukiSU Nova")   printf '%s' com.sukisu.nova ;;
    "SukiSU Ultra")  printf '%s' com.sukisu.ultra ;;
    SukiSU)          printf '%s' com.sukisu.sukisu ;;
    *.*)             printf '%s' "$1" ;;
  esac
}
# 认得的管理器包（SukiSU 系在前）
mgr_known_pkgs(){
  printf '%s\n' com.sukisu.nova com.sukisu.ultra com.sukisu.sukisu \
    com.rifsxd.ksunext io.github.rifsxd.ksunext \
    me.weishu.kernelsu me.yuki.fina me.bmax.apatch
}
is_mgr_pkg(){
  case "$1" in
    *kernelsu*|*ksu*|*sukisu*|*fina*|*apatch*|*magisk*|*mask*|*zako*|*mmrl*|*next*) return 0 ;;
  esac
  return 1
}
# 前台在跑哪个包：面板就跑在管理器里，前台那个才是正在用的管理器
foreground_pkg(){
  _fp=$(dumpsys activity activities 2>/dev/null | grep -m1 'topResumedActivity')
  _fp=$(printf '%s' "$_fp" | sed -n 's/.*ActivityRecord{[^ ]* u[0-9]* \([A-Za-z0-9_.]*\)\/.*/\1/p')
  [ -n "$_fp" ] || _fp=$(dumpsys window 2>/dev/null | sed -n 's/.*mCurrentFocus=Window{[^ ]* [^ ]* \([A-Za-z0-9_.]*\)\/.*/\1/p' | head -1)
  printf '%s' "$_fp"
}
mgr_cache_write(){ mkdir -p "$STATE" 2>/dev/null; { date +%s; printf '%s\n' "$1"; } > "$STATE/mgr.cache" 2>/dev/null; }
detect_mgr(){
  # ① 显式指定（管理器名或包名）
  _hm=$(mgr_pkg_of "${MGR_HINT:-}")
  if [ -n "$_hm" ]; then mgr_cache_write "$_hm"; printf '%s' "$_hm"; return 0; fi
  # ② 前台那个（比缓存准：两个管理器都装时只看谁真的在用）
  _fg=$(foreground_pkg)
  if is_mgr_pkg "$_fg"; then mgr_cache_write "$_fg"; printf '%s' "$_fg"; return 0; fi
  # ③ 5 分钟内检测到 / 打开成功过的
  _mc=$STATE/mgr.cache
  if [ -f "$_mc" ]; then
    _mts=''; _mpk=''
    { read -r _mts; read -r _mpk; } < "$_mc" 2>/dev/null
    case "$_mts" in ''|*[!0-9]*) _mts=0 ;; esac
    if [ -n "$_mpk" ] && [ $(( $(date +%s) - _mts )) -lt 300 ] && pm path "$_mpk" >/dev/null 2>&1; then printf '%s' "$_mpk"; return 0; fi
  fi
  # ④ 已装的管理器兜底
  _pkg=""
  for _c in $(mgr_known_pkgs); do
    if pm path "$_c" >/dev/null 2>&1; then _pkg=$_c; break; fi
  done
  [ -n "$_pkg" ] || _pkg=$(pm list packages 2>/dev/null | sed -n 's/^package://p' | grep -iE 'sukisu|fina|ksunext|kernelsu|apatch' | head -1)
  [ -n "$_pkg" ] && mgr_cache_write "$_pkg"
  printf '%s' "${_pkg:-}"
}
# 所有可能是 KSU 系管理器的包（动态扫描，兼容 SukiSU / Nova / Ultra / FinaSU / Next 等分支）
mgr_pkgs(){
  d=$(detect_mgr)
  [ -n "$d" ] && printf '%s\n' "$d"
  for p in $(mgr_known_pkgs); do
    [ "$p" = "$d" ] && continue
    pm path "$p" >/dev/null 2>&1 && printf '%s\n' "$p"
  done
  pm list packages 2>/dev/null | sed -n 's/^package://p' | grep -iE 'ksu|kernelsu|sukisu|fina|apatch|zako|mask|mmrl' | while IFS= read -r p; do
    [ "$p" = "$d" ] && continue
    printf '%s\n' "$p"
  done
}
mgr_candidates(){
  mgr_pkgs | awk '!seen[$0]++'
}

# ---------------- 打开模块自己的 WebUI ----------------
# 前台活动的 Intent（管理器拉起 WebUI 时带着 dat=ksu://webui?id=模块id）
top_intent(){
  dumpsys activity activities 2>/dev/null | grep -m1 -A14 'topResumedActivity' | grep -m1 '^ *Intent'
}
# 前台活动的类名（带完整包名，dumpsys 里常写成 pkg/.ui.xxx 的简写形式）
front_comp(){
  _tl=$(dumpsys activity activities 2>/dev/null | grep -m1 'topResumedActivity')
  _cp=$(printf '%s' "$_tl" | sed -n 's/.* \([A-Za-z0-9_.]*\)\/\([A-Za-z0-9_.]*\) .*/\1\/\2/p')
  _fk=${_cp%%/*}
  _fn=${_cp#*/}
  case "$_fn" in .*) _fn=${_fk}${_fn} ;; esac
  printf '%s' "$_fn"
}
# 前台是不是已经换成这个模块的面板：组件对得上（同一活动复用也算）或 Intent 带着模块 id
webui_front(){ # $1 = 包名  $2 = 活动类名  $3 = 模块 id
  _fc=$(front_comp)
  [ "$_fc" = "$2" ] && return 0
  case "$_fc" in "$1"/*) ;; *) return 1 ;; esac
  _ti=$(top_intent)
  case "$_ti" in *"ksu://webui?id=$3&"*|*"ksu://webui?id=$3}"*|*"ksu://webui?id=$3 "*) return 0 ;; esac
  return 1
}
# 从管理器 APK 的 AndroidManifest 抠 WebUI 活动类名（SukiSU 系是混淆名，写不死）
# 类名连同 APK 大小一起缓存，管理器更新过（大小变了）就重新抠
mgr_webui_class(){ # $1 = 包名
  _cf=$STATE/webui.class.$1
  _apk=$(pm path "$1" 2>/dev/null | sed -n 's/^package://p' | head -n 1)
  [ -n "$_apk" ] || return 1
  _sz=$(stat -c %s "$_apk" 2>/dev/null)
  if [ -s "$_cf" ]; then
    _cs=''; _cz=''
    { read -r _cs; read -r _cz; } < "$_cf" 2>/dev/null
    [ -n "$_cs" ] && [ "$_cz" = "$_sz" ] && { printf '%s' "$_cs"; return 0; }
  fi
  command -v unzip >/dev/null 2>&1 || return 1
  _cn=$(unzip -p "$_apk" AndroidManifest.xml 2>/dev/null | tr -d '\000' | grep -oaE '[A-Za-z0-9_.]+ui\.webui\.[A-Za-z0-9_]+' | head -n 1)
  [ -n "$_cn" ] || return 1
  printf '%s\n%s\n' "$_cn" "$_sz" > "$_cf" 2>/dev/null
  printf '%s' "$_cn"
}
# 试一个管理器：拉起它的 WebUI 活动，前台真的换成这个模块的面板才算成功
try_mgr(){ # $1 = 包名；用 $id/$uri/$tok，结果写 ok/used/win
  pm path "$1" >/dev/null 2>&1 || return 1
  cls=""
  [ "$1" = "$cpk" ] && cls=$ccls
  [ -n "$cls" ] || cls=$(mgr_webui_class "$1")
  [ -n "$cls" ] || cls="${1}.ui.webui.WebUIActivity"
  for c in $cls; do
    out=$(am start --user 0 -n "$1/$c" -d "$uri" --es moduleId "$id" --es id "$id" --es token "$tok" 2>&1)
    case "$out" in
      *"Starting:"*|*"Warning:"*) ;;
      *) continue ;;
    esac
    i=0
    while [ "$i" -lt 8 ]; do
      # 认错的管理器会先闪一下再自己退出，所以隔 0.2 秒还要再看一次
      if webui_front "$1" "$c" "$id"; then
        sleep 0.2
        if webui_front "$1" "$c" "$id"; then ok=1; used=$c; win=$1; return 0; fi
        # 闪一下就不见了 = 这个管理器不认这个模块，换下一个，不再空等
        sleep 0.5
        if webui_front "$1" "$c" "$id"; then ok=1; used=$c; win=$1; return 0; fi
        break
      fi
      i=$((i+1))
      sleep 0.1
    done
  done
  return 1
}
# 拉起模块自己的 WebUI：先试前台/上次成功/页面指定的管理器，不行再把其余管理器逐个试
open_webui(){ # $1 = module id
  id=$1
  d=$M/$id
  [ -d "$d" ] || { echo fail; return 1; }
  # 隐藏模块要临时恢复 module.prop：管理器按 module.prop 列模块，缺了会报「没有该模块」
  hid=0
  if [ -f "$d/module.prop.hide" ] && [ ! -f "$d/module.prop" ]; then
    mv -f "$d/module.prop.hide" "$d/module.prop" 2>/dev/null && hid=1
  fi
  tok=$((RANDOM*RANDOM))
  uri="ksu://webui?id=$id&token=$tok"
  ok=0; used=""; win=""
  give=$(mgr_pkg_of "${MGR_OPEN:-}")
  cpk=""; ccls=""
  if [ -f "$STATE/webui.cache" ]; then
    cline=$(head -n 1 "$STATE/webui.cache" 2>/dev/null)
    crest=${cline#*|}
    cpk=${crest%%|*}
    ccls=${crest#*|}
  fi
  # 常见情况一次就中：前台正在用的管理器 / 上次成功的那一个 / 页面传进来的
  for p in $(printf '%s\n' "$(detect_mgr)" "$cpk" "$give" | awk 'NF && !seen[$0]++'); do
    try_mgr "$p" && break
  done
  # 都没开成（管理器认错、刚换过管理器）：再把装着的管理器逐个试
  if [ "$ok" != 1 ]; then
    for p in $(mgr_candidates); do
      try_mgr "$p" && break
    done
  fi
  log "open-webui $id via ${win:--} ${used:-} ok=$ok"
  if [ "$ok" = 1 ]; then
    printf '%s|%s|%s\n' "${MGR_OPEN:--}" "$win" "$used" > "$STATE/webui.cache" 2>/dev/null
    mgr_cache_write "$win"
  else
    rm -f "$STATE/webui.cache" 2>/dev/null
  fi
  # 隐藏的模块马上藏回去（管理器只在启动那一瞬间读一次 module.prop）
  if [ "$hid" = 1 ]; then
    ( sleep 2
      [ -f "$d/module.prop" ] && [ ! -f "$d/module.prop.hide" ] && mv -f "$d/module.prop" "$d/module.prop.hide" 2>/dev/null
    ) >/dev/null 2>&1 &
  fi
  [ "$ok" = 1 ] && { echo ok; return 0; }
  echo fail; return 1
}

open_app(){ # $1 = module id
  id=$1
  comp=$(app_comp "$id")
  pkg=$(app_pkg "$id")
  [ -n "$comp" ] || [ -n "$pkg" ] || { echo fail; return 1; }
  d=$M/$id
  # 先直接拉起（省一次 pm path），失败再检查是否缺 App、补装后再试
  if [ -n "$comp" ] && am start -n "$comp" >/dev/null 2>&1; then log "open-app $id $comp"; echo ok; return 0; fi
  if [ -n "$pkg" ] && ! app_installed "$pkg"; then
    for apk in "$d/manager.apk" "$d"/*manager*.apk; do
      [ -f "$apk" ] || continue
      pm install --user 0 "$apk" >/dev/null 2>&1 || pm install -r --user 0 "$apk" >/dev/null 2>&1
      log "install-apk $id $apk"
      sleep 1
      break
    done
    if [ -n "$comp" ] && am start -n "$comp" >/dev/null 2>&1; then log "open-app $id $comp"; echo ok; return 0; fi
  fi
  if [ -n "$pkg" ] && monkey -p "$pkg" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; then
    log "open-monkey $id"; echo ok; return 0
  fi
  echo fail; return 1
}

cmd_open(){ # $1 = module id  $2 = 页面传进来的管理器名
  id=$1
  d=$M/$id
  [ -d "$d" ] || { echo fail; return 1; }
  MGR_OPEN=$(mgr_pkg_of "${2:-}")
  if [ -n "$(app_comp "$id")" ] || [ -n "$(app_pkg "$id")" ]; then
    if open_app "$id"; then
      # LSPosed：从卡片打开后 8 秒隐藏进面板（下次重启会重新显示在管理器列表）
      if [ "$id" = "zygisk_lsposed" ]; then
        ( sleep 8
          _d=$M/zygisk_lsposed
          [ -f "$_d/module.prop" ] && [ ! -f "$_d/module.prop.hide" ] && mv -f "$_d/module.prop" "$_d/module.prop.hide" 2>/dev/null
        ) >/dev/null 2>&1 &
      fi
      return 0
    fi
  fi
  if has_webui "$d"; then
    if open_webui "$id"; then
      return 0
    fi
  fi
  echo fail; return 1
}

cmd_run(){ # $1 = module id（执行该模块的 action.sh）
  invalidate_status
  id=$1
  case "$id" in ''|*/*|.*) echo '{"ok":false,"err":"bad_id"}'; return 1 ;; esac
  d=$M/$id
  [ -d "$d" ] || { echo '{"ok":false,"err":"no_module"}'; return 1; }
  [ -f "$d/action.sh" ] || { echo '{"ok":false,"err":"no_action"}'; return 1; }
  ( cd "$d" 2>/dev/null; MODDIR="$d" /system/bin/sh "$d/action.sh" ) >/dev/null 2>&1
  rc=$?
  rm -f "$STATE/.running.$id" 2>/dev/null
  if [ "$rc" = "0" ]; then echo '{"ok":true}'; else echo '{"ok":false,"err":"rc"}'; fi
  log "run $id rc=$rc"
}

cmd_toggle(){ # $1 = id, $2 = 1 启用 / 0 停用
  invalidate_status
  id=$1; want=$2
  d=$M/$id
  [ -d "$d" ] || { echo fail; return 1; }
  case "$want" in
    1) rm -f "$d/disable"; log "enable $id"; echo ok ;;
    0) : > "$d/disable"; log "disable $id"; echo ok ;;
    *) echo bad; return 1 ;;
  esac
}

cmd_uninstall(){ # $1 = id，停用后的模块可直接卸载
  invalidate_status
  id=${1:-}
  case "$id" in ''|*/*|.*) echo '{"ok":false,"err":"bad_id"}'; return 1 ;; esac
  case "$id" in hidehub) echo '{"ok":false,"err":"protected"}'; return 1 ;; esac
  d=$M/$id
  [ -d "$d" ] || { echo '{"ok":false,"err":"no_module"}'; return 1; }
  [ -f "$d/module.prop.hide" ] && mv -f "$d/module.prop.hide" "$d/module.prop" 2>/dev/null
  if { [ "$id" = "OFreezer_Tombstone_Optimizer" ] || [ "$id" = "cosa_injector" ]; } && [ -f "$d/uninstall.sh" ]; then
    ( cd "$d" 2>/dev/null; MODDIR="$d" BOOTMODE=true /system/bin/sh "$d/uninstall.sh" ) >/dev/null 2>&1
    if [ "$?" != "0" ]; then
      echo '{"ok":false,"err":"uninstall_failed"}'
      return 1
    fi
  fi
  rm -rf "$d" 2>/dev/null
  rm -rf "/data/adb/modules_update/$id" 2>/dev/null
  rm -f "/data/adb/hidehub/hidden.$id" 2>/dev/null
  log "uninstall $id"
  echo '{"ok":true}'
}

json_esc(){ printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
invalidate_status(){ rm -f "$STATE/status.cache" 2>/dev/null; ( sleep 1; sh "$0" __warm >/dev/null 2>&1 ) >/dev/null 2>&1 & }

# HMA 隐藏规则条数：数 config.json 里的应用条目（与安装时同一个算法）
rules_count(){
  _rc=0
  for _rd in /data/misc/hide_my_applist_*/config.json; do
    [ -f "$_rd" ] || continue
    _rn=$(grep -o '"[A-Za-z0-9_.]*":{' "$_rd" 2>/dev/null | wc -l)
    _rc=$((_rn - 3))
    [ "$_rc" -lt 0 ] && _rc=0
  done
  printf '%s' "$_rc"
}

zn_running(){
  _zc=$STATE/zn.cache
  if [ -f "$_zc" ]; then
    _zts=''; _zval=''
    { read -r _zts; read -r _zval; } < "$_zc" 2>/dev/null
    case "$_zts" in ''|*[!0-9]*) _zts=0 ;; esac
    if [ -n "$_zval" ] && [ $(( $(date +%s) - _zts )) -lt 20 ]; then printf '%s' "$_zval"; return 0; fi
  fi
  # Zygisk Next 守护进程（zn-daemon，旧版 zygiskd64 / zygiskd32）在跑就说明 zygisk 已启动
  if pidof zn-daemon >/dev/null 2>&1 || pidof zygiskd64 >/dev/null 2>&1 || pidof zygiskd32 >/dev/null 2>&1; then
    _zval=true
  else
    _zval=false
  fi
  mkdir -p "$STATE" 2>/dev/null
  { date +%s; printf '%s\n' "$_zval"; } > "$_zc" 2>/dev/null
  printf '%s' "$_zval"
}

item_json(){ # $1 = module dir
  d=$1
  id=${d##*/}
  name=''; ver=''; vc=''
  _pf=$d/module.prop
  [ -f "$_pf" ] || _pf=$d/module.prop.hide
  if [ -f "$_pf" ]; then
    while IFS='=' read -r _k _v; do
      case "$_k" in
        name) name=$_v ;;
        version) ver=$_v ;;
        versionCode) vc=$_v ;;
      esac
    done < "$_pf"
    vc=${vc%%[!0-9]*}
  fi
  [ -n "$name" ] || name=$id
  [ -n "$ver" ] || ver=''
  [ -n "$vc" ] || vc=0
  on=false
  [ -d "$d" ] && [ ! -e "$d/disable" ] && on=true
  kind=none; appv=false; rules=0
  case "$id" in
    hma_oss_zygisk|zygisk_fusehide|zygisk_lsposed|Aurora_clear)
      kind=app
      case "$id" in
        hma_oss_zygisk) _ipk=org.frknkrc44.hma_oss ;;
        zygisk_fusehide) _ipk=io.github.xiaotong6666.fusehide ;;
        zygisk_lsposed) _ipk=org.lsposed.manager ;;
        Aurora_clear) _ipk=com.aurora.cleanup ;;
      esac
      app_installed "$_ipk" && appv=true
      ;;
    cosa_injector)
      kind=action
      ;;
    *)
      [ -f "$d/webroot/index.html" ] && kind=webui
      ;;
  esac
  extra=''
  case "$id" in
    hma_oss_zygisk) rules=$(rules_count) ;;
    zygisksu) extra=$(zn_running) ;;
  esac
  _jn=$name; _jv=$ver
  case "$_jn" in *'"'*|*\\*) _jn=$(json_esc "$name") ;; esac
  case "$_jv" in *'"'*|*\\*) _jv=$(json_esc "$ver") ;; esac
  printf '{"id":"%s","name":"%s","ver":"%s","on":%s,"kind":"%s","app":%s,"rules":%s,"vc":%s' \
    "$id" "$_jn" "$_jv" "$on" "$kind" "$appv" "${rules:-0}" "$vc"
  if [ -f "$d/action.sh" ]; then printf ',"act":true'; else printf ',"act":false'; fi
  [ -n "$extra" ] && printf ',"zn":%s' "$extra"
  if [ -d "/data/adb/modules_update/$id" ]; then printf ',"pend":true'; else printf ',"pend":false'; fi
  printf '}'
}

# 状态快照：写一份到 webroot/status.json，管理器 WebUI 执行接口不可用时前端用它兜底渲染卡片
snap_write(){
  _wd=$MODDIR/webroot
  [ -f "$_wd/index.html" ] || return 0
  [ -w "$_wd" ] || return 0
  _t=$_wd/status.json.tmp.$
  printf '%s\n' "$1" >"$_t" 2>/dev/null || { rm -f "$_t"; return 0; }
  chmod 0644 "$_t" 2>/dev/null
  mv -f "$_t" "$_wd/status.json" 2>/dev/null
}

cmd_status(){
  # NoMount 元模块只保留 /data/adb/metamodule 软链和自身目录，不暴露给管理器模块列表
  if [ -d "$M/nomount" ]; then
    ln -sfn "$M/nomount" /data/adb/metamodule 2>/dev/null
    if [ -f "$M/nomount/module.prop" ]; then
      [ -f "$M/nomount/module.prop.bak" ] || cp -f "$M/nomount/module.prop" "$M/nomount/module.prop.bak" 2>/dev/null
      mv -f "$M/nomount/module.prop" "$M/nomount/module.prop.hide" 2>/dev/null
    fi
  fi
  case "${1:-}" in
    force) MGR_HINT=""; _force=force ;;
    *) MGR_HINT="${1:-}"; _force="${2:-}" ;;
  esac
  _sc=$STATE/status.cache
  if [ -f "$_sc" ]; then
    _sts=''; _sjs=''
    { read -r _sts; read -r _sjs; } < "$_sc" 2>/dev/null
    case "$_sts" in ''|*[!0-9]*) _sts=0 ;; esac
    if [ -n "$_sjs" ] && [ "$_force" != "force" ] && [ $(( $(date +%s) - _sts )) -lt 300 ]; then
      printf '%s\n' "$_sjs"
      return 0
    fi
  fi

  # 维护：只隐藏这些模块（面板 + Zygisk Next 保持显示）
  for _id in hma_oss_zygisk zygisk_fusehide susfs_allinone rkp_mfr_auto fgetpriority-next UFCS zygisk_lsposed YHGames SingBox_For_Magisk dsh-ksu-bridge ADK_MVP Aurora_clear cosa_injector OFreezer_Tombstone_Optimizer; do
    _d="$M/$_id"
    [ -f "$_d/module.prop" ] && [ ! -f "$_d/module.prop.bak" ] && cp -f "$_d/module.prop" "$_d/module.prop.bak"; [ -f "$_d/module.prop" ] && mv -f "$_d/module.prop" "$_d/module.prop.hide" 2>/dev/null
  done
  # 维护：文件已就位时，清掉暂存区，免去“待重启”状态
  if [ -f "$M/hidehub/webroot/index.html" ] && [ -d /data/adb/modules_update/hidehub ]; then
    rm -rf /data/adb/modules_update/hidehub 2>/dev/null
    rm -f "$M/hidehub/update" 2>/dev/null
  fi
  _json=$(status_json)
  printf '%s\n' "$_json"
  snap_write "$_json"
  { date +%s; printf '%s\n' "$_json"; } > "$STATE/status.cache" 2>/dev/null
}

cmd_snapshot(){ # 只生成状态 JSON 并落快照，开机脚本用
  case "${1:-}" in
    force) MGR_HINT=""; _force=force ;;
    *) MGR_HINT="${1:-}"; _force="${2:-}" ;;
  esac
  _json=$(status_json)
  snap_write "$_json"
  printf '%s\n' "$_json"
  { date +%s; printf '%s\n' "$_json"; } > "$STATE/status.cache" 2>/dev/null
}
# 生成状态 JSON（同时写一份快照，WebUI 执行接口不可用时面板用它兜底渲染卡片）
status_json(){
  first=1
  _root=false
  [ "$(id -u 2>/dev/null)" = "0" ] && _root=true
  printf '{"ok":true,"mgr":"%s","root":%s,"items":[' "$(json_esc "$(detect_mgr)")" "$_root"
  # 固定顺序：HMA、fgetpriority、新模块，然后其余有界面的模块
  for id in hma_oss_zygisk fgetpriority-next zygisk_lsposed UFCS; do
    d=$M/$id
    [ -d "$d" ] || continue
    [ "$first" = 1 ] || printf ','
    first=0
    item_json "$d"
  done
  for d in "$M"/*; do
    { [ -f "$d/module.prop" ] || [ -f "$d/module.prop.hide" ]; } || continue
    id=${d##*/}
    case "$id" in hma_oss_zygisk|fgetpriority-next|zygisk_lsposed|UFCS|hidehub|susfs_guard_lkm|nomount) continue ;; esac
    [ "$first" = 1 ] || printf ','
    first=0
    item_json "$d"
  done
  # SUSFS Guard (LKM)：固定排在卡片最后
  d=$M/susfs_guard_lkm
  if [ -f "$d/module.prop" ] || [ -f "$d/module.prop.hide" ]; then
    [ "$first" = 1 ] || printf ','
    first=0
    item_json "$d"
  fi
  devv=false
  if [ "$(settings get global adb_enabled | tr -d ' ')" = "1" ] || [ "$(settings get global development_settings_enabled | tr -d ' ')" = "1" ]; then
    devv=true
  fi
  printf '],"dev":%s}\n' "$devv"
}
# 网络下载：有 curl 用 curl，没有就退回 busybox wget（手机系统通常没有 curl）
http_fetch(){ # $1=url $2=out $3=超时秒
  _u=$1; _o=$2; _t=${3:-12}
  if command -v curl >/dev/null 2>&1; then
    if curl -fsSL --max-time "$_t" --connect-timeout 8 "$_u" -o "$_o" 2>/dev/null && [ -s "$_o" ]; then
      return 0
    fi
    rm -f "$_o" 2>/dev/null
  fi
  # Android 自带 BusyBox 的 TLS 可能不识别 ECDSA 证书；优先用随包的静态 curl
  if [ -x "$MODDIR/bin/curl" ]; then
    "$MODDIR/bin/curl" -fsSL --max-time "$_t" --connect-timeout 8 "$_u" -o "$_o" 2>/dev/null && [ -s "$_o" ] && return 0
    rm -f "$_o" 2>/dev/null
  fi
  _w=""
  for _wb in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /system/bin/busybox /system/xbin/busybox; do
    [ -x "$_wb" ] && _w="$_wb wget" && break
  done
  [ -n "$_w" ] || command -v wget >/dev/null 2>&1 && [ -z "$_w" ] && _w="wget"
  [ -n "$_w" ] || return 127
  $_w -q -T "$_t" -O "$_o" "$_u" >/dev/null 2>&1
}
# 抓取 JSON：统一直连 OpenList
fetch_json(){ # $1 url, $2 out
  u=$1; o=$2
  ts=$(date +%s)
  qsep(){ case "$1" in *\?*) printf '&' ;; *) printf '?' ;; esac; }
  rm -f "$o"
  http_fetch "$u$(qsep "$u")t=$ts" "$o" 15 && [ -s "$o" ]
}

json_num(){ sed -n 's/.*"versionCode"[^0-9]*\([0-9][0-9]*\).*/\1/p' "$1" 2>/dev/null | head -1; }
json_ver(){ sed -n 's/.*"version"[ ]*:[ ]*"\([^"]*\)".*/\1/p' "$1" 2>/dev/null | head -1; }

# ------------------------------------------------------------
# 更新检测：面板自身与各模块卡片统一走 OpenList（主模块 update.json + subs 清单）
# ------------------------------------------------------------
self_update_url(){
	u=$(prop "$MODDIR" updateJson)
	[ -n "${u:-}" ] || u=$(prop "$M/hidehub" updateJson)
	printf '%s' "$u"
}

selfinfo(){ # 读取本模块 update.json 原文
	u=$(self_update_url)
	[ -n "${u:-}" ] || { echo '{"ok":false,"err":"no_updatejson"}'; return 1; }
	mkdir -p "$STATE" 2>/dev/null
	if fetch_json "$u" "$STATE/self_update.json"; then
		cat "$STATE/self_update.json"
	else
		echo '{"ok":false,"err":"fetch_failed"}'
		return 1
	fi
}

# ---------------- 子模块更新清单（OpenList subs/manifest.json） ----------------
subs_rank(){ # 固定安装/展示顺序：依赖在前，NoMount 元模块必须在最后
  case "$1" in
    zygisksu) printf '10\n' ;;
    hma_oss_zygisk) printf '20\n' ;;
    zygisk_fusehide) printf '30\n' ;;
    susfs_allinone) printf '40\n' ;;
    susfs_guard_lkm) printf '50\n' ;;
    fgetpriority-next) printf '60\n' ;;
    UFCS) printf '70\n' ;;
    dsh-ksu-bridge) printf '80\n' ;;
    ADK_MVP) printf '82\n' ;;
    Aurora_clear) printf '83\n' ;;
    cosa_injector) printf '84\n' ;;
    OFreezer_Tombstone_Optimizer) printf '85\n' ;;
    SingBox_For_Magisk) printf '86\n' ;;
    nomount) printf '90\n' ;;
    *) printf '87\n' ;;
  esac
}
subs_sort_ids(){ # $1=空格分隔的 id；按固定顺序输出
  for _ssid in $1; do
    printf '%03d %s\n' "$(subs_rank "$_ssid")" "$_ssid"
  done | sort -k1,1n -k2,2 | awk '{print $2}'
}
subs_conf(){ # $1 = subs.conf 的键
	_f="$MODDIR/payload/config/subs.conf"
	[ -f "$_f" ] || return 0
	sed -n 's/^[[:space:]]*'"$1"'[[:space:]]*=[[:space:]]*//p' "$_f" 2>/dev/null | head -1 | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}
subs_manifest_url(){ subs_conf manifest; }
subs_manifest_get(){ # $1 = 输出文件
	_mu=$(subs_manifest_url)
	[ -n "${_mu:-}" ] || return 1
	fetch_json "$_mu" "$1"
}
man_line(){ # $1=manifest 文件 $2=模块 id；输出该模块的单行 JSON
	[ -f "$1" ] || return 1
	grep -m1 "\"id\":\"$2\"" "$1" 2>/dev/null
}
man_field(){ # $1=单行 JSON $2=字段名（字符串值）
	printf '%s' "$1" | sed -n 's/.*"'"$2"'":"\([^"]*\)".*/\1/p' | head -1
}
man_num(){ # $1=单行 JSON $2=字段名（数字值）
	printf '%s' "$1" | sed -n 's/.*"'"$2"'":\([0-9][0-9]*\).*/\1/p' | head -1
}
man_to_json(){ # $1=单行 JSON $2=输出 update.json
	_v=$(man_field "$1" version)
	_c=$(man_num "$1" versionCode)
	_u=$(man_field "$1" url)
	[ -n "${_u:-}" ] || return 1
	if [ "$(man_num "$1" size)" -gt 47000000 ] 2>/dev/null; then
		printf '{"version":"%s","versionCode":%s,"zipUrl":"%s","size":%s,"sha256":"%s","parts":%s}\n' \
			"$(json_esc "$_v")" "${_c:-0}" "$(json_esc "$_u")" "$(man_num "$1" size)" "$(man_field "$1" sha256)" \
			"$(printf '%s' "$1" | sed -n 's/.*"parts":\[\([^]]*\)\].*/[\1]/p')" > "$2"
	else
		printf '{"version":"%s","versionCode":%s,"zipUrl":"%s"}\n' "$(json_esc "$_v")" "${_c:-0}" "$(json_esc "$_u")" > "$2"
	fi
}
subs_dl_one(){ # $1=id $2=目标 zip；从 subs 清单下载并校验
	_did=$1; _dout=$2
	_dman="$STATE/subs/manifest.json"
	[ -s "$_dman" ] || { mkdir -p "$STATE/subs" 2>/dev/null; subs_manifest_get "$_dman" >/dev/null 2>&1; }
	[ -s "$_dman" ] || return 1
	_dln=$(man_line "$_dman" "$_did")
	[ -n "$_dln" ] || return 1
	_du=$(man_field "$_dln" url)
	if [ -z "$_du" ]; then
		_df=$(man_field "$_dln" file)
		[ -n "$_df" ] && _du="$(subs_conf base | sed 's#/*$##')/$_df"
	fi
	[ -n "$_du" ] || return 1
	mkdir -p "${_dout%/*}" 2>/dev/null
	_dtmp="${_dout}.part.$$"
	_dsize=$(man_num "$_dln" size)
	_dsha=$(man_field "$_dln" sha256)
	_dsb=$(subs_conf base)
	_dparts=$(printf '%s' "$_dln" | sed -n 's/.*"parts":\[\([^]]*\)\].*/\1/p' | sed 's/[",]/ /g; s/  */ /g; s/^ //; s/ $//')
	if [ -n "${_dparts:-}" ] && [ "${_dsize:-0}" -gt 47000000 ] 2>/dev/null; then
		rm -f "$_dtmp" 2>/dev/null
		for _dn in $_dparts; do
			_dp="${_dsb%/}/$_dn"
			_dpt="${_dtmp}.${_dn##*/}.dl"
			if ! http_fetch "$_dp" "$_dpt" 300 || [ ! -s "$_dpt" ]; then rm -f "$_dpt" "$_dtmp"; return 1; fi
			cat "$_dpt" >> "$_dtmp" 2>/dev/null || { rm -f "$_dpt" "$_dtmp"; return 1; }
			rm -f "$_dpt" 2>/dev/null
		done
	elif ! http_fetch "$_du" "$_dtmp" 300; then
		rm -f "$_dtmp"; return 1
	fi
	if [ -n "${_dsize:-}" ] && [ "$_dsize" -gt 0 ] 2>/dev/null && [ "$(stat -c %s "$_dtmp" 2>/dev/null)" != "$_dsize" ]; then
		rm -f "$_dtmp"; return 1
	fi
	if [ -n "${_dsha:-}" ]; then
		_dgot=$(sha256sum "$_dtmp" 2>/dev/null | cut -d' ' -f1)
		[ "$_dgot" = "$_dsha" ] || { rm -f "$_dtmp"; return 1; }
	fi
	if unzip -t "$_dtmp" >/dev/null 2>&1; then
		if mv -f "$_dtmp" "$_dout" 2>/dev/null; then return 0; fi
	fi
	rm -f "$_dtmp" 2>/dev/null
	return 1
}

resolve_update_json(){ # $1=id $2=模块目录 $3=输出 update.json；主模块走自身 updateJson，子模块只走 OpenList 清单
	_rid=$1; _rd=$2; _rout=$3
	if [ "$_rid" = hidehub ]; then
		_ruj=$(self_update_url)
		[ -n "${_ruj:-}" ] || return 1
		fetch_json "$_ruj" "$_rout" && return 0
		return 1
	fi
	_rman="$STATE/upd/_subs_manifest.json"
	mkdir -p "$STATE/upd" 2>/dev/null
	_rnew="${_rman}.new.$$"
	if subs_manifest_get "$_rnew" >/dev/null 2>&1 && [ -s "$_rnew" ] && grep -q '"items"' "$_rnew" 2>/dev/null; then
		mv -f "$_rnew" "$_rman" 2>/dev/null
	fi
	rm -f "$_rnew" 2>/dev/null
	[ -s "$_rman" ] || return 1
	_rline=$(man_line "$_rman" "$_rid")
	[ -n "${_rline:-}" ] || return 1
	man_to_json "$_rline" "$_rout"
}

ver_newer(){ # $1 新版本，$2 当前版本；新 > 当前 返回 0
	a=$(printf '%s' "${1#v}" | tr -d ' ')
	b=$(printf '%s' "${2#v}" | tr -d ' ')
	i=1
	while [ "$i" -le 4 ]; do
		x=$(printf '%s' "$a" | cut -d. -f"$i")
		y=$(printf '%s' "$b" | cut -d. -f"$i")
		case "$x" in ''|*[!0-9]*) x=0 ;; esac
		case "$y" in ''|*[!0-9]*) y=0 ;; esac
		[ "$x" -gt "$y" ] && return 0
		[ "$x" -lt "$y" ] && return 1
		i=$((i + 1))
	done
	return 1
}

# ------------------------------------------------------------
# 异步任务：__bg <name> <hub args...> 后台执行；__br <name> 读结果
# 面板的同步桥接会阻塞 WebView，长任务（网络/状态汇总）必须走后台 + 轮询
# ------------------------------------------------------------
shq1(){ printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

bg_start(){ # $1=任务名 $2=hub 子命令 $3...=子命令参数
  _bn=$1; _bcmd=$2; shift 2
  case "$_bn" in ''|*/*|.*) echo '{"ok":false,"err":"bad_name"}'; return 1 ;; esac
  mkdir -p "$STATE/bg" 2>/dev/null
  _bh="$STATE/bg/$_bn"
  rm -f "$_bh.rc" "$_bh.out" 2>/dev/null
  date +%s >"$_bh.ts" 2>/dev/null
  _self="$0"; [ -f "$_self" ] || _self=/data/adb/modules/hidehub/bin/hub.sh
  _bgcmd="sh $(shq1 "$_self") $(shq1 "$_bcmd")"
  for _a in "$@"; do _bgcmd="$_bgcmd $(shq1 "$_a")"; done
  _bgsh="$_bgcmd > $(shq1 "$_bh.out") 2>&1; echo \$? > $(shq1 "$_bh.rc")"
  if command -v setsid >/dev/null 2>&1; then
    setsid sh -c "$_bgsh" >/dev/null 2>&1 &
  else
    sh -c "$_bgsh" >/dev/null 2>&1 &
  fi
  printf '{"ok":true,"started":true}\n'
}

bg_read(){ # $1=name → 首行 __running=1 或 __rc=<n>，其后是任务输出
  _bn=$1
  case "$_bn" in ''|*/*|.*) echo '{"ok":false,"err":"bad_name"}'; return 1 ;; esac
  _bh="$STATE/bg/$_bn"
  if [ -f "$_bh.rc" ]; then
    _rc=$(cat "$_bh.rc" 2>/dev/null); [ -n "$_rc" ] || _rc=0
    printf '__rc=%s\n' "$_rc"
    cat "$_bh.out" 2>/dev/null
    return 0
  fi
  if [ -f "$_bh.ts" ]; then
    _bt=$(cat "$_bh.ts" 2>/dev/null); case "$_bt" in ''|*[!0-9]*) _bt=0 ;; esac
    if [ "$_bt" -gt 0 ] && [ $(( $(date +%s) - _bt )) -gt 240 ]; then
      printf '__rc=124\n{"ok":false,"err":"timeout"}\n'
      return 0
    fi
  fi
  printf '__running=1\n'
}

cmd_updates(){ # $1=force：手动刷新时跳过多余的缓存等待
  frc=${1:-}
  ud=$STATE/upd
  mkdir -p "$ud" 2>/dev/null; chmod 700 "$STATE" 2>/dev/null
  rm -f "$ud"/*.json 2>/dev/null
  _man="$ud/_subs_manifest.json"
  _manok=false
  _selfurl=$(self_update_url)
  # 首次进入通常已由子模块页拉过清单；五分钟内直接复用，避免重复联网。
  if [ "$frc" != "force" ] && [ -s "$STATE/subs/manifest.json" ] &&
     grep -q '"items"' "$STATE/subs/manifest.json" 2>/dev/null; then
    _mt=$(stat -c %Y "$STATE/subs/manifest.json" 2>/dev/null || echo 0)
    case "$_mt" in ''|*[!0-9]*) _mt=0 ;; esac
    _now=$(date +%s)
    if [ "$_mt" -gt 0 ] && [ $((_now - _mt)) -lt 300 ]; then
      if cp -f "$STATE/subs/manifest.json" "$_man" 2>/dev/null && [ -s "$_man" ]; then
        _manok=true
      fi
    fi
  fi
  _mpid=""
  _spid=""
  if [ "$_manok" != "true" ]; then
    rm -f "$_man" 2>/dev/null
    ( subs_manifest_get "$_man" >/dev/null 2>&1 ) &
    _mpid=$!
  fi
  ids=""
  if [ -n "$_selfurl" ]; then
    ( fetch_json "$_selfurl" "$ud/hidehub.json" >/dev/null 2>&1 ) &
    _spid=$!
    ids="hidehub"
  fi
  # 主包更新源和子模块清单并行拉取，检查耗时取两者较大值而不是相加。
  [ -n "$_mpid" ] && wait "$_mpid" 2>/dev/null || true
  [ -n "$_spid" ] && wait "$_spid" 2>/dev/null || true
  if [ "$_manok" != "true" ] && [ -s "$_man" ] && grep -q '"items"' "$_man" 2>/dev/null; then
    _manok=true
  fi
  # 子模块完全以 OpenList 清单为准，不再查询各子模块自带的 GitHub updateJson
  for d in "$M"/*; do
    { [ -f "$d/module.prop" ] || [ -f "$d/module.prop.hide" ]; } || continue
    id=${d##*/}
    [ "$id" = hidehub ] && continue
    [ "$_manok" = true ] || continue
    _line=$(man_line "$_man" "$id")
    [ -n "$_line" ] || continue
    if man_to_json "$_line" "$ud/$id.json" 2>/dev/null; then
      ids="$ids $id"
    fi
  done
  first=1; fail=0; ups=0
  [ "$_manok" = true ] || fail=1
  printf '{"ok":true,"items":['
  for id in $ids; do
    d=$M/$id
    cur=$(prop "$d" versionCode); [ -n "$cur" ] || cur=0
    f=$ud/$id.json
    if [ ! -s "$f" ]; then
      [ "$first" = 1 ] || printf ','
      first=0
      if [ "$id" = hidehub ]; then
        printf '{"id":"%s","cur":%s,"err":true,"url":"%s"}' "$id" "$cur" "$(json_esc "$(self_update_url)")"
      else
        printf '{"id":"%s","cur":%s,"err":true}' "$id" "$cur"
      fi
      fail=$((fail + 1))
      continue
    fi
    latest=$(json_num "$f"); [ -n "$latest" ] || latest=0
    ver=$(json_ver "$f")
    upd=false
    if [ "$latest" -gt "$cur" ] 2>/dev/null; then upd=true; ups=$((ups + 1)); fi
    [ "$first" = 1 ] || printf ','
    first=0
    curv=$(prop "$d" version); [ -n "$curv" ] || curv="v$cur"
    printf '{"id":"%s","cur":%s,"latest":%s,"curv":"%s","ver":"%s","upd":%s}' \
      "$id" "$cur" "$latest" "$(json_esc "$curv")" "$(json_esc "$ver")" "$upd"
  done
  printf '],"fail":%d,"updates":%d}\n' "$fail" "$ups"
}

ksud_bin(){
  for c in /data/adb/ksud /data/adb/ksu/bin/ksud; do
    [ -x "$c" ] && { printf '%s' "$c"; return 0; }
  done
  printf '%s' ''
}

upd_worker_alive(){ # $1=pid；确认是本模块的 __dl 后台任务，避免旧 PID 被复用误判
  case "${1:-}" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$1" 2>/dev/null || return 1
  if [ -r "/proc/$1/cmdline" ]; then
    _wc=$(tr '\000' ' ' < "/proc/$1/cmdline" 2>/dev/null)
    case "$_wc" in *hub.sh*__dl*) return 0 ;; esac
    return 1
  fi
  return 0
}

upd_kill_tree(){ # $1=信号 $2=进程 PID：先记录子进程再逐层结束，避免留下孤儿下载/安装进程
  _kt_sig=$1; _kt_pid=$2
  _kt_kids=$(pgrep -P "$_kt_pid" 2>/dev/null)
  kill -s "$_kt_sig" "$_kt_pid" 2>/dev/null
  for _kt_c in $_kt_kids; do upd_kill_tree "$_kt_sig" "$_kt_c"; done
}

do_update(){ # $1 = 模块 id（后台执行）
  id=$1
  d=$M/$id
  stf=$STATE/upd_task_$id.json
  printf '%s\n' "$$" > "$STATE/upd_task_$id.pid" 2>/dev/null
  tmp=$STATE/upd/$id.json
  mkdir -p "$STATE/upd" 2>/dev/null
  rm -f "$tmp"
  printf '{"running":true,"stage":"check"}\n' >"$stf"
  if ! resolve_update_json "$id" "$d" "$tmp"; then
    if [ -s "$STATE/upd/_subs_manifest.json" ]; then
      printf '{"running":false,"ok":false,"err":"no_updatejson"}\n' >"$stf"
    else
      printf '{"running":false,"ok":false,"err":"fetch_failed"}\n' >"$stf"
    fi
    return 1
  fi
  latest=$(json_num "$tmp"); ver=$(json_ver "$tmp")
  cur=$(prop "$d" versionCode); [ -n "$cur" ] || cur=0
  [ -n "$latest" ] || latest=0
  if [ "$latest" -le "$cur" ] 2>/dev/null; then
    printf '{"running":false,"ok":true,"skipped":true,"err":"no_update","cur":%s,"latest":%s,"ver":"%s"}\n' "$cur" "$latest" "$(json_esc "$ver")" >"$stf"
    log "update-skip $id cur=$cur latest=$latest"
    return 0
  fi
  zurl=$(sed -n 's/.*"zipUrl"[ ]*:[ ]*"\([^"]*\)".*/\1/p' "$tmp" | head -1)
  if [ -z "$zurl" ]; then
    printf '{"running":false,"ok":false,"err":"no_zipurl"}\n' >"$stf"
    return 1
  fi
  _upd_base=/data/local/tmp/hidehub_updates
  dir="$_upd_base/$id-$$"
  mkdir -p "$dir" 2>/dev/null
  if [ ! -d "$dir" ] || [ ! -w "$dir" ]; then
    printf '{"running":false,"ok":false,"err":"temp_unavailable","ver":"%s","latest":%s}\n' "$(json_esc "$ver")" "$latest" >"$stf"
    return 1
  fi
  _upd_cleanup(){
    rm -rf "$dir" 2>/dev/null
    rmdir "$_upd_base" 2>/dev/null
    rm -rf /sdcard/Download/hidehub_updates 2>/dev/null
  }
  trap '_upd_cleanup' 0
  trap '_upd_cleanup; exit 129' HUP
  trap '_upd_cleanup; exit 130' INT
  trap '_upd_cleanup; exit 143' TERM
  dest=$dir/$id-$latest.zip
  zparts=$(sed -n 's/.*"parts"[ ]*:[ ]*\[\([^]]*\)\].*/\1/p' "$tmp" | head -1 | sed 's/[",]/ /g; s/  */ /g; s/^ //; s/ $//')
  zsize=$(sed -n 's/.*"size"[ ]*:[ ]*\([0-9][0-9]*\).*/\1/p' "$tmp" | head -1)
  zsha=$(sed -n 's/.*"sha256"[ ]*:[ ]*"\([^"]*\)".*/\1/p' "$tmp" | head -1)
  [ -n "${zsize:-}" ] || zsize=0

  # 期望大小（HEAD，跟随重定向），用于进度百分比
  total="$zsize"
  if [ "$zsize" = "0" ] && command -v curl >/dev/null 2>&1; then
    total=$(curl -sIL --max-time 20 --connect-timeout 8 "$zurl" 2>/dev/null | sed -n 's/^[Cc]ontent-[Ll]ength:[[:space:]]*//p' | tail -1 | tr -d '\r ')
  fi
  case "$total" in ''|*[!0-9]*) total=0 ;; esac

  printf '{"running":true,"stage":"download","ver":"%s","latest":%s,"pct":0,"got":0,"total":%s}\n' "$(json_esc "$ver")" "$latest" "$total" >"$stf"

  # 单个文件下载：后台客户端 + 轮询已写入大小
  dl_fetch(){
    _dfurl=$1; _dfout=$2; _dfbase=$3
    rm -f "$_dfout"
    if command -v curl >/dev/null 2>&1; then
      curl -fL --max-time 900 --connect-timeout 10 --speed-time 20 --speed-limit 2048 "$_dfurl" -o "$_dfout" >/dev/null 2>&1 &
    elif [ -x "$MODDIR/bin/curl" ]; then
      "$MODDIR/bin/curl" -fL --max-time 900 --connect-timeout 10 --speed-time 20 --speed-limit 2048 "$_dfurl" -o "$_dfout" >/dev/null 2>&1 &
    else
      _w=""
      for _wb in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /system/bin/busybox /system/xbin/busybox; do
        [ -x "$_wb" ] && _w="$_wb wget" && break
      done
      [ -n "$_w" ] || command -v wget >/dev/null 2>&1 && [ -z "$_w" ] && _w="wget"
      [ -n "$_w" ] || return 1
      $_w -q -T 900 -O "$_dfout" "$_dfurl" >/dev/null 2>&1 &
    fi
    cpid=$!
    while kill -0 "$cpid" 2>/dev/null; do
      _dfgot=$(stat -c %s "$_dfout" 2>/dev/null); [ -n "$_dfgot" ] || _dfgot=0
      got=$((_dfbase + _dfgot))
      pct=0
      if [ "$total" -gt 0 ] 2>/dev/null; then
        pct=$((got * 100 / total))
        [ "$pct" -gt 99 ] && pct=99
      fi
      printf '{"running":true,"stage":"download","ver":"%s","latest":%s,"pct":%s,"got":%s,"total":%s}\n' "$(json_esc "$ver")" "$latest" "$pct" "$got" "$total" >"$stf"
      sleep 1
    done
    wait "$cpid" 2>/dev/null; rc=$?
    [ "$rc" -eq 0 ] || return 1
    _dfgot=$(stat -c %s "$_dfout" 2>/dev/null); [ -n "$_dfgot" ] || _dfgot=0
    [ "$_dfgot" -gt 0 ] || return 1
    return 0
  }

  if [ -n "$zparts" ]; then
    rm -f "$dest" "$dest.jp.part" 2>/dev/null
    _jp_off=0
    _jp_ok=1
    for _jp in $zparts; do
      _jp_url="${zurl%/*}/$_jp"
      if dl_fetch "$_jp_url" "$dest.jp.part" "$_jp_off"; then
        cat "$dest.jp.part" >> "$dest" 2>/dev/null || _jp_ok=0
        _jp_sz=$(stat -c %s "$dest.jp.part" 2>/dev/null); [ -n "$_jp_sz" ] || _jp_sz=0
        _jp_off=$((_jp_off + _jp_sz))
      else
        _jp_ok=0
      fi
      rm -f "$dest.jp.part" 2>/dev/null
      [ "$_jp_ok" = "1" ] || break
    done
    got=$_jp_off
  else
    if dl_fetch "$zurl" "$dest" 0; then _jp_ok=1; else _jp_ok=0; fi
    got=$(stat -c %s "$dest" 2>/dev/null); [ -n "$got" ] || got=0
  fi
  if [ "$_jp_ok" = "1" ] && [ "$total" -gt 0 ] 2>/dev/null && [ "$got" -ne "$total" ]; then _jp_ok=0; fi
  if [ "$_jp_ok" = "1" ] && [ -n "$zsha" ]; then
    _got_sha=$(sha256sum "$dest" 2>/dev/null | cut -d' ' -f1)
    [ "$_got_sha" = "$zsha" ] || _jp_ok=0
  fi
  if [ "$_jp_ok" = "1" ]; then unzip -t "$dest" >/dev/null 2>&1 || _jp_ok=0; fi
  if [ "$_jp_ok" != "1" ]; then
    printf '{"running":false,"ok":false,"err":"download_failed","ver":"%s","latest":%s}\n' "$(json_esc "$ver")" "$latest" >"$stf"
    return 1
  fi
  # ---- 安装阶段：调用 root 管理器（ksud / magisk / apd）安装，并把输出实时写进状态 ----
  _ilog="$STATE/upd_install_$id.log"
  : > "$_ilog" 2>/dev/null
  printf '{"running":true,"stage":"install","ver":"%s","latest":%s,"pct":100,"got":%s,"total":%s,"log":"\n"}\n' \
    "$(json_esc "$ver")" "$latest" "$got" "$total" >"$stf"

  # 选安装器：KernelSU 系优先 ksud；Magisk 系 magisk --install-module；APatch 用 apd
  _inst_cmd=""
  K=$(ksud_bin)
  if [ -n "$K" ]; then
    _inst_cmd="$K module install"
  elif [ -x /data/adb/magisk/magisk ]; then
    _inst_cmd="/data/adb/magisk/magisk --install-module"
  elif command -v magisk >/dev/null 2>&1; then
    _inst_cmd="magisk --install-module"
  elif [ -x /data/adb/apd ]; then
    _inst_cmd="/data/adb/apd module install"
  fi
  if [ -z "$_inst_cmd" ]; then
    printf '{"running":false,"ok":false,"err":"no_installer","ver":"%s","latest":%s}\n' \
      "$(json_esc "$ver")" "$latest" >"$stf"
    return 1
  fi

  # 后台执行安装，同时把日志尾部写入状态（面板弹窗里能看到「面具/ksud」的输出）
  ( /system/bin/env -i PATH=/system/bin:/system/xbin:/sbin:/usr/bin:/data/adb/ksu/bin HOME=/data/local/tmp TMPDIR=/data/local/tmp \
      sh -c "$_inst_cmd \"$dest\"" >"$_ilog" 2>&1; echo "$?" >"$_ilog.rc" ) &
  _ipid=$!
  _last_tail=""
  while kill -0 "$_ipid" 2>/dev/null; do
    _tail=$(tail -n 12 "$_ilog" 2>/dev/null | awk 'BEGIN{printf ""}{gsub(/\\/,"\\\\");gsub(/"/,"\\\"");printf "%s\\n",$0}')
    if [ "$_tail" != "$_last_tail" ]; then
      _last_tail="$_tail"
      printf '{"running":true,"stage":"install","ver":"%s","latest":%s,"pct":100,"got":%s,"total":%s,"log":"%s"}\n' \
        "$(json_esc "$ver")" "$latest" "$got" "$total" "$_tail" >"$stf"
    fi
    sleep 1
  done
  wait "$_ipid" 2>/dev/null
  _rc=$(cat "$_ilog.rc" 2>/dev/null); [ -n "$_rc" ] || _rc=1
  rm -f "$_ilog.rc" 2>/dev/null
  _tail=$(tail -n 20 "$_ilog" 2>/dev/null | awk 'BEGIN{printf ""}{gsub(/\\/,"\\\\");gsub(/"/,"\\\"");printf "%s\\n",$0}')
  if [ "$_rc" = "0" ]; then
    if [ "$id" = "nomount" ]; then
      _nmd="$M/nomount"
      if [ -d "$_nmd" ]; then
        ln -sfn "$_nmd" /data/adb/metamodule 2>/dev/null
        if [ -f "$_nmd/module.prop" ]; then
          [ -f "$_nmd/module.prop.bak" ] || cp -f "$_nmd/module.prop" "$_nmd/module.prop.bak" 2>/dev/null
          mv -f "$_nmd/module.prop" "$_nmd/module.prop.hide" 2>/dev/null
        fi
      fi
    fi
    if [ "$id" = "SingBox_For_Magisk" ]; then
      _sbd="$M/SingBox_For_Magisk"
      if [ -f "$_sbd/module.prop" ]; then
        [ -f "$_sbd/module.prop.bak" ] || cp -f "$_sbd/module.prop" "$_sbd/module.prop.bak" 2>/dev/null
        mv -f "$_sbd/module.prop" "$_sbd/module.prop.hide" 2>/dev/null
      fi
    fi
    if [ "$id" = "dsh-ksu-bridge" ]; then
      _dsb="$M/dsh-ksu-bridge"
      if [ -f "$_dsb/module.prop" ]; then
        [ -f "$_dsb/module.prop.bak" ] || cp -f "$_dsb/module.prop" "$_dsb/module.prop.bak" 2>/dev/null
        mv -f "$_dsb/module.prop" "$_dsb/module.prop.hide" 2>/dev/null
      fi
    fi
    if [ "$id" = "ADK_MVP" ]; then
      _akd="$M/ADK_MVP"
      if [ -f "$_akd/module.prop" ]; then
        [ -f "$_akd/module.prop.bak" ] || cp -f "$_akd/module.prop" "$_akd/module.prop.bak" 2>/dev/null
        mv -f "$_akd/module.prop" "$_akd/module.prop.hide" 2>/dev/null
      fi
    fi
    if [ "$id" = "Aurora_clear" ]; then
      _aud="$M/Aurora_clear"
      if [ -f "$_aud/module.prop" ]; then
        [ -f "$_aud/module.prop.bak" ] || cp -f "$_aud/module.prop" "$_aud/module.prop.bak" 2>/dev/null
        mv -f "$_aud/module.prop" "$_aud/module.prop.hide" 2>/dev/null
      fi
    fi
    if [ "$id" = "cosa_injector" ]; then
      _rcd="$M/cosa_injector"
      if [ -f "$_rcd/module.prop" ]; then
        [ -f "$_rcd/module.prop.bak" ] || cp -f "$_rcd/module.prop" "$_rcd/module.prop.bak" 2>/dev/null
        mv -f "$_rcd/module.prop" "$_rcd/module.prop.hide" 2>/dev/null
      fi
    fi
    if [ "$id" = "OFreezer_Tombstone_Optimizer" ]; then
      _ofzd="$M/OFreezer_Tombstone_Optimizer"
      if [ -f "$_ofzd/module.prop" ]; then
        [ -f "$_ofzd/module.prop.bak" ] || cp -f "$_ofzd/module.prop" "$_ofzd/module.prop.bak" 2>/dev/null
        mv -f "$_ofzd/module.prop" "$_ofzd/module.prop.hide" 2>/dev/null
      fi
    fi
    printf '{"running":false,"ok":true,"installed":true,"ver":"%s","latest":%s,"reboot":true,"log":"%s"}\n' \
      "$(json_esc "$ver")" "$latest" "$_tail" >"$stf"
    log "update-installed $id $ver"
  else
    printf '{"running":false,"ok":false,"err":"install_failed","rc":%s,"ver":"%s","latest":%s,"log":"%s"}\n' \
      "$_rc" "$(json_esc "$ver")" "$latest" "$_tail" >"$stf"
    return 1
  fi
}
cmd_update(){ # $1 = 模块 id（未安装时也从 subs 清单安装）；立即返回，版本检查在后台做
  invalidate_status
  id=${1:-}
  case "$id" in ''|*/*|.*) echo '{"ok":false,"err":"bad_id"}'; return 1 ;; esac
  stf=$STATE/upd_task_$id.json
  if [ -f "$stf" ] && grep -q '"running":true' "$stf" 2>/dev/null; then
    _oldpid=$(cat "$STATE/upd_task_$id.pid" 2>/dev/null)
    if upd_worker_alive "${_oldpid:-}"; then
      echo '{"ok":true,"running":true}'
      return 0
    fi
    # 上一次任务进程已经没了但状态还停在 running，清掉后允许重新开始
    printf '{"running":false,"ok":false,"err":"interrupted"}\n' >"$stf"
    rm -f "$STATE/upd_task_$id.pid" 2>/dev/null
  fi
  mkdir -p "$STATE/upd" 2>/dev/null
  printf '{"running":true,"stage":"check"}\n' >"$stf"
  rm -f "$STATE/upd_task_$id.pid" 2>/dev/null
  # 用 setsid 脱离 WebUI/ksud 的进程组，避免页面关闭或 exec 结束时下载进程被一起杀掉
  _self="$0"; [ -f "$_self" ] || _self=/data/adb/modules/hidehub/bin/hub.sh
  if command -v setsid >/dev/null 2>&1; then
    setsid sh "$_self" __dl "$id" >/dev/null 2>&1 &
  else
    ( do_update "$id" ) >/dev/null 2>&1 &
  fi
  # 等后台进程写出 PID 再返回；否则紧接着的进度轮询会把刚启动的任务误判为已中断
  _wn=0
  while [ ! -s "$STATE/upd_task_$id.pid" ] && [ "$_wn" -lt 3 ]; do
    sleep 1
    _wn=$((_wn + 1))
  done
  echo '{"ok":true,"started":true}'
}
cmd_updatestatus(){ # $1 = 模块 id
  id=${1:-}
  stf=$STATE/upd_task_$id.json
  if [ -s "$stf" ]; then
    if grep -q '"running":true' "$stf" 2>/dev/null; then
      _up=$(cat "$STATE/upd_task_$id.pid" 2>/dev/null)
      if ! upd_worker_alive "${_up:-}"; then
        printf '{"running":false,"ok":false,"err":"interrupted"}\n' >"$stf"
        rm -f "$STATE/upd_task_$id.pid" 2>/dev/null
      fi
    fi
    cat "$stf"
  else
    echo '{"running":false,"ok":false,"err":"no_task"}'
  fi
}

cmd_reset(){ # $1 = 模块 id；结束卡住的后台任务并清理进度，供面板重试
  id=${1:-}
  case "$id" in ''|*/*|.*) echo '{"ok":false,"err":"bad_id"}'; return 1 ;; esac
  _rp=$(cat "$STATE/upd_task_$id.pid" 2>/dev/null)
  if upd_worker_alive "${_rp:-}"; then
    upd_kill_tree TERM "$_rp"
    sleep 1
    upd_kill_tree KILL "$_rp"
  fi
  rm -f "$STATE/upd_task_$id.json" "$STATE/upd_task_$id.pid" 2>/dev/null
  echo '{"ok":true}'
}
cmd_devmode(){ # $1 = 1 开启 / 0 关闭 USB 调试与开发者模式
  invalidate_status
  want=${1:-0}
  if [ "$want" = "1" ]; then
    settings put global adb_enabled 1
    settings put global development_settings_enabled 1
  else
    settings put global adb_enabled 0
    settings put global development_settings_enabled 0
  fi
  a=$(settings get global adb_enabled | tr -d ' ')
  b=$(settings get global development_settings_enabled | tr -d ' ')
  devv=false
  if [ "$a" = "1" ] || [ "$b" = "1" ]; then devv=true; fi
  printf '{"ok":true,"dev":%s}\n' "$devv"
}

cmd_url(){
  [ -n "${1:-}" ] || { echo fail; return 1; }
  out=$(am start --user 0 -a android.intent.action.VIEW -d "$1" 2>&1)
  case "$out" in *Starting*|*Warning*) echo ok; return 0 ;; esac
  out=$(am start -a android.intent.action.VIEW -d "$1" 2>&1)
  case "$out" in *Starting*|*Warning*) echo ok; return 0 ;; esac
  echo fail; return 1
}

# ------------------------------------------------------------
# 全部配置：读取 / 写入 / 应用（面板「配置」页）
# ------------------------------------------------------------
CFGDIR="$MODDIR/payload/config"

cfg_kv_json(){ # $1=kv 文件 → JSON 对象
  [ -f "$1" ] || { printf '{}'; return 0; }
  awk '
    BEGIN { printf "{" }
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    {
      i = index($0, "=")
      if (i == 0) next
      k = substr($0, 1, i - 1)
      v = substr($0, i + 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
      gsub(/\r$/, "", v)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
      if (k == "") next
      gsub(/\\/, "\\\\", v)
      gsub(/"/, "\\\"", v)
      printf "%s\"%s\":\"%s\"", (n++ ? "," : ""), k, v
    }
    END { printf "}" }
  ' "$1"
}

cfg_list_json(){ # $1=包名列表文件 → JSON 字符串数组
  [ -f "$1" ] || { printf '[]'; return 0; }
  awk '
    BEGIN { printf "[" }
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    /^[[:space:]]*enabled[[:space:]]*=/ { next }
    {
      line = $0
      gsub(/\r$/, "", line)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
      if (line == "") next
      gsub(/\\/, "\\\\", line)
      gsub(/"/, "\\\"", line)
      printf "%s\"%s\"", (n++ ? "," : ""), line
    }
    END { printf "]" }
  ' "$1"
}

cmd_subs(){ # 列出 subs 清单里的子模块与已装状态
  _sf="$STATE/subs/manifest.json"
  mkdir -p "$STATE/subs" 2>/dev/null
  if subs_manifest_get "$_sf" >/dev/null 2>&1; then
    cp -f "$_sf" "$_sf.cache" 2>/dev/null
  elif [ ! -s "$_sf" ] && [ -s "$_sf.cache" ]; then
    cp -f "$_sf.cache" "$_sf" 2>/dev/null
  fi
  if [ ! -s "$_sf" ]; then
    echo '{"ok":false,"err":"manifest_failed"}'
    return 1
  fi
  printf '{"ok":true,"items":['
  _first=1
  _mlist=$(sed -n 's/.*"id":"\([^"]*\)".*/\1/p' "$_sf" 2>/dev/null)
  _mlist=$(subs_sort_ids "$_mlist")
  for _sid in $_mlist; do
    _sln=$(man_line "$_sf" "$_sid")
    [ -n "$_sln" ] || continue
    _sname=$(man_field "$_sln" name)
    _sver=$(man_field "$_sln" version)
    _svc=$(man_num "$_sln" versionCode)
    _surl=$(man_field "$_sln" url)
    _sd="$M/$_sid"
    _inst=false; _cur=0; _state="missing"
    if [ -d "$_sd" ]; then
      _inst=true
      _cur=$(prop "$_sd" versionCode); [ -n "$_cur" ] || _cur=0
      if [ "${_svc:-0}" -gt "$_cur" ] 2>/dev/null; then _state="update"; else _state="latest"; fi
    fi
    [ "$_first" = 1 ] || printf ','
    _first=0
    printf '{"id":"%s","name":"%s","ver":"%s","vc":%s,"url":"%s","installed":%s,"cur":%s,"state":"%s"}' \
      "$_sid" "$(json_esc "$_sname")" "$(json_esc "$_sver")" "${_svc:-0}" "$(json_esc "$_surl")" "$_inst" "$_cur" "$_state"
  done
  printf ']}\n'
}

cmd_cfg_get(){
  printf '{"ok":true'
  printf ',"zynext":'; cfg_kv_json "$CFGDIR/zynext.conf"
  printf ',"susfs":'; cfg_kv_json "$CFGDIR/susfs.conf"
  printf ',"ksu":'; cfg_kv_json "$CFGDIR/ksu_features.conf"
  printf ',"ksuksu":'; cfg_kv_json "$CFGDIR/ksu_features.ksu.conf"
  printf ',"manager":'; cfg_kv_json "$CFGDIR/manager.conf"
  printf ',"fusehide":'
  cfg_list_json "$CFGDIR/fusehide_apps.conf"
  printf ',"subs":'; cfg_kv_json "$CFGDIR/subs.conf"
  printf ',"source":{"main":"%s","manifest":"%s","base":"%s"}' \
    "$(json_esc "$(self_update_url)")" "$(json_esc "$(subs_conf manifest)")" "$(json_esc "$(subs_conf base)")"
  printf ',"hma":{"rules":%s}' "$(rules_count)"
  printf '}\n'
}

cfg_kv_set(){
  _cf=$1; _ck=$2; _cv=$3
  [ -f "$_cf" ] || return 1
  awk -v k="$_ck" -v v="$_cv" '
    BEGIN { done = 0 }
    $0 ~ "^[[:space:]]*" k "[[:space:]]*=" { if (!done) { print k "=" v; done = 1 }; next }
    { print }
    END { if (!done) print k "=" v }
  ' "$_cf" > "$_cf.tmp.$$" 2>/dev/null || { rm -f "$_cf.tmp.$$"; return 1; }
  mv -f "$_cf.tmp.$$" "$_cf"
}

cmd_cfg_put(){ # $1 = base64 文本：每行 section<TAB>key<TAB>value
  _b64=${1:-}
  [ -n "$_b64" ] || { echo '{"ok":false,"err":"empty"}'; return 1; }
  _tmp="$STATE/.cfgput.$$"
  mkdir -p "$STATE" 2>/dev/null
  printf '%s' "$_b64" | base64 -d > "$_tmp" 2>/dev/null || { rm -f "$_tmp"; echo '{"ok":false,"err":"decode"}'; return 1; }
  _n=0; _err=""
  while IFS="$(printf '\t')" read -r _sec _key _val || [ -n "$_sec" ]; do
    [ -n "$_sec" ] || continue
    _f=""
    case "$_sec" in
      zynext) _f="$CFGDIR/zynext.conf" ;;
      susfs) _f="$CFGDIR/susfs.conf" ;;
      ksu) _f="$CFGDIR/ksu_features.conf" ;;
      ksuksu) _f="$CFGDIR/ksu_features.ksu.conf" ;;
      manager) _f="$CFGDIR/manager.conf" ;;
      subs) _f="$CFGDIR/subs.conf" ;;
      *) _err="bad_section"; break ;;
    esac
    case "$_key" in ''|*[!A-Za-z0-9_]*) _err="bad_key"; break ;; esac
    case "$_val" in *\\*|*\"*) _err="bad_value"; break ;; esac
    if [ "${#_val}" -gt 2048 ]; then _err="too_long"; break; fi
    cfg_kv_set "$_f" "$_key" "$_val" || { _err="write"; break; }
    _n=$((_n + 1))
  done < "$_tmp"
  rm -f "$_tmp" 2>/dev/null
  if [ -n "$_err" ]; then printf '{"ok":false,"err":"%s"}\n' "$_err"; return 1; fi
  printf '{"ok":true,"n":%s}\n' "$_n"
}

cmd_cfg_listput(){ # $1=fusehide  $2=base64 包名列表
  _name=${1:-}; _b64=${2:-}
  case "$_name" in fusehide) ;; *) echo '{"ok":false,"err":"bad_list"}'; return 1 ;; esac
  [ -n "$_b64" ] || { echo '{"ok":false,"err":"empty"}'; return 1; }
  _tmp="$STATE/.cfglist.$$"
  _out="$STATE/.cfglist.out.$$"
  mkdir -p "$STATE" 2>/dev/null
  printf '%s' "$_b64" | base64 -d 2>/dev/null | tr -d '\r' > "$_tmp" || { rm -f "$_tmp"; echo '{"ok":false,"err":"decode"}'; return 1; }
  : > "$_out"
  _bad=""
  while IFS= read -r _l || [ -n "$_l" ]; do
    case "$_l" in ''|'#'*) continue ;; esac
    case "$_l" in *[!A-Za-z0-9_.]*) _bad="bad_line:$_l"; break ;; esac
    case "$_l" in *.*) ;; *) _bad="bad_line:$_l"; break ;; esac
    printf '%s\n' "$_l" >> "$_out"
  done < "$_tmp"
  if [ -n "$_bad" ]; then rm -f "$_tmp" "$_out"; printf '{"ok":false,"err":"%s"}\n' "$(json_esc "$_bad")"; return 1; fi
  cp -f "$_out" "$CFGDIR/fusehide_apps.conf"
  rm -f "$_tmp" "$_out"
  echo '{"ok":true}'
}

cmd_cfg_apply(){
  invalidate_status
  _out="$STATE/cfgapply.log"
  mkdir -p "$STATE" 2>/dev/null
  (
    set +u
    . "$MODDIR/lib.sh"
    AIN_MODID=hidehub
    AIN_STATE_DIR="$STATE"
    AIN_LOG="$STATE/install.log"
    AIN_PAYLOAD="$MODDIR/payload"
    ain_main config
  ) > "$_out" 2>&1
  _rc=$?
  _tail=$(tail -n 80 "$_out" 2>/dev/null | awk '
    BEGIN { printf "\"" }
    { gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\t/, "  "); printf "%s\\n", $0 }
    END { printf "\"" }
  ')
  printf '{"ok":%s,"rc":%s,"log":%s}\n' "$([ "$_rc" = 0 ] && echo true || echo false)" "$_rc" "$_tail"
}

cmd_cfg_hmareload(){
  invalidate_status
  _out="$STATE/hmareload.log"
  mkdir -p "$STATE" 2>/dev/null
  (
    set +u
    . "$MODDIR/lib.sh"
    AIN_MODID=hidehub
    AIN_STATE_DIR="$STATE"
    AIN_LOG="$STATE/install.log"
    AIN_PAYLOAD="$MODDIR/payload"
    rm -f "$STATE/hma_config.sha256" 2>/dev/null
    ain_apply_hma
  ) > "$_out" 2>&1
  _rc=$?
  _tail=$(tail -n 40 "$_out" 2>/dev/null | awk '
    BEGIN { printf "\"" }
    { gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\t/, "  "); printf "%s\\n", $0 }
    END { printf "\"" }
  ')
  printf '{"ok":%s,"rc":%s,"log":%s}\n' "$([ "$_rc" = 0 ] && echo true || echo false)" "$_rc" "$_tail"
}

case "${1:-status}" in
  __bg) _bgname=${2:-}; _bgsub=${3:-}; shift 3 2>/dev/null || true; bg_start "$_bgname" "$_bgsub" "$@" ;;
  __br) bg_read "${2:-}" ;;
  status) cmd_status "${2:-}" ;;
  snapshot) cmd_snapshot "${2:-}" ;;
  __warm) MGR_HINT=""; _json=$(status_json); { date +%s; printf "%s\n" "$_json"; } > "$STATE/status.cache" 2>/dev/null ;;
  updates) cmd_updates "${2:-}" ;;
  update) cmd_update "${2:-}" ;;
  updatestatus) cmd_updatestatus "${2:-}" ;;
  __dl) do_update "${2:-}" ;;
  reset) cmd_reset "${2:-}" ;;
  open) cmd_open "${2:-}" "${3:-}" ;;
  run) cmd_run "${2:-}" ;;
  toggle) cmd_toggle "${2:-}" "${3:-}" ;;
  uninstall) cmd_uninstall "${2:-}" ;;
  devmode) cmd_devmode "${2:-0}" ;;
  url) cmd_url "${2:-}" ;;
  cfgget) cmd_cfg_get ;;
  subs) cmd_subs ;;
  cfgput) cmd_cfg_put "${2:-}" ;;
  cfglistput) cmd_cfg_listput "${2:-}" "${3:-}" ;;
  cfgapply) cmd_cfg_apply ;;
  hmareload) cmd_cfg_hmareload ;;
  selfinfo) selfinfo ;;
  *) echo 'usage: hub.sh status|open <id>|toggle <id> <0|1>|uninstall <id>' ;;
esac
