-- Challenge: daglig logg av bevegelse (minutter er hovedmålet, km er tillegg). Kjøres én gang.
create table if not exists public.oppg_challenge (
  tavle_id uuid primary key references public.oppg_tavler(id) on delete cascade,
  navn text not null default 'Challenge',
  start_dato date not null default current_date,
  slutt_dato date,
  mal_min integer not null default 60 check (mal_min between 1 and 1440),
  opprettet timestamptz not null default now()
);
create table if not exists public.oppg_logg (
  id uuid primary key default gen_random_uuid(),
  tavle_id uuid not null references public.oppg_tavler(id) on delete cascade,
  person_id uuid not null references public.oppg_brukere(id) on delete cascade,
  dato date not null,
  minutter integer not null check (minutter between 1 and 1440),
  km numeric(6,2) check (km is null or (km >= 0 and km <= 999)),
  type text not null default 'gaa' check (type in ('gaa','lop','syk','ski','annet')),
  notat text check (notat is null or length(notat) <= 300),
  opprettet timestamptz not null default now()
);
create index if not exists oppg_logg_tavle_dato on public.oppg_logg(tavle_id, dato);
alter table public.oppg_challenge enable row level security;
alter table public.oppg_logg enable row level security;
drop policy if exists oppg_ch_les on public.oppg_challenge;
create policy oppg_ch_les on public.oppg_challenge for select to authenticated using (public.oppg_er_medlem(tavle_id));
drop policy if exists oppg_ch_skriv on public.oppg_challenge;
create policy oppg_ch_skriv on public.oppg_challenge for all to authenticated
  using (public.oppg_rolle(tavle_id) = 'eier') with check (public.oppg_rolle(tavle_id) = 'eier');
drop policy if exists oppg_logg_les on public.oppg_logg;
create policy oppg_logg_les on public.oppg_logg for select to authenticated using (public.oppg_er_medlem(tavle_id));
-- oppg_brukere har ingen lesepolicy, så sjekken må gå via en security definer-funksjon
create or replace function public.oppg_er_meg(p_person uuid)
returns boolean language sql stable security definer set search_path to 'public'
as $f$ select exists(select 1 from public.oppg_brukere b where b.id = p_person and b.user_id = auth.uid()); $f$;
drop policy if exists oppg_logg_skriv on public.oppg_logg;
create policy oppg_logg_skriv on public.oppg_logg for all to authenticated
  using (public.oppg_er_medlem(tavle_id) and public.oppg_er_meg(person_id))
  with check (public.oppg_er_medlem(tavle_id) and public.oppg_er_meg(person_id));

-- Sanntid: slik at stillingen oppdateres hos alle uten å laste siden på nytt
alter publication supabase_realtime add table public.oppg_logg, public.oppg_challenge, public.oppg_program;
