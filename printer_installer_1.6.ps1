# ================================
# Printer Installation Script v1.5
# Updated: Supports multiple printers of same model
# Safer: Installs driver once, optional cleanup
# ================================

Write-Host "=== Starting Printer Installation (v1.5) ===" -ForegroundColor Cyan

# -------------------------------------------------------
# 0. COPY CONFIG.JSON TO PROGRAMDATA
# -------------------------------------------------------
$ProgramDataPath   = "C:\ProgramData\6f4cda7d-b36b-4259-8bda-f8f0c3488aae"
$configSourcePath  = Join-Path $PSScriptRoot "config.json"
$configDestPath    = Join-Path $ProgramDataPath "config.json"

Write-Host "[CONFIG] Ensuring ProgramData folder exists: $ProgramDataPath"
if (-not (Test-Path $ProgramDataPath)) {
    New-Item -Path $ProgramDataPath -ItemType Directory -Force | Out-Null
}

if (Test-Path $configSourcePath) {
    Write-Host "[CONFIG] Copying config.json → $configDestPath"
    Copy-Item -Path $configSourcePath -Destination $configDestPath -Force
}
else {
    Write-Host "ERROR: config.json not found in script folder!" -ForegroundColor Red
    exit 1
}

# -------------------------------------------------------
# 1. LOAD CONFIG
# -------------------------------------------------------
Write-Host "[CONFIG] Loading config.json..."
if (-not (Test-Path $configDestPath)) {
    Write-Host "ERROR: config.json not found in ProgramData!" -ForegroundColor Red
    exit 1
}

try {
    $config = Get-Content $configDestPath -Raw | ConvertFrom-Json
}
catch {
    Write-Host "ERROR: config.json is not valid JSON!" -ForegroundColor Red
    Write-Host $_.Exception.Message
    exit 1
}

$DriverName  = $config.PrinterModel
$InfFileName = $config.InfFile

if ([string]::IsNullOrWhiteSpace($DriverName) -or [string]::IsNullOrWhiteSpace($InfFileName)) {
    Write-Host "ERROR: config.json must include PrinterModel and InfFile." -ForegroundColor Red
    exit 1
}

$ForceCleanup = $false
if ($null -ne $config.ForceCleanup) { $ForceCleanup = [bool]$config.ForceCleanup }

$UpdateExistingPrinters = $true
if ($null -ne $config.UpdateExistingPrinters) { $UpdateExistingPrinters = [bool]$config.UpdateExistingPrinters }

Write-Host "[CONFIG] Driver Name  : $DriverName"
Write-Host "[CONFIG] INF File     : $InfFileName"
Write-Host "[CONFIG] ForceCleanup : $ForceCleanup"
Write-Host "[CONFIG] UpdateExistingPrinters : $UpdateExistingPrinters"

# Build printers list (multi-printer preferred, single-printer fallback)
$Printers = @()

if ($config.Printers -and $config.Printers.Count -gt 0) {
    foreach ($p in $config.Printers) {
        if (-not $p.PrinterName -or -not $p.PrinterIP) {
            Write-Host "ERROR: Each item in Printers must have PrinterName and PrinterIP." -ForegroundColor Red
            exit 1
        }
        $Printers += [pscustomobject]@{
            PrinterName = [string]$p.PrinterName
            PrinterIP   = [string]$p.PrinterIP
        }
    }
}
else {
    # Backward compatible single printer config
    if (-not $config.PrinterName -or -not $config.PrinterIP) {
        Write-Host "ERROR: config.json must include either Printers[] OR PrinterName + PrinterIP." -ForegroundColor Red
        exit 1
    }
    $Printers += [pscustomobject]@{
        PrinterName = [string]$config.PrinterName
        PrinterIP   = [string]$config.PrinterIP
    }
}

Write-Host "[CONFIG] Printers to install: $($Printers.Count)"
foreach ($p in $Printers) {
    Write-Host "         - $($p.PrinterName) @ $($p.PrinterIP)"
}

# -------------------------------------------------------
# 2. AUTO-DETECT ZIP FILE (prefer x64/amd64 on 64-bit OS)
# -------------------------------------------------------
Write-Host "`n[ZIP] Searching for ZIP driver package..."

$Is64 = [Environment]::Is64BitOperatingSystem

$ZipFile = $null

# Get all zips once (sorted so selection is deterministic)
$zips = Get-ChildItem -Path $PSScriptRoot -Filter *.zip -File |
        Sort-Object Name

if ($config.DriverZip -and -not [string]::IsNullOrWhiteSpace([string]$config.DriverZip)) {
    $requested = [string]$config.DriverZip
    $ZipFile = $zips | Where-Object { $_.Name -ieq $requested } | Select-Object -First 1

    if (-not $ZipFile) {
        Write-Host "ERROR: DriverZip '$requested' not found in deployment folder!" -ForegroundColor Red
        exit 1
    }
}
else {
    if ($Is64) {
        $ZipFile = $zips | Where-Object { $_.Name -match '(?i)(x64|amd64)' } | Select-Object -First 1
    }

    if (-not $ZipFile) {
        $ZipFile = $zips | Where-Object { $_.Name -match '(?i)x86' } | Select-Object -First 1
    }

    if (-not $ZipFile) {
        $ZipFile = $zips | Select-Object -First 1
    }
}

