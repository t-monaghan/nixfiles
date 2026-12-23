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
      ACTIVE_SESSION_DETAIL="loginctl session ${session_id} (${class}/${type}, ${state})"
      return 0
    fi
  done < <(loginctl list-sessions --no-legend --no-pager 2>/dev/null || true)

  # Check for connected Rex app clients attached to a session with at least one open window.
  if [[ -S /run/rex/server.sock ]]; then
    local clients_json client_id rex_session_id
    clients_json=$(REX_SERVER=/run/rex/server.sock rex --autostart=false client ls --json 2>/dev/null || true)
    if [[ -n "$clients_json" ]]; then
      while IFS=$'\t' read -r client_id rex_session_id; do
        [[ -z "$rex_session_id" ]] && continue
        if REX_SERVER=/run/rex/server.sock rex --autostart=false window ls -s "$rex_session_id" -q 2>/dev/null | grep -q .; then
          ACTIVE_SESSION_DETAIL="rex client ${client_id} attached to ${rex_session_id}"
          return 0
        fi
      done < <(
        jq -r '
          (.clients // [])[]
          | select(.info.kind == "app" and .connection_state == "connected")
          | .client_id as $cid
          | (.session_ids // [])[]
          | "\($cid)\t\(.)"
        ' <<<"$clients_json" 2>/dev/null || true
      )
    fi
  fi

  return 1
}

has_active_restic_connection() {
  ss -Htn state established "( sport = :${RESTIC_PORT} )" 2>/dev/null | grep -q .
}

schedule_suspend() {
  local reason="$1"
  ACTIVE_SESSION_DETAIL=""
  if has_interactive_session; then
    echo "Skipping suspend (${reason}): interactive session is active (${ACTIVE_SESSION_DETAIL})" >&2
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
