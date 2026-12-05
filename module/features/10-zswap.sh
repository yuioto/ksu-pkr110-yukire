#!/system/bin/sh
# Feature: zswap + RAM-sized native F2FS swapfile for PKR110 (ColorOS 17 + yukire kernel).
# Uses native F2FS swapon (f2fs_swap_activate -> direct bdev BIOs to dm-19) instead of a loop
# device to avoid the f2fs_ckpt <-> loop <-> kswapd0 circular reclaim deadlock under memory pressure.

NANDSWAP_TOOL="/product/bin/nandswap_tool"
# Use Toybox binaries explicitly because KernelSU runs scripts in BusyBox standalone ash.
LOSETUP_BIN="/system/bin/losetup"
FALLOCATE_BIN="/system/bin/fallocate"
MKSWAP_BIN="/system/bin/mkswap"
SWAPON_BIN="/system/bin/swapon"
SWAPOFF_BIN="/system/bin/swapoff"

zswap_resolve_size_mb() {
    if [ "${ZSWAP_SWAP_SIZE_MB:-auto}" = "auto" ]; then
        get_physical_ram_mb
        return $?
    fi
    case "$ZSWAP_SWAP_SIZE_MB" in
        ''|*[!0-9]*)
            log_err "Invalid ZSWAP_SWAP_SIZE_MB='$ZSWAP_SWAP_SIZE_MB'"
            return 1
            ;;
        *)
            if [ "$ZSWAP_SWAP_SIZE_MB" -lt 256 ]; then
                log_err "ZSWAP_SWAP_SIZE_MB too small: $ZSWAP_SWAP_SIZE_MB"
                return 1
            fi
            printf '%s\n' "$ZSWAP_SWAP_SIZE_MB"
            return 0
            ;;
    esac
}

zswap_get_data_avail_mb() {
    df -Pk /data 2>/dev/null | awk 'NR==2 { printf "%.0f\n", int($4 / 1024) }'
}

zswap_mb_to_bytes() {
    awk -v mb="$1" 'BEGIN { printf "%.0f\n", mb * 1048576 }'
}

zswap_is_active() {
    local target="$1"
    grep -q "^${target}[[:space:]]" /proc/swaps 2>/dev/null
}

zswap_find_legacy_loop() {
    local file="$1"
    local line
    line="$("$LOSETUP_BIN" -j "$file" 2>/dev/null | head -n 1)"
    if [ -n "$line" ]; then
        printf '%s\n' "${line%%:*}"
        return 0
    fi
    return 1
}

zswap_is_pinned() {
    local file="$1"
    if [ ! -x "$NANDSWAP_TOOL" ]; then
        return 1
    fi
    case "$("$NANDSWAP_TOOL" -g "$file" 2>/dev/null)" in
        *pinned*) return 0 ;;
    esac
    return 1
}

