# DataDrip

A desktop database client for PostgreSQL and SQLite, with SQL editing, schema browsing, query history, and CSV export.

Native apps live in separate folders:

- [`mac/`](mac/): SwiftUI and AppKit app for Apple Silicon, macOS 14 or later.
- [`windows/`](windows/): WPF app for Windows, with x64 and ARM64 publish targets.

Both include a local SQLite demo. No account or server is needed to try it.

## macOS

Install Xcode with Swift 6.0 or later, then run from the repository root:

```sh
cd mac
bash scripts/build.sh
open build/DataDrip.app
```

For PostgreSQL, install libpq using Homebrew or the PostgreSQL installer before building. The build script bundles the driver when it finds one. See [`mac/README.md`](mac/README.md) for driver paths, release builds, and tests.

## Windows

Install the [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0) on Windows, then run from the repository root:

```powershell
cd windows
dotnet run --project src/DataDrip.Windows
```

Click **Run** or press **Ctrl+Enter** to execute selected SQL, or the entire editor when nothing is selected. Use **Open SQLite** for an existing database or **New connection** for PostgreSQL. Double-click a table to open its SELECT query. Results are read-only and retain up to 500 rows per result; CSV exports those retained rows.

To publish a self-contained app:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/publish.ps1
# For Windows on ARM:
powershell -ExecutionPolicy Bypass -File scripts/publish.ps1 -Runtime win-arm64
```

Run `DataDrip.exe` from `windows/artifacts/win-x64/` or `windows/artifacts/win-arm64/`. Distribute the entire output folder. Published builds do not require a separately installed .NET runtime. These builds are unsigned.

See [`windows/README.md`](windows/README.md) for storage, tests, and current limits.

## Development checks

macOS:

```sh
cd mac
bash scripts/test.sh
```

Windows core behavior checks (can also run on macOS or Linux with .NET 10):

```sh
cd windows
dotnet run --project tests/DataDrip.Core.Checks
```

The two apps have independent implementations and local workspaces. Feature coverage currently differs; the macOS app has a richer SQL editor and table tools.
