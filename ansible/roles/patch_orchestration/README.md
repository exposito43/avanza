# Role: patch_orchestration

## Función

Aplica actualizaciones de seguridad (Linux vía `apt`/`dnf`, Windows vía Windows Update), reinicia **solo si el propio gestor de parches indica que hace falta** (no reinicia siempre por sistema), y ejecuta una comprobación de salud posterior (servicios críticos activos). Es la pieza más compleja de la Fase 2 porque no basta con aplicar el parche: hay que hacerlo en lotes y saber detenerse si algo sale mal.

## Cómo se consigue el despliegue en lotes (canary)

El role **no** implementa el batching internamente — se apoya en el mecanismo nativo de Ansible `serial` a nivel de play, tal como se definió en el plan de mitigación de riesgos del proyecto:

```yaml
- hosts: all
  serial:
    - "1"      # primero 1 servidor
    - "10%"    # luego el 10%
    - "50%"    # luego el 50%
    - "100%"   # el resto
  any_errors_fatal: true   # si el health-check falla en CUALQUIER host del lote, se detiene TODO el despliegue
  roles:
    - role: snapshot_precheck
    - role: patch_orchestration
```

Ver `playbooks/fase2_intermedio/patch_rollout.yml` para el playbook completo.

## ⚠️ Sobre el rollback: NO es automático

Si el health-check falla, el despliegue **se detiene** (gracias a `any_errors_fatal`) — pero este role **no revierte automáticamente** el snapshot. Es una decisión deliberada: revertir sin que una persona revise antes la causa real del fallo puede enmascarar el problema o incluso empeorarlo. Para revertir manualmente tras revisar la causa, usar `playbooks/fase2_intermedio/rollback.yml` indicando el nombre del snapshot (queda registrado en la salida de `snapshot_precheck` durante el mismo despliegue).

## Variables

| Variable | Por defecto | Descripción |
|---|---|---|
| `patch_reboot_if_required` | `true` | Reiniciar automáticamente si el gestor de parches lo indica |
| `patch_reboot_timeout` | `900` | Segundos de espera máxima al reiniciar |
| `patch_linux_services_to_check` | `[sshd]` | Servicios systemd a comprobar tras el parcheo |
| `patch_windows_services_to_check` | `[Spooler]` | Servicios Windows a comprobar tras el parcheo |
| `patch_exclude_packages` | `[]` | Paquetes Linux a excluir del parcheo (apt/dnf) |

## Requisitos

- Linux: `apt` o `dnf`/`yum`. Para RedHat/CentOS, `needs-restarting` (paquete `yum-utils`/`dnf-utils`) para detectar con precisión si hace falta reiniciar.
- Windows: colección `ansible.windows` (módulo `win_updates`).
- Este role asume que `snapshot_precheck` ya se ejecutó antes en el mismo play — nunca ejecutarlo de forma aislada contra producción.
