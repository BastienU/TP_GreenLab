"""Configure Airbyte (sources, destination, connexions) et lance les synchronisations.

Usage :
    python3 scripts/airbyte_setup.py

Prérequis : docker compose up -d convert sftp (conversion Excel -> JSON par cron)

Relançable : les éléments déjà présents sont réutilisés.
Les secrets sont lus localement (abctl et .env) et ne sont jamais affichés.
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

API = "http://localhost:8000/api/public/v1"
ROOT = Path(__file__).resolve().parent.parent
BASE_URL = (
    "https://s3.eu-west-1.amazonaws.com/course.oc-static.com/projects/"
    "922_Data+Engineer/922_P8/"
)
DESTINATION = "GreenLab PostgreSQL"
# Anciennes sources (CSV) remplacées : supprimées avec leurs connexions.
OBSOLETE_SOURCES = ["weather_underground"]


def build_sources(env):
    """Sources Airbyte : (nom, configuration, flux). Un flux = une table RAW."""
    yield (
        "infoclimat",
        {
            "sourceType": "file",
            "dataset_name": "infoclimat",
            "format": "json",
            "url": BASE_URL + "Data_Source1_011024-071024.json",
            "provider": {"storage": "HTTPS", "user_agent": False},
        },
        ["infoclimat"],
    )

    # Le connecteur File fusionne les onglets Excel et perd la date, qui n'existe
    # que dans leur nom. Le service convert transforme donc chaque classeur en
    # JSON, une clé par onglet (date JJMMAA). Le fichier tient sur une ligne :
    # il est lu en JSONL, sans schéma (schemaless), dans une colonne « data ».
    stations = ["ichtegem", "la_madeleine"]
    yield (
        "weather_underground_json",
        {
            "sourceType": "sftp-bulk",
            "host": "host.docker.internal",
            "port": int(env["SFTP_PORT"]),
            "username": env["SFTP_USER"],
            "credentials": {"auth_type": "password", "password": env["SFTP_PASSWORD"]},
            "folder_path": "/wu",
            "streams": [
                {
                    "name": f"wu_{station}",
                    "globs": [f"**/wu_{station}.json"],
                    "validation_policy": "Emit Record",
                    "schemaless": True,
                    "format": {"filetype": "jsonl"},
                }
                for station in stations
            ],
        },
        [f"wu_{station}" for station in stations],
    )


def read_env():
    env = {}
    for line in (ROOT / ".env").read_text().splitlines():
        if "=" in line and not line.startswith("#"):
            key, value = line.split("=", 1)
            env[key.strip()] = value.strip()
    return env


def airbyte_credentials():
    out = subprocess.run(
        ["abctl", "local", "credentials"],
        capture_output=True,
        text=True,
        check=True,
        env={**os.environ, "DO_NOT_TRACK": "1"},
    )
    text = re.sub(r"\x1b\[[0-9;]*m", "", out.stdout + out.stderr)
    client_id = re.search(r"Client-Id:\s*(\S+)", text)
    secret = re.search(r"Client-Secret:\s*(\S+)", text)
    if not client_id or not secret:
        sys.exit("Identifiants Airbyte introuvables dans « abctl local credentials ».")
    return client_id.group(1), secret.group(1)


class Airbyte:
    def __init__(self):
        self.client_id, self.secret = airbyte_credentials()
        self.token, self.token_at = None, 0.0

    def _send(self, method, path, body=None, auth=True):
        headers = {"Content-Type": "application/json", "Accept": "application/json"}
        if auth:
            headers["Authorization"] = f"Bearer {self._token()}"
        req = urllib.request.Request(
            API + path,
            method=method,
            headers=headers,
            data=json.dumps(body).encode() if body is not None else None,
        )
        try:
            with urllib.request.urlopen(req, timeout=300) as res:
                return json.loads(res.read() or b"{}")
        except urllib.error.HTTPError as err:
            # Seule la réponse est affichée, jamais la requête (secrets).
            sys.exit(f"Erreur {err.code} sur {method} {path} : {err.read().decode()[:600]}")

    def _token(self):
        # Les jetons expirent vite : on les renouvelle toutes les 2 minutes.
        if time.time() - self.token_at > 120:
            res = self._send(
                "POST",
                "/applications/token",
                {
                    "client_id": self.client_id,
                    "client_secret": self.secret,
                    "grant-type": "client_credentials",
                },
                auth=False,
            )
            self.token, self.token_at = res["access_token"], time.time()
        return self.token

    def get(self, path):
        return self._send("GET", path)

    def post(self, path, body):
        return self._send("POST", path, body)

    def delete(self, path):
        return self._send("DELETE", path)

    def patch(self, path, body):
        return self._send("PATCH", path, body)

    def find_or_create(self, kind, id_key, match, body):
        existing = self.get(f"/{kind}?limit=100").get("data", [])
        for item in existing:
            if all(item.get(key) == value for key, value in match.items()):
                # Source ou destination existante : on applique la configuration
                # actuelle du script.
                if "configuration" in body and kind in ("sources", "destinations"):
                    self.patch(f"/{kind}/{item[id_key]}", {"configuration": body["configuration"]})
                return item[id_key], False
        return self.post(f"/{kind}", body)[id_key], True


def main():
    env = read_env()
    api = Airbyte()
    workspace = api.get("/workspaces")["data"][0]["workspaceId"]

    destination_id, _ = api.find_or_create(
        "destinations",
        "destinationId",
        {"name": DESTINATION},
        {
            "name": DESTINATION,
            "workspaceId": workspace,
            "configuration": {
                "destinationType": "postgres",
                "host": "host.docker.internal",
                "port": int(env["POSTGRES_PORT"]),
                "database": env["POSTGRES_DB"],
                "schema": "raw",
                "username": env["POSTGRES_USER"],
                "password": env["POSTGRES_PASSWORD"],
                "ssl_mode": {"mode": "disable"},
                "tunnel_method": {"tunnel_method": "NO_TUNNEL"},
                # Les vues dbt (staging, intermediate) dépendent des tables RAW :
                # sans CASCADE, Airbyte ne peut pas les remplacer. dbt build
                # recrée ensuite les vues supprimées.
                "drop_cascade": True,
            },
        },
    )
    print(f"Destination : {DESTINATION}")

    for source in api.get("/sources?limit=100").get("data", []):
        if source["name"] in OBSOLETE_SOURCES:
            api.delete(f"/sources/{source['sourceId']}")
            print(f"Ancienne source supprimée : {source['name']}")

    failures = []
    for index, (name, config, streams) in enumerate(build_sources(env)):
        source_id, _ = api.find_or_create(
            "sources",
            "sourceId",
            {"name": name},
            {"name": name, "workspaceId": workspace, "configuration": config},
        )
        connection_id, created = api.find_or_create(
            "connections",
            "connectionId",
            {"sourceId": source_id, "destinationId": destination_id},
            {
                "name": f"{name} -> raw",
                "sourceId": source_id,
                "destinationId": destination_id,
                "namespaceDefinition": "destination",
                "configurations": {
                    "streams": [
                        {"name": stream, "syncMode": "full_refresh_overwrite"}
                        for stream in streams
                    ]
                },
                # Tous les jours vers 6 h UTC, décalé de 3 min par connexion
                # pour limiter la mémoire utilisée en même temps.
                "schedule": {
                    "scheduleType": "cron",
                    "cronExpression": f"0 {index * 3} 6 * * ? UTC",
                },
            },
        )
        print(f"{name} : connexion {'créée' if created else 'existante'}, synchronisation...")

        job = api.post("/jobs", {"connectionId": connection_id, "jobType": "sync"})
        status, start = job["status"], time.time()
        while status in ("pending", "running", "incomplete"):
            if time.time() - start > 1800:
                status = "délai de 30 min dépassé"
                break
            time.sleep(10)
            job = api.get(f"/jobs/{job['jobId']}")
            status = job["status"]
        print(f"  -> {status}, {job.get('rowsSynced', '?')} ligne(s)")
        if status != "succeeded":
            failures.append(name)

    if failures:
        sys.exit("Échecs : " + ", ".join(failures))
    print("Terminé.")


if __name__ == "__main__":
    main()
