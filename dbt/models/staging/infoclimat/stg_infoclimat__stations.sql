with source as (
    select * from {{ source('infoclimat', 'infoclimat') }}
)

select
    station ->> 'id' as station_id,
    station ->> 'name' as station_name,
    (station ->> 'latitude')::numeric as latitude,
    (station ->> 'longitude')::numeric as longitude,
    (station ->> 'elevation')::numeric as elevation_m,
    station ->> 'type' as station_type,
    station -> 'license' ->> 'license' as license,
    station -> 'license' ->> 'url' as license_url,
    station -> 'license' ->> 'metadonnees' as metadata_url
from source
cross join lateral jsonb_array_elements(source.stations) as station
