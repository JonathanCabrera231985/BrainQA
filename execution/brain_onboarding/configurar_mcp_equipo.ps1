<#
.SYNOPSIS
    Instalador de 1 clic para conectar a cualquier técnico del equipo (QA, Dev, Mesa de Ayuda)
    al Brain Centralizado SIPE_AGENT_BRAIN en C50QWFRESE1MEDI:5443 (HTTPS seguro).
.DESCRIPTION
    1. Instala el certificado raíz interno SIPECOM (sipecom-brain-root-ca.cer) en el almacén de confianza del usuario.
    2. Prueba conectividad HTTPS contra https://C50QWFRESE1MEDI:5443/health.
    3. Registra/actualiza "sipe-agent-brain" en ~/.gemini/config/mcp_config.json preservando otros MCPs.
    4. Instala la regla global sipe-brain-rules.md y los skills sipe-qa-executor y sipe-repo-orchestrator.
#>
param(
    [string]$ServerUrl = "https://C50QWFRESE1MEDI:5443"
)

$ErrorActionPreference = "Stop"
$mcpUrl = "$ServerUrl/mcp"
$healthUrl = "$ServerUrl/health"

Write-Host "`n=== 0. Instalando Certificado Raíz de Confianza SIPECOM (HTTPS sin advertencias) ===" -ForegroundColor Cyan
$caCerLocal = Join-Path $PSScriptRoot "sipecom-brain-root-ca.cer"
if (-not (Test-Path -LiteralPath $caCerLocal)) {
    $caCerRemote = "\\C50QWFRESE1MEDI\c$\inetpub\SipeAgentBrain\onboarding\sipecom-brain-root-ca.cer"
    if (Test-Path -LiteralPath $caCerRemote) { $caCerLocal = $caCerRemote }
}
if (Test-Path -LiteralPath $caCerLocal) {
    $certObj = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($caCerLocal)
    $existsRoot = Get-ChildItem Cert:\CurrentUser\Root | Where-Object { $_.Thumbprint -eq $certObj.Thumbprint }
    if (-not $existsRoot) {
        Import-Certificate -FilePath $caCerLocal -CertStoreLocation "Cert:\CurrentUser\Root" | Out-Null
        Write-Host "  [OK] Certificado raíz SIPECOM instalado en Cert:\CurrentUser\Root ($($certObj.Thumbprint))" -ForegroundColor Green
    } else {
        Write-Host "  [OK] Certificado raíz SIPECOM ya estaba instalado en Cert:\CurrentUser\Root" -ForegroundColor Green
    }
} else {
    Write-Host "  [AVISO] No se encontró sipecom-brain-root-ca.cer junto al script." -ForegroundColor Yellow
}

