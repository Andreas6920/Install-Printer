# Install-Printer

Powershell function that automates printer installation from a direct driver link.

## Requirements

- Run PowerShell as Administrator when installing a printer.
- A direct HTTP or HTTPS link to a ZIP containing the driver INF file.

## Installation

### Quick and Dirty

Load the function for the current PowerShell session:

```powershell
irm https://raw.githubusercontent.com/Andreas6920/Install-Printer/refs/heads/main/Install-Printer.ps1 | iex
```

### Install Permanently

Run this once in PowerShell. It downloads the script to your user profile and loads it automatically in future PowerShell sessions:

```powershell
$scriptUrl = 'https://raw.githubusercontent.com/Andreas6920/Install-Printer/refs/heads/main/Install-Printer.ps1'
$scriptPath = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell\Scripts\Install-Printer.ps1'
$profilePath = $PROFILE.CurrentUserAllHosts
$loadCommand = ". '$($scriptPath.Replace("'", "''"))'"

New-Item -ItemType Directory -Path (Split-Path -Parent $scriptPath) -Force | Out-Null
Invoke-RestMethod -Uri $scriptUrl -OutFile $scriptPath
Unblock-File -Path $scriptPath

if (-not (Test-Path -LiteralPath $profilePath)) {
	New-Item -ItemType File -Path $profilePath -Force | Out-Null
}

if (-not (Select-String -LiteralPath $profilePath -SimpleMatch $loadCommand -Quiet -ErrorAction SilentlyContinue)) {
	Add-Content -LiteralPath $profilePath -Value $loadCommand
}

. $scriptPath
```

The function is now available as `Install-Printer` in future sessions. The profile setup is per user; installing a printer still requires an elevated PowerShell session.

## How to install a printer with this function

Run PowerShell as Administrator, load the function using one of the methods above, then provide the printer and driver details:

```powershell
Install-Printer `
	-Name 'Office Printer 10' `
	-IPv4 '192.0.10.10' `
	-DriverLink 'https://example.com/printer-driver.zip' `
	-DriverName 'Brother MFC-9330CDW Printer' `
	-DriverFileName 'BRPRC12A.inf' `
	-Location 'HQ Office, London'
```

`DriverLink` must point directly to the ZIP file. `DriverFileName` must match the INF file inside it. `Location` is optional.
