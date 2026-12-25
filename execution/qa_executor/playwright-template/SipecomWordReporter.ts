import { Page } from '@playwright/test';
import {
  Document,
  Packer,
  Paragraph,
  TextRun,
  ImageRun,
  Table,
  TableRow,
  TableCell,
  WidthType,
  ShadingType,
  VerticalAlign,
  AlignmentType,
  Header,
  Footer,
  PageNumber,
} from 'docx';
import * as fs from 'fs';
import * as path from 'path';
import { projectQaConfig } from './envConfig';

export type TableCellOptions = {
  text: string;
  backgroundColor?: string;
  textColor?: string;
  bold?: boolean;
  columnSpan?: number;
  rowSpan?: number;
  alignment?: (typeof AlignmentType)[keyof typeof AlignmentType];
};

/**
 * Generador Word corporativo SIPECOM S.A. (QA - IPA) para suites Playwright.
 * Evolución de helper/GeneraDocumento.ts de agente_QA_TesterDuragas incorporando
 * el formato oficial SIPECOM: logo corporativo, portada IPA, historial de elaboración
 * y revisión, resumen KPI y pie de página numerado.
 */
export class SipecomWordReporter {
  private children: (Paragraph | Table)[] = [];
  private header?: Header;
  private footer?: Footer;
  private stepCounter = 1;

  constructor(logoPath?: string) {
    const resolvedLogo = logoPath ?? projectQaConfig.paths.sipecomLogoPath();
    this.initHeaderAndFooter(resolvedLogo);
  }

  public getFormattedDate(): string {
    const f = new Date();
    return `${String(f.getDate()).padStart(2, '0')}/${String(f.getMonth() + 1).padStart(2, '0')}/${f.getFullYear()}`;
  }

  private initHeaderAndFooter(logoPath: string) {
    if (logoPath && fs.existsSync(logoPath)) {
      const logoBuffer = fs.readFileSync(logoPath);
      this.header = new Header({
        children: [
          new Paragraph({
            alignment: AlignmentType.CENTER,
            children: [
              new ImageRun({
                data: logoBuffer,
                type: 'png',
                transformation: { width: 199, height: 70 },
              }),
            ],
          }),
        ],
      });
    } else {
      this.header = new Header({
        children: [
          new Paragraph({
            alignment: AlignmentType.CENTER,
            children: [new TextRun({ text: 'SIPECOM S.A. — Control de Calidad (QA)', bold: true, color: '0070C0', size: 22 })],
          }),
        ],
      });
    }

    this.footer = new Footer({
      children: [
        new Paragraph({
          alignment: AlignmentType.CENTER,
          children: [
            new TextRun({ text: `SIPECOM S.A. — Informe de Pruebas de Aceptación (${projectQaConfig.project.code()})  |  Página `, color: '6B7280', size: 16 }),
            new TextRun({ children: [PageNumber.CURRENT], color: '6B7280', size: 16 }),
            new TextRun({ text: ' de ', color: '6B7280', size: 16 }),
            new TextRun({ children: [PageNumber.TOTAL_PAGES], color: '6B7280', size: 16 }),
          ],
        }),
      ],
    });
  }

