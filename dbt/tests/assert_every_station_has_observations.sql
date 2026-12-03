-- Chaque station de la dimension a au moins un relevé.
select stations.station_id
from {{ ref('dim_weather_stations') }} as stations
left join {{ ref('fct_weather_observations') }} as observations
    on observations.station_id = stations.station_id
where observations.station_id is null
