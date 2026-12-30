#!/system/bin/sh
# ============================================================
#  一键隐藏环境 (hidehub)
#  公共逻辑库：customize.sh（刷入时）与 action.sh（一键重跑）共用
#
#  这里做的事情：
#    1) 按顺序强制覆盖安装子模块（不看本机版本，包内为准）
#    4) 写入 Kill UID Seccomp 包名清单
#    5) 写入 HMA-OSS 隐藏配置 config.json
#    6) 写入 Zygisk Next 设置（zynext.conf）
#  本模块含开机脚本，用于接管已隐藏子模块的 post-fs-data / service。
# ============================================================

AIN_MODID=hidehub
AIN_STATE_DIR=/data/adb/hidehub
AIN_LOG=$AIN_STATE_DIR/last-run.log
AIN_TS=$(date +%Y%m%d-%H%M%S)

AIN_KID_MOD=/data/adb/modules/fuckgetpriority
AIN_KID_STORE=/data/adb/fuckgetpriority

AIN_SUBS="zygisksu hma_oss_zygisk zygisk_fusehide susfs_allinone susfs_guard_lkm fgetpriority-next UFCS dsh-ksu-bridge nomount"
AIN_FAILED=""
AIN_HMA_DIR=""
AIN_API=0

# ------------------------------------------------------------
# 输出 / 日志
# ------------------------------------------------------------
ain_echo() {
	if command -v ui_print >/dev/null 2>&1; then
		ui_print "$1"
	else
		echo "$1"
	fi
	if [ -d "$AIN_STATE_DIR" ]; then
		printf '%s\n' "$1" >>"$AIN_LOG" 2>/dev/null
	fi
	return 0
}

ain_log() {
	[ -d "$AIN_STATE_DIR" ] || return 0
	printf '%s\n' "$1" >>"$AIN_LOG" 2>/dev/null
	return 0
}

ain_prepare() {
	mkdir -p "$AIN_STATE_DIR" 2>/dev/null
	chmod 0700 "$AIN_STATE_DIR" 2>/dev/null
	: >"$AIN_LOG" 2>/dev/null
	chmod 0600 "$AIN_LOG" 2>/dev/null
	ain_log "==== 一键隐藏环境 · $AIN_TS ===="
	return 0
}

# ------------------------------------------------------------
# 基础工具
# ------------------------------------------------------------
ain_setup_unzip() {
	if [ -n "${AIN_BB}" ]; then return 0; fi
	if command -v unzip >/dev/null 2>&1; then
		AIN_BB=""
		return 0
	fi
	for ain_c in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /system/bin/busybox /system/xbin/busybox; do
		if [ -x "$ain_c" ]; then
			AIN_BB="$ain_c"
			return 0
		fi
	done
	AIN_BB=""
	return 1
}

ain_uz() {
	if [ -n "${AIN_BB}" ]; then
		"$AIN_BB" unzip "$@"
	else
		unzip "$@"
	fi
}

ain_label() {
	case "$1" in
		zygisksu)        echo "Zygisk Next" ;;
		hma_oss_zygisk)  echo "HMA-OSS Zygisk" ;;
		fuckgetpriority) echo "Kill UID Seccomp" ;;
		zygisk_fusehide) echo "Zygisk-FuseHide" ;;
		fgetpriority-next) echo "fgetpriority-next" ;;
		UFCS)            echo "充电加速" ;;
		dsh-ksu-bridge)  echo "DSH Root Bridge" ;;
		zygisk_lsposed)  echo "LSPosed" ;;
		nomount)         echo "NoMount (元模块)" ;;
		susfs_allinone) echo "LKM SUSFS管理器" ;;
		rkp_mfr_auto)    echo "RKP Manufacturer Auto-Match" ;;
		*)               echo "$1" ;;
	esac
}

# $1 文件  $2 uid:gid  $3 权限  $4 SELinux 类型
ain_perm() {
	chown "$2" "$1" 2>/dev/null
	chmod "$3" "$1" 2>/dev/null
	chcon "u:object_r:$4:s0" "$1" 2>/dev/null
	return 0
}

ain_count_scoop() {
	ain_n=$(grep -c '^  "' "$1" 2>/dev/null)
	[ -n "$ain_n" ] || ain_n=0
	echo "$ain_n"
}

# ------------------------------------------------------------
# 环境自检
# ------------------------------------------------------------
ain_env_check() {
	AIN_API=$(getprop ro.build.version.sdk 2>/dev/null)
	[ -n "$AIN_API" ] || AIN_API="${API:-0}"
	[ -n "$AIN_API" ] || AIN_API=0

	ain_abi=$(getprop ro.product.cpu.abi 2>/dev/null)
	[ -n "$ain_abi" ] || ain_abi="${ARCH:-}"
	case "$ain_abi" in
		arm64*|aarch64*) : ;;
		*)
			ain_echo "! 需要 arm64 设备，当前为「$ain_abi」"
			return 1
			;;
	esac

	if [ "$AIN_API" -lt 29 ] 2>/dev/null; then
		ain_echo "! 需要 Android 10 (API 29) 或更高，当前 API $AIN_API"
		return 1
	fi

	ain_echo "- 设备：Android API $AIN_API / $ain_abi"
	return 0
}


# ------------------------------------------------------------
# 子模块安装
# ------------------------------------------------------------
ain_installed_ver() {
	ain_f="/data/adb/modules/$1/module.prop"
	[ -f "$ain_f" ] || ain_f="/data/adb/modules/$1/module.prop.hide"
	if [ -f "$ain_f" ]; then
		sed -n 's/^versionCode=//p' "$ain_f" 2>/dev/null | head -n 1 | tr -d '\r '
	fi
	return 0
}

ain_payload_ver() {
	ain_uz -p "$1" module.prop 2>/dev/null | sed -n 's/^versionCode=//p' | head -n 1 | tr -d '\r '
	return 0
}

ain_install_zip() {
	# 依次尝试当前 root 管理器自带的安装接口
	if [ -x /data/adb/ksud ]; then
		/data/adb/ksud module install "$1" >>"$AIN_LOG" 2>&1 && return 0
	fi
	if command -v ksud >/dev/null 2>&1; then
		ksud module install "$1" >>"$AIN_LOG" 2>&1 && return 0
	fi
	if [ -x /data/adb/magisk/magisk ]; then
		/data/adb/magisk/magisk --install-module "$1" >>"$AIN_LOG" 2>&1 && return 0
	fi
	if command -v magisk >/dev/null 2>&1; then
		magisk --install-module "$1" >>"$AIN_LOG" 2>&1 && return 0
	fi
	if [ -x /data/adb/apd ]; then
		/data/adb/apd module install "$1" >>"$AIN_LOG" 2>&1 && return 0
	fi
	return 1
}

# ------------------------------------------------------------
# 子模块包下载：主包不再内置子模块 zip，安装/重跑时从 GitHub subs 清单拉取
# ------------------------------------------------------------
ain_subs_conf() { # $1 = subs.conf 的键
	_sf="${AIN_PAYLOAD:-/data/adb/modules/hidehub/payload}/config/subs.conf"
	[ -f "$_sf" ] || return 0
	sed -n 's/^[[:space:]]*'"$1"'[[:space:]]*=[[:space:]]*//p' "$_sf" 2>/dev/null | head -1 | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}

