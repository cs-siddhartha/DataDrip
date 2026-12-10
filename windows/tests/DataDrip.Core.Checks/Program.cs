using DataDrip.Core.Checks;

var directory = Path.Combine(Path.GetTempPath(), "datadrip-checks-" + Guid.NewGuid());
Directory.CreateDirectory(directory);
try
{
    await DatabaseChecks.RunAsync(Path.Combine(directory, "database"));
    await WorkspaceChecks.RunAsync(Path.Combine(directory, "workspace"));
    await DocumentChecks.RunAsync(Path.Combine(directory, "documents"));
    await PostgreSQLChecks.RunAsync();
    Console.WriteLine($"All {Check.Count} core checks passed.");
}
finally { Directory.Delete(directory, true); }
