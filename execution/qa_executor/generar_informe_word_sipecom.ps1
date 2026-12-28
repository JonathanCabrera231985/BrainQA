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
    [switch]$SplitByStatus,
    [switch]$PerformanceReportMode,
    [switch]$StrictEvidence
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

$rawJson = [System.IO.File]::ReadAllText($InputJsonPath, (New-Object System.Text.UTF8Encoding($false)))
$data = $rawJson | ConvertFrom-Json

$script:Win1252 = [System.Text.Encoding]::GetEncoding(1252)
$script:Utf8Strict = New-Object System.Text.UTF8Encoding($false, $true)
$script:MojibakePattern = '(?:\u00C3[\u0080-\u00BF\u0152\u0153\u0160\u0161\u0178\u017D\u017E\u0192\u02C6\u02DC\u2013-\u203A\u2122]|\u00C2[\u00A0-\u00BF]|\u00E2\u20AC[\u0098-\u00A6\u2013-\u203A]|\u00E2\u2020|\u00F0\u0178)'

function Repair-Mojibake([string]$s) {
    if ([string]::IsNullOrEmpty($s)) { return $s }
    $cur = $s
    for ($pass = 0; $pass -lt 2; $pass++) {
        if ($cur -notmatch $script:MojibakePattern) { break }
        try {
            $bytes = $script:Win1252.GetBytes($cur)
            $decoded = $script:Utf8Strict.GetString($bytes)
            if ($decoded -and ($decoded.IndexOf([char]0xFFFD) -lt 0)) {
                $cur = $decoded
            } else { break }
        } catch {
            # Intento por segmento cuando el texto mezcla mojibake con caracteres Unicode válidos (ej. emojis)
            $cur = [regex]::Replace($cur, '[\x20-\xFF\u2013-\u203A\u0152\u0153\u0160\u0161\u0178\u017D\u017E\u0192\u02C6\u02DC\u2122]+', {
                param($m)
                $seg = $m.Value
                if ($seg -notmatch $script:MojibakePattern) { return $seg }
                try {
                    $b = $script:Win1252.GetBytes($seg)
                    $d = $script:Utf8Strict.GetString($b)
                    if ($d -and ($d.IndexOf([char]0xFFFD) -lt 0)) { return $d }
                } catch { }
                return $seg
            })
            break
        }
    }
    return $cur
}

function Esc([string]$s) {
    if ($null -eq $s) { return "" }
    $clean = Repair-Mojibake $s
    # Remover caracteres de control ilegales en XML 1.0 (evita error al abrir en Microsoft Word)
    $clean = [regex]::Replace($clean, '[\x00-\x08\x0B\x0C\x0E-\x1F]', '')
    return [System.Security.SecurityElement]::Escape($clean)
}

function Annotate-StepScreenshotPng([byte[]]$rawBytes, [string]$stepNum, [string]$stepDesc, [string]$stepRes, $marcas = $null) {
    if (-not $rawBytes -or $rawBytes.Length -lt 16) { return $rawBytes }
    $msIn = $null; $srcImg = $null; $bmp = $null; $g = $null; $msOut = $null
    try {
        $msIn = New-Object System.IO.MemoryStream(,$rawBytes)
        $srcImg = [System.Drawing.Image]::FromStream($msIn)
        $w = $srcImg.Width; $h = $srcImg.Height
        if ($w -le 0 -or $h -le 0) { return $rawBytes }

        $bannerH = 44
        $totalH = $h + $bannerH
        $bmp = New-Object System.Drawing.Bitmap($w, $totalH)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit

        # Barra superior de paso (rojo=FALLIDO, verde=OK, azul SIPECOM=otros)
        $barColor = switch -Regex ([string]$stepRes) {
            '^(FALLIDO|FAIL|ERROR)' { [System.Drawing.Color]::FromArgb(185, 28, 28) }
            '^(OK|EXITOSO|PASS)'    { [System.Drawing.Color]::FromArgb(21, 128, 61) }
            default                 { [System.Drawing.Color]::FromArgb(0, 112, 192) }
        }
        $barBrush = New-Object System.Drawing.SolidBrush($barColor)
        $badgeBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(15, 23, 42))
        $whiteBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
        $g.FillRectangle($barBrush, 0, 0, $w, $bannerH)

        # Pastilla numerada "PASO N"
        $pillText = "PASO $stepNum"
        $pillW = [Math]::Max(86, ($pillText.Length * 11) + 20)
        $g.FillRectangle($badgeBrush, 10, 7, $pillW, 30)
        $pillFont = New-Object System.Drawing.Font("Segoe UI", [float]11, [System.Drawing.FontStyle]::Bold)
        $descFont = New-Object System.Drawing.Font("Segoe UI", [float]10.5, [System.Drawing.FontStyle]::Bold)
        $g.DrawString($pillText, $pillFont, $whiteBrush, [float]18, [float]12)

        $cleanDesc = Repair-Mojibake ([string]$stepDesc)
        if ($cleanDesc.Length -gt 95) { $cleanDesc = $cleanDesc.Substring(0, 92) + "..." }
        $labelText = if ($stepRes) { "$cleanDesc  [$stepRes]" } else { $cleanDesc }
        $g.DrawString($labelText, $descFont, $whiteBrush, [float]($pillW + 22), [float]12)

        # Imagen original debajo del banner
        $g.DrawImage($srcImg, 0, $bannerH, $w, $h)

        # Recuadros rojos + círculos numerados si el paso incluye coordenadas en `marcas`
        if ($marcas) {
            $redPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(220, 38, 38), [float]3)
            $redFill = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(220, 38, 38))
            $lblFont = New-Object System.Drawing.Font("Segoe UI", [float]9.5, [System.Drawing.FontStyle]::Bold)
            $mIdx = 0
            foreach ($mk in @($marcas)) {
                $mIdx++
                $mx = [int]$mk.x; $my = ([int]$mk.y) + $bannerH
                $mw = [Math]::Max(24, [int]$mk.width); $mh = [Math]::Max(20, [int]$mk.height)
                $mNum = if ($mk.numero) { [string]$mk.numero } else { "$mIdx" }
                $g.DrawRectangle($redPen, $mx, $my, $mw, $mh)
                $cx = [Math]::Max(4, $mx - 12); $cy = [Math]::Max($bannerH + 4, $my - 12)
                $g.FillEllipse($redFill, $cx, $cy, 24, 24)
                $g.DrawString($mNum, $lblFont, $whiteBrush, [float]($cx + 6), [float]($cy + 3))
                if ($mk.etiqueta) {
                    $mkLbl = Repair-Mojibake ([string]$mk.etiqueta)
                    $lblW = [Math]::Min($w - $cx - 32, ($mkLbl.Length * 8) + 16)
                    if ($lblW -gt 30) {
                        $g.FillRectangle($redFill, $cx + 26, $cy + 1, $lblW, 22)
                        $g.DrawString($mkLbl, $lblFont, $whiteBrush, [float]($cx + 32), [float]($cy + 3))
                    }
                }
            }
            $redPen.Dispose(); $redFill.Dispose(); $lblFont.Dispose()
        }

        $borderPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(148, 163, 184), 2)
        $g.DrawRectangle($borderPen, 1, 1, $w - 2, $h + $bannerH - 2)
        $borderPen.Dispose(); $barBrush.Dispose(); $badgeBrush.Dispose(); $whiteBrush.Dispose(); $pillFont.Dispose(); $descFont.Dispose()

        $msOut = New-Object System.IO.MemoryStream
        $bmp.Save($msOut, [System.Drawing.Imaging.ImageFormat]::Png)
        return $msOut.ToArray()
    } catch {
        return $rawBytes
    } finally {
        if ($g) { $g.Dispose() }
        if ($bmp) { $bmp.Dispose() }
        if ($srcImg) { $srcImg.Dispose() }
        if ($msIn) { $msIn.Dispose() }
        if ($msOut) { $msOut.Dispose() }
    }
}