ain_subs_setup() {
	AIN_SUBS_CACHE="${AIN_STATE_DIR:-/data/adb/hidehub}/subs"
	mkdir -p "$AIN_SUBS_CACHE" 2>/dev/null
	AIN_SUBS_MANIFEST="$AIN_SUBS_CACHE/manifest.json"
	return 0
}

ain_wget_bin() {
	for _wb in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /system/bin/busybox /system/xbin/busybox; do
		if [ -x "$_wb" ]; then echo "$_wb wget"; return 0; fi
	done
	if command -v wget >/dev/null 2>&1; then echo "wget"; return 0; fi
	return 1
}

ain_http_get() { # $1=url $2=out $3=超时秒
	_hu=$1; _ho=$2; _ht=${3:-60}
	rm -f "$_ho" 2>/dev/null
	if command -v curl >/dev/null 2>&1; then
		if curl -fL --max-time "$_ht" --connect-timeout 10 "$_hu" -o "$_ho" 2>/dev/null && [ -s "$_ho" ]; then return 0; fi
	fi
	_hw=$(ain_wget_bin) || return 1
	if $_hw -q -T "$_ht" -O "$_ho" "$_hu" >/dev/null 2>&1 && [ -s "$_ho" ]; then return 0; fi
	return 1
}

ain_mirror_apply() { # $1=prefix $2=url → 输出加速后的 url（不适用则不输出）
	case "$1" in
		"") printf '%s\n' "$2" ;;
		"https://cdn.jsdelivr.net/gh/")
			case "$2" in
				https://raw.githubusercontent.com/*)
					_am_rest=${2#https://raw.githubusercontent.com/}
					_am_usr=${_am_rest%%/*}; _am_rest=${_am_rest#*/}
					_am_rep=${_am_rest%%/*}; _am_rest=${_am_rest#*/}
					printf 'https://cdn.jsdelivr.net/gh/%s/%s@%s\n' "$_am_usr" "$_am_rep" "$_am_rest"
					;;
			esac
			;;
		*)
			case "$2" in
				*github.com*|*githubusercontent.com*) printf '%s%s\n' "$1" "$2" ;;
			esac
			;;
	esac
}

ain_url_candidates() { # 输出下载候选：选了加速器则加速优先再直连；未选默认直连，mirror=1 时追加默认镜像
	_au_pre=$(ain_subs_conf mirror_prefix 2>/dev/null)
	if [ -n "${_au_pre:-}" ]; then
		ain_mirror_apply "$_au_pre" "$1"
		printf '%s\n' "$1"
		return 0
	fi
	printf '%s\n' "$1"
	if [ "$(ain_subs_conf mirror 2>/dev/null)" = "1" ]; then
		for _pre in "https://ghproxy.net/" "https://gh-proxy.com/" "https://ghfast.top/" "https://cdn.jsdelivr.net/gh/"; do
			ain_mirror_apply "$_pre" "$1"
		done
	fi
}

ain_get_url() { # $1=out $2=超时 $3...=候选 url
	_go=$1; _gt=$2; shift 2
	for _gu in "$@"; do
		[ -n "$_gu" ] || continue
		if ain_http_get "$_gu" "$_go" "$_gt" && [ -s "$_go" ]; then return 0; fi
	done
	return 1
}

ain_fetch_subs_manifest() {
	ain_subs_setup
	_murl=$(ain_subs_conf manifest)
	[ -n "$_murl" ] || return 1
	_ml=$(ain_url_candidates "$_murl")
	_tmp="$AIN_SUBS_MANIFEST.part.$$"
	if ain_get_url "$_tmp" 20 $_ml; then
		if grep -q '"items"' "$_tmp" 2>/dev/null; then
			mv -f "$_tmp" "$AIN_SUBS_MANIFEST" 2>/dev/null
			return 0
		fi
	fi
	rm -f "$_tmp" 2>/dev/null
	return 1
}

ain_zip_ok() {
	[ -s "$1" ] || return 1
	ain_setup_unzip || return 1
	ain_uz -t "$1" >/dev/null 2>&1
}

ain_manifest_field() { # $1=单行 JSON $2=字符串字段
	printf '%s' "$1" | sed -n 's/.*"'"$2"'":"\([^"]*\)".*/\1/p' | head -1
}
ain_manifest_num() { # $1=单行 JSON $2=数字字段
	printf '%s' "$1" | sed -n 's/.*"'"$2"'":\([0-9][0-9]*\).*/\1/p' | head -1
}

ain_dl_sub() { # $1=id $2=目标文件
	_sid=$1; _sdest=$2
	[ -f "$AIN_SUBS_MANIFEST" ] || return 1
	_sline=$(grep -m1 "\"id\":\"$_sid\"" "$AIN_SUBS_MANIFEST" 2>/dev/null)
	[ -n "$_sline" ] || return 1
	_surl=$(ain_manifest_field "$_sline" url)
	_sfile=$(ain_manifest_field "$_sline" file)
	if [ -z "$_surl" ] && [ -n "$_sfile" ]; then
		_sbase=$(ain_subs_conf base)
		[ -n "$_sbase" ] && _surl="${_sbase%/}/$_sfile"
	fi
	[ -n "$_surl" ] || return 1
	_stmp="${_sdest}.part.$$"
	_sc=$(ain_url_candidates "$_surl")
	if ! ain_get_url "$_stmp" 300 $_sc; then rm -f "$_stmp"; return 1; fi
	if ! ain_zip_ok "$_stmp"; then rm -f "$_stmp"; return 1; fi
	_spid=$(ain_uz -p "$_stmp" module.prop 2>/dev/null | sed -n 's/^id=//p' | head -1 | tr -d '\r ')
	if [ "$_spid" != "$_sid" ]; then rm -f "$_stmp"; return 1; fi
	mv -f "$_stmp" "$_sdest"
	return 0
}

ain_json_num() { # $1=json 文件
	sed -n 's/.*"versionCode"[^0-9]*\([0-9][0-9]*\).*/\1/p' "$1" 2>/dev/null | head -1
}
ain_json_str() { # $1=json 文件 $2=字段名
	sed -n 's/.*"'"$2"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$1" 2>/dev/null | head -1
}

