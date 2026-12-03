# GreenLab - Forecast 2.0

Pipeline ELT de données météorologiques : Airbyte (ingestion) → PostgreSQL (stockage) → dbt (transformation, tests, documentation).

## Environnement

| Outil | Déploiement | Accès |
|---|---|---|
| PostgreSQL 17 | Docker Compose | `localhost:5432`, base `greenlab` |
| dbt Core + dbt-postgres | Docker Compose (à la demande) | `docker compose run --rm dbt <commande>` |
| Airbyte | `abctl` (Kubernetes local dans Docker) | http://localhost:8000 |
| SFTP | Docker Compose | `localhost:2222`, lu par Airbyte |

Airbyte ne prend plus en charge Docker Compose : `abctl` est la méthode officielle.

## Démarrage

```bash
cp .env.example .env
```

Définir les mots de passe dans `.env`, puis :

```bash
docker compose up -d --wait postgres
```

```bash
docker compose build dbt
```

```bash
docker compose run --rm dbt debug
```

```bash
abctl local install
```

```bash
abctl local credentials
```

## Connexion à PostgreSQL

| Depuis | Hôte | Port |
|---|---|---|
| Le Mac (client SQL) | `localhost` | 5432 |
| dbt (Docker Compose) | `postgres` | 5432 |
| Airbyte | `host.docker.internal` | 5432 |

Les identifiants sont dans `.env`, qui n'est pas versionné.

## Ingestion (étape 1)

| Source | Connecteur Airbyte | Tables RAW | Lignes attendues |
|---|---|---|---|
| InfoClimat (JSON) | File (HTTPS) | `raw.infoclimat` | 1 |
| Weather Underground Ichtegem | SFTP Bulk (CSV) | `raw.wu_ichtegem` | 1 906 |
| Weather Underground La Madeleine | SFTP Bulk (CSV) | `raw.wu_la_madeleine` | 1 915 |

- Destination : PostgreSQL, schéma `raw`.
- Mode : Full Refresh Overwrite (sources statiques, aucun doublon).
- Fréquence : quotidienne, à 6 h UTC.
- InfoClimat : une ligne JSON imbriquée, découpée ensuite par dbt.
- Weather Underground : 7 onglets par classeur, dont une ligne vide chacun. La date n'existe que dans le nom de l'onglet (JJMMAA). Le connecteur File fusionne les onglets et perd cette date : chaque onglet est donc exporté en CSV sans modifier les valeurs, et le nom du fichier est conservé dans `_ab_source_file_url`.

Placer les classeurs dans `data/sources/` (`wu_ichtegem.xlsx`, `wu_la_madeleine.xlsx`), puis :

```bash
docker compose run --rm extract
```

```bash
docker compose up -d sftp
```

```bash
python3 scripts/airbyte_setup.py
```

## Transformation (étape 2)

```bash
docker compose run --rm dbt build
```

| Couche | Schéma | Matérialisation | Rôle |
|---|---|---|---|
| Seeds | `seeds` | table | Métadonnées des stations amateurs, directions du vent |
| Staging | `staging` | vue | Typage, unités métriques, horodatage UTC, une vue par table RAW |
| Intermediate | `intermediate` | vue | Union des deux réseaux dans un format commun |
| Marts | `marts` | table | Schéma en étoile : `fct_weather_observations`, `dim_weather_stations`, `dim_date` |

Conversions Weather Underground : °F → °C, mph → km/h, inHg → hPa, in → mm, direction cardinale → degrés. Les heures locales (Europe/Paris, Europe/Brussels) sont converties en UTC.
