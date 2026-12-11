#!/usr/bin/env bats
# monitor.sh must refuse to run with missing or invalid configuration,
# before touching the database.

setup() {
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    MONITOR="$ROOT/scripts/monitor.sh"
    export STATE_DIR="$BATS_TEST_TMPDIR"
    unset DB_PASSWORD CPU_THRESHOLD RETENTION_DAYS
}

@test "fails with a clear message when DB_PASSWORD is missing" {
    run "$MONITOR"
    [ "$status" -ne 0 ]
    [[ "$output" == *"DB_PASSWORD is required"* ]]
}

@test "rejects a non-numeric threshold" {
    DB_PASSWORD=x CPU_THRESHOLD=high run "$MONITOR"
    [ "$status" -eq 1 ]
    [[ "$output" == *"CPU_THRESHOLD must be a number"* ]]
}

@test "rejects RETENTION_DAYS=0" {
    DB_PASSWORD=x RETENTION_DAYS=0 run "$MONITOR"
    [ "$status" -eq 1 ]
    [[ "$output" == *"RETENTION_DAYS must be a positive integer"* ]]
}
