-- Campo de propósitos 2027 · base de datos
-- Pega todo esto en Supabase → SQL Editor → New query → Run.

-- 1. Tabla de cohetes (lo único que ve el público)
create table if not exists public.cohetes (
  id        uuid primary key default gen_random_uuid(),
  nombre    text not null check (char_length(nombre) between 1 and 40),
  proposito text not null check (char_length(proposito) between 1 and 200),
  color     text not null check (color in ('#ff3b5c','#ffb627','#2ec4ff','#9b5cff','#3ddc97','#ff7a1a')),
  creado    timestamptz not null default now()
);

-- 2. Llaves secretas: permiten que quien plantó un cohete lo pueda quitar.
--    Nadie puede leer esta tabla desde la página.
create table if not exists public.llaves (
  cohete_id uuid primary key references public.cohetes(id) on delete cascade,
  token     uuid not null default gen_random_uuid()
);

-- 3. Permisos: todos leen los cohetes; nadie escribe directo en las tablas.
alter table public.cohetes enable row level security;
alter table public.llaves  enable row level security;

drop policy if exists "todos leen" on public.cohetes;
create policy "todos leen" on public.cohetes for select to anon, authenticated using (true);

revoke all on public.cohetes from anon, authenticated;
grant select on public.cohetes to anon, authenticated;
revoke all on public.llaves from anon, authenticated;

-- 4. Plantar un cohete (con freno anti-spam: máximo 30 por minuto en total)
create or replace function public.plantar(p_nombre text, p_proposito text, p_color text)
returns table(nuevo_id uuid, llave uuid)
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_token uuid;
begin
  if (select count(*) from public.cohetes c where c.creado > now() - interval '1 minute') >= 30 then
    raise exception 'Hay muchos cohetes en este minuto. Intenta de nuevo en un momento.';
  end if;
  insert into public.cohetes (nombre, proposito, color)
    values (trim(p_nombre), trim(p_proposito), p_color)
    returning id into v_id;
  insert into public.llaves (cohete_id) values (v_id) returning token into v_token;
  return query select v_id, v_token;
end $$;

-- 5. Quitar un cohete (solo con su llave)
create or replace function public.quitar(p_id uuid, p_token uuid)
returns boolean
language plpgsql security definer set search_path = public as $$
begin
  delete from public.cohetes c
    using public.llaves l
    where c.id = p_id and l.cohete_id = c.id and l.token = p_token;
  return found;
end $$;

revoke all on function public.plantar(text, text, text) from public;
revoke all on function public.quitar(uuid, uuid) from public;
grant execute on function public.plantar(text, text, text) to anon, authenticated;
grant execute on function public.quitar(uuid, uuid) to anon, authenticated;

-- 6. Tiempo real: que los cohetes nuevos aparezcan en todas las pantallas
do $$ begin
  alter publication supabase_realtime add table public.cohetes;
exception when duplicate_object then null;
end $$;
