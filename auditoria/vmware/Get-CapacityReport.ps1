<#
.SYNOPSIS
    Reporte de capacidad del Data Center virtualizado — bloque Fase 1 del proyecto Avanza.

.FUNCION
    Script de SOLO LECTURA. Conecta a vCenter y genera un reporte de capacidad:
    VMs y núcleos/memoria por clúster, espacio libre por datastore, y snapshots
    antiguos (fuente habitual de degradación de rendimiento si se acumulan).
    Cada hallazgo relevante incluye una recomendación, no solo el dato.

.PARAMETER VIServer
    FQDN o IP del vCenter al que conectar.

.PARAMETER DatastoreWarningThresholdPercent
    Umbral de espacio libre (%) por debajo del cual un datastore se marca como
    incidencia. Por defecto 15.

.PARAMETER SnapshotAgeWarningDays
    Antigüedad (días) a partir de la cual un snapshot se marca como incidencia.
    Por defecto 3 (buena práctica VMware: los snapshots no deben vivir mucho tiempo).

.PARAMETER Credential
    Credencial de la cuenta de servicio de vCenter (mínimo privilegio, ver
    docs/architecture del proyecto).

.SALIDA
    Tabla con: Categoria, Objeto, Estado, Detalle, Recomendacion.

.REQUISITOS
    Módulo VMware.PowerCLI instalado (Install-Module VMware.PowerCLI -Scope CurrentUser).

.EJEMPLO
    .\Get-CapacityReport.ps1 -VIServer vcenter.midominio.local
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$VIServer,

    [int]$DatastoreWarningThresholdPercent = 15,

    [int]$SnapshotAgeWarningDays = 3,

    [pscredential]$Credential
)

$ErrorActionPreference = 'Stop'

if (-not (Get-Module -ListAvailable -Name VMware.PowerCLI)) {
    throw "Falta el modulo VMware.PowerCLI. Instalar con: Install-Module VMware.PowerCLI -Scope CurrentUser"
}
Import-Module VMware.PowerCLI -ErrorAction Stop

$connectParams = @{ Server = $VIServer }
if ($Credential) { $connectParams.Credential = $Credential }
Connect-VIServer @connectParams | Out-Null

$report = [System.Collections.Generic.List[object]]::new()
function Add-Finding {
    param($Categoria, $Objeto, $Estado, $Detalle, $Recomendacion)
    $report.Add([pscustomobject]@{Categoria = $Categoria; Objeto = $Objeto; Estado = $Estado; Detalle = $Detalle; Recomendacion = $Recomendacion})
}

try {
    # Capacidad por clúster: VMs, núcleos físicos y memoria total de los hosts que lo forman
    foreach ($cluster in Get-Cluster) {
        $vms = Get-VM -Location $cluster
        $poweredOn = ($vms | Where-Object PowerState -eq 'PoweredOn').Count
        $vmHosts = Get-VMHost -Location $cluster
        $totalCores = ($vmHosts | Measure-Object -Property NumCpu -Sum).Sum
        $totalMemGB = [math]::Round(($vmHosts | Measure-Object -Property MemoryTotalGB -Sum).Sum, 1)

        Add-Finding 'Cluster' $cluster.Name 'OK' `
            "$($vms.Count) VMs ($poweredOn encendidas), $totalCores nucleos fisicos, $totalMemGB GB memoria total en $($vmHosts.Count) host(s)" '-'
    }

    # Datastores
    foreach ($ds in Get-Datastore) {
        $freePct = [math]::Round(($ds.FreeSpaceGB / $ds.CapacityGB) * 100, 1)
        $detalle = "$freePct% libre ($([math]::Round($ds.FreeSpaceGB,1)) GB de $([math]::Round($ds.CapacityGB,1)) GB)"
        if ($freePct -lt $DatastoreWarningThresholdPercent) {
            Add-Finding 'Datastore' $ds.Name 'INCIDENCIA' $detalle `
                'Identificar VMs con mayor consumo o snapshots huerfanos; planificar ampliacion si la tendencia es sostenida.'
        } else {
            Add-Finding 'Datastore' $ds.Name 'OK' $detalle '-'
        }
    }

    # Snapshots antiguos (impacto directo en rendimiento y consumo de espacio)
    $snapshots = Get-VM | Get-Snapshot
    if (-not $snapshots) {
        Add-Finding 'Snapshot' '(ninguno)' 'OK' 'No hay snapshots activos en el Data Center' '-'
    } else {
        foreach ($snap in $snapshots) {
            $ageDays = [math]::Round(((Get-Date) - $snap.Created).TotalDays, 1)
            if ($ageDays -gt $SnapshotAgeWarningDays) {
                Add-Finding 'Snapshot' "$($snap.VM) / $($snap.Name)" 'INCIDENCIA' "Snapshot de $ageDays dias (creado $($snap.Created))" `
                    'Confirmar si sigue siendo necesario y consolidarlo cuanto antes: los snapshots prolongados degradan el rendimiento de disco y crecen sin control.'
            } else {
                Add-Finding 'Snapshot' "$($snap.VM) / $($snap.Name)" 'OK' "Snapshot de $ageDays dias" '-'
            }
        }
    }
}
finally {
    Disconnect-VIServer -Server $VIServer -Confirm:$false -ErrorAction SilentlyContinue
}

$incidentCount = ($report | Where-Object Estado -eq 'INCIDENCIA').Count
$color = if ($incidentCount -gt 0) { 'Yellow' } else { 'Green' }
Write-Host "`nResumen: $incidentCount incidencia(s) de $($report.Count) comprobaciones totales.`n" -ForegroundColor $color
$report | Sort-Object Categoria, @{Expression = 'Estado'; Descending = $true} | Format-Table -AutoSize
