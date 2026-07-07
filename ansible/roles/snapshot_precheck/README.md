# Role: snapshot_precheck

## Función

Crea un snapshot de VMware de la VM indicada **antes** de que un playbook aplique cualquier cambio de estado. Es la implementación concreta del "snapshot previo obligatorio" del plan de mitigación de riesgos del proyecto Avanza: ningún playbook de `actualizaciones/` debe tocar una VM sin haber pasado por este role primero.

Si el snapshot falla, el role hace que el playbook se detenga (`assert`) — nunca continúa con el cambio real sin snapshot de seguridad.

## Uso

Incluir como primer role de cualquier playbook que modifique estado:

```yaml
- hosts: all
  roles:
    - role: snapshot_precheck
    - role: common_hardening   # o el role de cambio que corresponda
```

## Variables requeridas

| Variable | Descripción |
|---|---|
| `vcenter_hostname` | FQDN o IP del vCenter |
| `vcenter_username` | Cuenta de servicio de mínimo privilegio |
| `vcenter_password` | Contraseña — gestionar con Ansible Vault, nunca en texto plano |
| `snapshot_vm_name` | Nombre de la VM sobre la que crear el snapshot |

## Variables opcionales

| Variable | Por defecto | Descripción |
|---|---|---|
| `vcenter_validate_certs` | `true` | Verificar el certificado del vCenter (no desactivar salvo entorno de pruebas aislado) |

## Salida

Variable de hecho `snapshot_precheck_name` con el nombre del snapshot creado (incluye marca de tiempo), disponible para el resto del playbook — por ejemplo, para revertir automáticamente si un health-check posterior falla.

## Requisitos

Colección `community.vmware` instalada:

```
ansible-galaxy collection install -r requirements.yml
```
