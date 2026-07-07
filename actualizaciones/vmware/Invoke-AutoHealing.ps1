<#
.SYNOPSIS
    Auto-curación ante incidentes (vMotion por degradación + expansión de disco) — Fase 3 del proyecto Avanza.

.FUNCION
    Detecta dos situaciones de degradación en un clúster de vSphere y actúa
    para corregirlas:
      1. VM con contención de CPU sostenida (%CPU Ready alto) en un host más
         cargado que el resto del clúster -> vMotion a un host más libre.
      2. Datastore con poco espacio libre -> amplía el disco virtual (VMDK)
         de las VMs alojadas ahí en un incremento configurable.
    Soporta -WhatIf de forma NATIVA: con -WhatIf se listan las acciones que
    se tomarían, SIN ejecutar ningún cambio real. Sin -WhatIf, pide
    confirmación por cada acción (ConfirmImpact High).

.PARAMETER VIServer
    FQDN o IP del vCenter al que conectar.

.PARAMETER Cluster
    Nombre del clúster de vSphere a analizar.

.PARAMETER CpuReadyWarningPercent
    Umbral de %CPU Ready por encima del cual se considera contención de CPU.
    Por defecto 5 (guía habitual de VMware: >5% ya es notable, >10% es un
    problema real de rendimiento).

.PARAMETER DiskFreeWarningPercent
    Umbral de espacio libre (%) del datastore por debajo del cual se amplían
    los discos virtuales alojados ahí. Por defecto 10.

.PARAMETER DiskGrowthIncrementGB
    Cuánto ampliar cada disco virtual afectado. Por defecto 20 GB.

.PARAMETER Credential
    Credencial de la cuenta de servicio de vCenter (mínimo privilegio).

.SALIDA
    Tabla con: Accion, Objeto, Motivo, Resultado.

.REQUISITOS
    Módulo VMware.PowerCLI instalado. Si el clúster ya tiene DRS totalmente
    automático, este script es complementario (cubre la expansión de disco,
    que DRS no hace) más que un sustituto del balanceo de carga de DRS.

.EJEMPLO
    # Solo simular, no cambia nada:
    .\Invoke-AutoHealing.ps1 -VIServer vcenter.midominio.local -Cluster "Cluster-Produccion" -WhatIf

.EJEMPLO
    # Ejecutar de verdad (pedirá confirmación por cada acción):
    .\Invoke-AutoHealing.ps1 -VIServer vcenter.midominio.local -Cluster "Cluster-Produccion"
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [string]$VIServer,

    [Parameter(Mandatory)]
    [string]$Cluster,

    [double]$CpuReadyWarningPercent = 5,

    [int]$DiskFreeWarningPercent = 10,

    [int]$DiskGrowthIncrementGB = 20,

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
function Add-Result {
    param($Accion, $Objeto, $Motivo, $Resultado)
    $report.Add([pscustomobject]@{Accion = $Accion; Objeto = $Objeto; Motivo = $Motivo; Resultado = $Resultado})
}

