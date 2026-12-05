#!/system/bin/sh
# Feature: MGLRU (Multi-Gen LRU) tuning for PKR110 (ColorOS 17 + yukire kernel).
# ColorOS leaves oplus_bsp_mglru_opt disabled in config, init.target.rc sets enabled=0x0001,
# and min_ttl_ms stays at 0 (no thrashing protection).

MGLRU_DIR="/sys/kernel/mm/lru_gen"

mglru_describe_mask() {
    local mask="$1"
    case "$mask" in
        0x0000|0) echo "disabled" ;;
        0x0001|1) echo "core only" ;;
        0x0003|3) echo "core + page-table walk (full ARM64 support)" ;;
        0x0007|7) echo "core + page-table walk + non-leaf young" ;;
        *)        echo "custom ($mask)" ;;
    esac
}

feature_mglru_service() {
    if [ "${FEATURE_MGLRU:-1}" != "1" ]; then
        log_info "Feature mglru disabled in config"
        return 0
    fi

    if [ ! -d "$MGLRU_DIR" ]; then
        log_warn "MGLRU sysfs ($MGLRU_DIR) not present; skipping"
        return 0
    fi

    local target_enabled="${MGLRU_ENABLED:-0x0003}"
    local target_ttl="${MGLRU_MIN_TTL_MS:-1000}"

    if [ -n "$target_enabled" ]; then
        write_node "${MGLRU_DIR}/enabled" "$target_enabled"
    fi
    if [ -n "$target_ttl" ]; then
        write_node "${MGLRU_DIR}/min_ttl_ms" "$target_ttl"
    fi

    log_info "MGLRU configured: enabled=$(cat "${MGLRU_DIR}/enabled" 2>/dev/null), min_ttl_ms=$(cat "${MGLRU_DIR}/min_ttl_ms" 2>/dev/null)"
    return 0
}

feature_mglru_status() {
    echo "=== MGLRU ==="
    if [ ! -d "$MGLRU_DIR" ]; then
        echo "status: NOT PRESENT in running kernel"
        return 0
    fi

    local cur_en cur_ttl rf_file rf_anon
    cur_en="$(cat "${MGLRU_DIR}/enabled" 2>/dev/null || echo '?')"
    cur_ttl="$(cat "${MGLRU_DIR}/min_ttl_ms" 2>/dev/null || echo '?')"
    rf_file="$(awk '/^workingset_refault_file /{print $2}' /proc/vmstat 2>/dev/null || echo '?')"
    rf_anon="$(awk '/^workingset_refault_anon /{print $2}' /proc/vmstat 2>/dev/null || echo '?')"

    echo "enabled:          ${cur_en} ($(mglru_describe_mask "$cur_en"))"
    echo "min_ttl_ms:       ${cur_ttl} ms"
    echo "refault_file:     ${rf_file} pages"
    echo "refault_anon:     ${rf_anon} pages"
}
