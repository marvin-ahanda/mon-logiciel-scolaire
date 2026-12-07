-- 0071 : actions de l'assistant des délégations (suite de scenario_oauth_delegations.sql : clés :'cle_grok' avec actions et
-- :'cle_lecture' sans actions du DDES « DDES Département Résultats » ; DRES 66666666-…-0002 de la même région).
reset role;
update public.inst_delegations set ia_categories = '{statuts,indicateurs,courriers}' where id in (:'res_ddes', :'res_dres');
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000002', false) \g /dev/null
select public.inst_ia_creer_cle('Claude DRES', true) as cle_dres_act \gset
reset role;
select set_config('app.cle_lecture', :'cle_lecture', false), set_config('app.cle_grok', :'cle_grok', false), set_config('app.cle_dres_act', :'cle_dres_act', false) \g /dev/null
set role anon;

-- Droits et refus
select pg_temp.verifier((public.api_institution_actions(:'cle_grok', 'droits', '{}') #>> '{donnees,actions_autorisees}')::boolean
    and not (public.api_institution_actions(:'cle_lecture', 'droits', '{}') #>> '{donnees,actions_autorisees}')::boolean,
  'IA délégation : l''assistant connaît ses droits (actions autorisées ou non)');
do $$ begin perform public.api_institution_actions(current_setting('app.cle_lecture'), 'envoyer_courrier', '{"objet": "X", "texte": "Y", "tous": true}');
  raise exception 'action avec accès en lecture';
exception when insufficient_privilege then raise notice 'ok : IA délégation : accès en consultation seule, aucune action possible (même l''aperçu)'; end $$;
do $$ begin perform public.api_institution_actions('nxd_' || repeat('0', 48), 'droits', '{}'); raise exception 'clé inconnue';
exception when insufficient_privilege then raise notice 'ok : IA délégation : clé inconnue refusée'; end $$;
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'supprimer_tout', '{}'); raise exception 'outil inconnu';
exception when sqlstate 'P0001' then raise notice 'ok : IA délégation : outil inconnu refusé'; end $$;

reset role;   -- vérifications dans les tables : en superutilisateur (l'accès anonyme au point d'entrée est vérifié ci-dessus)
-- DDES : courrier aux établissements désignés par leur nom
select pg_temp.verifier((select x ->> 'apercu' = 'true' and jsonb_array_length(x #> '{donnees,destinataires}') = 2 and x #>> '{donnees,type}' = 'Rappel'
     and (select count(*) from public.inst_courriers where objet = 'Réunion de rentrée') = 0
   from (select public.api_institution_actions(:'cle_grok', 'envoyer_courrier',
           '{"type": "rappel", "objet": "Réunion de rentrée", "texte": "Réunion le 10.", "destinataires": ["college resultats", "Lycée Résultats Deux"]}') x) s),
  'IA délégation : aperçu du courrier (destinataires retrouvés par leur nom), rien n''est enregistré');
-- « Envoie une note circulaire à tous les établissements » : le type est reconnu par son libellé comme par son code
select pg_temp.verifier((select x ->> 'apercu' = 'true' and x #>> '{donnees,type}' = 'Note circulaire' and jsonb_array_length(x #> '{donnees,destinataires}') = 2
   from (select public.api_institution_actions(:'cle_grok', 'envoyer_courrier', '{"type": "note circulaire", "objet": "Rentrée", "texte": "Instructions.", "tous": true}') x) s)
  and (select x #>> '{donnees,type}' = 'Note circulaire'
   from (select public.api_institution_actions(:'cle_grok', 'envoyer_courrier', '{"type": "note_circulaire", "objet": "Rentrée", "texte": "Instructions.", "tous": true}') x) s)
  and (select x #>> '{donnees,type}' = 'Note administrative'
   from (select public.api_institution_actions(:'cle_grok', 'envoyer_courrier', '{"type": "note", "objet": "Rentrée", "texte": "Instructions.", "tous": true}') x) s),
  'IA délégation : « Note circulaire » reconnue (libellé ou code), distincte de « Note administrative »');
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'envoyer_courrier', '{"objet": "A", "texte": "B", "destinataires": ["Résultats Déclaré"]}');
  raise exception 'établissement non vérifié accepté';
exception when sqlstate 'P0001' then raise notice 'ok : IA délégation : établissement au rattachement non vérifié introuvable'; end $$;
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'envoyer_courrier', '{"objet": "A", "texte": "B", "destinataires": ["Lycée Résultats Trois"]}');
  raise exception 'hors circonscription accepté';
