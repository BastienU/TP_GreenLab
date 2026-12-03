-- Règle physique : la rafale est au moins égale au vent moyen.
select observation_id, station_id, observed_at, wind_speed_kmh, wind_gust_kmh
from {{ ref('fct_weather_observations') }}
where wind_gust_kmh < wind_speed_kmh
