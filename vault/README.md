# Gestión de secretos — HashiCorp Vault

## Función

Sustituye las credenciales en texto plano (variables Ansible, `terraform.tfvars`) por secretos gestionados en Vault. Este directorio **no despliega Vault** (eso es infraestructura aparte) — asume que ya existe un servidor Vault accesible y aporta:

- **`policies/`**: políticas de mínimo privilegio para que Ansible/Terraform solo puedan *leer* exactamente los secretos que necesitan, nada más.
- **`setup/bootstrap.sh`**: habilita el motor de secretos KV v2, carga las políticas, y habilita el SSH Secrets Engine (para firmar claves SSH de corta duración en vez de usar claves estáticas — ver arquitectura inicial del proyecto).

## Políticas incluidas

| Política | Qué permite |
|---|---|
| `avanza-vcenter-ro.hcl` | Leer (no escribir) las credenciales de la cuenta de servicio de vCenter |
| `avanza-ad-join.hcl` | Leer las credenciales de la cuenta de unión a dominio AD |
| `avanza-ssh-signer.hcl` | Firmar claves SSH públicas de corta duración para el nodo de control |

## Uso

```bash
export VAULT_ADDR="https://vault.midominio.local:8200"
export VAULT_TOKEN="..."   # token de administración, solo para este bootstrap inicial
./setup/bootstrap.sh
```

El script **no escribe los secretos reales** (usuario/contraseña) — eso se hace aparte, manualmente o vía un proceso de rotación, nunca commiteado en este repositorio. El bootstrap solo prepara la estructura (motor de secretos + políticas + SSH signer).

## Cómo lo consumen Ansible y Terraform

- **Ansible**: ver `ansible/inventories/production/group_vars/all/secrets.yml.example` — usa la colección `community.hashi_vault` para leer los secretos en tiempo de ejecución en vez de tenerlos en texto plano en el inventario.
- **Terraform**: ver `terraform/environments/dev/vault_integration.tf.example` — usa el provider `hashicorp/vault` y el data source `vault_kv_secret_v2` en vez de `terraform.tfvars`.

## Requisitos

- Un servidor Vault ya desplegado y accesible desde el nodo de control.
- CLI de `vault` instalado para ejecutar `bootstrap.sh`.
- Recomendado: autenticación vía AppRole para Ansible/Terraform (no tokens root ni tokens de larga duración).