exception when sqlstate 'P0001' then raise notice 'ok : IA délégation : établissement d''un autre département introuvable'; end $$;
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'envoyer_courrier', '{"objet": "A", "texte": "B", "destinataires": ["Résultats"]}');
  raise exception 'ambiguïté non signalée';
exception when sqlstate 'P0001' then raise notice 'ok : IA délégation : nom ambigu signalé'; end $$;
select public.api_institution_actions(:'cle_grok', 'envoyer_courrier',
  '{"type": "rappel", "objet": "Réunion de rentrée", "texte": "Réunion le 10.", "destinataires": ["college resultats", "Lycée Résultats Deux"], "confirmer": true}') as env \gset
select pg_temp.verifier((select x #>> '{donnees,reference}' like 'DDES/%' and (x #>> '{donnees,destinataires}')::jsonb ? 'Collège Résultats'
     and (select statut from public.inst_courriers where objet = 'Réunion de rentrée') = 'envoye'
     and (select count(*) from public.inst_notifications n join public.inst_courriers c on c.id = n.objet_id where c.objet = 'Réunion de rentrée') = 2
     and (select auteur from public.inst_courriers where objet = 'Réunion de rentrée') = '66666666-0000-0000-0000-000000000001'
   from (select :'env'::jsonb x) s),
  'IA délégation : courrier envoyé au nom du DDES (référence, deux destinataires notifiés), comme depuis l''écran');

-- DRES : courrier à la délégation départementale ; le DDES le lit et y répond par l'assistant
select public.api_institution_actions(:'cle_dres_act', 'envoyer_courrier',
  '{"type": "Demande de rapport", "objet": "Rapport de rentrée", "texte": "Merci de transmettre le rapport.", "tous": true, "confirmer": true}') as env2 \gset
