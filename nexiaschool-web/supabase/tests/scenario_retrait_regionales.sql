-- 0069 : retrait de la saisie manuelle des évaluations régionales (remplacée par les résultats automatiques).
-- Suite de scenario_evaluations_regionales.sql (historique établi avant le retrait) : toute écriture est refusée avec un
-- message qui renvoie vers les résultats automatiques ; l'historique reste consultable ; les campagnes pédagogiques sont
-- inchangées ; les fonctions d'origine (_hist_*) ne sont pas appelables.
create or replace function pg_temp.retiree(p_sql text, p_message text) returns void language plpgsql as $$
declare v_hint text;
begin
  execute p_sql;
  raise exception 'ÉCHEC : %', p_message;
exception when sqlstate 'P0001' then
  get stacked diagnostics v_hint = pg_exception_hint;
  if sqlerrm like 'ÉCHEC%' or v_hint is distinct from 'saisie_regionale_retiree' or sqlerrm not like '%Résultats automatiques%' then raise; end if;
  raise notice 'ok : %', p_message;
end $$;

-- 1. Enseignante : sa fiche reste lisible, plus aucune saisie
set role authenticated;
select pg_temp.etre(:'mbida') \g /dev/null
select pg_temp.retiree(format('select public.er_fiche_enregistrer(%L, %L)', :'efiche', '{"lignes": []}'), 'retrait : saisie d''une fiche d''enseignant refusée');
select pg_temp.retiree(format('select public.er_fiche_rouvrir(%L)', :'efiche'), 'retrait : réouverture d''une fiche refusée');
select pg_temp.retiree(format('select public.er_fiche_publier(%L)', :'efiche'), 'retrait : transmission d''une fiche refusée');
select pg_temp.retiree(format('select public.er_fiche_ouvrir(%L, %L)', :'ecamp', :'phy'), 'retrait : plus de création de fiche d''enseignant');
select public.er_fiche_ouvrir(:'ecamp', :'hist') as fo2 \gset
select pg_temp.verifier(:'fo2'::jsonb ->> 'id' = :'efiche' and (:'fo2'::jsonb ->> 'modifiable')::boolean = false and (:'fo2'::jsonb ->> 'retiree')::boolean
  and jsonb_array_length(:'fo2'::jsonb -> 'donnees' -> 'lignes') = 2,
  'retrait : la fiche déjà établie s''ouvre en lecture seule, avec ses lignes');
select pg_temp.verifier(public.er_fiche_lire(:'efiche') ->> 'id' = :'efiche' and jsonb_array_length(public.er_accueil() -> 'campagnes') >= 1,
  'retrait : historique de l''enseignante consultable (tableau de bord et fiche)');

-- 2. Administration de l'établissement : plus de campagne interne ni de publication ; les niveaux d'examen restent réglables
select pg_temp.etre(:'E1') \g /dev/null
select pg_temp.retiree('select public.er_campagne_enregistrer(2, public._aujourdhui(), public._aujourdhui() + 10)', 'retrait : nouvelle campagne interne refusée');
select pg_temp.retiree(format('select public.er_fiche_renvoyer(%L, %L)', :'efiche', 'à revoir'), 'retrait : renvoi d''une fiche refusé');
select pg_temp.retiree(format('select public.er_departement_publier(%L, %L)', :'ecamp', :'dep_h'), 'retrait : fiche du département non publiable');
select pg_temp.retiree(format('select public.er_etablissement_publier(%L)', :'ecamp'), 'retrait : fiche de l''établissement non publiable');
select pg_temp.verifier(public.er_etablissement_suivi(:'ecamp') is not null and public.er_departement_suivi(:'ecamp', :'dep_h') is not null,
  'retrait : suivi de l''établissement et du département consultables');
select pg_temp.verifier((public.er_niveaux_definir(array['3e', '1re', 'Form 5']) -> 'niveaux') @> '[{"niveau": "Form 5", "examen": true}]'
  and (public.er_niveaux_definir(null) ->> 'personnalise')::boolean = false,
  'retrait : les classes d''examen restent réglables (elles servent aux résultats automatiques)');
