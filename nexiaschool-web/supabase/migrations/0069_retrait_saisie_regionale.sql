-- 0069 — Résultats automatiques (lot 5) : retrait de la saisie manuelle des évaluations régionales.
--
-- Les résultats des évaluations régionales sont désormais calculés automatiquement à partir des notes (0066-0068).
-- La saisie manuelle de 0065 ne fait plus partie du circuit :
--   * fiches internes de l'établissement (enseignant → département → établissement) : plus de nouvelle campagne, plus de
--     saisie, de renvoi ni de publication ; les fiches existantes restent consultables (lecture seule) ;
--   * campagnes « regionale » des délégations : plus de création ni de réouverture, plus de fiche d'établissement ni de
--     synthèse, plus de publication ; l'historique reçu reste consultable.
-- Les campagnes de couverture des programmes et des heures (type « pedagogique ») sont strictement inchangées : leurs
-- appels sont transmis tels quels aux fonctions d'origine.
-- Les fonctions d'origine sont conservées sous le nom _hist_<nom> (non appelables directement) ; rien n'est supprimé.

do $$
declare f text;
begin
  foreach f in array array['er_campagne_enregistrer(integer, date, date)', 'er_fiche_ouvrir(uuid, uuid)', 'er_fiche_enregistrer(uuid, jsonb, boolean)',
    'er_fiche_rouvrir(uuid)', 'er_fiche_publier(uuid)', 'er_fiche_renvoyer(uuid, text)', 'er_departement_publier(uuid, uuid, text)',
    'er_etablissement_publier(uuid, jsonb)', 'inst_campagne_enregistrer(jsonb)', 'console_inst_campagne(jsonb)', 'inst_fiche_preparer(uuid)',
    'inst_synthese_preparer(uuid)', 'inst_fiche_publier(uuid, boolean)', 'inst_fiche_enregistrer(uuid, jsonb, boolean)'] loop
    if to_regprocedure('public._hist_' || f) is null then
      execute format('alter function public.%s rename to %I', f, '_hist_' || split_part(f, '(', 1));
    end if;
    execute format('revoke execute on function public.%s from public, anon, authenticated', '_hist_' || f);
  end loop;
end $$;

/** Message unique : où trouver désormais les résultats. */
create or replace function public._er_retire() returns void
language plpgsql volatile set search_path = '' as $$
begin
  raise exception 'La saisie manuelle des évaluations régionales est remplacée par le calcul automatique à partir des notes (Statistiques > Résultats automatiques ; délégations : Résultats scolaires). Les fiches déjà établies restent consultables.'
    using errcode = 'P0001', hint = 'saisie_regionale_retiree';
end $$;

-- 1. Fiches internes de l'établissement : écritures refusées, consultation de l'existant conservée
create or replace function public.er_campagne_enregistrer(p_trimestre int, p_ouverture date, p_cloture date) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin perform public._exiger_admin(); perform public._er_retire(); return null; end $$;
create or replace function public.er_fiche_enregistrer(p_fiche uuid, p_donnees jsonb, p_terminer boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$ begin perform public._er_retire(); return null; end $$;
create or replace function public.er_fiche_rouvrir(p_fiche uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$ begin perform public._er_retire(); return null; end $$;
create or replace function public.er_fiche_publier(p_fiche uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$ begin perform public._er_retire(); return null; end $$;
create or replace function public.er_fiche_renvoyer(p_fiche uuid, p_motif text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$ begin perform public._er_retire(); return null; end $$;
create or replace function public.er_departement_publier(p_campagne uuid, p_departement uuid, p_observations text default '') returns jsonb
language plpgsql volatile security definer set search_path = '' as $$ begin perform public._er_retire(); return null; end $$;
create or replace function public.er_etablissement_publier(p_campagne uuid, p_options jsonb default '{}'::jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$ begin perform public._er_retire(); return null; end $$;

/** Ouverture d'une fiche d'enseignant : seulement une fiche déjà créée, en lecture seule. */
create or replace function public.er_fiche_ouvrir(p_campagne uuid, p_matiere uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.er_fiches where campagne_id = p_campagne and niveau = 'enseignant' and enseignant_id = auth.uid() and matiere_id = p_matiere) then
    perform public._er_retire();
  end if;
  return public._hist_er_fiche_ouvrir(p_campagne, p_matiere) || jsonb_build_object('modifiable', false, 'retiree', true);
end $$;

-- 2. Campagnes des délégations : le type « regionale » n'est plus proposé ; le type « pedagogique » est inchangé
create or replace function public._inst_campagne_regionale(p_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$ select coalesce((select type = 'regionale' from public.inst_campagnes where id = p_id), false) $$;

create or replace function public.inst_campagne_enregistrer(p jsonb) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
begin
  if p ->> 'type' = 'regionale' or public._inst_campagne_regionale(nullif(p ->> 'id', '')::uuid) then perform public._er_retire(); end if;
  return public._hist_inst_campagne_enregistrer(p);
end $$;
create or replace function public.console_inst_campagne(p jsonb) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
begin
  if p ->> 'type' = 'regionale' or public._inst_campagne_regionale(nullif(p ->> 'id', '')::uuid) then perform public._er_retire(); end if;
  return public._hist_console_inst_campagne(p);
end $$;
create or replace function public.inst_fiche_preparer(p_campagne uuid) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
begin
  if public._inst_campagne_regionale(p_campagne) then perform public._er_retire(); end if;
  return public._hist_inst_fiche_preparer(p_campagne);
end $$;
create or replace function public.inst_synthese_preparer(p_campagne uuid) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
begin
  if public._inst_campagne_regionale(p_campagne) then perform public._er_retire(); end if;
  return public._hist_inst_synthese_preparer(p_campagne);
end $$;
create or replace function public.inst_fiche_enregistrer(p_fiche uuid, p_donnees jsonb, p_prete boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if public._inst_campagne_regionale((select campagne_id from public.inst_fiches where id = p_fiche)) then perform public._er_retire(); end if;
  return public._hist_inst_fiche_enregistrer(p_fiche, p_donnees, p_prete);
end $$;
create or replace function public.inst_fiche_publier(p_fiche uuid, p_confirmer boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if public._inst_campagne_regionale((select campagne_id from public.inst_fiches where id = p_fiche)) then perform public._er_retire(); end if;
  return public._hist_inst_fiche_publier(p_fiche, p_confirmer);
end $$;

-- Campagnes régionales encore ouvertes (aucune en production à la date de cette migration) : fermées, ce qui arrête aussi
-- les rappels automatiques ; leurs fiches et synthèses restent consultables.
update public.inst_campagnes set ouvert = false where type = 'regionale' and ouvert;

revoke execute on function public._er_retire(), public._inst_campagne_regionale(uuid) from public, anon, authenticated;
do $$
declare f text;
begin
  foreach f in array array['er_campagne_enregistrer(integer, date, date)', 'er_fiche_ouvrir(uuid, uuid)', 'er_fiche_enregistrer(uuid, jsonb, boolean)',
    'er_fiche_rouvrir(uuid)', 'er_fiche_publier(uuid)', 'er_fiche_renvoyer(uuid, text)', 'er_departement_publier(uuid, uuid, text)',
    'er_etablissement_publier(uuid, jsonb)', 'inst_campagne_enregistrer(jsonb)', 'console_inst_campagne(jsonb)', 'inst_fiche_preparer(uuid)',
    'inst_synthese_preparer(uuid)', 'inst_fiche_publier(uuid, boolean)', 'inst_fiche_enregistrer(uuid, jsonb, boolean)'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