ain_refresh_sub_direct() { # $1=id $2=缓存 zip；按模块自带 updateJson 直查最新版，有更新就下载替换
	_rdid=$1; _rdcache=$2
	[ -f "$_rdcache" ] || return 1
	_rdjson=$(ain_uz -p "$_rdcache" module.prop 2>/dev/null | sed -n 's/^updateJson=//p' | head -1 | tr -d '\r ')
	[ -n "$_rdjson" ] || return 1
	_rdcur=$(ain_payload_ver "$_rdcache")
	case "$_rdcur" in ''|*[!0-9]*) _rdcur=0 ;; esac
	_rdjf="${_rdcache}.updjson.$$"
	_rdcands=$(ain_url_candidates "$_rdjson")
	if ! ain_get_url "$_rdjf" 15 $_rdcands; then rm -f "$_rdjf"; return 1; fi
	_rdnew=$(ain_json_num "$_rdjf")
	_rdurl=$(ain_json_str "$_rdjf" zipUrl)
	rm -f "$_rdjf"
	case "$_rdnew" in ''|*[!0-9]*) return 1 ;; esac
	[ "$_rdnew" -gt "$_rdcur" ] 2>/dev/null || return 1
	[ -n "$_rdurl" ] || return 1
	_rdtmp="${_rdcache}.direct.$$"
	_rdsc=$(ain_url_candidates "$_rdurl")
	if ! ain_get_url "$_rdtmp" 300 $_rdsc; then rm -f "$_rdtmp"; return 1; fi
	if ! ain_zip_ok "$_rdtmp"; then rm -f "$_rdtmp"; return 1; fi
	_rdpid=$(ain_uz -p "$_rdtmp" module.prop 2>/dev/null | sed -n 's/^id=//p' | head -1 | tr -d '\r ')
	_rdvc2=$(ain_payload_ver "$_rdtmp")
	case "$_rdvc2" in ''|*[!0-9]*) _rdvc2=0 ;; esac
	if [ "$_rdpid" != "$_rdid" ] || [ "$_rdvc2" -lt "$_rdnew" ] 2>/dev/null; then
		rm -f "$_rdtmp"
		return 1
	fi
	mv -f "$_rdtmp" "$_rdcache"
	return 0
}

ain_get_sub_zip() { # $1=id；结果放 AIN_SUB_ZIP
	_sgid=$1
	AIN_SUB_ZIP=""
	ain_subs_setup
	_scache="$AIN_SUBS_CACHE/$_sgid.zip"
	_smvc=""
	if [ -f "$AIN_SUBS_MANIFEST" ]; then
		_sgl=$(grep -m1 "\"id\":\"$_sgid\"" "$AIN_SUBS_MANIFEST" 2>/dev/null)
		[ -n "$_sgl" ] && _smvc=$(ain_manifest_num "$_sgl" versionCode)
	fi
	_have=0
	if [ -f "$_scache" ] && ain_zip_ok "$_scache"; then _have=1; fi
	if [ -n "$_smvc" ]; then
		if [ "$_have" = "1" ]; then
			_scvc=$(ain_payload_ver "$_scache")
			case "$_scvc" in ''|*[!0-9]*) _scvc=0 ;; esac
			if [ "$_smvc" -le "$_scvc" ] 2>/dev/null; then
				AIN_SUB_ZIP="$_scache"
				return 0
			fi
		fi
		if ain_dl_sub "$_sgid" "$_scache"; then
			ain_refresh_sub_direct "$_sgid" "$_scache" >/dev/null 2>&1 || true
			AIN_SUB_ZIP="$_scache"
			return 0
		fi
	fi
	if [ "$_have" = "1" ]; then
		# 直查模块自带更新源：即使仓库定时任务还没同步，也能拿到最新版
		ain_refresh_sub_direct "$_sgid" "$_scache" >/dev/null 2>&1 || true
		AIN_SUB_ZIP="$_scache"
		return 0
	fi
	# 兼容旧包：若有内置 payload/modules 包则使用
	_sbundle="${AIN_PAYLOAD}/modules/${_sgid}.zip"
	if [ -f "$_sbundle" ] && ain_zip_ok "$_sbundle"; then
		AIN_SUB_ZIP="$_sbundle"
		return 0
	fi
	return 1
}

# ------------------------------------------------------------
# 子模块安装：每次都用包内版本强制覆盖，不再按版本号跳过
# ------------------------------------------------------------
ain_install_subs() {
	AIN_FAILED=""
	ain_setup_unzip >/dev/null 2>&1
	if ain_fetch_subs_manifest; then
		ain_echo "  ✓ 已获取子模块更新清单"
	else
		ain_echo "  - 子模块清单获取失败，使用本地缓存或包内版本"
	fi
	ain_echo "- 安装子模块（$(printf "%s" "$AIN_SUBS" | wc -w | tr -d " ") 个）"
	for ain_id in $AIN_SUBS; do
		ain_name=$(ain_label "$ain_id")

		if [ "$ain_id" = "fuckgetpriority" ] && [ "$AIN_API" -lt 33 ] 2>/dev/null; then
			ain_echo "  - $ain_name：需要 Android 13+，本机跳过"
			continue
		fi

		if ! ain_get_sub_zip "$ain_id"; then
			ain_echo "  ! $ain_name：获取安装包失败（网络或清单异常）"
			AIN_FAILED="$AIN_FAILED $ain_id"
			continue
		fi
		ain_zip="$AIN_SUB_ZIP"

		ain_cur=$(ain_installed_ver "$ain_id")
		ain_new=$(ain_payload_ver "$ain_zip")
		[ -n "$ain_cur" ] || ain_cur="未装"
		[ -n "$ain_new" ] || ain_new="?"

		# 已装版本 >= 目标版本：跳过，保留现有模块与配置（也避免元模块出现待重启的 update 标记）
		case "$ain_cur" in
			''|*[!0-9]*) : ;;
			*)
				case "$ain_new" in
					''|*[!0-9]*) : ;;
					*) if [ "$ain_cur" -ge "$ain_new" ] 2>/dev/null && [ -d "/data/adb/modules/$ain_id" ]; then
							 ain_echo "  - $ain_name：已是最新（vc $ain_cur），跳过"
							 continue
					   fi ;;
				esac ;;
		esac

		rm -f "/data/adb/modules/$ain_id/remove" 2>/dev/null
		ain_echo "  → $ain_name 安装中（本机 $ain_cur → $ain_new）…"
		if ain_install_zip "$ain_zip"; then
			ain_echo "  ✓ $ain_name 已安装"
			if [ "$ain_id" = "nomount" ]; then
				# 元模块：NoMount 必须保持显示，并指向 /data/adb/metamodule
				if [ -f "/data/adb/modules/nomount/module.prop.hide" ] && [ ! -f "/data/adb/modules/nomount/module.prop" ]; then
					mv -f "/data/adb/modules/nomount/module.prop.hide" "/data/adb/modules/nomount/module.prop" 2>/dev/null
				fi
				if [ -d /data/adb/modules/nomount ]; then
					ln -sfn /data/adb/modules/nomount /data/adb/metamodule 2>/dev/null
					ain_echo "  ✓ 已启用为元模块（/data/adb/metamodule）"
				fi
			fi
		else
			ain_echo "  ✗ $ain_name 安装失败"
			AIN_FAILED="$AIN_FAILED $ain_id"
		fi
	done
	return 0
}