if (-not $ZipFile) {
    Write-Host "ERROR: No ZIP file found in deployment folder!" -ForegroundColor Red
    exit 1
}

Write-Host "[ZIP] Using ZIP: $($ZipFile.Name)"

# -------------------------------------------------------
# 2.5 EXTRACT ZIP TO TEMP FOLDER
# -------------------------------------------------------
$ExtractPath = Join-Path $env:TEMP ("PrinterDriver_" + [guid]::NewGuid().ToString())
Write-Host "[ZIP] Extracting to: $ExtractPath"

New-Item -Path $ExtractPath -ItemType Directory -Force | Out-Null

try {
    Expand-Archive -Path $ZipFile.FullName -DestinationPath $ExtractPath -Force
    Write-Host "[ZIP] Extraction complete."
}
catch {
    Write-Host "ERROR: Failed to extract ZIP!" -ForegroundColor Red
    Write-Host $_.Exception.Message
    exit 1
}


# -------------------------------------------------------
# 3. FIND SPECIFIC INF FROM CONFIG
# -------------------------------------------------------
Write-Host "`n[INF] Looking for INF file specified in config.json..."
$InfPath = Get-ChildItem -Path $ExtractPath -Recurse -File |
    Where-Object { $_.Name -ieq $InfFileName } |
    Select-Object -First 1

if (-not $InfPath) {
    Write-Host "ERROR: INF '$InfFileName' not found inside extracted ZIP!" -ForegroundColor Red
    exit 1
}

Write-Host "[INF] INF found: $($InfPath.FullName)"

# -------------------------------------------------------
# 4. OPTIONAL CLEANUP (OFF by default)
# -------------------------------------------------------
if ($ForceCleanup) {
    Write-Host "`n[CLEANUP] ForceCleanup enabled. Attempting to remove existing driver '$DriverName'..." -ForegroundColor Yellow

    # Remove printers that use this driver (helps driver removal succeed)
    $printersUsingDriver = Get-Printer -ErrorAction SilentlyContinue | Where-Object { $_.DriverName -eq $DriverName }
    foreach ($prn in $printersUsingDriver) {
        Write-Host "[CLEANUP] Removing printer using driver: $($prn.Name)"
        Remove-Printer -Name $prn.Name -ErrorAction SilentlyContinue
    }

    # Remove driver if present
    if (Get-PrinterDriver -Name $DriverName -ErrorAction SilentlyContinue) {
        Write-Host "[CLEANUP] Removing printer driver: $DriverName"
        Remove-PrinterDriver -Name $DriverName -ErrorAction SilentlyContinue
    }

    Write-Host "[CLEANUP] Restarting Print Spooler..."
    Restart-Service spooler -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
}
else {
    Write-Host "`n[CLEANUP] Skipped (ForceCleanup=false)."
}

# -------------------------------------------------------
# 5. INSTALL THE DRIVER (ONLY IF MISSING)
# -------------------------------------------------------
Write-Host "`n[DRIVER] Checking if driver is already installed..."

# Resolve architecture for PrintUIEntry
$Arch = if ([Environment]::Is64BitOperatingSystem) { "x64" } else { "x86" }

# Try to find an installed driver that matches (exact first, then partial)
$ExistingDriver =
    (Get-PrinterDriver -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq $DriverName } | Select-Object -First 1)

if (-not $ExistingDriver) {
    $ExistingDriver =
        (Get-PrinterDriver -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "*$DriverName*" } | Select-Object -First 1)
}

if ($ExistingDriver) {
    Write-Host "[DRIVER] Driver already installed: $($ExistingDriver.Name)"
}
else {
    Write-Host "[DRIVER] Installing printer driver using PrintUIEntry..."

    # (Recommended) Fail fast if INF doesn't support this OS architecture
    $infText = Get-Content $InfPath.FullName -Raw
    if ($Arch -eq "x64" -and $infText -notmatch 'NTamd64') {
        Write-Host "ERROR: The selected INF does not contain NTamd64 sections (x64). You're likely using an x86 driver package." -ForegroundColor Red
        exit 1
    }
    if ($Arch -eq "x86" -and $infText -notmatch 'NTx86') {
        Write-Host "ERROR: The selected INF does not contain NTx86 sections (x86)." -ForegroundColor Red
        exit 1
    }

    try {
        # Your Xerox INF is V4 -> Type 4 - User Mode
        & rundll32.exe printui.dll,PrintUIEntry /ia /m "$DriverName" /h "$Arch" /v "Type 4 - User Mode" /f "$($InfPath.FullName)"
        Write-Host "[DRIVER] PrintUIEntry driver installation executed."
    }
    catch {
        Write-Host "ERROR: PrintUIEntry driver install failed!" -ForegroundColor Red
        Write-Host $_.Exception.Message
        exit 1
    }

    Start-Sleep -Seconds 30
}