select pg_temp.retiree(format('select public.inst_fiche_preparer(%L)', :'rcamp'), 'retrait : fiche régionale pour la délégation non préparable');
select pg_temp.retiree(format('select public.inst_fiche_enregistrer(%L, %L)', :'rfiche', '{}'), 'retrait : fiche régionale pour la délégation non modifiable');
select pg_temp.retiree(format('select public.inst_fiche_publier(%L, true)', :'rfiche'), 'retrait : fiche régionale pour la délégation non publiable');
select pg_temp.verifier(public.inst_fiche_lire(:'rfiche') -> 'brouillon' ->> 'type' = 'regionale',
  'retrait : la fiche régionale déjà transmise reste consultable');

-- 3. Délégations : plus de campagne « regionale » ; l'historique reçu reste consultable ; le pédagogique est inchangé
select pg_temp.etre(:'D1N') \g /dev/null
select pg_temp.retiree(format('select public.inst_synthese_preparer(%L)', :'rcamp_d'), 'retrait : synthèse départementale régionale non préparable');
select pg_temp.retiree('select public.inst_campagne_enregistrer(''{"type": "regionale", "exercice": "2028-2029", "periode": "t1", "ouverture": "2028-10-01", "echeance": "2028-10-20"}'')',
  'retrait : la DDES ne peut plus créer de campagne régionale');
select pg_temp.verifier((public.inst_consolidation(:'rcamp') -> 'indicateurs' -> 'reussite_total' ->> 'taux')::numeric = 60.87,
  'retrait : consolidation régionale déjà reçue consultable par la DDES');
select pg_temp.etre(:'R1') \g /dev/null
select pg_temp.verifier((public.inst_consolidation(:'rcamp_d') ->> 'recus')::int = 1, 'retrait : historique régional consultable par la DRES');
select pg_temp.etre(:'P') \g /dev/null
select pg_temp.retiree('select public.console_inst_campagne(jsonb_build_object(''niveau'', ''etablissement'', ''type'', ''regionale'', ''exercice'', ''2028-2029'', ''periode'', ''t1'', ''ouverture'', public._aujourdhui(), ''echeance'', public._aujourdhui() + 10))',
  'retrait : la console ne crée plus de campagne régionale');
select pg_temp.retiree(format('select public.console_inst_campagne(jsonb_build_object(''id'', %L, ''ouverture'', public._aujourdhui(), ''echeance'', public._aujourdhui() + 30))', :'rcamp'),
  'retrait : une campagne régionale existante n''est plus rouverte ni prolongée');
do $$ begin
  if public.console_inst_campagne(jsonb_build_object('niveau', 'etablissement', 'type', 'pedagogique', 'exercice', '2028-2029', 'periode', 't1',
       'ouverture', public._aujourdhui(), 'echeance', public._aujourdhui() + 10)) is null then raise exception 'ÉCHEC : campagne pédagogique'; end if;
  raise exception 'ANNULER';
exception when sqlstate 'P0001' then if sqlerrm <> 'ANNULER' then raise; end if; raise notice 'ok : retrait : les campagnes pédagogiques se créent comme avant';
end $$;

-- 4. Droits : fonctions d'origine inaccessibles ; points d'entrée réservés aux comptes connectés
reset role;
select pg_temp.verifier(not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like '\_hist\_%'
    and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute')))
  and (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like '\_hist\_%') = 14,
  'retrait : les 14 fonctions d''origine sont conservées mais non appelables');
select pg_temp.verifier(has_function_privilege('authenticated', 'public.er_fiche_enregistrer(uuid, jsonb, boolean)', 'execute')
  and not has_function_privilege('anon', 'public.er_fiche_enregistrer(uuid, jsonb, boolean)', 'execute')
  and not has_function_privilege('anon', 'public.inst_campagne_enregistrer(jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public._er_retire()', 'execute'),
  'retrait : points d''entrée réservés aux comptes connectés');
-- la migration ferme les campagnes régionales encore ouvertes (rappels arrêtés), sans toucher aux campagnes pédagogiques
select count(*) filter (where type = 'pedagogique' and ouvert) as ped_ouvertes from public.inst_campagnes \gset
update public.inst_campagnes set ouvert = false where type = 'regionale' and ouvert;
select pg_temp.verifier(not exists (select 1 from public.inst_campagnes where type = 'regionale' and ouvert)
  and (select count(*) filter (where type = 'pedagogique' and ouvert) from public.inst_campagnes) = :ped_ouvertes,
  'retrait : campagnes régionales fermées, campagnes pédagogiques inchangées');
