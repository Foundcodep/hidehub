#!/system/bin/sh
# ============================================================
# 自动配置（合并版）
#
# 第一部分：MT 管理器配置（任意 root 管理器通用：Magisk / KernelSU /
#            FinaSU / APatch 等，只需有 root）
#   1. 删除 MT 管理器 MT2 目录（默认位置 + 配置里记录的位置，只删 *MT2 结尾）
#   2. 关闭「回收站」功能                 enable_recycle_bin=false
#   3. 「自定义 MT2 目录」改为 /storage/emulated/0/Android
#      设置项在 MT 配置里可能叫 mt2_path 或其它名字，脚本会按「值为 *MT2 的
#      字符串项」自动识别并改写；没找到时写入 mt2_path 作为兜底。
#
# 第二部分：FinaSU 功能页（检测到 FinaSU 管理器时执行）
#   卸载模块（总开关）关     -> kernel_umount 0
#   默认卸载模块 开           -> umount_modules_default 1（兼容多个特性名）
#   FinaSU Hide 开            -> boot-hide enable
#   隐藏挂载记录 开           -> mount_view_filter 1
#   AVC 日志伪装 开           -> avc_spoof 1
#   SU 日志 关                -> sulog 0
#   允许任意应用成为动态管理器 关 -> dynamic_manager 0（内核支持才设）
#   FolkZygisk 关             -> zygisk disable
#   Sui 关                    -> sui disable
#   Folk Mount                -> Built-in (VFS)  (mount set-mode nomount)
#
# 安装：root 下放到 /data/adb/service.d/ 并 chmod 755，开机自动执行。
# ============================================================

LOG=/data/local/tmp/autoconfig.log
exec >>"$LOG" 2>&1
echo "==== $(date '+%F %T') 自动配置 ===="

# 非 root 时通过 su 提权
if [ "$(id -u 2>/dev/null)" != "0" ]; then
    echo "当前不是 root，尝试通过 su 提权"
    exec su -c "sh '$0'"
fi

# ============================================================
# 第一部分：MT 管理器（通用）
# ============================================================
echo "---- MT 管理器 ----"

MT_PKG=bin.mt.plus
MT_PREF_DIR=/data/data/$MT_PKG/shared_prefs
MT_PREF_MAIN=$MT_PREF_DIR/bin.mt.plus_preferences.xml
MT2_NEW=/storage/emulated/0/Android

# MT 在运行时会在退出时把旧设置写回，先停掉
if pidof "$MT_PKG" >/dev/null 2>&1; then
    am force-stop "$MT_PKG" >/dev/null 2>&1
    sleep 1
fi

# 1) 收集 MT2 目录候选：默认两个 + 配置文件里所有以 /MT2 结尾的路径
CAND="/sdcard/MT2 /storage/emulated/0/MT2 /storage/emulated/0/Android/MT2"
if [ -d "$MT_PREF_DIR" ]; then
    FOUND_MT2=$(for f in "$MT_PREF_DIR"/*.xml; do
        [ -f "$f" ] || continue
        sed -n 's|.*<string name="[^"]*">\([^<]*\)</string>.*|\1|p' "$f" 2>/dev/null
    done | grep -E '/MT2$' 2>/dev/null)
    [ -n "$FOUND_MT2" ] && CAND="$CAND $FOUND_MT2"
fi

SEEN=""
for d in $CAND; do
    case "$d" in */MT2) ;; *) continue ;; esac
    case " $SEEN " in *" $d "*) continue ;; esac
    SEEN="$SEEN $d"
    if [ -L "$d" ]; then
        rm -f -- "$d" && echo "已删除 MT2 链接：$d"
    elif [ -d "$d" ]; then
        if rm -rf -- "$d"; then echo "已删除 MT2 目录：$d"; else echo "删除失败：$d"; fi
    fi
done
echo "MT2 目录清理完成"

# 2/3. 修改 MT 设置：关闭回收站、MT2 目录指向 Android
if [ ! -d "$MT_PREF_DIR" ]; then
    echo "找不到 MT 管理器配置（未安装/未打开过），跳过设置"