zswap_prepare_swapfile() {
    local swapfile="$1"
    local size_mb="$2"
    local force_recreate="${3:-0}"
    local target_bytes
    target_bytes="$(zswap_mb_to_bytes "$size_mb")"
    local min_free_mb="${ZSWAP_MIN_FREE_MB:-4096}"
    local cur_size=0

    mkdir -p "$(dirname "$swapfile")"
    chmod 0700 "$(dirname "$swapfile")"

    if zswap_is_active "$swapfile"; then
        cur_size="$(stat -c %s "$swapfile" 2>/dev/null || echo 0)"
        if [ "$cur_size" != "$target_bytes" ]; then
            log_warn "Swapfile size changed (${cur_size}B -> ${target_bytes}B) while active; new size will apply after reboot"
        fi
        return 0
    fi

    # Detach any unused legacy loop device left over from older module versions.
    local legacy_loop
    legacy_loop="$(zswap_find_legacy_loop "$swapfile" 2>/dev/null || true)"
    if [ -n "$legacy_loop" ]; then
        if zswap_is_active "$legacy_loop"; then
            log_warn "Legacy loop swap ${legacy_loop} is still active; reboot to switch to native F2FS swapfile"
            return 2
        fi
        "$LOSETUP_BIN" -d "$legacy_loop" 2>/dev/null || true
    fi

    if [ "$force_recreate" != "1" ] && [ -f "$swapfile" ]; then
        cur_size="$(stat -c %s "$swapfile" 2>/dev/null || echo 0)"
        if [ "$cur_size" = "$target_bytes" ]; then
            chmod 0600 "$swapfile"
            # f2fs_swap_deactivate clears FI_PIN_FILE on swapoff; re-pin before activating.
            if [ -x "$NANDSWAP_TOOL" ] && ! zswap_is_pinned "$swapfile"; then
                "$NANDSWAP_TOOL" -s1 "$swapfile" >/dev/null 2>&1 || true
            fi
            log_info "Reusing existing swapfile: $swapfile (${size_mb} MiB)"
            return 0
        fi
        log_info "Recreating swapfile (current=${cur_size}B, target=${target_bytes}B)"
        rm -f "$swapfile"
    elif [ "$force_recreate" = "1" ]; then
        log_info "Forcing fresh section-aligned swapfile recreation: $swapfile (${size_mb} MiB)"
        rm -f "$swapfile"
    fi

    local avail_mb
    avail_mb="$(zswap_get_data_avail_mb)"
    if [ -z "$avail_mb" ] || [ "$avail_mb" -lt $((size_mb + min_free_mb)) ] 2>/dev/null; then
        log_err "Insufficient space on /data: avail=${avail_mb:-unknown} MiB, need=$((size_mb + min_free_mb)) MiB"
        return 1
    fi

    : > "$swapfile" || return 1
    chmod 0600 "$swapfile"

    # Follow F2FS swapfile sequence: creat -> F2FS_IOC_SET_PIN_FILE -> fallocate for 2 MiB alignment.
    if [ -x "$NANDSWAP_TOOL" ]; then
        if ! "$NANDSWAP_TOOL" -s1 "$swapfile" >/dev/null 2>&1; then
            log_err "Failed to pin swapfile on F2FS: $swapfile"
            rm -f "$swapfile"
            return 1
        fi
    else
        log_warn "$NANDSWAP_TOOL not found; skipping F2FS pin"
    fi

    if ! "$FALLOCATE_BIN" -l "$target_bytes" -o 0 "$swapfile" 2>/dev/null; then
        log_err "fallocate failed for $swapfile (${size_mb} MiB)"
        rm -f "$swapfile"
        return 1
    fi

    cur_size="$(stat -c %s "$swapfile" 2>/dev/null || echo 0)"
    if [ "$cur_size" != "$target_bytes" ]; then
        log_err "Swapfile size mismatch after fallocate: got=${cur_size}, want=${target_bytes}"
        rm -f "$swapfile"
        return 1
    fi

    if [ -x "$NANDSWAP_TOOL" ] && ! zswap_is_pinned "$swapfile"; then
        log_err "Swapfile lost F2FS pin after fallocate: $swapfile"
        rm -f "$swapfile"
        return 1
    fi

    log_info "Created pinned F2FS swapfile: $swapfile (${size_mb} MiB)"
    return 0
}

zswap_activate_swapfile() {
    local swapfile="$1"
    local size_mb="$2"
    local prio="${ZSWAP_SWAP_PRIO:-100}"

    if zswap_is_active "$swapfile"; then
        log_info "Native swapfile already active: $swapfile"
        return 0
    fi

    if "$MKSWAP_BIN" "$swapfile" >/dev/null 2>&1 && "$SWAPON_BIN" -p "$prio" "$swapfile" 2>/dev/null; then
        if zswap_is_active "$swapfile"; then
            rm -f "${STATE_DIR}/zswap_loop_dev"
            log_info "Activated native F2FS swapfile: $swapfile (prio=$prio, direct bdev I/O)"
            return 0
        fi
    fi

    # Retry once with a freshly allocated pinned file in case F2FS GC fragmented an unpinned file.
    log_warn "Initial swapon failed on $swapfile; retrying with freshly allocated pinned file"
    if ! zswap_prepare_swapfile "$swapfile" "$size_mb" 1; then
        return 1
    fi

    if ! "$MKSWAP_BIN" "$swapfile" >/dev/null 2>&1; then
        log_err "mkswap failed on $swapfile"
        return 1
    fi

    if ! "$SWAPON_BIN" -p "$prio" "$swapfile" 2>/dev/null; then
        log_err "swapon failed on $swapfile (prio=$prio)"
        return 1
    fi

    if ! zswap_is_active "$swapfile"; then
        log_err "Swapfile $swapfile not visible in /proc/swaps after swapon"
        return 1
    fi

    rm -f "${STATE_DIR}/zswap_loop_dev"
    log_info "Activated native F2FS swapfile after recreate: $swapfile (prio=$prio, direct bdev I/O)"
    return 0
}

