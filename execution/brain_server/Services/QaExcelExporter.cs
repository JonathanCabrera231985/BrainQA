using System.IO.Compression;
using System.Security;
using System.Text;

namespace SipeAgentBrain.Server.Services;

public static class QaExcelExporter
{
    private static string Esc(object? val) => SecurityElement.Escape(val?.ToString() ?? "") ?? "";

    private static string ColLetter(int index)
    {
        var sb = new StringBuilder();
        while (index > 0)
        {
            int mod = (index - 1) % 26;
            sb.Insert(0, (char)('A' + mod));
            index = (index - mod) / 26;
        }
        return sb.ToString();
    }

    private static string InlineCell(int row, int col, string text, int styleId = 0) =>
        $"<c r=\"{ColLetter(col)}{row}\" s=\"{styleId}\" t=\"inlineStr\"><is><t xml:space=\"preserve\">{Esc(text)}</t></is></c>";

    public static byte[] BuildWorkbook(
        Dictionary<string, object?> project,
        Dictionary<string, object?> suite,
        List<Dictionary<string, object?>> cases,
        List<Dictionary<string, object?>> findings,
        List<Dictionary<string, object?>> checklists)
    {
        var codProyecto = project.GetValueOrDefault("CodigoProyecto")?.ToString() ?? "PROYECTO";
        var nombreApp = project.GetValueOrDefault("NombreAplicacion")?.ToString() ?? codProyecto;
        var rama = suite.GetValueOrDefault("RamaCodigoBase")?.ToString() ?? "main";

        // --- Sheet 1: Test Cases ---
        var s1 = new StringBuilder();
        s1.AppendLine("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>");
        s1.AppendLine("<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">");
        s1.AppendLine("<sheetViews><sheetView tabSelected=\"1\" workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>");
        s1.AppendLine("<cols>");
        int[] widths = [32, 38, 14, 14, 24, 12, 18, 14, 52, 46, 44, 48];
        for (int i = 0; i < widths.Length; i++)
            s1.AppendLine($"<col min=\"{i + 1}\" max=\"{i + 1}\" width=\"{widths[i]}\" customWidth=\"1\"/>");
        s1.AppendLine("</cols><sheetData>");

        string[] headers = [
            "Escenario de Pruebas", "Nombre del Caso de Pruebas", "Tipo de Caso", "Tipo de prueba",
            "Aplicativo o Módulo", "Criticidad", "Tipo de Usuario", "Estado del Caso",
            "Pasos para Ejecutar la Prueba", "Validaciones", "Resultado Esperado", "Observaciones"
        ];
        s1.Append("<row r=\"1\" ht=\"28\" customHeight=\"1\">");
        for (int c = 0; c < headers.Length; c++) s1.Append(InlineCell(1, c + 1, headers[c], 1));
        s1.AppendLine("</row>");

        int r1 = 2;
        foreach (var tc in cases)
        {
            bool esNuevo = tc.GetValueOrDefault("EsNuevo") is true || tc.GetValueOrDefault("EsNuevo")?.ToString() == "1";
            s1.Append($"<row r=\"{r1}\">");
            s1.Append(InlineCell(r1, 1, tc.GetValueOrDefault("Escenario")?.ToString() ?? "", esNuevo ? 5 : 0));
            s1.Append(InlineCell(r1, 2, tc.GetValueOrDefault("NombreCaso")?.ToString() ?? ""));
            s1.Append(InlineCell(r1, 3, tc.GetValueOrDefault("TipoCaso")?.ToString() ?? ""));
            s1.Append(InlineCell(r1, 4, tc.GetValueOrDefault("TipoPrueba")?.ToString() ?? ""));
            s1.Append(InlineCell(r1, 5, tc.GetValueOrDefault("Modulo")?.ToString() ?? ""));
            s1.Append(InlineCell(r1, 6, tc.GetValueOrDefault("Criticidad")?.ToString() ?? ""));
            s1.Append(InlineCell(r1, 7, tc.GetValueOrDefault("TipoUsuario")?.ToString() ?? ""));
            s1.Append(InlineCell(r1, 8, tc.GetValueOrDefault("EstadoCaso")?.ToString() ?? "Pendiente"));
            s1.Append(InlineCell(r1, 9, tc.GetValueOrDefault("Pasos")?.ToString() ?? ""));
            s1.Append(InlineCell(r1, 10, tc.GetValueOrDefault("Validaciones")?.ToString() ?? ""));
            s1.Append(InlineCell(r1, 11, tc.GetValueOrDefault("ResultadoEsperado")?.ToString() ?? ""));
            s1.Append(InlineCell(r1, 12, tc.GetValueOrDefault("Observaciones")?.ToString() ?? ""));
            s1.AppendLine("</row>");
            r1++;
        }
        s1.AppendLine($"</sheetData><autoFilter ref=\"A1:L{Math.Max(1, r1 - 1)}\"/></worksheet>");

        // --- Sheet 2: Resumen y Estimación QA ---
        var s2 = new StringBuilder();
        var merges = new List<string>();
        int r2 = 1;
        s2.AppendLine("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>");
        s2.AppendLine("<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">");
        s2.AppendLine("<sheetViews><sheetView workbookViewId=\"0\"/></sheetViews>");
        s2.AppendLine("<cols><col min=\"1\" max=\"1\" width=\"38\" customWidth=\"1\"/><col min=\"2\" max=\"2\" width=\"32\" customWidth=\"1\"/><col min=\"3\" max=\"3\" width=\"28\" customWidth=\"1\"/><col min=\"4\" max=\"4\" width=\"90\" customWidth=\"1\"/></cols>");
        s2.AppendLine("<sheetData>");

        void AddBanner(string title)
        {
            s2.Append($"<row r=\"{r2}\" ht=\"24\" customHeight=\"1\">");
            s2.Append(InlineCell(r2, 1, title, 2));
            s2.Append(InlineCell(r2, 2, "", 2));
            s2.Append(InlineCell(r2, 3, "", 2));
            s2.Append(InlineCell(r2, 4, "", 2));
            s2.AppendLine("</row>");
            merges.Add($"A{r2}:D{r2}");
            r2++;
        }
        void AddRow4(string c1, string c2, string c3, string c4, int st = 0, int st1 = -1)
        {
            int sCol1 = st1 >= 0 ? st1 : st;
            s2.Append($"<row r=\"{r2}\">");
            s2.Append(InlineCell(r2, 1, c1, sCol1));
            s2.Append(InlineCell(r2, 2, c2, st));
            s2.Append(InlineCell(r2, 3, c3, st));
            s2.Append(InlineCell(r2, 4, c4, st));
            s2.AppendLine("</row>");
            r2++;
        }

        int totalCasos = Convert.ToInt32(suite.GetValueOrDefault("TotalCasos") ?? cases.Count);
        int baseSan = Convert.ToInt32(suite.GetValueOrDefault("CasosBaseSaneados") ?? 0);
        int nuevos = Convert.ToInt32(suite.GetValueOrDefault("CasosNuevos") ?? 0);
        int autoFunc = Convert.ToInt32(suite.GetValueOrDefault("CasosAutomatizables") ?? 0);
        int carga = Convert.ToInt32(suite.GetValueOrDefault("EscenariosCarga") ?? 0);
        decimal hDis = Convert.ToDecimal(suite.GetValueOrDefault("HorasDiseno") ?? 0m);
        decimal hEje = Convert.ToDecimal(suite.GetValueOrDefault("HorasEjecucion") ?? 0m);
        decimal hAut = Convert.ToDecimal(suite.GetValueOrDefault("HorasAutoFuncional") ?? 0m);
        decimal hCar = Convert.ToDecimal(suite.GetValueOrDefault("HorasAutoCarga") ?? 0m);
        decimal hTot = Convert.ToDecimal(suite.GetValueOrDefault("HorasTotalCombinado") ?? 0m);

        AddBanner($"I. RESUMEN DE AUDITORÍA, SANEAMIENTO Y COBERTURA — {codProyecto} ({nombreApp})");
        AddRow4("Indicador / Categoría", "Cantidad", "Acción Ejecutada", "Detalle Técnico", 3);
        AddRow4("Casos Base Conservados y Saneados", $"{baseSan} Casos", "Saneados", $"Exportado en vivo desde SIPE_AGENT_BRAIN (rama base: {rama}).");
        AddRow4("Casos Nuevos Incorporados", $"+{nuevos} Casos", "Agregados (#C6EFCE)", "Resaltados con fondo verde claro en Columna A de la hoja 'Test Cases'.");
        AddRow4($"TOTAL SUITE FINAL {codProyecto}", $"{totalCasos} Casos", "Matriz Consolidada", $"Generado automáticamente el {DateTime.Now:yyyy-MM-dd HH:mm} desde SQL Server.", 4);
        r2++;

        AddBanner("II. TABLA DE ESTIMACIÓN DE ESFUERZO QA (ESTÁNDAR FIJO DEL PROMPT)");
        AddRow4("Métrica de Esfuerzo", "Valor Calculado", "Fórmula Aplicada", "Observaciones / Alcance", 3);
        AddRow4("Cantidad Total de Casos", $"{totalCasos} Casos de Prueba", $"{baseSan} base + {nuevos} nuevos", "Cobertura consolidada en SIPE_AGENT_BRAIN.");
        AddRow4("Casos Automatizables Funcionales", $"{autoFunc} Casos de Prueba", "Marcados [Automatizable: Sí]", "Playwright / SoapUI / Postman / SQL.");
        AddRow4("Escenarios de Carga (JMeter / K6)", $"{carga} Escenario(s)", "Pruebas de rendimiento", "Escenarios de carga y concurrencia.");
        AddRow4("Tiempo Estimado de Diseño (Manual)", $"{hDis:0.##} Horas", $"{totalCasos} x 0.50 h", "Análisis y estructuración de casos.");
        AddRow4("Tiempo Estimado de Ejecución (Manual)", $"{hEje:0.##} Horas", $"{totalCasos} x 0.25 h", "Ejecución manual y captura de evidencias.");
        AddRow4("Tiempo de Automatización Funcional", $"{hAut:0.##} Horas", $"{autoFunc} x 1.50 h", "Desarrollo de scripts automatizados.");
        AddRow4("Tiempo de Automatización de Carga", $"{hCar:0.##} Horas", $"{carga} x 3.00 h", "Scripts de carga y monitoreo KPIs.");
        AddRow4("ESFUERZO TOTAL COMBINADO", $"{hTot:0.##} Horas", $"{hDis:0.##} + {hEje:0.##} + {hAut:0.##} + {hCar:0.##}", "Sumatoria total de esfuerzo QA.", 4);
        r2++;

        AddBanner("III. OBSERVACIONES, DISCREPANCIAS Y DEFECTOS LATENTES DETECTADOS (BRAIN.HALLAZGOTECNICO)");
        AddRow4("ID Hallazgo", "Componente / Archivo y Línea", "Severidad / Estado", "Descripción Técnica del Defecto o Discrepancia", 3);
        if (findings.Count == 0)
        {
            AddRow4("N/A", "Sin hallazgos registrados", "Info", "No existen hallazgos técnicos registrados aún para este proyecto en brain.HallazgoTecnico.");
        }
        else
        {
            foreach (var f in findings)
            {
                AddRow4(
                    f.GetValueOrDefault("CodigoHallazgo")?.ToString() ?? "",
                    f.GetValueOrDefault("ComponenteArchivoLinea")?.ToString() ?? "",
                    $"{f.GetValueOrDefault("Severidad")} ({f.GetValueOrDefault("Estado")})",
                    f.GetValueOrDefault("DescripcionTecnica")?.ToString() ?? "",
                    0, 6);
            }
        }
        r2++;

        AddBanner("IV. CHECKLISTS OPERATIVOS DE CONTROL DE PRUEBAS (PRE, DURANTE Y POST-EJECUCIÓN)");
        AddRow4("Fase Temporal", "Ítem de Control", "Estado", "Criterio de Verificación Técnica", 3);
        foreach (var ch in checklists)
        {
            var fase = ch.GetValueOrDefault("FaseTemporal")?.ToString() switch
            {
                "PRE_EJECUCION" => "1. Pre-ejecución",
                "DURANTE_EJECUCION" => "2. Durante la Ejecución",
                "POST_EJECUCION" => "3. Post-ejecución",
                var x => x ?? ""
            };
            AddRow4(fase, ch.GetValueOrDefault("ItemControl")?.ToString() ?? "", ch.GetValueOrDefault("Estado")?.ToString() ?? "Pendiente", ch.GetValueOrDefault("CriterioVerificacion")?.ToString() ?? "");
        }

        s2.AppendLine("</sheetData>");
        if (merges.Count > 0)
        {
            s2.AppendLine($"<mergeCells count=\"{merges.Count}\">");
            foreach (var m in merges) s2.AppendLine($"<mergeCell ref=\"{m}\"/>");
            s2.AppendLine("</mergeCells>");
        }
        s2.AppendLine("</worksheet>");

        using var ms = new MemoryStream();
        using (var zip = new ZipArchive(ms, ZipArchiveMode.Create, leaveOpen: true))
        {
            WriteEntry(zip, "[Content_Types].xml", ContentTypesXml);
            WriteEntry(zip, "_rels/.rels", RelsRootXml);
            WriteEntry(zip, "xl/workbook.xml", WorkbookXml);
            WriteEntry(zip, "xl/_rels/workbook.xml.rels", WorkbookRelsXml);
            WriteEntry(zip, "xl/styles.xml", StylesXml);
            WriteEntry(zip, "xl/worksheets/sheet1.xml", s1.ToString());
            WriteEntry(zip, "xl/worksheets/sheet2.xml", s2.ToString());
        }
        return ms.ToArray();
    }

    private static void WriteEntry(ZipArchive zip, string name, string content)
    {
        var entry = zip.CreateEntry(name, CompressionLevel.Optimal);
        using var sw = new StreamWriter(entry.Open(), new UTF8Encoding(false));
        sw.Write(content);
    }

    private const string StylesXml = """
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="3">
    <font><sz val="10"/><color theme="1"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FF000000"/><name val="Calibri"/></font>
  </fonts>
  <fills count="5">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF366092"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFD9E1F2"/><bgColor indexed="64"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFC6EFCE"/><bgColor indexed="64"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border><left style="thin"><color rgb="FFBFBFBF"/></left><right style="thin"><color rgb="FFBFBFBF"/></right><top style="thin"><color rgb="FFBFBFBF"/></top><bottom style="thin"><color rgb="FFBFBFBF"/></bottom><diagonal/></border>
  </borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="7">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="2" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="2" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="top" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="4" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="2" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>
  </cellXfs>
  <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>
""";

    private const string ContentTypesXml = """
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>
""";

    private const string RelsRootXml = """
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>
""";

    private const string WorkbookXml = """
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="Test Cases" sheetId="1" r:id="rId1"/>
    <sheet name="Resumen y Estimación QA" sheetId="2" r:id="rId2"/>
  </sheets>
</workbook>
""";

    private const string WorkbookRelsXml = """
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>
  <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>
""";
}
