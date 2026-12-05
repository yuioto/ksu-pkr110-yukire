#!/system/bin/sh
# Shared runtime helpers for pkr110_yukire KernelSU module.

umask 022
export PATH="/system/bin:/system/xbin:/product/bin:/vendor/bin:/data/adb/ksu/bin:$PATH"

STATE_DIR="/data/adb/pkr110_yukire"
CONFIG_FILE="${STATE_DIR}/config.sh"
LOG_FILE="${STATE_DIR}/pkr110_yukire.log"

init_state_dir() {
    if [ ! -d "$STATE_DIR" ]; then
        mkdir -p "$STATE_DIR"
        chmod 0700 "$STATE_DIR"
    fi
}

log_msg() {
    local level="$1"
    shift
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'boot')"
    init_state_dir
    printf '%s [%s] %s\n' "$ts" "$level" "$*" >> "$LOG_FILE" 2>/dev/null
}

log_info() { log_msg "INFO" "$@"; }
log_warn() { log_msg "WARN" "$@"; }
log_err()  { log_msg "ERROR" "$@"; }

rotate_log() {
    init_state_dir
    if [ -f "$LOG_FILE" ]; then
        local sz
        sz="$(wc -c < "$LOG_FILE" 2>/dev/null || echo 0)"
        if [ "${sz:-0}" -gt 262144 ]; then
            mv -f "$LOG_FILE" "${LOG_FILE}.old" 2>/dev/null || : > "$LOG_FILE"
        fi
    fi
}

load_config() {
    local moddir="$1"
    if [ -f "${moddir}/config.default.sh" ]; then
        . "${moddir}/config.default.sh"
    fi
    if [ -f "$CONFIG_FILE" ]; then
        . "$CONFIG_FILE"
    fi
}

is_pkr110_device() {
    local model prj soft
    model="$(getprop ro.product.model 2>/dev/null)"
    prj="$(getprop ro.boot.prjname 2>/dev/null)"
    soft="$(getprop ro.separate.soft 2>/dev/null)"
    case "$model" in
        PKR110*) return 0 ;;
    esac
    case "$prj" in
        24811) return 0 ;;
    esac
    case "$soft" in
        24811) return 0 ;;
    esac
    return 1
}

is_yukire_kernel() {
    case "$(uname -r 2>/dev/null)" in
        *yukire*) return 0 ;;
    esac
    return 1
}

get_mem_total_kb() {
    local key val _
    while read -r key val _; do
        if [ "$key" = "MemTotal:" ]; then
            printf '%s\n' "$val"
            return 0
        fi
    done < /proc/meminfo
    return 1
}

# Round usable MemTotal up to the nearest 2 GiB physical RAM tier (12/16/24 GB -> 12288/16384/24576 MiB).
get_physical_ram_mb() {
    local mem_kb
    mem_kb="$(get_mem_total_kb)" || return 1
    if [ -z "$mem_kb" ] || [ "$mem_kb" -le 0 ] 2>/dev/null; then
        return 1
    fi
    printf '%s\n' "$(( ((mem_kb + 2097151) / 2097152) * 2048 ))"
}

write_node() {
    local path="$1"
    local val="$2"
    if [ ! -e "$path" ]; then
        log_warn "Node not found: $path"
        return 1
    fi
    if [ -r "$path" ]; then
        local cur
        cur="$(cat "$path" 2>/dev/null)"
        if [ "$cur" = "$val" ]; then
            return 0
        fi
    fi
    if printf '%s\n' "$val" > "$path" 2>/dev/null; then
        log_info "Set $path = $val"
        return 0
    fi
    log_warn "Failed to write '$val' to $path"
    return 1
}

wait_for_boot_completed() {
    local timeout="${1:-180}"
    local elapsed=0
    while [ "$elapsed" -lt "$timeout" ]; do
        if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
            return 0
        fi
        sleep 1
        elapsed=$((elapsed + 1))
    done
    log_warn "Timed out waiting for sys.boot_completed=1 after ${timeout}s"
    return 1
}

wait_for_oplus_nandswap() {
    local timeout="${1:-30}"
    local elapsed=0
    if [ ! -f /product/bin/init.oplus.nandswap.sh ]; then
        return 0
    fi
    while [ "$elapsed" -lt "$timeout" ]; do
        local init_done svc_state
        init_done="$(getprop sys.oplus.nandswap.init 2>/dev/null)"
        svc_state="$(getprop init.svc.init.oplus.nandswap.sh 2>/dev/null)"
        if [ "$init_done" = "true" ] && [ "$svc_state" = "stopped" ]; then
            log_info "ColorOS init.oplus.nandswap.sh completed after ${elapsed}s"
            return 0
        fi
        sleep 1
        elapsed=$((elapsed + 1))
    done
    log_warn "Timed out waiting for init.oplus.nandswap.sh (init=$(getprop sys.oplus.nandswap.init), svc=$(getprop init.svc.init.oplus.nandswap.sh))"
    return 0
}
