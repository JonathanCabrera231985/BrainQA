/* ============================================================================
   SIPE_AGENT_BRAIN — Migración 05: Bloque de Dominio FACTURACION_ELECTRONICA (SRI)
   Propósito : Registra el bloque de dominio oficial FACTURACION_ELECTRONICA en
               prompt.PromptBloqueDominio para QA_SENIOR_TEST_GEN y QA_TEST_EXECUTOR,
               garantizando que al analizar código fuente o ejecutar pruebas de FE se
               actualicen y validen los casos por cada tipo de comprobante electrónico
               y todas las alternativas vigentes de la Ficha Técnica del SRI (Offline).
   ============================================================================ */

USE [SIPE_AGENT_BRAIN];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @ContenidoSRI NVARCHAR(MAX) = N'## Matriz Obligatoria de Facturación Electrónica — Ficha Técnica SRI (Esquema Offline)

Al analizar el código fuente de un proyecto de **Facturación Electrónica**, el agente DEBE identificar todos los tipos de comprobantes electrónicos implementados en el repositorio y **actualizar/crear obligatoriamente los casos de prueba en `SIPE_AGENT_BRAIN` (`upsert_qa_cases` / `save_qa_suite`) por cada tipo de comprobante**, cubriendo todas las alternativas aplicables de la **Ficha Técnica del SRI**:

### 1. Cobertura Obligatoria por Tipo de Comprobante Electrónico
- **`01` — Factura (`v1.0.0` / `v1.1.0` / `v2.0.0` / `v2.1.0`):**
  - Tipos de identificación del comprador: RUC (`04`), Cédula (`05`), Pasaporte (`06`), Consumidor Final (`07` validando tope normativo SRI), Identificación del Exterior (`08`).
  - Impuestos y tarifas: IVA `0%` (`0`), `5%` (`5`), `12%` (`2`), `15%` (`4`), No Objeto (`6`), Exento (`7`), Diferenciado; ICE; IRBPNR; subsidios; propina; descuentos a nivel de detalle y total.
  - Alternativas especiales SRI: **Reembolsos** (`codDocReembolso`, bloque `reembolsos`), **Exportación / Comercio Exterior** (`comercioExterior`, `incoTermFactura`, `paisOrigen`, `paisDestino`, `fleteInternacional`, `seguroInternacional`, `gastosAduaneros`), retenciones presuntivas/IVA, máquinas fiscales, múltiples **formas de pago** (`pagos` con `formaPago`, `total`, `plazo`, `unidadTiempo`), leyendas **RIMPE** (`Negocio Popular` / `Emprendedor`), **Agente de Retención** (`agenteRetencion`), Contribuyente Especial y `<infoAdicional>`.
- **`03` — Liquidación de Compra de Bienes y Prestación de Servicios:**
  - Identificación del proveedor (`05` Cédula, `06` Pasaporte, `08` Exterior — validar restricción SRI frente a RUC activo), `infoLiquidacionCompra`, impuestos (IVA/ICE), reembolsos, formas de pago y direcciones obligatorias.
- **`04` — Nota de Crédito:**
  - Documento sustento (`codDocModificado`, `numDocModificado`, `fechaEmisionDocSustento`), `motivo`, modificación **parcial y total** (`valorModificacion <= importeTotal` del sustento), recálculo proporcional de impuestos/descuentos y validación de estado del documento modificado.
- **`05` — Nota de Débito:**
  - Documento sustento (`codDocModificado`, `numDocModificado`, `fechaEmisionDocSustento`), lista de `motivos` (`razon`, `valor`), `impuestos`, `pagos` y cuadre de `valorTotal`.
- **`06` — Guía de Remisión:**
  - `dirPartida`, datos del transportista (`tipoIdentificacionTransportista`, `rucTransportista`, `placa`), coherencia temporal (`fechaIniTransporte <= fechaFinTransporte`), múltiples `destinatarios` (`identificacionDestinatario`, `motivoTraslado`, `docAduaneroUnico`, `codEstabDestino`, `ruta`, `codDocSustento`, `numDocSustento`, `numAutDocSustento`, `fechaEmisionDocSustento`, `detalles`).
- **`07` — Comprobante de Retención (`v1.0.0` y `v2.0.0` ATS obligatorio vigente SRI):**
  - `periodoFiscal` (`MM/yyyy`), múltiples `docsSustento` (`codSustento`, `codDocSustento`, `numDocSustento`, `fechaEmisionDocSustento`, `pagoLocExt`, `paisEfecPago`, `aplicConvDobTrib`, `pagExtSujRetNorLeg`, `totalSinImpuestos`, `importeTotal`, `impuestosDocSustento`), `retenciones` (Renta `1`, IVA `2`, ISD `6` con `codigoRetencion`, `baseImponible`, `porcentajeRetener`, `valorRetenido`), `dividendos`, `compraCajBanano` y `pagos`.