Write-Host "`n=== 1. Validando conectividad con SIPE Agent Brain ($healthUrl) ===" -ForegroundColor Cyan
try {
    $health = Invoke-RestMethod -Uri $healthUrl -Method Get -TimeoutSec 10
    if ($null -ne $health.Servidor) {
        Write-Host ("  [OK] Conectado vía HTTPS seguro a {0} / {1} | Proyectos: {2} | Repos: {3} | Prompts: {4} | Casos QA: {5}" -f `
            $health.Servidor, $health.BaseDatos, $health.Proyectos, $health.Repositorios, $health.PromptsVigentes, $health.CasosQA) -ForegroundColor Green
    } else {
        Write-Host ("  [OK] Conectado vía HTTPS seguro a {0} (status: {1})" -f $ServerUrl, $health.status) -ForegroundColor Green
    }
} catch {
    Write-Host "  [ERROR] No se pudo conectar a $healthUrl. Verifica VPN/red interna y puerto TCP 5443." -ForegroundColor Red
    throw
}

Write-Host "`n=== 2. Configurando ~/.gemini/config/mcp_config.json ===" -ForegroundColor Cyan
$cfgDir = Join-Path $env:USERPROFILE ".gemini\config"
$mcpCfgPath = Join-Path $cfgDir "mcp_config.json"
if (-not (Test-Path $cfgDir)) { New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null }

$cfgObj = $null
if (Test-Path -LiteralPath $mcpCfgPath) {
    $raw = Get-Content -LiteralPath $mcpCfgPath -Raw -Encoding UTF8
    if (-not [string]::IsNullOrWhiteSpace($raw)) {
        $cfgObj = $raw | ConvertFrom-Json
    }
}
if ($null -eq $cfgObj) { $cfgObj = [PSCustomObject]@{} }
if (-not ($cfgObj.PSObject.Properties.Name -contains "mcpServers")) {
    $cfgObj | Add-Member -MemberType NoteProperty -Name "mcpServers" -Value ([PSCustomObject]@{})
}

$brainEntry = [PSCustomObject]@{ url = $mcpUrl }
if ($cfgObj.mcpServers.PSObject.Properties.Name -contains "sipe-agent-brain") {
    $cfgObj.mcpServers.'sipe-agent-brain' = $brainEntry
} else {
    $cfgObj.mcpServers | Add-Member -MemberType NoteProperty -Name "sipe-agent-brain" -Value $brainEntry
}

$jsonOut = $cfgObj | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($mcpCfgPath, $jsonOut, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "  [OK] Servidor MCP 'sipe-agent-brain' -> $mcpUrl guardado en $mcpCfgPath" -ForegroundColor Green

Write-Host "`n=== 3. Instalando regla global sipe-brain-rules.md ===" -ForegroundColor Cyan
$rulesDir = Join-Path $cfgDir "rules"
if (-not (Test-Path $rulesDir)) { New-Item -ItemType Directory -Path $rulesDir -Force | Out-Null }
$srcRule = Join-Path $PSScriptRoot "sipe-brain-rules.md"
$dstRule = Join-Path $rulesDir "sipe-brain-rules.md"
Copy-Item -LiteralPath $srcRule -Destination $dstRule -Force
Write-Host "  [OK] Regla global instalada en $dstRule" -ForegroundColor Green

Write-Host "`n=== 4. Instalando Agente Ejecutor QA (skill sipe-qa-executor + kit Word SIPECOM) ===" -ForegroundColor Cyan
$srcSkillDir = Join-Path $PSScriptRoot "skills\sipe-qa-executor"
if (Test-Path -LiteralPath $srcSkillDir) {
    $dstSkillDir = Join-Path $cfgDir "skills\sipe-qa-executor"
    if (-not (Test-Path $dstSkillDir)) { New-Item -ItemType Directory -Path $dstSkillDir -Force | Out-Null }
    Copy-Item -Path "$srcSkillDir\*" -Destination $dstSkillDir -Recurse -Force
    Write-Host "  [OK] Skill y scripts instalados en $dstSkillDir" -ForegroundColor Green
}

Write-Host "`n=== 5. Instalando Agente Orquestador de Repositorios (skill sipe-repo-orchestrator) ===" -ForegroundColor Cyan
$srcRepoSkillDir = Join-Path $PSScriptRoot "skills\sipe-repo-orchestrator"
if (Test-Path -LiteralPath $srcRepoSkillDir) {
    $dstRepoSkillDir = Join-Path $cfgDir "skills\sipe-repo-orchestrator"
    if (-not (Test-Path $dstRepoSkillDir)) { New-Item -ItemType Directory -Path $dstRepoSkillDir -Force | Out-Null }
    Copy-Item -Path "$srcRepoSkillDir\*" -Destination $dstRepoSkillDir -Recurse -Force
    Write-Host "  [OK] Skill y script sincronizador instalados en $dstRepoSkillDir" -ForegroundColor Green
}

Write-Host "`n=== LISTO! ===" -ForegroundColor Yellow
Write-Host "Abre Antigravity -> Additional Options (...) -> MCP Servers y verifica 'sipe-agent-brain' activo (18 tools)." -ForegroundColor White
