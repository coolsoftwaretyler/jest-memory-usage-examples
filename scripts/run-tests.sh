#!/bin/sh

# Memory limit configuration via MEMORY_LIMIT_MB environment variable:
#   - Not set or empty: no memory limit (but still monitor)
#   - "0" or "none": no memory limit (but still monitor)
#   - Any number: use that many MB as the limit
#
# Swap limit configuration via SWAP_LIMIT_MB environment variable:
#   - Not set or empty: unlimited swap (default)
#   - "0": disable swap entirely (will OOM instead of slowing down)
#   - Any number: limit swap to that many MB
#
# Memory limit type via MEMORY_LIMIT_TYPE environment variable:
#   - "hard" (default): use memory.max (OOM kill when exceeded)
#   - "soft": use memory.high (throttle when exceeded, no OOM)

CGROUP_MOUNT="/tmp/cgroup-test"

# Build jest command with optional maxWorkers
JEST_CMD="yarn test"
if [ -n "$MAX_WORKERS" ]; then
    JEST_CMD="$JEST_CMD --maxWorkers=$MAX_WORKERS"
    echo "Using maxWorkers=$MAX_WORKERS"
fi

# Determine if we should apply a memory limit
APPLY_LIMIT=false
if [ -n "$MEMORY_LIMIT_MB" ] && [ "$MEMORY_LIMIT_MB" != "0" ] && [ "$MEMORY_LIMIT_MB" != "none" ]; then
    APPLY_LIMIT=true
    MEMORY_LIMIT_BYTES=$((MEMORY_LIMIT_MB * 1024 * 1024))
    echo "=== Cgroup setup (${MEMORY_LIMIT_MB}MB limit) ==="
else
    echo "=== Cgroup setup (no memory limit, monitoring only) ==="
fi

# Mount a fresh cgroup2 filesystem
mkdir -p $CGROUP_MOUNT
mount -t cgroup2 none $CGROUP_MOUNT 2>&1

