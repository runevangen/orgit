-- Adminpanel for Orgit. Kun eieren (e-post i oppg_privat.innstillinger, nøkkel eier_epost) har tilgang.
-- Sletter ALDRI auth.users: kontoen deles med andre apper i samme Supabase-prosjekt.
create or replace function public.oppg_er_admin()
returns boolean language sql stable security definer set search_path to 'public'
as $f$
  select auth.uid() is not null and exists (
    select 1 from auth.users u
    where u.id = auth.uid()
      and lower(u.email::text) = lower((select verdi from oppg_privat.innstillinger where nokkel = 'eier_epost'))
  );
$f$;

create or replace function public.oppg_admin_data()
returns jsonb language plpgsql stable security definer set search_path to 'public'
as $f$
begin
  if not public.oppg_er_admin() then raise exception 'Ikke tilgang'; end if;
  return jsonb_build_object(
    'tavler', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'navn', t.navn,
        'kort', (select count(*) from public.oppg_kort k where k.tavle_id = t.id),
        'gjester', (select count(*) from public.oppg_gjester g where g.tavle_id = t.id),
        'challenge', (select c.navn from public.oppg_challenge c where c.tavle_id = t.id)) order by t.opprettet) from public.oppg_tavler t), '[]'::jsonb),
    'brukere', coalesce((select jsonb_agg(jsonb_build_object('user_id', u.id, 'epost', lower(u.email::text), 'person_id', b.id,
        'navn', b.navn, 'farge', b.farge, 'sist', u.last_sign_in_at) order by coalesce(b.navn, u.email::text))
      from auth.users u left join public.oppg_brukere b on b.user_id = u.id
      where b.id is not null or exists (select 1 from public.oppg_medlemmer m where m.user_id = u.id)), '[]'::jsonb),
    'medlemskap', coalesce((select jsonb_agg(jsonb_build_object('tavle_id', m.tavle_id, 'user_id', m.user_id, 'rolle', m.rolle)) from public.oppg_medlemmer m), '[]'::jsonb),
    'invitasjoner', coalesce((select jsonb_agg(jsonb_build_object('tavle_id', i.tavle_id, 'epost', i.epost, 'rolle', i.rolle)) from public.oppg_invitasjoner i), '[]'::jsonb)
  );
end $f$;

-- p_rolle: 'eier' | 'redaktor' | null (fjern tilgang)
create or replace function public.oppg_admin_tilgang(p_tavle uuid, p_user uuid, p_rolle text)
returns void language plpgsql security definer set search_path to 'public'
as $f$
begin
  if not public.oppg_er_admin() then raise exception 'Ikke tilgang'; end if;
  if p_rolle is not null and p_rolle not in ('eier','redaktor') then raise exception 'Ugyldig rolle'; end if;
  if not exists (select 1 from public.oppg_tavler where id = p_tavle) then raise exception 'Fant ikke tavlen'; end if;
  if p_rolle is distinct from 'eier'
     and exists (select 1 from public.oppg_medlemmer m where m.tavle_id = p_tavle and m.user_id = p_user and m.rolle = 'eier')
     and (select count(*) from public.oppg_medlemmer m where m.tavle_id = p_tavle and m.rolle = 'eier' and m.user_id <> p_user) = 0 then
    raise exception 'Tavlen må ha minst én eier';
  end if;
  if p_rolle is null then
    delete from public.oppg_medlemmer where tavle_id = p_tavle and user_id = p_user;
  else
    insert into public.oppg_medlemmer(tavle_id, user_id, rolle) values (p_tavle, p_user, p_rolle)
      on conflict (tavle_id, user_id) do update set rolle = excluded.rolle;
  end if;
end $f$;

create or replace function public.oppg_admin_fjern_invitasjon(p_tavle uuid, p_epost text)
returns void language plpgsql security definer set search_path to 'public'
as $f$
begin
  if not public.oppg_er_admin() then raise exception 'Ikke tilgang'; end if;
  delete from public.oppg_invitasjoner where tavle_id = p_tavle and epost = lower(coalesce(p_epost, ''));
end $f$;

-- Fjerner brukeren fra Orgit (tilganger, invitasjoner, personprofil og egen challenge-logg).
-- Kontoen i auth.users beholdes. Nektes hvis brukeren er eneste eier av en tavle, eller er deg selv.
create or replace function public.oppg_admin_slett_bruker(p_user uuid)
returns void language plpgsql security definer set search_path to 'public'
as $f$
declare ep text; blokk text;
begin
  if not public.oppg_er_admin() then raise exception 'Ikke tilgang'; end if;
  if p_user = auth.uid() then raise exception 'Du kan ikke slette deg selv'; end if;
  select string_agg(t.navn, ', ') into blokk from public.oppg_medlemmer m join public.oppg_tavler t on t.id = m.tavle_id
    where m.user_id = p_user and m.rolle = 'eier'
      and (select count(*) from public.oppg_medlemmer x where x.tavle_id = m.tavle_id and x.rolle = 'eier' and x.user_id <> p_user) = 0;
  if blokk is not null then raise exception 'Brukeren er eneste eier av: %. Gjør noen andre til eier først.', blokk; end if;
  select lower(email::text) into ep from auth.users where id = p_user;
  delete from public.oppg_medlemmer where user_id = p_user;
  if ep is not null then delete from public.oppg_invitasjoner where epost = ep; end if;
  delete from public.oppg_brukere where user_id = p_user;
end $f$;

revoke all on function public.oppg_er_admin(), public.oppg_admin_data(), public.oppg_admin_tilgang(uuid, uuid, text), public.oppg_admin_fjern_invitasjon(uuid, text), public.oppg_admin_slett_bruker(uuid) from public, anon;
grant execute on function public.oppg_er_admin(), public.oppg_admin_data(), public.oppg_admin_tilgang(uuid, uuid, text), public.oppg_admin_fjern_invitasjon(uuid, text), public.oppg_admin_slett_bruker(uuid) to authenticated;
