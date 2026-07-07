#!/usr/bin/env bash
#
# bootstrap.sh -- Configuracion inicial de HashiCorp Vault para el proyecto Avanza
#
# FUNCION:
#   Habilita el motor de secretos KV v2 en 'secret/', carga las politicas de
#   ../policies/, y habilita el SSH Secrets Engine para firmar claves de
#   corta duracion. NO escribe los secretos reales (usuario/contrasena) -
#   eso se hace aparte, manualmente o via un proceso de rotacion, nunca
#   commiteado en este repositorio.
#
# USO:
#   export VAULT_ADDR="https://vault.midominio.local:8200"
#   export VAULT_TOKEN="..."   # token de administracion, solo para este bootstrap inicial
#   ./bootstrap.sh
#
# REQUISITOS:
#   CLI de Vault instalado y autenticado con permisos suficientes
#   (habilitar secrets engines y escribir politicas).

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

if ! command -v vault >/dev/null 2>&1; then
    echo "Error: no se encuentra el CLI de 'vault' en el PATH." >&2
    exit 1
fi

if [[ -z "${VAULT_ADDR:-}" ]]; then
    echo "Error: define VAULT_ADDR antes de ejecutar este script." >&2
    exit 1
fi

echo "Habilitando motor KV v2 en secret/ (si no existe ya)..."
vault secrets enable -path=secret -version=2 kv 2>/dev/null || echo "  ya estaba habilitado, se continua"

echo "Cargando politicas desde $SCRIPT_DIR/../policies/..."
for policy_file in "$SCRIPT_DIR"/../policies/*.hcl; do
    name=$(basename "$policy_file" .hcl)
    vault policy write "$name" "$policy_file"
    echo "  politica '$name' cargada"
done

echo "Habilitando SSH Secrets Engine (firma de claves de corta duracion)..."
vault secrets enable -path=ssh-client-signer ssh 2>/dev/null || echo "  ya estaba habilitado, se continua"
vault write ssh-client-signer/config/ca generate_signing_key=true 2>/dev/null || echo "  CA ya generada, se continua"

cat <<'EOF'

Bootstrap completado. Pendiente (deliberadamente fuera de este script):
  1. Escribir los secretos reales:
       vault kv put secret/avanza/vcenter username=... password=...
       vault kv put secret/avanza/ad-join username=... password=...
  2. Asociar las politicas a un metodo de autenticacion para Ansible/Terraform
     (se recomienda AppRole, no tokens root ni de larga duracion).
EOF
