#!/bin/sh
set -eu
svc="koi"
bin="/usr/bin/$svc"

if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  if systemctl is-active --quiet "${svc}.service" 2>/dev/null; then
    exec_path=$(systemctl show -p ExecStart --value "${svc}.service" 2>/dev/null || true)
    case "$exec_path" in
      *"$bin"*)
        systemctl daemon-reload >/dev/null 2>&1 || true
        systemctl try-restart "${svc}.service" >/dev/null 2>&1 || true
        ;;
    esac
  fi
elif command -v rc-service >/dev/null 2>&1 && [ -x "/etc/init.d/$svc" ]; then
  if rc-service "$svc" status >/dev/null 2>&1 && grep -Fq "$bin" "/etc/init.d/$svc" 2>/dev/null; then
    rc-service "$svc" restart >/dev/null 2>&1 || true
  fi
elif command -v sv >/dev/null 2>&1 && [ -f "/var/service/$svc/run" ]; then
  if sv status "$svc" >/dev/null 2>&1 && grep -Fq "$bin" "/var/service/$svc/run" 2>/dev/null; then
    sv restart "$svc" >/dev/null 2>&1 || true
  fi
fi
exit 0