  /** Agrega la portada oficial SIPECOM (QA - IPA) con Historial de Elaboración y Revisión. */
  public addSipecomCoverPage(opts?: {
    scope?: string;
    client?: string;
    version?: string;
    analystName?: string;
    analystRole?: string;
    reviewerName?: string;
    reviewerRole?: string;
  }) {
    const fecha = this.getFormattedDate();
    const scope = opts?.scope ?? projectQaConfig.project.testScope();
    const client = opts?.client ?? projectQaConfig.project.clientName();
    const version = opts?.version ?? projectQaConfig.project.reportVersion();

    this.addLineBreak(2);
    this.addTitle('Informe de Pruebas de Aceptación', true, 44, '0070C0', AlignmentType.CENTER);
    this.addTitle(`QA - IPA – ${scope} - ${client}`, true, 30, '1F4E78', AlignmentType.CENTER);
    this.addTitle(`Proyecto: ${projectQaConfig.project.code()} | Ambiente: ${projectQaConfig.project.environment()}`, false, 22, '4B5563', AlignmentType.CENTER);
    this.addLineBreak(1);
    this.addTitle(fecha, true, 24, '1F2937', AlignmentType.CENTER);
    this.addTitle(`VERSIÓN ${version}`, true, 24, '0070C0', AlignmentType.CENTER);
    this.addLineBreak(2);

    this.addTitle('Historial de Elaboración', true, 24, '0070C0');
    this.addSubtitle('Autores');
    this.createCustomTable([
      [
        { text: 'Nombre', backgroundColor: '0070C0', textColor: 'FFFFFF', bold: true },
        { text: 'Cargo', backgroundColor: '0070C0', textColor: 'FFFFFF', bold: true },
        { text: 'Fecha', backgroundColor: '0070C0', textColor: 'FFFFFF', bold: true },
      ],
      [
        { text: opts?.analystName ?? projectQaConfig.project.analystName(), alignment: AlignmentType.LEFT },
        { text: opts?.analystRole ?? projectQaConfig.project.analystRole(), alignment: AlignmentType.LEFT },
        { text: fecha },
      ],
    ]);

    this.addLineBreak(1);
    this.addTitle('Historial de Revisión', true, 24, '0070C0');
    this.createCustomTable([
      [
        { text: 'Nombre', backgroundColor: '0070C0', textColor: 'FFFFFF', bold: true },
        { text: 'Cargo', backgroundColor: '0070C0', textColor: 'FFFFFF', bold: true },
        { text: 'Fecha', backgroundColor: '0070C0', textColor: 'FFFFFF', bold: true },
      ],
      [
        { text: opts?.reviewerName ?? projectQaConfig.project.reviewerName(), alignment: AlignmentType.LEFT },
        { text: opts?.reviewerRole ?? projectQaConfig.project.reviewerRole(), alignment: AlignmentType.LEFT },
        { text: fecha },
      ],
    ]);
    this.addPageBreak();
  }

  /** Agrega tabla ejecutiva de KPIs de ejecución. */
  public addExecutiveSummary(stats: { total: number; passed: number; failed: number; blocked: number; pending: number; verdict: string }) {
    const pct = stats.total > 0 ? ((stats.passed * 100) / stats.total).toFixed(1) : '0.0';
    this.addTitle('1. Resumen Ejecutivo de Ejecución QA', true, 28, '0070C0');
    this.createCustomTable([
      [
        { text: 'Métrica', backgroundColor: '1F4E78', textColor: 'FFFFFF', bold: true },
        { text: 'Valor', backgroundColor: '1F4E78', textColor: 'FFFFFF', bold: true },
        { text: 'Detalle', backgroundColor: '1F4E78', textColor: 'FFFFFF', bold: true },
      ],
      [{ text: 'Total Casos', bold: true, alignment: AlignmentType.LEFT }, { text: String(stats.total), bold: true }, { text: `Ambiente ${projectQaConfig.project.environment()}`, alignment: AlignmentType.LEFT }],
      [{ text: 'Exitosos (Aprobados)', bold: true, textColor: '15803D', alignment: AlignmentType.LEFT }, { text: String(stats.passed), bold: true, textColor: '15803D', backgroundColor: 'DCFCE7' }, { text: `Tasa de aprobación: ${pct}%`, alignment: AlignmentType.LEFT }],
      [{ text: 'Fallidos (Defectos)', bold: true, textColor: 'B91C1C', alignment: AlignmentType.LEFT }, { text: String(stats.failed), bold: true, textColor: 'B91C1C', backgroundColor: stats.failed > 0 ? 'FEE2E2' : undefined }, { text: 'Errores funcionales o de aserción', alignment: AlignmentType.LEFT }],
      [{ text: 'Bloqueados / Omitidos', bold: true, textColor: 'B45309', alignment: AlignmentType.LEFT }, { text: String(stats.blocked), bold: true, textColor: 'B45309' }, { text: 'Dependencias de VPN, sesión o entorno', alignment: AlignmentType.LEFT }],
      [{ text: 'Pendientes', bold: true, alignment: AlignmentType.LEFT }, { text: String(stats.pending) }, { text: 'Casos pendientes de automatizar', alignment: AlignmentType.LEFT }],
      [{ text: 'Dictamen', bold: true, backgroundColor: 'F3F4F6', alignment: AlignmentType.LEFT }, { text: stats.verdict, bold: true, backgroundColor: 'F3F4F6' }, { text: 'Certificación QA SIPECOM', alignment: AlignmentType.LEFT }],
    ]);
    this.addLineBreak(1);
  }

