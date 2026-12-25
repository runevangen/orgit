-- Delbar lenke for å bli med i Challenge. Token ligger i oppg_privat (ikke lesbar for vanlige brukere).
create table if not exists oppg_privat.chal_lenker (
  tavle_id uuid primary key references public.oppg_tavler(id) on delete cascade,
  token text not null unique,
  opprettet timestamptz not null default now()
);

-- Eier henter lenketoken (lager hvis den ikke finnes). p_nytt = true lager ny og gjør den gamle ugyldig.
create or replace function public.oppg_chal_lenke(p_tavle uuid, p_nytt boolean default false)
returns text language plpgsql security definer set search_path to 'public'
as $f$
declare t text;
begin
  if public.oppg_rolle(p_tavle) is distinct from 'eier' then raise exception 'Bare eier kan hente lenken'; end if;
  if not exists (select 1 from public.oppg_challenge where tavle_id = p_tavle) then raise exception 'Fant ingen challenge på tavlen'; end if;
  if p_nytt then delete from oppg_privat.chal_lenker where tavle_id = p_tavle; end if;
  select token into t from oppg_privat.chal_lenker where tavle_id = p_tavle;
  if t is null then
    t := replace(gen_random_uuid()::text, '-', '');
    insert into oppg_privat.chal_lenker(tavle_id, token) values (p_tavle, t);
  end if;
  return t;
end $f$;

-- Eier slår av lenken
create or replace function public.oppg_chal_lenke_av(p_tavle uuid)
returns void language plpgsql security definer set search_path to 'public'
as $f$
begin
  if public.oppg_rolle(p_tavle) is distinct from 'eier' then raise exception 'Bare eier kan slå av lenken'; end if;
  delete from oppg_privat.chal_lenker where tavle_id = p_tavle;
end $f$;

-- Innlogget bruker bruker lenken og blir redaktør på challenge-tavlen. Returnerer tavle-id, eller null hvis lenken er ugyldig.
-- (Returnerer null i stedet for feil, ellers rulles loggingen av mislykkede forsøk tilbake.)
create or replace function public.oppg_chal_bli_med(p_token text)
returns uuid language plpgsql security definer set search_path to 'public'
as $f$
declare t uuid; k text;
begin
  if auth.uid() is null then raise exception 'Logg inn først'; end if;
  k := 'join:' || auth.uid()::text;
  perform oppg_privat.sjekk_grense(k, 10, 15);
  select tavle_id into t from oppg_privat.chal_lenker where token = coalesce(p_token, '');
  if t is null then perform oppg_privat.logg_feil(k); return null; end if;
  insert into public.oppg_medlemmer(tavle_id, user_id, rolle) values (t, auth.uid(), 'redaktor') on conflict do nothing;
  return t;
end $f$;

revoke all on function public.oppg_chal_lenke(uuid, boolean), public.oppg_chal_lenke_av(uuid), public.oppg_chal_bli_med(text) from public, anon;
grant execute on function public.oppg_chal_lenke(uuid, boolean), public.oppg_chal_lenke_av(uuid), public.oppg_chal_bli_med(text) to authenticated;
