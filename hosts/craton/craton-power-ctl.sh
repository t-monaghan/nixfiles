set -euo pipefail

KEEP_AWAKE_FILE="/run/craton-keep-awake"
RESTIC_PORT=8000

has_interactive_session() {
  local session_id state type class
  while read -r session_id _ _ _ _; do
    [[ -z "$session_id" ]] && continue
    state=$(loginctl show-session "$session_id" -p State --value 2>/dev/null || true)
    [[ "$state" == "active" || "$state" == "online" ]] || continue
    type=$(loginctl show-session "$session_id" -p Type --value 2>/dev/null || true)
    class=$(loginctl show-session "$session_id" -p Class --value 2>/dev/null || true)
    # Ignore the current non-interactive SSH forced-command invocation.
    if [[ "$class" == "user" && "$type" == "tty" ]]; then
      if [[ -n "${XDG_SESSION_ID:-}" && "$session_id" == "$XDG_SESSION_ID" ]]; then
        continue
      fi
      return 0
    fi
  done < <(loginctl list-sessions --no-legend --no-pager 2>/dev/null || true)

  # Check for attached Rex app clients via the local Rex server socket.
  if [[ -S /run/rex/server.sock ]]; then
    if REX_SERVER=/run/rex/server.sock rex --autostart=false client ls -q 2>/dev/null | grep -q .; then
      return 0
    fi
  fi

  return 1
}

has_active_restic_connection() {
  ss -Htn state established "( sport = :${RESTIC_PORT} )" 2>/dev/null | grep -q .
}

schedule_suspend() {
  local reason="$1"
  if has_interactive_session; then
    echo "Skipping suspend (${reason}): interactive session is active" >&2
    return 0
  fi
  if has_active_restic_connection; then
    echo "Skipping suspend (${reason}): active rest-server connection on port ${RESTIC_PORT}" >&2
    return 0
  fi
  echo "Scheduling suspend in 5s (${reason})"
  systemd-run --on-active=5s --unit=craton-delayed-suspend systemctl suspend
}

action="${1:-${SSH_ORIGINAL_COMMAND:-}}"

case "$action" in
  suspend)
    rm -f "$KEEP_AWAKE_FILE"
    schedule_suspend "requested by dolomite"
    ;;
  keep-awake)
    touch "$KEEP_AWAKE_FILE"
    echo "Created ${KEEP_AWAKE_FILE}; fallback suspend disabled"
    ;;
  fallback-suspend)
    if [[ -e "$KEEP_AWAKE_FILE" ]]; then
      echo "Skipping fallback suspend: ${KEEP_AWAKE_FILE} is present"
      exit 0
    fi
    schedule_suspend "fallback timer"
    ;;
  *)
    echo "Unsupported command: ${action}" >&2
    exit 2
    ;;
esac