else
    # 主配置不存在时也写一份，保证设置能落盘
    if [ ! -f "$MT_PREF_MAIN" ]; then
        printf '%s\n' "<?xml version='1.0' encoding='utf-8' standalone='yes' ?>" "<map>" "</map>" > "$MT_PREF_MAIN"
        chown "$(stat -c %u:%g "$MT_PREF_DIR" 2>/dev/null)" "$MT_PREF_MAIN" 2>/dev/null
        chmod 0660 "$MT_PREF_MAIN" 2>/dev/null
        echo "新建 MT 主配置：$MT_PREF_MAIN"
    fi

    MT2_KEY=""
    for f in "$MT_PREF_DIR"/*.xml; do
        [ -f "$f" ] || continue
        # 没有相关内容的配置文件不碰
        if ! grep -qiE 'enable_recycle_bin|/MT2<|mt2' "$f" 2>/dev/null && [ "$f" != "$MT_PREF_MAIN" ]; then
            continue
        fi
        [ -f "$f.mt2_bak" ] || cp -p "$f" "$f.mt2_bak" 2>/dev/null

        TMP="$f.tmp.$$"
        awk -v new="$MT2_NEW" -v addmain="$([ "$f" = "$MT_PREF_MAIN" ] && echo 1 || echo 0)" '
        BEGIN { hrb = 0; hmt2 = 0 }
        {
            line = $0
            if (line ~ /<boolean[^>]*name="enable_recycle_bin"/) {
                sub(/value="[^"]*"/, "value=\"false\"", line)
                hrb = 1
                print line
                next
            }
            if (line ~ /<string name="[^"]*">[^<]*<\/string>/) {
                key = line
                sub(/^.*<string name="/, "", key)
                sub(/">.*$/, "", key)
                val = line
                sub(/^.*<string name="[^"]*">/, "", val)
                sub(/<\/string>.*$/, "", val)
                lk = tolower(key)
                if (key != "" && (val ~ /\/MT2$/ || index(lk, "mt2") > 0)) {
                    sub(/<string name="[^"]*">[^<]*<\/string>/, "<string name=\"" key "\">" new "</string>", line)
                    hmt2 = 1
                }
                print line
                next
            }
            if (line ~ /<\/map>/ && addmain == "1") {
                if (!hrb) print "    <boolean name=\"enable_recycle_bin\" value=\"false\" />"
                if (!hmt2) print "    <string name=\"mt2_path\">" new "</string>"
                print line
                next
            }
            print line
        }
        ' "$f" > "$TMP"

        if [ -s "$TMP" ] && grep -q '</map>' "$TMP"; then
            chown "$(stat -c %u:%g "$f" 2>/dev/null)" "$TMP" 2>/dev/null
            chmod 0660 "$TMP" 2>/dev/null
            cat "$TMP" > "$f"
            if command -v restorecon >/dev/null 2>&1; then
                restorecon "$f" 2>/dev/null
            else
                chcon u:object_r:app_data_file:s0 "$f" 2>/dev/null
            fi
            if [ "$f" = "$MT_PREF_MAIN" ]; then
                echo "已写入：回收站=关闭，MT2目录=$MT2_NEW（$f）"
            else
                echo "已更新：$f"
            fi
        else
            echo "生成配置失败，未改动：$f"
        fi
        rm -f "$TMP"
    done

    # 识别出来的 MT2 设置项名称（便于排查）
    for f in "$MT_PREF_DIR"/*.xml; do
        [ -f "$f" ] || continue
        K=$(grep -o "<string name=\"[^\"]*\">$MT2_NEW</string>" "$f" 2>/dev/null | sed "s/<string name=\"\([^\"]*\)\">.*/\1/" | head -n 1)
        [ -n "$K" ] && MT2_KEY="$K"
    done
    [ -n "$MT2_KEY" ] && echo "MT2 设置项：$MT2_KEY = $MT2_NEW"

    echo "当前值："
    grep -h -E 'name="enable_recycle_bin"|/MT2</string>|mt2_path' "$MT_PREF_DIR"/*.xml 2>/dev/null | sed 's/^[[:space:]]*/  /' | head -n 6
fi

# ============================================================
# 第二部分：FinaSU 功能页（检测到 FinaSU 管理器时按截图自动设置）
#   卸载模块（总开关）关     -> kernel_umount 0
#   默认卸载模块 开           -> umount_modules_default 1（兼容多个特性名）
#   FinaSU Hide 开            -> boot-hide enable
#   隐藏挂载记录 开           -> mount_view_filter 1
#   AVC 日志伪装 开           -> avc_spoof 1
#   SU 日志 关                -> sulog 0
#   允许任意应用成为动态管理器 关 -> dynamic_manager 0（内核支持才设）
#   FolkZygisk 关             -> zygisk disable
#   Sui 关                    -> sui disable
#   Folk Mount                -> Built-in (VFS)  (mount set-mode nomount)
# ============================================================
echo "---- FinaSU 功能 ----"

