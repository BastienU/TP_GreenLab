"""Découpe chaque classeur Weather Underground en un CSV par onglet.

Les valeurs ne sont pas modifiées. La date n'existe que dans le nom de l'onglet
(JJMMAA) : il devient le nom du fichier, qu'Airbyte conserve sur chaque ligne.
"""
import csv
from pathlib import Path

from openpyxl import load_workbook

SOURCES = Path("/data/sources")
OUTPUT = Path("/data/sftp")
STATIONS = {
    "ichtegem": "wu_ichtegem.xlsx",
    "la_madeleine": "wu_la_madeleine.xlsx",
}

for station, filename in STATIONS.items():
    folder = OUTPUT / station
    folder.mkdir(parents=True, exist_ok=True)
    workbook = load_workbook(SOURCES / filename, read_only=True, data_only=True)
    for sheet in workbook:
        target = folder / f"{sheet.title}.csv"
        with target.open("w", newline="", encoding="utf-8") as f:
            writer = csv.writer(f)
            count = 0
            for row in sheet.iter_rows(values_only=True):
                writer.writerow(["" if v is None else v for v in row])
                count += 1
        print(f"{station}/{target.name} : {count - 1} lignes")
