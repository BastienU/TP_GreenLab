{% docs __overview__ %}
# GreenLab - Forecast 2.0

Pipeline ELT des données météo des Hauts-de-France et de Belgique.

| Couche | Schéma | Rôle |
|---|---|---|
| Sources | `raw` | Tables chargées par Airbyte, sans transformation |
| Seeds | `seeds` | Métadonnées des stations amateurs, directions du vent |
| Staging | `staging` | Typage, unités métriques, horodatage UTC |
| Intermediate | `intermediate` | Union des réseaux InfoClimat et Weather Underground |
| Marts | `marts` | Schéma en étoile : `fct_weather_observations`, `dim_weather_stations`, `dim_date` |

## Qualité des données

- Tests standards : unicité, valeurs non nulles, relations, valeurs acceptées.
- Test générique `value_between` : plages plausibles des mesures.
- Tests métier (dossier `tests/`) : point de rosée ≤ température, rafale ≥ vent moyen,
  cumul de pluie qui ne baisse qu'à la remise à zéro, complétude RAW → faits,
  cohérence de la pression entre stations voisines (avertissement).
- Contrats sur les tables marts : clés primaires, clés étrangères et contrôles de plage dans PostgreSQL.

Consultez le graphe de lineage (bouton en bas à droite) pour suivre chaque table depuis sa source.
{% enddocs %}
