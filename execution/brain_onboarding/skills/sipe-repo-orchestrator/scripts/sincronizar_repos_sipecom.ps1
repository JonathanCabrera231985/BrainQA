<#
.SYNOPSIS
    Orquestador reutilizable de repositorios SIPECOM (sin PATs embebidos).
.DESCRIPTION
    Reemplaza los scripts heredados ExtraccionDeRepositorio.ps1 por proyecto.
    - Descubre repositorios desde Azure DevOps Server REST API o URLs Git explícitas.
    - Obtiene el PAT desde variable de entorno (SIPE_AZDEVOPS_PAT / AZDEVOPS_PAT) o prompt seguro (Read-Host -AsSecureString).
    - NUNCA persiste credenciales ni http.extraHeader en .git/config.
    - Configura opcionalmente el bundle CA corporativo (Windows Cert Store + Git CA bundle) en .tmp/ca-bundle-sipecom.pem.
    - Inicializa opcionalmente la estructura de 3 capas (directives/, execution/, Informes/, .tmp/, .gitignore).
    - Extrae inventario Git completo (rama activa, commit HEAD, mensaje, total archivos, ramas no fusionadas)
      en un archivo JSON compatible con la tool MCP sync_repositories de SIPE_AGENT_BRAIN.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$CodigoProyecto,

    [string]$ServidorAzureDevOps = "",
    [string]$ProyectoAzureDevOps = "",
    [string[]]$RepoUrls = @(),
    [string[]]$OnlyRepos = @(),

    [string]$CarpetaDestino = ".\Repositorios",
    [string]$RamaObjetivo = "main",
    [string]$ProjectRoot = "",

    [switch]$InitStructure,
    [switch]$SkipSslBundle,
    [switch]$SkipInteractivePrompt,

    [string]$OutputJsonPath = ""
)

$ErrorActionPreference = "Stop"

# --- Utilidades ---
function Write-Step([string]$msg) {
    Write-Host "`n=== $msg ===" -ForegroundColor Cyan
}

function Guess-RepoLayer([string]$repoName) {
    $n = $repoName.ToLowerInvariant()
    if ($n -match "api|backend|back|rest|soap|service|svc|ms-|micro") { return "API" }
    if ($n -match "web|front|ui|portal|app-web|spa|angular|react|blazor") { return "WEB" }
    if ($n -match "worker|job|batch|daemon|winservice|scheduler|cola|queue") { return "WORKER" }
    if ($n -match "bd|db|sql|database|script") { return "BD" }
    if ($n -match "mobile|movil|android|ios|flutter") { return "MOBILE" }
    if ($n -match "core|common|shared|lib|sdk|domain") { return "CORE" }
    return "OTRO"
}

