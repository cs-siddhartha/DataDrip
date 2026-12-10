using System.Globalization;
using System.Text;

namespace DataDrip.Core;

public sealed record QueryResult(IReadOnlyList<string> Columns, IReadOnlyList<string?[]> Rows, long TotalRows)
{
    public bool Truncated => TotalRows > Rows.Count;

    /// Exports retained rows, preserving the difference between SQL NULL and an empty string.
    public string ToCsv()
    {
        static string Field(string? value) => value is null ? "" : "\"" + value.Replace("\"", "\"\"") + "\"";
        var output = new StringBuilder().Append(string.Join(",", Columns.Select(Field))).Append("\r\n");
        foreach (var row in Rows) output.Append(string.Join(",", row.Select(Field))).Append("\r\n");
        return output.ToString();
    }

    public static string? FormatValue(object value) => value switch
    {
        DBNull => null,
        byte[] bytes => $"[binary: {bytes.Length} bytes]",
        DateTime date => date.ToString("O", CultureInfo.InvariantCulture),
        DateTimeOffset date => date.ToString("O", CultureInfo.InvariantCulture),
        IFormattable formattable => formattable.ToString(null, CultureInfo.InvariantCulture),
        _ => value.ToString()
    };
}

public sealed record Execution(IReadOnlyList<QueryResult> Results, TimeSpan Elapsed, int AffectedRows);
