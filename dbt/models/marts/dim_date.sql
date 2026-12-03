-- Un jour par ligne, sur toute la période couverte par les relevés (dates UTC)
with bounds as (
    select
        min(observed_at at time zone 'UTC')::date as first_day,
        max(observed_at at time zone 'UTC')::date as last_day
    from {{ ref('int_weather_observations') }}
),

days as (
    select day::date as date_day
    from bounds
    cross join lateral generate_series(bounds.first_day, bounds.last_day, interval '1 day') as day
)

select
    date_day,
    extract(year from date_day)::integer as year,
    extract(quarter from date_day)::integer as quarter,
    extract(month from date_day)::integer as month,
    extract(day from date_day)::integer as day_of_month,
    extract(isodow from date_day)::integer as day_of_week,
    extract(week from date_day)::integer as iso_week,
    extract(isodow from date_day) in (6, 7) as is_weekend
from days