# ------------------------------------------------------------
# 包名：Kill UID Seccomp
# ------------------------------------------------------------
ain_apply_killuid() {
	ain_src="$AIN_PAYLOAD/config/killuid_config"
	[ -f "$ain_src" ] || { ain_echo "  ! 缺少 killuid_config"; return 1; }
	[ -d "$AIN_KID_MOD" ] || { ain_echo "  ! Kill UID Seccomp 未安装，跳过"; return 1; }

	mkdir -p "$AIN_KID_STORE" 2>/dev/null
	if [ -f "$AIN_KID_STORE/config" ] && ! cmp -s "$ain_src" "$AIN_KID_STORE/config"; then
		cp -f "$AIN_KID_STORE/config" "$AIN_KID_STORE/config.bak.$AIN_TS" 2>/dev/null
		ain_log "  旧 killuid config -> config.bak.$AIN_TS"
	fi

	cp -f "$ain_src" "$AIN_KID_STORE/config" || return 1
	ain_perm "$AIN_KID_STORE/config" 0:0 0600 adb_data_file

	# 让模块自己校验并把配置渲染到模块目录
	sh "$AIN_KID_MOD/control.sh" status >/dev/null 2>&1 ||
		sh "$AIN_KID_MOD/control.sh" init >/dev/null 2>&1

	AIN_KILLUID_N=$(tail -n +2 "$ain_src" 2>/dev/null | grep -c '[^[:space:]]')
	[ -n "$AIN_KILLUID_N" ] || AIN_KILLUID_N=0
	return 0
}

# ------------------------------------------------------------
# HMA-OSS 隐藏配置
# ------------------------------------------------------------
ain_apply_hma() {
	ain_src="$AIN_PAYLOAD/config/hma_config.json"
	[ -f "$ain_src" ] || { ain_echo "  ! 缺少 hma_config.json"; return 1; }

	ain_dir=""
	for ain_d in /data/misc/hide_my_applist_*; do
		[ -d "$ain_d" ] || continue
		ain_dir="$ain_d"
	done

	if [ -z "$ain_dir" ]; then
		ain_hex=$(od -An -N16 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
		[ -n "$ain_hex" ] || ain_hex="0123456789abcdef0123456789abcdef"
		ain_dir="/data/misc/hide_my_applist_$(printf '%s' "$ain_hex" | head -c 16)"
		mkdir -p "$ain_dir" 2>/dev/null || { ain_echo "  ✗ 无法创建 HMA 配置目录"; return 1; }
		ain_log "  新建 HMA 配置目录 $ain_dir"
	fi

	# 用包内配置指纹判断：指纹没变就保留 App 里的手改；换包（新 json）才备份并重新导入
	ain_stamp="$AIN_STATE_DIR/hma_config.sha256"
	ain_want=$(sha256sum "$ain_src" 2>/dev/null | cut -d' ' -f1)
	[ -n "$ain_want" ] || ain_want=$(md5sum "$ain_src" 2>/dev/null | cut -d' ' -f1)
	if [ -f "$ain_dir/config.json" ] && [ -n "$ain_want" ] && [ -f "$ain_stamp" ]; then
		ain_have=$(head -n 1 "$ain_stamp" 2>/dev/null | tr -d '[:space:]')
		if [ "$ain_have" = "$ain_want" ]; then
			AIN_HMA_DIR="$ain_dir"
			AIN_HMA_N=$(grep -o '"[A-Za-z0-9_.]*":{' "$ain_dir/config.json" 2>/dev/null | wc -l)
			AIN_HMA_N=$((AIN_HMA_N - 3))
			[ "$AIN_HMA_N" -lt 0 ] && AIN_HMA_N=0
			ain_echo "  - HMA 配置已是本包版本，保留现有勾选（$AIN_HMA_N 条）"
			return 0
		fi
	fi

	if [ -f "$ain_dir/config.json" ] && ! cmp -s "$ain_src" "$ain_dir/config.json"; then
		cp -f "$ain_dir/config.json" "$ain_dir/config.json.bak.$AIN_TS" 2>/dev/null
		ain_log "  旧 HMA 配置 -> config.json.bak.$AIN_TS"
		ain_echo "  - 已备份旧 HMA 配置 -> config.json.bak.$AIN_TS"
	fi

	if ! cmp -s "$ain_src" "$ain_dir/config.json"; then
		cp -f "$ain_src" "$ain_dir/config.json" || return 1
	fi

	chown 1000:1000 "$ain_dir" 2>/dev/null
	chmod 0700 "$ain_dir" 2>/dev/null
	for _hf in "$ain_dir/config.json" "$ain_dir/status.json" "$ain_dir/filter_count.json" "$ain_dir/preset_cache_v2.json"; do
		[ -f "$_hf" ] || continue
		chown 1000:1000 "$_hf" 2>/dev/null
		chmod 0600 "$_hf" 2>/dev/null
		chcon u:object_r:system_data_file:s0 "$_hf" 2>/dev/null
	done
	[ -n "$ain_want" ] && printf '%s\n' "$ain_want" >"$ain_stamp" 2>/dev/null

	AIN_HMA_DIR="$ain_dir"
	AIN_HMA_N=$(grep -o '"[A-Za-z0-9_.]*":{' "$ain_src" 2>/dev/null | wc -l)
	AIN_HMA_N=$((AIN_HMA_N - 3))
	[ "$AIN_HMA_N" -lt 0 ] && AIN_HMA_N=0
	return 0
}

# ------------------------------------------------------------
# Zygisk Next 设置
#   默认值来自 payload/config/zynext.conf，改完点「操作/执行」即可重跑
#   denylist : just_umount=仅还原挂载(默认) / enforced=强制 / disabled=关闭
#   memory   : anonymous=匿名内存(默认) / default=不隐藏
#   linker   : match=跟随 memory(默认) / builtin=ZN 链接器 / system=系统链接器
#   配置文件：/data/adb/zygisksu/memory_type、/data/adb/zygisksu/linker
# ------------------------------------------------------------
ain_apply_zynext() {
	ain_cfg="$AIN_PAYLOAD/config/zynext.conf"
	ain_zn_dir=/data/adb/zygisksu
	ain_zn_bin=/data/adb/modules/zygisksu/bin/zygiskd

	ain_get() {
		[ -f "$ain_cfg" ] || { echo "$2"; return 0; }
		ain_v=$(sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$ain_cfg" 2>/dev/null | head -n 1 | tr -d '\r ')
		[ -n "$ain_v" ] && echo "$ain_v" || echo "$2"
	}

	ain_deny=$(ain_get denylist just_umount)
	ain_mem=$(ain_get memory anonymous)
	ain_link=$(ain_get linker match)

	case "$ain_deny" in
		disabled) ain_deny_cli=disabled ;;
		enforced|enabled) ain_deny_cli=enabled ;;
		just_umount) ain_deny_cli=just_umount ;;
		*) ain_deny_cli=just_umount ;;
	esac
	case "$ain_mem" in
		anonymous) ain_mem_bool=1; ain_mem_cli=anonymous ;;
		default) ain_mem_bool=0; ain_mem_cli=default ;;
		*) ain_mem_bool=1; ain_mem_cli=anonymous ;;
	esac
	case "$ain_link" in
		builtin) ain_link_bool=1; ain_link_cli=builtin ;;
		system) ain_link_bool=0; ain_link_cli=system ;;
		*) # match 或非法值：跟随内存设置
			if [ "$ain_mem_bool" = "1" ]; then
				ain_link_bool=1; ain_link_cli=builtin
			else
				ain_link_bool=0; ain_link_cli=system
			fi
			;;
	esac

	mkdir -p "$ain_zn_dir" 2>/dev/null || { ain_log "  ! 无法创建 $ain_zn_dir"; return 1; }
	printf '%s\n' "$ain_mem_bool" > "$ain_zn_dir/memory_type" 2>/dev/null || return 1
	printf '%s\n' "$ain_link_bool" > "$ain_zn_dir/linker" 2>/dev/null || return 1
	chmod 0644 "$ain_zn_dir/memory_type" "$ain_zn_dir/linker" 2>/dev/null

	# 守护进程正在运行时，用官方 CLI 立即生效（重启后也会读取上面的配置文件）
	if [ -x "$ain_zn_bin" ] && { pidof zn-daemon >/dev/null 2>&1 || pidof zygiskd64 >/dev/null 2>&1; }; then
		timeout 5 "$ain_zn_bin" enforce-denylist "$ain_deny_cli" >/dev/null 2>&1
		timeout 5 "$ain_zn_bin" memory-type "$ain_mem_cli" >/dev/null 2>&1
		timeout 5 "$ain_zn_bin" linker "$ain_link_cli" >/dev/null 2>&1
		ain_log "  Zygisk Next 已应用: denylist=$ain_deny_cli memory=$ain_mem_cli linker=$ain_link_cli"
	else
		ain_log "  Zygisk Next 未运行，已写入配置待重启/开机应用: denylist=$ain_deny_cli memory=$ain_mem_cli linker=$ain_link_cli"
	fi

	AIN_ZN_DENY=$ain_deny_cli
	AIN_ZN_MEM=$ain_mem_cli
	AIN_ZN_LINK=$ain_link_cli
	return 0
}

