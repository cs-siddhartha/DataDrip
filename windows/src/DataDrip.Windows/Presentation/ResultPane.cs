using System.Data;
using System.Runtime.CompilerServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using DataDrip.Core;

namespace DataDrip.Windows.Presentation;

/// Result controls live as long as their execution, preserving grid and tab selection when consoles change.
public sealed class ResultPane : UserControl
{
    private readonly ConditionalWeakTable<Execution, ResultView> views = new();
    private readonly ResultView emptyView = CreateView(null);

    public ResultPane() => Content = emptyView.Tabs;

    public QueryResult? SelectedResult => ((Content as TabControl)?.SelectedItem as TabItem)?.Tag as QueryResult;
    public string Summary { get; private set; } = "Results";

    /// Message changes do not rebuild existing grids or reset their selection.
    public void Show(Execution? execution, string message)
    {
        var view = execution is null ? emptyView : views.GetValue(execution, CreateView);
        view.Messages.Text = message;
        if (!ReferenceEquals(Content, view.Tabs)) Content = view.Tabs;
        Summary = execution is null ? "Results" : $"{execution.Elapsed.TotalMilliseconds:N0} ms | {execution.Results.Sum(result => result.TotalRows):N0} rows | preview limit {DatabaseSession.RowLimit}";
    }

    private sealed record ResultView(TabControl Tabs, TextBox Messages);

    // Indexed fields allow duplicate SQL column names while the displayed headers remain unchanged.
    private static ResultView CreateView(Execution? execution)
    {
        var tabs = new TabControl();
        if (execution is not null)
        {
            var index = 1;
            foreach (var result in execution.Results)
            {
                if (result.Columns.Count == 0) continue;
                var table = new DataTable();
                for (var i = 0; i < result.Columns.Count; i++) table.Columns.Add($"Field{i}", typeof(string));
                foreach (var row in result.Rows) table.Rows.Add(row.Select(value => (object?)value ?? DBNull.Value).ToArray());
                var grid = new DataGrid
                {
                    ItemsSource = table.DefaultView,
                    AutoGenerateColumns = false,
                    SelectionUnit = DataGridSelectionUnit.CellOrRowHeader,
                    ClipboardCopyMode = DataGridClipboardCopyMode.IncludeHeader
                };
                for (var i = 0; i < result.Columns.Count; i++)
                    grid.Columns.Add(new DataGridTextColumn
                    {
                        Header = result.Columns[i],
                        Binding = new Binding($"[Field{i}]") { TargetNullValue = "NULL" }
                    });
                tabs.Items.Add(new TabItem
                {
                    Header = $"Result {index++} ({result.Rows.Count:N0}{(result.Truncated ? "+" : "")})",
                    Content = grid,
                    Tag = result
                });
            }
        }
        var messages = new TextBox
        {
            IsReadOnly = true,
            TextWrapping = TextWrapping.Wrap,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            BorderThickness = new(0)
        };
        tabs.Items.Add(new TabItem { Header = "Messages", Content = messages });
        tabs.SelectedIndex = 0;
        return new(tabs, messages);
    }
}
