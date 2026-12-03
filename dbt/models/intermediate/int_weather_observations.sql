-- Relevés des deux réseaux unifiés : mêmes colonnes, mêmes unités, horodatage UTC.
-- Une mesure absente d'un réseau vaut null.
with infoclimat as (
    select
        station_id,
        observed_at,
        'InfoClimat' as network,
        temperature_c,
        dew_point_c,
        humidity_pct,
        wind_direction_deg,
        wind_speed_kmh,
        wind_gust_kmh,
        pressure_hpa,
        precip_1h_mm,
        precip_3h_mm,
        cast(null as numeric) as precip_rate_mm_h,
        cast(null as numeric) as precip_accum_mm,
        visibility_m,
        cloud_cover_octas,
        snow_depth_cm,
        present_weather_code,
        cast(null as numeric) as uv_index,
        cast(null as numeric) as solar_radiation_w_m2,
        extracted_at
    from {{ ref('stg_infoclimat__observations') }}
),

weather_underground as (
    {% for model in ['stg_weather_underground__ichtegem', 'stg_weather_underground__la_madeleine'] %}
    select
        station_id,
        observed_at,
        'Weather Underground' as network,
        temperature_c,
        dew_point_c,
        humidity_pct,
        wind_direction_deg,
        wind_speed_kmh,
        wind_gust_kmh,
        pressure_hpa,
        cast(null as numeric) as precip_1h_mm,
        cast(null as numeric) as precip_3h_mm,
        precip_rate_mm_h,
        precip_accum_mm,
        cast(null as numeric) as visibility_m,
        cast(null as numeric) as cloud_cover_octas,
        cast(null as numeric) as snow_depth_cm,
        cast(null as integer) as present_weather_code,
        uv_index,
        solar_radiation_w_m2,
        extracted_at
    from {{ ref(model) }}
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
),

unioned as (
    select * from infoclimat
    union all
    select * from weather_underground
)

select
    md5(station_id || '|' || observed_at::text) as observation_id,
    *
from unioned
