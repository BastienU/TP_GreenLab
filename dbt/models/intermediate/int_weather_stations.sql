-- Toutes les stations dans un format commun : réseau InfoClimat et stations amateurs
with infoclimat as (
    select
        station_id,
        station_name,
        'InfoClimat' as network,
        station_type,
        station_name as city,
        'FR' as country,
        latitude,
        longitude,
        elevation_m,
        'Europe/Paris' as timezone,
        cast(null as text) as hardware,
        cast(null as text) as software,
        license,
        license_url,
        metadata_url
    from {{ ref('stg_infoclimat__stations') }}
),

weather_underground as (
    select
        station_id,
        station_name,
        'Weather Underground' as network,
        'amateur' as station_type,
        city,
        country,
        latitude,
        longitude,
        elevation_m,
        timezone,
        hardware,
        software,
        cast(null as text) as license,
        cast(null as text) as license_url,
        cast(null as text) as metadata_url
    from {{ ref('wu_stations') }}
)

select * from infoclimat
union all
select * from weather_underground
