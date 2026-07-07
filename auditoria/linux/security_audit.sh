#!/usr/bin/env bash
#
# security_audit.sh -- Auditoria inicial de seguridad SSH y cuentas root
# Proyecto Avanza / Fase 1
#
# FUNCION:
#   Script de SOLO LECTURA. Comprueba en cada servidor Linux, via SSH:
#   configuracion de sshd (PermitRootLogin, PasswordAuthentication), cuentas
#   con UID 0 aparte de root, y cuentas con contrasena vacia. No modifica nada.
#
# USO:
#   ./security_audit.sh -f servers.txt [-o reporte.csv]
#
# PARAMETROS:
#   -f  Fichero con un servidor por linea. Obligatorio.
#   -o  Ruta de salida en CSV (opcional).
#
# SALIDA:
#   Servidor,Categoria,Estado,Detalle,Recomendacion
#
# REQUISITOS:
#   Acceso SSH por clave a un usuario de auditoria con permiso (via sudo
#   restringido a comandos concretos) de lectura sobre /etc/ssh/sshd_config
#   y /etc/shadow.

set -euo pipefail

OUTPUT=""
while getopts "f:o:" opt; do
    case $opt in
        f) SERVER_FILE="$OPTARG" ;;
        o) OUTPUT="$OPTARG" ;;
        *) echo "Uso: $0 -f servers.txt [-o salida.csv]" >&2; exit 1 ;;
    esac
done

if [[ -z "${SERVER_FILE:-}" || ! -f "$SERVER_FILE" ]]; then
    echo "Error: indica un fichero de servidores valido con -f" >&2
    exit 1
fi

REPORT_FILE=$(mktemp)
echo "Servidor,Categoria,Estado,Detalle,Recomendacion" > "$REPORT_FILE"

add_finding() {
    local server="$1" categoria="$2" estado="$3"
    local detalle="${4//,/;}" recomendacion="${5//,/;}"
    echo "$server,$categoria,$estado,\"$detalle\",\"$recomendacion\"" >> "$REPORT_FILE"
}

while IFS= read -r server; do
    [[ -z "$server" ]] && continue

    if ! ssh -o BatchMode=yes -o ConnectTimeout=5 "$server" "true" 2>/dev/null; then
        add_finding "$server" "Conectividad" "INCIDENCIA" "Sin acceso SSH" \
            "Verificar que el host esta encendido, sshd activo y la clave de auditoria autorizada."
        continue
    fi
    add_finding "$server" "Conectividad" "OK" "Acceso SSH correcto" "-"

    # PermitRootLogin
    permit_root=$(ssh "$server" "sudo grep -Ei '^\s*PermitRootLogin' /etc/ssh/sshd_config 2>/dev/null | tail -1 | awk '{print \$2}'" || echo "")
    permit_root=${permit_root:-"prohibit-password (valor por defecto)"}
    if [[ "$permit_root" == "yes" ]]; then
        add_finding "$server" "SSH" "INCIDENCIA" "PermitRootLogin = yes" \
            "Cambiar a 'no' o 'prohibit-password' en sshd_config y reiniciar sshd; el acceso root directo por SSH es un riesgo evitable."
    else
        add_finding "$server" "SSH" "OK" "PermitRootLogin = $permit_root" "-"
    fi

    # PasswordAuthentication
    pass_auth=$(ssh "$server" "sudo grep -Ei '^\s*PasswordAuthentication' /etc/ssh/sshd_config 2>/dev/null | tail -1 | awk '{print \$2}'" || echo "")
    pass_auth=${pass_auth:-"yes (valor por defecto de OpenSSH)"}
    if [[ "$pass_auth" == "yes" ]]; then
        add_finding "$server" "SSH" "INCIDENCIA" "PasswordAuthentication = yes" \
            "Migrar a autenticacion por clave y desactivar contrasena en sshd_config; reduce la superficie de ataque por fuerza bruta."
    else
        add_finding "$server" "SSH" "OK" "PasswordAuthentication = $pass_auth" "-"
    fi

    # Cuentas con UID 0 aparte de root
    extra_root=$(ssh "$server" "awk -F: '(\$3 == 0 && \$1 != \"root\") {print \$1}' /etc/passwd" || echo "")
    if [[ -n "$extra_root" ]]; then
        add_finding "$server" "Cuentas" "INCIDENCIA" "Cuenta(s) con UID 0 ademas de root: $extra_root" \
            "Investigar de inmediato: cualquier cuenta con UID 0 tiene privilegios de root completos; confirmar si es intencional o revertirlo."
    else
        add_finding "$server" "Cuentas" "OK" "Ninguna cuenta adicional con UID 0" "-"
    fi

    # Cuentas con contrasena vacia
    empty_pass=$(ssh "$server" "sudo awk -F: '(\$2 == \"\") {print \$1}' /etc/shadow 2>/dev/null" || echo "")
    if [[ -n "$empty_pass" ]]; then
        add_finding "$server" "Cuentas" "INCIDENCIA" "Cuenta(s) con contrasena vacia: $empty_pass" \
            "Bloquear la cuenta o forzar contrasena de inmediato ('passwd -l usuario'); el acceso sin contrasena es una vulnerabilidad critica."
    else
        add_finding "$server" "Cuentas" "OK" "Ninguna cuenta con contrasena vacia" "-"
    fi

done < "$SERVER_FILE"

INCIDENTS=$(grep -c "INCIDENCIA" "$REPORT_FILE" || true)
TOTAL=$(($(wc -l < "$REPORT_FILE") - 1))

echo ""
echo "Resumen: $INCIDENTS incidencia(s) de $TOTAL comprobaciones totales."
echo ""
column -t -s',' "$REPORT_FILE"

if [[ -n "$OUTPUT" ]]; then
    cp "$REPORT_FILE" "$OUTPUT"
    echo "Informe CSV guardado en: $OUTPUT"
fi

rm -f "$REPORT_FILE"