# ------------------------------------------------------------
# 防扫盘（FuseHide）：保证目标应用在 App 里处于「已启用隐藏」
#   只合并缺失的勾选，绝不覆盖用户其它设置
#   目标包名来自 payload/config/fusehide_apps.conf
# ------------------------------------------------------------
ain_apply_fusehide_app() {
	ain_src="$AIN_PAYLOAD/config/fusehide_hide_config.xml"
	ain_apps_conf="$AIN_PAYLOAD/config/fusehide_apps.conf"
	ain_pname=io.github.xiaotong6666.fusehide

	ain_targets="com.eltavine.duckdetector com.chunqiunativecheck com.maple.detect luna.safe.luna"
	if [ -f "$ain_apps_conf" ]; then
		ain_t=$(grep -v '^[[:space:]]*#' "$ain_apps_conf" 2>/dev/null | grep -v '^[[:space:]]*$' | tr -d '\r ')
		[ -n "$ain_t" ] && ain_targets=$(printf '%s' "$ain_t" | tr '\n' ' ')
	fi

	ain_dir=${AIN_FH_APP_DIR:-}
	if [ -z "$ain_dir" ]; then
		for ain_d in "/data/user/0/$ain_pname" "/data/data/$ain_pname"; do
			if [ -d "$ain_d" ]; then ain_dir=$ain_d; break; fi
		done
	fi
	if [ -z "$ain_dir" ] || [ ! -d "$ain_dir" ]; then
		return 1
	fi

	ain_prefs="$ain_dir/shared_prefs/hide_config.xml"
	ain_fh_changed=0
	mkdir -p "$ain_dir/shared_prefs" 2>/dev/null

	if [ ! -f "$ain_prefs" ]; then
		if [ -f "$ain_src" ]; then
			cp -f "$ain_src" "$ain_prefs" || return 1
			ain_fh_changed=1
			ain_log "  写入初始 hide_config.xml（含 4 个已勾选应用）"
		else
			return 1
		fi
	else
		ain_cur=$(sed -n 's|.*<string name="hidden_packages">\([^<]*\)</string>.*|\1|p' "$ain_prefs" 2>/dev/null | head -n 1)
		ain_add=""
		for ain_p in $ain_targets; do
			case "&#10;$ain_cur&#10;" in
				*"&#10;$ain_p&#10;"*) : ;;
				*) ain_add="$ain_add$ain_p&#10;" ;;
			esac
		done
		if [ -n "$ain_add" ]; then
			cp -f "$ain_prefs" "$ain_prefs.bak.$AIN_TS" 2>/dev/null
			ain_fh_changed=1
			ain_new="$ain_add$ain_cur"
			awk -v val="$ain_new" '
				/<string name="hidden_packages">/ {
					print "    <string name=\"hidden_packages\">" val "</string>"
					done = 1
					next
				}
				/<\/map>/ && !done {
					print "    <string name=\"hidden_packages\">" val "</string>"
					done = 1
				}
				{ print }
			' "$ain_prefs" >"$ain_prefs.tmp" && mv -f "$ain_prefs.tmp" "$ain_prefs"
			[ -f "$ain_prefs.bak.$AIN_TS" ] || rm -f "$ain_prefs.tmp"
			ain_log "  补勾选: $ain_add"
		fi
	fi

	ain_uid=$(stat -c %u "$ain_dir" 2>/dev/null)
	ain_gid=$(stat -c %g "$ain_dir" 2>/dev/null)
	if [ -n "$ain_uid" ]; then chown "$ain_uid:$ain_gid" "$ain_prefs" 2>/dev/null; fi
	chmod 0660 "$ain_prefs" 2>/dev/null
	chcon u:object_r:app_data_file:s0 "$ain_prefs" 2>/dev/null

	# 让 App 重启后重新读取配置
	if [ "$ain_fh_changed" = "1" ] && [ -z "${AIN_FH_APP_DIR:-}" ]; then
		am force-stop "$ain_pname" >/dev/null 2>&1
	fi

	AIN_FH_N=$(sed -n 's|.*<string name="hidden_packages">\([^<]*\)</string>.*|\1|p' "$ain_prefs" 2>/dev/null | head -n 1 | sed 's/&#10;/\n/g' | grep -c '[^[:space:]]')
	[ -n "$AIN_FH_N" ] || AIN_FH_N=0
	return 0
}

# ------------------------------------------------------------
# SUSFS 管理器（LKM SUSFS管理器）：运行策略开关 + 隐藏路径
#   走模块自己的 ctl.sh（set_config / set_file / apply），不硬改文件：
#   模块的文件校验、统计 token、autoload 标记都由它自己处理
# ------------------------------------------------------------
ain_conf_set() { # $1 = 文件  $2 = 键  $3 = 值（有就改，没有就追加，其余键和注释不动）
	awk -v k="$2" -v v="$3" '
		$0 ~ "^[[:space:]]*" k "[[:space:]]*=" { if (!done) { print k "=" v; done = 1 } ; next }
		{ print }
		END { if (!done) print k "=" v }
	' "$1" > "$1.new" 2>/dev/null && mv -f "$1.new" "$1"
}

ain_conf_get() { # $1 = 文件  $2 = 键
	sed -n "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*//p" "$1" 2>/dev/null | head -n 1 | tr -d '\r '
}

ain_susfs_ctl() { # 调模块自己的 ctl.sh（没有就返回失败）
	[ -f "$AIN_SUSFS_MOD/ctl.sh" ] || return 1
	timeout 30 sh "$AIN_SUSFS_MOD/ctl.sh" "$@" 2>/dev/null
}