function Convert-SecureStringToPlainText([System.Security.SecureString]$sec) {
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Initialize-ThreeLayerStructure([string]$rootPath) {
    Write-Step "Inicializando estructura estándar de 3 capas en $rootPath"
    foreach ($dir in @("directives", "execution", "Informes", ".tmp")) {
        $p = Join-Path $rootPath $dir
        if (-not (Test-Path -LiteralPath $p)) {
            New-Item -ItemType Directory -Path $p -Force | Out-Null
            Write-Host "  [CREADO] $dir\" -ForegroundColor Green
        } else {
            Write-Host "  [OK]     $dir\" -ForegroundColor DarkGray
        }
    }

    $gitignorePath = Join-Path $rootPath ".gitignore"
    if (-not (Test-Path -LiteralPath $gitignorePath)) {
        $gi = @(
            "# Secretos y credenciales locales (NUNCA versionar)"
            "*.env"
            "qa-env.*.env"
            "session-state.json"
            ""
            "# Artefactos temporales y compilaciones"
            ".tmp/"
            "bin/"
            "obj/"
            "node_modules/"
            "playwright-report/"
            "test-results/"
            "*.pem"
        ) -join "`r`n"
        [System.IO.File]::WriteAllText($gitignorePath, $gi + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "  [CREADO] .gitignore" -ForegroundColor Green
    } else {
        Write-Host "  [OK]     .gitignore ya existe (no sobrescrito)" -ForegroundColor DarkGray
    }
}

function Configure-CorporateCaBundle([string]$tmpDir) {
    $gitCaBase = "C:\Program Files\Git\usr\ssl\certs\ca-bundle.crt"
    if (-not (Test-Path -LiteralPath $gitCaBase)) {
        Write-Host "  [AVISO] No se encontró $gitCaBase; se omite armado de CA bundle OpenSSL." -ForegroundColor Yellow
        return
    }

    $caBundleOut = (Join-Path $tmpDir "ca-bundle-sipecom.pem") -replace '\\', '/'
    Copy-Item -LiteralPath $gitCaBase -Destination $caBundleOut -Force
    $sbCa = New-Object System.Text.StringBuilder
    [void]$sbCa.AppendLine("")
    $certs = Get-ChildItem Cert:\CurrentUser\Root, Cert:\CurrentUser\CA -ErrorAction SilentlyContinue | Sort-Object Thumbprint -Unique
    foreach ($cert in $certs) {
        [void]$sbCa.AppendLine("-----BEGIN CERTIFICATE-----")
        [void]$sbCa.AppendLine([Convert]::ToBase64String($cert.RawData, [Base64FormattingOptions]::InsertLineBreaks))
        [void]$sbCa.AppendLine("-----END CERTIFICATE-----")
    }
    [System.IO.File]::AppendAllText($caBundleOut, $sbCa.ToString(), [System.Text.Encoding]::ASCII)

    $env:GIT_CONFIG_COUNT = "2"
    $env:GIT_CONFIG_KEY_0 = "http.sslBackend"
    $env:GIT_CONFIG_VALUE_0 = "openssl"
    $env:GIT_CONFIG_KEY_1 = "http.sslCAInfo"
    $env:GIT_CONFIG_VALUE_1 = $caBundleOut
    Write-Host "  [OK] Bundle CA corporativo generado en $caBundleOut" -ForegroundColor Green
}

function Invoke-GitSafe([string[]]$gitArgs, [string]$authHeader) {
    $fullArgs = @()
    if (-not [string]::IsNullOrWhiteSpace($authHeader)) {
        $fullArgs += @("-c", "http.extraHeader=Authorization: Basic $authHeader")
    }
    $fullArgs += $gitArgs
    & git @fullArgs
}

function Get-RepoInventory([string]$repoPath, [string]$repoName, [string]$estado, [string]$mensaje) {
    $branch = ""
    $commitHash = ""
    $commitMsg = ""
    $totalFiles = 0
    $unmerged = @()

    if (Test-Path -LiteralPath (Join-Path $repoPath ".git")) {
        Push-Location $repoPath
        try {
            $branch = (git rev-parse --abbrev-ref HEAD 2>$null | Out-String).Trim()
            $commitHash = (git rev-parse HEAD 2>$null | Out-String).Trim()
            $commitMsg = (git log -1 --pretty=%s 2>$null | Out-String).Trim()
            $filesOut = git ls-files 2>$null
            if ($filesOut) { $totalFiles = @($filesOut).Count }

            $targetRef = if (-not [string]::IsNullOrWhiteSpace($branch) -and $branch -ne "HEAD") { $branch } else { "HEAD" }
            $unmergedRaw = git branch -r --no-merged $targetRef 2>$null
            if ($unmergedRaw) {
                $unmerged = @($unmergedRaw | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch "->" } | Select-Object -First 30)
            }
        } finally {
            Pop-Location
        }
    }

    return [PSCustomObject]@{
        nombreRepo            = $repoName
        tipoCapa              = Guess-RepoLayer $repoName
        ramaActiva            = $branch
        ultimoCommitHash      = $commitHash
        ultimoCommitMensaje   = $commitMsg
        totalArchivos         = $totalFiles
        ramasNoFusionadasJson = ($unmerged | ConvertTo-Json -Compress)
        estadoSincronizacion  = $estado
        detalle               = $mensaje
    }
}

# --- Inicio ---
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "Git no está instalado o no está disponible en PATH."
}

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = (Get-Location).Path
}
$tmpDir = Join-Path $ProjectRoot ".tmp"
if (-not (Test-Path -LiteralPath $tmpDir)) {
    New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
}
if ([string]::IsNullOrWhiteSpace($OutputJsonPath)) {
    $OutputJsonPath = Join-Path $tmpDir ("repo_sync_{0}.json" -f $CodigoProyecto)
}
if (-not (Test-Path -LiteralPath $CarpetaDestino)) {
    New-Item -ItemType Directory -Path $CarpetaDestino -Force | Out-Null
}
$destFull = (Resolve-Path -LiteralPath $CarpetaDestino).Path

if ($InitStructure) {
    Initialize-ThreeLayerStructure -rootPath $ProjectRoot
}

if (-not $SkipSslBundle) {
    Write-Step "Configurando cadena de confianza CA corporativa para Git"
    Configure-CorporateCaBundle -tmpDir $tmpDir
}

