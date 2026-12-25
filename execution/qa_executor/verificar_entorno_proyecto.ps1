<#
.SYNOPSIS
    Verifica conectividad de Portales, Base de Datos SQL Server y Servicios Windows críticos
    a partir del archivo qa-env.<PROYECTO>.env, sin exponer contraseñas en la salida.
    También permite inicializar una plantilla qa-env.<PROYECTO>.env desde SIPE_AGENT_BRAIN (-InitFromBrain).
#>
[CmdletBinding()]
param(
    [string]$EnvFile = "",
    [string]$CodigoProyecto = "",
    [string]$BrainApiUrl = "http://C50QWFRESE1MEDI:5180",
    [switch]$InitFromBrain,
    [string]$OutputJsonPath = ""
)

$ErrorActionPreference = "Stop"

function Read-DotEnv([string]$Path) {
    $map = [ordered]@{}
    if (-not (Test-Path -LiteralPath $Path)) {
        throw "No se encontró el archivo de credenciales/entorno: $Path. Crea uno usando qa-env.template.env o ejecuta con -InitFromBrain."
    }
    foreach ($raw in Get-Content -LiteralPath $Path -Encoding UTF8) {
        $line = $raw.Trim()
        if (-not $line -or $line.StartsWith("#")) { continue }
        $idx = $line.IndexOf("=")
        if ($idx -lt 1) { continue }
        $k = $line.Substring(0, $idx).Trim()
        $v = $line.Substring($idx + 1).Trim().Trim('"').Trim("'")
        $map[$k] = $v
    }
    return $map
}

# Modo 1: Inicializar plantilla .env desde SIPE_AGENT_BRAIN (solo metadatos no sensibles)
if ($InitFromBrain) {
    if (-not $CodigoProyecto) { throw "Debes especificar -CodigoProyecto al usar -InitFromBrain." }
    $targetFile = if ($EnvFile) { $EnvFile } else { Join-Path (Get-Location) "qa-env.$CodigoProyecto.env" }
    $tplPath = Join-Path $PSScriptRoot "qa-env.template.env"
    $content = Get-Content -LiteralPath $tplPath -Raw -Encoding UTF8

    try {
        $envData = Invoke-RestMethod -Uri "$BrainApiUrl/api/projects/$CodigoProyecto/environment" -UseDefaultCredentials
        $content = $content -replace '(?m)^PROJECT_CODE=.*$', "PROJECT_CODE=$CodigoProyecto"
        if ($envData.proyecto.NombreCliente)    { $content = $content -replace '(?m)^CLIENT_NAME=.*$', "CLIENT_NAME=$($envData.proyecto.NombreCliente)" }
        if ($envData.proyecto.NombreAplicacion) { $content = $content -replace '(?m)^APP_NAME=.*$',    "APP_NAME=$($envData.proyecto.NombreAplicacion)" }
        foreach ($item in $envData.configuraciones) {
            if ($item.EsSecreto -eq $true -or [string]::IsNullOrWhiteSpace([string]$item.ValorConfig)) { continue }
            $key = [regex]::Escape([string]$item.ClaveConfig)
            $val = [string]$item.ValorConfig
            if ($content -match "(?m)^$key=") {
                $content = [regex]::Replace($content, "(?m)^$key=.*$", "$($item.ClaveConfig)=$val")
            }
        }
    } catch {
        Write-Warning "No se pudo consultar $BrainApiUrl/api/projects/$CodigoProyecto/environment ($($_.Exception.Message)). Se crea desde plantilla base."
        $content = $content -replace '(?m)^PROJECT_CODE=.*$', "PROJECT_CODE=$CodigoProyecto"
    }

    Set-Content -LiteralPath $targetFile -Value $content -Encoding UTF8
    Write-Host "Plantilla generada en: $targetFile (completa las contraseñas localmente; nunca la subas a Git)."
    exit 0
}

if (-not $EnvFile) {
    if ($CodigoProyecto) {
        $EnvFile = Join-Path (Get-Location) "qa-env.$CodigoProyecto.env"
    } else {
        $EnvFile = Join-Path (Get-Location) ".env"
    }
}

$cfg = Read-DotEnv $EnvFile
$proj = if ($cfg['PROJECT_CODE']) { $cfg['PROJECT_CODE'] } else { $CodigoProyecto }

# Permitir certificados self-signed de ambientes QA internos solo en esta sesión de verificación
if (-not ([System.Management.Automation.PSTypeName]'SipeQaTrustAll').Type) {
    Add-Type @"
using System.Net;
using System.Security.Cryptography.X509Certificates;
public class SipeQaTrustAll : ICertificatePolicy {
    public bool CheckValidationResult(ServicePoint srvPoint, X509Certificate certificate, WebRequest request, int certificateProblem) { return true; }
}
"@
}
[System.Net.ServicePointManager]::CertificatePolicy = New-Object SipeQaTrustAll
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12

# 1. Verificación de Portales Web y Endpoints SOAP/REST
$urlsToCheck = New-Object System.Collections.Generic.List[object]
foreach ($k in @('PORTAL_BASE_URL','PORTAL_LOGIN_URL','SOAP_WSDL_URL','REST_API_BASE_URL')) {
    if ($cfg[$k] -and $cfg[$k] -notmatch '<.*>') {
        $urlsToCheck.Add([PSCustomObject]@{ Nombre = $k; Url = $cfg[$k] })
    }
}
if ($cfg['PORTAL_EXTRA_URLS']) {
    foreach ($pair in ($cfg['PORTAL_EXTRA_URLS'] -split ',')) {
        $p = $pair.Trim()
        if ($p -match '^([^=]+)=(https?://.+)$' -and $Matches[2] -notmatch '<.*>') {
            $urlsToCheck.Add([PSCustomObject]@{ Nombre = $Matches[1].Trim(); Url = $Matches[2].Trim() })
        }
    }
}

