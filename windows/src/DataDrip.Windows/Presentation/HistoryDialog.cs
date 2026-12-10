using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using DataDrip.Core;

namespace DataDrip.Windows.Presentation;

/// Choosing history returns SQL to the workspace as a draft, without opening a database session.
public sealed class HistoryDialog : Window
{
    public HistoryEntry? SelectedEntry { get; private set; }

    public HistoryDialog(Window owner, IReadOnlyList<HistoryEntry> entries)
    {
        SetResourceReference(StyleProperty, typeof(Window));
        Title = "Query history (double-click to open)";
        Owner = owner;
        Width = 850;
        Height = 450;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        var list = new ListBox
        {
            ItemsSource = entries.Select(entry => new HistoryRow(entry)).ToArray(),
            Background = Brushes.WhiteSmoke,
            Foreground = Brushes.Black,
            Margin = new(12),
            HorizontalContentAlignment = HorizontalAlignment.Stretch
        };
        list.MouseDoubleClick += (_, _) =>
        {
            if (list.SelectedItem is not HistoryRow row) return;
            SelectedEntry = row.Entry;
            DialogResult = true;
        };
        Content = list;
    }

    private sealed record HistoryRow(HistoryEntry Entry)
    {
        public override string ToString() => $"{Entry.Time.LocalDateTime:g}  {Entry.ConnectionName}  {Entry.Sql.ReplaceLineEndings(" ")}";
    }
}
