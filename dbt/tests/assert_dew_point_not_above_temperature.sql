-- Règle physique : le point de rosée ne dépasse pas la température de l'air.
-- Tolérance de 0,5 °C pour les arrondis des conversions °F → °C.
select observation_id, station_id, observed_at, temperature_c, dew_point_c
from {{ ref('fct_weather_observations') }}
where dew_point_c > temperature_c + 0.5
