-- Requêtes types sur le schéma marts, avec leur plan d'exécution.
-- Usage : docker exec -i greenlab-postgres psql -U greenlab -d greenlab < scripts/performance.sql
-- Pour comparer sans index : ajouter « set enable_indexscan = off; set enable_bitmapscan = off; » en tête.

analyze marts.fct_weather_observations;

-- 1. Filtre sur une station et une période (index station_id, observed_at)
explain (analyze, buffers, costs off, summary on)
select observed_at, temperature_c, humidity_pct
from marts.fct_weather_observations
where station_id = 'ILAMAD25'
  and observed_at >= '2024-10-05' and observed_at < '2024-10-06'
order by observed_at;

-- 2. Agrégation quotidienne sur une journée, jointure avec dim_date (index date_day)
explain (analyze, buffers, costs off, summary on)
select d.date_day, d.day_of_week, f.station_id, avg(f.temperature_c), max(f.wind_gust_kmh)
from marts.fct_weather_observations f
join marts.dim_date d on d.date_day = f.date_day
where d.date_day = '2024-10-06'
group by d.date_day, d.day_of_week, f.station_id;

-- 3. Dernier relevé d'une station (index station_id, observed_at, lu à l'envers)
explain (analyze, buffers, costs off, summary on)
select *
from marts.fct_weather_observations
where station_id = 'IICHTE19'
order by observed_at desc
limit 1;
