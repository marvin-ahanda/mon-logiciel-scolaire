-- Imitation minimale de l'environnement Supabase pour tester les migrations sur un PostgreSQL local.
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
end $$;
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
create schema if not exists auth;
create table if not exists auth.users (
  instance_id uuid, id uuid primary key, aud varchar, role varchar, email varchar unique, encrypted_password varchar,
  email_confirmed_at timestamptz, raw_app_meta_data jsonb, raw_user_meta_data jsonb, created_at timestamptz,
  updated_at timestamptz, confirmation_token varchar, recovery_token varchar, email_change_token_new varchar, email_change varchar);
alter table auth.users add column if not exists last_sign_in_at timestamptz;
create table if not exists auth.identities (
  id uuid primary key default gen_random_uuid(), provider_id text, user_id uuid references auth.users on delete cascade,
  identity_data jsonb, provider text, created_at timestamptz, updated_at timestamptz);
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema public, auth, extensions to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
create or replace function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
grant execute on function auth.jwt() to anon, authenticated;
-- Imitation minimale du stockage Supabase (banc d'essai)
create schema if not exists storage;
create table if not exists storage.buckets (id text primary key, name text, public boolean default false, file_size_limit bigint, allowed_mime_types text[]);
create table if not exists storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text references storage.buckets, name text,
  owner uuid, metadata jsonb, created_at timestamptz default now(), updated_at timestamptz default now(), unique (bucket_id, name));
create or replace function storage.foldername(name text) returns text[] language sql immutable as $$
  select (string_to_array(name, '/'))[1:greatest(array_length(string_to_array(name, '/'), 1) - 1, 0)] $$;
alter table storage.objects enable row level security;
grant usage on schema storage to anon, authenticated;
grant select, insert, update, delete on storage.objects to authenticated;
grant select on storage.objects to anon;
grant select on storage.buckets to anon, authenticated;
grant execute on function storage.foldername(text) to anon, authenticated;
-- Banc d'essai uniquement : connexion d'un parent avec un code famille connu (« test2345 »), posé pour l'élève désigné
create or replace function public._test_connexion_parent(p_jeton text, p_eleve text, p_matricule text) returns json
language plpgsql security definer set search_path = '' as $$
declare v_etab uuid := public._etab_du_jeton(p_jeton); v_id uuid;
begin
  select e.id into v_id from public.eleves e where e.etablissement_id = v_etab and upper(btrim(e.matricule)) = upper(btrim(p_matricule))
     and (public._normaliser(e.nom || e.prenom) = public._normaliser(p_eleve) or public._normaliser(e.prenom || e.nom) = public._normaliser(p_eleve)) limit 1;
  if v_id is not null then
    insert into public.codes_parents (eleve_id, etablissement_id, code_hash) values (v_id, v_etab, public._hacher('test2345'))
    on conflict (eleve_id) do update set code_hash = excluded.code_hash;
  end if;
  return public.parent_connexion(p_jeton, p_eleve, p_matricule, 'test2345');
end $$;
grant execute on function public._test_connexion_parent(text, text, text) to anon, authenticated;
