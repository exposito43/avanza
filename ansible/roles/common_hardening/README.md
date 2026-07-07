# Role: common_hardening

## Función

Aplica un **subconjunto inicial** de controles de hardening alineados con CIS Benchmarks para Linux (no el benchmark completo, que es un documento extenso con licencia propia de CIS). Cubre:

| Control | Qué hace | Equivalente CIS |
|---|---|---|
| `ssh.yml` | `PermitRootLogin no`; `PasswordAuthentication` (con salvaguarda, ver abajo) | Sección 5.2.x — SSH Server Configuration |
| `password_policy.yml` | `PASS_MAX_DAYS` / `PASS_MIN_DAYS` / `PASS_WARN_AGE` en `/etc/login.defs` | Sección 5.4.1.x — Password Expiration |
| `file_permissions.yml` | Permisos/propietario de `/etc/passwd`, `/etc/group`, `/etc/shadow`, `/etc/gshadow` | Sección 6.1.x — System File Permissions |
| `kernel_hardening.yml` | Restringe core dumps (`limits.conf` + `sysctl fs.suid_dumpable`) | Sección 1.5.1 — Restrict Core Dumps |
| `banner.yml` | Banner legal en `/etc/issue` y `/etc/issue.net` | Sección 1.7.x — Warning Banners |

Este role **remedia exactamente lo que audita** `auditoria/linux/security_audit.sh` (PermitRootLogin, PasswordAuthentication) — la idea es que auditoría y remediación estén siempre alineadas, no que sean dos cosas independientes que puedan desincronizarse.

## ⚠️ Salvaguardas importantes

1. **`hardening_confirm_disable_password_auth` (por defecto `false`).** Aunque el valor deseado de `PasswordAuthentication` es `"no"` por buena práctica, la tarea que lo aplica **no se ejecuta** a menos que pongas esta variable a `true` explícitamente. Desactivar la autenticación por contraseña en un servidor donde el acceso por clave no esté ya verificado puede dejarte fuera del servidor sin forma de entrar. Verifica primero que tu clave SSH funciona antes de activar esto.
2. **`/etc/login.defs` solo afecta a cuentas nuevas**, no a las ya existentes. Aplicarlo a cuentas existentes requiere `chage` por usuario, fuera del alcance de esta primera versión.
3. Todos los cambios de `sshd_config` se validan con `sshd -T -f %s` antes de guardarse — si la validación falla, Ansible no aplica el cambio ni reinicia el servicio.
4. Este role **cambia estado real**. Debe usarse siempre precedido de `snapshot_precheck` y probado primero en staging (ver `playbooks/fase2_intermedio/hardening_cis.yml`).

## Uso

```yaml
- hosts: linux
  roles:
    - role: snapshot_precheck
    - role: common_hardening
```

Para simular sin aplicar nada: `ansible-playbook ... --check --diff` (modo nativo de Ansible, no necesita ningún flag propio del role).

## Variables

Ver `defaults/main.yml` para la lista completa con valores por defecto — todas sobreescribibles desde el inventario o `-e`.

## Requisitos

Colecciones `ansible.posix` (sysctl) y acceso `become` a los servidores Linux objetivo, con permisos suficientes para modificar `/etc/ssh/sshd_config`, `/etc/login.defs`, `/etc/security/limits.conf`, `/etc/sysctl.d/` y los ficheros de cuentas.
