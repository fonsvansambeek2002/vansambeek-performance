-- Nieuwe accounts moeten eerst door de beheerder worden goedgekeurd.
alter table public.profiles add column if not exists goedgekeurd boolean not null default false;
-- Bestaande klanten houden toegang
update public.profiles set goedgekeurd = true where goedgekeurd = false and created_at < now();

-- Klanten kunnen zichzelf niet goedkeuren
create or replace function public.profiles_guard_approval() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if current_user in ('anon', 'authenticated') and not coalesce(public.is_admin(), false) then
    if tg_op = 'INSERT' then new.goedgekeurd := false;
    else new.goedgekeurd := old.goedgekeurd; end if;
  end if;
  return new;
end $$;
drop trigger if exists profiles_guard_approval on public.profiles;
create trigger profiles_guard_approval before insert or update on public.profiles
  for each row execute function public.profiles_guard_approval();

create or replace function public.is_approved() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select goedgekeurd or is_admin from public.profiles where id = auth.uid()), false);
$$;

-- Lijst met aanmeldingen (alleen beheerder)
create or replace function public.pending_clients()
returns table (id uuid, full_name text, email text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select p.id, p.full_name, u.email::text, u.created_at
  from public.profiles p join auth.users u on u.id = p.id
  where public.is_admin() and not p.goedgekeurd and not p.is_admin
  order by u.created_at desc;
$$;

-- Goedkeuren of toegang intrekken (alleen beheerder)
create or replace function public.set_client_approval(uid uuid, ok boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  update public.profiles set goedgekeurd = ok where id = uid and not is_admin;
end $$;

revoke all on function public.pending_clients() from public, anon;
revoke all on function public.set_client_approval(uuid, boolean) from public, anon;
grant execute on function public.pending_clients() to authenticated;
grant execute on function public.set_client_approval(uuid, boolean) to authenticated;
grant execute on function public.is_approved() to authenticated;

-- Coachcontent en agenda alleen voor goedgekeurde accounts (komt bovenop bestaande regels)
drop policy if exists "alleen goedgekeurd" on public.content_items;
create policy "alleen goedgekeurd" on public.content_items as restrictive for all to authenticated
  using (public.is_approved()) with check (public.is_approved());
drop policy if exists "alleen goedgekeurd" on public.coach_slots;
create policy "alleen goedgekeurd" on public.coach_slots as restrictive for all to authenticated
  using (public.is_approved()) with check (public.is_approved());
drop policy if exists "alleen goedgekeurd" on public.client_programs;
create policy "alleen goedgekeurd" on public.client_programs as restrictive for all to authenticated
  using (public.is_approved()) with check (public.is_approved());

notify pgrst, 'reload schema';
