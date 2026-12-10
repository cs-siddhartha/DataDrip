using System.Text.Json;

namespace DataDrip.Core;

/// Keeps profiles, drafts and history on disk without storing database passwords or query results.
public sealed class WorkspaceStore(string directory)
{
    public string DirectoryPath => directory;
    private string FilePath => Path.Combine(directory, "workspace.json");
    private readonly JsonSerializerOptions options = new() { WriteIndented = true };

    public Workspace Load()
    {
        if (!File.Exists(FilePath)) return new();
        try
        {
            var workspace = JsonSerializer.Deserialize<Workspace>(File.ReadAllText(FilePath), options);
            if (workspace is null || !workspace.IsValid()) throw new JsonException("Invalid workspace shape.");
            return workspace;
        }
        catch (JsonException)
        {
            File.Copy(FilePath, FilePath + $".invalid-{DateTime.UtcNow:yyyyMMddHHmmssfff}-{Guid.NewGuid():N}");
            return new();
        }
    }

    public void Save(Workspace workspace)
    {
        if (!workspace.IsValid()) throw new ArgumentException("Invalid workspace shape.", nameof(workspace));
        Directory.CreateDirectory(directory);
        var temporary = FilePath + ".tmp";
        File.WriteAllText(temporary, JsonSerializer.Serialize(workspace, options));
        File.Move(temporary, FilePath, true);
    }
}