is_finasu() {
    command -v pm >/dev/null 2>&1 && pm list packages 2>/dev/null | grep -q '^package:me\.yuki\.fina$' && return 0
    ls -d /data/app/*/me.yuki.fina-* >/dev/null 2>&1 && return 0
    [ -d /data/adb/ksu/finasu-susfs ] && return 0
    [ -d /data/adb/ksu/folksu-susfs ] && return 0
    return 1
}

if [ ! -d /data/adb/ksu ] || ! is_finasu; then
    echo "未检测到 FinaSU（其他 root 管理器），跳过 FinaSU 功能配置"
else
    KS=/data/adb/ksud
    [ -x "$KS" ] || KS=$(command -v ksud 2>/dev/null)
    if [ -z "$KS" ]; then
        echo "未找到 ksud，跳过 FinaSU 功能配置"
    else
        # 只设置内核确实支持的特性；每次设置后回读确认
        feat_set() { # $1=特性名 $2=值
            n=$1; v=$2
            g=$("$KS" feature get "$n" 2>&1) || return 1
            case "$g" in
                *"Unknown"*|*"not supported"*|*"unsupported"*|*"not found"*) return 1 ;;
            esac
            "$KS" feature set "$n" "$v" >/dev/null 2>&1 || return 1
            cur=$("$KS" feature get "$n" 2>/dev/null | sed -n 's/^Value: *//p' | head -n 1 | tr -d '\r ')
            [ "$cur" = "$v" ] || return 1
            echo "  $n -> $v"
            return 0
        }

        # 1) 卸载模块（总开关）关闭
        feat_set kernel_umount 0 || echo "  ! kernel_umount 设置失败"

        # 2) 默认卸载模块 开启（不同内核特性名不同，逐个尝试）
        ok=0
        for n in umount_modules_default default_umount_modules umount_default modules_default; do
            if feat_set "$n" 1; then ok=1; break; fi
        done
        [ "$ok" = 1 ] || echo "  ! 默认卸载模块：内核没有对应特性，跳过"

        # 3) FinaSU Hide 开启
        if "$KS" boot-hide enable >/dev/null 2>&1; then
            echo "  FinaSU Hide -> 开启"
        else
            echo "  ! FinaSU Hide 设置失败"
        fi

        # 4) 隐藏挂载记录
        feat_set mount_view_filter 1 || echo "  ! mount_view_filter 设置失败"

        # 5) AVC 日志伪装
        feat_set avc_spoof 1 || echo "  ! avc_spoof 设置失败"

        # 6) SU 日志 关闭
        feat_set sulog 0 || echo "  ! sulog 设置失败"

        # 7) 允许任意应用成为动态管理器 关闭（内核支持才设）
        feat_set dynamic_manager 0 || echo "  - dynamic_manager 特性不支持，跳过"

        # 8) FolkZygisk 关闭
        if "$KS" zygisk disable >/dev/null 2>&1; then
            echo "  FolkZygisk -> 关闭（下次启动生效）"
        else
            echo "  ! FolkZygisk 设置失败"
        fi

        # 9) Sui 关闭
        if "$KS" sui disable >/dev/null 2>&1; then
            echo "  Sui -> 关闭"
        else
            echo "  ! Sui 设置失败"
        fi

        # 10) Folk Mount -> Built-in (VFS)
        if "$KS" mount set-mode nomount >/dev/null 2>&1; then
            echo "  Folk Mount -> Built-in (VFS)"
        else
            echo "  ! Folk Mount 设置失败"
        fi

        # 自定义卸载挂载点：按已保存列表应用（截图里没有需要改的项）
        "$KS" umount-config apply >/dev/null 2>&1 && echo "  自定义卸载挂载点 -> 已应用"
        "$KS" feature save >/dev/null 2>&1 && echo "  功能配置已保存"

        echo "当前状态："
        "$KS" feature list 2>/dev/null | sed 's/^/  /'
        "$KS" boot-hide status 2>/dev/null | sed 's/^/  boot-hide: /'
        "$KS" mount status 2>/dev/null | sed 's/^/  mount: /'
        "$KS" zygisk status 2>/dev/null | sed 's/^/  zygisk: /'
        "$KS" sui status 2>/dev/null | sed 's/^/  sui: /'
    fi
fi

echo "配置完成"