if [ -d "$CGROUP_MOUNT/." ] && [ -f "$CGROUP_MOUNT/cgroup.controllers" ]; then
    echo "Mounted cgroup2 at $CGROUP_MOUNT"
    echo "Available controllers: $(cat $CGROUP_MOUNT/cgroup.controllers)"

    # In cgroup v2, we can't enable controllers if processes are in the root cgroup
    # First, create a "init" cgroup to hold existing processes
    mkdir -p $CGROUP_MOUNT/init

    # Move all processes from root to init cgroup
    for pid in $(cat $CGROUP_MOUNT/cgroup.procs); do
        echo $pid > $CGROUP_MOUNT/init/cgroup.procs 2>/dev/null || true
    done
    echo "Moved existing processes to init cgroup"

    # Now enable memory controller in root subtree
    echo "+memory" > $CGROUP_MOUNT/cgroup.subtree_control
    echo "Enabled memory controller: $(cat $CGROUP_MOUNT/cgroup.subtree_control)"

    # Create our test-runner cgroup
    mkdir -p $CGROUP_MOUNT/test-runner

    # Set memory limit only if requested
    if [ "$APPLY_LIMIT" = "true" ]; then
        if [ "$MEMORY_LIMIT_TYPE" = "soft" ]; then
            # Soft limit (memory.high) - throttles processes, no OOM
            echo $MEMORY_LIMIT_BYTES > $CGROUP_MOUNT/test-runner/memory.high
            echo "Memory soft limit (memory.high) set to: $(cat $CGROUP_MOUNT/test-runner/memory.high) bytes (${MEMORY_LIMIT_MB}MB)"
            echo "  → Processes will be throttled when exceeding this limit, but won't be OOM killed"
        else
            # Hard limit (memory.max) - OOM kill when exceeded
            echo $MEMORY_LIMIT_BYTES > $CGROUP_MOUNT/test-runner/memory.max
            echo "Memory hard limit (memory.max) set to: $(cat $CGROUP_MOUNT/test-runner/memory.max) bytes (${MEMORY_LIMIT_MB}MB)"
            echo "  → Processes will be OOM killed when exceeding this limit"
        fi
    else
        echo "Memory limit: none (max available)"
    fi

    # Set swap limit if requested
    if [ -n "$SWAP_LIMIT_MB" ]; then
        if [ "$SWAP_LIMIT_MB" = "0" ]; then
            echo 0 > $CGROUP_MOUNT/test-runner/memory.swap.max
            echo "Swap limit: disabled (will OOM instead of swapping)"
        else
            SWAP_LIMIT_BYTES=$((SWAP_LIMIT_MB * 1024 * 1024))
            echo $SWAP_LIMIT_BYTES > $CGROUP_MOUNT/test-runner/memory.swap.max
            echo "Swap limit set to: $(cat $CGROUP_MOUNT/test-runner/memory.swap.max) bytes (${SWAP_LIMIT_MB}MB)"
        fi
    else
        echo "Swap limit: unlimited"
    fi

    # Move current shell to the test-runner cgroup
    echo $$ > $CGROUP_MOUNT/test-runner/cgroup.procs
    echo "Process $$ moved to memory-limited cgroup"

    # Start memory monitoring in background
    sh scripts/monitor-memory.sh "$CGROUP_MOUNT/test-runner" &
    MONITOR_PID=$!
    echo "Started memory monitor (PID $MONITOR_PID)"
    echo ""

    # Run tests, then show memory stats
    $JEST_CMD
    TEST_EXIT_CODE=$?

    # Stop monitor and show results
    kill $MONITOR_PID 2>/dev/null

    echo ""
    echo "=== Memory Pressure Analysis ==="
    if [ -f /tmp/memory-stats.log ]; then
        # Show key metrics
        echo ""
        echo "Key metrics from cgroup memory.stat:"
        echo "  - pgfault: Page faults (memory accesses to non-resident pages)"
        echo "  - pgmajfault: Major page faults (required disk I/O - indicates swapping)"
        echo "  - pgscan: Pages scanned by reclaim (kernel trying to free memory)"
        echo "  - pgsteal: Pages reclaimed (memory was taken away)"
        echo ""

        # Get first and last readings to show deltas
        FIRST_LINE=$(sed -n '2p' /tmp/memory-stats.log)
        LAST_LINE=$(tail -1 /tmp/memory-stats.log)

        echo "Initial stats: $FIRST_LINE"
        echo "Final stats:   $LAST_LINE"

        # Parse and show deltas
        FIRST_PGMAJFAULT=$(echo $FIRST_LINE | cut -d',' -f6)
        LAST_PGMAJFAULT=$(echo $LAST_LINE | cut -d',' -f6)
        FIRST_PGSCAN=$(echo $FIRST_LINE | cut -d',' -f7)
        LAST_PGSCAN=$(echo $LAST_LINE | cut -d',' -f7)
        FIRST_PGSTEAL=$(echo $FIRST_LINE | cut -d',' -f8)
        LAST_PGSTEAL=$(echo $LAST_LINE | cut -d',' -f8)

        echo ""
        echo "During test run:"
        echo "  Major page faults (disk I/O): $((LAST_PGMAJFAULT - FIRST_PGMAJFAULT))"
        echo "  Pages scanned for reclaim:    $((LAST_PGSCAN - FIRST_PGSCAN))"
        echo "  Pages stolen (reclaimed):     $((LAST_PGSTEAL - FIRST_PGSTEAL))"
        echo ""

        if [ $((LAST_PGMAJFAULT - FIRST_PGMAJFAULT)) -gt 0 ]; then
            echo "⚠️  Major page faults detected - disk I/O occurred due to memory pressure"
        fi
        if [ $((LAST_PGSCAN - FIRST_PGSCAN)) -gt 1000 ]; then
            echo "⚠️  High page scanning - kernel actively trying to reclaim memory"
        fi
    fi
    echo "=== End Analysis ==="

    exit $TEST_EXIT_CODE
else
    echo "Warning: Could not mount cgroup2 filesystem"
    echo "Tests will run without memory limit"
    echo ""
fi

# Run the tests (fallback path when cgroup setup fails)
exec $JEST_CMD
