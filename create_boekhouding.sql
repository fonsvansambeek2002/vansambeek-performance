-- Boekhouding: alleen voor de eigenaar.
-- Elke rij hoort bij één account (owner_id). Je ziet alleen je eigen rijen, en alleen als je beheerder bent.
-- Andere beheerders, klanten en niet-ingelogde bezoekers zien niets.
-- Veilig om opnieuw te draaien.

create or replace function boek_is_owner(p_owner uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select p_owner = auth.uid()
     and exists (select 1 from profiles where id = auth.uid() and is_admin = true);
$$;
revoke all on function boek_is_owner(uuid) from public, anon;
grant execute on function boek_is_owner(uuid) to authenticated;

-- bedrijfsgegevens voor op de factuur
create table if not exists boek_settings (
  owner_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  bedrijfsnaam text, naam text, adres text, postcode_plaats text,
  email text, telefoon text, kvk text, btw_nummer text, iban text, iban_naam text,
  btw_tekst text default 'Vrijgesteld van btw op grond van de kleineondernemersregeling (KOR).',
  betaaltermijn int default 14,
  volgend_nummer int default 1,
  extra_rekeningen jsonb not null default '[]',
  updated_at timestamptz default now()
);

alter table boek_settings add column if not exists btw_nummer text;

create table if not exists boek_facturen (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  nummer text not null,
  datum date not null default current_date,
  vervaldatum date,
  klant_naam text not null,
  klant_adres text,
  klant_email text,
  regels jsonb not null default '[]',
  totaal numeric(12,2) not null default 0,
  btw_pct numeric(5,2) not null default 0,
  status text not null default 'concept' check (status in ('concept','verzonden','betaald')),
  verzonden_op date,
  betaald_op date,
  notitie text,
  grootboek text not null default '8000',
  activiteit text not null default 'coaching' check (activiteit in ('coaching','tennis','algemeen')),
  created_at timestamptz default now(),
  unique (owner_id, nummer)
);
alter table boek_facturen add column if not exists speler_naam text;
alter table boek_facturen add column if not exists herhaal_maandelijks boolean not null default false;
alter table boek_facturen add column if not exists herhaal_dag int;
alter table boek_facturen add column if not exists herhaal_tot date;
alter table boek_facturen add column if not exists herhaal_bron uuid references boek_facturen(id) on delete set null;
alter table boek_facturen add column if not exists herhaal_maand text;
alter table boek_facturen add column if not exists taal text not null default 'nl';
create unique index if not exists boek_facturen_herhaal_uniek on boek_facturen(herhaal_bron, herhaal_maand) where herhaal_bron is not null;
alter table boek_facturen add column if not exists btw_pct numeric(5,2) not null default 0;
create index if not exists boek_facturen_owner_idx on boek_facturen (owner_id, datum);

create table if not exists boek_transacties (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  soort text not null check (soort in ('inkomst','uitgave')),
  datum date not null default current_date,
  bedrag numeric(12,2) not null check (bedrag >= 0),
  omschrijving text,
  leverancier text,
  grootboek text not null,
  activiteit text not null default 'algemeen' check (activiteit in ('coaching','tennis','algemeen')),
  bon_path text,
  created_at timestamptz default now()
);
alter table boek_transacties add column if not exists valuta text not null default 'EUR';
alter table boek_transacties add column if not exists bedrag_origineel numeric(14,2);
alter table boek_transacties add column if not exists koers numeric(14,6);
create index if not exists boek_transacties_owner_idx on boek_transacties (owner_id, datum);

alter table boek_settings enable row level security;
alter table boek_facturen enable row level security;
alter table boek_transacties enable row level security;

drop policy if exists "boek_settings owner" on boek_settings;
create policy "boek_settings owner" on boek_settings for all to authenticated
  using (boek_is_owner(owner_id)) with check (boek_is_owner(owner_id));
drop policy if exists "boek_facturen owner" on boek_facturen;
create policy "boek_facturen owner" on boek_facturen for all to authenticated
  using (boek_is_owner(owner_id)) with check (boek_is_owner(owner_id));
drop policy if exists "boek_transacties owner" on boek_transacties;
create policy "boek_transacties owner" on boek_transacties for all to authenticated
  using (boek_is_owner(owner_id)) with check (boek_is_owner(owner_id));

-- niet-ingelogde bezoekers krijgen helemaal geen toegang tot deze tabellen
revoke all on boek_settings, boek_facturen, boek_transacties from anon;

-- bonnetjes: privé opslag, elke eigenaar alleen zijn eigen map
insert into storage.buckets (id, name, public, file_size_limit)
values ('bonnetjes', 'bonnetjes', false, 10485760)
on conflict (id) do nothing;

drop policy if exists "bonnetjes owner read" on storage.objects;
create policy "bonnetjes owner read" on storage.objects for select to authenticated
  using (bucket_id = 'bonnetjes' and boek_is_owner(((storage.foldername(name))[1])::uuid));
drop policy if exists "bonnetjes owner insert" on storage.objects;
create policy "bonnetjes owner insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'bonnetjes' and boek_is_owner(((storage.foldername(name))[1])::uuid));
drop policy if exists "bonnetjes owner delete" on storage.objects;
create policy "bonnetjes owner delete" on storage.objects for delete to authenticated
  using (bucket_id = 'bonnetjes' and boek_is_owner(((storage.foldername(name))[1])::uuid));

notify pgrst, 'reload schema';
