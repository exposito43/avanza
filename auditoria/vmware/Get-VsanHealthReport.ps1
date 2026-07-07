<#
.SYNOPSIS
    Auditoría de salud y capacidad de vSAN — bloque Fase 1/Avanzado del proyecto Avanza.

.FUNCION
    Script de SOLO LECTURA. Recoge la configuración del clúster vSAN, el uso
    de capacidad (con ratio de deduplicación/compresión si está disponible) y
    el estado de los discos por grupo. Complementa a Get-CapacityReport.ps1
    (que audita datastores de forma genérica) con detalle específico de vSAN.

.NOTA SOBRE ALCANCE Y CONFIANZA
    Esta primera versión cubre las comprobaciones más estables y documentadas
    de PowerCLI (Get-VsanClusterConfiguration, Get-VsanSpaceUsage,
    Get-VsanDiskGroup/Get-VsanDisk). NO incluye el resumen de salud completo
    del vSAN Health Service (equivalente a "Skyline Health" en el cliente
    vSphere) ni el conteo de objetos en resincronización — ambos requieren
    llamadas a la API de vSAN vía Get-VsanView cuya sintaxis exacta varía
    entre versiones de vSAN/PowerCLI y no se ha podido validar sin un clúster
    vSAN real. Quedan documentados como extensión pendiente, no implementados
    a medias para no dar una falsa sensación de cobertura completa.

    El campo de estado de salud por disco (Get-VsanDisk) también varía entre
    versiones de PowerCLI; el script comprueba si el campo existe antes de
    usarlo y lo indica explícitamente en el informe si no está disponible,
    en vez de asumir un nombre de propiedad que podría no ser correcto en tu
    entorno.

.PARAMETER VIServer
    FQDN o IP del vCenter al que conectar.

.PARAMETER Cluster
    Nombre del clúster vSAN a auditar.

.PARAMETER UmbralCapacidadAvisoPercent / UmbralCapacidadCriticoPercent
    % de espacio usado del datastore vSAN a partir del cual se marca AVISO /
    CRITICO. Por defecto 70 / 85 — más conservador que un datastore
    tradicional, porque vSAN necesita margen libre para resincronizaciones y
    mantenimiento (evacuar un host, sustituir un disco, etc.).

.PARAMETER Credential
    Credencial de la cuenta de servicio de vCenter (mínimo privilegio).

.SALIDA
    Tabla con: Categoria, Objeto, Estado, Detalle, Recomendacion.

.REQUISITOS
    Módulo VMware.PowerCLI instalado, incluyendo el submódulo
    VMware.VimAutomation.Storage (se instala junto con PowerCLI completo).

.EJEMPLO
    .\Get-VsanHealthReport.ps1 -VIServer vcenter.midominio.local -Cluster "Cluster-vSAN"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$VIServer,

    [Parameter(Mandatory)]
    [string]$Cluster,

    [int]$UmbralCapacidadAvisoPercent = 70,
    [int]$UmbralCapacidadCriticoPercent = 85,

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
    $report.Add([pscustomobject]@{Categoria = $Categoria; Objeto = $Objeto; Estado = $Estado; Detalle = $Detalle; Recomendacion = $Recomendacion })
}

