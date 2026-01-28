# Win32 Example Printers

PowerShell-based installer, detection, and uninstall scripts for deploying one or more TCP/IP printers with a driver package ZIP.

## Contents
- `printer_installer_1.6.ps1` installs the driver (if missing), creates ports, and adds/updates printers.
- `printer_installer_1.6_detection.ps1` checks that all configured printers exist (exit 0 if present).
- `printer_installer_1.6_uninstaller.ps1` removes printers and ports but keeps the driver.
- `config.json` defines the driver and printer targets.
- `epson674199eu.zip` example driver package (replace with your own as needed).
- `bin/printer_installer_1.6.intunewin` example Win32 app package for Intune.

## Requirements
- Windows with Print Spooler and PrintManagement cmdlets (Get-Printer, Add-Printer, etc.).
- Run as Administrator (driver install and port creation require elevation).
- PowerShell 5+ (for `Expand-Archive`).
- Driver ZIP present in the same folder as the installer script.

## Configuration
`config.json` is copied to `C:\ProgramData\6f4cda7d-b36b-4259-8bda-f8f0c3488aae\config.json` and used by install, detection, and uninstall.

Example (from this repo):
```json
{
  "PrinterModel": "EPSON ET-4850 Series",
  "InfFile": "E_WF1YEE.INF",
  "DriverZip": "epson674199eu.zip",
  "ForceCleanup": false,
  "UpdateExistingPrinters": true,
  "Printers": [
    { "PrinterName": "Epson ET-4850 Accounts", "PrinterIP": "10.0.0.134" },
    { "PrinterName": "Epson ET-4850 Sales",  "PrinterIP": "10.0.0.141" }
  ]
}
```

Fields:
- `PrinterModel`: driver name to install/use.
- `InfFile`: INF filename inside the ZIP.
- `DriverZip`: ZIP filename in the script folder. If omitted, the script auto-picks a ZIP.
- `ForceCleanup`: when true, removes printers using the driver and the driver itself before install.
- `UpdateExistingPrinters`: when true, updates existing printers if driver/port differs.
- `Printers`: array of printer name + IP (preferred). Single printer fallback: `PrinterName` + `PrinterIP`.

## Usage
Run all scripts from an elevated PowerShell prompt.

Install:
```powershell
powershell -ExecutionPolicy Bypass -File .\printer_installer_1.6.ps1
```

Detection (Intune detection script):
```powershell
powershell -ExecutionPolicy Bypass -File .\printer_installer_1.6_detection.ps1
```

Uninstall:
```powershell
powershell -ExecutionPolicy Bypass -File .\printer_installer_1.6_uninstaller.ps1
```

## Notes
- The installer extracts the driver ZIP to a temp folder and searches for the exact `InfFile`.
- On x64 Windows, the INF must contain `NTamd64` sections; for x86 it must contain `NTx86`.
- Ports are named `IP_<PrinterIP>`. If a port exists with a different address, it is recreated.
- The uninstaller keeps the printer driver package by design.
