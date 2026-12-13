#!/usr/bin/env bats
# Unit tests for the alert state machine in scripts/lib/alerting.sh.
# Time is simulated by overriding now_epoch() with FAKE_NOW.
#
# Each @test runs in its own subshell by design, so changing FAKE_NOW inside
# a test is meant to stay local to it:
# shellcheck disable=SC2030,SC2031

# 'run !' (assert a command fails) needs bats >= 1.5.
bats_require_minimum_version 1.5.0

setup() {
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    # shellcheck source=SCRIPTDIR/../../scripts/lib/metrics.sh
    source "$ROOT/scripts/lib/metrics.sh"
    # shellcheck source=SCRIPTDIR/../../scripts/lib/alerting.sh
    source "$ROOT/scripts/lib/alerting.sh"
    export STATE_DIR="$BATS_TEST_TMPDIR"
    export ALERT_COOLDOWN_MINUTES=30
    FAKE_NOW=1000000
    # shellcheck disable=SC2329  # called indirectly by evaluate_alert
    now_epoch() { echo "$FAKE_NOW"; }
}

@test "below threshold and no previous alert: nothing to do" {
    run evaluate_alert cpu 50 80
    [ "$output" = "none" ]
}

@test "first breach fires" {
    run evaluate_alert cpu 95 80
    [ "$output" = "fire" ]
}

@test "still above threshold within the cooldown is suppressed" {
    mark_firing cpu
    FAKE_NOW=$((FAKE_NOW + 29 * 60))
    run evaluate_alert cpu 95 80
    [ "$output" = "none" ]
}

@test "still above threshold after the cooldown sends a reminder" {
    mark_firing cpu
    FAKE_NOW=$((FAKE_NOW + 30 * 60))
    run evaluate_alert cpu 95 80
    [ "$output" = "remind" ]
}

@test "back below threshold resolves a firing alert" {
    mark_firing cpu
    run evaluate_alert cpu 10 80
    [ "$output" = "resolve" ]
}

@test "mark_resolved clears the state so the next breach fires again" {
    mark_firing cpu
    mark_resolved cpu
    run evaluate_alert cpu 95 80
    [ "$output" = "fire" ]
}

@test "metrics have independent state" {
    mark_firing cpu
    run evaluate_alert disk 95 80
    [ "$output" = "fire" ]
}

@test "telegram is disabled unless both token and chat id are set" {
    unset TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID
    run ! telegram_enabled
    export TELEGRAM_BOT_TOKEN=x
    run ! telegram_enabled
    export TELEGRAM_CHAT_ID=1
    telegram_enabled
}
