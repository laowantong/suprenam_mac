# Development

Suprenam Mac is built with Swift and AppKit. Use a Mac with the Xcode Command Line Tools or Xcode and a Swift 6 toolchain. The app targets macOS 14 or later.

If the command-line tools are missing, install them with `xcode-select --install`.

From the repository root, build and launch the app.

```sh
./build-app.sh
open dist/Suprenam-Mac.app
```

The build script compiles for the architecture of the build machine, bundles the app in `dist/Suprenam-Mac.app`, and applies and verifies an ad hoc signature. It replaces the existing bundle once the new bundle has passed signature verification. No package manager or external dependencies are required.

To run the tests or build just the executable, use the commands below. The standalone executable is written to `.build/debug/Suprenam`.

```sh
./Support/swift.sh test
./Support/swift.sh build
```

- `Sources/RenameCore` validates and plans batches, applies and rolls back moves, and stores undo history.
- `Sources/SuprenamMac` handles Finder drops, launches the selected editor, and displays the review and undo windows.
- `Tests/RenameCoreTests` runs the 34 scenarios inherited from the Python app in every input order, along with filesystem tests for preview, undo, collisions, rollback, and Git integration.
