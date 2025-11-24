# Jest Test Resources Demo

Sample repository to experiment with Jest memory usage. Check out the [Red Shift](https://shift.infinite.red/) blog post about it here: <not yet published>

## Usage

### Setup

You'll need to have [Docker](https://www.docker.com/) installed to run most of the tests.

Install dependencies and build the Docker image:

```sh
yarn
yarn docker:build
```

### Run default test set up

Run the test suite with no custom options. Should pass without any signs of memory pressure:

```sh
yarn docker:test
```

Should yield some output like:

```sh
$ docker run --privileged test-trial
=== Cgroup setup (no memory limit, monitoring only) ===
Mounted cgroup2 at /tmp/cgroup-test
Available controllers: cpuset cpu io memory hugetlb pids rdma
Moved existing processes to init cgroup
Enabled memory controller: memory
Memory limit: none (max available)
Swap limit: unlimited
Process 1 moved to memory-limited cgroup
Started memory monitor (PID 15)

yarn run v1.22.22
$ jest --logHeapUsage --verbose
PASS app/services/api/apiProblem.test.ts (68 MB heap size)
  ✓ handles connection errors (3 ms)
  ✓ handles network errors
  ✓ handles timeouts
  ✓ handles server errors
  ✓ handles unknown errors (1 ms)
  ✓ handles unauthorized errors
  ✓ handles forbidden errors
  ✓ handles not-found errors
  ✓ handles other client errors
  ✓ handles cancellation errors

PASS test/i18n.test.ts (110 MB heap size)
  i18n
    ✓ There are no missing keys (61 ms)

PASS app/utils/storage/storage.test.ts (144 MB heap size)
  MMKV Storage
    ✓ should be defined (2 ms)
    ✓ should have default keys (1 ms)
    ✓ should load data
    ✓ should save strings
    ✓ should save objects (1 ms)
    ✓ should save strings and objects
    ✓ should remove data
    ✓ should clear all data

PASS app/components/Text.test.tsx (229 MB heap size)
  Text
    ✓ should render the component (240 ms)

PASS app/components/DelayedContent.test.tsx (6.141 s, 272 MB heap size)
  DelayedContent
    ✓ should show content after delay (4241 ms)

Test Suites: 5 passed, 5 total
Tests:       21 passed, 21 total
Snapshots:   0 total
Time:        6.524 s
Ran all test suites.
Done in 7.06s.

=== Memory Pressure Analysis ===

Key metrics from cgroup memory.stat:
  - pgfault: Page faults (memory accesses to non-resident pages)
  - pgmajfault: Major page faults (required disk I/O - indicates swapping)
  - pgscan: Pages scanned by reclaim (kernel trying to free memory)
  - pgsteal: Pages reclaimed (memory was taken away)

Initial stats: 1763788496,2289664,max,0,1211,0,0,0,
Final stats:   1763788503,1825832960,max,0,1474259,0,0,0,

During test run:
  Major page faults (disk I/O): 0
  Pages scanned for reclaim:    0
  Pages stolen (reclaimed):     0

=== End Analysis ===
✨  Done in 7.53s.
```

### Run in a memory constrained environment

Runs the tests with a 200MB memory limit for the cgroup. The cgroup will quickly run out of available memory for those workers. We should expect to see slower tests and more signs of memory pressure:

```sh
yarn docker:test:constrained
```

Outputs something like:

```sh
$ docker run --privileged -e MEMORY_LIMIT_MB=200 test-trial
=== Cgroup setup (200MB limit) ===
Mounted cgroup2 at /tmp/cgroup-test
Available controllers: cpuset cpu io memory hugetlb pids rdma
Moved existing processes to init cgroup
Enabled memory controller: memory
Memory hard limit (memory.max) set to: 209715200 bytes (200MB)
  → Processes will be OOM killed when exceeding this limit
Swap limit: unlimited
Process 1 moved to memory-limited cgroup
Started memory monitor (PID 16)

yarn run v1.22.22
$ jest --logHeapUsage --verbose
PASS test/i18n.test.ts (51 MB heap size)
  i18n
    ✓ There are no missing keys (554 ms)

PASS app/services/api/apiProblem.test.ts (50 MB heap size)
  ✓ handles connection errors (11 ms)
  ✓ handles network errors
  ✓ handles timeouts
  ✓ handles server errors
  ✓ handles unknown errors (2 ms)
  ✓ handles unauthorized errors
  ✓ handles forbidden errors
  ✓ handles not-found errors (1 ms)
  ✓ handles other client errors
  ✓ handles cancellation errors

PASS app/utils/storage/storage.test.ts (11.23 s, 70 MB heap size)
  MMKV Storage
    ✓ should be defined (36 ms)
    ✓ should have default keys (5 ms)
    ✓ should load data (2 ms)
    ✓ should save strings (7 ms)
    ✓ should save objects (1 ms)
    ✓ should save strings and objects
    ✓ should remove data (1 ms)
    ✓ should clear all data

PASS app/components/Text.test.tsx (15.44 s, 93 MB heap size)
  Text
    ✓ should render the component (1516 ms)

FAIL app/components/DelayedContent.test.tsx (19.165 s, 75 MB heap size)
  DelayedContent
    ✕ should show content after delay (5045 ms)

  ● DelayedContent › should show content after delay

    thrown: "Exceeded timeout of 5000 ms for a test.
    Add a timeout value to this test to increase the timeout, if this is a long-running test. See https://jestjs.io/docs/api#testname-fn-timeout."

       5 |
       6 | describe("DelayedContent", () => {
    >  7 |   it("should show content after delay", async () => {
         |   ^
       8 |     const { findByText } = render(
       9 |       <ThemeProvider>
      10 |         <DelayedContent />

      at it (app/components/DelayedContent.test.tsx:7:3)
      at Object.describe (app/components/DelayedContent.test.tsx:6:1)

A worker process has failed to exit gracefully and has been force exited. This is likely caused by tests leaking due to improper teardown. Try running with --detectOpenHandles to find leaks. Active timers can also cause this, ensure that .unref() was called on them.
Test Suites: 1 failed, 4 passed, 5 total
Tests:       1 failed, 20 passed, 21 total
Snapshots:   0 total
Time:        20.282 s
Ran all test suites.
error Command failed with exit code 1.
info Visit https://yarnpkg.com/en/docs/cli/run for documentation about this command.

=== Memory Pressure Analysis ===

Key metrics from cgroup memory.stat:
  - pgfault: Page faults (memory accesses to non-resident pages)
  - pgmajfault: Major page faults (required disk I/O - indicates swapping)
  - pgscan: Pages scanned by reclaim (kernel trying to free memory)
  - pgsteal: Pages reclaimed (memory was taken away)

Initial stats: 1763789903,2621440,209715200,0,1098,0,0,0,
Final stats:   1763789923,207900672,209715200,537624576,4440521,699588,3263466,996031,

During test run:
  Major page faults (disk I/O): 699588
  Pages scanned for reclaim:    3263466
  Pages stolen (reclaimed):     996031

⚠️  Major page faults detected - disk I/O occurred due to memory pressure
⚠️  High page scanning - kernel actively trying to reclaim memory
=== End Analysis ===
error Command failed with exit code 1.
info Visit https://yarnpkg.com/en/docs/cli/run for documentation about this command.
```

### Run with max workers

We can run the tests with those same memory constraints and a `--maxWorkers=2` flag with:

```sh
yarn docker:test:constrained:workers
```

Which improves our test time, reduces failure rate, and eases up on memory pressure. See example output:

```sh
$ docker run --privileged -e MEMORY_LIMIT_MB=200 -e MAX_WORKERS=2 test-trial
Using maxWorkers=2
=== Cgroup setup (200MB limit) ===
Mounted cgroup2 at /tmp/cgroup-test
Available controllers: cpuset cpu io memory hugetlb pids rdma
Moved existing processes to init cgroup
Enabled memory controller: memory
Memory hard limit (memory.max) set to: 209715200 bytes (200MB)
  → Processes will be OOM killed when exceeding this limit
Swap limit: unlimited
Process 1 moved to memory-limited cgroup
Started memory monitor (PID 16)

yarn run v1.22.22
$ jest --logHeapUsage --verbose --maxWorkers=2
PASS app/services/api/apiProblem.test.ts (49 MB heap size)
  ✓ handles connection errors (3 ms)
  ✓ handles network errors
  ✓ handles timeouts
  ✓ handles server errors
  ✓ handles unknown errors
  ✓ handles unauthorized errors
  ✓ handles forbidden errors
  ✓ handles not-found errors
  ✓ handles other client errors (1 ms)
  ✓ handles cancellation errors

PASS test/i18n.test.ts (52 MB heap size)
  i18n
    ✓ There are no missing keys (72 ms)

PASS app/utils/storage/storage.test.ts (74 MB heap size)
  MMKV Storage
    ✓ should be defined (1 ms)
    ✓ should have default keys
    ✓ should load data (1 ms)
    ✓ should save strings
    ✓ should save objects
    ✓ should save strings and objects
    ✓ should remove data (1 ms)
    ✓ should clear all data

PASS app/components/Text.test.tsx (95 MB heap size)
  Text
    ✓ should render the component (746 ms)

PASS app/components/DelayedContent.test.tsx (6.091 s, 78 MB heap size)
  DelayedContent
    ✓ should show content after delay (4673 ms)

Test Suites: 5 passed, 5 total
Tests:       21 passed, 21 total
Snapshots:   0 total
Time:        8.299 s
Ran all test suites.
Done in 8.77s.

=== Memory Pressure Analysis ===

Key metrics from cgroup memory.stat:
  - pgfault: Page faults (memory accesses to non-resident pages)
  - pgmajfault: Major page faults (required disk I/O - indicates swapping)
  - pgscan: Pages scanned by reclaim (kernel trying to free memory)
  - pgsteal: Pages reclaimed (memory was taken away)

Initial stats: 1763790156,2170880,209715200,0,1027,0,0,0,
Final stats:   1763790164,207032320,209715200,312057856,1250595,58307,592051,139177,

During test run:
  Major page faults (disk I/O): 58307
  Pages scanned for reclaim:    592051
  Pages stolen (reclaimed):     139177

⚠️  Major page faults detected - disk I/O occurred due to memory pressure
⚠️  High page scanning - kernel actively trying to reclaim memory
=== End Analysis ===
✨  Done in 9.24s.
```

### Test with no swap

We can see similar timeout and memory pressure if we provide the cgroup with no swap memory, and switch its memory limit to a `memory.high` (simulating CI runners that provide no swap and use high memory warnings instead of hard limits). To run:

```sh
yarn docker:test:constrained:noswap
```

Sample output:

```sh
$ docker run --privileged -e MEMORY_LIMIT_MB=800 -e MEMORY_LIMIT_TYPE=soft -e SWAP_LIMIT_MB=0 test-trial
=== Cgroup setup (800MB limit) ===
Mounted cgroup2 at /tmp/cgroup-test
Available controllers: cpuset cpu io memory hugetlb pids rdma
Moved existing processes to init cgroup
Enabled memory controller: memory
Memory soft limit (memory.high) set to: 838860800 bytes (800MB)
  → Processes will be throttled when exceeding this limit, but won't be OOM killed
Swap limit: disabled (will OOM instead of swapping)
Process 1 moved to memory-limited cgroup
Started memory monitor (PID 16)

yarn run v1.22.22
$ jest --logHeapUsage --verbose
PASS test/i18n.test.ts (20.147 s, 56 MB heap size)
  i18n
    ✓ There are no missing keys (126 ms)

PASS app/services/api/apiProblem.test.ts (20.476 s, 88 MB heap size)
  ✓ handles connection errors (42 ms)
  ✓ handles network errors
  ✓ handles timeouts
  ✓ handles server errors
  ✓ handles unknown errors (1 ms)
  ✓ handles unauthorized errors
  ✓ handles forbidden errors
  ✓ handles not-found errors
  ✓ handles other client errors
  ✓ handles cancellation errors

PASS app/utils/storage/storage.test.ts (35.491 s, 69 MB heap size)
  MMKV Storage
    ✓ should be defined (3 ms)
    ✓ should have default keys (1 ms)
    ✓ should load data (80 ms)
    ✓ should save strings
    ✓ should save objects
    ✓ should save strings and objects (1 ms)
    ✓ should remove data
    ✓ should clear all data (1 ms)

PASS app/components/Text.test.tsx (41.744 s, 93 MB heap size)
  Text
    ✓ should render the component (1805 ms)

FAIL app/components/DelayedContent.test.tsx (44.971 s, 77 MB heap size)
  DelayedContent
    ✕ should show content after delay (5007 ms)

  ● DelayedContent › should show content after delay

    thrown: "Exceeded timeout of 5000 ms for a test.
    Add a timeout value to this test to increase the timeout, if this is a long-running test. See https://jestjs.io/docs/api#testname-fn-timeout."

       5 |
       6 | describe("DelayedContent", () => {
    >  7 |   it("should show content after delay", async () => {
         |   ^
       8 |     const { findByText } = render(
       9 |       <ThemeProvider>
      10 |         <DelayedContent />

      at it (app/components/DelayedContent.test.tsx:7:3)
      at Object.describe (app/components/DelayedContent.test.tsx:6:1)

A worker process has failed to exit gracefully and has been force exited. This is likely caused by tests leaking due to improper teardown. Try running with --detectOpenHandles to find leaks. Active timers can also cause this, ensure that .unref() was called on them.
Test Suites: 1 failed, 4 passed, 5 total
Tests:       1 failed, 20 passed, 21 total
Snapshots:   0 total
Time:        45.847 s
Ran all test suites.
error Command failed with exit code 1.
info Visit https://yarnpkg.com/en/docs/cli/run for documentation about this command.

=== Memory Pressure Analysis ===

Key metrics from cgroup memory.stat:
  - pgfault: Page faults (memory accesses to non-resident pages)
  - pgmajfault: Major page faults (required disk I/O - indicates swapping)
  - pgscan: Pages scanned by reclaim (kernel trying to free memory)
  - pgsteal: Pages reclaimed (memory was taken away)

Initial stats: 1763790480,2273280,max,0,1138,0,0,0,
Final stats:   1763790526,275324928,max,0,1243867,0,16485407,3847,

During test run:
  Major page faults (disk I/O): 0
  Pages scanned for reclaim:    16485407
  Pages stolen (reclaimed):     3847

⚠️  High page scanning - kernel actively trying to reclaim memory
=== End Analysis ===
error Command failed with exit code 1.
info Visit https://yarnpkg.com/en/docs/cli/run for documentation about this command.
```

### Fix no swap scenario with maxWorkers

And finally, we can run the 0 swap, `memory.high` scenario with `maxWorkers` as well:

```sh
yarn docker:test:constrained:noswap:workers
```

Gives us another improved run:

```sh
$ docker run --privileged -e MEMORY_LIMIT_MB=800 -e MEMORY_LIMIT_TYPE=soft -e SWAP_LIMIT_MB=0 -e MAX_WORKERS=2 test-trial
Using maxWorkers=2
=== Cgroup setup (800MB limit) ===
Mounted cgroup2 at /tmp/cgroup-test
Available controllers: cpuset cpu io memory hugetlb pids rdma
Moved existing processes to init cgroup
Enabled memory controller: memory
Memory soft limit (memory.high) set to: 838860800 bytes (800MB)
  → Processes will be throttled when exceeding this limit, but won't be OOM killed
Swap limit: disabled (will OOM instead of swapping)
Process 1 moved to memory-limited cgroup
Started memory monitor (PID 16)

yarn run v1.22.22
$ jest --logHeapUsage --verbose --maxWorkers=2
PASS app/services/api/apiProblem.test.ts (81 MB heap size)
  ✓ handles connection errors (2 ms)
  ✓ handles network errors
  ✓ handles timeouts
  ✓ handles server errors
  ✓ handles unknown errors (1 ms)
  ✓ handles unauthorized errors
  ✓ handles forbidden errors
  ✓ handles not-found errors
  ✓ handles other client errors
  ✓ handles cancellation errors (1 ms)

PASS test/i18n.test.ts (93 MB heap size)
  i18n
    ✓ There are no missing keys (59 ms)

PASS app/utils/storage/storage.test.ts (105 MB heap size)
  MMKV Storage
    ✓ should be defined (1 ms)
    ✓ should have default keys
    ✓ should load data
    ✓ should save strings (1 ms)
    ✓ should save objects
    ✓ should save strings and objects
    ✓ should remove data
    ✓ should clear all data

PASS app/components/Text.test.tsx (104 MB heap size)
  Text
    ✓ should render the component (223 ms)

PASS app/components/DelayedContent.test.tsx (77 MB heap size)
  DelayedContent
    ✓ should show content after delay (4256 ms)

Test Suites: 5 passed, 5 total
Tests:       21 passed, 21 total
Snapshots:   0 total
Time:        6.422 s
Ran all test suites.
Done in 7.03s.

=== Memory Pressure Analysis ===

Key metrics from cgroup memory.stat:
  - pgfault: Page faults (memory accesses to non-resident pages)
  - pgmajfault: Major page faults (required disk I/O - indicates swapping)
  - pgscan: Pages scanned by reclaim (kernel trying to free memory)
  - pgsteal: Pages reclaimed (memory was taken away)

Initial stats: 1763791735,2949120,max,0,1215,0,0,0
Final stats:   1763791742,190083072,max,0,687336,0,0,0

During test run:
  Major page faults (disk I/O): 0
  Pages scanned for reclaim:    0
  Pages stolen (reclaimed):     0

=== End Analysis ===
✨  Done in 7.47s.
```

## Summary

  | Scenario                                 | Time | Major Page Faults | Page Scans | Result    |
  |------------------------------------------|------|-------------------|------------|-----------|
  | Unconstrained                            | 7s   | 0                 | 0          | ✅ Pass    |
  | 200MB limit                              | 20s  | 699,588           | 3,263,466  | ❌ Timeout |
  | 200MB + maxWorkers=2                     | 8s   | 58,307            | 592,051    | ✅ Pass    |
  | 800MB soft limit, no swap                | 46s  | 0                 | 16,485,407 | ❌ Timeout |
  | 800MB soft limit, no swap + maxWorkers=2 | 7s   | 0                 | 0          | ✅ Pass    |

