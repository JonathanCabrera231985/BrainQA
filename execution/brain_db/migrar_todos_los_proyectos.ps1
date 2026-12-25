param(
    [string]$ServerInstance = "C50QWFRESE1MEDI"
)

$ErrorActionPreference = "Stop"
$scriptDir = $PSScriptRoot
$migrator  = Join-Path $scriptDir "migrar_proyecto_md_a_sql.ps1"
$runner    = Join-Path $scriptDir "ejecutar_sql_script.ps1"
$outDir    = Join-Path (Split-Path (Split-Path $scriptDir -Parent) -Parent) ".tmp\migraciones"
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }

$proyectos = @(
    @{ Path="C:\Users\jcabrera\Propac FE";               Cli="PROPAC";   NCli="Proriosa / Propac";           Cod="PROPAC-FE";        App="Invoicec Facturación Electrónica"; Dom="FACTURACION_ELECTRONICA" },
    @{ Path="C:\Users\jcabrera\Fresenius";               Cli="FRESENIUS";NCli="Fresenius Medical Care";      Cod="FRESENIUS";        App="FMC-CONECT Portal B2B Multi-País"; Dom="B2B_MULTIPAIS" },
    @{ Path="C:\Users\jcabrera\UNACEM";                  Cli="UNACEM";   NCli="UNACEM / Cantivol";           Cod="UNACEM";           App="Portal FE UNACEM / Cantivol";      Dom="FACTURACION_ELECTRONICA" },
    @{ Path="C:\Users\jcabrera\CER-Carnicos";            Cli="ELROSADO"; NCli="Corporación El Rosado";       Cod="CER-CARNICOS";     App="Prokarnitas / Desposte PDA SAP";   Dom="MANUFACTURA_SAP" },
    @{ Path="C:\Users\jcabrera\CER-Empleo";              Cli="ELROSADO"; NCli="Corporación El Rosado";       Cod="CER-EMPLEO";       App="Portal de Empleo El Rosado";       Dom="GENERICO" },
    @{ Path="C:\Users\jcabrera\CER-PortalProveedores";   Cli="ELROSADO"; NCli="Corporación El Rosado";       Cod="CER-PROVEEDORES";  App="Portal de Proveedores El Rosado";  Dom="B2B_MULTIPAIS" },
    @{ Path="C:\Users\jcabrera\CERMatrix";               Cli="ELROSADO"; NCli="Corporación El Rosado";       Cod="CER-MATRIX";       App="CER Matrix / Promociones / POS";   Dom="GENERICO" },
    @{ Path="C:\Users\jcabrera\Fortius";                 Cli="FORTIUS";  NCli="Fortius";                     Cod="FORTIUS";          App="Plataforma ITIL / Fortius";        Dom="GENERICO" },
    @{ Path="C:\Users\jcabrera\Grupo Romero";            Cli="GROMERO";  NCli="Grupo Romero";                Cod="GRUPO-ROMERO";     App="Plataforma Grupo Romero";          Dom="FACTURACION_ELECTRONICA" },
    @{ Path="C:\Users\jcabrera\LATINA QA";               Cli="LATINA";   NCli="Latina Seguros";              Cod="LATINA-QA";        App="Latina QA";                        Dom="GENERICO" },
    @{ Path="C:\Users\jcabrera\ProyectoSuite";           Cli="SIPECOM";  NCli="SIPECOM Interno";             Cod="PROYECTO-SUITE";   App="Suite QA / Arquitectura";          Dom="GENERICO" },
    @{ Path="C:\Users\jcabrera\BAMA";                    Cli="BAMA";     NCli="Banco Machala";               Cod="BAMA";             App="Monitor Transaccional MTRA";       Dom="MFT_BANCARIO" },
    @{ Path="C:\Users\jcabrera\Downloads\Duragas";       Cli="DURAGAS";  NCli="Duragas";                     Cod="DURAGAS-FE";       App="Facturación / Guías Remisión";     Dom="FACTURACION_ELECTRONICA" }
)

$sqlFiles = New-Object System.Collections.Generic.List[string]
Write-Output "=== FASE 1: Generando scripts SQL de migración para $($proyectos.Count) proyectos ==="
foreach ($p in $proyectos) {
    if (Test-Path -LiteralPath $p.Path) {
        $sqlOut = Join-Path $outDir "migracion_$($p.Cod).sql"
        & $migrator `
            -ProjectPath $p.Path `
            -CodigoCliente $p.Cli -NombreCliente $p.NCli `
            -CodigoProyecto $p.Cod -NombreAplicacion $p.App `
            -DominioNegocio $p.Dom `
            -OutputSqlPath $sqlOut
        $sqlFiles.Add($sqlOut)
    }
}

Write-Output "`n=== FASE 2: Ejecutando $($sqlFiles.Count) scripts en $ServerInstance (SIPE_AGENT_BRAIN) ==="
& $runner -ServerInstance $ServerInstance -InitialDatabase "SIPE_AGENT_BRAIN" -ScriptPaths $sqlFiles.ToArray()
