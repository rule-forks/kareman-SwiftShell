# kareman-SwiftShell

A fork of [kareman/SwiftShell](https://github.com/kareman/SwiftShell) 5.1.1: its API over rule.codes' packages. Not affiliated with kareman.

The original is the work of kareman, under the MIT licence, and is available at the link above. Its code in this fork keeps that licence and its notice (`LICENSE-MIT`). rule.codes' own code is under the AGPL 3.0 only, so the package as a whole is under the AGPL 3.0 (`LICENSE`), or under the [commercial licence](https://rule.codes/licence), which is not on sale yet.

The API of [SwiftShell](https://github.com/kareman/SwiftShell) 5.1.1, with commands run by rule.codes' [process](https://github.com/rule-codes/process) in place of Foundation's `Process`.

Code that is written against SwiftShell builds against this package when its manifest changes the lines below. The module is still `SwiftShell`, and SwiftShell's own tests pass against it. [SwiftShell's README](https://github.com/kareman/SwiftShell/blob/5.1.1/README.md) documents the API.

```swift
// SwiftShell's package
.package(url: "https://github.com/kareman/SwiftShell", from: "5.1.1")
.product(name: "SwiftShell", package: "SwiftShell")

// This fork
.package(url: "https://github.com/rule-forks/kareman-SwiftShell", branch: "main")
.product(name: "SwiftShell", package: "kareman-SwiftShell")
```

On macOS the manifest also declares at least version 27, because this package does:

```swift
platforms: [.macOS("27.0")]
```

SwiftPM names a package by the last part of its URL, so the `package:` name changes in every product the manifest takes from it. A target that takes SwiftShell by the name `"SwiftShell"` alone also changes to `.product(…)` as above.

Where another dependency still takes the original, the root package also sets a mirror, with the original's URL exactly as that dependency writes it, `.git` included:

```sh
swift package config set-mirror --original https://github.com/kareman/SwiftShell --mirror https://github.com/rule-forks/kareman-SwiftShell
```

On Apple platforms a mirror helps only where the package that takes the original declares version 27 too: SwiftPM refuses a package that depends on one with a higher minimum version than its own. Most libraries declare a lower one, and such a library needs a fork of its own before it can stand beside this one there. Linux has no such limit.

Name the branch `main`: there are no version tags until rule.codes' packages have theirs. It builds with Swift 6.4 for Linux and macOS. No rule.codes package depends on this one.

`Process.launchThrowably()` and `Process.finish()`, which SwiftShell adds to Foundation's `Process`, still run the `Process` that the caller made. A handler that `onCompletion` takes after the command has already ended is called at once.

`rule codes fork input` gives both packages the same commands, made from a seed by `Tests/Same Input`, and finds the input differences below and no other.

On Linux, SwiftShell now and then leaves a descriptor of its own program open in a command, because Foundation lists the open descriptors before it starts the command and closes only those. This package's commands get their three streams and nothing else. No input decides when that happens, so the comparison asks after one descriptor that the program holds open, which neither side passes on.

## What differs from SwiftShell 5.1.1

- added `MainContext`: it conforms to `Sendable` and `SendableMetatype`, because the global `main` that holds it is read from any thread and Swift 6 asks this of a global. The class is SwiftShell's, unchanged, and does not lock.
- different `SwiftShell.Files` on macOS: it is declared `nonisolated(unsafe)`, because Foundation's `FileManager` is not `Sendable` there and Swift 6 asks this of a global. It holds the same `FileManager.default`, and every use of it compiles as before.
- input `a command that cannot be started`: for a path that is missing or not executable, `exitcode` and `succeeded` answer 127 and false, where SwiftShell ends the program inside Foundation's `terminationStatus`. 127 is the code SwiftShell documents for `CommandError.inAccessibleExecutable`.
- input `an accented letter in an argument or a variable` on macOS: the command gets the letter in the form the caller wrote it, as on Linux. SwiftShell's command gets it as a letter and its accent apart (`é` as `e` and U+0301), because Foundation's `Process` changes it on macOS. The two look the same and differ in their bytes.

## Notice

The names, tests and code of SwiftShell are Kåre Morstøl's, under the MIT licence in `LICENSE-MIT`. Each file that comes from SwiftShell keeps its notice.

## License

- rule.codes' own code: the AGPL 3.0 only (`LICENSE`), or the [commercial licence](https://rule.codes/licence), which is not on sale yet.
- The original's code: the MIT licence (`LICENSE-MIT`).
