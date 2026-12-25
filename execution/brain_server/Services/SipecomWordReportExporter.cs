using System.IO.Compression;
using System.Security;
using System.Text;
using System.Text.Json;

namespace SipeAgentBrain.Server.Services;

/// <summary>
/// Genera un Informe de Pruebas de Aceptación (QA - IPA) en formato corporativo Word (.docx)
/// de SIPECOM S.A. usando OpenXML puro (System.IO.Compression.ZipArchive), embebiendo el
/// logo oficial de SIPECOM en el encabezado y las capturas de pantalla PNG (base64) de cada caso.
/// </summary>
public static class SipecomWordReportExporter
{
    private static string Esc(object? val) => SecurityElement.Escape(val?.ToString() ?? "") ?? "";

    private static string Para(
        string text,
        bool bold = false,
        int size = 20,
        string? color = "1F2937",
        string align = "left",
        int before = 40,
        int after = 80,
        string? fill = null,
        string font = "Calibri",
        bool pageBreak = false)
    {
        var pb = pageBreak ? "<w:pageBreakBefore/>" : "";
        var jc = align != "left" ? $"<w:jc w:val=\"{align}\"/>" : "";
        var shd = !string.IsNullOrEmpty(fill) ? $"<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"{fill}\"/>" : "";
        var b = bold ? "<w:b/>" : "";
        var clr = !string.IsNullOrEmpty(color) ? $"<w:color w:val=\"{color}\"/>" : "";
        var rPr = $"<w:rPr><w:rFonts w:ascii=\"{font}\" w:hAnsi=\"{font}\"/>{b}{clr}<w:sz w:val=\"{size}\"/><w:szCs w:val=\"{size}\"/></w:rPr>";

        var lines = (text ?? "").Replace("\r\n", "\n").Split('\n');
        var runs = new StringBuilder();
        for (int i = 0; i < lines.Length; i++)
        {
            if (i > 0) runs.Append("<w:r><w:br/></w:r>");
            runs.Append($"<w:r>{rPr}<w:t xml:space=\"preserve\">{Esc(lines[i])}</w:t></w:r>");
        }
        return $"<w:p><w:pPr>{pb}{jc}{shd}<w:spacing w:before=\"{before}\" w:after=\"{after}\"/></w:pPr>{runs}</w:p>";
    }

    private sealed record Cell(string Text, string? Fill = null, string? Color = "1F2937", bool Bold = false, string Align = "left", int Span = 1, int Size = 18);

    private static string Table(List<List<Cell>> rows)
    {
        var sb = new StringBuilder();
        sb.Append("<w:tbl><w:tblPr><w:tblW w:w=\"5000\" w:type=\"pct\"/><w:tblBorders>");
        sb.Append("<w:top w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"BFBFBF\"/>");
        sb.Append("<w:left w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"BFBFBF\"/>");
        sb.Append("<w:bottom w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"BFBFBF\"/>");
        sb.Append("<w:right w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"BFBFBF\"/>");
        sb.Append("<w:insideH w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"D9D9D9\"/>");
        sb.Append("<w:insideV w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"D9D9D9\"/>");
        sb.Append("</w:tblBorders><w:tblCellMar><w:top w:w=\"70\" w:type=\"dxa\"/><w:left w:w=\"110\" w:type=\"dxa\"/><w:bottom w:w=\"70\" w:type=\"dxa\"/><w:right w:w=\"110\" w:type=\"dxa\"/></w:tblCellMar></w:tblPr>");

        foreach (var row in rows)
        {
            sb.Append("<w:tr>");
            foreach (var c in row)
            {
                var span = c.Span > 1 ? $"<w:gridSpan w:val=\"{c.Span}\"/>" : "";
                var fill = !string.IsNullOrEmpty(c.Fill) ? $"<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"{c.Fill}\"/>" : "";
                sb.Append($"<w:tc><w:tcPr>{span}{fill}<w:vAlign w:val=\"center\"/></w:tcPr>");
                sb.Append(Para(c.Text, c.Bold, c.Size, c.Color, c.Align, 20, 20));
                sb.Append("</w:tc>");
            }
            sb.Append("</w:tr>");
        }
        sb.Append("</w:tbl>");
        return sb.ToString();
    }

