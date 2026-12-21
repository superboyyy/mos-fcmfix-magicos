# Input: mode=on/off. No app-supplied shell parameters.
direct_check() {
    dir=/data/system/fcmfix-magicos
    map=/sys/fs/bpf/map_hwnetd_hw_owner_map
    marker=$dir/direct.owner
    stats=$dir/direct.stats
    [ "$(getprop ro.product.brand)" = HONOR ] || return 1
    [ "$(am get-current-user)" = 0 ] || return 1
    uid=$(pm list packages --user 0 -U com.google.android.gms | sed -n 's/^package:com.google.android.gms uid:\([0-9]*\)$/\1/p')
    [ "$uid" -ge 10000 ] && [ "$uid" -lt 20000 ] || return 1
    # Match the verified MagicOS program pair, including their map binding.
    info=$(bpftool map show pinned "$map") || return 1
    mid=$(echo "$info" | sed -n 's/^\([0-9]*\): hash  name hw_owner_map .*/\1/p')
    [ -n "$mid" ] && echo "$info" | grep -q 'key 4B  value 1B' || return 1
    verify_prog() {
        prog=$(bpftool prog show pinned "/sys/fs/bpf/prog_hwnetd_xt_bpf_${1}_prog") || return 1
        echo "$prog" | grep -q "tag $2" && echo "$prog" | grep -q "map_ids $mid,"
    }
    verify_prog pg_uid_blacklist 7b4c411310fd981e && verify_prog gms_uid_match f0c2683d08278f7a || return 1
    key=$(printf '%02x %02x 00 00' "$((uid % 256))" "$((uid / 256))")
    read_flags() {
        bpftool map lookup pinned "$map" key hex $key | sed -n 's/^ *"value": \([0-9]*\)$/\1/p'
    }
    flags=$(read_flags)
    case "$flags" in 2|6) ;; *) return 1;; esac
    [ -d "$dir" ] || { mkdir -m 700 "$dir" && chown system:system "$dir"; } || return 1
    umask 077
    boot=$(cat /proc/sys/kernel/random/boot_id) || return 1
    [ -n "$boot" ] || return 1
    owner="$boot:$uid:$mid"
    case "$(getprop persist.mosfcmfix.off)" in 1|true) mode=off;; esac
    change() {
        [ "$(read_flags)" = "$flags" ] &&
        bpftool map update pinned "$map" key hex $key value hex "$1" exist &&
        [ "$(read_flags)" = "$2" ]
    }
    if [ "$mode" = on ] && [ "$flags" = 6 ]; then
        echo "$owner" > "$marker.tmp" && mv "$marker.tmp" "$marker" || return 1
        change 02 2 || return 1
        count=$(cut -d' ' -f1 "$stats" 2>/dev/null)
        case "$count" in ''|*[!0-9]*) count=0;; esac
        echo "$((count+1)) $(date '+%m-%d %H:%M:%S')" > "$stats.tmp" && mv "$stats.tmp" "$stats"
        echo DIRECT_ACTION=applied
        for action in GTALK_HEARTBEAT MCS_HEARTBEAT; do
            am broadcast --user 0 -a "com.google.android.intent.action.$action" -p com.google.android.gms >/dev/null
        done
    elif [ "$mode" = off ] && [ "$(cat "$marker" 2>/dev/null)" = "$owner" ]; then
        if [ "$flags" = 2 ]; then change 06 6 || return 1; fi
        : > "$marker"
        echo DIRECT_ACTION=restored
    fi
    echo "DIRECT_FLAGS=$(read_flags)"
    echo "DIRECT_STATS=$(cat "$stats" 2>/dev/null)"
    dumpsys connectivity | awk '/Active default network:/{id=$NF} /ni\{VPN CONNECTED/{vpn=1} /NetworkAgentInfo/ && index($0,"network{" id "}"){if(/ni\{WIFI/) net="Wi-Fi"; if(/ni\{MOBILE/) net="移动数据"} END{print "DIRECT_NET=" (vpn?"VPN":(net?net:"未知"))}'
}
direct_check 2>/dev/null || echo DIRECT_FLAGS=unknown
