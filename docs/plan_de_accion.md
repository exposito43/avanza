# Plan de acción — Bloque Día a Día

Orden de trabajo recomendado para un técnico N1/N2/N3 al inicio de turno, administrando un Data Center con Windows y Linux.

## 1. Al llegar al puesto de trabajo

Ejecutar la auditoría diaria contra la lista completa de servidores (Windows y Linux por separado, cada uno con su script). Esto da una foto general del estado del Data Center antes de mirar tickets o correo.

- Windows: `auditoria/windows/Get-DailyHealthCheck.ps1`
- Linux: `auditoria/linux/daily_healthcheck.sh`

## 2. Revisión de incidencias

De la salida del paso 1, filtrar las filas marcadas `INCIDENCIA` y priorizar por categoría:

1. **Conectividad** — un servidor inaccesible bloquea el resto de comprobaciones sobre él; resolver primero.
2. **Servicio** — un servicio crítico caído suele tener impacto inmediato en usuarios.
3. **Disco** — espacio bajo no suele ser urgente el mismo día, pero hay que dejarlo anotado si la tendencia es sostenida.
4. **Eventos/Logs** — errores recientes pueden ser la causa raíz de las incidencias anteriores; revisar antes de cerrar el resto.

## 3. Auditoría de estado general del Data Center

Con las incidencias puntuales ya resueltas o registradas, repasar el informe completo (no solo las incidencias) para detectar tendencias: servidores que repiten incidencias día tras día, discos que bajan de forma sostenida, servicios que fallan siempre a la misma hora. Esto es lo que distingue una auditoría de una simple lista de errores.

## 4. Informe final

El informe que se comparte con el equipo/responsable debe incluir, para cada incidencia:

- Qué se detectó (columna `Detalle`).
- Qué se recomienda hacer (columna `Recomendacion`) — no solo reportar el problema, también la solución u optimización propuesta.

Ambos scripts ya generan esta estructura por defecto (columnas `Categoria / Estado / Detalle / Recomendacion`), en consola y opcionalmente en HTML/CSV para adjuntar al informe.

## 5. Revisión de incidencias históricas (tendencias)

Cada ejecución de los scripts del paso 1 guarda automáticamente un CSV con fecha en `reportes/windows/` y `reportes/linux/`. Con varios días acumulados, `auditoria/analizar_tendencias.py` los compara y detecta dos cosas que un informe de un solo día no puede mostrar:

- **Incidencias recurrentes**: mismo servidor + misma categoría fallando varios días seguidos → no es un incidente puntual, hay que mirar la causa raíz.
- **Tendencia de espacio en disco**: aunque un disco no esté aún por debajo del umbral de alerta, si va bajando de forma sostenida entre informes, lo señala para planificar antes de que se convierta en incidencia.

```
python auditoria/analizar_tendencias.py --reportes reportes --dias 7 --umbral-recurrencia 2
```

## Fase 1 (Básico)

Tres scripts nuevos, cada uno independiente y documentado en su propia cabecera:

- **`auditoria/vmware/Get-CapacityReport.ps1`** (solo lectura): capacidad por clúster (VMs, núcleos, memoria), espacio libre por datastore, y snapshots antiguos con recomendación de consolidarlos.
- **`auditoria/windows/Get-SecurityAudit.ps1`** (solo lectura): estado de Virtualization-Based Security y Credential Guard en cada servidor Windows.
- **`auditoria/linux/security_audit.sh`** (solo lectura): configuración SSH (`PermitRootLogin`, `PasswordAuthentication`), cuentas con UID 0 aparte de root, cuentas con contraseña vacía.
- **`actualizaciones/vmware/Set-VMPowerState.ps1`** (SÍ cambia estado): control masivo de energía de VMs (encender/apagar/apagado ordenado/reiniciar/suspender). Usa `-WhatIf` nativo de PowerShell — con `-WhatIf` no se ejecuta ningún cambio real, solo se lista qué pasaría; sin `-WhatIf` pide confirmación por cada VM antes de actuar.

**Limitación conocida:** los tres scripts de VMware (PowerCLI) están escritos y validados en sintaxis, pero no se han podido probar en ejecución real porque no hay un vCenter ni el módulo VMware.PowerCLI disponibles en este entorno. A diferencia de `analizar_tendencias.py` (probado de extremo a extremo con datos de ejemplo), estos quedan pendientes de una prueba real contra infraestructura VMware antes de confiar en ellos en producción.