ain_apply_susfs() {
	AIN_SUSFS_MOD=/data/adb/modules/susfs_allinone
	ain_conf="$AIN_PAYLOAD/config/susfs.conf"
	ain_paths="$AIN_PAYLOAD/config/sus_path.txt"
	[ -d "$AIN_SUSFS_MOD" ] || { ain_echo "  - 跳过（SUSFS 管理器未安装）"; return 1; }
	[ -f "$ain_conf" ] || { ain_echo "  ! 缺少 susfs.conf"; return 1; }
	mkdir -p "$AIN_SUSFS_MOD/config" 2>/dev/null
	ain_ini="$AIN_SUSFS_MOD/config/config.ini"
	if [ ! -f "$ain_ini" ] && [ -f "$AIN_SUSFS_MOD/config/config.ini.default" ]; then
		cp -f "$AIN_SUSFS_MOD/config/config.ini.default" "$ain_ini" 2>/dev/null
	fi
	[ -f "$ain_ini" ] || : > "$ain_ini"

	# 1) 开关：以模块当前配置为底，只把包里那几项改掉
	AIN_SUSFS_N=0
	AIN_SUSFS_CHG=0
	ain_work="$AIN_SUSFS_MOD/config/.susfs_tmp.$$"
	cat "$ain_ini" > "$ain_work" 2>/dev/null
	while IFS='=' read -r ain_k ain_v; do
		case "$ain_k" in ''|'#'*) continue ;; esac
		ain_k=$(printf '%s' "$ain_k" | tr -d '[:space:]')
		ain_v=$(printf '%s' "$ain_v" | tr -d '[:space:]')
		[ -n "$ain_k" ] || continue
		[ "$(ain_conf_get "$ain_work" "$ain_k")" = "$ain_v" ] || AIN_SUSFS_CHG=$((AIN_SUSFS_CHG + 1))
		ain_conf_set "$ain_work" "$ain_k" "$ain_v"
		AIN_SUSFS_N=$((AIN_SUSFS_N + 1))
	done < "$ain_conf"
	if ! cmp -s "$ain_work" "$ain_ini"; then
		ain_b64=$(base64 < "$ain_work" 2>/dev/null | tr -d '\n')
		ain_ok=0
		if [ -n "$ain_b64" ]; then
			case "$(ain_susfs_ctl set_config "$ain_b64")" in *saved*) ain_ok=1 ;; esac
		fi
		if [ "$ain_ok" != "1" ]; then
			# ctl.sh 不可用或版本较老：直接落盘（config.ini 不在模块的文件校验清单里）
			chmod 0600 "$ain_work" 2>/dev/null
			cp -f "$ain_work" "$ain_ini" 2>/dev/null
			[ "$(ain_conf_get "$ain_ini" auto_load)" = "1" ] && rm -f "$AIN_SUSFS_MOD/disable_autoload" 2>/dev/null
		fi
		ain_log "  susfs 开关已写入 ${AIN_SUSFS_N} 项（改动 ${AIN_SUSFS_CHG} 项）"
	fi
	rm -f "$ain_work" 2>/dev/null
	# anonymous_stats 会被 set_config 保留原值，需要单独通过 set_stats 切换
	ain_stats=$(ain_conf_get "$ain_conf" anonymous_stats 2>/dev/null)
	if [ -n "$ain_stats" ]; then
		case "$(ain_susfs_ctl set_stats "$ain_stats" 2>/dev/null)" in
			*saved*) ain_log "  susfs 匿名统计=$ain_stats" ;;
		esac
	fi

	# 2) 隐藏规则文件：模块现有列表 + 包里补的（已有的不重复写）
	#    sus_path     隐藏路径
	#    sus_map      隐藏进程 maps 里的注入 so 路径
	#    hide_modules 隐藏 /proc/modules 里的模块名
	AIN_SUSFS_P=0
	for ain_rf in sus_path sus_map hide_modules; do
		[ -f "$AIN_PAYLOAD/config/$ain_rf.txt" ] || continue
		[ -f "$AIN_SUSFS_MOD/config/$ain_rf.txt" ] || { : > "$AIN_SUSFS_MOD/config/$ain_rf.txt" 2>/dev/null; }
		[ -f "$AIN_SUSFS_MOD/config/$ain_rf.txt" ] || continue
		ain_cur="$AIN_SUSFS_MOD/config/.$ain_rf.cur.$$"
		ain_new="$AIN_SUSFS_MOD/config/.$ain_rf.new.$$"
		ain_susfs_ctl get_file "$ain_rf" > "$ain_cur" 2>/dev/null
		[ -s "$ain_cur" ] || cat "$AIN_SUSFS_MOD/config/$ain_rf.txt" > "$ain_cur" 2>/dev/null
		cp -f "$ain_cur" "$ain_new" 2>/dev/null || : > "$ain_new"
		wr=$AIN_PAYLOAD/config/$ain_rf.txt
		fail=0
		for ain_p in $(awk '!/^[[:space:]]*#/ && NF {gsub("\r",""); print $0}' "$wr" 2>/dev/null); do
			if ! grep -qxF "$ain_p" "$ain_new" 2>/dev/null; then
				printf '%s\n' "$ain_p" >> "$ain_new"
				fail=$((fail+1))
			fi
		done
		if [ "$fail" -gt 0 ]; then
			AIN_SUSFS_P=$((AIN_SUSFS_P + fail))
			ain_b64=$(base64 < "$ain_new" 2>/dev/null | tr -d '\n')
			ain_ok=0
			if [ -n "$ain_b64" ] && ain_susfs_ctl set_file "$ain_rf" "$ain_b64" >/dev/null 2>&1; then
				# 回读确认模块自己的 ctl.sh 已接受新内容
				[ -n "$(ain_susfs_ctl get_file "$ain_rf" 2>/dev/null)" ] && ain_ok=1
			fi
			if [ "$ain_ok" != "1" ]; then
				# ctl.sh 不可用或版本较老：直接落盘兜底
				chmod 0600 "$ain_new" 2>/dev/null
				cp -f "$ain_new" "$AIN_SUSFS_MOD/config/$ain_rf.txt" 2>/dev/null
			fi
			ain_log "  susfs $ain_rf +$fail 条"
		fi
		rm -f "$ain_cur" "$ain_new" 2>/dev/null
	done
	if [ "$AIN_SUSFS_P" -gt 0 ]; then
		ain_log "  susfs 隐藏规则共 +$AIN_SUSFS_P 条"
	fi

	# 3) 应用一次（LKM 没加载时模块会在开机时按 auto_load 自己再应用）
	AIN_SUSFS_RC="-"
	if [ -f "$AIN_SUSFS_MOD/ctl.sh" ]; then
		ain_alog=$AIN_LOG
		{ : >>"$ain_alog"; } 2>/dev/null || ain_alog=/dev/null
		timeout 25 sh "$AIN_SUSFS_MOD/ctl.sh" apply >>"$ain_alog" 2>&1
		AIN_SUSFS_RC=$?
	fi
	return 0
}

