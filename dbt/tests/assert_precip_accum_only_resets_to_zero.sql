-- Le cumul de pluie Weather Underground ne baisse jamais, sauf remise à zéro
-- quotidienne par la station.
with ordered as (
    select
        observation_id,
        station_id,
        observed_at,
        precip_accum_mm,
        lag(precip_accum_mm) over (partition by station_id order by observed_at) as previous_mm
    from {{ ref('fct_weather_observations') }}
    where precip_accum_mm is not null
)

select *
from ordered
where precip_accum_mm < previous_mm
  and precip_accum_mm <> 0
