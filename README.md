# GreenLab - Forecast 2.0

Pipeline ELT de données météorologiques : Airbyte (ingestion) → PostgreSQL (stockage) → dbt (transformation, tests, documentation).

## Environnement

| Outil | Déploiement | Accès |
|---|---|---|
| PostgreSQL 17 | Docker Compose | `localhost:5432`, base `greenlab` |
| dbt Core + dbt-postgres | Docker Compose (à la demande) | `docker compose run --rm dbt <commande>` |
| Airbyte | `abctl` (Kubernetes local dans Docker) | http://localhost:8000 |

Airbyte ne prend plus en charge Docker Compose : `abctl` est la méthode officielle.

## Démarrage

```bash
cp .env.example .env
```

Définir un mot de passe dans `.env`, puis :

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
