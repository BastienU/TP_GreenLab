"""Convertit chaque classeur Weather Underground (Excel) en JSON.

Format produit, identique aux fichiers JSON fournis pour le projet :
    {"011024": [{"Time": "00:04:00", "Temperature": "56.8 °F", ...}, ...], ...}
Une clé par onglet : son nom porte la date (JJMMAA), qui n'existe nulle part
ailleurs. Les lignes vides sont retirées. Seule retouche des valeurs, comme
dans les fichiers fournis : l'espace insécable entre le nombre et l'unité
devient une espace normale (« 56.8 °F »).

Le JSON est écrit sur une seule ligne : Airbyte le lit comme un seul
enregistrement (format JSONL), ce qui donne une ligne RAW par station.

Seuls les classeurs nouveaux ou modifiés depuis la dernière conversion sont
traités. Lancé par cron (voir crontab) : aucune conversion manuelle.
"""
import datetime
import json
import os
import sys
from pathlib import Path

from openpyxl import load_workbook

SOURCES = Path(os.environ.get("SOURCES_DIR", "/data/sources"))
OUTPUT = Path(os.environ.get("OUTPUT_DIR", "/data/sftp"))


def cell(value):
    if isinstance(value, (datetime.time, datetime.datetime)):
        return value.strftime("%H:%M:%S")
    if isinstance(value, float) and value.is_integer():
        return int(value)
    if isinstance(value, str):
        return value.replace("\xa0", " ")
    return value


def convert(workbook_path):
    workbook = load_workbook(workbook_path, read_only=True, data_only=True)
    days = {}
    for sheet in workbook:
        rows = sheet.iter_rows(values_only=True)
        header = next(rows)
        days[sheet.title] = [
            {name: cell(value) for name, value in zip(header, row)}
            for row in rows
            if any(value is not None for value in row)
        ]
    workbook.close()
    return days


def main():
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    workbooks = sorted(SOURCES.glob("wu_*.xlsx"))
    if not workbooks:
        print(f"{now} aucun classeur wu_*.xlsx dans {SOURCES}")
    for workbook_path in workbooks:
        target = OUTPUT / f"{workbook_path.stem}.json"
        if target.exists() and target.stat().st_mtime >= workbook_path.stat().st_mtime:
            print(f"{now} {target.name} : à jour")
            continue
        days = convert(workbook_path)
        # Écriture dans un fichier temporaire puis renommage : Airbyte ne lit
        # jamais un fichier à moitié écrit.
        temporary = target.with_suffix(".tmp")
        temporary.write_text(json.dumps(days, ensure_ascii=False) + "\n", encoding="utf-8")
        temporary.replace(target)
        total = sum(len(rows) for rows in days.values())
        print(f"{now} {target.name} : {len(days)} jours, {total} relevés")


if __name__ == "__main__":
    sys.exit(main())
