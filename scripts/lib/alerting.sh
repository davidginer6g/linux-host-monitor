# shellcheck shell=bash
# Alert state machine and Telegram delivery. Sourced by monitor.sh and tests.
#
# Each metric is either OK (no state file) or FIRING (a state file holding
# the epoch of the last notification). Transitions:
#
#   OK      + value > threshold                     -> fire
#   FIRING  + value > threshold + cooldown elapsed  -> remind
#   FIRING  + value > threshold + within cooldown   -> none (suppressed)
#   FIRING  + value <= threshold                    -> resolve
#   OK      + value <= threshold                    -> none
#
# The state file is only written after a notification is handled, so a
# failed delivery is retried on the next run.

# Requires: STATE_DIR, ALERT_COOLDOWN_MINUTES and exceeds() from metrics.sh.

# Overridable in tests to simulate the passage of time.
now_epoch() { date +%s; }

state_file() { printf '%s/%s.firing\n' "$STATE_DIR" "$1"; }

# Args: metric value threshold. Prints: fire | remind | resolve | none
evaluate_alert() {
    local metric=$1 value=$2 threshold=$3
    local file last now
    file=$(state_file "$metric")

    if exceeds "$value" "$threshold"; then
        if [[ ! -f $file ]]; then
            echo fire
            return
        fi
        last=$(<"$file")
        now=$(now_epoch)
        if (( now - last >= ALERT_COOLDOWN_MINUTES * 60 )); then
            echo remind
        else
            echo none
        fi
    elif [[ -f $file ]]; then
        echo resolve
    else
        echo none
    fi
}

mark_firing() { now_epoch > "$(state_file "$1")"; }
mark_resolved() { rm -f -- "$(state_file "$1")"; }

telegram_enabled() {
    [[ -n ${TELEGRAM_BOT_TOKEN:-} && -n ${TELEGRAM_CHAT_ID:-} ]]
}

# Send a text message. The URL (which embeds the bot token) is passed to
# curl through stdin with --config, so the token never appears in the
# process list (ps) the way a command-line argument would.
send_telegram() {
    local text=$1
    printf 'url = "%s/bot%s/sendMessage"\n' \
        "${TELEGRAM_API_URL:-https://api.telegram.org}" "$TELEGRAM_BOT_TOKEN" |
        curl --silent --show-error --fail --max-time 10 --config - \
            --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
            --data-urlencode "text=${text}" \
            --output /dev/null
}
