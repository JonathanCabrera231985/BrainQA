<#
.SYNOPSIS
    Migrador determinista y tolerante a formatos históricos (.md / .xlsx con sharedStrings o inlineStr)
    hacia la base de datos centralizada SIPE_AGENT_BRAIN (SQL Server / Azure SQL).
#>
param(
    [Parameter(Mandatory=$true)][string]$ProjectPath,
    [Parameter(Mandatory=$true)][string]$CodigoCliente,
    [Parameter(Mandatory=$true)][string]$NombreCliente,
    [Parameter(Mandatory=$true)][string]$CodigoProyecto,
    [Parameter(Mandatory=$true)][string]$NombreAplicacion,
    [ValidateSet('MFT_BANCARIO','FACTURACION_ELECTRONICA','B2B_MULTIPAIS','MANUFACTURA_SAP','GENERICO')]
    [string]$DominioNegocio = 'GENERICO',
    [string]$ServidorAzureDevOps = 'https://azdevops1.sipecom.com/SIPEProyectos',
    [string]$RamaProductiva = 'main',
    [switch]$IncluirPromptsGlobales,
    [string]$OutputSqlPath = ""
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Escape-Sql {
    param([string]$Text, [int]$MaxLen = 0)
    if ($null -eq $Text) { return "NULL" }
    $t = $Text.Trim()
    if ($MaxLen -gt 0 -and $t.Length -gt $MaxLen) { $t = $t.Substring(0, $MaxLen) }
    return "N'" + ($t -replace "'", "''") + "'"
}

function Get-StringSha256 {
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $hash = $sha.ComputeHash($bytes)
    return ([BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
}

function Read-ZipText {
    param($Zip, [string]$EntryName)
    $e = $Zip.GetEntry($EntryName)
    if (-not $e) { return $null }
    $sr = New-Object System.IO.StreamReader($e.Open())
    $txt = $sr.ReadToEnd()
    $sr.Close()
    return $txt
}

$outDir = Split-Path -Parent $OutputSqlPath
if ([string]::IsNullOrWhiteSpace($OutputSqlPath)) {
    $tmpDir = Join-Path $ProjectPath ".tmp"
    if (-not (Test-Path $tmpDir)) { New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null }
    $OutputSqlPath = Join-Path $tmpDir "migracion_$CodigoProyecto.sql"
} elseif (-not (Test-Path $outDir)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
}

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine("/* ============================================================================")
[void]$sb.AppendLine("   Script de Migración Idempotente -> SIPE_AGENT_BRAIN")
[void]$sb.AppendLine("   Proyecto origen : $ProjectPath")
[void]$sb.AppendLine("   Generado UTC    : $([DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ss'))")
[void]$sb.AppendLine("   ============================================================================ */")
[void]$sb.AppendLine("USE [SIPE_AGENT_BRAIN];")
[void]$sb.AppendLine("SET NOCOUNT ON; SET XACT_ABORT ON;")
[void]$sb.AppendLine("GO`n")

[void]$sb.AppendLine("-- 1. CLIENTE Y PROYECTO")
[void]$sb.AppendLine("DECLARE @IdCliente INT, @IdProyecto INT;")
[void]$sb.AppendLine("IF NOT EXISTS (SELECT 1 FROM core.Cliente WHERE CodigoCliente = '$CodigoCliente')")
[void]$sb.AppendLine("    INSERT INTO core.Cliente (CodigoCliente, NombreCliente) VALUES ('$CodigoCliente', $(Escape-Sql $NombreCliente 150));")
[void]$sb.AppendLine("SELECT @IdCliente = IdCliente FROM core.Cliente WHERE CodigoCliente = '$CodigoCliente';")
[void]$sb.AppendLine("IF NOT EXISTS (SELECT 1 FROM core.Proyecto WHERE CodigoProyecto = '$CodigoProyecto')")
[void]$sb.AppendLine("    INSERT INTO core.Proyecto (IdCliente, CodigoProyecto, NombreAplicacion, DominioNegocio, ServidorAzureDevOps, ProyectoAzureDevOps, RamaProductivaConfirmada)")
[void]$sb.AppendLine("    VALUES (@IdCliente, '$CodigoProyecto', $(Escape-Sql $NombreAplicacion 150), '$DominioNegocio', $(Escape-Sql $ServidorAzureDevOps 300), '$CodigoProyecto', $(Escape-Sql $RamaProductiva 120));")
[void]$sb.AppendLine("SELECT @IdProyecto = IdProyecto FROM core.Proyecto WHERE CodigoProyecto = '$CodigoProyecto';`n")

$stats = [ordered]@{ Prompts = 0; Aprendizajes = 0; Directivas = 0; Repositorios = 0; CasosQA = 0; Checklists = 0 }

# 2. Prompts Globales (opcional)
if ($IncluirPromptsGlobales) {
    $promptMap = @(
        @{ File = "Prompt Agentico.md"; Code = "AGENTICO_3CAPAS"; Name = "Arquitectura Agéntica 3 Capas"; Cat = "ORQUESTACION" },
        @{ File = "Prompt Crea Casos de Pruebas.md"; Code = "QA_SENIOR_TEST_GEN"; Name = "QA Senior Test Generator"; Cat = "QA" }
    )
    [void]$sb.AppendLine("-- 2. PROMPTS MAESTROS UNIFICADOS")
    foreach ($pm in $promptMap) {
        $fp = Join-Path $ProjectPath $pm.File
        if (Test-Path -LiteralPath $fp) {
            $content = Get-Content -LiteralPath $fp -Raw -Encoding UTF8
            $hash = Get-StringSha256 $content
            [void]$sb.AppendLine("DECLARE @IdPrompt_$($pm.Code) INT;")
            [void]$sb.AppendLine("IF NOT EXISTS (SELECT 1 FROM prompt.PromptMaestro WHERE CodigoPrompt = '$($pm.Code)')")
            [void]$sb.AppendLine("    INSERT INTO prompt.PromptMaestro (CodigoPrompt, Nombre, Categoria, Alcance) VALUES ('$($pm.Code)', $(Escape-Sql $pm.Name 150), '$($pm.Cat)', 'GLOBAL');")
            [void]$sb.AppendLine("SELECT @IdPrompt_$($pm.Code) = IdPrompt FROM prompt.PromptMaestro WHERE CodigoPrompt = '$($pm.Code)';")
            [void]$sb.AppendLine("IF NOT EXISTS (SELECT 1 FROM prompt.PromptVersion WHERE IdPrompt = @IdPrompt_$($pm.Code) AND Sha256Hash = '$hash')")
            [void]$sb.AppendLine("BEGIN")
            [void]$sb.AppendLine("    UPDATE prompt.PromptVersion SET EsVigente = 0 WHERE IdPrompt = @IdPrompt_$($pm.Code) AND EsVigente = 1;")
            [void]$sb.AppendLine("    INSERT INTO prompt.PromptVersion (IdPrompt, NumeroVersion, ContenidoMarkdown, Sha256Hash, EsVigente, NotasCambio)")
            [void]$sb.AppendLine("    VALUES (@IdPrompt_$($pm.Code), '1.0.0', $(Escape-Sql $content), '$hash', 1, N'Migración inicial desde $($pm.File)');")
            [void]$sb.AppendLine("END`n")
            $stats.Prompts++
        }
    }
}

# 3. Aprendizajes desde Prompt Agentico.md / AGENTS.md / GEMINI.md / CLAUDE.md
$agentMd = @("Prompt Agentico.md","AGENTS.md","GEMINI.md","CLAUDE.md") | ForEach-Object { Join-Path $ProjectPath $_ } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if ($agentMd) {
    [void]$sb.AppendLine("-- 3. APRENDIZAJES (MEMORIA CONTINUA)")
    $lines = Get-Content -LiteralPath $agentMd -Encoding UTF8
    foreach ($line in $lines) {
        if ($line -match '^- \*\*(\d{4}-\d{2}-\d{2})\s*[—-]\s*\[([^\]]+)\]:\*\*\s*(.+?)\s*\*\*Por qu[eé] importa:\*\*\s*(.+)$') {
            $fecha = $Matches[1]
            $tema  = $Matches[2].Trim()
            $desc  = $Matches[3].Trim()
            $imp   = $Matches[4].Trim()
            $cat   = if ($tema -match 'RCA|Saturaci|Ticket') { 'RCA' } elseif ($tema -match 'Matriz QA|Casos') { 'QA' } elseif ($tema -match 'Extracci|Inicializaci|Workspace') { 'DEVOPS' } else { 'ARQUITECTURA' }
            $projParam = if ($tema -match [regex]::Escape($CodigoProyecto) -or $desc -match [regex]::Escape($CodigoProyecto) -or $tema -match [regex]::Escape($NombreCliente)) { "'$CodigoProyecto'" } else { "NULL" }
            [void]$sb.AppendLine("EXEC brain.usp_RegistrarAprendizaje @CodigoProyecto=$projParam, @FechaRegistro='$fecha', @TemaCorto=$(Escape-Sql $tema 200), @Descripcion=$(Escape-Sql $desc), @PorQueImporta=$(Escape-Sql $imp 1000), @Categoria='$cat', @Origen='CLI_MIGRACION';")
            $stats.Aprendizajes++
        }
    }
    [void]$sb.AppendLine("")
}

# 4. Directivas desde directives/*.md
$dirFolder = Join-Path $ProjectPath "directives"
if (Test-Path -LiteralPath $dirFolder) {
    [void]$sb.AppendLine("-- 4. DIRECTIVAS TÉCNICAS")
    $dirIdx = 0
    foreach ($df in (Get-ChildItem -LiteralPath $dirFolder -Filter "*.md" -File)) {
        if ($df.Name -in @('arquitectura_brain_centralizado_sql.md','README.md')) { continue }
        $content = Get-Content -LiteralPath $df.FullName -Raw -Encoding UTF8
        if ([string]::IsNullOrWhiteSpace($content)) { continue }
        $dirIdx++
        $hash = Get-StringSha256 $content
        $code = ([System.IO.Path]::GetFileNameWithoutExtension($df.Name).ToUpperInvariant() -replace '[^A-Z0-9_]','_')
        if ($code.Length -gt 60) { $code = $code.Substring(0,60) }
        $titulo = (($content -split "`r?`n" | Where-Object { $_ -match '^#\s+' } | Select-Object -First 1) -replace '^#\s+','').Trim()
        if (-not $titulo) { $titulo = $df.BaseName }
        [void]$sb.AppendLine("IF NOT EXISTS (SELECT 1 FROM brain.Directiva WHERE IdProyecto = @IdProyecto AND CodigoDirectiva = '$code' AND Sha256Hash = '$hash')")
        [void]$sb.AppendLine("BEGIN")
        [void]$sb.AppendLine("    DECLARE @NextVer_$dirIdx INT = ISNULL((SELECT MAX(Version) FROM brain.Directiva WHERE IdProyecto = @IdProyecto AND CodigoDirectiva = '$code'), 0) + 1;")
        [void]$sb.AppendLine("    UPDATE brain.Directiva SET EsVigente = 0 WHERE IdProyecto = @IdProyecto AND CodigoDirectiva = '$code' AND EsVigente = 1;")
        [void]$sb.AppendLine("    INSERT INTO brain.Directiva (IdProyecto, CodigoDirectiva, Titulo, TipoDirectiva, RamaAnalizada, ContenidoMarkdown, Version, Sha256Hash, EsVigente)")
        [void]$sb.AppendLine("    VALUES (@IdProyecto, '$code', $(Escape-Sql $titulo 200), 'ARQUITECTURA_QA', $(Escape-Sql $RamaProductiva 120), $(Escape-Sql $content), @NextVer_$dirIdx, '$hash', 1);")
        [void]$sb.AppendLine("END`n")
        $stats.Directivas++
    }
}

# 5. Repositorios Git en FuentesMain/Repositorios/* o FuentesMain/*
$reposFolder = Join-Path $ProjectPath "FuentesMain\Repositorios"
if (-not (Test-Path -LiteralPath $reposFolder)) { $reposFolder = Join-Path $ProjectPath "FuentesMain" }
if (Test-Path -LiteralPath $reposFolder) {
    [void]$sb.AppendLine("-- 5. REPOSITORIOS GIT")
    foreach ($r in (Get-ChildItem -LiteralPath $reposFolder -Directory)) {
        if ($r.Name -in @('Repositorios','.tmp')) { continue }
        $branch = $RamaProductiva; $commit = $null; $msg = $null; $jsonBranches = "[]"
        if (Test-Path (Join-Path $r.FullName ".git")) {
            Push-Location $r.FullName
            $prevEap = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            try {
                $bOut = git rev-parse --abbrev-ref HEAD 2>$null
                if ($LASTEXITCODE -eq 0 -and $bOut) { $branch = ($bOut | Select-Object -First 1).Trim() }
                $cOut = git rev-parse --short HEAD 2>$null
                if ($LASTEXITCODE -eq 0 -and $cOut) { $commit = ($cOut | Select-Object -First 1).Trim() }
                $mOut = git log -1 --pretty=format:"%s" 2>$null
                if ($LASTEXITCODE -eq 0 -and $mOut) { $msg = ($mOut | Select-Object -First 1).Trim() }
                $rBranches = @(git branch -r 2>$null | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '->|origin/main$|origin/develop$' })
                if ($rBranches.Count -gt 0) { $jsonBranches = ($rBranches | ConvertTo-Json -Compress) }
            } finally {
                $ErrorActionPreference = $prevEap
                Pop-Location
            }
        }
        $capa = if ($r.Name -match 'db') { 'DB' } elseif ($r.Name -match 'web|portal|front|angular') { 'WEB' } elseif ($r.Name -match 'pda|mobile|app') { 'MOBILE' } elseif ($r.Name -match 'api|gateway') { 'API' } elseif ($r.Name -match 'serv|worker|batch|task') { 'SERVICIOS' } else { 'OTRO' }
        [void]$sb.AppendLine("MERGE core.Repositorio AS tgt USING (SELECT @IdProyecto AS IdProyecto, $(Escape-Sql $r.Name 120) AS NombreRepo) AS src")
        [void]$sb.AppendLine("ON tgt.IdProyecto = src.IdProyecto AND tgt.NombreRepo = src.NombreRepo")
        [void]$sb.AppendLine("WHEN MATCHED THEN UPDATE SET RamaActiva=$(Escape-Sql $branch 120), UltimoCommitHash=$(Escape-Sql $commit 40), UltimoCommitMensaje=$(Escape-Sql $msg 300), RamasNoFusionadasJson=$(Escape-Sql $jsonBranches), FechaSincronizacionUtc=SYSUTCDATETIME()")
        [void]$sb.AppendLine("WHEN NOT MATCHED THEN INSERT (IdProyecto, NombreRepo, TipoCapa, RamaActiva, UltimoCommitHash, UltimoCommitMensaje, RamasNoFusionadasJson) VALUES (@IdProyecto, $(Escape-Sql $r.Name 120), '$capa', $(Escape-Sql $branch 120), $(Escape-Sql $commit 40), $(Escape-Sql $msg 300), $(Escape-Sql $jsonBranches));")
        $stats.Repositorios++
    }
    [void]$sb.AppendLine("")
}

# 6. Matriz QA más reciente en Documentacion/Casos de Prueba (o variantes) *.xlsx
$qaFolder = @(
    (Join-Path $ProjectPath "Documentacion\Casos de Prueba"),
    (Join-Path $ProjectPath "Documentacion\CasosdePruebas"),
    (Join-Path $ProjectPath "Documentacion\Casos de Pruebas"),
    (Join-Path $ProjectPath "Documentación\Casos de Prueba"),
    (Join-Path $ProjectPath "Casos de Prueba")
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if ($qaFolder) {
    $xlsx = Get-ChildItem -LiteralPath $qaFolder -Filter "*.xlsx" -File | Where-Object { $_.Name -notlike '~$*' } | Sort-Object Length -Descending | Select-Object -First 1
    if ($xlsx) {
        [void]$sb.AppendLine("-- 6. SUITE Y CASOS DE PRUEBA QA (desde $($xlsx.Name))")
        $z = [System.IO.Compression.ZipFile]::OpenRead($xlsx.FullName)
        try {
            $shared = @()
            $ssTxt = Read-ZipText $z "xl/sharedStrings.xml"
            if ($ssTxt) {
                [xml]$ssXml = $ssTxt
                foreach ($si in $ssXml.sst.si) { $shared += [string]$si.InnerText }
            }

            $s1Txt = Read-ZipText $z "xl/worksheets/sheet1.xml"
            if ($s1Txt) {
                [xml]$s1 = $s1Txt
                $rows = @($s1.worksheet.sheetData.row | Where-Object { [int]$_.r -ge 2 })

                $baseCnt = 0; $newCnt = 0; $autoCnt = 0; $loadCnt = 0
                $seenIds = @{}
                $parsedCases = New-Object System.Collections.Generic.List[object]

                foreach ($row in $rows) {
                    $cols = @{}
                    $colAStyle = ""
                    foreach ($c in $row.c) {
                        $col = ($c.r -replace '\d','')
                        if ($col -eq 'A') { $colAStyle = $c.s }
                        $val = if ($c.t -eq 's' -and $null -ne $c.v) { $shared[[int]$c.v] } elseif ($c.t -eq 'inlineStr') { [string]$c.is.InnerText } else { [string]$c.v }
                        $cols[$col] = [string]$val
                    }
                    if ([string]::IsNullOrWhiteSpace($cols['A']) -and [string]::IsNullOrWhiteSpace($cols['B'])) { continue }

                    $esNuevo = ($colAStyle -eq '5')
                    if ($esNuevo) { $newCnt++ } else { $baseCnt++ }

                    $obs = [string]$cols['L']
                    $tcId = if ($obs -match '\[ID:\s*([^\]]+)\]') { $Matches[1].Trim() } elseif ($obs -match '(TC-[A-Z0-9_-]+)') { $Matches[1].Trim() } else { "TC-$CodigoProyecto-$($row.r)" }
                    if ($tcId.Length -gt 34) { $tcId = $tcId.Substring(0,34) }
                    if ($seenIds.ContainsKey($tcId)) { $tcId = "$tcId-R$($row.r)" }
                    $seenIds[$tcId] = $true

                    $esCarga = ($obs -match 'JMeter|K6')
                    $esAuto  = ($obs -match '\[Automatizable:\s*S[ií]') -and (-not $esCarga)
                    $tool    = if ($obs -match '\[Automatizable:\s*S[ií]\s*-\s*([^:\]]+)') { $Matches[1].Trim() } else { $null }
                    if ($esCarga) { $loadCnt++ } elseif ($esAuto) { $autoCnt++ }

                    $tipoPr = if ($cols['D'] -match 'Negativo|-') { 'Negativo(-)' } else { 'Positivo(+)' }
                    $crit   = if ($cols['F'] -match 'Alta|Cr') { 'Alta' } elseif ($cols['F'] -match 'Baja') { 'Baja' } else { 'Media' }

                    $parsedCases.Add([PSCustomObject]@{
                        Codigo=$tcId;
                        A=$(if($cols['A']){$cols['A']}else{$cols['B']});
                        B=$(if($cols['B']){$cols['B']}else{$cols['A']});
                        C=$(if($cols['C']){$cols['C']}else{'Local'});
                        D=$tipoPr;
                        E=$(if($cols['E']){$cols['E']}else{'Portal Web'});
                        F=$crit;
                        G=$(if($cols['G']){$cols['G']}else{'Administrativo'});
                        H=$(if($cols['H']){$cols['H']}else{'Pendiente'});
                        I=$(if($cols['I']){$cols['I']}else{'N/A'});
                        J=$(if($cols['J']){$cols['J']}else{'N/A'});
                        K=$(if($cols['K']){$cols['K']}else{'N/A'});
                        L=$obs;
                        EsNuevo=$esNuevo; EsAuto=$esAuto; Tool=$tool; EsCarga=$esCarga
                    })
                }

                if ($parsedCases.Count -gt 0) {
                    $tot = $baseCnt + $newCnt
                    $hDis = [math]::Round($tot * 0.5, 2)
                    $hEje = [math]::Round($tot * 0.25, 2)
                    $hAut = [math]::Round($autoCnt * 1.5, 2)
                    $hCar = [math]::Round($loadCnt * 3.0, 2)

                    [void]$sb.AppendLine("BEGIN TRAN;")
                    [void]$sb.AppendLine("DECLARE @IdSuite INT;")
                    [void]$sb.AppendLine("UPDATE qa.SuitePrueba SET EsVigente = 0 WHERE IdProyecto = @IdProyecto AND EsVigente = 1;")
                    [void]$sb.AppendLine("INSERT INTO qa.SuitePrueba (IdProyecto, NombreSuite, RamaCodigoBase, CasosBaseSaneados, CasosNuevos, CasosAutomatizables, EscenariosCarga, HorasDiseno, HorasEjecucion, HorasAutoFuncional, HorasAutoCarga, ArchivoExcelExportado, EsVigente)")
                    [void]$sb.AppendLine("VALUES (@IdProyecto, $(Escape-Sql "Suite QA $CodigoProyecto" 150), $(Escape-Sql $RamaProductiva 120), $baseCnt, $newCnt, $autoCnt, $loadCnt, $hDis, $hEje, $hAut, $hCar, $(Escape-Sql $xlsx.Name 260), 1);")
                    [void]$sb.AppendLine("SET @IdSuite = SCOPE_IDENTITY();")

                    foreach ($pc in $parsedCases) {
                        $bNuevo = if ($pc.EsNuevo) { 1 } else { 0 }
                        $bAuto  = if ($pc.EsAuto)  { 1 } else { 0 }
                        $bCarga = if ($pc.EsCarga) { 1 } else { 0 }
                        [void]$sb.AppendLine("INSERT INTO qa.CasoPrueba (IdSuite, CodigoTC, Escenario, NombreCaso, TipoCaso, TipoPrueba, Modulo, Criticidad, TipoUsuario, EstadoCaso, Pasos, Validaciones, ResultadoEsperado, Observaciones, EsNuevo, EsAutomatizable, HerramientaAuto, EsCarga) VALUES (@IdSuite, $(Escape-Sql $pc.Codigo 40), $(Escape-Sql $pc.A 250), $(Escape-Sql $pc.B 300), $(Escape-Sql $pc.C 30), '$($pc.D)', $(Escape-Sql $pc.E 100), '$($pc.F)', $(Escape-Sql $pc.G 60), $(Escape-Sql $pc.H 20), $(Escape-Sql $pc.I), $(Escape-Sql $pc.J), $(Escape-Sql $pc.K), $(Escape-Sql $pc.L), $bNuevo, $bAuto, $(Escape-Sql $pc.Tool 100), $bCarga);")
                        $stats.CasosQA++
                    }

                    $s2Txt = Read-ZipText $z "xl/worksheets/sheet2.xml"
                    if ($s2Txt) {
                        [xml]$s2 = $s2Txt
                        $ordenChk = 1
                        foreach ($r2 in $s2.worksheet.sheetData.row) {
                            $c2 = @{}
                            foreach ($cell in $r2.c) {
                                $col = ($cell.r -replace '\d','')
                                $c2[$col] = if ($cell.t -eq 's' -and $null -ne $cell.v) { $shared[[int]$cell.v] } elseif ($cell.t -eq 'inlineStr') { [string]$cell.is.InnerText } else { [string]$cell.v }
                            }
                            $faseRaw = [string]$c2['A']
                            $faseDb = if ($faseRaw -match 'Pre-ejecuci') { 'PRE_EJECUCION' } elseif ($faseRaw -match 'Durante') { 'DURANTE_EJECUCION' } elseif ($faseRaw -match 'Post-ejecuci') { 'POST_EJECUCION' } else { $null }
                            if ($faseDb -and $c2['B']) {
                                $estChk = if ($c2['C'] -in @('Pendiente','Completado','Bloqueado','N/A')) { $c2['C'] } else { 'Pendiente' }
                                [void]$sb.AppendLine("INSERT INTO qa.ChecklistOperativo (IdSuite, FaseTemporal, OrdenItem, ItemControl, Estado, CriterioVerificacion) VALUES (@IdSuite, '$faseDb', $ordenChk, $(Escape-Sql $c2['B'] 200), '$estChk', $(Escape-Sql $(if($c2['D']){$c2['D']}else{'N/A'})));")
                                $ordenChk++
                                $stats.Checklists++
                            }
                        }
                    }
                    [void]$sb.AppendLine("COMMIT TRAN;")
                }
            }
        } finally {
            $z.Dispose()
        }
    }
}

[void]$sb.AppendLine("GO")
[System.IO.File]::WriteAllText($OutputSqlPath, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

Write-Output ("OK [{0}] -> Prompts={1} Apr={2} Dir={3} Repos={4} CasosQA={5} Chk={6}" -f $CodigoProyecto, $stats.Prompts, $stats.Aprendizajes, $stats.Directivas, $stats.Repositorios, $stats.CasosQA, $stats.Checklists)