zswap_configure_params() {
    local zdir="/sys/module/zswap/parameters"
    write_node "${zdir}/compressor" "${ZSWAP_COMPRESSOR:-zstd}"
    write_node "${zdir}/zpool" "${ZSWAP_ZPOOL:-zsmalloc}"
    write_node "${zdir}/max_pool_percent" "${ZSWAP_MAX_POOL_PERCENT:-25}"
    write_node "${zdir}/accept_threshold_percent" "${ZSWAP_ACCEPT_THRESHOLD_PERCENT:-90}"
    write_node "${zdir}/same_filled_pages_enabled" "${ZSWAP_SAME_FILLED_PAGES:-Y}"
    write_node "${zdir}/exclusive_loads" "${ZSWAP_EXCLUSIVE_LOADS:-Y}"
}

zswap_set_enabled() {
    write_node "/sys/module/zswap/parameters/enabled" "$1"
}

zswap_disable_coloros_zram() {
    if [ "${ZSWAP_DISABLE_COLOROS_ZRAM:-1}" != "1" ]; then
        log_info "Keeping ColorOS zram0 enabled per config"
        return 0
    fi

    if [ -w /sys/block/zram0/hybridswap_enable ]; then
        if printf '0\n' > /sys/block/zram0/hybridswap_enable 2>/dev/null; then
            log_info "Disabled OPlus hybridswap on zram0"
        else
            log_warn "Failed to write 0 to /sys/block/zram0/hybridswap_enable"
        fi
    fi

    if zswap_is_active "/dev/block/zram0"; then
        if "$SWAPOFF_BIN" /dev/block/zram0 2>/dev/null; then
            log_info "Disabled swap on /dev/block/zram0"
        else
            log_warn "swapoff /dev/block/zram0 failed"
            return 1
        fi
    fi

    if [ -w /sys/block/zram0/reset ]; then
        printf '1\n' > /sys/block/zram0/reset 2>/dev/null && log_info "Reset /dev/block/zram0"
    fi
    return 0
}

zswap_tune_vm() {
    [ -n "${ZSWAP_VM_PAGE_CLUSTER:-}" ] && write_node /proc/sys/vm/page-cluster "$ZSWAP_VM_PAGE_CLUSTER"
    [ -n "${ZSWAP_VM_SWAPPINESS:-}" ] && write_node /proc/sys/vm/swappiness "$ZSWAP_VM_SWAPPINESS"

    if [ -w /proc/oplus_mem/swappiness_para ]; then
        if [ -n "${ZSWAP_OPLUS_VM_SWAPPINESS:-}" ]; then
            printf 'vm_swappiness=%s\n' "$ZSWAP_OPLUS_VM_SWAPPINESS" > /proc/oplus_mem/swappiness_para 2>/dev/null \
                && log_info "Set oplus_mem vm_swappiness=${ZSWAP_OPLUS_VM_SWAPPINESS}"
        fi
        if [ -n "${ZSWAP_OPLUS_DIRECT_SWAPPINESS:-}" ]; then
            printf 'direct_swappiness=%s\n' "$ZSWAP_OPLUS_DIRECT_SWAPPINESS" > /proc/oplus_mem/swappiness_para 2>/dev/null \
                && log_info "Set oplus_mem direct_swappiness=${ZSWAP_OPLUS_DIRECT_SWAPPINESS}"
        fi
    fi
}

feature_zswap_service() {
    if [ "${FEATURE_ZSWAP:-1}" != "1" ]; then
        log_info "Feature zswap disabled in config"
        return 0
    fi

    if [ ! -e /sys/module/zswap/parameters/enabled ]; then
        log_warn "Kernel does not expose /sys/module/zswap (kernel=$(uname -r)); skipping zswap setup and keeping stock swap"
        return 0
    fi

    local size_mb
    size_mb="$(zswap_resolve_size_mb)" || return 1
    log_info "Starting zswap setup (target swap=${size_mb} MiB, kernel=$(uname -r))"

    zswap_configure_params

    local swapfile="${ZSWAP_SWAPFILE:-/data/adb/pkr110_yukire/swapfile}"
    local prep_rc=0
    zswap_prepare_swapfile "$swapfile" "$size_mb" || prep_rc=$?
    if [ "$prep_rc" -eq 2 ]; then
        return 0
    elif [ "$prep_rc" -ne 0 ]; then
        log_err "Aborting zswap switch; stock ColorOS swap left intact"
        return 1
    fi

    if ! zswap_activate_swapfile "$swapfile" "$size_mb"; then
        log_err "Aborting zswap switch; stock ColorOS swap left intact"
        return 1
    fi

    # Enable zswap only after the native backing swapfile is confirmed online,
    # then tear down ColorOS zram0/hybridswap so zswap never stacks on zram0.
    zswap_set_enabled "Y"
    zswap_disable_coloros_zram
    zswap_tune_vm
    log_info "zswap setup completed successfully"
    return 0
}

