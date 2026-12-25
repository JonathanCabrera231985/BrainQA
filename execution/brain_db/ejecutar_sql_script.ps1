param(
    [Parameter(Mandatory=$true)][string]$ServerInstance,
    [Parameter(Mandatory=$true)][string[]]$ScriptPaths,
    [string]$InitialDatabase = "master"
)

$ErrorActionPreference = "Stop"

$connStr = "Server=$ServerInstance;Database=$InitialDatabase;Integrated Security=True;Encrypt=True;TrustServerCertificate=True;Connection Timeout=15;"
$conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
$conn.Open()
try {
    Write-Output "Conectado exitosamente a $ServerInstance como $([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) (SQL $($conn.ServerVersion))"
    foreach ($path in $ScriptPaths) {
        if (-not (Test-Path -LiteralPath $path)) { throw "No existe el archivo: $path" }
        Write-Output "`n--- Ejecutando: $(Split-Path $path -Leaf) ---"
        $sql = Get-Content -LiteralPath $path -Raw -Encoding UTF8
        $batches = [regex]::Split($sql, '(?im)^\s*GO\s*(?:--.*)?$')
        $bNum = 0
        foreach ($batch in $batches) {
            $trimmed = $batch.Trim()
            if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }
            $bNum++
            $cmd = $conn.CreateCommand()
            $cmd.CommandText = $trimmed
            $cmd.CommandTimeout = 120
            try {
                [void]$cmd.ExecuteNonQuery()
            } catch {
                Write-Error "Error en $(Split-Path $path -Leaf) lote #$bNum : $($_.Exception.Message)"
                throw
            } finally {
                $cmd.Dispose()
            }
        }
        Write-Output "  OK ($bNum lotes ejecutados)"
    }

    # Verificación de despliegue
    $verify = $conn.CreateCommand()
    $verify.CommandText = @"
USE [SIPE_AGENT_BRAIN];
SELECT
    (SELECT COUNT(*) FROM sys.tables) AS TotalTablas,
    (SELECT COUNT(*) FROM sys.procedures) AS TotalSPs,
    (SELECT COUNT(*) FROM core.Proyecto) AS Proyectos,
    (SELECT COUNT(*) FROM core.Repositorio) AS Repositorios,
    (SELECT COUNT(*) FROM prompt.PromptVersion WHERE EsVigente = 1) AS PromptsVigentes,
    (SELECT COUNT(*) FROM brain.Directiva WHERE EsVigente = 1) AS Directivas,
    (SELECT COUNT(*) FROM brain.Aprendizaje WHERE Estado = 'ACTIVO') AS Aprendizajes,
    (SELECT COUNT(*) FROM qa.SuitePrueba WHERE EsVigente = 1) AS SuitesQA,
    (SELECT COUNT(*) FROM qa.CasoPrueba) AS CasosQA,
    (SELECT COUNT(*) FROM qa.ChecklistOperativo) AS ChecklistsQA;
"@
    $rdr = $verify.ExecuteReader()
    if ($rdr.Read()) {
        Write-Output "`n=== Verificación en [SIPE_AGENT_BRAIN] ==="
        for ($i = 0; $i -lt $rdr.FieldCount; $i++) {
            Write-Output ("  {0,-18}: {1}" -f $rdr.GetName($i), $rdr.GetValue($i))
        }
    }
    $rdr.Close()
    $verify.Dispose()
} finally {
    $conn.Close()
    $conn.Dispose()
}
