-- Beheerdersrechten alleen met tweestapsverificatie, en niemand kan zichzelf beheerder maken.
-- Draai dit pas NADAT je in de boekhouding (Instellingen → Beveiliging) tweestapsverificatie hebt aangezet.
-- Het script stopt vanzelf als een beheerder nog geen app gekoppeld heeft, zodat je jezelf niet buitensluit.
-- Veilig om opnieuw te draaien.

do $$
begin
  if exists (
    select 1 from public.profiles p
    where p.is_admin
      and not exists (select 1 from auth.mfa_factors f where f.user_id = p.id and f.status = 'verified')
  ) then
    raise exception 'Gestopt: een beheerder heeft nog geen tweestapsverificatie. Zet die eerst aan in de boekhouding (Instellingen → Beveiliging) en draai dit daarna opnieuw.';
  end if;
end $$;

-- 1. spelers kunnen alleen hun naam aanpassen, nooit is_admin
revoke update on public.profiles from authenticated, anon;
grant update (full_name) on public.profiles to authenticated;

create or replace function public.profiles_guard_admin()
returns trigger language plpgsql as $$
begin
  if coalesce(auth.role(), '') in ('authenticated', 'anon') then
    if tg_op = 'INSERT' then
      new.is_admin := false;
    elsif new.is_admin is distinct from old.is_admin then
      raise exception 'is_admin kan alleen in de database zelf worden aangepast';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists profiles_guard_admin on public.profiles;
create trigger profiles_guard_admin before insert or update on public.profiles
  for each row execute function public.profiles_guard_admin();

-- 2. een beheerder telt pas als beheerder na de tweede stap (code uit de app)
-- het profiel van een beheerder is onzichtbaar zolang die stap niet gedaan is,
-- daardoor werken alle bestaande "is beheerder?"-controles in de policies alleen met tweestapsverificatie
drop policy if exists "admin alleen met 2fa" on public.profiles;
create policy "admin alleen met 2fa" on public.profiles as restrictive for select to authenticated
  using (is_admin = false or coalesce(auth.jwt() ->> 'aal', '') = 'aal2');

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin from public.profiles where id = auth.uid()), false)
     and coalesce(auth.jwt() ->> 'aal', '') = 'aal2';
$$;

create or replace function public.boek_is_owner(p_owner uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select p_owner = auth.uid()
     and coalesce(auth.jwt() ->> 'aal', '') = 'aal2'
     and exists (select 1 from public.profiles where id = auth.uid() and is_admin = true);
$$;

notify pgrst, 'reload schema';

-- ter controle: dit zijn alle beheerders (dat hoor jij alleen te zijn)
select u.email, (select count(*) from auth.mfa_factors f where f.user_id = u.id and f.status = 'verified') as apps_gekoppeld
from public.profiles p join auth.users u on u.id = p.id
where p.is_admin;