## Fase 2 (Intermedio) — en curso

Primera capa construida, la más simple y de la que dependen las siguientes: el esqueleto de Ansible más el role transversal `snapshot_precheck`.

- **`ansible/`**: `ansible.cfg`, `requirements.yml` (colecciones `community.vmware`, `community.general`, `ansible.windows`, `microsoft.ad`), e inventarios `dev/staging/production` (estáticos por ahora; pendiente migrar producción a inventario dinámico desde vCenter).
- **`ansible/roles/snapshot_precheck/`**: crea un snapshot con marca de tiempo antes de cualquier cambio, y **aborta el playbook si el snapshot falla** — es la pieza de la que dependerán `common_hardening`, `ad_domain_join` y `patch_orchestration`.
- Playbook de ejemplo en `ansible/playbooks/fase2_intermedio/test_snapshot_precheck.yml`.

**Validación:** los 8 ficheros YAML se comprobaron con PyYAML (sintaxis correcta). Al igual que con PowerCLI, **no se ha podido ejecutar `ansible-playbook` real** — Ansible no corre de forma nativa en Windows (requiere Linux/WSL como nodo de control) y no está instalado en este entorno.

### `common_hardening` (segunda pieza, completada)

Subconjunto inicial de controles alineados con CIS Benchmarks para Linux — **remedia exactamente lo que audita** `auditoria/linux/security_audit.sh`, para que auditoría y remediación no se desincronicen:

- SSH: `PermitRootLogin no` siempre; `PasswordAuthentication no` **solo si** se confirma explícitamente con `hardening_confirm_disable_password_auth: true` (salvaguarda contra quedarte fuera del servidor).
- Política de expiración de contraseñas (`/etc/login.defs`) — solo afecta a cuentas nuevas.
- Permisos de `/etc/passwd`, `/etc/shadow`, `/etc/group`, `/etc/gshadow`.
- Restricción de core dumps y banner legal.

Playbook de ejemplo: `ansible/playbooks/fase2_intermedio/hardening_cis.yml` — compone `snapshot_precheck` + `common_hardening`, con instrucciones para probar primero en staging (`--check --diff`) antes de producción.

### `ad_domain_join` (tercera pieza, completada)

Une servidores Windows a un dominio Active Directory (`ansible.windows.win_domain_membership`), con OU opcional y reinicio automático solo si la unión lo requiere. Idempotente: si el servidor ya pertenece al dominio, no repite la acción. Playbook de ejemplo: `ansible/playbooks/fase2_intermedio/domain_join.yml`.

### `patch_orchestration` (cuarta y última pieza de Fase 2 — completada)

La más compleja: aplica parches de seguridad (Linux vía apt/dnf, Windows vía Windows Update), reinicia solo si hace falta, y comprueba servicios críticos después. El **despliegue en lotes (canary)** no lo implementa el role — se apoya en el mecanismo nativo de Ansible (`serial: ["1","10%","50%","100%"]` + `any_errors_fatal: true`), definido en el playbook `patch_rollout.yml`, tal como se planteó desde el documento de arquitectura inicial.

**Decisión de diseño importante:** el rollback **no es automático**. Si el health-check falla, el despliegue se detiene, pero revertir el snapshot requiere ejecutar `rollback.yml` manualmente tras revisar la causa — evita que un revert automático enmascare o agrave un problema real.

Fase 2 completa: 4/4 roles (`snapshot_precheck`, `common_hardening`, `ad_domain_join`, `patch_orchestration`), 30/30 ficheros YAML validados con PyYAML.

## Fase 3 (Avanzado) — en curso

### Terraform / IaC (primera pieza, completada)

- **`terraform/modules/vsphere_vm/`**: módulo reutilizable que clona una plantilla en vSphere y personaliza el SO invitado (hostname, dominio, IP estática o DHCP). Esta primera versión cubre plantillas **Linux**; una plantilla Windows necesitaría un bloque `windows_options` distinto — extensión natural pendiente.
- **`terraform/environments/dev/`**: entorno completo de ejemplo que usa el módulo. `staging/` y `production/` documentados con la misma estructura (README explicando cómo replicarla, sin duplicar código innecesariamente).
- **`.gitignore` raíz** añadido: excluye `*.tfstate`, `.terraform/`, `*.tfvars` (salvo `.example`), CSV de `reportes/` y cachés de Python/Ansible — importante antes de acercarnos a la publicación en GitHub.