try {
    $clusterObj = Get-Cluster -Name $Cluster -ErrorAction Stop

    # --- Configuracion del cluster vSAN ---
    try {
        $config = Get-VsanClusterConfiguration -Cluster $clusterObj -ErrorAction Stop
        if (-not $config.VsanEnabled) {
            Add-Finding 'Configuracion' $Cluster 'CRITICO' 'vSAN no esta habilitado en este cluster' 'Confirmar que el cluster indicado es realmente un cluster vSAN.'
        } else {
            $dedupInfo = if ($config.DedupEnabled) { 'Dedup/Compresion: activado' } else { 'Dedup/Compresion: desactivado' }
            Add-Finding 'Configuracion' $Cluster 'OK' "vSAN habilitado. $dedupInfo" '-'
        }
    } catch {
        Add-Finding 'Configuracion' $Cluster 'CRITICO' "No se pudo leer la configuracion vSAN: $($_.Exception.Message)" 'Confirmar que el cluster tiene vSAN habilitado y licencia valida.'
    }

    # --- Capacidad y eficiencia ---
    try {
        $espacio = Get-VsanSpaceUsage -Cluster $clusterObj -ErrorAction Stop
        $usadoPct = [math]::Round(($espacio.CapacityUsedGB / $espacio.CapacityGB) * 100, 1)
        $detalleEspacio = "Usado: $([math]::Round($espacio.CapacityUsedGB,1)) GB de $([math]::Round($espacio.CapacityGB,1)) GB ($usadoPct%)"
        if ($espacio.PSObject.Properties.Name -contains 'DedupCompressionRatio' -and $espacio.DedupCompressionRatio) {
            $detalleEspacio += " | Ratio dedup/compresion: $([math]::Round($espacio.DedupCompressionRatio,2))x"
        }
        $estado = if ($usadoPct -ge $UmbralCapacidadCriticoPercent) { 'CRITICO' } elseif ($usadoPct -ge $UmbralCapacidadAvisoPercent) { 'AVISO' } else { 'OK' }
        $recomendacion = if ($estado -ne 'OK') { 'vSAN necesita margen libre para resincronizaciones y mantenimiento (recomendado no superar el 70-80% en uso sostenido); planificar ampliacion de capacidad o liberar espacio.' } else { '-' }
        Add-Finding 'Capacidad' $Cluster $estado $detalleEspacio $recomendacion
    } catch {
        Add-Finding 'Capacidad' $Cluster 'CRITICO' "No se pudo leer el uso de capacidad de vSAN: $($_.Exception.Message)" '-'
    }

    # --- Discos y grupos de discos ---
    try {
        $gruposDiscos = @(Get-VsanDiskGroup -Cluster $clusterObj -ErrorAction Stop)
        if ($gruposDiscos.Count -eq 0) {
            Add-Finding 'Discos' $Cluster 'AVISO' 'No se detectaron grupos de discos vSAN' '-'
        }
        foreach ($grupo in $gruposDiscos) {
            $discos = @(Get-VsanDisk -VsanDiskGroup $grupo -ErrorAction Stop)
            $tieneCampoEstado = $discos.Count -gt 0 -and ($discos[0].PSObject.Properties.Name -contains 'State')
            if (-not $tieneCampoEstado) {
                Add-Finding 'Discos' "$($grupo.VMHost) / $($grupo.Name)" 'OK' "$($discos.Count) disco(s) detectado(s) (el campo de estado de salud no esta disponible en esta version de PowerCLI; verificar salud en el cliente vSphere)" '-'
                continue
            }
            $discosProblema = @($discos | Where-Object { $_.State -notin @('Healthy', 'Assembled', 'InUse') })
            if ($discosProblema.Count -gt 0) {
                Add-Finding 'Discos' "$($grupo.VMHost) / $($grupo.Name)" 'CRITICO' "$($discosProblema.Count) de $($discos.Count) discos en estado no saludable" 'Revisar en el cliente vSphere (Skyline Health) antes de sustituir el disco.'
            } else {
                Add-Finding 'Discos' "$($grupo.VMHost) / $($grupo.Name)" 'OK' "$($discos.Count) disco(s), todos saludables" '-'
            }
        }
    } catch {
        Add-Finding 'Discos' $Cluster 'CRITICO' "No se pudo leer los grupos de discos vSAN: $($_.Exception.Message)" '-'
    }
}
finally {
    Disconnect-VIServer -Server $VIServer -Confirm:$false -ErrorAction SilentlyContinue
}

$incidentCount = ($report | Where-Object { $_.Estado -in @('AVISO', 'CRITICO') }).Count
$color = if ($incidentCount -gt 0) { 'Yellow' } else { 'Green' }
Write-Host "`nResumen: $incidentCount aviso(s)/incidencia(s) de $($report.Count) comprobaciones totales.`n" -ForegroundColor $color
$report | Sort-Object Categoria, @{Expression = 'Estado'; Descending = $true } | Format-Table -AutoSize