  public createCustomTable(data: TableCellOptions[][]) {
    const table = new Table({
      width: { size: 100, type: WidthType.PERCENTAGE },
      rows: data.map(
        (rowData) =>
          new TableRow({
            children: rowData.map(
              (cellData) =>
                new TableCell({
                  children: [
                    new Paragraph({
                      children: [new TextRun({ text: cellData.text, bold: cellData.bold ?? false, color: cellData.textColor ?? '1F2937' })],
                      alignment: cellData.alignment ?? AlignmentType.CENTER,
                    }),
                  ],
                  shading: cellData.backgroundColor ? { fill: cellData.backgroundColor, type: ShadingType.CLEAR } : undefined,
                  columnSpan: cellData.columnSpan ?? 1,
                  rowSpan: cellData.rowSpan ?? 1,
                  verticalAlign: VerticalAlign.CENTER,
                })
            ),
          })
      ),
    });
    this.children.push(table);
  }

  public addTitle(text: string, bold = true, size = 28, color = '0070C0', alignment: (typeof AlignmentType)[keyof typeof AlignmentType] = AlignmentType.LEFT) {
    this.children.push(new Paragraph({ children: [new TextRun({ text, bold, size, color })], spacing: { after: 160 }, alignment }));
  }

  public addSubtitle(text: string) {
    this.children.push(new Paragraph({ children: [new TextRun({ text, bold: true, size: 22, color: '1F4E78' })], spacing: { after: 100 } }));
  }

  public addFeatureTable(data: { code?: string; functionality: string; scenario: string; type: string; preconditions: string; requiredData: string }) {
    this.createCustomTable([
      [
        { text: 'Funcionalidad', backgroundColor: 'D9E1F2', bold: true },
        { text: 'Escenario', backgroundColor: 'D9E1F2', bold: true },
        { text: 'Tipo', backgroundColor: 'D9E1F2', bold: true },
      ],
      [
        { text: data.functionality, alignment: AlignmentType.LEFT },
        { text: data.code ? `[${data.code}] ${data.scenario}` : data.scenario, alignment: AlignmentType.LEFT },
        { text: data.type },
      ],
      [
        { text: 'Precondiciones', backgroundColor: '4F81BD', textColor: 'FFFFFF', bold: true },
        { text: 'Datos Requeridos', backgroundColor: '4F81BD', textColor: 'FFFFFF', bold: true, columnSpan: 2 },
      ],
      [
        { text: data.preconditions, alignment: AlignmentType.LEFT },
        { text: data.requiredData, alignment: AlignmentType.LEFT, columnSpan: 2 },
      ],
      [{ text: 'Pasos y Evidencias', backgroundColor: '1F4E78', textColor: 'FFFFFF', bold: true, columnSpan: 3 }],
    ]);
    this.stepCounter = 1;
  }

