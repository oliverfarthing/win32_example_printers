# Path to shared config
$configPath = "C:\ProgramData\6f4cda7d-b36b-4259-8bda-f8f0c3488aae\config.json"

if (-not (Test-Path $configPath)) {
    Write-Host "ERROR: config.json not found at $configPath" -ForegroundColor Red
    exit 1
}

# Load config
try {
    $config = Get-Content $configPath -Raw | ConvertFrom-Json
}
catch {
    Write-Host "ERROR: config.json is not valid JSON!" -ForegroundColor Red
    exit 1
}

# Build printer name list (multi preferred, single fallback)
$printerNames = @()

if ($config.Printers -and $config.Printers.Count -gt 0) {
    $printerNames = $config.Printers | ForEach-Object { [string]$_.PrinterName }
}
elseif ($config.PrinterName) {
    $printerNames = @([string]$config.PrinterName)
}
else {
    Write-Host "ERROR: config.json must include either Printers[] or PrinterName." -ForegroundColor Red
    exit 1
}

$missing = @()

foreach ($name in $printerNames) {
    if ([string]::IsNullOrWhiteSpace($name)) { continue }

    $printer = Get-Printer -Name $name -ErrorAction SilentlyContinue
    if ($printer) {
        Write-Host "[OK] Printer '$name' is installed."
    }
    else {
        Write-Host "[NOT FOUND] Printer '$name' is NOT installed." -ForegroundColor Yellow
        $missing += $name
    }
}

if ($missing.Count -eq 0) {
    exit 0
} else {
    exit 1
}
