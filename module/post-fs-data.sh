#!/system/bin/sh
# post-fs-data dispatcher for pkr110_yukire modular features.

MODDIR="${0%/*}"
. "${MODDIR}/lib/common.sh"

rotate_log
load_config "$MODDIR"

if ! is_pkr110_device; then
    log_warn "post-fs-data: device is not PKR110, skipping"
    exit 0
fi

log_info "post-fs-data: kernel=$(uname -r)"

for script in "${MODDIR}"/features/[0-9][0-9]-*.sh; do
    [ -f "$script" ] || continue
    . "$script"
    base="${script##*/}"
    feat="${base#[0-9][0-9]-}"
    feat="${feat%.sh}"
    fn="feature_${feat}_post_fs_data"
    if command -v "$fn" >/dev/null 2>&1; then
        "$fn" || log_warn "post-fs-data hook failed: $fn"
    fi
done

exit 0