### 2. Validaciones Transversales Obligatorias de la Ficha Técnica SRI
1. **Clave de Acceso (49 dígitos + Módulo 11):** estructura `ddMMyyyy + tipoComprobante(2) + RUC(13) + ambiente(1: 1=Pruebas, 2=Prod) + estab(3) + ptoEmi(3) + secuencial(9) + codNumerico(8) + tipoEmision(1: 1=Normal) + DV(1)`, casos borde `10->1` y `11->0`, unicidad y rechazo ante duplicidad (errores SRI `43`, `45`, `70`).
2. **Validación XSD, Decimales y Codificación XML:** UTF-8 limpio sin caracteres prohibidos (`&`, `<`, `>`, saltos inválidos), obligatoriedad/longitudes de nodos, fechas `dd/MM/yyyy`, precisión decimal (`2`/`4`/`6` según XSD) y cuadre aritmético (`totalSinImpuestos`, `totalDescuento`, `baseImponible`, `valor`, `importeTotal`).
3. **Firma Electrónica XAdES-BES:** certificado `.p12` válido, caducado, revocado, RUC del certificado vs. emisor, contraseña incorrecta e integridad post-firma.
4. **Ciclo de Estados Web Services SRI (Offline):** `RECIBIDA`, `DEVUELTA` (errores `35`, `39`, `43`, `45`, `50`, `52`, `65`, `70`), `AUTORIZADO`, `NO AUTORIZADO`, `EN PROCESO` (reintentos/polling asíncrono), timeout/indisponibilidad SRI y contingencia.
5. **RIDE (PDF) y Notificación:** conformidad visual con la Ficha Técnica SRI (código de barras clave de acceso, número y fecha de autorización, ambiente/emisión, leyendas RIMPE/Agente Retención/Contribuyente Especial, desglose de impuestos/pagos) y envío de XML+PDF sin afectar cuotas de correo en QA.
6. **Rendimiento y Estrés (JMeter + ISTQB):** escenarios Baseline, Stress, Spike y Soak midiendo TPS, P95/P99, 0% pérdida fiscal y **Tasa de Autorización FE**, documentados en el Informe de 7 Secciones.';

DECLARE @IdQaGen INT = (SELECT IdPrompt FROM prompt.PromptMaestro WHERE CodigoPrompt = 'QA_SENIOR_TEST_GEN');
DECLARE @IdQaExec INT = (SELECT IdPrompt FROM prompt.PromptMaestro WHERE CodigoPrompt = 'QA_TEST_EXECUTOR');

IF @IdQaGen IS NOT NULL
BEGIN
    MERGE prompt.PromptBloqueDominio AS tgt
    USING (SELECT @IdQaGen AS IdPrompt, 'FACTURACION_ELECTRONICA' AS DominioNegocio, N'Ficha Técnica SRI — Matriz Completa de Comprobantes Electrónicos' AS TituloBloque) AS src
    ON tgt.IdPrompt = src.IdPrompt AND tgt.DominioNegocio = src.DominioNegocio AND tgt.TituloBloque = src.TituloBloque
    WHEN MATCHED THEN
        UPDATE SET ContenidoMarkdown = @ContenidoSRI, OrdenEnsamblaje = 10, Activo = 1, FechaActualizacionUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN
        INSERT (IdPrompt, DominioNegocio, TituloBloque, ContenidoMarkdown, OrdenEnsamblaje, Activo)
        VALUES (src.IdPrompt, src.DominioNegocio, src.TituloBloque, @ContenidoSRI, 10, 1);
END

IF @IdQaExec IS NOT NULL
BEGIN
    MERGE prompt.PromptBloqueDominio AS tgt
    USING (SELECT @IdQaExec AS IdPrompt, 'FACTURACION_ELECTRONICA' AS DominioNegocio, N'Ficha Técnica SRI — Matriz Completa de Comprobantes Electrónicos' AS TituloBloque) AS src
    ON tgt.IdPrompt = src.IdPrompt AND tgt.DominioNegocio = src.DominioNegocio AND tgt.TituloBloque = src.TituloBloque
    WHEN MATCHED THEN
        UPDATE SET ContenidoMarkdown = @ContenidoSRI, OrdenEnsamblaje = 10, Activo = 1, FechaActualizacionUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN
        INSERT (IdPrompt, DominioNegocio, TituloBloque, ContenidoMarkdown, OrdenEnsamblaje, Activo)
        VALUES (src.IdPrompt, src.DominioNegocio, src.TituloBloque, @ContenidoSRI, 10, 1);
END
GO

PRINT N'OK: Migración 05 (Bloque de Dominio FACTURACION_ELECTRONICA — Ficha Técnica SRI) aplicada correctamente.';
GO
