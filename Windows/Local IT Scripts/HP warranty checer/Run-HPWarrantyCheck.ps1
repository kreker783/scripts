<#
.SYNOPSIS
  Runs the HP warranty CSV filler from PowerShell.

.DESCRIPTION
  Checks for Python, installs Playwright (and its Chromium browser) if
  missing, then runs hp_warranty_csv_filler.py against your asset CSV.
  hp_warranty_csv_filler.py must be in the same folder as this script.
  HP laptops only -- non-HP models in the CSV are skipped automatically.

.PARAMETER InputCsv
  Path to your asset CSV. Expected columns: Asset Name, Asset Tag,
  Serial, Model, Category, Status, Location, Purchase Cost, Warranty,
  Warranty Expires, EOL Date. Optional column: Product Number (only
  needed for serials HP's site can't identify from the serial alone).

.PARAMETER OutputCsv
  Where to write the completed CSV. Defaults to "<input>_updated.csv" next
  to the input file.

.PARAMETER Force
  Re-check and overwrite rows that already have a Warranty Expires value.

.EXAMPLE
  .\Run-HPWarrantyCheck.ps1 -InputCsv .\assets.csv

.EXAMPLE
  .\Run-HPWarrantyCheck.ps1 -InputCsv .\assets.csv -OutputCsv .\assets_final.csv -Force
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$InputCsv,

    [string]$OutputCsv,

    [switch]$Force
)

if (-not (Test-Path $InputCsv)) {
    Write-Error "Input file not found: $InputCsv"
    exit 1
}

if (-not $OutputCsv) {
    $dir  = Split-Path -Parent (Resolve-Path $InputCsv)
    $name = [System.IO.Path]::GetFileNameWithoutExtension($InputCsv)
    $OutputCsv = Join-Path $dir "$($name)_updated.csv"
}

# --- Locate Python ---
$pythonCmd = Get-Command python -ErrorAction SilentlyContinue
if (-not $pythonCmd) {
    $pythonCmd = Get-Command python3 -ErrorAction SilentlyContinue
}
if (-not $pythonCmd) {
    Write-Error "Python not found in PATH. Install Python 3.9+ from https://python.org (check 'Add to PATH' during install), then re-run this script."
    exit 1
}
Write-Host "Using Python: $($pythonCmd.Source)" -ForegroundColor Cyan

# --- Check / install Playwright ---
Write-Host "Checking for Playwright..." -ForegroundColor Cyan
$playwrightCheck = & $pythonCmd.Source -m pip show playwright 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Host "Playwright not found. Installing (pip)..." -ForegroundColor Yellow
    & $pythonCmd.Source -m pip install playwright
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Failed to install playwright via pip. Check your internet connection / pip setup."
        exit 1
    }
} else {
    Write-Host "Playwright already installed." -ForegroundColor Green
}

Write-Host "Ensuring Playwright's Chromium browser is installed (first run only, may take a minute)..." -ForegroundColor Cyan
& $pythonCmd.Source -m playwright install chromium

# --- Locate the companion Python script ---
$scriptPath = Join-Path $PSScriptRoot "hp_warranty_csv_filler.py"
if (-not (Test-Path $scriptPath)) {
    Write-Error "Could not find hp_warranty_csv_filler.py. Make sure it's in the same folder as this script: $PSScriptRoot"
    exit 1
}

# --- Run it ---
Write-Host "`nStarting HP warranty lookup" -ForegroundColor Green
Write-Host "  Input:  $InputCsv"
Write-Host "  Output: $OutputCsv"
Write-Host "A Chrome window will open and run the lookups automatically. Do not close it manually.`n"

$pyArgs = @("$scriptPath", "--input", "`"$InputCsv`"", "--output", "`"$OutputCsv`"")
if ($Force) { $pyArgs += "--force" }

& $pythonCmd.Source @pyArgs

if ($LASTEXITCODE -eq 0) {
    Write-Host "`nDone. Results saved to $OutputCsv" -ForegroundColor Green
    Write-Host "Check the 'Lookup Notes' column for anything skipped, failed, or blocked before importing back into Snipe-IT." -ForegroundColor Yellow
} else {
    Write-Host "`nThe script exited with an error (see output above)." -ForegroundColor Red
}
