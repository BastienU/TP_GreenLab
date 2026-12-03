{#
    Les valeurs Weather Underground sont du texte : un nombre, une espace puis
    l'unité, par exemple « 56.8 °F ». L'espace insécable de l'Excel d'origine
    (chr(160)) est aussi acceptée.
#}
{% macro wu_number(value) -%}
    nullif(split_part(replace({{ value }}, chr(160), ' '), ' ', 1), '')::numeric
{%- endmacro %}

{% macro stage_weather_underground(table_name, station_id) %}
with source as (
    select * from {{ source('weather_underground', table_name) }}
),

-- Une ligne RAW par station : le JSON du classeur, une clé par onglet (JJMMAA),
-- chacune contenant la liste des relevés du jour.
readings as (
    select
        day.key as day_key,
        reading.value as reading,
        source._ab_source_file_url,
        source._airbyte_extracted_at
    from source,
        jsonb_each(source.data) as day,
        jsonb_array_elements(day.value) as reading
),

cleaned as (
    select
        '{{ station_id }}' as station_id,
        -- La date n'existe que dans le nom de l'onglet
        to_date(day_key, 'DDMMYY') as observation_date_local,
        (reading ->> 'Time')::time as observation_time_local,
        {{ wu_number("reading ->> 'Temperature'") }} as temperature_f,
        {{ wu_number("reading ->> 'Dew Point'") }} as dew_point_f,
        {{ wu_number("reading ->> 'Humidity'") }} as humidity_pct,
        nullif(reading ->> 'Wind', '') as wind_direction_label,
        {{ wu_number("reading ->> 'Speed'") }} as wind_speed_mph,
        {{ wu_number("reading ->> 'Gust'") }} as wind_gust_mph,
        {{ wu_number("reading ->> 'Pressure'") }} as pressure_inhg,
        {{ wu_number("reading ->> 'Precip. Rate.'") }} as precip_rate_in_h,
        {{ wu_number("reading ->> 'Precip. Accum.'") }} as precip_accum_in,
        {{ wu_number("reading ->> 'UV'") }} as uv_index,
        {{ wu_number("reading ->> 'Solar'") }} as solar_radiation_w_m2,
        _ab_source_file_url || '#' || day_key as source_file,
        _airbyte_extracted_at as extracted_at
    from readings
    where reading ->> 'Time' is not null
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
