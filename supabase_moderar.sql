-- Campo de propósitos 2027 · consultas para moderar
-- Úsalas en Supabase → SQL Editor. Ejecuta solo la que necesites (selecciónala y Run).

-- 1. ¿Desde qué redes se han plantado más cohetes? (huella = red; dispositivos = cuántos aparatos distintos)
select l.ip_hash as huella,
       count(*) as cohetes,
       count(distinct l.dispositivo) as dispositivos,
       min(l.creado) as primero,
       max(l.creado) as ultimo,
       (array_agg(c.nombre order by l.creado desc))[1:5] as nombres_recientes
from public.llaves l
join public.cohetes c on c.id = l.cohete_id
group by l.ip_hash
order by cohetes desc
limit 50;

-- 2. Ver los cohetes de una huella
select c.* from public.cohetes c
join public.llaves l on l.cohete_id = c.id
where l.ip_hash = 'PEGA_LA_HUELLA'
order by c.creado desc;

-- 3. Bloquear una huella (ya no podrá plantar)
insert into public.bloqueados (ip_hash, nota) values ('PEGA_LA_HUELLA', 'spam')
on conflict do nothing;

-- 4. Borrar todos los cohetes de una huella
delete from public.cohetes
where id in (select cohete_id from public.llaves where ip_hash = 'PEGA_LA_HUELLA');

-- 5. Desbloquear
delete from public.bloqueados where ip_hash = 'PEGA_LA_HUELLA';
