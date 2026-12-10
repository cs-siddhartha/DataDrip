using System.Windows;
using System.Windows.Controls;

namespace DataDrip.Windows.Presentation;

/// Native SQL editing keeps selection and undo behavior inside the WPF boundary.
public sealed class ConsoleEditor : TextBox
{
    public ConsoleEditor()
    {
        SetResourceReference(StyleProperty, typeof(TextBox));
        AcceptsReturn = true;
        AcceptsTab = true;
        FontFamily = new("Consolas");
        FontSize = 14;
        VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        HorizontalScrollBarVisibility = ScrollBarVisibility.Auto;
        TextWrapping = TextWrapping.NoWrap;
        BorderThickness = new(0);
        Padding = new(14);
        SpellCheck.IsEnabled = false;
        IsUndoEnabled = true;
    }

    public string SqlToExecute => SelectionLength > 0 ? SelectedText : Text;
}
