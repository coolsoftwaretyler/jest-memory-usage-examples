# Jest Test Resources Demo

When I was a kid, I spent a lot of time across the street at my grandparents’ house. I remember my grandfather picking apples from the tree and slicing them up with his pocket knife, or showing me how the tools in his workshop worked (although I didn't grow up to become particularly handy). There were also quieter, more mundane moments: watching him pour Frosted Flakes into a bowl at breakfast, later singing along with Tony the Tiger during basketball game commercials. Those little routines stuck with me. I have a fondness for Frosted Flakes.

But not all flakes are charming. In fact, I find one kind of flake to be quite sinister: flaky tests. These are automated tests that sometimes pass, sometimes fail, even when nothing in the code has changed. In React Native, we usually think of flaky tests as a problem for end-to-end suites. Running emulators and simulators in the cloud introduce variability and make it hard to run fully deterministic test cases.

But your Jest unit tests can be flaky as well. And those kinds of flakes are even more frustrating to me. Jest tests are supposed to be fast, simple, and extremely reliable: they just run in Node. How can these simple tests flake out on us? After a frustrating two weeks wrestling with this myself, I’ve found a common culprit: Jest’s default parallelization settings aggressively consume machine resources. When your test runner grabs as much memory as possible, it can cause nondeterministic slowdowns. Under certain conditions, tests with timeout-based assertions may begin to exhibit flaky behavior.

> TL;DR: if you're wrestling with flaky Jest tests in CI/CD, you may be able to solve them by adding `--maxWorkers='50%'` to your Jest command. It will reduce memory pressure on the machine, and potentially speed up your tests even though it spawns fewer parallel workers.

We usually consider parallelization an easy performance win. If you isolate your test files well enough, they can be run at the same time as one another in parallel processes. Splitting the workload usually means you can reduce your overall test runtime. That's true when your test suite is small, medium-sized, or if you have ample resources on the machine running the tests. But Jest runners seem to use as much memory as they can. So the more workers you spawn, the more memory they'll allocate. And if your machine starts to run out of available memory, the operating system will kick into [memory reclaim mode](https://stackoverflow.com/questions/42358745/what-is-memory-reclaim-in-linux). In that mode, it will either drop [pages in RAM](https://en.wikipedia.org/wiki/Page_(computer_memory)) into [swap memory](https://serverfault.com/questions/48486/what-is-swap-memory), or it may just throttle the process and reclaim memory if it doesn't have swap available.

Depending on how you write your Jest tests, this slowdown in performance might turn into test failures like this one:

```sh
FAIL app/components/DelayedContent.test.tsx (31.954 s, 87 MB heap size)
  DelayedContent
    ✕ should show content after delay (5059 ms)

  ● DelayedContent › should show content after delay

    thrown: "Exceeded timeout of 5000 ms for a test.
    Add a timeout value to this test to increase the timeout, if this is a long-running test. See https://jestjs.io/docs/api#testname-fn-timeout."
```

This could happen if you've got some test like this:

```tsx
import { render } from "@testing-library/react-native"

import { DelayedContent } from "./DelayedContent"
import { ThemeProvider } from "../theme/context"

describe("DelayedContent", () => {
  it("should show content after delay", async () => {
    const { findByText } = render(
      <ThemeProvider>
        <DelayedContent />
      </ThemeProvider>,
    )

    // Component shows "Content loaded!" after 4 seconds
    // findByText default timeout is 5 seconds (1 second margin)
    // Under memory pressure, the timer + React updates take longer
    // causing this to timeout and fail
    const content = await findByText("Content loaded!", {}, { timeout: 5000 })
    expect(content).toBeDefined()
  })
})
```

Where the component under test does something like this:

```ts
import { useEffect, useState } from "react"
import { View } from "react-native"

import { Text } from "./Text"

export function DelayedContent() {
  const [showContent, setShowContent] = useState(false)

  useEffect(() => {
    const timer = setTimeout(() => {
      setShowContent(true)
    }, 4000) // 4 second delay
    return () => clearTimeout(timer)
  }, [])

  return (
    <View>
      <Text>Loading...</Text>
      {showContent && <Text>Content loaded!</Text>}
    </View>
  )
}
```

This is a contrived example to illustrate the point. `DelayedContent` shows a `Content Loaded!` string after 4 seconds. But in JavaScript, [setTimeout only sets a minimum amount of time before running a function, not a guaranteed amount of time](https://developer.mozilla.org/en-US/docs/Web/API/Window/setTimeout#specifications:~:text=LATE%20TIMEOUTS,terminated.%20For%20example%3A). So if your JavaScript process is slowing down, and the `setTimeout` takes longer than 4 seconds, and then longer than your test assertion timeout, your test will fail.

Moreover, the test will only fail in this mode *if the underlying system conditions cause it to*, which are going to be non-deterministic based on any number of factors.

As mentioned before - we can work around these failure conditions by enforcing a maximum worker limit for Jest, and preventing the operating system from slowing down while low memory gets managed. The `--maxWorkers` flag helps us here, and if you set it to `'50%'`, it will use half as many workers as there are CPU cores on the system.

This is a known issue and workaround with Jest. Others have written about it before:

1. [Ivan Tanev wrote about it for Dev.to in 2021](https://dev.to/vantanev/make-your-jest-tests-up-to-20-faster-by-changing-a-single-setting-i36)
1. [Vikram Gupta wrote about it for Adobe in 2022](https://medium.com/adobetech/improve-jest-runner-performance-a8f56708ba94)
1. [And you'll see people on GitHub issues mentioning this flag as a fix for poorly performing tests](https://github.com/search?q=repo%3Ajestjs%2Fjest+maxWorkers&type=issues)

## Digging deeper

Ok, so we know the "one weird trick to fix Jest flakes in CI/CD", but a magic setting is not a satisfactory answer to me. I want to understand the behavior more thoroughly. Here are some questions I still had:

1. Can I reliably reproduce this scenario to prove the hypothesis that more workers == flakier tests?
2. What's *actually* happening in the operating system in these conditions? Can we measure it outside of Jest?
3. What about machines with no swap memory? In these scenarios, I haven't observed out of memory errors, but I have observed flakes. So what else causes these flakes?

We can use Docker to answer these questions and really get into the heart of the matter. Take a look at [this repository](). This is an [Ignited React Native app](https://github.com/infinitered/ignite), which includes a test suite built with [Jest](https://jestjs.io/) and [React Native Testing Library](https://github.com/callstack/react-native-testing-library) - a fairly common set up for React Native and Expo applications.

I've created our theoretical component: `DelayedContent`, which again looks like this:

```tsx
import { useEffect, useState } from "react"
import { View } from "react-native"

import { Text } from "./Text"

export function DelayedContent() {
  const [showContent, setShowContent] = useState(false)

  useEffect(() => {
    const timer = setTimeout(() => {
      setShowContent(true)
    }, 4000) // 4 second delay
    return () => clearTimeout(timer)
  }, [])

  return (
    <View>
      <Text>Loading...</Text>
      {showContent && <Text>Content loaded!</Text>}
    </View>
  )
}
```

And a corresponding test:

```tsx
import { render } from "@testing-library/react-native"

import { DelayedContent } from "./DelayedContent"
import { ThemeProvider } from "../theme/context"

describe("DelayedContent", () => {
  it("should show content after delay", async () => {
    const { findByText } = render(
      <ThemeProvider>
        <DelayedContent />
      </ThemeProvider>,
    )

    // Component shows "Content loaded!" after 4 seconds
    // findByText default timeout is 5 seconds (1 second margin)
    // Under memory pressure, the timer + React updates take longer
    // causing this to timeout and fail
    const content = await findByText("Content loaded!", {}, { timeout: 5000 })
    expect(content).toBeDefined()
  })
})
```

I've also included a `DockerFile` that creates an Alpine-based Node image, will run our tests under different conditions, along with diagnostic scripts. So here's how it works.


> If you want to reproduce these test results yourself and fiddle with settings, you can [check out the repository](). It requires a bit of familiarity with Docker. If that's not your bag, read on for my own experimental results.

So first, we can install all the dependencies with `yarn`:

```sh
yarn
```

And then build the docker image with:

```sh
yarn docker:build
```

Which will pull down the `node:24-alpine` image, copy the working directory into the container, and then set up commands to run the test and monitor memory usage in the background.

### Just run the test

As a baseline, we can just run the Jest command in the Docker container. If you run:

```sh
yarn docker:test
```

The script will:

1. Set up a [control group, or cgroup](https://en.wikipedia.org/wiki/Cgroups) for us to control resource limits on the test command.
2. Set up the command to run, just `yarn test`, which calls `jest` with `--verbose` and `--logHeapUsage` so we can compare timing information and see memory usage for our test files.
3. Provide the cgroup with *no* memory constraints
4. Start the `scripts/monitor-memory.sh` script in the background, which polls statistics about memory usage on the [memory.stat file for the cgroup](https://docs.kernel.org/admin-guide/cgroup-v2.html#:~:text=the%20local%20events.-,memory.stat,-A%20read%2Donly)
5. Finally, it will run the Jest command we set up earlier in the script.

We check the total number of [page faults](https://en.wikipedia.org/wiki/Page_fault), which are fairly routine and just require some operating system bookkeeping. It indicates some overhead, but not any major slow downs.

More importantly, we check for [major page faults](https://en.wikipedia.org/wiki/Page_fault#:~:text=for%20other%20programs.-,Major%20page%20fault,-%5Bedit%5D), which usually indicate the OS had to read a page from swap memory or some other slower mechanism. Major page faults are likely to cause real slowdowns.

We also check for [page scans](https://docs.kernel.org/admin-guide/cgroup-v2.html#:~:text=out%20of%20memory-,pgscan%20(npn),-Amount%20of%20scanned), which can be indicative of memory usage overall. Page scans tend to go up when a system is attempting to reclaim memory.

Even more interesting here is [page steal](https://docs.kernel.org/admin-guide/cgroup-v2.html#:~:text=inactive%20LRU%20list)-,pgsteal,-(npn)), which actually gives us a count of how many pages in memory were reclaimed by the system. 

Here's what one run of that looks like for me:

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

Under normal conditions, our tests run in about 8 seconds, and don't log any signs of memory pressure.

### Run in a memory constrained environment

We can apply a memory limit to our control group with the `MEMORY_LIMIT_MB` flag. We have a convenience script that will set a limit of 200MB, which is roughly in the middle of our test files' memory usage from the prior run. Jest will run as many workers as it can, but the cgroup will quickly run out of available memory for those workers. We should expect to see slower tests and more signs of memory pressure in `memory.stat`.

Running `yarn docker:test:constrained` gives me this output:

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

You'll notice our tests take almost 2.5x as long to run, and we experienced a timeout error in the `DelayedContent` component test. We also have evidence of memory pressure coming from `memory.stat.` This is evidence of our original hypothesis: Jest performance degrades in memory constrained environments, and may cause timeout errors for some tests.

### Set max workers

Now let's see if we can observe how `--maxWorkers` improves the state of things. Again, we have a convenience script to run with `--maxWorkers=2`, along with the same 200MB memory limit:

```sh
docker:test:constrained:workers
```

This gives me:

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

The tests are running closer to our original time frame, and they are more likely to pass. We do see some memory pressure, but we have almost an order of magnitude fewer page faults.

If you run this yourself, you may find that this command experiences timeout failures from time to time. In my own experimentation, I found it to be more reliable than the prior command, but still able to timeout. Try adjusting the maxWorkers, or adjusting memory limits, and you'll quickly get a feel for how these variables interact with the results. Overall, `maxWorkers` can be effective at preventing memory pressure issues, but it's a balancing act.

## Run it with no swap

Ok, but what about CI machines that have no swap? Some CI services don't provide any kind of storage volume for the OS to swap into.

You can see that scenario with `yarn docker:test:constrained:noswap`, which does the following:

1. Sets a slightly higher memory limit to 800MB: we want some headroom to theoretically run all our tests correctly, but a low enough value that we'll come close to it and kick on memory-reclaiming actions from the operating system, which we enable using;
2. Instead of actually setting the limit with `memory.max`, we use `memory.high`, which will [throttle memory, rather than killing it with OOM](https://docs.kernel.org/admin-guide/cgroup-v2.html#:~:text=%E2%80%9Cmemory.high%E2%80%9D%20is,terminating%20the%20workload.) when we get close to the limit.
3. We also set the swap memory limit to `0` bytes to prove that it's not *exclusively* swap memory that's slow, but any memory limit on the underlying system can have negative effects on your Jest test stability.

A test run of this yields:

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

You'll see here that we never experience major page faults, so we don't actually swap. But the page scanning is *also an order of magnitude higher* than what we saw in the original memory constrained environment. And our test suite now takes almost 6x as long as it originally did, which triggers our timeout error.

### Fix it with maxWorkers (again)

In cases of CI without swap, we can still experience slowdowns that trigger timeout errors, even if we don't see true out of memory errors. Again, this can be remedied with `--maxWorkers`. Running the command with `--maxWorkers=2` gives us this result:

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

That's quite a lot of shell output to read through, here's what we see in a more condensed view:

  | Scenario                                 | Time | Major Page Faults | Page Scans | Result    |
  |------------------------------------------|------|-------------------|------------|-----------|
  | Unconstrained                            | 7s   | 0                 | 0          | ✅ Pass    |
  | 200MB limit                              | 20s  | 699,588           | 3,263,466  | ❌ Timeout |
  | 200MB + maxWorkers=2                     | 8s   | 58,307            | 592,051    | ✅ Pass    |
  | 800MB soft limit, no swap                | 46s  | 0                 | 16,485,407 | ❌ Timeout |
  | 800MB soft limit, no swap + maxWorkers=2 | 7s   | 0                 | 0          | ✅ Pass    |


And there you have it: Jest is a bit too greedy for its own good. If you want to run a lot of Jest tests in your testing suite, you'll want to either over-provision your machines, fine-tune your `maxWorkers`, or find a balance between those approaches. Even in the worst case scenario: a memory-constrained environment with no swap available, reducing your parallelism can speed up your tests and reduce flakes. I've had success setting this flag to `--maxWorkers='50%'`, but the best value for you will require some experimenting of your own. Hopefully the experimental design of this blog gives you a framework to run useful benchmarks.

I think it's unfortunate that this problem rears its head when your test suite grows larger. It's almost like a punishment for practicing good test coverage. And truthfully, it's not always easy to diagnose the problem or understand the solution. But I hope this article helps you out a bit.