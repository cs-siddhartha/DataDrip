param([ValidateSet("win-x64", "win-arm64")][string]$Runtime = "win-x64")
$ErrorActionPreference = "Stop"
$project = Join-Path $PSScriptRoot "../src/DataDrip.Windows/DataDrip.Windows.csproj"
$output = Join-Path $PSScriptRoot "../artifacts/$Runtime"
dotnet publish $project -c Release -r $Runtime --self-contained true -o $output
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host "Published to $output. Run DataDrip.exe from this folder."
