param(
    [string]$Server = "C50QWFRESE1MEDI",
    [int]$Port = 5180,
    [string]$SiteName = "SipeAgentBrain",
    [string]$LocalPublishPath = "",
    # Recomendación de seguridad: restringir a la subred corporativa/VPN (ej. "10.0.0.0/8,172.16.0.0/12")
    [string]$AllowedRemoteAddress = "Any"
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($LocalPublishPath)) { $LocalPublishPath = Join-Path $PSScriptRoot "publish" }
$remoteUnc = "\\$Server\c$\inetpub\$SiteName"
$remoteLocal = "C:\inetpub\$SiteName"

Write-Output "=== 1. Preparando carpeta y deteniendo AppPool previo en $Server ==="
Invoke-Command -ComputerName $Server -ArgumentList $SiteName, $remoteLocal -ScriptBlock {
    param($name, $path)
    Import-Module WebAdministration
    if (Test-Path "IIS:\AppPools\$name") {
        if ((Get-WebAppPoolState -Name $name).Value -ne 'Stopped') { Stop-WebAppPool -Name $name }
        Start-Sleep -Seconds 2
    }
    if (-not (Test-Path $path)) { New-Item -ItemType Directory -Path $path -Force | Out-Null }
}

Write-Output "=== 2. Copiando paquete publicado hacia $remoteUnc ==="
Copy-Item -Path "$LocalPublishPath\*" -Destination $remoteUnc -Recurse -Force