# --- Credenciales seguras (nunca hardcodeadas ni persistidas en .git/config) ---
$patPlain = $env:SIPE_AZDEVOPS_PAT
if ([string]::IsNullOrWhiteSpace($patPlain)) { $patPlain = $env:AZDEVOPS_PAT }

$needsPat = (-not [string]::IsNullOrWhiteSpace($ServidorAzureDevOps) -and -not [string]::IsNullOrWhiteSpace($ProyectoAzureDevOps))
if ([string]::IsNullOrWhiteSpace($patPlain) -and $needsPat -and -not $SkipInteractivePrompt) {
    Write-Step "Autenticación segura Azure DevOps (no se guarda en disco ni en Git)"
    $sec = Read-Host -Prompt "Ingresa tu PAT de Azure DevOps para $CodigoProyecto (Enter para omitir y usar credencial local)" -AsSecureString
    if ($null -ne $sec -and $sec.Length -gt 0) {
        $patPlain = Convert-SecureStringToPlainText $sec
    }
}

$authHeader = $null
$restHeaders = @{}
if (-not [string]::IsNullOrWhiteSpace($patPlain)) {
    $authHeader = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes(":$patPlain"))
    $restHeaders = @{ Authorization = "Basic $authHeader" }
}

# --- Descubrimiento de repositorios ---
$targets = @()
if ($RepoUrls.Count -gt 0) {
    foreach ($u in $RepoUrls) {
        $clean = $u.Trim()
        if ([string]::IsNullOrWhiteSpace($clean)) { continue }
        $name = [System.IO.Path]::GetFileNameWithoutExtension(($clean -replace '[\\/]+$', ''))
        if ([string]::IsNullOrWhiteSpace($name)) { $name = "repo" }
        $targets += [PSCustomObject]@{ Name = $name; Url = $clean }
    }
} elseif (-not [string]::IsNullOrWhiteSpace($ServidorAzureDevOps) -and -not [string]::IsNullOrWhiteSpace($ProyectoAzureDevOps)) {
    Write-Step "Consultando repositorios en Azure DevOps ($ProyectoAzureDevOps)"
    $srvClean = $ServidorAzureDevOps.TrimEnd('/')
    $apiUrl = "$srvClean/$ProyectoAzureDevOps/_apis/git/repositories?api-version=6.0"
    try {
        $resp = Invoke-RestMethod -Uri $apiUrl -Headers $restHeaders -Method Get -TimeoutSec 30
        foreach ($r in ($resp.value | Sort-Object name)) {
            $repoName = $r.name.Trim()
            $repoEscaped = [uri]::EscapeDataString($repoName)
            $targets += [PSCustomObject]@{
                Name = $repoName
                Url  = "$srvClean/$ProyectoAzureDevOps/_git/$repoEscaped"
            }
        }
    } catch {
        throw "Error al consultar API de Azure DevOps ($apiUrl): $($_.Exception.Message)"
    }
} else {
    Write-Step "Modo inventario local (sin consulta remota)"
    Get-ChildItem -LiteralPath $destFull -Directory | Sort-Object Name | ForEach-Object {
        if (Test-Path -LiteralPath (Join-Path $_.FullName ".git")) {
            $targets += [PSCustomObject]@{ Name = $_.Name; Url = "" }
        }
    }
}

if ($OnlyRepos.Count -gt 0) {
    $filterSet = @($OnlyRepos | ForEach-Object { $_.Trim().ToLowerInvariant() })
    $targets = @($targets | Where-Object { $filterSet -contains $_.Name.ToLowerInvariant() })
}

if ($targets.Count -eq 0) {
    Write-Host "No se encontraron repositorios para procesar." -ForegroundColor Yellow
}

# --- Clonación / Actualización / Inventario ---
Write-Step "Procesando $($targets.Count) repositorio(s) para $CodigoProyecto"
$results = @()

