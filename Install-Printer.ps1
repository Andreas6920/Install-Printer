function Install-Printer {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,
        [Parameter(Mandatory = $true)]
        [ValidateScript({
            $Address = $null
            [Net.IPAddress]::TryParse($_, [ref]$Address) -and $Address.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork
        })]
        [string]$IPv4,
        [Parameter(Mandatory = $true)]
        [ValidateScript({$_.IsAbsoluteUri -and $_.Scheme -in @('https', 'http')})]
        [uri]$DriverLink,
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$DriverName,
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[^\\/:*?"<>|]+\.inf$')]
        [string]$DriverFileName,
        [string]$Location = ''
    )

    # Ensure administrator rights before installing the printer and its driver
    $IsAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $IsAdmin) {throw 'Install-Printer must be run as administrator.'}

    # PART 1 - Printer preparation

    # Variables for the temporary download folder, driver archive and extracted files
    $PrinterFolder = Join-Path $env:TEMP ("Install-Printer-{0}" -f [Guid]::NewGuid())
    $DriverArchive = Join-Path $PrinterFolder 'driver.zip'
    $DriverFolder = Join-Path $PrinterFolder 'driver'

    # Create a separate driver folder for this installation without clearing other files
    New-Item -Path $PrinterFolder -ItemType Directory -ErrorAction Stop | Out-Null
    $WebClient = New-Object net.webclient

    try {
        Write-Host "Downloading driver for '$Name'." -ForegroundColor Yellow

        # Enable TLS 1.2 while retaining the protocols already enabled in this session
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

        # Download the driver archive from the URL supplied by the caller
        $WebClient.DownloadFile($DriverLink, $DriverArchive)

        # Extract the driver archive into the temporary driver folder
        Expand-Archive -LiteralPath $DriverArchive -DestinationPath $DriverFolder -ErrorAction Stop

        # Find the requested INF file and stop if it is missing or has multiple matches
        $DriverFiles = @(Get-ChildItem -LiteralPath $DriverFolder -Filter '*.inf' -File -Recurse -ErrorAction Stop |
            Where-Object {$_.Name -eq $DriverFileName})
        if ($DriverFiles.Count -ne 1) {throw "Expected one '$DriverFileName' in the driver archive; found $($DriverFiles.Count)."}

        # PART 2 - Printer installation

        # Add the driver package to the Windows driver store
        Write-Host "Installing driver '$DriverName'." -ForegroundColor Yellow
        $PnPUtil = Join-Path ([Environment]::GetFolderPath('System')) 'pnputil.exe'
        & $PnPUtil /add-driver $DriverFiles[0].FullName | Out-Null

        # Check the installer result; exit code 3010 indicates that a restart is required
        if ($LASTEXITCODE -notin @(0, 3010)) {throw "Driver installation failed with exit code $LASTEXITCODE."}

        # Ensure that the Print Spooler service is running without deleting queued jobs
        Start-Service -Name 'Spooler' -ErrorAction Stop

        # Remove existing Windows printers without removing physical or company printers
        $WindowsPrinterNames = @('Fax', 'OneNote for Windows 10', 'Microsoft XPS Document Writer', 'Microsoft Print to PDF')
        foreach ($WindowsPrinter in (Get-Printer -ErrorAction Stop | Where-Object {$_.Name -in $WindowsPrinterNames})) {
            Write-Host "Removing Windows printer '$($WindowsPrinter.Name)'." -ForegroundColor Yellow
            Remove-Printer -Name $WindowsPrinter.Name -ErrorAction Stop
        }

        # Install the printer driver using the exact driver name supplied by the caller
        Add-PrinterDriver -Name $DriverName -ErrorAction Stop

        # Reuse the printer port only if its name and destination address match
        $Port = Get-PrinterPort -ErrorAction Stop | Where-Object {$_.Name -eq $IPv4}
        if ($Port) {
            if ($Port.PrinterHostAddress -ne $IPv4) {throw "Port '$IPv4' already exists with a different printer address."}
        }
        else {
            # Create a TCP/IP printer port for the supplied IPv4 address
            Add-PrinterPort -Name $IPv4 -PrinterHostAddress $IPv4 -ErrorAction Stop
        }

        # Find an existing installation by exact name without modifying other printers
        $ExistingPrinter = Get-Printer -ErrorAction Stop | Where-Object {$_.Name -eq $Name}
        if ($ExistingPrinter) {
            # Update the existing printer with the supplied port, driver and location
            Set-Printer -Name $Name -PortName $IPv4 -DriverName $DriverName -Location $Location -ErrorAction Stop
        }
        else {
            # Set up the new printer using the supplied name, port, driver and location
            Add-Printer -Name $Name -PortName $IPv4 -DriverName $DriverName -PrintProcessor 'winprint' -Location $Location -ErrorAction Stop
        }

        # Set single-sided printing instead of double-sided printing
        Set-PrintConfiguration -PrinterName $Name -DuplexingMode OneSided -ErrorAction Stop

        # Report completion only after the installation and configuration steps succeed
        Write-Host "Printer '$Name' installed." -ForegroundColor Green
    }
    finally {
        # Release the download client and clean up only this installation's temporary files
        $WebClient.Dispose()
        Remove-Item -LiteralPath $PrinterFolder -Recurse -Force -ErrorAction Stop
    }

    # End of Install-Printer function
}