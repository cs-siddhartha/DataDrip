using System.Windows;
using System.Windows.Controls;
using DataDrip.Core;
using Microsoft.Win32;
using DataDrip.Windows.Presentation;

namespace DataDrip.Windows;

/// Collects a connection profile; passwords are returned to memory and never enter the workspace file.
public sealed class ConnectionDialog : Window
{
    private static readonly ConnectionProfile Defaults = ConnectionProfile.PostgreSQLDefaults;
    private readonly TextBox name = new() { Text = Defaults.Name };
    private readonly ComboBox kind = new() { ItemsSource = Enum.GetValues<DatabaseKind>(), SelectedItem = Defaults.Kind };
    private readonly TextBox database = new() { Text = Defaults.Database };
    private readonly TextBox host = new() { Text = Defaults.Host };
    private readonly TextBox port = new() { Text = Defaults.Port.ToString() };
    private readonly TextBox username = new() { Text = Defaults.Username };
    private readonly PasswordBox password = new();
    private readonly ComboBox ssl = new() { ItemsSource = ConnectionProfile.SslModes, SelectedItem = Defaults.SslMode };
    private readonly TextBlock error = new() { TextWrapping = TextWrapping.Wrap, Margin = new(0, 8, 0, 0) };
    public ConnectionProfile Profile { get; private set; } = new();
    public string Password => password.Password;

    public ConnectionDialog()
    {
        SetResourceReference(StyleProperty, typeof(Window));
        Title = "New connection"; Width = 440; SizeToContent = SizeToContent.Height; ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        var panel = new StackPanel { Margin = new(20) };
        foreach (var (label, control) in new (string, Control)[] { ("Name", name), ("Database type", kind), ("Database / SQLite file path", database), ("Host", host), ("Port", port), ("Username", username), ("Password (this session only)", password), ("SSL mode", ssl) })
        {
            panel.Children.Add(new TextBlock { Text = label, Margin = new(0, 8, 0, 4) }); panel.Children.Add(control);
        }
        kind.SelectionChanged += (_, _) =>
        {
            var postgres = (DatabaseKind)kind.SelectedItem == DatabaseKind.PostgreSQL;
            host.IsEnabled = port.IsEnabled = username.IsEnabled = password.IsEnabled = ssl.IsEnabled = postgres;
        };
        var browse = new Button { Content = "Choose SQLite file", Margin = new(0, 10, 0, 0) };
        browse.Click += (_, _) => { var file = new OpenFileDialog { Filter = SQLiteFiles.Filter }; if (file.ShowDialog(this) == true) { database.Text = file.FileName; name.Text = System.IO.Path.GetFileNameWithoutExtension(file.FileName); kind.SelectedItem = DatabaseKind.SQLite; } };
        panel.Children.Add(browse);
        panel.Children.Add(error);
        var save = new Button { Content = "Add connection", IsDefault = true, Margin = new(0, 12, 0, 0) };
        save.Click += Save;
        panel.Children.Add(save); Content = panel;
    }

    private void Save(object sender, RoutedEventArgs args)
    {
        var selectedKind = (DatabaseKind)kind.SelectedItem;
        var number = int.TryParse(port.Text, out var parsedPort) ? parsedPort : 0;
        var profile = new ConnectionProfile { Name = name.Text.Trim(), Kind = selectedKind, Database = database.Text.Trim(), Host = host.Text.Trim(), Port = number, Username = username.Text, SslMode = (string)ssl.SelectedItem };
        if (profile.ValidationError() is { } message) { error.Text = message; return; }
        Profile = profile;
        DialogResult = true;
    }
}
