<#
.SYNOPSIS
    Generador determinista de Informe de Pruebas de Aceptación (QA - IPA) en formato
    corporativo Word (.docx) de SIPECOM S.A. usando OpenXML puro (.NET ZipArchive).
    Soporta logo oficial SIPECOM en encabezado, portada corporativa, tablas de elaboración
    y revisión, resumen ejecutivo KPI, verificación de entorno/servicios, fichas por caso,
    capturas PNG embebidas y bloques XML resaltados.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$InputJsonPath,

    [string]$OutputDocxPath = "",
    [string]$LogoPath = "",
    [switch]$SplitByStatus
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.Drawing

if (-not (Test-Path -LiteralPath $InputJsonPath)) {
    throw "No existe el archivo JSON de resultados: $InputJsonPath"
}
if (-not $LogoPath) {
    $LogoPath = Join-Path $PSScriptRoot "assets\logo_sipecom.png"
}

$data = Get-Content -LiteralPath $InputJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json

function Esc([string]$s) {
    if ($null -eq $s) { return "" }
    return [System.Security.SecurityElement]::Escape($s)
}

function Add-ZipEntry($archive, [string]$entryName, [byte[]]$bytes) {
    $e = $archive.CreateEntry($entryName, [System.IO.Compression.CompressionLevel]::Optimal)
    $s = $e.Open()
    try { $s.Write($bytes, 0, $bytes.Length) } finally { $s.Close() }
}

function Add-ZipText($archive, [string]$entryName, [string]$text) {
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    Add-ZipEntry $archive $entryName ($utf8NoBom.GetBytes($text))
}

