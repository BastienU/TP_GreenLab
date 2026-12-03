{#
    Les valeurs Weather Underground sont du texte : un nombre, une espace
    insécable (chr(160)) puis l'unité, par exemple « 56.8 °F ».
#}
{% macro wu_number(column) -%}
    nullif(split_part({{ column }}, chr(160), 1), '')::numeric
{%- endmacro %}

{% macro stage_weather_underground(table_name, station_id) %}
with source as (
    select * from {{ source('weather_underground', table_name) }}
),

cleaned as (
    select
        '{{ station_id }}' as station_id,
        -- La date n'existe que dans le nom du fichier : /wu/<station>/JJMMAA.csv
        to_date(
            substring(_ab_source_file_url from '([0-9]{6})\.csv$'), 'DDMMYY'
        ) as observation_date_local,
        "Time"::time as observation_time_local,
        {{ wu_number('"Temperature"') }} as temperature_f,
        {{ wu_number('"Dew_Point"') }} as dew_point_f,
        {{ wu_number('"Humidity"') }} as humidity_pct,
        nullif("Wind", '') as wind_direction_label,
        {{ wu_number('"Speed"') }} as wind_speed_mph,
        {{ wu_number('"Gust"') }} as wind_gust_mph,
        {{ wu_number('"Pressure"') }} as pressure_inhg,
        {{ wu_number('"Precip__Rate_"') }} as precip_rate_in_h,
        {{ wu_number('"Precip__Accum_"') }} as precip_accum_in,
        {{ wu_number('"UV"') }} as uv_index,
        {{ wu_number('"Solar"') }} as solar_radiation_w_m2,
        _ab_source_file_url as source_file,
        _airbyte_extracted_at as extracted_at
    from source
    -- Chaque onglet contient une ligne entièrement vide
    where "Time" is not null
)

select
    cleaned.station_id,
    -- Heure locale de la station convertie en UTC
    (cleaned.observation_date_local + cleaned.observation_time_local)
        at time zone stations.timezone as observed_at,
    round((cleaned.temperature_f - 32) * 5 / 9, 1) as temperature_c,
    round((cleaned.dew_point_f - 32) * 5 / 9, 1) as dew_point_c,
    cleaned.humidity_pct,
    directions.degrees as wind_direction_deg,
    cleaned.wind_direction_label,
    round(cleaned.wind_speed_mph * 1.609344, 1) as wind_speed_kmh,
    round(cleaned.wind_gust_mph * 1.609344, 1) as wind_gust_kmh,
    round(cleaned.pressure_inhg * 33.8639, 1) as pressure_hpa,
    round(cleaned.precip_rate_in_h * 25.4, 2) as precip_rate_mm_h,
    round(cleaned.precip_accum_in * 25.4, 2) as precip_accum_mm,
    cleaned.uv_index,
    cleaned.solar_radiation_w_m2,
    cleaned.source_file,
    cleaned.extracted_at
from cleaned
inner join {{ ref('wu_stations') }} as stations
    on stations.station_id = cleaned.station_id
left join {{ ref('wind_directions') }} as directions
    on directions.label = cleaned.wind_direction_label
{% endmacro %}
