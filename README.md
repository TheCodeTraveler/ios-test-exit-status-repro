# iOS simulator: a crashed test app passes, and `dotnet run` returns 0 for failed tests

On an iOS simulator, `dotnet test` says `Passed!` and returns 0 when the test app crashes or exits after at least one test passed, and `dotnet run` returns 0 even when tests fail.
The launcher starts the app with `xcrun simctl launch --console`, which returns 0 however the app ends.

Issue: (link follows)

## Run it

With .NET SDK 11.0.100, workload set 11.0.101.1 (`dotnet workload install ios`), Xcode 27.2 and a booted iOS 27.2 simulator:

```bash
./repro.sh bug <simulator id>
```

Or one case by hand:

```bash
dotnet test --device <simulator id> -p:Scenario=Crash
```

**Expected:** not 0, and a message that the app ended early.

**Actual:** `Test run summary: Passed!`, `total: 1`, exit code 0. The test after the crash never ran.

| Command | The app ends with | Expected | Actual |
| --- | --- | --- | --- |
| `dotnet test -p:Scenario=Crash` | signal 6 | not 0 | 0, `Passed!` |
| `dotnet test -p:Scenario=Exit` | exit code 3 | not 0 | 0, `Passed!` |
| `dotnet run -p:Scenario=Fail` | exit code 2 | 2 | 0 |
| `dotnet run -p:Scenario=Crash` | signal 6 | not 0 | 0 |

## What is here

- `Repro.csproj`, `Main.cs`, `Info.plist`: `dotnet new iostest`, unchanged but for one line in the project that picks the tests.
- `Test1.cs`: one passing test, then a crash or an exit, then a failing test.
- `app-exit-status.py`: starts the installed app and prints how it ended. It shows that the Mac can read this, although `simctl` doesn't report it.
- `watch-app.py`: waits for the app that `dotnet test` or `dotnet run` starts, and prints how that process ended. The jobs compare this with the exit code of the command.
- `repro.sh`: the three jobs of [the workflow](.github/workflows/repro.yml).
  - `bug` passes while the bug is there.
  - `control` shows that both commands return 0 for an app that ended with exit code 0, and that `dotnet test` does report a failed test when the app lives to the end.
  - `workaround` shows what a script can do today.

## Workaround

- `dotnet test`: `--minimum-expected-tests <number of tests>` returns 9 when fewer ran. It needs the exact number, and skipped tests count.
- `dotnet run`: we found none that is reliable. The exit code is always 0. The app's last line, `Results: passed=<n>, failed=0, ...`, is missing after a crash, but in two runs of a passing app on a GitHub runner it was missing too.
