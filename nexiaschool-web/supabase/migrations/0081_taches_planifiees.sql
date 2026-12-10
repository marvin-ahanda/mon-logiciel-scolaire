-- 0081 — Tâches planifiées réservées au Worker Cloudflare (audit, lot B).
-- Les quatre fonctions déclenchées chaque heure par le Worker « nexiaschool-maintien » (relances de paiement et courriers
-- programmés, automatisations du personnel, alertes institutionnelles, compositions SmartEval expirées) pouvaient être appelées
-- par n'importe qui avec la clé publique. Elles exigent désormais l'en-tête « x-nexia-tache » portant le secret du Worker
-- (seule son empreinte SHA-256 est conservée, dans taches_cles), ou la clé serveur (service_role).
-- Les corps des fonctions ne changent pas : ils sont renommés en _tache_* et appelés par une enveloppe qui contrôle l'appelant.
-- La fonction Edge « paiement/rappels » vérifie le même secret avec tache_autorisee.
-- « ping » (maintien du projet, aucune donnée) reste publique.
--
-- Mise en service : enregistrer l'empreinte du secret du Worker
--   insert into public.taches_cles (cle_hash) values ('<sha256 hexadécimal du secret>');
-- Retour arrière : drop des enveloppes, puis renommer les _tache_* sous leur nom d'origine et rendre l'exécution à anon.

create table if not exists public.taches_cles (
  cle_hash text primary key check (cle_hash ~ '^[0-9a-f]{64}$'),
  cree_le timestamptz not null default now()
);
alter table public.taches_cles enable row level security;   -- aucune politique
revoke all on public.taches_cles from anon, authenticated;

-- Vrai si l'appel vient du Worker (en-tête x-nexia-tache, ou secret p_cle transmis par une fonction Edge) ou de la clé serveur.
create or replace function public.tache_autorisee(p_cle text default null) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare
  v_cle text := coalesce(p_cle, nullif(current_setting('request.headers', true), '')::json ->> 'x-nexia-tache', '');
begin
  -- clé serveur : autorisée, sauf quand elle demande la vérification d'un secret précis (fonction Edge « paiement/rappels »)
  if p_cle is null and coalesce(nullif(current_setting('request.jwt.claims', true), '')::json ->> 'role', '') = 'service_role' then return true; end if;
  if char_length(v_cle) < 32 then return false; end if;
  return exists (select 1 from public.taches_cles where cle_hash = encode(extensions.digest(v_cle, 'sha256'), 'hex'));
end $$;
revoke all on function public.tache_autorisee(text) from public, anon, authenticated;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.tache_autorisee(text) to service_role;
  end if;
end $$;

create or replace function public._exiger_tache() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.tache_autorisee(null) then
    raise exception 'Tâche planifiée réservée au service de maintenance.' using errcode = '42501';
  end if;
end $$;
revoke all on function public._exiger_tache() from public, anon, authenticated;

-- Corps d'origine, renommés et retirés au public
alter function public.relances_quotidiennes() rename to _tache_relances_quotidiennes;
alter function public.automatisations_executer() rename to _tache_automatisations_executer;
alter function public.inst_alertes_quotidiennes() rename to _tache_inst_alertes_quotidiennes;
alter function public.smarteval_expirer() rename to _tache_smarteval_expirer;
revoke all on function public._tache_relances_quotidiennes() from public, anon, authenticated;
revoke all on function public._tache_automatisations_executer() from public, anon, authenticated;
revoke all on function public._tache_inst_alertes_quotidiennes() from public, anon, authenticated;
revoke all on function public._tache_smarteval_expirer() from public, anon, authenticated;

-- Enveloppes publiques (même nom, même résultat)
create or replace function public.relances_quotidiennes() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin perform public._exiger_tache(); return public._tache_relances_quotidiennes(); end $$;
create or replace function public.automatisations_executer() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin perform public._exiger_tache(); return public._tache_automatisations_executer(); end $$;
create or replace function public.inst_alertes_quotidiennes() returns integer
language plpgsql volatile security definer set search_path = '' as $$
begin perform public._exiger_tache(); return public._tache_inst_alertes_quotidiennes(); end $$;
create or replace function public.smarteval_expirer() returns integer
language plpgsql volatile security definer set search_path = '' as $$
begin perform public._exiger_tache(); return public._tache_smarteval_expirer(); end $$;

revoke all on function public.relances_quotidiennes(), public.automatisations_executer(), public.inst_alertes_quotidiennes(),
  public.smarteval_expirer() from public;
grant execute on function public.relances_quotidiennes(), public.automatisations_executer(), public.inst_alertes_quotidiennes(),
  public.smarteval_expirer() to anon, authenticated;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.relances_quotidiennes(), public.automatisations_executer(), public.inst_alertes_quotidiennes(),
      public.smarteval_expirer() to service_role;
  end if;
end $$;