# -------------------------------------------------------
# 6. VERIFY DRIVER EXISTS (resolve actual installed name)
# -------------------------------------------------------
Write-Host "`n[VERIFY] Checking installed drivers..."
$DriverInstalled = Get-PrinterDriver -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like "*$DriverName*" } |
    Select-Object -First 1

if (-not $DriverInstalled) {
    Write-Host "ERROR: Driver matching '$DriverName' did NOT install successfully!" -ForegroundColor Red
    exit 1
}

$ResolvedDriverName = $DriverInstalled.Name
Write-Host "[VERIFY] SUCCESS: Driver installed: '$ResolvedDriverName'"

# -------------------------------------------------------
# 7. CREATE PORTS + PRINTERS (LOOP)
# -------------------------------------------------------
foreach ($p in $Printers) {

    $PrinterName = $p.PrinterName
    $PrinterIP   = $p.PrinterIP
    $PortName    = "IP_$PrinterIP"

    Write-Host "`n==============================="
    Write-Host "[TARGET] $PrinterName  ($PrinterIP)"
    Write-Host "==============================="

    # --- PORT ---
    Write-Host "[PORT] Checking printer port: $PortName"
    $existingPort = Get-PrinterPort -Name $PortName -ErrorAction SilentlyContinue

    if (-not $existingPort) {
        Write-Host "[PORT] Creating new TCP/IP port..."
        try {
            Add-PrinterPort -Name $PortName -PrinterHostAddress $PrinterIP -ErrorAction Stop
            Write-Host "[PORT] Port created successfully."
        }
        catch {
            Write-Host "ERROR: Failed to create port '$PortName'!" -ForegroundColor Red
            Write-Host $_.Exception.Message
            exit 1
        }
    }
    else {
        # If port exists but points somewhere else, fix it (rare but can happen)
        if ($existingPort.PrinterHostAddress -and $existingPort.PrinterHostAddress -ne $PrinterIP) {
            Write-Host "[PORT] Port exists but host differs ($($existingPort.PrinterHostAddress) != $PrinterIP). Recreating..." -ForegroundColor Yellow
            try {
                Remove-PrinterPort -Name $PortName -ErrorAction Stop
                Add-PrinterPort -Name $PortName -PrinterHostAddress $PrinterIP -ErrorAction Stop
                Write-Host "[PORT] Port recreated successfully."
            }
            catch {
                Write-Host "ERROR: Failed to recreate port '$PortName'!" -ForegroundColor Red
                Write-Host $_.Exception.Message
                exit 1
            }
        }
        else {
            Write-Host "[PORT] Port already exists."
        }
    }

    # --- PRINTER ---
    Write-Host "[PRINTER] Checking if printer exists..."
    $existingPrinter = Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue

    if (-not $existingPrinter) {
        Write-Host "[PRINTER] Creating printer: $PrinterName"
        try {
            Add-Printer -Name $PrinterName -DriverName $ResolvedDriverName -PortName $PortName -ErrorAction Stop
            Write-Host "[PRINTER] Printer created successfully." -ForegroundColor Green
        }
        catch {
            Write-Host "ERROR: Failed to create printer '$PrinterName'!" -ForegroundColor Red
            Write-Host $_.Exception.Message -ForegroundColor DarkRed
            exit 1
        }
    }
    else {
        Write-Host "[PRINTER] Printer already exists."

        if ($UpdateExistingPrinters) {
            $needsUpdate = $false

            if ($existingPrinter.DriverName -ne $ResolvedDriverName) {
                Write-Host "[PRINTER] Driver mismatch: '$($existingPrinter.DriverName)' -> '$ResolvedDriverName'" -ForegroundColor Yellow
                $needsUpdate = $true
            }

            if ($existingPrinter.PortName -ne $PortName) {
                Write-Host "[PRINTER] Port mismatch: '$($existingPrinter.PortName)' -> '$PortName'" -ForegroundColor Yellow
                $needsUpdate = $true
            }

            if ($needsUpdate) {
                Write-Host "[PRINTER] Updating existing printer settings..."
                try {
                    Set-Printer -Name $PrinterName -DriverName $ResolvedDriverName -PortName $PortName -ErrorAction Stop
                    Write-Host "[PRINTER] Printer updated successfully." -ForegroundColor Green
                }
                catch {
                    Write-Host "ERROR: Failed to update printer '$PrinterName'!" -ForegroundColor Red
                    Write-Host $_.Exception.Message -ForegroundColor DarkRed
                    exit 1
                }
            }
            else {
                Write-Host "[PRINTER] Existing printer already configured correctly."
            }
        }
    }
}

# -------------------------------------------------------
# DONE
# -------------------------------------------------------
Write-Host "`n=== Printer Installation Complete ===" -ForegroundColor Green
exit 0
