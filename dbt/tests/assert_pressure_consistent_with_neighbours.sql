{{ config(severity='warn') }}

-- Cohérence régionale : les stations sont à moins de 70 km les unes des autres,
-- leur pression au niveau de la mer doit donc rester proche.
-- Signale les stations dont l'écart moyen à la médiane horaire dépasse 3 hPa.
-- En avertissement : un écart révèle un capteur mal étalonné, pas une erreur de chargement.
with hourly as (
    select
        date_trunc('hour', observed_at) as observed_hour,
        station_id,
        avg(pressure_hpa) as pressure_hpa
    from {{ ref('fct_weather_observations') }}
    where pressure_hpa is not null
    group by 1, 2
),

regional as (
    select
        observed_hour,
        percentile_cont(0.5) within group (order by pressure_hpa) as median_hpa
    from hourly
    group by 1
    having count(*) >= 4
)

select
    hourly.station_id,
    round(avg(hourly.pressure_hpa - regional.median_hpa)::numeric, 1) as mean_gap_hpa
from hourly
join regional using (observed_hour)
group by 1
having abs(avg(hourly.pressure_hpa - regional.median_hpa)) > 3