function New-ParagraphXml([string]$text, [hashtable]$opts = @{}) {
    $bold   = if ($opts.ContainsKey('bold') -and $opts.bold) { "<w:b/>" } else { "" }
    $color  = if ($opts.ContainsKey('color') -and $opts.color) { "<w:color w:val=`"$($opts.color)`"/>" } else { "" }
    $size   = if ($opts.ContainsKey('size') -and $opts.size) { "<w:sz w:val=`"$($opts.size)`"/><w:szCs w:val=`"$($opts.size)`"/>" } else { "<w:sz w:val=`"20`"/><w:szCs w:val=`"20`"/>" }
    $font   = if ($opts.ContainsKey('font') -and $opts.font) { "<w:rFonts w:ascii=`"$($opts.font)`" w:hAnsi=`"$($opts.font)`"/>" } else { "<w:rFonts w:ascii=`"Calibri`" w:hAnsi=`"Calibri`"/>" }
    $align  = if ($opts.ContainsKey('align') -and $opts.align) { "<w:jc w:val=`"$($opts.align)`"/>" } else { "" }
    $before = if ($opts.ContainsKey('before')) { $opts.before } else { 40 }
    $after  = if ($opts.ContainsKey('after'))  { $opts.after }  else { 80 }
    $shd    = if ($opts.ContainsKey('fill') -and $opts.fill) { "<w:shd w:val=`"clear`" w:color=`"auto`" w:fill=`"$($opts.fill)`"/>" } else { "" }
    $pb     = if ($opts.ContainsKey('pageBreak') -and $opts.pageBreak) { "<w:pageBreakBefore/>" } else { "" }

    $lines = ([string]$text) -split "\r?\n"
    $runs = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($i -gt 0) { [void]$runs.Append("<w:r><w:br/></w:r>") }
        [void]$runs.Append("<w:r><w:rPr>$font$bold$color$size</w:rPr><w:t xml:space=`"preserve`">$(Esc $lines[$i])</w:t></w:r>")
    }
    return "<w:p><w:pPr>$pb$align$shd<w:spacing w:before=`"$before`" w:after=`"$after`"/></w:pPr>$($runs.ToString())</w:p>"
}

function New-TableXml($rows, [int[]]$colWidthsTwips = @()) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/><w:tblBorders>')
    [void]$sb.Append('<w:top w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/>')
    [void]$sb.Append('<w:left w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/>')
    [void]$sb.Append('<w:bottom w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/>')
    [void]$sb.Append('<w:right w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/>')
    [void]$sb.Append('<w:insideH w:val="single" w:sz="4" w:space="0" w:color="D9D9D9"/>')
    [void]$sb.Append('<w:insideV w:val="single" w:sz="4" w:space="0" w:color="D9D9D9"/>')
    [void]$sb.Append('</w:tblBorders><w:tblCellMar><w:top w:w="70" w:type="dxa"/><w:left w:w="110" w:type="dxa"/><w:bottom w:w="70" w:type="dxa"/><w:right w:w="110" w:type="dxa"/></w:tblCellMar></w:tblPr>')

    if ($colWidthsTwips.Count -gt 0) {
        [void]$sb.Append('<w:tblGrid>')
        foreach ($w in $colWidthsTwips) { [void]$sb.Append("<w:gridCol w:w=`"$w`"/>") }
        [void]$sb.Append('</w:tblGrid>')
    }

    foreach ($row in $rows) {
        [void]$sb.Append('<w:tr>')
        foreach ($cell in $row) {
            $txt   = [string]$cell.text
            $fill  = if ($cell.fill) { "<w:shd w:val=`"clear`" w:color=`"auto`" w:fill=`"$($cell.fill)`"/>" } else { "" }
            $span  = if ($cell.span -and [int]$cell.span -gt 1) { "<w:gridSpan w:val=`"$($cell.span)`"/>" } else { "" }
            $align = if ($cell.align) { $cell.align } else { "left" }
            $bold  = if ($cell.bold) { $true } else { $false }
            $color = if ($cell.color) { $cell.color } else { "1F2937" }
            $size  = if ($cell.size) { $cell.size } else { 18 }
            [void]$sb.Append("<w:tc><w:tcPr>$span$fill<w:vAlign w:val=`"center`"/></w:tcPr>")
            [void]$sb.Append((New-ParagraphXml $txt @{ bold = $bold; color = $color; size = $size; align = $align; before = 20; after = 20 }))
            [void]$sb.Append('</w:tc>')
        }
        [void]$sb.Append('</w:tr>')
    }
    [void]$sb.Append('</w:tbl>')
    return $sb.ToString()
}

function Build-SipecomDocx($docData, $casesSubset, [string]$titleOverride, [string]$targetPath) {
    $mediaItems = New-Object System.Collections.Generic.List[object]
    $imgCounter = 1
    $docRels = New-Object System.Collections.Generic.List[object]
    $nextRelId = 3 # rId1 = header1, rId2 = footer1

    function Register-Image([byte[]]$bytes, [int]$maxWidthPx = 560) {
        $script:imgCounter++
        $name = "image$($script:imgCounter).png"
        $rId  = "rId$($script:nextRelId)"
        $script:nextRelId++
        $wPx = $maxWidthPx; $hPx = [int]($maxWidthPx * 0.5625)
        try {
            $ms = New-Object System.IO.MemoryStream(,$bytes)
            $bmp = [System.Drawing.Image]::FromStream($ms)
            if ($bmp.Width -gt 0 -and $bmp.Height -gt 0) {
                $scale = if ($bmp.Width -gt $maxWidthPx) { $maxWidthPx / [double]$bmp.Width } else { 1.0 }
                $wPx = [int]([Math]::Round($bmp.Width * $scale))
                $hPx = [int]([Math]::Round($bmp.Height * $scale))
            }
            $bmp.Dispose(); $ms.Dispose()
        } catch { }
        $mediaItems.Add([PSCustomObject]@{ Path = "word/media/$name"; Bytes = $bytes })
        $docRels.Add([PSCustomObject]@{ Id = $rId; Target = "media/$name" })
        $cx = $wPx * 9525
        $cy = $hPx * 9525
        return "<w:p><w:pPr><w:jc w:val=`"center`"/><w:spacing w:before=`"60`" w:after=`"100`"/></w:pPr><w:r><w:drawing><wp:inline xmlns:wp=`"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing`" xmlns:a=`"http://schemas.openxmlformats.org/drawingml/2006/main`" xmlns:pic=`"http://schemas.openxmlformats.org/drawingml/2006/picture`"><wp:extent cx=`"$cx`" cy=`"$cy`"/><wp:docPr id=`"$($script:imgCounter)`" name=`"$name`"/><a:graphic><a:graphicData uri=`"http://schemas.openxmlformats.org/drawingml/2006/picture`"><pic:pic><pic:nvPicPr><pic:cNvPr id=`"$($script:imgCounter)`" name=`"$name`"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip xmlns:r=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships`" r:embed=`"$rId`"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=`"0`" y=`"0`"/><a:ext cx=`"$cx`" cy=`"$cy`"/></a:xfrm><a:prstGeom prst=`"rect`"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>"
    }

    $cliente    = if ($docData.cliente)        { [string]$docData.cliente }        else { [string]$docData.codigoProyecto }
    $alcance    = if ($titleOverride)          { $titleOverride }                  elseif ($docData.alcancePrueba) { [string]$docData.alcancePrueba } else { "Pruebas de Aceptación QA" }
    $codProy    = if ($docData.codigoProyecto) { [string]$docData.codigoProyecto } else { "PROYECTO" }
    $ambiente   = if ($docData.ambiente)       { [string]$docData.ambiente }       else { "QA" }
    $version    = if ($docData.versionInforme) { [string]$docData.versionInforme } else { "1.0" }
    $fechaStr   = if ($docData.fecha)          { [string]$docData.fecha }          else { (Get-Date).ToString("dd/MM/yyyy") }
    $autor      = if ($docData.ejecutorNombre) { [string]$docData.ejecutorNombre } else { "Agente QA SIPECOM" }
    $autorCargo = if ($docData.ejecutorCargo)  { [string]$docData.ejecutorCargo }  else { "Analista QA" }
    $revisor    = if ($docData.revisorNombre)  { [string]$docData.revisorNombre }  else { "Líder QA SIPECOM" }
    $revCargo   = if ($docData.revisorCargo)   { [string]$docData.revisorCargo }   else { "Líder QA" }

    $totOk   = @($casesSubset | Where-Object { $_.estadoResultado -eq 'EXITOSO' }).Count
    $totFail = @($casesSubset | Where-Object { $_.estadoResultado -eq 'FALLIDO' }).Count
    $totBlk  = @($casesSubset | Where-Object { $_.estadoResultado -in @('BLOQUEADO','OMITIDO') }).Count
    $totPend = @($casesSubset | Where-Object { $_.estadoResultado -eq 'PENDIENTE' }).Count
    $totAll  = @($casesSubset).Count
    $pctOk   = if ($totAll -gt 0) { [Math]::Round(($totOk * 100.0) / $totAll, 1) } else { 0 }
    $dictamen = if ($docData.dictamen) { [string]$docData.dictamen } elseif ($totFail -gt 0) { "RECHAZADO" } elseif ($totBlk -gt 0) { "APROBADO_CON_OBS" } else { "APROBADO" }
    $dictColor = switch ($dictamen) { "APROBADO" { "15803D" } "APROBADO_CON_OBS" { "B45309" } "RECHAZADO" { "B91C1C" } default { "1D4ED8" } }

    $body = New-Object System.Text.StringBuilder

    # === PORTADA CORPORATIVA SIPECOM (Formato oficial QA - IPA) ===
    [void]$body.Append((New-ParagraphXml "" @{ before = 400; after = 200 }))
    [void]$body.Append((New-ParagraphXml "Informe de Pruebas de Aceptación" @{ bold = $true; size = 44; color = "0070C0"; align = "center"; before = 200; after = 160 }))
    [void]$body.Append((New-ParagraphXml "QA - IPA – $alcance - $cliente" @{ bold = $true; size = 30; color = "1F4E78"; align = "center"; before = 80; after = 200 }))
    [void]$body.Append((New-ParagraphXml "Proyecto: $codProy  |  Ambiente: $ambiente" @{ bold = $false; size = 22; color = "4B5563"; align = "center"; before = 40; after = 160 }))
    [void]$body.Append((New-ParagraphXml $fechaStr @{ bold = $true; size = 24; color = "1F2937"; align = "center"; before = 120; after = 80 }))
    [void]$body.Append((New-ParagraphXml "VERSIÓN $version" @{ bold = $true; size = 24; color = "0070C0"; align = "center"; before = 40; after = 360 }))

    [void]$body.Append((New-ParagraphXml "Historial de Elaboración" @{ bold = $true; size = 24; color = "0070C0"; before = 200; after = 80 }))
    [void]$body.Append((New-ParagraphXml "Autores" @{ bold = $true; size = 20; color = "1F4E78"; before = 40; after = 60 }))
    [void]$body.Append((New-TableXml @(
        @(
            @{ text = "Nombre"; fill = "0070C0"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Cargo";  fill = "0070C0"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Fecha";  fill = "0070C0"; color = "FFFFFF"; bold = $true; align = "center" }
        ),
        @(
            @{ text = $autor;      align = "left" },
            @{ text = $autorCargo; align = "left" },
            @{ text = $fechaStr;   align = "center" }
        )
    )))

    [void]$body.Append((New-ParagraphXml "Historial de Revisión" @{ bold = $true; size = 24; color = "0070C0"; before = 220; after = 80 }))
    [void]$body.Append((New-TableXml @(
        @(
            @{ text = "Nombre"; fill = "0070C0"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Cargo";  fill = "0070C0"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Fecha";  fill = "0070C0"; color = "FFFFFF"; bold = $true; align = "center" }
        ),
        @(
            @{ text = $revisor;  align = "left" },
            @{ text = $revCargo; align = "left" },
            @{ text = $fechaStr; align = "center" }
        )
    )))

    # === SECCIÓN 1: RESUMEN EJECUTIVO Y ENTORNO ===
    [void]$body.Append((New-ParagraphXml "1. Resumen Ejecutivo de Ejecución QA" @{ bold = $true; size = 28; color = "0070C0"; pageBreak = $true; before = 80; after = 140 }))
    [void]$body.Append((New-TableXml @(
        @(
            @{ text = "Métrica"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Valor";   fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Detalle"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" }
        ),
        @( @{ text = "Total Casos en Informe"; bold = $true }, @{ text = "$totAll"; align = "center"; bold = $true }, @{ text = "Casos consolidados de la corrida ($ambiente)" } ),
        @( @{ text = "Exitosos (Aprobados)"; bold = $true; color = "15803D" }, @{ text = "$totOk"; align = "center"; bold = $true; color = "15803D"; fill = "DCFCE7" }, @{ text = "Tasa de aprobación: $pctOk%" } ),
        @( @{ text = "Fallidos (Defectos)"; bold = $true; color = "B91C1C" }, @{ text = "$totFail"; align = "center"; bold = $true; color = "B91C1C"; fill = $(if($totFail -gt 0){"FEE2E2"}else{"FFFFFF"}) }, @{ text = "Casos con error funcional o de aserción" } ),
        @( @{ text = "Bloqueados / Omitidos"; bold = $true; color = "B45309" }, @{ text = "$totBlk"; align = "center"; bold = $true; color = "B45309" }, @{ text = "Dependencias de entorno, VPN o sesión" } ),
        @( @{ text = "Pendientes de Automatizar"; bold = $true }, @{ text = "$totPend"; align = "center" }, @{ text = "Casos registrados sin script automatizado" } ),
        @( @{ text = "Dictamen de Certificación"; bold = $true; fill = "F3F4F6" }, @{ text = $dictamen; align = "center"; bold = $true; color = $dictColor; fill = "F3F4F6" }, @{ text = $(if($docData.conclusionEjecutiva){[string]$docData.conclusionEjecutiva}else{"Generado automáticamente por Agente QA SIPECOM"}) } )
    )))

    # === SECCIÓN 2: ENTORNO EVALUADO Y SERVICIOS WINDOWS ===
    [void]$body.Append((New-ParagraphXml "2. Entorno Evaluado y Verificación de Servicios" @{ bold = $true; size = 28; color = "0070C0"; before = 260; after = 120 }))

    if ($docData.entorno) {
        $envRows = New-Object System.Collections.Generic.List[object]
        $envRows.Add(@(
            @{ text = "Componente"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Ruta / Servidor / Catálogo"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Estado"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" }
        ))
        foreach ($p in @($docData.entorno.portales)) {
            $ok = [bool]$p.disponible
            $envRows.Add(@(
                @{ text = [string]$p.nombre; bold = $true },
                @{ text = [string]$p.url },
                @{ text = $(if($ok){"DISPONIBLE ($($p.detalle))"}else{"NO DISPONIBLE ($($p.detalle))"}); color = $(if($ok){"15803D"}else{"B91C1C"}); bold = $true; align = "center" }
            ))
        }
        if ($docData.entorno.baseDatos -and $docData.entorno.baseDatos.servidor) {
            $dbOk = [bool]$docData.entorno.baseDatos.disponible
            $envRows.Add(@(
                @{ text = "Base de Datos SQL"; bold = $true },
                @{ text = "$($docData.entorno.baseDatos.servidor) / Catálogo: $($docData.entorno.baseDatos.catalogo) (Auth: $($docData.entorno.baseDatos.modoAuth))" },
                @{ text = $(if($dbOk){"CONECTADO"}else{"NO DISPONIBLE ($($docData.entorno.baseDatos.detalle))"}); color = $(if($dbOk){"15803D"}else{"B91C1C"}); bold = $true; align = "center" }
            ))
        }
        if ($envRows.Count -gt 1) {
            [void]$body.Append((New-TableXml $envRows))
        }
    }

    $svcs = @()
    if ($docData.servicios) { $svcs = @($docData.servicios) }
    elseif ($docData.entorno -and $docData.entorno.servicios) { $svcs = @($docData.entorno.servicios) }
    if ($svcs.Count -gt 0) {
        [void]$body.Append((New-ParagraphXml "2.1 Verificación de Servicios Windows Críticos" @{ bold = $true; size = 22; color = "1F4E78"; before = 180; after = 80 }))
        $svcRows = New-Object System.Collections.Generic.List[object]
        $svcRows.Add(@(
            @{ text = "Servidor";       fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Servicio";       fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Rol";            fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Estado";         fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Disponibilidad"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" }
        ))
        foreach ($s in $svcs) {
            $ok = [bool]$s.disponible
            $svcRows.Add(@(
                @{ text = [string]$s.host },
                @{ text = [string]$s.servicio; bold = $true },
                @{ text = $(if($s.rol){[string]$s.rol}else{"Servicio crítico"}) },
                @{ text = [string]$s.estado; color = $(if($ok){"15803D"}else{"B91C1C"}); bold = $true; align = "center" },
                @{ text = $(if($ok){"DISPONIBLE"}else{"NO DISPONIBLE"}); color = $(if($ok){"15803D"}else{"B91C1C"}); fill = $(if($ok){"DCFCE7"}else{"FEE2E2"}); bold = $true; align = "center" }
            ))
        }
        [void]$body.Append((New-TableXml $svcRows))
    }

    # === SECCIÓN 3: EVIDENCIA DETALLADA POR CASO DE PRUEBA ===
    [void]$body.Append((New-ParagraphXml "3. Evidencia Detallada de Casos de Prueba" @{ bold = $true; size = 28; color = "0070C0"; pageBreak = $true; before = 80; after = 140 }))

    $caseIdx = 0
    foreach ($tc in $casesSubset) {
        $caseIdx++
        $est = [string]$tc.estadoResultado
        $estColor = switch ($est) { "EXITOSO" { "15803D" } "FALLIDO" { "B91C1C" } "BLOQUEADO" { "B45309" } default { "4B5563" } }
        $estFill  = switch ($est) { "EXITOSO" { "DCFCE7" } "FALLIDO" { "FEE2E2" } "BLOQUEADO" { "FEF3C7" } default { "F3F4F6" } }
        $pbCase   = ($caseIdx -gt 1)

        [void]$body.Append((New-ParagraphXml "[$($tc.codigoTC)] $($tc.escenario)" @{ bold = $true; size = 24; color = $(if($est -eq 'FALLIDO'){"B91C1C"}else{"1F4E78"}); pageBreak = $pbCase; before = 100; after = 100 }))

        [void]$body.Append((New-TableXml @(
            @(
                @{ text = "Funcionalidad"; fill = "D9E1F2"; bold = $true; align = "center" },
                @{ text = "Escenario";     fill = "D9E1F2"; bold = $true; align = "center" },
                @{ text = "Tipo / Criticidad"; fill = "D9E1F2"; bold = $true; align = "center" },
                @{ text = "Resultado";     fill = "D9E1F2"; bold = $true; align = "center" }
            ),
            @(
                @{ text = $(if($tc.funcionalidad){[string]$tc.funcionalidad}else{"Funcional"}) },
                @{ text = [string]$tc.escenario },
                @{ text = "$($tc.tipoPrueba) / $($tc.criticidad)"; align = "center" },
                @{ text = $est; color = $estColor; fill = $estFill; bold = $true; align = "center" }
            ),
            @(
                @{ text = "Precondiciones"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center"; span = 2 },
                @{ text = "Datos Requeridos"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center"; span = 2 }
            ),
            @(
                @{ text = $(if($tc.precondiciones){[string]$tc.precondiciones}else{"Ambiente QA operativo"}); span = 2 },
                @{ text = $(if($tc.datosRequeridos){[string]$tc.datosRequeridos}else{"Según archivo qa-env del proyecto (sin exponer contraseñas)"}); span = 2 }
            ),
            @(
                @{ text = "Pasos Ejecutados y Evidencias"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center"; span = 4 }
            )
        )))

        $stepIdx = 0
        foreach ($st in @($tc.pasos)) {
            $stepIdx++
            $stepNum  = if ($st -isnot [string] -and $st.numero) { [string]$st.numero } else { "$stepIdx" }
            $stepDesc = if ($st -is [string]) { $st } elseif ($st.paso) { [string]$st.paso } elseif ($st.accion) { [string]$st.accion } else { "Acción ejecutada" }
            $stepRes  = if ($st -isnot [string] -and $st.resultado) { [string]$st.resultado } else { "" }
            $stepResColor = switch -Regex ($stepRes) {
                '^(OK|EXITOSO|PASS)' { "15803D" }
                '^(FALLIDO|FAIL|ERROR)' { "B91C1C" }
                default { "1F4E78" }
            }
            $stepHeader = if ($stepDesc -match '^Paso\s+\d+') { $stepDesc } else { "Paso $stepNum`: $stepDesc" }
            if ($stepRes) { $stepHeader += "  [$stepRes]" }

            [void]$body.Append((New-ParagraphXml $stepHeader @{ bold = $true; size = 20; color = $stepResColor; fill = "F8FAFC"; before = 120; after = 40 }))

            if ($st -isnot [string] -and ($st.resultadoEsperado -or $st.resultadoObservado)) {
                $expTxt = if ($st.resultadoEsperado) { "Esperado: $($st.resultadoEsperado)" } else { "" }
                $obsTxt = if ($st.resultadoObservado) { "Observado: $($st.resultadoObservado)" } else { "" }
                $comb = (@($expTxt, $obsTxt) | Where-Object { $_ }) -join "  |  "
                [void]$body.Append((New-ParagraphXml $comb @{ bold = $false; size = 18; color = "374151"; before = 10; after = 40 }))
            }
            if ($st -isnot [string] -and $st.evidenciaTexto) {
                [void]$body.Append((New-ParagraphXml ([string]$st.evidenciaTexto) @{ font = "Courier New"; size = 16; fill = "F3F4F6"; color = "111827"; before = 20; after = 60 }))
            }
            $hasImg = $false
            if ($st -isnot [string] -and $st.screenshotPath -and (Test-Path -LiteralPath ([string]$st.screenshotPath))) {
                $imgBytes = [System.IO.File]::ReadAllBytes([string]$st.screenshotPath)
                [void]$body.Append((Register-Image $imgBytes 560))
                $hasImg = $true
            } elseif ($st -isnot [string] -and $st.screenshotBase64) {
                $imgBytes = [Convert]::FromBase64String([string]$st.screenshotBase64)
                [void]$body.Append((Register-Image $imgBytes 560))
                $hasImg = $true
            }
            if ($hasImg) {
                $cap = if ($st.caption) { [string]$st.caption } elseif ($st.pieCaptura) { [string]$st.pieCaptura } else { "Evidencia visual — Paso $stepNum ($($tc.codigoTC))" }
                [void]$body.Append((New-ParagraphXml "Figura $stepNum`: $cap" @{ bold = $false; size = 16; color = "6B7280"; align = "center"; before = 0; after = 80 }))
            }
        }

        if ($tc.resultadoEsperado -or $tc.resultadoObtenido) {
            [void]$body.Append((New-TableXml @(
                @(
                    @{ text = "Resultado Esperado del Caso"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
                    @{ text = "Resultado Obtenido ($est)";   fill = $estFill; color = $estColor; bold = $true; align = "center" }
                ),
                @(
                    @{ text = $(if($tc.resultadoEsperado){[string]$tc.resultadoEsperado}else{"Según criterio de aceptación del caso"}) },
                    @{ text = $(if($tc.resultadoObtenido){[string]$tc.resultadoObtenido}else{"Caso concluido con estado $est"}) }
                )
            )))
        }

        if ($tc.analisisApi) {
            $api = $tc.analisisApi
            [void]$body.Append((New-ParagraphXml "Evidencia y Detalle de Consumo de API:" @{ bold = $true; size = 20; color = "0070C0"; before = 100; after = 40 }))
            [void]$body.Append((New-TableXml @(
                @(
                    @{ text = "Herramienta"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
                    @{ text = "Método / Operación"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
                    @{ text = "Estado / Tiempo"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" }
                ),
                @(
                    @{ text = $(if($api.herramienta){[string]$api.herramienta}else{"SoapUI / Postman / HTTP"}); align = "center"; bold = $true },
                    @{ text = $(if($api.metodo){[string]$api.metodo}else{"POST / SOAP"}); align = "center" },
                    @{ text = "$(if($api.httpStatus){$api.httpStatus}else{'-'}) $(if($api.tiempoMs){"($($api.tiempoMs) ms)"}else{''})"; align = "center"; bold = $true }
                ),
                @(
                    @{ text = "Endpoint / URL (sin secretos)"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center"; span = 3 }
                ),
                @(
                    @{ text = $(if($api.endpoint){[string]$api.endpoint}else{"-"}); span = 3 }
                )
            )))
            if ($api.requestPayload) {
                [void]$body.Append((New-ParagraphXml "Solicitud (Request Payload):" @{ bold = $true; size = 18; color = "1F4E78"; before = 60; after = 20 }))
                [void]$body.Append((New-ParagraphXml ([string]$api.requestPayload) @{ font = "Courier New"; size = 15; fill = "F3F4F6"; color = "111827"; before = 10; after = 60 }))
            }
            if ($api.responsePayload) {
                [void]$body.Append((New-ParagraphXml "Respuesta (Response Payload):" @{ bold = $true; size = 18; color = "1F4E78"; before = 60; after = 20 }))
                [void]$body.Append((New-ParagraphXml ([string]$api.responsePayload) @{ font = "Courier New"; size = 15; fill = "F2F2F2"; color = "111827"; before = 10; after = 60 }))
            }
            if ($api.validacion) {
                [void]$body.Append((New-ParagraphXml "Validación del Consumo API: $($api.validacion)" @{ bold = $false; size = 18; color = "1F2937"; fill = "EFF6FF"; before = 20; after = 80 }))
            }
        }

        if ($tc.analisisSql) {
            $sql = $tc.analisisSql
            [void]$body.Append((New-ParagraphXml "Evidencia y Análisis de Consulta SQL:" @{ bold = $true; size = 20; color = "0070C0"; before = 100; after = 40 }))
            if ($sql.consulta) {
                [void]$body.Append((New-ParagraphXml "Consulta SQL Ejecutada ($(if($sql.motor){$sql.motor}else{'SQL Server'})):" @{ bold = $true; size = 18; color = "1F4E78"; before = 40; after = 20 }))
                [void]$body.Append((New-ParagraphXml ([string]$sql.consulta) @{ font = "Courier New"; size = 15; fill = "F3F4F6"; color = "111827"; before = 10; after = 60 }))
            }
            $hasSqlImg = $false
            if ($sql.screenshotPath -and (Test-Path -LiteralPath ([string]$sql.screenshotPath))) {
                $sqlBytes = [System.IO.File]::ReadAllBytes([string]$sql.screenshotPath)
                [void]$body.Append((Register-Image $sqlBytes 560))
                $hasSqlImg = $true
            } elseif ($sql.screenshotBase64) {
                $sqlBytes = [Convert]::FromBase64String([string]$sql.screenshotBase64)
                [void]$body.Append((Register-Image $sqlBytes 560))
                $hasSqlImg = $true
            }
            if ($hasSqlImg) {
                $sqlCap = if ($sql.caption) { [string]$sql.caption } else { "Ejecución de consulta SQL y resultados — $($tc.codigoTC)" }
                [void]$body.Append((New-ParagraphXml "Figura SQL: $sqlCap" @{ bold = $false; size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
            }
            [void]$body.Append((New-TableXml @(
                @(
                    @{ text = "Resultado de Ejecución SQL"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
                    @{ text = "Análisis Técnico de la Consulta SQL"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" }
                ),
                @(
                    @{ text = $(if($sql.resultadoResumen){[string]$sql.resultadoResumen}else{"Ver captura de ejecución adjunta"}) },
                    @{ text = $(if($sql.analisis){[string]$sql.analisis}else{"Consulta de validación ejecutada en modo solo lectura."}) }
                )
            )))
        }

        if ($tc.analisisJmeter) {
            $jm = $tc.analisisJmeter
            $tasaAut = if ($null -ne $jm.tasaAutorizacionPct) { "$($jm.tasaAutorizacionPct)%" } elseif ($jm.totalEnviados -and [double]$jm.totalEnviados -gt 0 -and $null -ne $jm.totalAutorizados) { "$([Math]::Round(([double]$jm.totalAutorizados * 100.0) / [double]$jm.totalEnviados, 2))%" } else { "-" }
            $jmDict = if ($jm.dictamenIstqb) { [string]$jm.dictamenIstqb } else { "EVALUADO" }
            $jmDictColor = switch -Regex ($jmDict) { 'NO CUMPLE' { "B91C1C" } 'OBS' { "B45309" } default { "15803D" } }

            [void]$body.Append((New-ParagraphXml "Pruebas de Carga / Estrés JMeter — Facturación Electrónica (ISTQB):" @{ bold = $true; size = 20; color = "0070C0"; before = 120; after = 40 }))
            [void]$body.Append((New-TableXml @(
                @(
                    @{ text = "Tipo de Prueba"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
                    @{ text = "Hilos (VUs)"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
                    @{ text = "Ramp-Up (s)"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
                    @{ text = "Duración (s)"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" }
                ),
                @(
                    @{ text = $(if($jm.tipoPrueba){[string]$jm.tipoPrueba}else{"Load / Stress"}); align = "center"; bold = $true },
                    @{ text = $(if($jm.hilos){"$($jm.hilos)"}else{"-"}); align = "center" },
                    @{ text = $(if($jm.rampUpSeg){"$($jm.rampUpSeg)"}else{"-"}); align = "center" },
                    @{ text = $(if($jm.duracionSeg){"$($jm.duracionSeg)"}else{"-"}); align = "center" }
                ),
                @(
                    @{ text = "Enviados / Autorizados"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" },
                    @{ text = "Tasa Autorización FE"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" },
                    @{ text = "TPS / % Error"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" },
                    @{ text = "Latencia (p90 / p95 / p99 ms)"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" }
                ),
                @(
                    @{ text = "$(if($null -ne $jm.totalEnviados){$jm.totalEnviados}else{'-'}) / $(if($null -ne $jm.totalAutorizados){$jm.totalAutorizados}else{'-'})"; align = "center" },
                    @{ text = $tasaAut; align = "center"; bold = $true; color = $jmDictColor; fill = "F8FAFC" },
                    @{ text = "$(if($null -ne $jm.tps){$jm.tps}else{'-'}) TPS / $(if($null -ne $jm.errorPct){"$($jm.errorPct)%"}else{'-'})"; align = "center" },
                    @{ text = "$(if($null -ne $jm.p90Ms){$jm.p90Ms}else{'-'}) / $(if($null -ne $jm.p95Ms){$jm.p95Ms}else{'-'}) / $(if($null -ne $jm.p99Ms){$jm.p99Ms}else{'-'})"; align = "center" }
                ),
                @(
                    @{ text = "Punto de Quiebre"; fill = "D9E1F2"; bold = $true; align = "center"; span = 2 },
                    @{ text = "Dictamen ISTQB"; fill = "D9E1F2"; bold = $true; align = "center"; span = 2 }
                ),
                @(
                    @{ text = $(if($jm.puntoQuiebre){[string]$jm.puntoQuiebre}else{"N/A o no alcanzado"}); align = "center"; span = 2 },
                    @{ text = $jmDict; align = "center"; bold = $true; color = $jmDictColor; fill = "F3F4F6"; span = 2 }
                )
            )))

            $jmIdx = 0
            foreach ($capItem in @($jm.capturas)) {
                $jmIdx++
                $hasJmImg = $false
                if ($capItem.screenshotPath -and (Test-Path -LiteralPath ([string]$capItem.screenshotPath))) {
                    $jmBytes = [System.IO.File]::ReadAllBytes([string]$capItem.screenshotPath)
                    [void]$body.Append((Register-Image $jmBytes 560))
                    $hasJmImg = $true
                } elseif ($capItem.screenshotBase64) {
                    $jmBytes = [Convert]::FromBase64String([string]$capItem.screenshotBase64)
                    [void]$body.Append((Register-Image $jmBytes 560))
                    $hasJmImg = $true
                }
                if ($hasJmImg) {
                    $jmCap = if ($capItem.caption) { [string]$capItem.caption } else { "Evidencia JMeter #$jmIdx — $($tc.codigoTC)" }
                    [void]$body.Append((New-ParagraphXml "Figura JMeter $jmIdx`: $jmCap" @{ bold = $false; size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
                }
            }

            if ($jm.analisisIstqb) {
                [void]$body.Append((New-ParagraphXml "Análisis Técnico ISTQB (Rendimiento y Tasa de Autorización):" @{ bold = $true; size = 18; color = "1F4E78"; before = 40; after = 20 }))
                [void]$body.Append((New-ParagraphXml ([string]$jm.analisisIstqb) @{ bold = $false; size = 18; color = "1F2937"; fill = "EFF6FF"; before = 10; after = 80 }))
            }
        }

        if ($tc.xmlEvidencia) {
            [void]$body.Append((New-ParagraphXml "Evidencia XML / Payload:" @{ bold = $true; size = 18; color = "1F4E78"; before = 80; after = 40 }))
            [void]$body.Append((New-ParagraphXml ([string]$tc.xmlEvidencia) @{ font = "Courier New"; size = 15; fill = "F2F2F2"; color = "111827"; before = 20; after = 80 }))
        }

        if ($est -eq 'FALLIDO' -and $tc.mensajeError) {
            [void]$body.Append((New-ParagraphXml "❌ ERROR DE EJECUCIÓN" @{ bold = $true; size = 22; color = "B91C1C"; before = 100; after = 60 }))
            [void]$body.Append((New-TableXml @(
                @(
                    @{ text = "Caso de Prueba";    fill = "B91C1C"; color = "FFFFFF"; bold = $true; align = "center" },
                    @{ text = "Detalle del Error"; fill = "B91C1C"; color = "FFFFFF"; bold = $true; align = "center" }
                ),
                @(
                    @{ text = "[$($tc.codigoTC)] $($tc.escenario)" },
                    @{ text = [string]$tc.mensajeError; color = "991B1B" }
                )
            )))
        }
        if ($tc.observaciones) {
            [void]$body.Append((New-ParagraphXml "Observaciones: $($tc.observaciones)" @{ bold = $false; size = 18; color = "4B5563"; before = 60; after = 80 }))
        }
    }

    if ($docData.casosActualizados -and @($docData.casosActualizados).Count -gt 0) {
        [void]$body.Append((New-ParagraphXml "4. Casos de Prueba Actualizados en SIPE_AGENT_BRAIN" @{ bold = $true; size = 28; color = "0070C0"; pageBreak = $true; before = 80; after = 120 }))
        $updRows = New-Object System.Collections.Generic.List[object]
        $updRows.Add(@(
            @{ text = "Código TC";      fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Tipo de Cambio"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Detalle de Actualización"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" }
        ))
        foreach ($u in @($docData.casosActualizados)) {
            $updRows.Add(@(
                @{ text = [string]$u.codigoTC; bold = $true; align = "center" },
                @{ text = $(if($u.tipoCambio){[string]$u.tipoCambio}else{"Actualización de flujo/pasos"}); align = "center" },
                @{ text = [string]$u.motivo }
            ))
        }
        [void]$body.Append((New-TableXml $updRows))
    }

    # === ENSAMBLAJE DEL PAQUETE .DOCX (OpenXML) ===
    $outDir = Split-Path -Parent $targetPath
    if ($outDir -and -not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
    if (Test-Path -LiteralPath $targetPath) { Remove-Item -LiteralPath $targetPath -Force }

    $hasLogo = (Test-Path -LiteralPath $LogoPath)
    $fs = [System.IO.File]::Create($targetPath)
    $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false)
    try {
        Add-ZipText $zip "[Content_Types].xml" @'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="png" ContentType="image/png"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>
  <Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>
</Types>
'@

        Add-ZipText $zip "_rels/.rels" @'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>
'@

        $relsXml = New-Object System.Text.StringBuilder
        [void]$relsXml.Append('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">')
        [void]$relsXml.Append('<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>')
        [void]$relsXml.Append('<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>')
        foreach ($r in $docRels) {
            [void]$relsXml.Append("<Relationship Id=`"$($r.Id)`" Type=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image`" Target=`"$($r.Target)`"/>")
        }
        [void]$relsXml.Append('</Relationships>')
        Add-ZipText $zip "word/_rels/document.xml.rels" $relsXml.ToString()

        if ($hasLogo) {
            Add-ZipEntry $zip "word/media/logo_sipecom.png" ([System.IO.File]::ReadAllBytes($LogoPath))
            Add-ZipText $zip "word/_rels/header1.xml.rels" @'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/logo_sipecom.png"/>
</Relationships>
'@
            Add-ZipText $zip "word/header1.xml" @'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">
  <w:p>
    <w:pPr><w:jc w:val="center"/></w:pPr>
    <w:r><w:drawing><wp:inline><wp:extent cx="1895475" cy="666750"/><wp:docPr id="1" name="LogoSIPECOM"/><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="1" name="LogoSIPECOM"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="rId1"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="1895475" cy="666750"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>
  </w:p>
</w:hdr>
'@
        } else {
            Add-ZipText $zip "word/header1.xml" '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:b/><w:color w:val="0070C0"/><w:sz w:val="24"/></w:rPr><w:t>SIPECOM S.A. — Control de Calidad (QA)</w:t></w:r></w:p></w:hdr>'
        }

        Add-ZipText $zip "word/footer1.xml" @"
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:p>
    <w:pPr><w:jc w:val="center"/></w:pPr>
    <w:r><w:rPr><w:color w:val="6B7280"/><w:sz w:val="16"/></w:rPr><w:t xml:space="preserve">SIPECOM S.A. — Informe de Pruebas de Aceptación ($codProy)  |  Página </w:t></w:r>
    <w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r>
    <w:r><w:rPr><w:color w:val="6B7280"/><w:sz w:val="16"/></w:rPr><w:t xml:space="preserve"> de </w:t></w:r>
    <w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> NUMPAGES </w:instrText></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r>
  </w:p>
</w:ftr>
"@

        foreach ($m in $mediaItems) { Add-ZipEntry $zip $m.Path $m.Bytes }

        $docXml = @"
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <w:body>
    $($body.ToString())
    <w:sectPr>
      <w:headerReference w:type="default" r:id="rId1"/>
      <w:footerReference w:type="default" r:id="rId2"/>
      <w:pgSz w:w="12240" w:h="15840"/>
      <w:pgMar w:top="1440" w:right="1080" w:bottom="1200" w:left="1080" w:header="540" w:footer="540"/>
    </w:sectPr>
  </w:body>
</w:document>
"@
        Add-ZipText $zip "word/document.xml" $docXml
    } finally {
        $zip.Dispose()
        $fs.Dispose()
    }
    Write-Host "OK: Informe Word SIPECOM generado en $targetPath ($((Get-Item $targetPath).Length) bytes)"
}

$ts = (Get-Date).ToString("yyyyMMdd_HHmmss")
$projCode = if ($data.codigoProyecto) { [string]$data.codigoProyecto } else { "PROYECTO" }
if (-not $OutputDocxPath) {
    $OutputDocxPath = Join-Path (Split-Path -Parent $InputJsonPath) "QA-IPA-$projCode-$ts.docx"
}

$allCases = @($data.casos)
Build-SipecomDocx $data $allCases "" $OutputDocxPath

if ($SplitByStatus) {
    $dir = Split-Path -Parent $OutputDocxPath
    $okCases   = @($allCases | Where-Object { $_.estadoResultado -eq 'EXITOSO' })
    $failCases = @($allCases | Where-Object { $_.estadoResultado -ne 'EXITOSO' })
    if ($okCases.Count -gt 0) {
        Build-SipecomDocx $data $okCases "Pruebas EXITOSAS — $($data.alcancePrueba)" (Join-Path $dir "QA-REPORTE-EXITOSAS-$projCode-$ts.docx")
    }
    if ($failCases.Count -gt 0) {
        Build-SipecomDocx $data $failCases "Pruebas NO EXITOSAS — $($data.alcancePrueba)" (Join-Path $dir "QA-REPORTE-NO-EXITOSAS-$projCode-$ts.docx")
    }
}
