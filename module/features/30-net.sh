#!/system/bin/sh
# Feature: TCP congestion control (BBR) and default qdisc (fq) for PKR110.
# Applied in both post-fs-data (so newly created wlan/rmnet interfaces inherit default_qdisc)
# and late_start service (in case ColorOS init overrides sysctls during boot).

NET_QDISC_NODE="/proc/sys/net/core/default_qdisc"
NET_CONG_NODE="/proc/sys/net/ipv4/tcp_congestion_control"
NET_AVAIL_NODE="/proc/sys/net/ipv4/tcp_available_congestion_control"

net_apply_tuning() {
    local phase="$1"

    if [ "${FEATURE_NET:-1}" != "1" ]; then
        [ "$phase" = "service" ] && log_info "Feature net disabled in config"
        return 0
    fi

    local target_qdisc="${NET_DEFAULT_QDISC:-fq}"
    local target_cong="${NET_TCP_CONG:-bbr}"

    if [ -n "$target_qdisc" ] && [ -w "$NET_QDISC_NODE" ]; then
        if [ "$(cat "$NET_QDISC_NODE" 2>/dev/null)" != "$target_qdisc" ]; then
            write_node "$NET_QDISC_NODE" "$target_qdisc"
        fi
    fi

    if [ -n "$target_cong" ] && [ -w "$NET_CONG_NODE" ]; then
        local avail
        avail=" $(cat "$NET_AVAIL_NODE" 2>/dev/null) "
        case "$avail" in
            *" ${target_cong} "*)
                if [ "$(cat "$NET_CONG_NODE" 2>/dev/null)" != "$target_cong" ]; then
                    write_node "$NET_CONG_NODE" "$target_cong"
                fi
                ;;
            *)
                log_warn "TCP congestion algorithm '${target_cong}' not available (avail:${avail}); keeping current"
                ;;
        esac
    fi

    if [ "$phase" = "service" ]; then
        log_info "Network configured: tcp_cong=$(cat "$NET_CONG_NODE" 2>/dev/null), default_qdisc=$(cat "$NET_QDISC_NODE" 2>/dev/null)"
    fi
    return 0
}

feature_net_post_fs_data() {
    net_apply_tuning "post-fs-data"
}

feature_net_service() {
    net_apply_tuning "service"
}

feature_net_uninstall() {
    if [ -w "$NET_CONG_NODE" ]; then
        printf '%s\n' "cubic" > "$NET_CONG_NODE" 2>/dev/null || true
    fi
    if [ -w "$NET_QDISC_NODE" ]; then
        printf '%s\n' "fq_codel" > "$NET_QDISC_NODE" 2>/dev/null || true
    fi
}

feature_net_status() {
    echo "=== Network ==="
    echo "tcp_congestion:   $(cat "$NET_CONG_NODE" 2>/dev/null || echo '?')"
    echo "available_cong:   $(cat "$NET_AVAIL_NODE" 2>/dev/null || echo '?')"
    echo "default_qdisc:    $(cat "$NET_QDISC_NODE" 2>/dev/null || echo '?')"
}
