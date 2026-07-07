<#
.SYNOPSIS
    Auditoría inicial de seguridad (VBS) — bloque Fase 1 del proyecto Avanza.

.FUNCION
    Script de SOLO LECTURA. Comprueba en cada servidor Windows si
    Virtualization-Based Security (VBS) está habilitado y realmente en
    ejecución, y si Credential Guard está activo. No modifica nada.

.PARAMETER ServerList
    Ruta a un fichero de texto con un nombre de servidor por línea.

.PARAMETER Credential
    Credencial a usar para la conexión remota (WinRM).

.SALIDA
    Tabla con: Servidor, Categoria, Estado, Detalle, Recomendacion.

.REQUISITOS
    - WinRM habilitado en los servidores remotos.
    - Windows Server 2016+ para que VBS/Credential Guard estén disponibles.

.EJEMPLO
    .\Get-SecurityAudit.ps1 -ServerList .\servers.txt
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ServerList,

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
    $report.Add([pscustomobject]@{Servidor = $Servidor; Categoria = $Categoria; Estado = $Estado; Detalle = $Detalle; Recomendacion = $Recomendacion})
}

# Se ejecuta en el servidor remoto vía WinRM. VirtualizationBasedSecurityStatus:
# 0 = no habilitado, 1 = habilitado pero no en ejecucion, 2 = en ejecucion.
# SecurityServicesRunning: 1 = Credential Guard, 2 = HVCI.
$remoteCheck = {
    $findings = [System.Collections.Generic.List[object]]::new()
    function Add($Categoria, $Estado, $Detalle, $Recomendacion) {
        $findings.Add([pscustomobject]@{Categoria = $Categoria; Estado = $Estado; Detalle = $Detalle; Recomendacion = $Recomendacion})
    }

    try {
        $dg = Get-CimInstance -ClassName Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard -ErrorAction Stop

        switch ($dg.VirtualizationBasedSecurityStatus) {
            2 { Add 'VBS' 'OK' 'Virtualization-Based Security en ejecucion' '-' }
            1 { Add 'VBS' 'INCIDENCIA' 'VBS habilitado pero NO en ejecucion' `
                    'Revisar requisitos de hardware/firmware (Secure Boot, virtualizacion asistida por hardware) y reiniciar tras confirmar.' }
            default { Add 'VBS' 'INCIDENCIA' 'VBS no habilitado' `
                    'Evaluar activar Virtualization-Based Security si el rol del servidor lo requiere (Credential Guard, HVCI) segun politica de seguridad.' }
        }

        if ($dg.SecurityServicesRunning -contains 1) {
            Add 'Credential Guard' 'OK' 'Credential Guard en ejecucion' '-'
        } else {
            Add 'Credential Guard' 'INCIDENCIA' 'Credential Guard no esta en ejecucion' `
                'Confirmar si es requerido por politica de seguridad; si lo es, revisar la configuracion de Device Guard/Credential Guard.'
        }
    } catch {
        Add 'VBS' 'INCIDENCIA' "No se pudo consultar el estado de VBS: $($_.Exception.Message)" `
            'Confirmar version de SO (VBS requiere Windows Server 2016+) y permisos de la cuenta de auditoria sobre WMI.'
    }

    $findings
}

foreach ($server in $servers) {
    if (-not (Test-Connection -ComputerName $server -Count 1 -Quiet)) {
        Add-Finding $server 'Conectividad' 'INCIDENCIA' 'Sin respuesta a ping' 'Verificar que el host esta encendido y accesible en red.'
        continue
    }
    try {
        $params = @{ ComputerName = $server; ScriptBlock = $remoteCheck }
        if ($Credential) { $params.Credential = $Credential }
        $remoteFindings = Invoke-Command @params
        Add-Finding $server 'Conectividad' 'OK' 'WinRM accesible' '-'
        foreach ($f in $remoteFindings) {
            Add-Finding $server $f.Categoria $f.Estado $f.Detalle $f.Recomendacion
        }
    } catch {
        Add-Finding $server 'Conectividad' 'INCIDENCIA' "Ping OK pero WinRM fallo: $($_.Exception.Message)" `
            'Comprobar que WinRM esta habilitado (Enable-PSRemoting) y que el firewall permite el puerto 5985/5986.'
    }
}

$incidentCount = ($report | Where-Object Estado -eq 'INCIDENCIA').Count
$color = if ($incidentCount -gt 0) { 'Yellow' } else { 'Green' }
Write-Host "`nResumen: $incidentCount incidencia(s) de $($report.Count) comprobaciones totales.`n" -ForegroundColor $color
$report | Sort-Object Servidor, @{Expression = 'Estado'; Descending = $true} | Format-Table -AutoSize
