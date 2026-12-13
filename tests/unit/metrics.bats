#!/usr/bin/env bats
# Unit tests for scripts/lib/metrics.sh using fake /proc files.
#
# Fixture values are chosen so results can be checked by hand:
#   stat:    user=100 nice=0 system=100 idle=700 iowait=100 guest=50
#            -> idle = 700+100 = 800, total = 1000 (guest NOT added again)
#   meminfo: MemTotal=1000000, MemAvailable=250000 -> 75.00 % used

# 'run !' (assert a command fails) needs bats >= 1.5.
bats_require_minimum_version 1.5.0

setup() {
    export LC_ALL=C
    ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
    export PROC_DIR="$ROOT/tests/fixtures/proc"
    # shellcheck source=SCRIPTDIR/../../scripts/lib/metrics.sh
    source "$ROOT/scripts/lib/metrics.sh"
}

@test "read_cpu_times sums the first eight fields and counts iowait as idle" {
    run read_cpu_times
    [ "$status" -eq 0 ]
    [ "$output" = "800 1000" ]
}

@test "read_cpu_times fails when there is no aggregate cpu line" {
    PROC_DIR="$BATS_TEST_TMPDIR"
    echo "intr 1" > "$PROC_DIR/stat"
    run read_cpu_times
    [ "$status" -ne 0 ]
}

@test "cpu_pct_from_samples computes busy time over elapsed time" {
    # elapsed 1000 jiffies, 900 of them idle -> 10 % busy
    run cpu_pct_from_samples 800 1000 1700 2000
    [ "$output" = "10.00" ]
}

@test "cpu_pct_from_samples returns 0 when no time elapsed" {
    run cpu_pct_from_samples 800 1000 800 1000
    [ "$output" = "0.00" ]
}

@test "memory_usage_pct uses MemAvailable, not MemFree" {
    # With MemFree it would wrongly report 90 %.
    run memory_usage_pct
    [ "$output" = "75.00" ]
}

@test "memory_usage_pct fails if MemAvailable is missing" {
    PROC_DIR="$BATS_TEST_TMPDIR"
    echo "MemTotal: 1000 kB" > "$PROC_DIR/meminfo"
    run memory_usage_pct
    [ "$status" -ne 0 ]
}

@test "disk_usage_pct returns a percentage with two decimals" {
    run disk_usage_pct
    [ "$status" -eq 0 ]
    [[ "$output" =~ ^[0-9]{1,3}\.[0-9]{2}$ ]]
}

@test "exceeds compares decimals correctly" {
    exceeds 80.01 80
    run ! exceeds 80 80
    run ! exceeds 9.5 10
    exceeds 100 99.99
}
