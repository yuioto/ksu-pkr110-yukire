#!/system/bin/sh
# late_start service dispatcher for pkr110_yukire modular features.

MODDIR="${0%/*}"
. "${MODDIR}/lib/common.sh"

load_config "$MODDIR"

if ! is_pkr110_device; then
    log_warn "service: device is not PKR110, skipping"
    exit 0
fi

log_info "service: waiting for boot_completed and ColorOS nandswap init"
wait_for_boot_completed "${BOOT_WAIT_TIMEOUT:-180}"
wait_for_oplus_nandswap "${OPLUS_SWAP_WAIT_TIMEOUT:-30}"

for script in "${MODDIR}"/features/[0-9][0-9]-*.sh; do
    [ -f "$script" ] || continue
    . "$script"
    base="${script##*/}"
    feat="${base#[0-9][0-9]-}"
    feat="${feat%.sh}"
    fn="feature_${feat}_service"
    if command -v "$fn" >/dev/null 2>&1; then
        "$fn" || log_warn "service hook failed: $fn"
    fi
done

exit 0
