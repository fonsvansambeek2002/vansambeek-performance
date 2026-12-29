-- Beheerdersrechten afschermen: niemand kan zichzelf beheerder maken.
-- Beheerder worden kan alleen hier in de SQL Editor. Veilig om opnieuw te draaien.

-- spelers kunnen alleen hun naam aanpassen, nooit is_admin
revoke update on public.profiles from authenticated, anon;
grant update (full_name) on public.profiles to authenticated;

-- extra slot: ook via een omweg kan een gebruiker is_admin niet aanzetten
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

-- (voor het geval de eerdere tweestapsversie al gedraaid is: terugzetten zonder code-eis)
drop policy if exists "admin alleen met 2fa" on public.profiles;
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin from public.profiles where id = auth.uid()), false);
$$;
create or replace function public.boek_is_owner(p_owner uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select p_owner = auth.uid()
     and exists (select 1 from public.profiles where id = auth.uid() and is_admin = true);
$$;

notify pgrst, 'reload schema';

-- ter controle: alle beheerders
select u.email from public.profiles p join auth.users u on u.id = p.id where p.is_admin;