try {
    foreach ($t in $targets) {
        $repoName = $t.Name
        $repoUrl = $t.Url
        $localPath = Join-Path $destFull $repoName
        Write-Host "`n--- $repoName ---" -ForegroundColor White

        $estado = "SIN_CAMBIOS"
        $detalle = ""

        try {
            if (-not (Test-Path -LiteralPath $localPath)) {
                if ([string]::IsNullOrWhiteSpace($repoUrl)) {
                    $estado = "ERROR"
                    $detalle = "Ruta local inexistente y no se indicó URL de clonación."
                } else {
                    Write-Host "  Clonando..." -ForegroundColor Green
                    Invoke-GitSafe -gitArgs @("clone", $repoUrl, $localPath) -authHeader $authHeader | Out-Host
                    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $localPath ".git"))) {
                        $estado = "ERROR"
                        $detalle = "Fallo al clonar (código $LASTEXITCODE)."
                    } else {
                        $estado = "CLONADO"
                        $detalle = "Clonado exitosamente."
                    }
                }
            } else {
                Push-Location $localPath
                try {
                    $dirty = git status --porcelain 2>$null
                    if ($dirty) {
                        $estado = "OMITIDO_DIRTY"
                        $detalle = "Árbol de trabajo con cambios locales sin confirmar; no se ejecutó checkout/pull."
                        Write-Host "  [AVISO] $detalle" -ForegroundColor Yellow
                    } elseif (-not [string]::IsNullOrWhiteSpace($repoUrl)) {
                        Write-Host "  Actualizando (fetch --all --prune)..." -ForegroundColor Cyan
                        Invoke-GitSafe -gitArgs @("fetch", "--all", "--prune") -authHeader $authHeader | Out-Host
                        if ($LASTEXITCODE -ne 0) {
                            $estado = "ERROR"
                            $detalle = "Fallo en git fetch (código $LASTEXITCODE)."
                        } else {
                            $estado = "ACTUALIZADO"
                            $detalle = "Fetch completado."
                        }
                    } else {
                        $estado = "INVENTARIADO"
                        $detalle = "Inventario local leído sin operaciones remotas."
                    }
                } finally {
                    Pop-Location
                }
            }

            if ($estado -in @("CLONADO", "ACTUALIZADO") -and (Test-Path -LiteralPath (Join-Path $localPath ".git"))) {
                Push-Location $localPath
                try {
                    $remoteHeadExists = Invoke-GitSafe -gitArgs @("ls-remote", "--heads", "origin", $RamaObjetivo) -authHeader $authHeader 2>$null
                    if ($remoteHeadExists) {
                        git checkout $RamaObjetivo 2>$null | Out-Null
                        Invoke-GitSafe -gitArgs @("pull", "--ff-only", "origin", $RamaObjetivo) -authHeader $authHeader | Out-Host
                        if ($LASTEXITCODE -ne 0) {
                            $detalle += " Aviso: pull --ff-only no avanzó '$RamaObjetivo' (código $LASTEXITCODE)."
                        } else {
                            $detalle += " Rama '$RamaObjetivo' actualizada."
                        }
                    } else {
                        $currBranch = (git rev-parse --abbrev-ref HEAD 2>$null | Out-String).Trim()
                        $detalle += " Rama '$RamaObjetivo' no existe en remoto; se mantiene '$currBranch'."
                    }
                } finally {
                    Pop-Location
                }
            }
        } catch {
            $estado = "ERROR"
            $detalle = $_.Exception.Message
            Write-Host "  [ERROR] $detalle" -ForegroundColor Red
        }

        $results += Get-RepoInventory -repoPath $localPath -repoName $repoName -estado $estado -mensaje $detalle
    }
} finally {
    # Limpiar secretos de memoria
    $authHeader = $null
    $restHeaders = @{}
    $patPlain = $null
}

$summary = [PSCustomObject]@{
    codigoProyecto  = $CodigoProyecto
    generadoUtc     = (Get-Date).ToUniversalTime().ToString("o")
    ramaObjetivo    = $RamaObjetivo
    carpetaDestino  = $destFull
    totalProcesados = $results.Count
    errores         = @($results | Where-Object { $_.estadoSincronizacion -eq "ERROR" }).Count
    omitidosDirty   = @($results | Where-Object { $_.estadoSincronizacion -eq "OMITIDO_DIRTY" }).Count
    repositorios    = $results
}

$jsonDir = Split-Path -Parent $OutputJsonPath
if (-not [string]::IsNullOrWhiteSpace($jsonDir) -and -not (Test-Path -LiteralPath $jsonDir)) {
    New-Item -ItemType Directory -Path $jsonDir -Force | Out-Null
}
$jsonOut = $summary | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($OutputJsonPath, $jsonOut, (New-Object System.Text.UTF8Encoding($false)))

Write-Step "Resumen final"
Write-Host ("  Proyecto: {0} | Repos: {1} | Errores: {2} | Dirty omitidos: {3}" -f `
    $summary.codigoProyecto, $summary.totalProcesados, $summary.errores, $summary.omitidosDirty) -ForegroundColor Green
Write-Host "  Inventario JSON (listo para MCP sync_repositories): $OutputJsonPath" -ForegroundColor White
