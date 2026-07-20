-- Seed: Front Range indoor soccer facilities (with coordinates for near-me).
-- Run in the Supabase SQL Editor. Safe to re-run: the WHERE NOT EXISTS skips any
-- facility whose name is already present (facilities.name has no unique constraint,
-- so a plain ON CONFLICT can't be used).

insert into public.facilities (name, address, city, latitude, longitude)
select v.name, v.address, v.city, v.latitude, v.longitude
from (values
  ('Colorado Rapids Castle Rock Indoor', '1609 Park St, Castle Rock, CO 80109',      'Castle Rock',      39.387123, -104.858712),
  ('SoccerHaus Sports and Events Center', '4845 List Dr, Colorado Springs, CO 80919', 'Colorado Springs', 38.900891, -104.832231),
  ('Let''s Play Soccer - Centennial',     '7300 S Fraser St, Centennial, CO 80112',   'Centennial',       39.584341, -104.814498),
  ('TOCA Soccer Denver',                  '2400 Central Park Blvd, Denver, CO 80238', 'Denver',           39.752312, -104.884501),
  ('The Edge Sports Center',              '6623 S Ward St, Littleton, CO 80127',      'Littleton',        39.596642, -105.118943),
  ('Foothills Fieldhouse',                '3606 S Independence St, Lakewood, CO 80235','Lakewood',        39.652140, -105.115810),
  ('Skyline Indoor Soccer Center',        '2175 S Bryant St, Denver, CO 80219',       'Denver',           39.677110, -105.018950),
  ('South Suburban Sports Dome',          '6959 S Peoria St, Centennial, CO 80112',   'Centennial',       39.590512, -104.846430),
  ('Apex Field House',                    '5724 Oak St, Arvada, CO 80002',            'Arvada',           39.800922, -105.116712),
  ('Westminster Sports Center',           '6051 W 95th Ave, Westminster, CO 80031',   'Westminster',      39.869302, -105.063512)
) as v(name, address, city, latitude, longitude)
where not exists (
  select 1 from public.facilities f where f.name = v.name
);

-- Verify:
select name, city, latitude, longitude from public.facilities order by name;
