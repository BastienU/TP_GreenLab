select
    station_id,
    station_name,
    network,
    station_type,
    city,
    country,
    latitude,
    longitude,
    elevation_m,
    timezone,
    hardware,
    software,
    license,
    license_url,
    metadata_url
from {{ ref('int_weather_stations') }}
