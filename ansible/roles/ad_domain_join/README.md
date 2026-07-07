# Role: ad_domain_join

## Función

Une un servidor Windows a un dominio Active Directory usando `ansible.windows.win_domain_membership`. Es idempotente: si el servidor ya pertenece a ese dominio, no vuelve a ejecutar la unión — solo actúa cuando hace falta un cambio real. Reinicia automáticamente el servidor si la unión al dominio lo requiere (comportamiento estándar de Windows tras un domain join).

## Uso

```yaml
- hosts: windows
  roles:
    - role: snapshot_precheck
      vars:
        snapshot_vm_name: "{{ inventory_hostname }}"
    - role: ad_domain_join
      vars:
        ad_domain_name: "midominio.local"
        ad_domain_admin_user: "svc-avanza-join@midominio.local"
        ad_domain_admin_password: "{{ vault_ad_join_password }}"
        ad_domain_join_ou_path: "OU=Servidores,OU=DataCenter,DC=midominio,DC=local"
```

## Variables requeridas

| Variable | Descripción |
|---|---|
| `ad_domain_name` | Nombre DNS del dominio (ej. `midominio.local`) |
| `ad_domain_admin_user` | Cuenta con permiso para unir equipos al dominio (mínimo privilegio: delegar solo "Join a computer to the domain" en la OU destino, no usar Domain Admin) |
| `ad_domain_admin_password` | Contraseña — gestionar con Ansible Vault, nunca en texto plano |

## Variables opcionales

| Variable | Por defecto | Descripción |
|---|---|---|
| `ad_domain_join_ou_path` | *(sin definir)* | OU destino en formato Distinguished Name. Si no se define, el equipo cae en la OU "Computers" por defecto de AD |
| `ad_domain_join_reboot` | `true` | Reiniciar automáticamente si la unión al dominio lo requiere |

## Requisitos

- Colección `ansible.windows` instalada.
- WinRM accesible en el servidor destino (ver estrategia de conectividad del proyecto).
- Cuenta de servicio con delegación de **mínimo privilegio** en AD para unir equipos — nunca usar una cuenta de Administrador de dominio para esta tarea rutinaria.
