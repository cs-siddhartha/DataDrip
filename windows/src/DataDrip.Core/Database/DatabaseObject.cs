namespace DataDrip.Core;

public sealed record DatabaseObject(string Schema, string Name, string Kind, IReadOnlyList<string> Columns)
{
    public string QualifiedName => string.IsNullOrEmpty(Schema) ? Quote(Name) : $"{Quote(Schema)}.{Quote(Name)}";
    public static string Quote(string identifier) => "\"" + identifier.Replace("\"", "\"\"") + "\"";
    public override string ToString() => string.IsNullOrEmpty(Schema) ? Name : $"{Schema}.{Name}";
}

