-- Campo de propósitos 2027 · efectos de explosión + límites anti-spam y bloqueos
-- Límites: 1 cohete cada 5 min por dispositivo, 15 cada 5 min por red (WiFi), 30 por minuto en total.
-- Se puede ejecutar más de una vez sin problema.
-- Pega todo esto en Supabase → SQL Editor → New query → Run.
-- Se puede ejecutar más de una vez sin problema.

-- Cada cohete guarda la huella (IP cifrada) de quien lo plantó. Nadie la ve desde la página.
alter table public.llaves add column if not exists ip_hash text;
alter table public.llaves add column if not exists creado timestamptz not null default now();
alter table public.llaves add column if not exists dispositivo text;
create index if not exists llaves_disp_idx on public.llaves (dispositivo, creado);
create index if not exists llaves_ip_idx on public.llaves (ip_hash, creado);

-- Huellas bloqueadas a mano
create table if not exists public.bloqueados (
  ip_hash text primary key,
  nota    text,
  creado  timestamptz not null default now()
);
alter table public.bloqueados enable row level security;
revoke all on public.bloqueados from anon, authenticated;

-- Huella de quien hace la petición (la IP nunca se guarda en claro)
create or replace function public.huella_cliente() returns text
language sql stable as $$
  select md5(coalesce(
    nullif(current_setting('request.headers', true)::json->>'cf-connecting-ip', ''),
    nullif(trim(split_part(current_setting('request.headers', true)::json->>'x-forwarded-for', ',', 1)), ''),
    'desconocida'
  ) || '|propositos-2027');
$$;
revoke all on function public.huella_cliente() from public, anon, authenticated;

-- Efecto de cada cohete
alter table public.cohetes add column if not exists efecto text not null default 'clasico';
alter table public.cohetes drop constraint if exists cohetes_efecto_check;
alter table public.cohetes add constraint cohetes_efecto_check
  check (efecto in ('clasico','anillo','corazon','sauce','palmera','chispas'));

-- Plantar
drop function if exists public.plantar(text, text, text);
drop function if exists public.plantar(text, text, text, text);

create or replace function public.plantar(p_nombre text, p_proposito text, p_color text,
                                          p_efecto text default 'clasico', p_dispositivo text default null)
returns table(nuevo_id uuid, llave uuid)
language plpgsql security definer set search_path = public as $$
declare
  v_ip       text := public.huella_cliente();
  v_disp     text := left(coalesce(p_dispositivo, ''), 64);
  v_minutos  int  := 5;    -- ventana de tiempo
  v_por_red  int  := 15;   -- cohetes permitidos por red (mismo WiFi) en la ventana
  v_ultimo   timestamptz;
  v_n        int;
  v_id       uuid;
  v_token    uuid;
begin
  if char_length(v_disp) < 8 then
    raise exception 'Falta identificar el dispositivo.';
  end if;

  -- evita que envíos simultáneos desde la misma red se cuelen a la vez
  perform pg_advisory_xact_lock(hashtext(v_ip));

  if exists (select 1 from public.bloqueados b where b.ip_hash = v_ip) then
    raise exception 'BLOQUEADO';
  end if;

  -- 1 por dispositivo
  select max(l.creado) into v_ultimo
    from public.llaves l
    where l.dispositivo = v_disp and l.creado > now() - make_interval(mins => v_minutos);
  if v_ultimo is not null then
    raise exception 'ESPERA:%', ceil(extract(epoch from (v_ultimo + make_interval(mins => v_minutos) - now())))::int;
  end if;

  -- tope por red
  select count(*), min(l.creado) into v_n, v_ultimo
    from public.llaves l
    where l.ip_hash = v_ip and l.creado > now() - make_interval(mins => v_minutos);
  if v_n >= v_por_red then
    raise exception 'RED:%', ceil(extract(epoch from (v_ultimo + make_interval(mins => v_minutos) - now())))::int;
  end if;

  -- tope global
  if (select count(*) from public.cohetes c where c.creado > now() - interval '1 minute') >= 30 then
    raise exception 'Hay muchos cohetes en este minuto. Intenta de nuevo en un momento.';
  end if;

  insert into public.cohetes (nombre, proposito, color, efecto)
    values (trim(p_nombre), trim(p_proposito), p_color, coalesce(p_efecto, 'clasico'))
    returning id into v_id;
  insert into public.llaves (cohete_id, ip_hash, dispositivo) values (v_id, v_ip, v_disp)
    returning token into v_token;
  return query select v_id, v_token;
end $$;

revoke all on function public.plantar(text, text, text, text, text) from public;
grant execute on function public.plantar(text, text, text, text, text) to anon, authenticated;
