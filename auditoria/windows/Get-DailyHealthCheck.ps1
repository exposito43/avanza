<#
.SYNOPSIS
    Auditoría diaria de salud de servidores Windows — bloque "Día a Día" del proyecto Avanza.

.FUNCION
    Script de SOLO LECTURA (no modifica nada). Pensado para ejecutarse al inicio de turno
    contra la lista de servidores Windows del Data Center. Por cada servidor comprueba:
    conectividad, espacio en disco, estado de servicios críticos y errores recientes en el
    Visor de Eventos (log System). Cada incidencia detectada incluye una recomendación de
    acción, no solo el problema.

.PARAMETER ServerList
    Ruta a un fichero de texto con un nombre de servidor por línea.

.PARAMETER Services
    Lista de servicios a comprobar en cada servidor. Por defecto incluye servicios típicos
    de infraestructura (Spooler, W32Time, Netlogon, DNS, DHCPServer) — ajustar según el rol
    real de los servidores auditados.

.PARAMETER DiskWarningThresholdPercent
    Umbral de espacio libre (%) por debajo del cual una unidad se marca como incidencia.
    Por defecto 15.

.PARAMETER EventLogHours
    Ventana de horas hacia atrás para buscar errores en el Visor de Eventos. Por defecto 24.

.PARAMETER OutputPath
    Ruta donde guardar el informe en HTML (opcional, para lectura humana).

.PARAMETER ReportDir
    Carpeta donde se guarda automaticamente un CSV con fecha del dia (yyyy-MM-dd.csv),
    usado por analizar_tendencias.py para detectar incidencias recurrentes. Por defecto
    '..\..\reportes\windows' (relativo a la ubicacion del script).

.PARAMETER Credential
    Credencial a usar para la conexión remota (WinRM). Si se omite, se usa la sesión actual.
    Recomendado: cuenta de servicio de auditoría dedicada, no una cuenta de administrador personal.

.SALIDA
    Tabla con columnas: Servidor, Categoria, Estado (OK/INCIDENCIA), Detalle, Recomendacion.

.REQUISITOS
    - WinRM habilitado en los servidores remotos (Enable-PSRemoting).
    - Cuenta con permisos de lectura sobre CIM/WMI, servicios y Visor de Eventos.

.EJEMPLO
    .\Get-DailyHealthCheck.ps1 -ServerList .\servers.txt -OutputPath .\reporte_2026-07-08.html
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ServerList,

    [string[]]$Services = @('Spooler', 'W32Time', 'Netlogon', 'DNS', 'DHCPServer'),

    [int]$DiskWarningThresholdPercent = 15,

    [int]$EventLogHours = 24,

    [string]$OutputPath,

    [string]$ReportDir = (Join-Path $PSScriptRoot '..\..\reportes\windows'),

    [pscredential]$Credential
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path $ServerList)) {
    throw "No se encuentra el fichero de servidores: $ServerList"
}

$servers = Get-Content $ServerList | Where-Object { $_.Trim() -ne '' }
$report = [System.Collections.Generic.List[object]]::new()

function Add-Finding {
    param($Servidor, $Categoria, $Estado, $Detalle, $Recomendacion)
    $report.Add([pscustomobject]@{
        Servidor      = $Servidor
        Categoria     = $Categoria
        Estado        = $Estado
        Detalle       = $Detalle
        Recomendacion = $Recomendacion
    })
}