$resultadosUrls = @()
foreach ($u in $urlsToCheck) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $resp = Invoke-WebRequest -Uri $u.Url -Method Get -TimeoutSec 20 -UseBasicParsing -ErrorAction Stop
        $sw.Stop()
        $resultadosUrls += [PSCustomObject]@{
            nombre      = $u.Nombre
            url         = $u.Url
            statusCode  = [int]$resp.StatusCode
            disponible  = ($resp.StatusCode -ge 200 -and $resp.StatusCode -lt 400)
            latenciaMs  = $sw.ElapsedMilliseconds
            detalle     = "HTTP $($resp.StatusCode)"
        }
    } catch {
        $sw.Stop()
        $code = 0
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
            $code = [int]$_.Exception.Response.StatusCode
        }
        $resultadosUrls += [PSCustomObject]@{
            nombre      = $u.Nombre
            url         = $u.Url
            statusCode  = $code
            disponible  = ($code -in @(401, 403)) # 401/403 confirma servicio vivo detrás de auth
            latenciaMs  = $sw.ElapsedMilliseconds
            detalle     = if ($code -gt 0) { "HTTP $code ($($_.Exception.Message))" } else { $_.Exception.Message }
        }
    }
}

# 2. Verificación de Base de Datos SQL Server (solo lectura)
$resultadoDb = [PSCustomObject]@{
    servidor   = $cfg['DB_SERVER']
    catalogo   = $cfg['DB_CATALOG']
    modoAuth   = if ($cfg['DB_AUTH_MODE']) { $cfg['DB_AUTH_MODE'] } else { 'SQL' }
    disponible = $false
    detalle    = "No configurado"
}
if ($cfg['DB_SERVER'] -and $cfg['DB_CATALOG'] -and $cfg['DB_SERVER'] -notmatch '<.*>') {
    $csb = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
    $csb["Data Source"] = $cfg['DB_SERVER']
    $csb["Initial Catalog"] = $cfg['DB_CATALOG']
    $csb["Connect Timeout"] = 10
    $csb["Encrypt"] = $false
    if ($resultadoDb.modoAuth -ieq 'WINDOWS') {
        $csb["Integrated Security"] = $true
    } else {
        $csb["User ID"] = $cfg['DB_USER']
        $csb["Password"] = $cfg['DB_PASS']
    }
    $conn = New-Object System.Data.SqlClient.SqlConnection($csb.ConnectionString)
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT CAST(@@SERVERNAME AS NVARCHAR(128)) + ' | ' + DB_NAME() + ' | ' + CONVERT(VARCHAR(19), GETDATE(), 120)"
        $val = [string]$cmd.ExecuteScalar()
        $resultadoDb.disponible = $true
        $resultadoDb.detalle = "Conectado OK ($val)"
    } catch {
        $resultadoDb.disponible = $false
        $resultadoDb.detalle = $_.Exception.Message
    } finally {
        if ($conn.State -ne 'Closed') { $conn.Close() }
    }
}

# 3. Verificación de Servicios Windows Críticos en SERVICES_HOST
$resultadosServicios = @()
$svcHost = $cfg['SERVICES_HOST']
if ($svcHost -and $svcHost -notmatch '<.*>' -and $cfg['WINDOWS_SERVICES']) {
    foreach ($entry in ($cfg['WINDOWS_SERVICES'] -split ',')) {
        $rawEntry = $entry.Trim()
        if (-not $rawEntry) { continue }
        $parts = $rawEntry -split '\|', 2
        $svcName = $parts[0].Trim()
        $svcRol  = if ($parts.Count -gt 1) { $parts[1].Trim() } else { "Servicio Windows crítico" }
        try {
            $s = Get-Service -ComputerName $svcHost -Name $svcName -ErrorAction Stop
            $resultadosServicios += [PSCustomObject]@{
                host       = $svcHost
                servicio   = $svcName
                rol        = $svcRol
                estado     = [string]$s.Status
                disponible = ([string]$s.Status -ieq 'Running')
            }
        } catch {
            $resultadosServicios += [PSCustomObject]@{
                host       = $svcHost
                servicio   = $svcName
                rol        = $svcRol
                estado     = "No disponible / inaccesible"
                disponible = $false
            }
        }
    }
}

$report = [PSCustomObject]@{
    codigoProyecto  = $proj
    cliente         = $cfg['CLIENT_NAME']
    aplicacion      = $cfg['APP_NAME']
    ambiente        = if ($cfg['ENVIRONMENT']) { $cfg['ENVIRONMENT'] } else { 'QA' }
    modoAuthPortal  = $cfg['PORTAL_AUTH_MODE']
    fechaUtc        = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    portales        = $resultadosUrls
    baseDatos       = $resultadoDb
    servicios       = $resultadosServicios
    resumenOk       = (
        (@($resultadosUrls | Where-Object { -not $_.disponible }).Count -eq 0) -and
        ($resultadoDb.disponible -or $resultadoDb.detalle -eq 'No configurado') -and
        (@($resultadosServicios | Where-Object { -not $_.disponible }).Count -eq 0)
    )
}

$json = $report | ConvertTo-Json -Depth 6
if ($OutputJsonPath) {
    $parent = Split-Path -Parent $OutputJsonPath
    if ($parent -and -not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    Set-Content -LiteralPath $OutputJsonPath -Value $json -Encoding UTF8
}
Write-Output $json
