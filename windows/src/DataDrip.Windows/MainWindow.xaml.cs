using System.ComponentModel;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;
using DataDrip.Core;
using DataDrip.Windows.Presentation;
using Microsoft.Win32;

namespace DataDrip.Windows;

/// Adapts workspace actions to native controls and dialogs; database state lives outside the visual tree.
public partial class MainWindow : Window
{
    private readonly WorkspaceStore store = new(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "DataDrip"));
    private readonly DispatcherTimer saveTimer = new() { Interval = TimeSpan.FromMilliseconds(500) };
    private Workbench workbench = new(new());
    private CancellationTokenSource? catalogCancellation;
    private bool ready;
    private bool initializing = true;
    private bool rebindingConnections;
    private ConsoleDocument? Active => (Editors.SelectedItem as TabItem)?.Tag as ConsoleDocument;
    private ConnectionAccess? SelectedConnection => Connections.SelectedItem as ConnectionAccess;

    public MainWindow()
    {
        InitializeComponent();
        SetResourceReference(StyleProperty, typeof(Window));
        ((UIElement)Content).IsEnabled = false;
        saveTimer.Tick += (_, _) => { saveTimer.Stop(); SaveWorkspace(); };
        Loaded += InitializeWorkspace;
    }

    // Recovery restores SQL as text; only the app-owned demo is initialized without an explicit database action.
    private async void InitializeWorkspace(object sender, RoutedEventArgs args)
    {
        try
        {
            workbench = new(store.Load());
            if (workbench.Connections.Count == 0)
            {
                var demo = await Task.Run(() => DemoDatabase.PrepareAsync(store.DirectoryPath));
                var connection = workbench.AddConnection(demo);
                workbench.AddConsole(connection, DemoDatabase.StarterSql);
            }
            if (workbench.Documents.Count == 0) workbench.AddConsole(workbench.Connections[0]);
            RefreshConnections(workbench.Connections[0]);
            foreach (var document in workbench.Documents) AddEditor(document);
            Editors.SelectedItem = Editors.Items.Cast<TabItem>().FirstOrDefault(tab => ((ConsoleDocument)tab.Tag).Id == workbench.SelectedDocumentId) ?? Editors.Items[0];
            ready = true;
            ((UIElement)Content).IsEnabled = true;
            SaveWorkspace();
            initializing = false;
            await LoadCatalogAsync(prompt: false);
        }
        catch (Exception error) { ShowError(error); }
        finally { initializing = false; }
    }

    private void RefreshConnections(ConnectionAccess? selected)
    {
        rebindingConnections = true;
        try { Connections.ItemsSource = workbench.Connections; Connections.SelectedItem = selected; }
        finally { rebindingConnections = false; }
        if (ready) _ = LoadCatalogAsync(prompt: false);
    }

    private void AddEditor(ConsoleDocument document)
    {
        var editor = new ConsoleEditor { Text = document.Sql };
        editor.TextChanged += (_, _) => { document.Sql = editor.Text; QueueSave(); };
        var tab = new TabItem { Header = document.Title, Content = editor, Tag = document };
        Editors.Items.Add(tab);
    }

    private void AddConsole(ConnectionAccess connection, string sql = "")
    {
        var document = workbench.AddConsole(connection, sql);
        AddEditor(document);
        Editors.SelectedIndex = Editors.Items.Count - 1;
        ((Control)((TabItem)Editors.SelectedItem).Content).Focus();
        QueueSave();
    }

    private void NewConsole(object sender, RoutedEventArgs args)
    {
        if (SelectedConnection is { } connection) AddConsole(connection);
        else Status.Text = "Add a connection first.";
    }

    private void NewConnection(object sender, RoutedEventArgs args)
    {
        var dialog = new ConnectionDialog { Owner = this };
        if (dialog.ShowDialog() != true) return;
        var connection = workbench.AddConnection(dialog.Profile, dialog.Password);
        RefreshConnections(connection); AddConsole(connection); SaveWorkspace();
    }

    private void OpenSQLite(object sender, RoutedEventArgs args)
    {
        var dialog = new OpenFileDialog { Filter = SQLiteFiles.Filter };
        if (dialog.ShowDialog(this) != true) return;
        var connection = workbench.Connections.FirstOrDefault(c => c.Profile.Kind == DatabaseKind.SQLite && string.Equals(c.Profile.Database, dialog.FileName, StringComparison.OrdinalIgnoreCase))
            ?? workbench.AddConnection(new() { Name = Path.GetFileNameWithoutExtension(dialog.FileName), Database = dialog.FileName });
        RefreshConnections(connection); AddConsole(connection); SaveWorkspace();
    }

    private async void ConnectionChanged(object sender, SelectionChangedEventArgs args)
    {
        if (ready && !rebindingConnections) await LoadCatalogAsync(prompt: false);
    }

    private async void RefreshCatalog(object sender, RoutedEventArgs args) => await LoadCatalogAsync();

    // A request owns its cancellation source until completion; superseded work cannot publish to another connection's tree.
    private async Task LoadCatalogAsync(bool prompt = true)
    {
        catalogCancellation?.Cancel();
        catalogCancellation = null;
        Catalog.Items.Clear();
        if (SelectedConnection is not { } connection || (!connection.HasCredentials && (!prompt || !GetPassword(connection)))) return;
        using var request = new CancellationTokenSource();
        catalogCancellation = request;
        Status.Text = $"Loading {connection.Profile.Name}...";
        try
        {
            var objects = await connection.LoadCatalogAsync(request.Token);
            if (catalogCancellation != request || SelectedConnection != connection) return;
            foreach (var item in objects)
            {
                var node = new TreeViewItem { Header = $"{item}  ({item.Kind.ToLowerInvariant()})", Tag = item };
                foreach (var column in item.Columns) node.Items.Add(new TreeViewItem { Header = column });
                Catalog.Items.Add(node);
            }
            Status.Text = $"{connection.Profile.Name}: {objects.Count} tables and views";
        }
        catch (OperationCanceledException) when (request.IsCancellationRequested) { }
        catch (Exception error) { if (catalogCancellation == request) ShowError(error); }
        finally { if (catalogCancellation == request) catalogCancellation = null; }
    }

    private void OpenTable(object sender, MouseButtonEventArgs args)
    {
        if ((Catalog.SelectedItem as TreeViewItem)?.Tag is DatabaseObject table && SelectedConnection is { } connection)
        {
            AddConsole(connection, $"SELECT *\nFROM {table.QualifiedName}\nLIMIT {DatabaseSession.RowLimit};");
            args.Handled = true;
        }
    }

    private void RemoveConnection(object sender, RoutedEventArgs args)
    {
        if (SelectedConnection is not { } connection) return;
        if (workbench.Documents.Any(d => d.Connection == connection && d.IsRunning)) { Status.Text = "Stop running queries before removing this connection."; return; }
        if (MessageBox.Show(this, $"Remove {connection.Profile.Name} and its console drafts? The database file will stay on disk.", "Remove connection", MessageBoxButton.YesNo) != MessageBoxResult.Yes) return;
        if (!workbench.RemoveConnection(connection)) return;
        foreach (var tab in Editors.Items.Cast<TabItem>().Where(tab => ((ConsoleDocument)tab.Tag).Connection == connection).ToArray()) Editors.Items.Remove(tab);
        RefreshConnections(workbench.Connections.FirstOrDefault()); SaveWorkspace();
    }

    private bool GetPassword(ConnectionAccess connection)
    {
        if (connection.HasCredentials) return true;
        var profile = connection.Profile;
        var input = new PasswordBox { Margin = new(0, 10, 0, 10) };
        var panel = new StackPanel { Margin = new(20) };
        panel.Children.Add(new TextBlock { Text = $"Password for {profile.Username}@{profile.Host}", TextWrapping = TextWrapping.Wrap });
        panel.Children.Add(input);
        var button = new Button { Content = "Connect", IsDefault = true };
        panel.Children.Add(button);
        var dialog = new Window { Title = profile.Name, Owner = this, Width = 380, SizeToContent = SizeToContent.Height, WindowStartupLocation = WindowStartupLocation.CenterOwner, Content = panel, ResizeMode = ResizeMode.NoResize };
        button.Click += (_, _) => dialog.DialogResult = true;
        if (dialog.ShowDialog() != true) return false;
        connection.RememberPassword(input.Password);
        return true;
    }

    private async void RunQuery(object sender, RoutedEventArgs args)
    {
        if (Active is not { IsRunning: false } document || Editors.SelectedItem is not TabItem { Content: ConsoleEditor editor }) return;
        var sql = editor.SqlToExecute;
        if (string.IsNullOrWhiteSpace(sql) || !GetPassword(document.Connection)) return;
        var execution = workbench.RunAsync(document, sql);
        UpdateConsole();
        await execution;
        SaveWorkspace();
        if (Active == document) UpdateConsole();
    }

    private void StopQuery(object sender, RoutedEventArgs args) => Active?.Stop();

    private void EditorChanged(object sender, SelectionChangedEventArgs args)
    {
        if (args.Source != Editors) return;
        // During restoration the workbench's saved selection wins over intermediate visual selection events.
        if (ready) workbench.SelectedDocumentId = Active?.Id;
        UpdateConsole(); QueueSave();
    }

    private void UpdateConsole()
    {
        var document = Active;
        RunButton.IsEnabled = document is not null && !document.IsRunning;
        StopButton.IsEnabled = document?.IsRunning == true;
        ConsoleConnection.Text = document?.Connection.Profile.Name ?? "";
        Status.Text = document?.Message ?? "Ready";
        Results.Show(document?.Execution, document?.Message ?? "Ready");
        ResultSummary.Text = Results.Summary;
    }

    private void CloseConsole(object sender, RoutedEventArgs args)
    {
        if (Editors.SelectedItem is not TabItem tab || Active is not { } document) return;
        if (document.IsRunning) { Status.Text = "Stop this query before closing its console."; return; }
        if (MessageBox.Show(this, "Close this console and discard its SQL draft? Any open transaction will be rolled back.", "Close console", MessageBoxButton.YesNo) != MessageBoxResult.Yes) return;
        if (workbench.CloseConsole(document)) { Editors.Items.Remove(tab); SaveWorkspace(); }
    }

    private void ExportCsv(object sender, RoutedEventArgs args)
    {
        if (Results.SelectedResult is not { } result) { Status.Text = "Select a query result to export."; return; }
        var dialog = new SaveFileDialog { Filter = "CSV files|*.csv", FileName = "results.csv", DefaultExt = ".csv" };
        if (dialog.ShowDialog(this) != true) return;
        try { File.WriteAllText(dialog.FileName, result.ToCsv(), new System.Text.UTF8Encoding(true)); Status.Text = $"Exported {result.Rows.Count:N0} fetched rows."; }
        catch (Exception error) { ShowError(error); }
    }

    private void ShowHistory(object sender, RoutedEventArgs args)
    {
        var dialog = new HistoryDialog(this, workbench.History);
        if (dialog.ShowDialog() != true || dialog.SelectedEntry is not { } entry) return;
        var connection = workbench.Connections.FirstOrDefault(c => c.Profile.Id == entry.ConnectionId);
        if (connection is null) { MessageBox.Show(this, "This connection has been removed."); return; }
        AddConsole(connection, entry.Sql);
    }

    private void QueueSave() { if (!ready) return; saveTimer.Stop(); saveTimer.Start(); }

    private void SaveWorkspace()
    {
        if (!ready) return;
        try { store.Save(workbench.Snapshot()); }
        catch (Exception error) { ShowError(error); }
    }

    private void ShowError(Exception error) => Status.Text = error.Message;

    private void WindowKeyDown(object sender, KeyEventArgs args)
    {
        if (!ready) return;
        if (args.Key == Key.Enter && Keyboard.Modifiers.HasFlag(ModifierKeys.Control)) { args.Handled = true; RunQuery(sender, args); }
        if (args.Key == Key.Escape && Active?.IsRunning == true) { args.Handled = true; StopQuery(sender, args); }
    }

    private void WindowClosing(object? sender, CancelEventArgs args)
    {
        if (initializing) { args.Cancel = true; Status.Text = "Finishing workspace recovery. Try closing again shortly."; return; }
        if (workbench.HasRunningQueries)
        {
            args.Cancel = true; workbench.StopQueries();
            Status.Text = "Stopping queries. Close the window again when they finish.";
            return;
        }
        catalogCancellation?.Cancel(); catalogCancellation = null;
        saveTimer.Stop(); SaveWorkspace(); workbench.Dispose();
    }
}