# Este scriptblock se ejecuta EN el servidor remoto vía WinRM (una sola sesión por
# servidor en vez de una llamada remota por cada comprobación).
$remoteCheck = {
    param($Services, $DiskWarningThresholdPercent, $EventLogHours)

    $findings = [System.Collections.Generic.List[object]]::new()
    function Add($Categoria, $Estado, $Detalle, $Recomendacion) {
        $findings.Add([pscustomobject]@{Categoria = $Categoria; Estado = $Estado; Detalle = $Detalle; Recomendacion = $Recomendacion})
    }

    Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
        $freePct = [math]::Round(($_.FreeSpace / $_.Size) * 100, 1)
        if ($freePct -lt $DiskWarningThresholdPercent) {
            Add 'Disco' 'INCIDENCIA' "Unidad $($_.DeviceID) con $freePct% libre" `
                'Revisar logs/temporales y perfiles de usuario; valorar ampliar el volumen si la tendencia es sostenida.'
        } else {
            Add 'Disco' 'OK' "Unidad $($_.DeviceID) con $freePct% libre" '-'
        }
    }

    foreach ($svc in $Services) {
        $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
        if (-not $s) {
            Add 'Servicio' 'INCIDENCIA' "Servicio '$svc' no encontrado" `
                'Confirmar si debe existir en este rol de servidor; si no, retirarlo de la lista de comprobación.'
        } elseif ($s.Status -ne 'Running') {
            Add 'Servicio' 'INCIDENCIA' "$svc en estado $($s.Status)" `
                "Revisar el Visor de Eventos antes de reiniciar '$svc' en caliente; confirmar si el corte es esperado."
        } else {
            Add 'Servicio' 'OK' "$svc en ejecución" '-'
        }
    }

    $since = (Get-Date).AddHours(-$EventLogHours)
    $errors = Get-WinEvent -FilterHashtable @{LogName = 'System'; Level = 2; StartTime = $since} -ErrorAction SilentlyContinue
    if ($errors) {
        Add 'Eventos' 'INCIDENCIA' "$($errors.Count) errores en las últimas $EventLogHours h (log System)" `
            'Revisar el Visor de Eventos para identificar patrones (mismo ID/origen repetido) antes de escalar.'
    } else {
        Add 'Eventos' 'OK' "Sin errores en las últimas $EventLogHours h" '-'
    }

    $findings
}

foreach ($server in $servers) {

    if (-not (Test-Connection -ComputerName $server -Count 1 -Quiet)) {
        Add-Finding $server 'Conectividad' 'INCIDENCIA' 'Sin respuesta a ping' `
            'Verificar que el host está encendido y accesible en red antes de continuar con este servidor.'
        continue
    }

    try {
        $params = @{
            ComputerName = $server
            ScriptBlock  = $remoteCheck
            ArgumentList = $Services, $DiskWarningThresholdPercent, $EventLogHours
        }
        if ($Credential) { $params.Credential = $Credential }

        $remoteFindings = Invoke-Command @params
        Add-Finding $server 'Conectividad' 'OK' 'WinRM accesible' '-'
        foreach ($f in $remoteFindings) {
            Add-Finding $server $f.Categoria $f.Estado $f.Detalle $f.Recomendacion
        }
    } catch {
        Add-Finding $server 'Conectividad' 'INCIDENCIA' "Ping OK pero WinRM falló: $($_.Exception.Message)" `
            'Comprobar que WinRM está habilitado (Enable-PSRemoting) y que el firewall permite el puerto 5985/5986.'
    }
}

$incidentCount = ($report | Where-Object Estado -eq 'INCIDENCIA').Count
$color = if ($incidentCount -gt 0) { 'Yellow' } else { 'Green' }
Write-Host "`nResumen: $incidentCount incidencia(s) de $($report.Count) comprobaciones totales.`n" -ForegroundColor $color

$report | Sort-Object Servidor, @{Expression = 'Estado'; Descending = $true} | Format-Table -AutoSize

if ($OutputPath) {
    $report | Sort-Object Servidor, @{Expression = 'Estado'; Descending = $true} |
        ConvertTo-Html -Title "Avanza - Auditoria Diaria $(Get-Date -Format yyyy-MM-dd)" `
            -PreContent "<h2>Auditoria diaria - Dia a Dia</h2><p>Incidencias: $incidentCount / $($report.Count)</p>" |
        Out-File -FilePath $OutputPath -Encoding utf8
    Write-Host "Informe HTML guardado en: $OutputPath"
}

# Guarda siempre un CSV con fecha del dia, para que analizar_tendencias.py pueda
# comparar varios informes y detectar incidencias recurrentes.
if (-not (Test-Path $ReportDir)) {
    New-Item -ItemType Directory -Path $ReportDir -Force | Out-Null
}
$csvPath = Join-Path $ReportDir "$(Get-Date -Format yyyy-MM-dd).csv"
$report | Export-Csv -Path $csvPath -NoTypeInformation -Encoding utf8
Write-Host "Informe CSV guardado en: $csvPath"
