# Building

`make build` compiles everything from scratch into `build/Navaja.app`,
with the Xcode Command Line Tools alone. `make run` also restarts a running copy.
Nothing is downloaded or installed.

Without Xcode the build uses the macOS 26 SDK that ships next to the macOS 27 one:
SwiftUI in the 27 SDK needs a macro plugin that only full Xcode has. The few macOS
27-only calls sit behind `!SDK26` and are left out of such a build. Shortcuts actions
also need Xcode (`scripts/appintents.sh`).

## Keeping the Accessibility grant across rebuilds

Ad hoc signatures change with every build and macOS then forgets the grant. Sign with
a certificate from your keychain instead:

```bash
SIGN_ID="Apple Development" make run
```

## Measuring idle cost

`./scripts/measure-idle.sh <pid> [seconds]` prints CPU, idle wakeups and footprint.
