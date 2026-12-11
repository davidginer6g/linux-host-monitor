# shellcheck shell=bash
# Metric collection helpers. Sourced by monitor.sh and by the unit tests.
#
# Every reader takes its input from PROC_DIR (default /proc) so tests can
# point it at fixture files instead of the real kernel interfaces.

PROC_DIR="${PROC_DIR:-/proc}"

# Print "<idle> <total>" CPU jiffies from the aggregate "cpu" line of
# /proc/stat. Fields: user nice system idle iowait irq softirq steal guest
# guest_nice. guest/guest_nice are already counted inside user/nice, so
# only the first eight are summed. iowait counts as idle time.
read_cpu_times() {
    awk '$1 == "cpu" {
        idle = $5 + $6
        total = 0
        for (i = 2; i <= 9; i++) total += $i
        print idle, total
        found = 1
        exit
    }
    END { if (!found) exit 1 }' "$PROC_DIR/stat"
}

# CPU usage between two samples: busy time / elapsed time.
# Args: idle1 total1 idle2 total2. Prints a percentage with two decimals.
cpu_pct_from_samples() {
    awk -v i1="$1" -v t1="$2" -v i2="$3" -v t2="$4" 'BEGIN {
        dt = t2 - t1
        if (dt <= 0) { print "0.00"; exit }
        printf "%.2f\n", 100 * (dt - (i2 - i1)) / dt
    }'
}

# Sample /proc/stat twice, CPU_SAMPLE_SECONDS apart (default 1).
cpu_usage_pct() {
    local idle1 total1 idle2 total2
    read -r idle1 total1 < <(read_cpu_times)
    sleep "${CPU_SAMPLE_SECONDS:-1}"
    read -r idle2 total2 < <(read_cpu_times)
    cpu_pct_from_samples "$idle1" "$total1" "$idle2" "$total2"
}

# Memory in use = MemTotal - MemAvailable. MemAvailable is the kernel's
# estimate of memory that can be given to new programs without swapping,
# including reclaimable page cache, which "used" in older tools ignores.
memory_usage_pct() {
    awk '
        $1 == "MemTotal:"     { total = $2 }
        $1 == "MemAvailable:" { avail = $2 }
        END {
            if (total == "" || avail == "") exit 1
            printf "%.2f\n", 100 * (total - avail) / total
        }' "$PROC_DIR/meminfo"
}

# Used space of the filesystem holding DISK_PATH (default /), in percent.
disk_usage_pct() {
    local pct
    pct=$(df --output=pcent "${DISK_PATH:-/}" | tail -n 1 | tr -d ' %')
    printf '%.2f\n' "$pct"
}

# Exit 0 if value > threshold (decimal-safe, no bc needed).
exceeds() {
    awk -v v="$1" -v t="$2" 'BEGIN { exit !(v > t) }'
}