select pg_temp.verifier((select x #>> '{donnees,reference}' like 'DRES/%' and (x #>> '{donnees,nombre_destinataires}')::int = 1 from (select :'env2'::jsonb x) s),
  'IA délégation (DRES) : courrier à toutes les délégations départementales de la région');
select pg_temp.verifier((select r ->> 'objet' = 'Rapport de rentrée' and r ->> 'expediteur' = 'DRES Région Résultats' and not (r ->> 'lu')::boolean
   from jsonb_array_elements(public.api_institution_actions(:'cle_lecture', 'courriers_recus', '{}') -> 'donnees') r where r ->> 'objet' = 'Rapport de rentrée'),
  'IA délégation : courriers reçus consultables même en lecture seule');
select public.api_institution_actions(:'cle_lecture', 'marquer_courrier_lu', jsonb_build_object('courrier', :'env2'::jsonb #>> '{donnees,reference}')) \g /dev/null
select pg_temp.verifier((select d.lu_le is not null from public.inst_courrier_destinataires d join public.inst_courriers c on c.id = d.courrier_id
   where c.objet = 'Rapport de rentrée'), 'IA délégation : courrier marqué comme lu (sans aperçu)');
select pg_temp.verifier((public.api_institution_actions(:'cle_grok', 'repondre_courrier', '{"courrier": "rapport de rentree", "message": "Rapport joint sous huitaine."}') ->> 'apercu')::boolean
    and not exists (select 1 from public.inst_courrier_reponses where texte = 'Rapport joint sous huitaine.'),
  'IA délégation : aperçu de la réponse (courrier retrouvé par son objet)');
select public.api_institution_actions(:'cle_grok', 'repondre_courrier', '{"courrier": "rapport de rentree", "message": "Rapport joint sous huitaine.", "confirmer": true}') \g /dev/null
select pg_temp.verifier(exists (select 1 from public.inst_courrier_reponses where texte = 'Rapport joint sous huitaine.' and auteur = '66666666-0000-0000-0000-000000000001')
    and exists (select 1 from public.inst_notifications where delegation_id = :'res_dres' and type = 'reponse' and titre like '%Rapport de rentrée%'),
  'IA délégation : réponse envoyée ; la DRES est notifiée');
select pg_temp.verifier((select (x #>> '{donnees,non_lues}')::int >= 1 and x #> '{donnees,notifications}' @> '[{"type": "reponse"}]'
   from (select public.api_institution_actions(:'cle_dres_act', 'notifications', '{"non_lues_seulement": true}') x) s),
  'IA délégation (DRES) : notifications non lues, dont la réponse reçue');
select public.api_institution_actions(:'cle_dres_act', 'marquer_notifications_lues', '{}') \g /dev/null
select pg_temp.verifier(not exists (select 1 from public.inst_notifications where delegation_id = :'res_dres' and lu_le is null),
  'IA délégation (DRES) : toutes les notifications marquées comme lues');
select public.api_institution_actions(:'cle_dres_act', 'archiver_courrier', '{"courrier": "Rapport de rentrée", "confirmer": true}') \g /dev/null
select pg_temp.verifier((select statut from public.inst_courriers where objet = 'Rapport de rentrée') = 'archive', 'IA délégation (DRES) : courrier envoyé archivé');

-- Relance des établissements en retard (campagne pédagogique) ; collaborateur sans la permission « examen » refusé
reset role;
insert into public.inst_campagnes (niveau, type, exercice_libelle, periode, ouverture, echeance, departement_id)
values ('etablissement', 'pedagogique', '2039-2040', 't1', public._aujourdhui() - 30, public._aujourdhui() - 5, :'res_dep');
select public.api_institution_actions(:'cle_grok', 'relancer', '{"periode": "t1", "annee_scolaire": "2039-2040"}') as rel \gset
select pg_temp.verifier((select (x ->> 'apercu')::boolean and (x #>> '{donnees,nombre}')::int = 2 and (x #> '{donnees,destinataires}') ? 'Lycée Résultats Deux'
     and not ((x #> '{donnees,destinataires}') ? 'Collège Résultats Déclaré')
   from (select :'rel'::jsonb x) s),
  'IA délégation : aperçu de la relance (fiches attendues en retard, établissements non vérifiés exclus)');
select public.api_institution_actions(:'cle_grok', 'relancer', '{"periode": "t1", "annee_scolaire": "2039-2040", "cibles": ["Lycée Résultats Deux"], "confirmer": true}') as rel2 \gset
select pg_temp.verifier((:'rel2'::jsonb #>> '{donnees,relances_envoyees}')::int = 1
    and exists (select 1 from public.inst_notifications n join public.etablissements e on e.id = n.etablissement_id
                 where e.nom = 'Lycée Résultats Deux' and n.type = 'relance' and n.titre like '%T1 2039-2040%'),
  'IA délégation : relance envoyée à l''établissement désigné');
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'relancer', '{"type": "regionale"}'); raise exception 'régionale';
exception when sqlstate 'P0001' then raise notice 'ok : IA délégation : pas de relance pour les évaluations régionales (calcul automatique)'; end $$;

reset role;
insert into auth.users (id, email) values ('66666666-0000-0000-0000-000000000009', 'collab.resultats@example.com') on conflict do nothing;
insert into public.inst_membres (delegation_id, user_id, role, permissions) values (:'res_ddes', '66666666-0000-0000-0000-000000000009', 'collaborateur', '{courriers}');
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000009', false) \g /dev/null
select public.inst_ia_creer_cle('Claude collaborateur', true) as cle_collab \gset
reset role; select set_config('app.cle_collab', :'cle_collab', false) \g /dev/null
do $$ begin perform public.api_institution_actions(current_setting('app.cle_collab'), 'relancer', '{"periode": "t1", "annee_scolaire": "2039-2040", "confirmer": true}');
  raise exception 'permission ignorée';
exception when insufficient_privilege then raise notice 'ok : IA délégation : un collaborateur sans la permission « examen » ne peut pas relancer (mêmes règles qu''à l''écran)'; end $$;

reset role;
update public.inst_delegations set ia_categories = '{statuts,indicateurs}' where id = :'res_ddes';
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'courriers_recus', '{}'); raise exception 'catégorie';
exception when insufficient_privilege then raise notice 'ok : IA délégation : catégorie « courriers » exigée'; end $$;
reset role;
update public.inst_delegations set ia_categories = '{statuts,indicateurs}' where id = :'res_ddes';
select pg_temp.verifier((select count(*) from public.inst_journal where objet = 'mcp' and objet_id = :'res_ddes' and details ->> 'outil' = 'envoyer_courrier' and (details ->> 'confirme')::boolean) = 1,
  'IA délégation : appels journalisés (action confirmée tracée)');
do $$ begin set local role authenticated; perform public.api_institution_actions(current_setting('app.cle_grok'), 'droits', '{}'); raise exception 'authenticated';
exception when insufficient_privilege then raise notice 'ok : IA délégation : point d''entrée réservé au serveur MCP'; end $$;
