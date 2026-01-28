# ================================
# Printer Uninstall Script v8.0
# Uses ProgramData config.json
# Removes: Printer(s) + Port(s)
# Keeps:   Driver + Driver Package
# Supports: single or multi printer config
# ================================

Write-Host "=== Starting Printer Uninstall (v8.0) ===" -ForegroundColor Cyan

$configPath = "C:\ProgramData\6f4cda7d-b36b-4259-8bda-f8f0c3488aae\config.json"

if (-not (Test-Path $configPath)) {
    Write-Host "ERROR: config.json not found at $configPath" -ForegroundColor Red
    exit 1
}

try {
    $config = Get-Content $configPath -Raw | ConvertFrom-Json
}
catch {
    Write-Host "ERROR: config.json is not valid JSON!" -ForegroundColor Red
    Write-Host $_.Exception.Message
    exit 1
}

$DriverName = $config.PrinterModel

# Build target list (multi preferred, single fallback)
$Targets = @()

if ($config.Printers -and $config.Printers.Count -gt 0) {
    foreach ($p in $config.Printers) {
        if (-not $p.PrinterName -or -not $p.PrinterIP) {
            Write-Host "ERROR: Each item in Printers must have PrinterName and PrinterIP." -ForegroundColor Red
            exit 1
        }
        $Targets += [pscustomobject]@{
            PrinterName = [string]$p.PrinterName
            PrinterIP   = [string]$p.PrinterIP
            PortName    = "IP_$($p.PrinterIP)"
        }
    }
}
else {
    if (-not $config.PrinterName -or -not $config.PrinterIP) {
        Write-Host "ERROR: config.json must include either Printers[] OR PrinterName + PrinterIP." -ForegroundColor Red
        exit 1
    }
    $Targets += [pscustomobject]@{
        PrinterName = [string]$config.PrinterName
        PrinterIP   = [string]$config.PrinterIP
        PortName    = "IP_$($config.PrinterIP)"
    }
}

Write-Host "[CONFIG] Targets: $($Targets.Count)"
foreach ($t in $Targets) {
    Write-Host "         - $($t.PrinterName) @ $($t.PrinterIP) (Port: $($t.PortName))"
}
Write-Host ""

# ---------------------------
# Remove printers
# ---------------------------
foreach ($t in $Targets) {
    $printer = Get-Printer -Name $t.PrinterName -ErrorAction SilentlyContinue

    if ($printer) {
        try {
            Write-Host "[REMOVE] Removing printer '$($t.PrinterName)'..."
            Remove-Printer -Name $t.PrinterName -ErrorAction Stop
            Write-Host "[OK] Printer removed."
        }
        catch {
            Write-Host "[ERROR] Failed to remove printer '$($t.PrinterName)'" -ForegroundColor Red
            Write-Host $_.Exception.Message
        }
    }
    else {
        Write-Host "[SKIP] Printer '$($t.PrinterName)' not found."
    }
}

Write-Host ""

# ---------------------------
# Remove ports (only if unused)
# ---------------------------
$allPrinters = Get-Printer -ErrorAction SilentlyContinue

$uniquePorts = $Targets.PortName | Select-Object -Unique
foreach ($portName in $uniquePorts) {

    $port = Get-PrinterPort -Name $portName -ErrorAction SilentlyContinue
    if (-not $port) {
        Write-Host "[SKIP] Port '$portName' not found."
        continue
    }

    $inUse = $false
    if ($allPrinters) {
        $inUse = $allPrinters | Where-Object { $_.PortName -eq $portName } | Select-Object -First 1
    }

    if ($inUse) {
        Write-Host "[SKIP] Port '$portName' still in use by printer '$($inUse.Name)'."
        continue
    }

    try {
        Write-Host "[REMOVE] Removing printer port '$portName'..."
        Remove-PrinterPort -Name $portName -ErrorAction Stop
        Write-Host "[OK] Port removed."
    }
    catch {
        Write-Host "[ERROR] Failed to remove port '$portName'!" -ForegroundColor Red
        Write-Host $_.Exception.Message
    }
}

Write-Host ""
Write-Host "[INFO] Driver '$DriverName' was NOT removed (per requirements)."
Write-Host "=== Printer Uninstall Complete ===" -ForegroundColor Green
exit 0