feature_zswap_status() {
    echo "=== zswap ==="
    if [ -d /sys/module/zswap/parameters ]; then
        echo "enabled:          $(cat /sys/module/zswap/parameters/enabled 2>/dev/null)"
        echo "compressor:       $(cat /sys/module/zswap/parameters/compressor 2>/dev/null)"
        echo "zpool:            $(cat /sys/module/zswap/parameters/zpool 2>/dev/null)"
        echo "max_pool_percent: $(cat /sys/module/zswap/parameters/max_pool_percent 2>/dev/null)%"
        echo "exclusive_loads:  $(cat /sys/module/zswap/parameters/exclusive_loads 2>/dev/null)"
        if [ -d /sys/kernel/debug/zswap ]; then
            echo "stored_pages:     $(cat /sys/kernel/debug/zswap/stored_pages 2>/dev/null)"
            echo "pool_total_size:  $(cat /sys/kernel/debug/zswap/pool_total_size 2>/dev/null) B"
            echo "written_back:     $(cat /sys/kernel/debug/zswap/written_back_pages 2>/dev/null)"
            echo "pool_limit_hit:   $(cat /sys/kernel/debug/zswap/pool_limit_hit 2>/dev/null)"
        fi
    else
        echo "status: NOT PRESENT in running kernel ($(uname -r))"
    fi

    echo ""
    echo "=== Swap Devices (/proc/swaps) ==="
    cat /proc/swaps 2>/dev/null

    local swapfile="${ZSWAP_SWAPFILE:-/data/adb/pkr110_yukire/swapfile}"
    if [ -f "$swapfile" ]; then
        echo ""
        echo "=== Backing Swapfile ==="
        echo "file:   $swapfile ($(stat -c %s "$swapfile" 2>/dev/null || echo 0) B)"
        if zswap_is_active "$swapfile"; then
            echo "mode:   native F2FS direct bdev I/O (active)"
        else
            local legacy_loop
            legacy_loop="$(zswap_find_legacy_loop "$swapfile" 2>/dev/null || true)"
            if [ -n "$legacy_loop" ]; then
                echo "mode:   legacy loop $legacy_loop (reboot to migrate to native F2FS swapfile)"
            else
                echo "mode:   inactive"
            fi
        fi
    fi

    echo ""
    echo "=== ColorOS zram0 / VM ==="
    if [ -r /sys/block/zram0/disksize ]; then
        echo "zram0 disksize:   $(cat /sys/block/zram0/disksize 2>/dev/null) B"
    else
        echo "zram0:            inactive (not loaded)"
    fi
    if [ -r /sys/block/zram0/hybridswap_enable ]; then
        echo "hybridswap:       $(cat /sys/block/zram0/hybridswap_enable 2>/dev/null)"
    fi
    echo "vm.swappiness:    $(cat /proc/sys/vm/swappiness 2>/dev/null)"
    echo "vm.page-cluster:  $(cat /proc/sys/vm/page-cluster 2>/dev/null)"
    if [ -r /proc/oplus_mem/swappiness_para ]; then
        echo "oplus_mem:"
        sed 's/^/  /' /proc/oplus_mem/swappiness_para 2>/dev/null
    fi
}

feature_zswap_uninstall() {
    local swapfile="${ZSWAP_SWAPFILE:-/data/adb/pkr110_yukire/swapfile}"
    [ -w /sys/module/zswap/parameters/enabled ] && printf 'N\n' > /sys/module/zswap/parameters/enabled 2>/dev/null || true
    if zswap_is_active "$swapfile"; then
        "$SWAPOFF_BIN" "$swapfile" 2>/dev/null || true
    fi
    local legacy_loop
    legacy_loop="$(zswap_find_legacy_loop "$swapfile" 2>/dev/null || true)"
    if [ -n "$legacy_loop" ]; then
        if zswap_is_active "$legacy_loop"; then
            "$SWAPOFF_BIN" "$legacy_loop" 2>/dev/null || true
        fi
        "$LOSETUP_BIN" -d "$legacy_loop" 2>/dev/null || true
    fi
    rm -f "$swapfile" "${STATE_DIR}/zswap_loop_dev"
}
