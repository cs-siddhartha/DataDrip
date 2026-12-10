# DataDrip for Windows

Native WPF database-client MVP, using .NET 10, Microsoft.Data.Sqlite, and Npgsql. Target Windows 11 on x64 or ARM64. Build and run on Windows with the .NET 10 SDK:

```powershell
cd windows
dotnet run --project src/DataDrip.Windows
```

## Use

- A local SQLite demo is created on first launch. Press Ctrl+Enter to run its starter query.
- Open an existing SQLite file, or add a PostgreSQL connection with host, port, database, username, password, and SSL mode.
- Refresh loads tables, views, and columns. Double-click a table to open a SELECT draft, then run it.
- Each console keeps its own database session. Use SQL `BEGIN`, `COMMIT`, and `ROLLBACK` for transactions. Closing a console or quitting disconnects it and rolls back uncommitted work. After a PostgreSQL transaction error, run `ROLLBACK`.
- Ctrl+Enter runs selected SQL, or the entire script when there is no selection. Escape or Stop cancels the active console's query.
- Results appear in separate tabs. Select a result and choose Export CSV. Undo, text selection, and grid copy use standard WPF controls.
- History retains the last 200 executions. Double-click an entry to open its SQL without executing it.

## Storage

Profiles, open SQL drafts, history, and the demo database live in `%LOCALAPPDATA%\DataDrip\`. Passwords stay in memory and must be entered again after restarting. Workspace JSON excludes connection passwords and result rows. SQL drafts and history contain SQL exactly as entered, including any literals in it. Corrupt workspace JSON is preserved alongside a fresh workspace.

Opening the app restores drafts without running SQL. Browsing SQLite metadata opens saved SQLite files; PostgreSQL credentials are requested on Refresh or Run. Removing a connection removes its console drafts, but never deletes the database file.

## Build and publish

```powershell
dotnet build src/DataDrip.Windows -c Release
powershell -ExecutionPolicy Bypass -File scripts/publish.ps1 -Runtime win-x64
powershell -ExecutionPolicy Bypass -File scripts/publish.ps1 -Runtime win-arm64
```

The self-contained output lives under `artifacts/<runtime>/`. Run `DataDrip.exe` from that folder and distribute all its files together. No installer or signing certificate is included.

The UI uses Segoe UI at 13 px and Consolas at 14 px for SQL, 13 px for result grids. The compact dark workspace has resizable explorer/editor/results panes, native text editing, console tabs, and virtualized data grids.

## Checks

```sh
dotnet run --project tests/DataDrip.Core.Checks
```

These executable checks use temporary SQLite databases and verify catalogs beyond the preview limit, quoted metadata, duplicate column names, exact CSV output, transaction isolation, multi-result execution, affected-row counts, cancellation during observed database activity, queued execution, terminal disposal, document membership, history bounds, and recovery that preserves invalid workspace bytes. They can run on macOS and Linux. WPF compilation on other platforms is enabled with `EnableWindowsTargeting`; launching and visually testing the UI requires Windows.

Optional PostgreSQL checks use an explicitly supplied test server and create then remove a unique test schema. Set `DATADRIP_TEST_PG_HOST`, plus optional `DATADRIP_TEST_PG_PORT`, `DATADRIP_TEST_PG_USER`, `DATADRIP_TEST_PG_DATABASE`, and `DATADRIP_TEST_PG_PASSWORD`, before running the same check command. PostgreSQL integration is visibly skipped without a test host.

## Source guide

| Change | Start here |
| --- | --- |
| Session lifetime and query execution | `src/DataDrip.Core/Database/DatabaseSession.cs` |
| Provider connection, cancellation and catalog SQL | `src/DataDrip.Core/Database/SQLiteDriver.cs` or `PostgreSQLDriver.cs` |
| Isolated schema browsing | `src/DataDrip.Core/Database/DatabaseCatalog.cs` |
| Connection validation and memory credentials | `src/DataDrip.Core/Connections/` |
| Console execution, cancellation and transaction ownership | `src/DataDrip.Core/Documents/ConsoleDocument.cs` |
| Profiles, document membership, bounded history and snapshots | `src/DataDrip.Core/Workspace/Workbench.cs` |
| JSON compatibility, validation and recovery | `src/DataDrip.Core/Workspace/WorkspaceStore.cs` and `Workspace.cs` |
| Result values and CSV encoding | `src/DataDrip.Core/Results/QueryResult.cs` |
| Native editor, grid and history controls | `src/DataDrip.Windows/Presentation/` |
| Window actions and dialogs | `src/DataDrip.Windows/MainWindow.xaml.cs` and `ConnectionDialog.cs` |

The dependency direction is `DataDrip.Windows` to `DataDrip.Core`; only the database drivers import their provider libraries. Console documents own sessions, while catalog browsing owns an independent connection. Workspace snapshots retain the existing JSON field names and exclude live sessions, result rows and connection passwords. Result views retain tab and grid selection while switching consoles.

## Current limits

- Basic SQL text editing without syntax highlighting, completion, line numbers, or current-statement parsing.
- Read-only results. Preview retains 500 rows per result while draining the full response so later statements run. Large responses can still take time.
- Metadata is loaded on an independent connection without the result preview cap. Refresh after schema changes.
- CSV exports retained rows; NULL is unquoted empty, an empty string is quoted empty. Binary values display a byte-count label.
- No password vault, SSH tunnels, schema editing, transaction-state indicator, query plans, or streaming COPY support.
- Windows UI behavior requires validation on Windows before distributing a release. Database checks can run on macOS, including PostgreSQL integration.