Write-Output "=== 3. Configurando IIS, Firewall y permisos SQL en $Server ==="
Invoke-Command -ComputerName $Server -ArgumentList $SiteName, $remoteLocal, $Port, $AllowedRemoteAddress -ScriptBlock {
    param($name, $path, $port, $allowedRemote)
    Import-Module WebAdministration

    if (-not (Test-Path "IIS:\AppPools\$name")) {
        New-WebAppPool -Name $name | Out-Null
    }
    Set-ItemProperty "IIS:\AppPools\$name" -Name "managedRuntimeVersion" -Value ""
    Set-ItemProperty "IIS:\AppPools\$name" -Name "startMode" -Value "AlwaysRunning"

    if (-not (Test-Path "IIS:\Sites\$name")) {
        New-Website -Name $name -PhysicalPath $path -ApplicationPool $name -Port $port -Force | Out-Null
    } else {
        Set-ItemProperty "IIS:\Sites\$name" -Name "physicalPath" -Value $path
        Set-ItemProperty "IIS:\Sites\$name" -Name "applicationPool" -Value $name
    }

    # Permisos NTFS mínimos para el AppPool
    icacls $path /grant "IIS APPPOOL\${name}:(OI)(CI)RX" /T /Q | Out-Null

    # Regla de Firewall para el equipo en red interna (usar -AllowedRemoteAddress para restringir por CIDR/VPN)
    if (-not (Get-NetFirewallRule -DisplayName "$name HTTP/MCP $port" -ErrorAction SilentlyContinue)) {
        New-NetFirewallRule -DisplayName "$name HTTP/MCP $port" -Direction Inbound -Protocol TCP -LocalPort $port -RemoteAddress $allowedRemote -Action Allow | Out-Null
    }

    # === HTTPS SEGURO (Puerto 5443) con CA Interna SIPECOM + Certificado TLS con SANs ===
    $sslPort = 5443
    $hostShort = $env:COMPUTERNAME
    $dnsEntry = [System.Net.Dns]::GetHostEntry($hostShort)
    $hostFqdn = $dnsEntry.HostName
    $ipv4 = ($dnsEntry.AddressList | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | Select-Object -First 1).IPAddressToString
    $caSubject = "CN=SIPECOM Internal Brain Root CA, O=SIPECOM S.A."
    $caCerWww = Join-Path $path "wwwroot\sipecom-brain-root-ca.cer"
    $onboardingDir = Join-Path $path "onboarding"
    if (-not (Test-Path $onboardingDir)) { New-Item -ItemType Directory -Path $onboardingDir -Force | Out-Null }
    $caCerOnb = Join-Path $onboardingDir "sipecom-brain-root-ca.cer"

    $rootCa = Get-ChildItem Cert:\LocalMachine\My | Where-Object {
        $_.Subject -eq $caSubject -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date).AddDays(30)
    } | Sort-Object NotAfter -Descending | Select-Object -First 1

    if (-not $rootCa) {
        $rootCa = New-SelfSignedCertificate `
            -Type Custom `
            -Subject $caSubject `
            -FriendlyName "SIPECOM Internal Brain Root CA" `
            -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 `
            -KeyExportPolicy Exportable `
            -KeyUsage CertSign, CRLSign, DigitalSignature `
            -KeyUsageProperty Sign `
            -TextExtension @("2.5.29.19={critical}{text}ca=1&pathlength=1") `
            -CertStoreLocation "Cert:\LocalMachine\My" `
            -NotAfter (Get-Date).AddYears(10)
    }

    Export-Certificate -Cert $rootCa -FilePath $caCerWww -Force | Out-Null
    Copy-Item -LiteralPath $caCerWww -Destination $caCerOnb -Force
    if (-not (Get-ChildItem Cert:\LocalMachine\Root | Where-Object { $_.Thumbprint -eq $rootCa.Thumbprint })) {
        Import-Certificate -FilePath $caCerWww -CertStoreLocation "Cert:\LocalMachine\Root" | Out-Null
    }

    $cert = Get-ChildItem Cert:\LocalMachine\My | Where-Object {
        $_.FriendlyName -eq "SipeAgentBrain TLS ($hostShort)" -and $_.Issuer -eq $rootCa.Subject -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date).AddDays(30)
    } | Sort-Object NotAfter -Descending | Select-Object -First 1

    if (-not $cert) {
        $sanParts = @("DNS=$hostShort", "DNS=$hostFqdn", "DNS=localhost")
        if ($ipv4) { $sanParts += "IPAddress=$ipv4" }
        $sanExt = "2.5.29.17={text}" + ($sanParts -join "&")
        $ekuExt = "2.5.29.37={text}1.3.6.1.5.5.7.3.1"
        $cert = New-SelfSignedCertificate `
            -Type Custom `
            -Subject "CN=$hostFqdn, O=SIPECOM S.A." `
            -FriendlyName "SipeAgentBrain TLS ($hostShort)" `
            -Signer $rootCa `
            -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 `
            -KeyExportPolicy Exportable `
            -KeyUsage DigitalSignature, KeyEncipherment `
            -TextExtension @($sanExt, $ekuExt) `
            -CertStoreLocation "Cert:\LocalMachine\My" `
            -NotAfter (Get-Date).AddDays(825)
    }

    # Reemplazar cualquier binding HTTPS previo (evita conservar certs vencidos o GUID de Entra)
    $existingHttps = Get-WebBinding -Name $name -Protocol "https" -Port $sslPort -ErrorAction SilentlyContinue
    if ($existingHttps) {
        Remove-WebBinding -Name $name -Protocol "https" -Port $sslPort
    }
    New-WebBinding -Name $name -Protocol "https" -Port $sslPort -IPAddress "*" | Out-Null
    $binding = Get-WebBinding -Name $name -Protocol "https" -Port $sslPort
    $binding.AddSslCertificate($cert.Thumbprint, "My")

    if (-not (Get-NetFirewallRule -DisplayName "$name HTTPS $sslPort" -ErrorAction SilentlyContinue)) {
        New-NetFirewallRule -DisplayName "$name HTTPS $sslPort" -Direction Inbound -Protocol TCP -LocalPort $sslPort -RemoteAddress $allowedRemote -Action Allow | Out-Null
    }
    Write-Output "HTTPS seguro habilitado en puerto $sslPort | Cert: $($cert.Subject) | Thumbprint: $($cert.Thumbprint) | Expira: $($cert.NotAfter)"

    # Permisos SQL mínimos en SIPE_AGENT_BRAIN para IIS APPPOOL\SipeAgentBrain
    $conn = New-Object System.Data.SqlClient.SqlConnection("Server=.;Database=SIPE_AGENT_BRAIN;Integrated Security=True;Encrypt=True;TrustServerCertificate=True;")
    $conn.Open()
    try {
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = @"
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'IIS APPPOOL\$name')
    CREATE LOGIN [IIS APPPOOL\$name] FROM WINDOWS WITH DEFAULT_DATABASE = [SIPE_AGENT_BRAIN];
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'IIS APPPOOL\$name')
    CREATE USER [IIS APPPOOL\$name] FOR LOGIN [IIS APPPOOL\$name];
ALTER ROLE [db_datareader] ADD MEMBER [IIS APPPOOL\$name];
ALTER ROLE [db_datawriter] ADD MEMBER [IIS APPPOOL\$name];
GRANT EXECUTE ON DATABASE::[SIPE_AGENT_BRAIN] TO [IIS APPPOOL\$name];
"@
        [void]$cmd.ExecuteNonQuery()
    } finally {
        $conn.Close(); $conn.Dispose()
    }

    Start-WebAppPool -Name $name
    Start-Website -Name $name
    Write-Output "IIS Site '$name' iniciado en puerto $port (AppPool: $((Get-WebAppPoolState -Name $name).Value))"
}
