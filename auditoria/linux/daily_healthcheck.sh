#!/usr/bin/env bash
#
# daily_healthcheck.sh — Auditoria diaria de servidores Linux
# Proyecto Avanza / bloque "Dia a Dia"
#
# FUNCION:
#   Script de SOLO LECTURA (no modifica nada). Pensado para ejecutarse al inicio de
#   turno contra la lista de servidores Linux del Data Center, via SSH. Comprueba:
#   conectividad, espacio en disco, estado de servicios criticos (systemd), errores
#   recientes en journalctl y carga del sistema. Cada incidencia incluye una
#   recomendacion de accion, no solo el problema detectado.
#
# USO:
#   ./daily_healthcheck.sh -f servers.txt [-s "sshd,cron,rsyslog"] [-o reporte.csv] [-r reportes/linux]
#
# PARAMETROS:
#   -f  Fichero con un servidor (host o IP) por linea. Obligatorio.
#   -s  Lista de servicios systemd a comprobar, separados por coma.
#       Por defecto: sshd,cron,rsyslog
#   -o  Ruta de salida en CSV adicional para lectura humana (opcional).
#   -r  Carpeta donde se guarda automaticamente un CSV con fecha del dia (YYYY-MM-DD.csv),
#       usado por analizar_tendencias.py. Por defecto '../../reportes/linux' (relativo
#       a la ubicacion del script).
#
# SALIDA:
#   Columnas: Servidor,Categoria,Estado,Detalle,Recomendacion (Estado: OK/INCIDENCIA)
#
# REQUISITOS:
#   - Acceso SSH por clave (sin contrasena) desde este equipo a un usuario de
#     auditoria dedicado en cada servidor (no root).
#   - 'bc' instalado localmente (comparacion de carga del sistema).

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

SERVICES="sshd,cron,rsyslog"
DISK_THRESHOLD=15
LOG_HOURS=24
OUTPUT=""
REPORT_DIR="$SCRIPT_DIR/../../reportes/linux"

while getopts "f:s:o:r:" opt; do
    case $opt in
        f) SERVER_FILE="$OPTARG" ;;
        s) SERVICES="$OPTARG" ;;
        o) OUTPUT="$OPTARG" ;;
        r) REPORT_DIR="$OPTARG" ;;
        *) echo "Uso: $0 -f servers.txt [-s servicios] [-o salida.csv] [-r reportes/linux]" >&2; exit 1 ;;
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

IFS=',' read -ra SERVICE_ARRAY <<< "$SERVICES"

while IFS= read -r server; do
    [[ -z "$server" ]] && continue

    # La conectividad se valida directamente con SSH (no con ping) porque es el
    # acceso real que van a necesitar el resto de comprobaciones.
    if ! ssh -o BatchMode=yes -o ConnectTimeout=5 "$server" "true" 2>/dev/null; then
        add_finding "$server" "Conectividad" "INCIDENCIA" "Sin acceso SSH" \
            "Verificar que el host esta encendido, sshd activo y la clave de auditoria autorizada."
        continue
    fi
    add_finding "$server" "Conectividad" "OK" "Acceso SSH correcto" "-"

    # Espacio en disco (excluye sistemas de fichero temporales)
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        pct=$(awk '{print $1}' <<< "$line" | tr -d '%')
        mount=$(awk '{print $2}' <<< "$line")
        free=$((100 - pct))
        if (( free < DISK_THRESHOLD )); then
            add_finding "$server" "Disco" "INCIDENCIA" "Montaje $mount con ${free}% libre" \
                "Revisar logs y ficheros temporales en $mount; valorar ampliar el volumen si la tendencia es sostenida."
        else
            add_finding "$server" "Disco" "OK" "Montaje $mount con ${free}% libre" "-"
        fi
    done < <(ssh "$server" "df -h --output=pcent,target -x tmpfs -x devtmpfs | tail -n +2")

    # Servicios criticos
    for svc in "${SERVICE_ARRAY[@]}"; do
        if ssh "$server" "systemctl is-active --quiet '$svc'" 2>/dev/null; then
            add_finding "$server" "Servicio" "OK" "$svc activo" "-"
        else
            add_finding "$server" "Servicio" "INCIDENCIA" "$svc inactivo o no encontrado" \
                "Comprobar con 'systemctl status $svc' y revisar journalctl antes de reiniciar en caliente."
        fi
    done

    # Errores recientes en journalctl
    error_count=$(ssh "$server" "journalctl -p err --since '-${LOG_HOURS} hours' --no-pager 2>/dev/null | wc -l" || echo "0")
    if (( error_count > 0 )); then
        add_finding "$server" "Logs" "INCIDENCIA" "$error_count errores en las ultimas ${LOG_HOURS}h" \
            "Ejecutar 'journalctl -p err --since -${LOG_HOURS}hours' para identificar el origen antes de escalar."
    else
        add_finding "$server" "Logs" "OK" "Sin errores en las ultimas ${LOG_HOURS}h" "-"
    fi

    # Carga del sistema relativa al numero de nucleos
    load=$(ssh "$server" "cut -d ' ' -f1 /proc/loadavg")
    cores=$(ssh "$server" "nproc")
    if (( $(echo "$load > $cores" | bc -l) )); then
        add_finding "$server" "Rendimiento" "INCIDENCIA" "Carga $load con $cores nucleos" \
            "Identificar procesos con mayor consumo ('top'/'htop') y valorar si es puntual o sostenido."
    else
        add_finding "$server" "Rendimiento" "OK" "Carga $load con $cores nucleos" "-"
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

# Guarda siempre un CSV con fecha del dia, para que analizar_tendencias.py pueda
# comparar varios informes y detectar incidencias recurrentes.
mkdir -p "$REPORT_DIR"
DATED_COPY="$REPORT_DIR/$(date +%F).csv"
cp "$REPORT_FILE" "$DATED_COPY"
echo "Informe CSV guardado en: $DATED_COPY"

rm -f "$REPORT_FILE"
