<#
.SYNOPSIS
    Control masivo de energía de VMs — bloque Fase 1 del proyecto Avanza.

.FUNCION
    Aplica una acción de energía (encender / apagar / apagado ordenado del SO
    invitado / reiniciar / suspender) sobre un conjunto de VMs de vCenter,
    identificadas por nombre (admite comodines). Soporta -WhatIf de forma
    NATIVA: con -WhatIf se listan las VMs afectadas y la acción que se
    aplicaría, SIN ejecutar ningún cambio real. Al no llevar -WhatIf ni
    -Confirm:$false, PowerShell pedirá confirmación por cada VM (ConfirmImpact
    High) como salvaguarda adicional frente a una ejecución masiva accidental.

.PARAMETER VIServer
    FQDN o IP del vCenter al que conectar.

.PARAMETER VMNames
    Lista de nombres de VM (admite comodines) sobre los que actuar.

.PARAMETER Action
    Acción a aplicar: PowerOn, PowerOff (apagado duro), Shutdown (apagado
    ordenado vía VMware Tools), Reset (reinicio duro), Suspend.

.PARAMETER Credential
    Credencial de la cuenta de servicio de vCenter (mínimo privilegio, ver
    docs/architecture del proyecto). Si se omite, usa la sesión actual si ya
    existe una conexión abierta a ese vCenter.

.SALIDA
    Tabla con: VM, EstadoAnterior, EstadoNuevo, Resultado.

.REQUISITOS
    Módulo VMware.PowerCLI instalado (Install-Module VMware.PowerCLI -Scope CurrentUser).

.EJEMPLO
    # Solo simular, no cambia nada:
    .\Set-VMPowerState.ps1 -VIServer vcenter.midominio.local -VMNames "APP-*" -Action Shutdown -WhatIf

.EJEMPLO
    # Ejecutar de verdad (pedirá confirmación por cada VM):
    .\Set-VMPowerState.ps1 -VIServer vcenter.midominio.local -VMNames "APP-*" -Action Shutdown
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [string]$VIServer,

    [Parameter(Mandatory)]
    [string[]]$VMNames,

    [Parameter(Mandatory)]
    [ValidateSet('PowerOn', 'PowerOff', 'Shutdown', 'Reset', 'Suspend')]
    [string]$Action,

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

try {
    $vms = Get-VM -Name $VMNames -ErrorAction Stop
    if (-not $vms) {
        Write-Warning "Ninguna VM coincide con: $($VMNames -join ', ')"
        return
    }

    $report = [System.Collections.Generic.List[object]]::new()

    foreach ($vm in $vms) {
        $before = $vm.PowerState

        if ($PSCmdlet.ShouldProcess($vm.Name, $Action)) {
            try {
                switch ($Action) {
                    'PowerOn' { Start-VM -VM $vm -Confirm:$false | Out-Null }
                    'PowerOff' { Stop-VM -VM $vm -Confirm:$false | Out-Null }
                    'Shutdown' { Stop-VMGuest -VM $vm -Confirm:$false | Out-Null }
                    'Reset' { Restart-VM -VM $vm -Confirm:$false | Out-Null }
                    'Suspend' { Suspend-VM -VM $vm -Confirm:$false | Out-Null }
                }
                $after = (Get-VM -Name $vm.Name).PowerState
                $report.Add([pscustomobject]@{VM = $vm.Name; EstadoAnterior = $before; EstadoNuevo = $after; Resultado = 'OK' })
            } catch {
                $report.Add([pscustomobject]@{VM = $vm.Name; EstadoAnterior = $before; EstadoNuevo = '?'; Resultado = "ERROR: $($_.Exception.Message)" })
            }
        } else {
            $report.Add([pscustomobject]@{VM = $vm.Name; EstadoAnterior = $before; EstadoNuevo = "(simulado: $Action)"; Resultado = 'WHATIF - sin cambios' })
        }
    }

    $report | Format-Table -AutoSize
}
finally {
    Disconnect-VIServer -Server $VIServer -Confirm:$false -ErrorAction SilentlyContinue
}
