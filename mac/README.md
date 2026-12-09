# DataDrip for macOS

Native database-client MVP for Apple Silicon and macOS 14 or later. Built with SwiftUI, AppKit, SQLite, and libpq. No server or account is required to use the local demo.

## Build and run

Requires Xcode with Swift 6.0 or later. The scripts use `/Applications/Xcode.app` when present, without changing the machine's `xcode-select` setting.

```sh
cd mac
bash scripts/build.sh
open build/DataDrip.app
```

Open `Package.swift` in Xcode for source editing and debugging. The packaged `.app` includes fonts and, when available locally, the PostgreSQL driver. Running directly from Xcode or `swift run` uses the system font fallback unless fonts are installed separately.

For an optimized build:

```sh
bash scripts/build.sh release
```

The build script looks for libpq in Homebrew or the PostgreSQL 17 installer. Set `DATADRIP_LIBPQ` to another `libpq.5.dylib` path if needed. It bundles the driver's non-system dependencies so this machine's packaged app does not require Homebrew at runtime. If no driver is found, the build remains usable for SQLite and reports PostgreSQL as unavailable.

## Working features

- Resizable database explorer and full-width output, rounded tabs, light/dark/system appearance.
- Bundled interface and monospace fonts, configurable SQL/grid font size.
- Persistent SQLite demo with customers, products, orders, and a view.
- Saved PostgreSQL and SQLite connections, connection test, PostgreSQL TLS modes, optional Keychain password storage.
- Schema/table/column navigation, object search, double-click to open a table, quoted object names.
- Native SQL editing, highlighting, undo, find, line numbers, and Option-Escape completion from cached metadata.
- Command-Return runs selected SQL or the current statement. Command-Shift-Return runs the complete script.
- Independent console sessions, explicit SQL transactions, transaction state, cancellation, and multiple result sets.
- Read-only result grids, column resizing, column visibility, fetched-row search, full-value tooltips, and row selection.
- Command-C copies selected grid rows with headers; the toolbar copies all fetched rows. CSV export includes the current result's fetched rows.
- Table WHERE and ORDER BY expressions applied with Enter or Apply.
- Query-history browser, SQL open/save, automatic local recovery of open SQL drafts, and Command-Shift-T to reopen recently closed consoles.

On the first launch, the app seeds and queries its own demo. Restored SQL is not automatically executed. External databases are connected only by an explicit user action.

## Data and credentials

Workspace configuration, SQL drafts (including the last 20 closed consoles), the demo, and the last 200 query-history entries are stored in `~/Library/Application Support/DataDrip/`. Result rows are kept in memory and not restored after quitting. Passwords are excluded from workspace JSON; selecting Save password in Keychain stores them in the login Keychain. Without that option, a newly entered password lasts only for the current app process. Previously saved passwords remain in Keychain unless removed using Keychain Access.

Each console has a dedicated database session. Run `BEGIN`, `COMMIT`, or `ROLLBACK` explicitly. The UI exposes transaction state and prevents closing a console or quitting with an active query or transaction. After a PostgreSQL transaction error, execute `ROLLBACK` before continuing. Closing an ordinary idle console closes its session.

## Verification

```sh
bash scripts/test.sh
```

The Swift tests cover statement selection, UTF-16 offsets, NULL values, multiple results, preview limits, transactions, deterministic cancellation/recovery, catalog identity, CSV/TSV scopes, workspace recovery, legacy files, result selection, and closed-document execution guards. The Python packaging tests cover dependency identities/runpaths, license provenance, stale-file removal, invalid prerequisites, and preserving a prior bundle after a packaging failure.

Optional PostgreSQL integration test with an installed server binary:

```sh
bash scripts/test-postgres.sh
```

This creates an isolated temporary cluster with trust authentication, a private Unix socket, and TCP listening disabled. The runner reports a visible skip if server tools or a driver are unavailable; an explicitly invalid override fails. It tests the packaged driver when one is present, including real connections using quoted database and role names. It removes only that temporary cluster on exit. It does not use or change any existing database server. Set `DATADRIP_PG_BIN` if the server tools are elsewhere.

## Source guide

| Change | Start here |
| --- | --- |
| Query/session behavior for a database | `Sources/DataDripCore/SQLiteConnection.swift` or `PostgresConnection.swift` |
| Native cancellation and operation lifetime | `Sources/DataDripCore/QueryCancellation.swift` |
| Database-neutral data contracts | `Sources/DataDripCore/Models.swift` and `DatabaseCatalog.swift` |
| SQL execution, selected results, console session | `Sources/DataDrip/Documents/QueryDocument.swift` |
| Workspace selection, history, opening/closing documents | `Sources/DataDrip/Workspace/AppModel.swift` |
| Saved workspace format and recovery | `Sources/DataDrip/Workspace/WorkspaceStore.swift` |
| Credentials, connection tests, catalog connections | `Sources/DataDrip/Connections/SessionFactory.swift` |
| Explorer, console, result, and history UI | Corresponding feature directories under `Sources/DataDrip/` |
| Fonts, appearance, shared pane controls | `Sources/DataDrip/Presentation/` |
| App packaging and dynamic-library relocation | `scripts/package_app.py` and `scripts/bundle_driver.py` |
| Supported local driver locations | `Sources/CDatabase/PostgresLibraryPaths.inc`, shared by runtime and packaging |

`DataDrip` depends on `DataDripCore`; the core depends on the optional native-driver bridge in `CDatabase`. Workspace/document state imports Foundation and Observation, while native panels and text/grid views stay at the app boundary. Existing workspace JSON field names remain compatible.

## MVP limits

- Result grids are read-only. Copy operates on rows, not rectangular cell ranges.
- Previews retain up to the selected row limit. The drivers continue draining results to finish commands and keep transactions correct. A query returning many rows can still take time; Stop cancels it.
- CSV exports fetched rows, with NULL as an unquoted empty field and an empty string as a quoted empty field. SQLite BLOB values are represented by a byte-count label, not exported as binary data.
- COPY streaming is unsupported; an attempted PostgreSQL COPY disconnects that console's session cleanly. Use SELECT and CSV export.
- No SSH tunnels, schema migrations, query plans, sophisticated SQL validation, arbitrary docking, or database object editing.
- Statement selection handles strings, quoted identifiers, comments, and dollar quotes. SQLite trigger bodies containing internal semicolons should be run with Run Entire Script.
- PostgreSQL metadata is limited to information-schema-visible tables, views, and columns. Reload metadata explicitly after schema changes.
- The local build is ad-hoc signed, not notarized for public distribution. Fonts and driver notices are included in the app's Resources.