**Validación real, no solo revisión manual:** a diferencia de PowerCLI y Ansible (que no se pudieron ejecutar por falta de vCenter/Linux), esta vez sí instalé el binario oficial de Terraform 1.15.7 y ejecuté `terraform init` + `terraform validate` de verdad sobre el módulo y el entorno `dev`. Ambos validan correctamente. De paso until esto se detectó y corrigió un dato real: el provider `hashicorp/vsphere` está obsoleto desde Terraform 0.13 — el nombre correcto actual es `vmware/vsphere` (ya corregido en el código).

### HashiCorp Vault (segunda pieza, completada)

No despliega Vault (es infraestructura aparte) — aporta lo necesario para que Ansible y Terraform dejen de usar credenciales en texto plano:

- **`vault/policies/`**: 3 políticas de mínimo privilegio (leer credenciales de vCenter, leer credenciales de unión a dominio, firmar claves SSH de corta duración vía SSH Secrets Engine).
- **`vault/setup/bootstrap.sh`**: habilita el motor KV v2 y el SSH Secrets Engine, y carga las políticas — pero **no escribe los secretos reales**, eso queda fuera del script a propósito.
- **`ansible/inventories/production/group_vars/all/secrets.yml.example`**: cómo leer credenciales desde Vault con `community.hashi_vault` en vez de texto plano.
- **`terraform/environments/dev/vault_integration.tf.example`**: cómo leer las credenciales de vCenter desde Vault con el provider `hashicorp/vault` en vez de `terraform.tfvars`.

**Validación real:** las 3 políticas HCL se parsearon con `python-hcl2` (estructura correcta). El ejemplo de Terraform se validó de verdad con `terraform validate` en un directorio aislado — provider `hashicorp/vault` correcto (este no está obsoleto, a diferencia de `vsphere`).

### Auto-curación (tercera y última pieza de Fase 3 — completada)

**`actualizaciones/vmware/Invoke-AutoHealing.ps1`**: detecta contención de CPU (vMotion al host menos cargado) y datastores con poco espacio (amplía los discos virtuales alojados ahí). `-WhatIf` nativo, como el resto de scripts que cambian estado.

**Aviso de confianza, el más importante de todo el proyecto:** la detección de contención de CPU usa una fórmula estándar de VMware (`%CPU Ready`) pero **no se ha podido validar contra un vCenter real** — es la pieza menos probada de Avanza. La ampliación de disco sí es una operación PowerCLI estándar de alta confianza. Ver `README-AutoHealing.md` para el detalle completo, incluyendo por qué esta pieza (a diferencia de hardening/parcheo) no necesita `snapshot_precheck` delante.

**Fase 3 completa: 3/3 piezas** (Terraform, Vault, auto-curación). Con esto, las 3 fases del proyecto Avanza (Día a Día, Fase 1, Fase 2, Fase 3) están construidas.

## Extensión: auditoría de vSAN

**`auditoria/vmware/Get-VsanHealthReport.ps1`**: configuración del clúster vSAN, capacidad/eficiencia (dedup/compresión) y estado de discos por grupo. Complementa a `Get-CapacityReport.ps1` con detalle específico de vSAN.

**Alcance deliberadamente limitado, no a medias:** no incluye el resumen de salud completo (equivalente a "Skyline Health") ni el conteo de objetos en resincronización — ambos requieren llamadas a la API de vSAN (`Get-VsanView`) cuya sintaxis exacta varía entre versiones y no se pudo validar sin un clúster vSAN real. El script también comprueba si el campo de estado de salud por disco existe antes de usarlo, en vez de asumir un nombre de propiedad que podría no ser correcto en todas las versiones de PowerCLI.

## Siguientes pasos

1. ~~Fase 2 completa~~ ✅
2. Fase 3: Terraform ✅, Vault y auto-curación pendientes
3. Publicación en GitHub
4. Publicación del proyecto en LinkedIn

## Siguientes capas (por dificultad)

1. ~~Auditoría diaria de conectividad, disco, servicios y eventos~~ ✅
2. ~~Revisión de incidencias históricas (tendencias)~~ ✅
3. ~~Fase 1: control masivo de energía de VMs + auditoría de seguridad (VBS, SSH, cuentas root)~~ ✅ (pendiente de prueba real en VMware)
4. Fase 2: Ansible — `snapshot_precheck` ✅, `common_hardening`/`ad_domain_join`/`patch_orchestration` pendientes
5. Fase 3: Terraform (IaC), auto-curación, HashiCorp Vault — pendiente