# ------------------------------------------------------------
# 管理器的内核特性（KernelSU / KSUN / ReSukiSU 才有的功能）
#   卸载模块（内核级）= kernel_umount → 关闭 0
#   隐藏 SELinux      = selinux_hide → 开启 1
#   改完用 ksud feature save 持久化到 /data/adb/ksu/.feature_config
# ------------------------------------------------------------
ain_pkg_uid() {
	ain_u=$(cmd package list packages -U 2>/dev/null | grep " $1\$" | head -n 1 | sed -n 's/.*uid:\([0-9]*\)/\1/p')
	[ -n "$ain_u" ] && echo "$ain_u"
	return 0
}

ain_pkg_recent() {
	ain_m=0
	for ain_s in files shared_prefs databases; do
		ain_t=$(stat -c %Y "/data/user/0/$1/$ain_s" 2>/dev/null)
		if [ -n "$ain_t" ] && [ "$ain_t" -gt "$ain_m" ] 2>/dev/null; then
			ain_m=$ain_t
		fi
	done
	echo "$ain_m"
}

# ------------------------------------------------------------
# root 管理器识别：KernelSU / FinaSU 互不干扰，认到谁就按谁来
#   1) manager.conf 里 manager=ksu|finasu 可强制
#   2) 内核登记的动态管理器（/data/adb/ksu/.dynamic_manager 的 uid）
#   3) 两个都装时按各自数据目录最近活动时间判断
# ------------------------------------------------------------
ain_detect_manager() {
	AIN_MGR=""
	AIN_MGR_NAME=""
	AIN_MGR_PKG=""

	ain_pref=auto
	if [ -f "$AIN_PAYLOAD/config/manager.conf" ]; then
		ain_v=$(sed -n 's/^[[:space:]]*manager[[:space:]]*=[[:space:]]*//p' "$AIN_PAYLOAD/config/manager.conf" 2>/dev/null | head -n 1 | tr -d '[:space:]')
		[ -n "$ain_v" ] && ain_pref=$ain_v
	fi

	ain_ksu_ok=0
	ain_fina_ok=0
	pm path me.weishu.kernelsu >/dev/null 2>&1 && ain_ksu_ok=1
	pm path me.yuki.fina >/dev/null 2>&1 && ain_fina_ok=1

	case "$ain_pref" in
		ksu)    [ "$ain_ksu_ok" = "1" ] && AIN_MGR=ksu ;;
		finasu) [ "$ain_fina_ok" = "1" ] && AIN_MGR=finasu ;;
	esac

	# 内核登记的动态管理器 uid
	if [ -z "$AIN_MGR" ] && [ -f /data/adb/ksu/.dynamic_manager ]; then
		ain_duids=$(grep -o '[0-9][0-9]*' /data/adb/ksu/.dynamic_manager 2>/dev/null | tr '\n' ' ')
		if [ -n "$ain_duids" ]; then
			ain_ku=$(ain_pkg_uid me.weishu.kernelsu)
			ain_fu=$(ain_pkg_uid me.yuki.fina)
			for ain_u in $ain_duids; do
				[ "$ain_u" = "$ain_ku" ] && [ -n "$ain_ku" ] && AIN_MGR=ksu
				[ "$ain_u" = "$ain_fu" ] && [ -n "$ain_fu" ] && AIN_MGR=finasu
			done
		fi
	fi

	# 兜底
	if [ -z "$AIN_MGR" ]; then
		if [ "$ain_ksu_ok" = "1" ] && [ "$ain_fina_ok" = "1" ]; then
			ain_t1=$(ain_pkg_recent me.weishu.kernelsu)
			ain_t2=$(ain_pkg_recent me.yuki.fina)
			[ -n "$ain_t1" ] || ain_t1=0
			[ -n "$ain_t2" ] || ain_t2=0
			if [ "$ain_t2" -gt "$ain_t1" ] 2>/dev/null; then
				AIN_MGR=finasu
			else
				AIN_MGR=ksu
			fi
		elif [ "$ain_fina_ok" = "1" ]; then
			AIN_MGR=finasu
		elif [ "$ain_ksu_ok" = "1" ]; then
			AIN_MGR=ksu
		fi
	fi

	case "$AIN_MGR" in
		ksu)    AIN_MGR_NAME="KernelSU"; AIN_MGR_PKG=me.weishu.kernelsu ;;
		finasu) AIN_MGR_NAME="FinaSU";   AIN_MGR_PKG=me.yuki.fina ;;
		*)      AIN_MGR_NAME="未检测到"; AIN_MGR_PKG="" ;;
	esac
	ain_log "  管理器: $AIN_MGR_NAME $AIN_MGR_PKG (pref=$ain_pref ksu=$ain_ksu_ok fina=$ain_fina_ok)"
	return 0
}

ain_apply_ksu_features() {
	ain_ks=""
	for ain_c in /data/adb/ksud /data/adb/ksu/bin/ksud /data/adb/ksu/bin/ksu; do
		if [ -x "$ain_c" ]; then ain_ks="$ain_c"; break; fi
	done
	if [ -z "$ain_ks" ]; then
		ain_ks=$(command -v ksud 2>/dev/null)
	fi
	[ -n "$ain_ks" ] || return 1

	ain_detect_manager

	AIN_KSU_LIST=""
	AIN_KSU_SKIP=""
	AIN_KSU_N=0
	AIN_KSU_SRC=""

	ain_tmp="$AIN_STATE_DIR/.ksu_features.tmp"
	rm -f "$ain_tmp" 2>/dev/null

	ain_conf="$AIN_PAYLOAD/config/ksu_features.$AIN_MGR.conf"
	[ -f "$ain_conf" ] || ain_conf="$AIN_PAYLOAD/config/ksu_features.conf"

	# ① 认到哪个管理器就用哪个预设（FinaSU 全套 / KernelSU 只改 umount+SELinux）
	AIN_KSU_SRC="预设 $AIN_MGR_NAME"
	if [ -f "$ain_conf" ]; then
		grep -v '^[[:space:]]*#' "$ain_conf" 2>/dev/null | grep -v '^[[:space:]]*$' >>"$ain_tmp"
	fi

	touch "$ain_tmp"

	while IFS='=' read -r ain_k ain_v; do
		ain_k=$(printf '%s' "$ain_k" | tr -d '[:space:]')
		ain_v=$(printf '%s' "$ain_v" | tr -d '[:space:]')
		[ -n "$ain_k" ] || continue
		[ -n "$ain_v" ] || continue



		ain_g=$("$ain_ks" feature get "$ain_k" 2>&1)
		case "$ain_g" in
			*"Unknown feature"*|*"not supported"*|*"unsupported"*)
				AIN_KSU_SKIP="$AIN_KSU_SKIP $ain_k"
				continue
				;;
		esac

		"$ain_ks" feature set "$ain_k" "$ain_v" >/dev/null 2>&1
		ain_now=$("$ain_ks" feature get "$ain_k" 2>/dev/null | sed -n 's/^Value: //p' | head -n 1 | tr -d '\r ')
		[ -n "$ain_now" ] || ain_now="?"
		AIN_KSU_LIST="$AIN_KSU_LIST $ain_k=$ain_now"
		AIN_KSU_N=$((AIN_KSU_N + 1))
	done <"$ain_tmp"
	rm -f "$ain_tmp" 2>/dev/null

	"$ain_ks" feature save >/dev/null 2>&1 && ain_log "  已持久化到 .feature_config"
	AIN_KSU_LIST=$(printf '%s' "$AIN_KSU_LIST" | sed 's/^ //')
	AIN_KSU_SKIP=$(printf '%s' "$AIN_KSU_SKIP" | sed 's/^ //')
	ain_log "  特性来源: $AIN_KSU_SRC"
	ain_log "  写入: $AIN_KSU_LIST"
	[ -n "$AIN_KSU_SKIP" ] && ain_log "  跳过(不支持): $AIN_KSU_SKIP"
	return 0
}

