#!/bin/sh

# Monitor memory metrics during test execution
# This script runs in the background and logs memory stats every second

CGROUP_PATH="$1"
LOG_FILE="/tmp/memory-stats.log"

echo "timestamp_ms,memory_current,memory_limit,memory_swap_current,pgfault,pgmajfault,pgscan,pgsteal" > $LOG_FILE

while true; do
    TIMESTAMP=$(date +%s%3N)

    if [ -d "$CGROUP_PATH" ]; then
        # Current memory usage
        MEMORY_CURRENT=$(cat $CGROUP_PATH/memory.current 2>/dev/null || echo "0")
        MEMORY_LIMIT=$(cat $CGROUP_PATH/memory.max 2>/dev/null || echo "0")

        # Swap usage (if available)
        SWAP_CURRENT=$(cat $CGROUP_PATH/memory.swap.current 2>/dev/null || echo "0")

        # Memory stats - these tell us about memory pressure
        if [ -f "$CGROUP_PATH/memory.stat" ]; then
            PGFAULT=$(grep "^pgfault " $CGROUP_PATH/memory.stat | awk '{print $2}')
            PGMAJFAULT=$(grep "^pgmajfault " $CGROUP_PATH/memory.stat | awk '{print $2}')
            PGSCAN=$(grep "^pgscan " $CGROUP_PATH/memory.stat | awk '{print $2}')
            PGSTEAL=$(grep "^pgsteal " $CGROUP_PATH/memory.stat | awk '{print $2}')
        else
            PGFAULT=0
            PGMAJFAULT=0
            PGSCAN=0
            PGSTEAL=0
        fi

        echo "$TIMESTAMP,$MEMORY_CURRENT,$MEMORY_LIMIT,$SWAP_CURRENT,$PGFAULT,$PGMAJFAULT,$PGSCAN,$PGSTEAL" >> $LOG_FILE
    fi

    sleep 1
done
