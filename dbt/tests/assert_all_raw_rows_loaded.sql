-- Complétude : chaque relevé non vide des tables RAW se retrouve dans la table
-- de faits, sans perte ni doublon. Renvoie les stations dont les comptes diffèrent.
with raw_counts as (
    select station.key as station_id, count(*) as raw_rows
    from {{ source('infoclimat', 'infoclimat') }} as raw,
        jsonb_each(raw.hourly) as station,
        jsonb_array_elements(station.value) as reading
    where station.key <> '_params'
    group by 1

    union all
    select 'IICHTE19', count(*)
    from {{ source('weather_underground', 'wu_ichtegem') }} as raw,
        jsonb_each(raw.data) as day,
        jsonb_array_elements(day.value) as reading
    where reading.value ->> 'Time' is not null

    union all
    select 'ILAMAD25', count(*)
    from {{ source('weather_underground', 'wu_la_madeleine') }} as raw,
        jsonb_each(raw.data) as day,
        jsonb_array_elements(day.value) as reading
    where reading.value ->> 'Time' is not null
),

fact_counts as (
    select station_id, count(*) as fact_rows
    from {{ ref('fct_weather_observations') }}
    group by 1
)

select *
from raw_counts
full outer join fact_counts using (station_id)
where raw_rows is distinct from fact_rows
