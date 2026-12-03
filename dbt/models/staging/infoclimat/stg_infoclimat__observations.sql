with source as (
    select * from {{ source('infoclimat', 'infoclimat') }}
),

readings as (
    select
        reading,
        source._airbyte_extracted_at as extracted_at
    from source
    cross join lateral jsonb_each(source.hourly) as stations (station_key, readings)
    cross join lateral jsonb_array_elements(stations.readings) as reading
    -- _params liste les mesures disponibles : ce n'est pas une station
    where stations.station_key <> '_params'
)

select
    reading ->> 'id_station' as station_id,
    (reading ->> 'dh_utc')::timestamp at time zone 'UTC' as observed_at,
    nullif(reading ->> 'temperature', '')::numeric as temperature_c,
    nullif(reading ->> 'point_de_rosee', '')::numeric as dew_point_c,
    nullif(reading ->> 'humidite', '')::numeric as humidity_pct,
    nullif(reading ->> 'vent_direction', '')::numeric as wind_direction_deg,
    nullif(reading ->> 'vent_moyen', '')::numeric as wind_speed_kmh,
    nullif(reading ->> 'vent_rafales', '')::numeric as wind_gust_kmh,
    nullif(reading ->> 'pression', '')::numeric as pressure_hpa,
    nullif(reading ->> 'pluie_1h', '')::numeric as precip_1h_mm,
    nullif(reading ->> 'pluie_3h', '')::numeric as precip_3h_mm,
    nullif(reading ->> 'visibilite', '')::numeric as visibility_m,
    nullif(reading ->> 'nebulosite', '')::numeric as cloud_cover_octas,
    nullif(reading ->> 'neige_au_sol', '')::numeric as snow_depth_cm,
    nullif(reading ->> 'temps_omm', '')::integer as present_weather_code,
    extracted_at
from readings
