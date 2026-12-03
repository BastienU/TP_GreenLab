# GreenLab - Forecast 2.0

Pipeline ELT de données météorologiques : Airbyte (ingestion) → PostgreSQL (stockage) → dbt (transformation, tests, documentation).

## Environnement

| Outil | Déploiement | Accès |
|---|---|---|
| PostgreSQL 17 | Docker Compose | `localhost:5432`, base `greenlab` |
| dbt Core + dbt-postgres | Docker Compose (à la demande) | `docker compose run --rm dbt <commande>` |
| Airbyte | `abctl` (Kubernetes local dans Docker) | http://localhost:8000 |
| Conversion Excel → JSON | Docker Compose (cron, en continu) | `docker compose logs convert` |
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
| Weather Underground Ichtegem | SFTP Bulk (JSON) | `raw.wu_ichtegem` | 1 (1 899 relevés) |
| Weather Underground La Madeleine | SFTP Bulk (JSON) | `raw.wu_la_madeleine` | 1 (1 908 relevés) |

- Destination : PostgreSQL, schéma `raw`, option « Drop tables with CASCADE » : les vues dbt qui dépendent des tables RAW sont supprimées à chaque synchronisation, puis recréées par `dbt build`.
- Mode : Full Refresh Overwrite (sources statiques, aucun doublon).
- Fréquence : quotidienne, à 6 h UTC.
- InfoClimat : une ligne JSON imbriquée, découpée ensuite par dbt.
- Weather Underground : 7 onglets par classeur, dont une ligne vide chacun. La date n'existe que dans le nom de l'onglet (JJMMAA). Le connecteur File fusionne les onglets et perd cette date.

### Conversion automatique Excel → JSON

Le service `convert` transforme chaque classeur `data/sources/wu_*.xlsx` en `data/sftp/wu_*.json`, une clé par onglet :

```json
{"011024": [{"Time": "00:04:00", "Temperature": "56.8 °F", "...": "..."}], "021024": ["..."]}
```

- Aucune conversion manuelle : le conteneur convertit au démarrage, puis **cron** relance la conversion chaque jour à 5 h 45 UTC, avant la synchronisation Airbyte de 6 h (`docker/convert/crontab`).
- Seuls les classeurs nouveaux ou modifiés sont reconvertis. Le fichier est écrit puis renommé, pour qu'Airbyte ne lise jamais un JSON incomplet.
- Le résultat est identique aux fichiers JSON Weather Underground fournis pour le projet. Les lignes vides sont retirées.
- Airbyte lit chaque JSON comme un seul enregistrement, sans schéma : une ligne RAW par station, dans la colonne `data`. dbt déplie ensuite les jours et les relevés.

Placer les classeurs dans `data/sources/` (`wu_ichtegem.xlsx`, `wu_la_madeleine.xlsx`), puis :

```bash
docker compose up -d --build convert sftp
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

## Optimisation et intégrité (étape 3)

Les tables `marts` ont un contrat dbt appliqué (`models/marts/_marts.yml`) : types, clés et contraintes sont créés dans PostgreSQL, et `dbt build` échoue si les données ne les respectent pas.

| Table | Clé primaire | Clés étrangères | Index supplémentaires |
|---|---|---|---|
| `fct_weather_observations` | `observation_id` | `station_id` → `dim_weather_stations`, `date_day` → `dim_date` | unique `(station_id, observed_at)`, `date_day` |
| `dim_weather_stations` | `station_id` | | |
| `dim_date` | `date_day` | | |

- Contraintes `not null` sur les clés, et contrôles de plage sur les mesures (humidité 0–100 %, direction 0–360°, pression 850–1 100 hPa, précipitations ≥ 0…).
- Pas d'index sur les dimensions en dehors de la clé primaire : elles ne comptent que 6 et 8 lignes.
- Plans d'exécution des requêtes types :

```bash
docker exec -i greenlab-postgres psql -U greenlab -d greenlab < scripts/performance.sql
```

## Tests et documentation (étape 4)

```bash
docker compose run --rm dbt build
```

`dbt build` construit chaque modèle puis lance ses tests : un test en échec bloque les modèles qui en dépendent.

| Type | Où | Exemples |
|---|---|---|
| Standards | fichiers `_*.yml` | `unique`, `not_null`, `relationships`, `accepted_values` sur les clés et valeurs critiques |
| Générique maison | `tests/generic/value_between.sql` | plages plausibles (température, humidité, pression…) |
| Métier | `tests/assert_*.sql` | point de rosée ≤ température, rafale ≥ vent moyen, cumul de pluie, complétude RAW → faits, stations sans relevé, pression entre stations voisines |

Le test de pression est en avertissement : il signale qu'Ichtegem mesure environ 6,7 hPa de moins que la médiane régionale, avec un écart constant (capteur probablement non ramené au niveau de la mer). La valeur est conservée telle quelle.

Documentation et lineage :

```bash
docker compose run --rm dbt docs generate
```

```bash
docker compose run --rm -p 127.0.0.1:8080:8080 dbt docs serve --host 0.0.0.0 --port 8080 --no-browser
```

Puis ouvrir http://localhost:8080.

## AWS (étape 5)

Recherches sur le déploiement de la plateforme sur AWS (RDS, ECS, sauvegardes, CloudWatch) : [docs/aws.md](docs/aws.md).
