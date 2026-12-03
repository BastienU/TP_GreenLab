-- Index :
--   (station_id, observed_at) unique : une mesure par station et par instant ;
--     sert aussi aux filtres par station et période, et à la clé étrangère station_id.
--   date_day : jointure avec dim_date et agrégations par jour.
{{
    config(
        indexes=[
            {'columns': ['station_id', 'observed_at'], 'unique': true},
            {'columns': ['date_day']},
        ]
    )
}}

-- Table de faits : un relevé par station et par horodatage (UTC)
select
    observations.observation_id,
    observations.station_id,
    (observations.observed_at at time zone 'UTC')::date as date_day,
    observations.observed_at,
    observations.temperature_c,
    observations.dew_point_c,
    observations.humidity_pct,
    observations.wind_direction_deg,
    observations.wind_speed_kmh,
    observations.wind_gust_kmh,
    observations.pressure_hpa,
    observations.precip_1h_mm,
    observations.precip_3h_mm,
    observations.precip_rate_mm_h,
    observations.precip_accum_mm,
    observations.visibility_m,
    observations.cloud_cover_octas,
    observations.snow_depth_cm,
    observations.present_weather_code,
    observations.uv_index,
    observations.solar_radiation_w_m2,
    observations.extracted_at
from {{ ref('int_weather_observations') }} as observations