  public async addStep(
    page: Page,
    description: string,
    takeScreenshot = true,
    opts?: { expected?: string; observed?: string; status?: 'OK' | 'FALLIDO' | 'INFO'; caption?: string; fullPage?: boolean }
  ) {
    const stepNum = this.stepCounter++;
    const statusTag = opts?.status ? `  [${opts.status}]` : '';
    const statusColor = opts?.status === 'OK' ? '15803D' : opts?.status === 'FALLIDO' ? 'B91C1C' : '1F4E78';
    const stepTitle = /^Paso\s+\d+/i.test(description) ? `${description}${statusTag}` : `Paso ${stepNum}: ${description}${statusTag}`;

    this.children.push(
      new Paragraph({
        shading: { type: ShadingType.CLEAR, fill: 'F8FAFC' },
        spacing: { before: 140, after: 40 },
        children: [new TextRun({ text: stepTitle, bold: true, color: statusColor, size: 20 })],
      })
    );

    if (opts?.expected || opts?.observed) {
      const parts: string[] = [];
      if (opts.expected) parts.push(`Esperado: ${opts.expected}`);
      if (opts.observed) parts.push(`Observado: ${opts.observed}`);
      this.children.push(
        new Paragraph({
          spacing: { before: 10, after: 40 },
          children: [new TextRun({ text: parts.join('  |  '), color: '374151', size: 18 })],
        })
      );
    }

    if (takeScreenshot) {
      try {
        const screenshotBuffer = await page.screenshot({ fullPage: opts?.fullPage ?? false });
        this.children.push(
          new Paragraph({
            alignment: AlignmentType.CENTER,
            spacing: { before: 40, after: 40 },
            children: [new ImageRun({ data: screenshotBuffer, type: 'png', transformation: { width: 580, height: 326 } })],
          })
        );
        const cap = opts?.caption ?? description;
        this.children.push(
          new Paragraph({
            alignment: AlignmentType.CENTER,
            spacing: { before: 0, after: 80 },
            children: [new TextRun({ text: `Figura ${stepNum}: ${cap}`, color: '6B7280', italics: true, size: 16 })],
          })
        );
      } catch (err) {
        console.warn(`No se pudo capturar pantalla en paso ${stepNum}:`, err);
      }
    }
  }

  public addXml(label: string, xml: string, highlightTags: string[] = []) {
    this.children.push(new Paragraph({ children: [new TextRun({ text: label, bold: true, size: 20 })], spacing: { before: 100, after: 50 } }));
    const re = highlightTags.length ? new RegExp(`<(${highlightTags.join('|')})>[^<]*</\\1>`, 'g') : null;
    const runs: TextRun[] = [];
    (xml ?? '').split(/\r?\n/).forEach((line, i) => {
      if (!re) {
        runs.push(new TextRun({ text: line, font: 'Courier New', size: 15, break: i > 0 ? 1 : 0 }));
        return;
      }
      let last = 0;
      let firstSeg = true;
      re.lastIndex = 0;
      let m: RegExpExecArray | null;
      while ((m = re.exec(line)) !== null) {
        if (m.index > last) {
          runs.push(new TextRun({ text: line.slice(last, m.index), font: 'Courier New', size: 15, break: i > 0 && firstSeg ? 1 : 0 }));
          firstSeg = false;
        }
        runs.push(new TextRun({ text: m[0], font: 'Courier New', size: 15, color: 'B91C1C', bold: true, break: i > 0 && firstSeg ? 1 : 0 }));
        firstSeg = false;
        last = m.index + m[0].length;
      }
      if (last < line.length || firstSeg) {
        runs.push(new TextRun({ text: line.slice(last), font: 'Courier New', size: 15, break: i > 0 && firstSeg ? 1 : 0 }));
      }
    });
    this.children.push(new Paragraph({ children: runs, shading: { type: ShadingType.CLEAR, fill: 'F2F2F2' }, spacing: { after: 100 } }));
  }

  public addPageBreak() {
    this.children.push(new Paragraph({ pageBreakBefore: true }));
  }

  public addLineBreak(count = 1) {
    for (let i = 0; i < count; i++) this.children.push(new Paragraph({}));
  }

  public getChildren(): (Paragraph | Table)[] {
    return this.children;
  }

  public appendChildren(items: (Paragraph | Table)[]) {
    this.children.push(...items);
  }

  public async save(fileName: string): Promise<string> {
    const doc = new Document({
      sections: [{
        headers: { default: this.header },
        footers: { default: this.footer },
        children: this.children,
      }],
    });
    const buffer = await Packer.toBuffer(doc);
    const informesDir = projectQaConfig.paths.informesDir();
    if (!fs.existsSync(informesDir)) fs.mkdirSync(informesDir, { recursive: true });
    const fullPath = path.join(informesDir, fileName);
    fs.writeFileSync(fullPath, buffer);
    return fullPath;
  }
}