function New-EvidenceCardPng([string]$title, [string]$subtitle, [string]$bodyText, [string]$accentHex = "#0070C0") {
    $cleanTitle = Repair-Mojibake $title
    $cleanSub   = Repair-Mojibake $subtitle
    $cleanBody  = Repair-Mojibake $bodyText
    $rawLines = ($cleanBody -replace "`r`n", "`n" -replace "`r", "`n") -split "`n"
    $wrapped = New-Object System.Collections.Generic.List[string]
    foreach ($ln in $rawLines) {
        if ($ln.Length -le 112) { $wrapped.Add($ln) }
        else {
            for ($pos = 0; $pos -lt $ln.Length; $pos += 112) {
                $len = [Math]::Min(112, $ln.Length - $pos)
                $wrapped.Add($ln.Substring($pos, $len))
            }
        }
        if ($wrapped.Count -ge 28) { $wrapped.Add("... [contenido truncado para legibilidad visual; ver payload completo en bloque de texto]"); break }
    }
    $width = 1080
    $headerH = 74
    $lineH = 20
    $height = [Math]::Max(220, $headerH + 34 + ($wrapped.Count * $lineH))
    $bmp = New-Object System.Drawing.Bitmap($width, $height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $ms = New-Object System.IO.MemoryStream
    try {
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
        $g.Clear([System.Drawing.Color]::FromArgb(248, 250, 252))

        $accentColor = [System.Drawing.ColorTranslator]::FromHtml($accentHex)
        $hdrBrush = New-Object System.Drawing.SolidBrush($accentColor)
        $g.FillRectangle($hdrBrush, 0, 0, $width, $headerH)

        $titleFont = New-Object System.Drawing.Font("Segoe UI", 13, [System.Drawing.FontStyle]::Bold)
        $subFont   = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular)
        $codeFont  = New-Object System.Drawing.Font("Consolas", 9.5, [System.Drawing.FontStyle]::Regular)
        $whiteBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
        $subBrush   = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(224, 242, 254))
        $textBrush  = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(15, 23, 42))
        $borderPen  = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(203, 213, 225), 2)

        $g.DrawString($cleanTitle, $titleFont, $whiteBrush, 18, 12)
        $g.DrawString($cleanSub, $subFont, $subBrush, 18, 42)

        $y = $headerH + 14
        foreach ($wl in $wrapped) {
            $g.DrawString($wl, $codeFont, $textBrush, 18, $y)
            $y += $lineH
        }
        $g.DrawRectangle($borderPen, 1, 1, $width - 2, $height - 2)
        $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        return $ms.ToArray()
    } finally {
        $g.Dispose(); $bmp.Dispose(); $ms.Dispose()
    }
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
    $docRels = New-Object System.Collections.Generic.List[object]
    # Hashtable local (evita colisión $script: con rId1=header1 y rId2=footer1 y reinicia limpio en -SplitByStatus)
    $imgState = @{ ImgId = 10; RelId = 10 }

    function Register-Image([byte[]]$bytes, [int]$maxWidthPx = 560) {
        if (-not $bytes -or $bytes.Length -lt 16) { return "" }
        $imgState.ImgId++
        $imgState.RelId++
        $curImgId = $imgState.ImgId
        $name = "image$curImgId.png"
        $rId  = "rId$($imgState.RelId)"
        $wPx = $maxWidthPx; $hPx = [int]($maxWidthPx * 0.5625)
        $pngBytes = $bytes
        try {
            $ms = New-Object System.IO.MemoryStream(,$bytes)
            $bmp = [System.Drawing.Image]::FromStream($ms)
            if ($bmp.Width -gt 0 -and $bmp.Height -gt 0) {
                $scale = if ($bmp.Width -gt $maxWidthPx) { $maxWidthPx / [double]$bmp.Width } else { 1.0 }
                $wPx = [int]([Math]::Round($bmp.Width * $scale))
                $hPx = [int]([Math]::Round($bmp.Height * $scale))
                # Asegurar formato PNG válido incluso si la captura de origen era JPG/BMP
                if ($bmp.RawFormat.Guid -ne [System.Drawing.Imaging.ImageFormat]::Png.Guid) {
                    $msPng = New-Object System.IO.MemoryStream
                    $bmp.Save($msPng, [System.Drawing.Imaging.ImageFormat]::Png)
                    $pngBytes = $msPng.ToArray()
                    $msPng.Dispose()
                }
            }
            $bmp.Dispose(); $ms.Dispose()
        } catch {
            return ""
        }
        $mediaItems.Add([PSCustomObject]@{ Path = "word/media/$name"; Bytes = $pngBytes })
        $docRels.Add([PSCustomObject]@{ Id = $rId; Target = "media/$name" })
        $cx = $wPx * 9525
        $cy = $hPx * 9525
        return "<w:p><w:pPr><w:jc w:val=`"center`"/><w:spacing w:before=`"60`" w:after=`"100`"/></w:pPr><w:r><w:drawing><wp:inline xmlns:wp=`"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing`" xmlns:a=`"http://schemas.openxmlformats.org/drawingml/2006/main`" xmlns:pic=`"http://schemas.openxmlformats.org/drawingml/2006/picture`"><wp:extent cx=`"$cx`" cy=`"$cy`"/><wp:docPr id=`"$curImgId`" name=`"$name`"/><a:graphic><a:graphicData uri=`"http://schemas.openxmlformats.org/drawingml/2006/picture`"><pic:pic><pic:nvPicPr><pic:cNvPr id=`"$curImgId`" name=`"$name`"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip xmlns:r=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships`" r:embed=`"$rId`"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=`"0`" y=`"0`"/><a:ext cx=`"$cx`" cy=`"$cy`"/></a:xfrm><a:prstGeom prst=`"rect`"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>"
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

    $casesWithoutScreenshots = New-Object System.Collections.Generic.List[string]
    $caseIdx = 0
    foreach ($tc in $casesSubset) {
        $caseIdx++
        $caseImgCount = 0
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

        $expDet = if ($tc.explicacionDetallada) {
            [string]$tc.explicacionDetallada
        } elseif ($tc.descripcionDetallada) {
            [string]$tc.descripcionDetallada
        } else {
            $nPasos = @($tc.pasos).Count
            "Esta prueba valida el escenario '$($tc.escenario)' dentro de la funcionalidad '$(if($tc.funcionalidad){$tc.funcionalidad}else{'Funcional'})' (Tipo: $($tc.tipoPrueba) | Criticidad: $($tc.criticidad)). Se ejecutaron $nPasos paso(s) secuenciales verificando precondiciones, datos de entrada y el resultado final observado ($est)."
        }
        [void]$body.Append((New-ParagraphXml "Descripción y Explicación Detallada de la Prueba:" @{ bold = $true; size = 19; color = "1F4E78"; before = 100; after = 30 }))
        [void]$body.Append((New-ParagraphXml $expDet @{ bold = $false; size = 18; color = "1F2937"; fill = "F8FAFC"; before = 10; after = 70 }))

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
            $rawStepBytes = $null
            if ($st -isnot [string] -and $st.screenshotPath -and (Test-Path -LiteralPath ([string]$st.screenshotPath))) {
                $rawStepBytes = [System.IO.File]::ReadAllBytes([string]$st.screenshotPath)
            } elseif ($st -isnot [string] -and $st.screenshotBase64) {
                $rawStepBytes = [Convert]::FromBase64String([string]$st.screenshotBase64)
            }
            if ($rawStepBytes -and $rawStepBytes.Length -ge 16) {
                $stepMarcas = if ($st -isnot [string] -and $st.marcas) { $st.marcas } elseif ($st -isnot [string] -and $st.annotations) { $st.annotations } else { $null }
                $annotatedBytes = Annotate-StepScreenshotPng $rawStepBytes $stepNum $stepDesc $stepRes $stepMarcas
                $imgXml = Register-Image $annotatedBytes 560
                if ($imgXml) {
                    [void]$body.Append($imgXml)
                    $hasImg = $true
                }
            }
            if ($hasImg) {
                $caseImgCount++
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
            $apiTool   = if ($api.herramienta) { [string]$api.herramienta } else { "SoapUI / Postman / Cliente HTTP" }
            $apiMethod = if ($api.metodo)      { [string]$api.metodo }      else { "POST / SOAP" }
            $apiEndp   = if ($api.endpoint)    { [string]$api.endpoint }    else { "-" }
            $apiStat   = if ($api.httpStatus)  { "$($api.httpStatus)" }     else { "-" }
            $apiTime   = if ($api.tiempoMs)    { "$($api.tiempoMs) ms" }    else { "-" }

            [void]$body.Append((New-ParagraphXml "Evidencia Paso a Paso de Consumo de API:" @{ bold = $true; size = 20; color = "0070C0"; before = 120; after = 40 }))
            $apiRows = New-Object System.Collections.Generic.List[object]
            $apiRows.Add(@(
                @{ text = "Herramienta"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
                @{ text = "Método / Operación"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
                @{ text = "Estado HTTP / Tiempo"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" }
            ))
            $apiRows.Add(@(
                @{ text = $apiTool; align = "center"; bold = $true },
                @{ text = $apiMethod; align = "center" },
                @{ text = "$apiStat ($apiTime)"; align = "center"; bold = $true }
            ))
            $apiRows.Add(@(
                @{ text = "Endpoint / URL / WSDL (sin secretos)"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center"; span = 3 }
            ))
            $apiRows.Add(@(
                @{ text = $apiEndp; span = 3 }
            ))
            if ($api.headers) {
                $apiRows.Add(@(
                    @{ text = "Headers Enviados (enmascarados)"; fill = "D9E1F2"; bold = $true; align = "center"; span = 3 }
                ))
                $apiRows.Add(@(
                    @{ text = [string]$api.headers; span = 3 }
                ))
            }
            [void]$body.Append((New-TableXml $apiRows))

            $apiImgEmbedded = 0
            if ($api.pasos -and @($api.pasos).Count -gt 0) {
                $aIdx = 0
                foreach ($ap in @($api.pasos)) {
                    $aIdx++
                    $aDesc = if ($ap -is [string]) { $ap } elseif ($ap.paso) { [string]$ap.paso } else { "Ejecución de consumo API" }
                    $aRes  = if ($ap -isnot [string] -and $ap.resultado) { "  [$($ap.resultado)]" } else { "" }
                    [void]$body.Append((New-ParagraphXml "Paso API $aIdx`: $aDesc$aRes" @{ bold = $true; size = 19; color = "1F4E78"; fill = "F8FAFC"; before = 100; after = 30 }))
                    if ($ap -isnot [string] -and ($ap.resultadoEsperado -or $ap.resultadoObservado)) {
                        $aComb = (@($(if($ap.resultadoEsperado){"Esperado: $($ap.resultadoEsperado)"}), $(if($ap.resultadoObservado){"Observado: $($ap.resultadoObservado)"})) | Where-Object { $_ }) -join "  |  "
                        [void]$body.Append((New-ParagraphXml $aComb @{ size = 17; color = "374151"; before = 10; after = 30 }))
                    }
                    if ($ap -isnot [string] -and $ap.evidenciaTexto) {
                        [void]$body.Append((New-ParagraphXml ([string]$ap.evidenciaTexto) @{ font = "Courier New"; size = 15; fill = "F3F4F6"; color = "111827"; before = 10; after = 40 }))
                    }
                    if ($ap -isnot [string] -and $ap.screenshotPath -and (Test-Path -LiteralPath ([string]$ap.screenshotPath))) {
                        [void]$body.Append((Register-Image ([System.IO.File]::ReadAllBytes([string]$ap.screenshotPath)) 560))
                        $aCap = if ($ap.caption) { [string]$ap.caption } else { "Consumo API Paso $aIdx — $aDesc" }
                        [void]$body.Append((New-ParagraphXml "Figura API $aIdx`: $aCap" @{ size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
                        $apiImgEmbedded++
                    } elseif ($ap -isnot [string] -and $ap.screenshotBase64) {
                        [void]$body.Append((Register-Image ([Convert]::FromBase64String([string]$ap.screenshotBase64)) 560))
                        $aCap = if ($ap.caption) { [string]$ap.caption } else { "Consumo API Paso $aIdx — $aDesc" }
                        [void]$body.Append((New-ParagraphXml "Figura API $aIdx`: $aCap" @{ size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
                        $apiImgEmbedded++
                    }
                }
            }

            if ($api.capturas -and @($api.capturas).Count -gt 0) {
                $cIdx = 0
                foreach ($ac in @($api.capturas)) {
                    $cIdx++
                    if ($ac.screenshotPath -and (Test-Path -LiteralPath ([string]$ac.screenshotPath))) {
                        [void]$body.Append((Register-Image ([System.IO.File]::ReadAllBytes([string]$ac.screenshotPath)) 560))
                        [void]$body.Append((New-ParagraphXml "Figura API ($cIdx): $(if($ac.caption){[string]$ac.caption}else{'Evidencia visual de herramienta API'})" @{ size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
                        $apiImgEmbedded++
                    } elseif ($ac.screenshotBase64) {
                        [void]$body.Append((Register-Image ([Convert]::FromBase64String([string]$ac.screenshotBase64)) 560))
                        [void]$body.Append((New-ParagraphXml "Figura API ($cIdx): $(if($ac.caption){[string]$ac.caption}else{'Evidencia visual de herramienta API'})" @{ size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
                        $apiImgEmbedded++
                    }
                }
            }

            if ($api.requestPayload) {
                [void]$body.Append((New-ParagraphXml "Paso API — Solicitud Enviada (Request Payload):" @{ bold = $true; size = 18; color = "1F4E78"; before = 60; after = 20 }))
                [void]$body.Append((New-ParagraphXml ([string]$api.requestPayload) @{ font = "Courier New"; size = 15; fill = "F3F4F6"; color = "111827"; before = 10; after = 40 }))
                if ($apiImgEmbedded -eq 0) {
                    $reqPng = New-EvidenceCardPng "API REQUEST — $apiTool ($apiMethod)" "Endpoint: $apiEndp" ([string]$api.requestPayload) "#1F4E78"
                    [void]$body.Append((Register-Image $reqPng 560))
                    [void]$body.Append((New-ParagraphXml "Figura API Request: Solicitud configurada y enviada ($($tc.codigoTC))" @{ size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
                }
            }
            if ($api.responsePayload) {
                [void]$body.Append((New-ParagraphXml "Paso API — Respuesta Recibida (Response Payload):" @{ bold = $true; size = 18; color = "1F4E78"; before = 60; after = 20 }))
                [void]$body.Append((New-ParagraphXml ([string]$api.responsePayload) @{ font = "Courier New"; size = 15; fill = "F2F2F2"; color = "111827"; before = 10; after = 40 }))
                if ($apiImgEmbedded -eq 0) {
                    $respHex = if ($est -eq 'FALLIDO') { "#B91C1C" } else { "#15803D" }
                    $respPng = New-EvidenceCardPng "API RESPONSE — HTTP $apiStat ($apiTime)" "Endpoint: $apiEndp" ([string]$api.responsePayload) $respHex
                    [void]$body.Append((Register-Image $respPng 560))
                    [void]$body.Append((New-ParagraphXml "Figura API Response: Respuesta recibida y validada ($($tc.codigoTC))" @{ size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
                }
            }
            if ($api.validacion) {
                [void]$body.Append((New-ParagraphXml "Análisis y Validación del Consumo API: $($api.validacion)" @{ bold = $false; size = 18; color = "1F2937"; fill = "EFF6FF"; before = 20; after = 80 }))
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
        $hasExtraVisual = ($tc.analisisApi -and ($tc.analisisApi.requestPayload -or $tc.analisisApi.responsePayload -or $tc.analisisApi.capturas)) -or ($tc.analisisSql -and ($tc.analisisSql.screenshotPath -or $tc.analisisSql.screenshotBase64)) -or ($tc.analisisJmeter -and $tc.analisisJmeter.capturas)
        if ($caseImgCount -eq 0 -and -not $hasExtraVisual) {
            $casesWithoutScreenshots.Add("[$($tc.codigoTC)] ($est)")
        }
    }

    if ($casesWithoutScreenshots.Count -gt 0) {
        $msgWarn = "AVISO EVIDENCIA VISUAL: $($casesWithoutScreenshots.Count) caso(s) sin capturas PNG embebidas -> $($casesWithoutScreenshots -join ', '). Ejecuta los casos en navegador real (Playwright/browser) para adjuntar capturas paso a paso."
        Write-Warning $msgWarn
        if ($StrictEvidence) {
            throw $msgWarn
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

    $perfRegex = '(?i)\b(PERF|CARGA|ESTR[EÉ]S|LOAD|STRESS|SPIKE|SOAK|JMETER|RENDIMIENTO|PERFORMANCE)\b|TC-PERF'
    $perfCases = @($casesSubset | Where-Object {
        $_.analisisJmeter -or
        ([string]$_.codigoTC -match $perfRegex) -or
        ([string]$_.escenario -match $perfRegex) -or
        ([string]$_.funcionalidad -match $perfRegex) -or
        ([string]$_.tipoPrueba -match $perfRegex)
    })
    $hasPerfScope = $PerformanceReportMode -or ($null -ne $docData.informeRendimientoFE) -or ($perfCases.Count -gt 0) -or ($alcance -match $perfRegex)

    if ($hasPerfScope) {
        $perf = $docData.informeRendimientoFE
        if (-not $perf) {
            # Auto-sintetizar las 7 secciones a partir de los casos de rendimiento, entorno y servicios detectados
            $jmSample = ($perfCases | Where-Object { $_.analisisJmeter } | Select-Object -First 1).analisisJmeter
            $perfFailMsgs = @($perfCases | Where-Object { $_.mensajeError } | ForEach-Object { "[$($_.codigoTC)] $($_.mensajeError)" })
            $stoppedSvcs = @($svcs | Where-Object { -not [bool]$_.disponible } | ForEach-Object { "$($_.servicio) en $($_.host) ($($_.estado))" })
            $veredictoAuto = if ($dictamen -eq 'RECHAZADO' -or @($perfCases | Where-Object { $_.estadoResultado -eq 'FALLIDO' }).Count -gt 0) { "Rechazado" } elseif ($dictamen -eq 'APROBADO_CON_OBS' -or @($perfCases | Where-Object { $_.estadoResultado -in @('BLOQUEADO','OMITIDO') }).Count -gt 0) { "Aprobado con observaciones" } else { "Aprobado" }
            $cuelloAuto = if ($stoppedSvcs.Count -gt 0) { "Servicios detenidos/inaccesibles impiden ejecución completa: $($stoppedSvcs -join '; ')" } elseif ($perfFailMsgs.Count -gt 0) { $perfFailMsgs -join " | " } else { "Sin cuello de botella crítico detectado en los escenarios ejecutados." }
            $capAuto = if ($jmSample -and $jmSample.tps) { "$($jmSample.tps) TPS / comprobantes por segundo (Tasa Autorización FE: $(if($null -ne $jmSample.tasaAutorizacionPct){"$($jmSample.tasaAutorizacionPct)%"}else{'N/D'}))" } else { "Pendiente de medición completa en JMeter (ver detalle de casos de rendimiento: $($perfCases.Count) caso(s))." }
            $infraAuto = if ($svcs.Count -gt 0) { "Servidores evaluados: $((@($svcs | Select-Object -ExpandProperty host -Unique) -join ', ')). Servicios críticos verificados: $($svcs.Count)." } else { "Entorno $ambiente ($codProy). Completar especificaciones de CPU/RAM/nodos/BD/colas en informeRendimientoFE." }
            $logsAuto = if ($perfFailMsgs.Count -gt 0) { $perfFailMsgs -join "`n" } else { $null }

            $perf = [PSCustomObject]@{
                objetivoPrueba         = "Evaluar capacidad de rendimiento, carga, estrés y tasa de autorización de comprobantes electrónicos en $codProy ($alcance)."
                veredictoGeneral       = $veredictoAuto
                capacidadMaxima        = $capAuto
                cuelloBotellaPrincipal = $cuelloAuto
                flujoProbado           = (@($perfCases | ForEach-Object { "[$($_.codigoTC)] $($_.escenario)" }) -join "; ")
                infraestructura        = $infraAuto
                dependenciasMocks      = "Verificar si los Web Services externos de la autoridad tributaria (recepción/autorización) operaron reales en ambiente de pruebas o simulados (mocked)."
                herramienta            = "Apache JMeter (modo Non-GUI + Dashboard HTML) / Validación de servicios y BD"
                throughput             = $(if($jmSample -and $jmSample.tps){"$($jmSample.tps) TPS"}else{"Pendiente / Bloqueado por incidencia previa"})
                latencia               = $(if($jmSample -and ($jmSample.p95Ms -or $jmSample.p99Ms)){"P90: $($jmSample.p90Ms) ms | P95: $($jmSample.p95Ms) ms | P99: $($jmSample.p99Ms) ms"}else{"Pendiente / Ver detalle de casos"})
                tasaErrores            = $(if($jmSample -and $null -ne $jmSample.errorPct){"$($jmSample.errorPct)%"}else{"$(@($perfCases | Where-Object { $_.estadoResultado -eq 'FALLIDO' }).Count) de $($perfCases.Count) caso(s) fallido(s)"})
                tasaAutorizacion       = $(if($jmSample -and $null -ne $jmSample.tasaAutorizacionPct){"$($jmSample.tasaAutorizacionPct)%"}else{"Pendiente de conciliación SQL post-carga"})
                recursos               = $(if($stoppedSvcs.Count -gt 0){"Servicios caídos: $($stoppedSvcs -join '; ')"}else{"Monitoreo de CPU/RAM/I-O/Pool BD"})
                cuellosBotella         = [PSCustomObject]@{
                    aplicacion = $cuelloAuto
                    datos      = "Evaluar contención en tablas de auditoría/logs, índices en claves de acceso y saturación del pool de conexiones bajo concurrencia."
                    mensajeria = "Evaluar lag entre recepción de comprobantes/colas y servicios asíncronos de procesamiento/autorización."
                }
                recomendaciones        = [PSCustomObject]@{
                    cortoPlazo      = "Restablecer y configurar Recovery Actions en servicios detenidos; ajustar pool de conexiones, parámetros de runtime (.NET/JVM) y timeouts."
                    medianoPlazo    = "Optimizar consultas SQL/índices en claves de acceso, desacoplar recepción con colas asíncronas y particionar tablas históricas."
                    infraestructura = "Configurar autoescalado horizontal (HPA/ASG) y alertas proactivas de salud de servicios Windows/contenedores y profundidad de cola."
                }
                anexos                 = [PSCustomObject]@{
                    logsErrores = $logsAuto
                }
            }
        }
        $vPerf = if ($perf.veredictoGeneral) { [string]$perf.veredictoGeneral } else { $dictamen }
        $vPerfColor = switch -Regex ($vPerf) { 'RECHAZ|NO CUMPLE' { "B91C1C" } 'OBS' { "B45309" } default { "15803D" } }
        $vPerfFill  = switch -Regex ($vPerf) { 'RECHAZ|NO CUMPLE' { "FEE2E2" } 'OBS' { "FEF3C7" } default { "DCFCE7" } }

        # 1. Resumen Ejecutivo (Rendimiento y Estrés FE)
        [void]$body.Append((New-ParagraphXml "Informe de Rendimiento y Estrés — Facturación Electrónica" @{ bold = $true; size = 32; color = "0070C0"; pageBreak = $true; before = 60; after = 140 }))
        [void]$body.Append((New-ParagraphXml "1. Resumen Ejecutivo" @{ bold = $true; size = 26; color = "0070C0"; before = 100; after = 80 }))
        [void]$body.Append((New-TableXml @(
            @(
                @{ text = "Aspecto"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
                @{ text = "Detalle"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" }
            ),
            @(
                @{ text = "Objetivo de la prueba"; bold = $true },
                @{ text = $(if($perf.objetivoPrueba){[string]$perf.objetivoPrueba}else{"Evaluar capacidad de ingesta, procesamiento y tasa de autorización de comprobantes electrónicos bajo carga y estrés."}) }
            ),
            @(
                @{ text = "Veredicto general"; bold = $true },
                @{ text = $vPerf; bold = $true; color = $vPerfColor; fill = $vPerfFill; align = "center" }
            ),
            @(
                @{ text = "Capacidad máxima soportada"; bold = $true },
                @{ text = $(if($perf.capacidadMaxima){[string]$perf.capacidadMaxima}else{"-"}) }
            ),
            @(
                @{ text = "Principal cuello de botella detectado"; bold = $true },
                @{ text = $(if($perf.cuelloBotellaPrincipal){[string]$perf.cuelloBotellaPrincipal}else{"-"}) }
            )
        )))

        # 2. Alcance y Arquitectura Evaluada
        [void]$body.Append((New-ParagraphXml "2. Alcance y Arquitectura Evaluada" @{ bold = $true; size = 26; color = "0070C0"; before = 200; after = 80 }))
        [void]$body.Append((New-TableXml @(
            @(
                @{ text = "Dimensión"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" },
                @{ text = "Especificación Evaluada"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" }
            ),
            @(
                @{ text = "Flujo probado"; bold = $true },
                @{ text = $(if($perf.flujoProbado){[string]$perf.flujoProbado}else{"Recepción inicial y/o flujo completo (validación XSD, firma digital, persistencia BD y envío/autorización tributaria)."}) }
            ),
            @(
                @{ text = "Infraestructura del entorno de pruebas"; bold = $true },
                @{ text = $(if($perf.infraestructura){[string]$perf.infraestructura}else{"Servidores/contenedores (CPU, RAM, nodos), motor BD, colas (RabbitMQ/Kafka) y balanceadores."}) }
            ),
            @(
                @{ text = "Dependencias y Mocks"; bold = $true },
                @{ text = $(if($perf.dependenciasMocks){[string]$perf.dependenciasMocks}else{"Especificar si los Web Services de la autoridad tributaria (recepción/autorización offline) fueron simulados (mocked) o reales."}) }
            )
        )))

        # 3. Escenarios y Metodología de Prueba
        [void]$body.Append((New-ParagraphXml "3. Escenarios y Metodología de Prueba" @{ bold = $true; size = 26; color = "0070C0"; before = 200; after = 80 }))
        [void]$body.Append((New-ParagraphXml "Herramienta utilizada: $(if($perf.herramienta){[string]$perf.herramienta}else{'Apache JMeter (modo Non-GUI + Dashboard HTML)'})" @{ bold = $true; size = 20; color = "1F4E78"; before = 20; after = 60 }))
        $escRows = New-Object System.Collections.Generic.List[object]
        $escRows.Add(@(
            @{ text = "Tipo de Prueba"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Objetivo"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Configuración Ejecutada"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" }
        ))
        $escList = if ($perf.escenarios -and @($perf.escenarios).Count -gt 0) { @($perf.escenarios) } else {
            @(
                @{ tipo = "Carga Base (Baseline)"; objetivo = "Medir tiempos en operación normal."; configuracion = "20 usuarios concurrentes durante 15 min." },
                @{ tipo = "Estrés (Stress)"; objetivo = "Encontrar el punto de quiebre del sistema."; configuracion = "Incremento escalonado hasta degradación." },
                @{ tipo = "Picos (Spike)"; objetivo = "Simular avalanchas súbitas (cierre de mes / lotes)."; configuracion = "Salto brusco de carga por 5 minutos." },
                @{ tipo = "Resistencia (Soak)"; objetivo = "Detectar fugas de memoria o saturación de conexiones."; configuracion = "Carga sostenida al 70% durante 4 a 8 horas." }
            )
        }
        foreach ($es in $escList) {
            $escRows.Add(@(
                @{ text = [string]$es.tipo; bold = $true },
                @{ text = [string]$es.objetivo },
                @{ text = [string]$es.configuracion }
            ))
        }
        [void]$body.Append((New-TableXml $escRows))

        # 4. Métricas Clave y Resultados (KPIs vs. SLA)
        [void]$body.Append((New-ParagraphXml "4. Métricas Clave y Resultados (KPIs vs. SLA)" @{ bold = $true; size = 26; color = "0070C0"; before = 200; after = 80 }))
        $kpiRows = New-Object System.Collections.Generic.List[object]
        $kpiRows.Add(@(
            @{ text = "Métrica / KPI"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "SLA Definido"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Resultado Obtenido"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
            @{ text = "Cumplimiento"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" }
        ))
        if ($perf.kpis -and @($perf.kpis).Count -gt 0) {
            foreach ($k in @($perf.kpis)) {
                $kEst = if ($k.estado) { [string]$k.estado } else { "EVALUADO" }
                $kClr = switch -Regex ($kEst) { 'NO CUMPLE|FALL' { "B91C1C" } 'OBS|ALERT' { "B45309" } default { "15803D" } }
                $kFill = switch -Regex ($kEst) { 'NO CUMPLE|FALL' { "FEE2E2" } 'OBS|ALERT' { "FEF3C7" } default { "DCFCE7" } }
                $kpiRows.Add(@(
                    @{ text = [string]$k.metrica; bold = $true },
                    @{ text = [string]$k.sla; align = "center" },
                    @{ text = [string]$k.obtenido; align = "center"; bold = $true },
                    @{ text = $kEst; align = "center"; bold = $true; color = $kClr; fill = $kFill }
                ))
            }
        } else {
            $kpiRows.Add(@( @{ text = "Throughput (TPS / RPS)"; bold = $true }, @{ text = $(if($perf.slaThroughput){[string]$perf.slaThroughput}else{"-"}); align = "center" }, @{ text = $(if($perf.throughput){[string]$perf.throughput}else{"-"}); align = "center"; bold = $true }, @{ text = "-"; align = "center" } ))
            $kpiRows.Add(@( @{ text = "Latencia Promedio / P95 / P99"; bold = $true }, @{ text = $(if($perf.slaLatencia){[string]$perf.slaLatencia}else{"-"}); align = "center" }, @{ text = $(if($perf.latencia){[string]$perf.latencia}else{"-"}); align = "center"; bold = $true }, @{ text = "-"; align = "center" } ))
            $kpiRows.Add(@( @{ text = "Tasa de Errores (%) / Pérdida de datos"; bold = $true }, @{ text = "0% pérdida fiscal"; align = "center" }, @{ text = $(if($perf.tasaErrores){[string]$perf.tasaErrores}else{"-"}); align = "center"; bold = $true }, @{ text = "-"; align = "center" } ))
            $kpiRows.Add(@( @{ text = "Tasa de Autorización FE (%)"; bold = $true }, @{ text = $(if($perf.slaAutorizacion){[string]$perf.slaAutorizacion}else{">= 99%"}); align = "center" }, @{ text = $(if($perf.tasaAutorizacion){[string]$perf.tasaAutorizacion}else{"-"}); align = "center"; bold = $true }, @{ text = "-"; align = "center" } ))
            $kpiRows.Add(@( @{ text = "Uso de Recursos (CPU / RAM / Disco / Pool BD)"; bold = $true }, @{ text = $(if($perf.slaRecursos){[string]$perf.slaRecursos}else{"< 80%"}); align = "center" }, @{ text = $(if($perf.recursos){[string]$perf.recursos}else{"-"}); align = "center" }, @{ text = "-"; align = "center" } ))
        }
        [void]$body.Append((New-TableXml $kpiRows))

        # 5. Análisis de Cuellos de Botella
        [void]$body.Append((New-ParagraphXml "5. Análisis de Cuellos de Botella" @{ bold = $true; size = 26; color = "0070C0"; before = 200; after = 80 }))
        $cb = $perf.cuellosBotella
        [void]$body.Append((New-TableXml @(
            @(
                @{ text = "Capa"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" },
                @{ text = "Hallazgos y Degradación Detectada"; fill = "4F81BD"; color = "FFFFFF"; bold = $true; align = "center" }
            ),
            @(
                @{ text = "Capa de Aplicación"; bold = $true },
                @{ text = $(if($cb -and $cb.aplicacion){[string]$cb.aplicacion}else{"Sin hallazgos críticos reportados (evaluar validación criptográfica XML y parseo de comprobantes con alto número de detalles)."}) }
            ),
            @(
                @{ text = "Capa de Datos (BD)"; bold = $true },
                @{ text = $(if($cb -and $cb.datos){[string]$cb.datos}else{"Sin hallazgos críticos reportados (evaluar contención en tablas de auditoría/logs, índices en claves de acceso y pool de conexiones)."}) }
            ),
            @(
                @{ text = "Mensajería / Colas"; bold = $true },
                @{ text = $(if($cb -and $cb.mensajeria){[string]$cb.mensajeria}else{"Sin hallazgos críticos reportados (evaluar lag entre recepción y procesamiento asíncrono)."}) }
            )
        )))

        # 6. Recomendaciones y Plan de Acción
        [void]$body.Append((New-ParagraphXml "6. Recomendaciones y Plan de Acción" @{ bold = $true; size = 26; color = "0070C0"; before = 200; after = 80 }))
        $rec = $perf.recomendaciones
        [void]$body.Append((New-TableXml @(
            @(
                @{ text = "Horizonte / Prioridad"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" },
                @{ text = "Acciones Concretas Recomendadas"; fill = "1F4E78"; color = "FFFFFF"; bold = $true; align = "center" }
            ),
            @(
                @{ text = "Corto plazo (Ajustes de configuración)"; bold = $true; fill = "FEF3C7"; color = "B45309" },
                @{ text = $(if($rec -and $rec.cortoPlazo){[string]$rec.cortoPlazo}else{"Ajustar tamaño del pool de conexiones, parámetros de runtime (.NET/JVM/Node) y timeouts."}) }
            ),
            @(
                @{ text = "Mediano plazo (Optimización de código/BD)"; bold = $true; fill = "EFF6FF"; color = "1F4E78" },
                @{ text = $(if($rec -and $rec.medianoPlazo){[string]$rec.medianoPlazo}else{"Desacoplar recepción con colas asíncronas, optimizar consultas SQL/índices y particionar tablas históricas."}) }
            ),
            @(
                @{ text = "Infraestructura (Autoescalado)"; bold = $true; fill = "DCFCE7"; color = "15803D" },
                @{ text = $(if($rec -and $rec.infraestructura){[string]$rec.infraestructura}else{"Configurar autoescalado horizontal (HPA en Kubernetes o grupos de autoescalado) por CPU o profundidad de cola."}) }
            )
        )))

        # 7. Anexos (Gráficas de correlación, monitoreo e infraestructura, logs del punto de quiebre)
        [void]$body.Append((New-ParagraphXml "7. Anexos — Gráficas, Monitoreo y Logs de Errores" @{ bold = $true; size = 26; color = "0070C0"; pageBreak = $true; before = 80; after = 100 }))
        $anx = $perf.anexos
        $anxIdx = 0
        if ($anx -and $anx.graficasCorrelacion) {
            [void]$body.Append((New-ParagraphXml "7.1 Gráficas de Correlación (Throughput vs. Latencia vs. Usuarios Virtuales)" @{ bold = $true; size = 20; color = "1F4E78"; before = 80; after = 40 }))
            foreach ($g in @($anx.graficasCorrelacion)) {
                $anxIdx++
                if ($g.screenshotPath -and (Test-Path -LiteralPath ([string]$g.screenshotPath))) {
                    [void]$body.Append((Register-Image ([System.IO.File]::ReadAllBytes([string]$g.screenshotPath)) 560))
                    [void]$body.Append((New-ParagraphXml "Anexo $anxIdx`: $(if($g.caption){[string]$g.caption}else{'Gráfica de correlación JMeter'})" @{ size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
                } elseif ($g.screenshotBase64) {
                    [void]$body.Append((Register-Image ([Convert]::FromBase64String([string]$g.screenshotBase64)) 560))
                    [void]$body.Append((New-ParagraphXml "Anexo $anxIdx`: $(if($g.caption){[string]$g.caption}else{'Gráfica de correlación JMeter'})" @{ size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
                }
            }
        }
        if ($anx -and $anx.capturasMonitoreo) {
            [void]$body.Append((New-ParagraphXml "7.2 Capturas de Monitoreo de Infraestructura (Grafana / Datadog / Zabbix)" @{ bold = $true; size = 20; color = "1F4E78"; before = 80; after = 40 }))
            foreach ($m in @($anx.capturasMonitoreo)) {
                $anxIdx++
                if ($m.screenshotPath -and (Test-Path -LiteralPath ([string]$m.screenshotPath))) {
                    [void]$body.Append((Register-Image ([System.IO.File]::ReadAllBytes([string]$m.screenshotPath)) 560))
                    [void]$body.Append((New-ParagraphXml "Anexo $anxIdx`: $(if($m.caption){[string]$m.caption}else{'Monitoreo de infraestructura'})" @{ size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
                } elseif ($m.screenshotBase64) {
                    [void]$body.Append((Register-Image ([Convert]::FromBase64String([string]$m.screenshotBase64)) 560))
                    [void]$body.Append((New-ParagraphXml "Anexo $anxIdx`: $(if($m.caption){[string]$m.caption}else{'Monitoreo de infraestructura'})" @{ size = 16; color = "6B7280"; align = "center"; before = 0; after = 60 }))
                }
            }
        }
        if ($anx -and $anx.logsErrores) {
            [void]$body.Append((New-ParagraphXml "7.3 Logs Representativos de Errores en el Punto de Quiebre" @{ bold = $true; size = 20; color = "B91C1C"; before = 80; after = 40 }))
            [void]$body.Append((New-ParagraphXml ([string]$anx.logsErrores) @{ font = "Courier New"; size = 15; fill = "FEF2F2"; color = "7F1D1D"; before = 20; after = 80 }))
        }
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
