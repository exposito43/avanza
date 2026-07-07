#!/usr/bin/env python3
"""
analizar_tendencias.py -- Analisis de tendencias sobre los informes diarios de Avanza.

FUNCION:
    Lee los informes CSV generados por Get-DailyHealthCheck.ps1 y daily_healthcheck.sh
    (uno por dia, en reportes/windows/ y reportes/linux/) y detecta:
      - Incidencias recurrentes: mismo servidor + misma categoria en incidencia
        durante varios de los ultimos informes.
      - Tendencia de espacio en disco: si el % libre de una unidad/montaje baja
        de forma sostenida entre informes.
    Es de solo lectura: no se conecta a ningun servidor, solo analiza los CSV
    ya generados por los scripts de auditoria diaria.

USO:
    python analizar_tendencias.py --reportes ../reportes --dias 7 --umbral-recurrencia 2

PARAMETROS:
    --reportes            Carpeta raiz con subcarpetas windows/ y linux/ (por defecto
                           '../reportes', relativo a la ubicacion de este script).
    --dias                Cuantos informes recientes considerar por sistema operativo
                           (por defecto 7).
    --umbral-recurrencia  Numero minimo de veces que debe repetirse una incidencia
                           dentro de la ventana para marcarla como recurrente (por
                           defecto 2).

SALIDA:
    Tabla por consola: Servidor, Categoria, Tipo de tendencia, Detalle, Recomendacion.

REQUISITOS:
    Python 3.8+, sin dependencias externas.
"""
import argparse
import csv
import re
from collections import defaultdict
from pathlib import Path

PATRON_PORCENTAJE = re.compile(r"(\d+(?:\.\d+)?)\s*%")
PATRON_UNIDAD = re.compile(r"(?:Unidad|Montaje)\s+(\S+)")


def cargar_informes(carpeta_raiz: Path, dias: int):
    """Devuelve lista de (fecha, sistema_operativo, filas) con los `dias` informes
    mas recientes de cada subcarpeta (windows/linux)."""
    informes = []
    for os_nombre in ("windows", "linux"):
        carpeta = carpeta_raiz / os_nombre
        if not carpeta.is_dir():
            continue
        for fichero in sorted(carpeta.glob("*.csv"))[-dias:]:
            with fichero.open(newline="", encoding="utf-8") as f:
                filas = list(csv.DictReader(f))
            informes.append((fichero.stem, os_nombre, filas))
    return informes


def detectar_incidencias_recurrentes(informes, umbral):
    conteo = defaultdict(list)  # (servidor, categoria) -> [(fecha, detalle), ...]
    for fecha, _os_nombre, filas in informes:
        for fila in filas:
            if fila.get("Estado") == "INCIDENCIA":
                clave = (fila["Servidor"], fila["Categoria"])
                conteo[clave].append((fecha, fila.get("Detalle", "")))

    hallazgos = []
    for (servidor, categoria), apariciones in conteo.items():
        if len(apariciones) >= umbral:
            fechas = ", ".join(sorted(f for f, _ in apariciones))
            hallazgos.append({
                "Servidor": servidor,
                "Categoria": categoria,
                "Tendencia": "INCIDENCIA RECURRENTE",
                "Detalle": f"Incidencia en {len(apariciones)} informe(s): {fechas}",
                "Recomendacion": (
                    "No tratar como incidente puntual: revisar causa raiz "
                    "(configuracion, capacidad, hardware) en vez de resolver "
                    "solo el sintoma cada dia."
                ),
            })
    return hallazgos


def detectar_tendencia_disco(informes, caida_minima=5.0):
    series = defaultdict(list)  # (servidor, unidad) -> [(fecha, pct_libre), ...]

    for fecha, _os_nombre, filas in informes:
        for fila in filas:
            if fila.get("Categoria") != "Disco":
                continue
            detalle = fila.get("Detalle", "")
            m_pct = PATRON_PORCENTAJE.search(detalle)
            m_unidad = PATRON_UNIDAD.search(detalle)
            if not m_pct or not m_unidad:
                continue
            series[(fila["Servidor"], m_unidad.group(1))].append(
                (fecha, float(m_pct.group(1)))
            )

    hallazgos = []
    for (servidor, unidad), puntos in series.items():
        puntos.sort()
        if len(puntos) < 2:
            continue
        primero, ultimo = puntos[0][1], puntos[-1][1]
        caida = primero - ultimo
        if caida >= caida_minima:
            hallazgos.append({
                "Servidor": servidor,
                "Categoria": "Disco",
                "Tendencia": "ESPACIO EN DESCENSO",
                "Detalle": (
                    f"{unidad}: {primero:.1f}% libre -> {ultimo:.1f}% libre "
                    f"({puntos[0][0]} a {puntos[-1][0]})"
                ),
                "Recomendacion": (
                    "Planificar ampliacion o limpieza antes de llegar al umbral "
                    "critico: la caida ya es una tendencia sostenida, no un pico puntual."
                ),
            })
    return hallazgos


def main():
    parser = argparse.ArgumentParser(description="Analisis de tendencias - Avanza")
    parser.add_argument(
        "--reportes", type=Path,
        default=Path(__file__).parent / ".." / "reportes",
        help="Carpeta raiz con subcarpetas windows/ y linux/",
    )
    parser.add_argument("--dias", type=int, default=7,
                         help="Numero de informes recientes a considerar por sistema operativo")
    parser.add_argument("--umbral-recurrencia", type=int, default=2,
                         help="Veces minimas que debe repetirse una incidencia para marcarla")
    args = parser.parse_args()

    informes = cargar_informes(args.reportes, args.dias)
    if not informes:
        print(f"No se encontraron informes CSV en {args.reportes}/windows o /linux")
        return

    hallazgos = detectar_incidencias_recurrentes(informes, args.umbral_recurrencia)
    hallazgos += detectar_tendencia_disco(informes)

    if not hallazgos:
        print("Sin tendencias ni incidencias recurrentes detectadas en la ventana analizada.")
        return

    print(f"{'Servidor':<20}{'Categoria':<12}{'Tendencia':<24}Detalle")
    print("-" * 100)
    for h in hallazgos:
        print(f"{h['Servidor']:<20}{h['Categoria']:<12}{h['Tendencia']:<24}{h['Detalle']}")
        print(f"{'':<56}-> {h['Recomendacion']}")

    print(f"\nTotal de hallazgos: {len(hallazgos)}")


if __name__ == "__main__":
    main()
