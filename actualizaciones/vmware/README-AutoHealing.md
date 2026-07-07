# Invoke-AutoHealing.ps1 — Auto-curación ante incidentes

## Función

Detecta dos situaciones de degradación en un clúster de vSphere y actúa para corregirlas:

1. **Contención de CPU** — una VM con %CPU Ready sostenido por encima del umbral, en un host más cargado que el resto del clúster → se mueve por vMotion al host menos cargado.
2. **Datastore con poco espacio** — se amplía el disco virtual (VMDK) de las VMs alojadas en ese datastore, en un incremento configurable.

Soporta `-WhatIf` nativo de PowerShell (simulación sin cambios reales) y, sin él, pide confirmación por cada acción.

## ⚠️ Nivel de confianza — leer antes de usar en producción

Esta es la pieza **menos probada** de todo el proyecto Avanza, y quiero ser explícito sobre por qué:

- La **ampliación de disco** (`Set-HardDisk -CapacityGB`) es una operación estándar y bien documentada de PowerCLI — alta confianza.
- La **detección de contención de CPU** usa el contador de rendimiento `cpu.ready.summation` y la fórmula habitual `%CPU Ready = (valor_ms / (intervalo_ms × vCPUs)) × 100`. Es una fórmula ampliamente citada en guías de rendimiento de VMware, pero **no se ha podido validar contra un vCenter real** — antes de confiar en los umbrales en producción, ejecutar primero con `-WhatIf` durante unos días en un clúster de prueba y comparar los resultados contra vCenter Performance Charts / esxtop.
- Si el clúster ya tiene **DRS totalmente automático**, este script es complementario (DRS no cubre la expansión de disco) más que un sustituto de DRS para el balanceo de carga — no ejecutar ambos con lógicas contradictorias sin entenderlo bien primero.

## ¿Por qué no lleva `snapshot_precheck` delante?

A diferencia de `common_hardening` o `patch_orchestration`, aquí no se exige un snapshot previo porque:

- **vMotion** es una migración en caliente que no modifica los datos de la VM — no hay nada que revertir.
- **Ampliar un disco virtual** es una operación de metadatos (extiende la capacidad declarada), no toca los datos existentes ni arriesga el contenido actual del disco.

Lo que **sí queda pendiente y fuera de este script** es ampliar la partición/filesystem dentro del sistema operativo invitado tras crecer el VMDK — eso es un cambio real dentro del SO (mueve tablas de particiones, redimensiona filesystems) y si se automatiza en el futuro, debería hacerse vía Ansible con `snapshot_precheck` delante, no aquí.

## Uso

```powershell
# Simular:
.\Invoke-AutoHealing.ps1 -VIServer vcenter.midominio.local -Cluster "Cluster-Produccion" -WhatIf

# Ejecutar (pide confirmacion por cada accion):
.\Invoke-AutoHealing.ps1 -VIServer vcenter.midominio.local -Cluster "Cluster-Produccion"
```

## Variables / parámetros

Ver la cabecera `.PARAMETER` del propio script (`Get-Help .\Invoke-AutoHealing.ps1 -Full`) para la lista completa con valores por defecto.

## Requisitos

Módulo `VMware.PowerCLI` instalado.