try {
    $clusterObj = Get-Cluster -Name $Cluster -ErrorAction Stop
    $clusterHosts = Get-VMHost -Location $clusterObj | Where-Object ConnectionState -eq 'Connected'

    # --- 1. Contencion de CPU -> vMotion a un host mas libre ---
    if ($clusterHosts.Count -lt 2) {
        Write-Warning "El cluster tiene menos de 2 hosts conectados - no hay destino posible para vMotion. Se omite esta comprobacion."
    } else {
        $hostLoad = $clusterHosts | ForEach-Object {
            [pscustomobject]@{ VMHost = $_; CpuPercent = [math]::Round(($_.CpuUsageMhz / $_.CpuTotalMhz) * 100, 1) }
        }

        foreach ($vm in (Get-VM -Location $clusterObj | Where-Object PowerState -eq 'PoweredOn')) {
            $stat = Get-Stat -Entity $vm -Stat 'cpu.ready.summation' -Realtime -MaxSamples 1 -ErrorAction SilentlyContinue
            if (-not $stat) { continue }

            # cpu.ready.summation: milisegundos acumulados en el intervalo realtime (20s por defecto).
            # %CPU Ready = (valor_ms / (intervalo_ms * vCPUs)) * 100 - ver README para matices/validacion.
            $intervalMs = 20000
            $readyPercent = [math]::Round(($stat.Value / ($intervalMs * $vm.NumCpu)) * 100, 2)

            if ($readyPercent -le $CpuReadyWarningPercent) { continue }

            $currentHostLoad = $hostLoad | Where-Object { $_.VMHost.Name -eq $vm.VMHost.Name }
            $targetHostLoad = $hostLoad | Where-Object { $_.VMHost.Name -ne $vm.VMHost.Name } | Sort-Object CpuPercent | Select-Object -First 1

            if (-not $targetHostLoad -or $targetHostLoad.CpuPercent -ge $currentHostLoad.CpuPercent) { continue }

            $motivo = "%CPU Ready $readyPercent (umbral $CpuReadyWarningPercent) en host $($vm.VMHost.Name) (uso $($currentHostLoad.CpuPercent)%) vs destino $($targetHostLoad.VMHost.Name) (uso $($targetHostLoad.CpuPercent)%)"

            if ($PSCmdlet.ShouldProcess($vm.Name, "vMotion a $($targetHostLoad.VMHost.Name)")) {
                try {
                    Move-VM -VM $vm -Destination $targetHostLoad.VMHost -Confirm:$false | Out-Null
                    Add-Result 'vMotion' $vm.Name $motivo 'OK'
                } catch {
                    Add-Result 'vMotion' $vm.Name $motivo "ERROR: $($_.Exception.Message)"
                }
            } else {
                Add-Result 'vMotion' $vm.Name $motivo 'WHATIF - sin cambios'
            }
        }
    }

    # --- 2. Datastore con poco espacio -> ampliar los discos virtuales alojados ahi ---
    foreach ($ds in (Get-Datastore -RelatedObject $clusterObj)) {
        $dsFreePercent = [math]::Round(($ds.FreeSpaceGB / $ds.CapacityGB) * 100, 1)
        if ($dsFreePercent -ge $DiskFreeWarningPercent) { continue }

        # El nombre del datastore va entre corchetes literales en el Filename del VMDK
        # (ej. "[datastore-01] vmname/vmname.vmdk"); se escapan los corchetes con
        # backtick porque -like los trata como clase de caracteres, no literales.
        $dsPattern = '`[' + $ds.Name + '`]*'
        $affectedDisks = Get-VM -Location $clusterObj | Get-HardDisk | Where-Object { $_.Filename -like $dsPattern }

        foreach ($disk in $affectedDisks) {
            $vm = $disk.Parent
            $motivo = "Datastore '$($ds.Name)' con $dsFreePercent% libre (umbral $DiskFreeWarningPercent%)"
            $newSizeGB = [math]::Round($disk.CapacityGB + $DiskGrowthIncrementGB, 0)

            if ($PSCmdlet.ShouldProcess("$($vm.Name) / $($disk.Name)", "Ampliar disco virtual a ${newSizeGB}GB")) {
                try {
                    Set-HardDisk -HardDisk $disk -CapacityGB $newSizeGB -Confirm:$false | Out-Null
                    Add-Result 'Ampliar disco' "$($vm.Name) / $($disk.Name)" $motivo "OK - ampliado a ${newSizeGB}GB (pendiente ampliar particion/filesystem dentro del SO invitado, ver README)"
                } catch {
                    Add-Result 'Ampliar disco' "$($vm.Name) / $($disk.Name)" $motivo "ERROR: $($_.Exception.Message)"
                }
            } else {
                Add-Result 'Ampliar disco' "$($vm.Name) / $($disk.Name)" $motivo "WHATIF - se ampliaria a ${newSizeGB}GB"
            }
        }
    }
}
finally {
    Disconnect-VIServer -Server $VIServer -Confirm:$false -ErrorAction SilentlyContinue
}

if ($report.Count -eq 0) {
    Write-Host "Sin degradaciones detectadas - no se ha tomado ninguna accion." -ForegroundColor Green
} else {
    $report | Format-Table -AutoSize
}