    public static byte[] BuildReport(
        Dictionary<string, object?> project,
        Dictionary<string, object?> execution,
        List<Dictionary<string, object?>> results,
        List<Dictionary<string, object?>> envConfigs,
        string? logoPngPath = null)
    {
        var codProy = project.GetValueOrDefault("CodigoProyecto")?.ToString() ?? "PROYECTO";
        var cliente = project.GetValueOrDefault("NombreCliente")?.ToString() ?? codProy;
        var alcance = execution.GetValueOrDefault("AlcancePrueba")?.ToString() ?? "Pruebas de Aceptación QA";
        var ambiente = execution.GetValueOrDefault("Ambiente")?.ToString() ?? "QA";
        var version = execution.GetValueOrDefault("VersionInforme")?.ToString() ?? "1.0";
        var autor = execution.GetValueOrDefault("EjecutorNombre")?.ToString() ?? "Agente QA SIPECOM";
        var autorCargo = execution.GetValueOrDefault("EjecutorCargo")?.ToString() ?? "Analista QA";
        var revisor = execution.GetValueOrDefault("RevisorNombre")?.ToString() ?? "Líder QA SIPECOM";
        var revCargo = execution.GetValueOrDefault("RevisorCargo")?.ToString() ?? "Líder QA";
        var dictamen = execution.GetValueOrDefault("Dictamen")?.ToString() ?? "EN_PROGRESO";
        var conclusion = execution.GetValueOrDefault("ConclusionEjecutiva")?.ToString() ?? "";
        var fechaStr = execution.GetValueOrDefault("FechaEjecucionUtc") is DateTime dt
            ? dt.ToLocalTime().ToString("dd/MM/yyyy")
            : DateTime.Now.ToString("dd/MM/yyyy");

        int totAll = results.Count;
        int totOk = results.Count(r => string.Equals(r.GetValueOrDefault("EstadoResultado")?.ToString(), "EXITOSO", StringComparison.OrdinalIgnoreCase));
        int totFail = results.Count(r => string.Equals(r.GetValueOrDefault("EstadoResultado")?.ToString(), "FALLIDO", StringComparison.OrdinalIgnoreCase));
        int totBlk = results.Count(r => r.GetValueOrDefault("EstadoResultado")?.ToString() is "BLOQUEADO" or "OMITIDO");
        int totPend = results.Count(r => string.Equals(r.GetValueOrDefault("EstadoResultado")?.ToString(), "PENDIENTE", StringComparison.OrdinalIgnoreCase));
        double pctOk = totAll > 0 ? Math.Round(totOk * 100.0 / totAll, 1) : 0.0;

        string dictColor = dictamen switch
        {
            "APROBADO" => "15803D",
            "APROBADO_CON_OBS" => "B45309",
            "RECHAZADO" => "B91C1C",
            _ => "1D4ED8"
        };

        var mediaItems = new List<(string EntryPath, byte[] Bytes)>();
        var docRels = new List<(string RelId, string Target)>();
        int imgCounter = 1;
        int nextRelId = 3; // rId1 = header1, rId2 = footer1

        string AddImageParagraph(byte[] imgBytes, int widthPx = 540, int heightPx = 304)
        {
            imgCounter++;
            var name = $"image{imgCounter}.png";
            var rId = $"rId{nextRelId++}";
            mediaItems.Add(($"word/media/{name}", imgBytes));
            docRels.Add((rId, $"media/{name}"));
            long cx = widthPx * 9525L;
            long cy = heightPx * 9525L;
            return $"<w:p><w:pPr><w:jc w:val=\"center\"/><w:spacing w:before=\"60\" w:after=\"100\"/></w:pPr><w:r><w:drawing><wp:inline xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><wp:extent cx=\"{cx}\" cy=\"{cy}\"/><wp:docPr id=\"{imgCounter}\" name=\"{name}\"/><a:graphic><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:pic><pic:nvPicPr><pic:cNvPr id=\"{imgCounter}\" name=\"{name}\"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" r:embed=\"{rId}\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"{cx}\" cy=\"{cy}\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>";
        }

        var body = new StringBuilder();

        // === PORTADA CORPORATIVA SIPECOM (QA - IPA) ===
        body.Append(Para("", before: 400, after: 200));
        body.Append(Para("Informe de Pruebas de Aceptación", true, 44, "0070C0", "center", 200, 160));
        body.Append(Para($"QA - IPA – {alcance} - {cliente}", true, 30, "1F4E78", "center", 80, 200));
        body.Append(Para($"Proyecto: {codProy}  |  Ambiente: {ambiente}", false, 22, "4B5563", "center", 40, 160));
        body.Append(Para(fechaStr, true, 24, "1F2937", "center", 120, 80));
        body.Append(Para($"VERSIÓN {version}", true, 24, "0070C0", "center", 40, 360));

        body.Append(Para("Historial de Elaboración", true, 24, "0070C0", "left", 200, 80));
        body.Append(Para("Autores", true, 20, "1F4E78", "left", 40, 60));
        body.Append(Table([
            [new Cell("Nombre", "0070C0", "FFFFFF", true, "center"), new Cell("Cargo", "0070C0", "FFFFFF", true, "center"), new Cell("Fecha", "0070C0", "FFFFFF", true, "center")],
            [new Cell(autor), new Cell(autorCargo), new Cell(fechaStr, Align: "center")]
        ]));

        body.Append(Para("Historial de Revisión", true, 24, "0070C0", "left", 220, 80));
        body.Append(Table([
            [new Cell("Nombre", "0070C0", "FFFFFF", true, "center"), new Cell("Cargo", "0070C0", "FFFFFF", true, "center"), new Cell("Fecha", "0070C0", "FFFFFF", true, "center")],
            [new Cell(revisor), new Cell(revCargo), new Cell(fechaStr, Align: "center")]
        ]));

        // === SECCIÓN 1: RESUMEN EJECUTIVO ===
        body.Append(Para("1. Resumen Ejecutivo de Ejecución QA", true, 28, "0070C0", "left", 80, 140, pageBreak: true));
        body.Append(Table([
            [new Cell("Métrica", "1F4E78", "FFFFFF", true, "center"), new Cell("Valor", "1F4E78", "FFFFFF", true, "center"), new Cell("Detalle", "1F4E78", "FFFFFF", true, "center")],
            [new Cell("Total Casos Evaluados", Bold: true), new Cell($"{totAll}", Bold: true, Align: "center"), new Cell($"Corrida registrada en SIPE_AGENT_BRAIN (Ambiente {ambiente})")],
            [new Cell("Exitosos (Aprobados)", Color: "15803D", Bold: true), new Cell($"{totOk}", "DCFCE7", "15803D", true, "center"), new Cell($"Tasa de aprobación: {pctOk}%")],
            [new Cell("Fallidos (Defectos)", Color: "B91C1C", Bold: true), new Cell($"{totFail}", totFail > 0 ? "FEE2E2" : null, "B91C1C", true, "center"), new Cell("Casos con error funcional o de aserción")],
            [new Cell("Bloqueados / Omitidos", Color: "B45309", Bold: true), new Cell($"{totBlk}", Color: "B45309", Bold: true, Align: "center"), new Cell("Dependencias de VPN, sesión o entorno")],
            [new Cell("Pendientes", Bold: true), new Cell($"{totPend}", Align: "center"), new Cell("Casos pendientes de automatizar")],
            [new Cell("Dictamen de Certificación", "F3F4F6", Bold: true), new Cell(dictamen, "F3F4F6", dictColor, true, "center"), new Cell(string.IsNullOrWhiteSpace(conclusion) ? "Generado por Agente Ejecutor QA SIPECOM" : conclusion, "F3F4F6")]
        ]));

        // === SECCIÓN 2: ENTORNO Y SERVICIOS ===
        body.Append(Para("2. Entorno Evaluado y Verificación de Servicios", true, 28, "0070C0", "left", 240, 120));
        var publicCfg = envConfigs.Where(c => c.GetValueOrDefault("EsSecreto") is not true && c.GetValueOrDefault("EsSecreto")?.ToString() != "1").ToList();
        if (publicCfg.Count > 0)
        {
            var cfgRows = new List<List<Cell>>
            {
                new() { new Cell("Componente", "4F81BD", "FFFFFF", true, "center"), new Cell("Parámetro", "4F81BD", "FFFFFF", true, "center"), new Cell("Valor (sin credenciales)", "4F81BD", "FFFFFF", true, "center"), new Cell("Detalle", "4F81BD", "FFFFFF", true, "center") }
            };
            foreach (var c in publicCfg)
            {
                cfgRows.Add([
                    new Cell(c.GetValueOrDefault("Componente")?.ToString() ?? "", Bold: true),
                    new Cell(c.GetValueOrDefault("ClaveConfig")?.ToString() ?? ""),
                    new Cell(c.GetValueOrDefault("ValorConfig")?.ToString() ?? ""),
                    new Cell(c.GetValueOrDefault("Observacion")?.ToString() ?? "")
                ]);
            }
            body.Append(Table(cfgRows));
        }

        var svcJson = execution.GetValueOrDefault("EstadoServiciosJson")?.ToString();
        if (!string.IsNullOrWhiteSpace(svcJson))
        {
            try
            {
                using var doc = JsonDocument.Parse(svcJson);
                if (doc.RootElement.ValueKind == JsonValueKind.Array && doc.RootElement.GetArrayLength() > 0)
                {
                    body.Append(Para("2.1 Estado de Servicios Windows Críticos", true, 22, "1F4E78", "left", 180, 80));
                    var sRows = new List<List<Cell>>
                    {
                        new()
                        {
                            new Cell("Servidor", "4F81BD", "FFFFFF", true, "center"),
                            new Cell("Servicio", "4F81BD", "FFFFFF", true, "center"),
                            new Cell("Estado", "4F81BD", "FFFFFF", true, "center"),
                            new Cell("Disponibilidad", "4F81BD", "FFFFFF", true, "center")
                        }
                    };
                    foreach (var el in doc.RootElement.EnumerateArray())
                    {
                        var host = el.TryGetProperty("host", out var hp) ? hp.GetString() ?? "" : "";
                        var svc = el.TryGetProperty("servicio", out var sp) ? sp.GetString() ?? "" : (el.TryGetProperty("name", out var np) ? np.GetString() ?? "" : "");
                        var est = el.TryGetProperty("estado", out var ep) ? ep.GetString() ?? "" : (el.TryGetProperty("status", out var stp) ? stp.GetString() ?? "" : "");
                        bool ok = el.TryGetProperty("disponible", out var dp) ? dp.GetBoolean() : est.Equals("Running", StringComparison.OrdinalIgnoreCase);
                        sRows.Add([
                            new Cell(host),
                            new Cell(svc, Bold: true),
                            new Cell(est, Color: ok ? "15803D" : "B91C1C", Bold: true, Align: "center"),
                            new Cell(ok ? "DISPONIBLE" : "NO DISPONIBLE", ok ? "DCFCE7" : "FEE2E2", ok ? "15803D" : "B91C1C", true, "center")
                        ]);
                    }
                    body.Append(Table(sRows));
                }
            }
            catch { /* JSON opcional malformado */ }
        }

        // === SECCIÓN 3: EVIDENCIA POR CASO ===
        body.Append(Para("3. Evidencia Detallada por Caso de Prueba", true, 28, "0070C0", "left", 80, 140, pageBreak: true));
        for (int idx = 0; idx < results.Count; idx++)
        {
            var r = results[idx];
            var tc = r.GetValueOrDefault("CodigoTC")?.ToString() ?? $"TC-{idx + 1}";
            var esc = r.GetValueOrDefault("Escenario")?.ToString() ?? "";
            var func = r.GetValueOrDefault("Funcionalidad")?.ToString() ?? "Funcional";
            var tipo = r.GetValueOrDefault("TipoPrueba")?.ToString() ?? "Positivo(+)";
            var crit = r.GetValueOrDefault("Criticidad")?.ToString() ?? "Media";
            var prec = r.GetValueOrDefault("Precondiciones")?.ToString() ?? "Ambiente QA operativo";
            var datos = r.GetValueOrDefault("DatosRequeridos")?.ToString() ?? "Según archivo qa-env del proyecto";
            var est = r.GetValueOrDefault("EstadoResultado")?.ToString() ?? "PENDIENTE";
            var errMsg = r.GetValueOrDefault("MensajeError")?.ToString();
            var xmlEv = r.GetValueOrDefault("XmlEvidencia")?.ToString();
            var obs = r.GetValueOrDefault("Observaciones")?.ToString();

            var (estColor, estFill) = est switch
            {
                "EXITOSO" => ("15803D", "DCFCE7"),
                "FALLIDO" => ("B91C1C", "FEE2E2"),
                "BLOQUEADO" or "OMITIDO" => ("B45309", "FEF3C7"),
                _ => ("4B5563", "F3F4F6")
            };

            body.Append(Para($"[{tc}] {esc}", true, 24, est == "FALLIDO" ? "B91C1C" : "1F4E78", "left", 100, 80, pageBreak: idx > 0));
            body.Append(Table([
                [new Cell("Funcionalidad", "D9E1F2", Bold: true, Align: "center"), new Cell("Escenario", "D9E1F2", Bold: true, Align: "center"), new Cell("Tipo / Criticidad", "D9E1F2", Bold: true, Align: "center"), new Cell("Resultado", "D9E1F2", Bold: true, Align: "center")],
                [new Cell(func), new Cell(esc), new Cell($"{tipo} / {crit}", Align: "center"), new Cell(est, estFill, estColor, true, "center")],
                [new Cell("Precondiciones", "4F81BD", "FFFFFF", true, "center", 2), new Cell("Datos Requeridos", "4F81BD", "FFFFFF", true, "center", 2)],
                [new Cell(prec, Span: 2), new Cell(datos, Span: 2)],
                [new Cell("Pasos Ejecutados y Evidencias", "1F4E78", "FFFFFF", true, "center", 4)]
            ]));

            var pasosJson = r.GetValueOrDefault("DetallePasosJson")?.ToString();
            if (!string.IsNullOrWhiteSpace(pasosJson))
            {
                try
                {
                    using var pDoc = JsonDocument.Parse(pasosJson);
                    if (pDoc.RootElement.ValueKind == JsonValueKind.Array)
                    {
                        int stepIdx = 0;
                        foreach (var st in pDoc.RootElement.EnumerateArray())
                        {
                            stepIdx++;
                            if (st.ValueKind == JsonValueKind.String)
                            {
                                var sTxt = st.GetString() ?? "";
                                var hdr = sTxt.StartsWith("Paso ", StringComparison.OrdinalIgnoreCase) ? sTxt : $"Paso {stepIdx}: {sTxt}";
                                body.Append(Para(hdr, true, 20, "1F4E78", "left", 100, 40, "F8FAFC"));
                            }
                            else if (st.ValueKind == JsonValueKind.Object)
                            {
                                var numStr = st.TryGetProperty("numero", out var np) ? np.ToString() : stepIdx.ToString();
                                var pTxt = st.TryGetProperty("paso", out var pp) ? pp.GetString() ?? ""
                                    : (st.TryGetProperty("accion", out var ap) ? ap.GetString() ?? "" : "Acción ejecutada");
                                var pResVal = st.TryGetProperty("resultado", out var rp) ? rp.GetString() ?? "" : "";
                                var pResColor = pResVal.StartsWith("OK", StringComparison.OrdinalIgnoreCase) || pResVal.StartsWith("EXITOSO", StringComparison.OrdinalIgnoreCase)
                                    ? "15803D"
                                    : (pResVal.StartsWith("FALL", StringComparison.OrdinalIgnoreCase) || pResVal.StartsWith("ERROR", StringComparison.OrdinalIgnoreCase) ? "B91C1C" : "1F4E78");
                                var hdr = pTxt.StartsWith("Paso ", StringComparison.OrdinalIgnoreCase) ? pTxt : $"Paso {numStr}: {pTxt}";
                                if (!string.IsNullOrWhiteSpace(pResVal)) hdr += $"  [{pResVal}]";
                                body.Append(Para(hdr, true, 20, pResColor, "left", 120, 40, "F8FAFC"));

                                var expStr = st.TryGetProperty("resultadoEsperado", out var expP) ? expP.GetString() : null;
                                var obsStr = st.TryGetProperty("resultadoObservado", out var obsP) ? obsP.GetString() : null;
                                if (!string.IsNullOrWhiteSpace(expStr) || !string.IsNullOrWhiteSpace(obsStr))
                                {
                                    var parts = new List<string>();
                                    if (!string.IsNullOrWhiteSpace(expStr)) parts.Add($"Esperado: {expStr}");
                                    if (!string.IsNullOrWhiteSpace(obsStr)) parts.Add($"Observado: {obsStr}");
                                    body.Append(Para(string.Join("  |  ", parts), false, 18, "374151", "left", 10, 40));
                                }

                                if (st.TryGetProperty("evidenciaTexto", out var ep) && !string.IsNullOrWhiteSpace(ep.GetString()))
                                    body.Append(Para(ep.GetString()!, false, 16, "111827", "left", 20, 60, "F3F4F6", "Courier New"));
                                if (st.TryGetProperty("screenshotBase64", out var b64) && !string.IsNullOrWhiteSpace(b64.GetString()))
                                {
                                    try
                                    {
                                        body.Append(AddImageParagraph(Convert.FromBase64String(b64.GetString()!)));
                                        var cap = st.TryGetProperty("caption", out var cp) && !string.IsNullOrWhiteSpace(cp.GetString())
                                            ? cp.GetString()!
                                            : $"Evidencia visual — Paso {numStr} ({tc})";
                                        body.Append(Para($"Figura {numStr}: {cap}", false, 16, "6B7280", "center", 0, 80));
                                    }
                                    catch { }
                                }
                            }
                        }
                    }
                }
                catch { body.Append(Para(pasosJson, false, 18, "1F2937", "left", 60, 60)); }
            }

            if (!string.IsNullOrWhiteSpace(xmlEv))
            {
                body.Append(Para("Evidencia XML / Payload:", true, 18, "1F4E78", "left", 80, 40));
                body.Append(Para(xmlEv, false, 15, "111827", "left", 20, 80, "F2F2F2", "Courier New"));
            }

            if (est == "FALLIDO" && !string.IsNullOrWhiteSpace(errMsg))
            {
                body.Append(Para("❌ ERROR DE EJECUCIÓN", true, 22, "B91C1C", "left", 100, 60));
                body.Append(Table([
                    [new Cell("Caso de Prueba", "B91C1C", "FFFFFF", true, "center"), new Cell("Detalle del Error", "B91C1C", "FFFFFF", true, "center")],
                    [new Cell($"[{tc}] {esc}"), new Cell(errMsg, Color: "991B1B")]
                ]));
            }
            if (!string.IsNullOrWhiteSpace(obs))
                body.Append(Para($"Observaciones: {obs}", false, 18, "4B5563", "left", 60, 80));
        }

        // === EMPAQUETADO OPENXML (.DOCX) ===
        var resolvedLogo = logoPngPath ?? Path.Combine(AppContext.BaseDirectory, "Assets", "logo_sipecom.png");
        bool hasLogo = File.Exists(resolvedLogo);

        using var ms = new MemoryStream();
        using (var zip = new ZipArchive(ms, ZipArchiveMode.Create, leaveOpen: true))
        {
            void AddText(string path, string content)
            {
                var entry = zip.CreateEntry(path, CompressionLevel.Optimal);
                using var w = new StreamWriter(entry.Open(), new UTF8Encoding(false));
                w.Write(content);
            }
            void AddBytes(string path, byte[] data)
            {
                var entry = zip.CreateEntry(path, CompressionLevel.Optimal);
                using var s = entry.Open();
                s.Write(data, 0, data.Length);
            }

            AddText("[Content_Types].xml",
                "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Default Extension=\"png\" ContentType=\"image/png\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/><Override PartName=\"/word/header1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml\"/><Override PartName=\"/word/footer1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml\"/></Types>");

            AddText("_rels/.rels",
                "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>");

            var rels = new StringBuilder("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/header\" Target=\"header1.xml\"/><Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer\" Target=\"footer1.xml\"/>");
            foreach (var r in docRels)
                rels.Append($"<Relationship Id=\"{r.RelId}\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"{r.Target}\"/>");
            rels.Append("</Relationships>");
            AddText("word/_rels/document.xml.rels", rels.ToString());

            if (hasLogo)
            {
                AddBytes("word/media/logo_sipecom.png", File.ReadAllBytes(resolvedLogo));
                AddText("word/_rels/header1.xml.rels",
                    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"media/logo_sipecom.png\"/></Relationships>");
                AddText("word/header1.xml",
                    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:hdr xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><w:p><w:pPr><w:jc w:val=\"center\"/></w:pPr><w:r><w:drawing><wp:inline><wp:extent cx=\"1895475\" cy=\"666750\"/><wp:docPr id=\"1\" name=\"LogoSIPECOM\"/><a:graphic><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:pic><pic:nvPicPr><pic:cNvPr id=\"1\" name=\"LogoSIPECOM\"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed=\"rId1\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1895475\" cy=\"666750\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p></w:hdr>");
            }
            else
            {
                AddText("word/header1.xml",
                    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:hdr xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:p><w:pPr><w:jc w:val=\"center\"/></w:pPr><w:r><w:rPr><w:b/><w:color w:val=\"0070C0\"/><w:sz w:val=\"24\"/></w:rPr><w:t>SIPECOM S.A. — Control de Calidad (QA)</w:t></w:r></w:p></w:hdr>");
            }

            AddText("word/footer1.xml",
                $"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:ftr xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:p><w:pPr><w:jc w:val=\"center\"/></w:pPr><w:r><w:rPr><w:color w:val=\"6B7280\"/><w:sz w:val=\"16\"/></w:rPr><w:t xml:space=\"preserve\">SIPECOM S.A. — Informe de Pruebas de Aceptación ({Esc(codProy)})  |  Página </w:t></w:r><w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText xml:space=\"preserve\"> PAGE </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"end\"/></w:r><w:r><w:rPr><w:color w:val=\"6B7280\"/><w:sz w:val=\"16\"/></w:rPr><w:t xml:space=\"preserve\"> de </w:t></w:r><w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText xml:space=\"preserve\"> NUMPAGES </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"end\"/></w:r></w:p></w:ftr>");

            foreach (var m in mediaItems) AddBytes(m.EntryPath, m.Bytes);

            AddText("word/document.xml",
                $"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><w:body>{body}<w:sectPr><w:headerReference w:type=\"default\" r:id=\"rId1\"/><w:footerReference w:type=\"default\" r:id=\"rId2\"/><w:pgSz w:w=\"12240\" w:h=\"15840\"/><w:pgMar w:top=\"1440\" w:right=\"1080\" w:bottom=\"1200\" w:left=\"1080\" w:header=\"540\" w:footer=\"540\"/></w:sectPr></w:body></w:document>");
        }
        return ms.ToArray();
    }
}
