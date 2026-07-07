# Avanza

Proyecto de auditoría y automatización para un Data Center híbrido (VMware + Windows Server + Linux), pensado para que técnicos N1/N2/N3 dispongan de scripts listos para usar en el día a día, con documentación clara de qué hace cada uno.

## Estructura

```
avanza/
├── auditoria/                     # Scripts de SOLO LECTURA — no modifican nada
│   ├── windows/
│   │   ├── Get-DailyHealthCheck.ps1
│   │   └── Get-SecurityAudit.ps1      # VBS / Credential Guard
│   ├── linux/
│   │   ├── daily_healthcheck.sh
│   │   └── security_audit.sh          # SSH hardening / cuentas root
│   ├── vmware/
│   │   ├── Get-CapacityReport.ps1     # capacidad por clúster, datastores, snapshots
│   │   └── Get-VsanHealthReport.ps1   # configuración, capacidad/eficiencia y discos de vSAN
│   └── analizar_tendencias.py         # compara varios días de informes para detectar tendencias
├── reportes/                      # CSV con fecha generados automáticamente por los scripts de auditoría
│   ├── windows/
│   └── linux/
├── actualizaciones/                # Scripts que SÍ cambian estado
│   └── vmware/
│       ├── Set-VMPowerState.ps1       # control masivo de energía de VMs (-WhatIf nativo)
│       └── Invoke-AutoHealing.ps1     # vMotion por contencion CPU + expansion de disco (-WhatIf nativo)
├── ansible/                        # Fase 2: gestión de configuración
│   ├── ansible.cfg
│   ├── requirements.yml               # colecciones necesarias (vmware, windows, AD)
│   ├── inventories/{dev,staging,production}/hosts.yml
│   ├── roles/
│   │   ├── snapshot_precheck/         # snapshot obligatorio previo a cualquier cambio
│   │   ├── common_hardening/          # subconjunto inicial de hardening CIS (Linux)
│   │   ├── ad_domain_join/            # union de servidores Windows a AD
│   │   └── patch_orchestration/       # parcheo + comprobacion de salud post-parcheo
│   └── playbooks/fase2_intermedio/
│       ├── test_snapshot_precheck.yml
│       ├── hardening_cis.yml
│       ├── domain_join.yml
│       ├── patch_rollout.yml          # despliegue en lotes (canary) via 'serial'
│       └── rollback.yml               # revert manual al snapshot (no automatico)
├── terraform/                      # Fase 3: IaC
│   ├── modules/vsphere_vm/            # despliegue de VMs clonando plantilla
│   └── environments/{dev,staging,production}/
├── vault/                           # Fase 3: gestión de secretos
│   ├── policies/                      # políticas de mínimo privilegio
│   └── setup/bootstrap.sh
├── docs/
│   └── plan_de_accion.md
├── .gitignore
└── README.md
```

**Por qué separados:** los scripts de `auditoria/` son de solo lectura por diseño — se pueden ejecutar sin riesgo, a cualquier hora, tantas veces como se quiera. Los de `actualizaciones/` cambian estado real del sistema y llevan sus propias salvaguardas (dry-run, snapshot previo, entorno de staging) antes de tocar producción. No se mezclan en el mismo script ni en la misma carpeta.

Cada script incluye, en su propia cabecera o README:
- **Función**: qué hace y por qué.
- **Uso**: cómo ejecutarlo y qué parámetros acepta.
- **Salida**: formato del informe generado.
- **Requisitos**: qué necesita para funcionar (credenciales, acceso remoto, herramientas).

## Estado de las pruebas (importante, léase antes de usar en producción)

| Componente | Validación |
|---|---|
| `analizar_tendencias.py` | ✅ Probado de extremo a extremo con datos de ejemplo |
| Scripts PowerShell/Bash de `auditoria/` y `actualizaciones/` (no-VMware) | Sintaxis validada (parser real), no ejecutados contra servidores reales |
| Scripts PowerCLI (VMware) | Sintaxis validada, **no probados contra un vCenter real** — no hay uno disponible en el entorno de desarrollo |
| Ansible (roles y playbooks) | 30 ficheros YAML validados con PyYAML; Ansible no se pudo ejecutar (no corre nativo en Windows) |
| Terraform | Validado de verdad con `terraform init` + `terraform validate` (binario oficial 1.15.7) |
| Vault (políticas HCL) | Validadas con `python-hcl2`; sin servidor Vault real para probar el bootstrap |
| `Invoke-AutoHealing.ps1` | El componente **menos probado** de todo el proyecto — ver su README para el detalle |

Antes de usar cualquier pieza contra infraestructura real: probar primero en un entorno de staging/laboratorio, tal como indica cada README.

## Hoja de ruta

1. ~~Día a Día (auditoría diaria + tendencias)~~ ✅
2. ~~Fase 1 (control de energía de VMs + auditoría de seguridad)~~ ✅
3. ~~Fase 2 (Ansible: snapshot previo, hardening CIS, unión a dominio, parcheo en lotes)~~ ✅
4. ~~Fase 3 (Terraform, HashiCorp Vault, auto-curación)~~ ✅