ain_clear_chunqiu_profile() {
	ain_apf=/data/adb/ksu/.allowlist
	AIN_CHUNQIU_NOTE="未设置"
	[ -f "$ain_apf" ] || return 0
	_apmagic=$(head -c 8 "$ain_apf" 2>/dev/null | od -An -tx1 | tr -d ' \n')
	case "$_apmagic" in 55534b7f04000000) ;; *) ain_log "  allowlist 格式不匹配，跳过清理"; return 0 ;; esac
	_apsz=$(stat -c %s "$ain_apf" 2>/dev/null)
	case "$_apsz" in ''|*[!0-9]*) return 0 ;; esac
	[ $(( (_apsz - 8) % 784 )) -eq 0 ] || return 0
	_apn=$(( (_apsz - 8) / 784 ))
	_api=0
	_apfound=0
	while [ "$_api" -lt "$_apn" ]; do
		_apnm=$(dd if="$ain_apf" bs=1 skip=$((8 + _api * 784 + 4)) count=256 2>/dev/null | tr -d '\000')
		if [ "$_apnm" = "com.chunqiunativecheck" ]; then
			_apoff=$((8 + _api * 784))
			dd if=/dev/zero of="$ain_apf" bs=1 seek="$_apoff" count=784 conv=notrunc 2>/dev/null
			_apfound=1
			break
		fi
		_api=$((_api + 1))
	done
	if [ "$_apfound" = "1" ]; then
		chown 0:0 "$ain_apf" 2>/dev/null
		chmod 0644 "$ain_apf" 2>/dev/null
		AIN_CHUNQIU_NOTE="已移除（重启后生效）"
		ain_log "  已移除管理器春秋自定义 App Profile（重启后生效）"
	fi
	return 0
}

# ------------------------------------------------------------
# 写配置总流程
# ------------------------------------------------------------
ain_apply_config() {
	ain_echo "- 清理管理器春秋自定义 App Profile"
	if ain_clear_chunqiu_profile; then
		ain_echo "  ✓ 春秋 App Profile：${AIN_CHUNQIU_NOTE:-未设置}"
	else
		ain_echo "  ! 春秋 App Profile 清理失败"
	fi

	ain_echo "- 写入 Kill UID Seccomp 包名"
	if ain_apply_killuid; then
		ain_echo "  ✓ 已写入 ${AIN_KILLUID_N:-0} 个目标包名"
	else
		ain_echo "  ✗ Kill UID 包名写入失败"
	fi

	ain_echo "- 写入 HMA-OSS 隐藏配置"
	if ain_apply_hma; then
		ain_echo "  ✓ 已写入约 ${AIN_HMA_N:-0} 条隐藏规则"
		ain_echo "    目录：$AIN_HMA_DIR"
	else
		ain_echo "  ✗ HMA 配置写入失败"
	fi

	ain_echo "- 写入 Zygisk Next 设置"
	if ain_apply_zynext; then
		ain_echo "  ✓ 排除列表=${AIN_ZN_DENY:-?} / 内存=${AIN_ZN_MEM:-?} / 链接器=${AIN_ZN_LINK:-?}"
	else
		ain_echo "  ✗ Zygisk Next 设置写入失败"
		AIN_FAILED="$AIN_FAILED zynext"
	fi

	ain_echo "- 勾选防扫盘（FuseHide）要隐藏的应用"
	if ain_apply_fusehide_app; then
		ain_echo "  ✓ 已勾选 ${AIN_FH_N:-0} 个应用（含春秋/鸭子/Maple/Luna）"
		ain_echo "    App 里「配置」页刷新后可见，重启后对 MediaProvider 生效"
	else
		ain_echo "  - 跳过（FuseHide App 未安装或未打开过）"
	fi

	ain_echo "- 写入基础内核特性（其余由附加脚本处理）"
	if ain_apply_ksu_features; then
		ain_echo "  ✓ 管理器：$AIN_MGR_NAME（$AIN_KSU_SRC）"
		if [ "${AIN_KSU_N:-0}" -gt 0 ] 2>/dev/null; then
			ain_echo "  ✓ 已按 $AIN_MGR_NAME 预设处理 $AIN_KSU_N 项：$AIN_KSU_LIST"
		else
			ain_echo "  · 内核特性未改动（保持 $AIN_MGR_NAME 管理器里的设置）"
		fi
		if [ -n "$AIN_KSU_SKIP" ]; then
			ain_echo "  - 本机内核不支持、已跳过：$AIN_KSU_SKIP"
		fi
	else
		ain_echo "  - 跳过（当前管理器不是 KernelSU 系，没有内核特性）"
	fi

	ain_echo "- 配置 SUSFS 管理器（LKM SUSFS管理器）"
	if ain_apply_susfs; then
		ain_echo "  ✓ 已写入 ${AIN_SUSFS_N:-0} 项开关（本次改动 ${AIN_SUSFS_CHG:-0} 项）"
		if [ "${AIN_SUSFS_P:-0}" -gt 0 ] 2>/dev/null; then
			ain_echo "  ✓ 补充隐藏规则 ${AIN_SUSFS_P} 条"
		else
			ain_echo "  · 隐藏规则已齐全"
		fi
		if [ "${AIN_SUSFS_RC:-1}" = "0" ]; then
			ain_echo "  ✓ 已应用（LKM 就绪）"
		else
			ain_echo "  · 已写入，开机后按 auto_load 应用"
		fi
	else
		ain_echo "  - 跳过（SUSFS 管理器未安装）"
	fi

	return 0
}

ain_report() {
	ain_echo ""
	ain_echo "========== 完成 =========="
	if [ -n "$AIN_FAILED" ]; then
		ain_echo "! 未完成项：$AIN_FAILED"
		ain_echo "  可在模块卡片点「操作/执行」再跑一次"
		ain_echo "  日志：$AIN_LOG"
	else
		ain_echo "全部步骤执行完毕"
	fi
	ain_echo "▸ 现在重启手机，隐藏环境即生效"
	ain_echo "▸ 日志：$AIN_LOG"
	return 0
}

# ------------------------------------------------------------
# 主入口  $1 = install | config | modules | all
# ------------------------------------------------------------
ain_main() {
	ain_phase=${1:-all}
	ain_prepare
	ain_echo ""
	ain_echo "  ●●● 一键隐藏环境 ●●●"
	ain_echo ""

	ain_setup_unzip || { ain_echo "! 环境里找不到 unzip，无法继续"; return 1; }
	ain_env_check || return 1

	case "$ain_phase" in
		modules) ain_install_subs ;;
		config)  ain_apply_config ;;
		*)       ain_install_subs; ain_apply_config ;;
	esac

	ain_report
	return 0
}
