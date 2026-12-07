-- 0072 : examen des fiches, synthèse, campagnes et accès exceptionnels par l'assistant (suite de scenario_ia_delegations_actions.sql :
-- clés :'cle_grok' (DDES, actions), :'cle_lecture' (DDES, lecture), :'cle_dres_act' (DRES, actions), :'cle_collab' (collaborateur « courriers »),
-- campagne pédagogique T1 2039-2040 des établissements du département « res_dep »).
reset role;
update public.inst_delegations set ia_categories = '{statuts,indicateurs,courriers}' where id in (:'res_ddes', :'res_dres');
-- Fiche T1 2039-2040 du Collège Résultats, publiée vers la DDES
insert into public.inst_fiches (niveau, campagne_id, etablissement_id, departement_id, region_id, exercice_libelle, periode, brouillon, statut, version_courante)
select 'etablissement', c.id, :'re', :'res_dep', :'res_region', '2039-2040', 't1', '{}', 'publiee', 1
  from public.inst_campagnes c where c.niveau = 'etablissement' and c.exercice_libelle = '2039-2040' and c.periode = 't1' returning id as fiche_re \gset
insert into public.inst_fiche_versions (fiche_id, version, donnees, indicateurs, anomalies, destinataire_id, departement_id, region_id, en_retard, publie_par)
values (:'fiche_re', 1, '{}', '{}', '[]', :'res_ddes', :'res_dep', :'res_region', false, '66666666-0000-0000-0000-000000000003');

-- 1. Examen d'une fiche reçue (DDES)
do $$ begin perform public.api_institution_actions(current_setting('app.cle_lecture'), 'commenter_fiche', '{"nom": "Collège Résultats", "periode": "t1", "annee_scolaire": "2039-2040", "texte": "Merci"}');
  raise exception 'lecture seule';
exception when insufficient_privilege then raise notice 'ok : IA délégation : pas d''examen de fiche avec un accès en consultation seule'; end $$;
select pg_temp.verifier((select (x ->> 'apercu')::boolean and x #>> '{donnees,fiche}' = 'Collège Résultats' and x #>> '{donnees,statut_actuel}' = 'publiee'
     and not exists (select 1 from public.inst_commentaires where fiche_id = :'fiche_re')
   from (select public.api_institution_actions(:'cle_grok', 'commenter_fiche', '{"nom": "college resultats", "periode": "t1", "annee_scolaire": "2039-2040", "texte": "Bien reçu."}') x) s),
  'IA délégation : aperçu du commentaire sur la fiche reçue (désignée par le nom de l''établissement)');
select public.api_institution_actions(:'cle_grok', 'commenter_fiche', '{"nom": "college resultats", "periode": "t1", "annee_scolaire": "2039-2040", "texte": "Bien reçu.", "confirmer": true}') \g /dev/null
select pg_temp.verifier(exists (select 1 from public.inst_commentaires where fiche_id = :'fiche_re' and type = 'commentaire' and texte = 'Bien reçu.' and auteur = '66666666-0000-0000-0000-000000000001')
    and exists (select 1 from public.inst_notifications where etablissement_id = :'re' and type = 'commentaire'),
  'IA délégation : commentaire enregistré au nom du DDES ; l''établissement est notifié');
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'commenter_fiche', '{"nom": "Lycée Résultats Deux", "periode": "t1", "annee_scolaire": "2039-2040", "texte": "x"}');
  raise exception 'fiche non publiée';
exception when sqlstate 'P0001' then raise notice 'ok : IA délégation : établissement sans fiche publiée introuvable'; end $$;
select public.api_institution_actions(:'cle_grok', 'demander_correction',
  '{"nom": "Collège Résultats", "periode": "t1", "annee_scolaire": "2039-2040", "texte": "Les heures de 6e sont incohérentes.", "elements": ["heures 6e"], "confirmer": true}') \g /dev/null
select pg_temp.verifier((select statut from public.inst_fiches where id = :'fiche_re') = 'correction_demandee'
    and exists (select 1 from public.inst_commentaires where fiche_id = :'fiche_re' and type = 'correction' and elements = '{heures 6e}'),
  'IA délégation : correction demandée (fiche rouverte pour l''établissement)');
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'demander_correction', '{"nom": "Collège Résultats", "periode": "t1", "annee_scolaire": "2039-2040", "texte": "Encore une fois"}');
  raise exception 'double correction';
exception when sqlstate 'P0001' then raise notice 'ok : IA délégation : pas de deuxième demande de correction en cours'; end $$;
update public.inst_fiches set statut = 'republiee', version_courante = 2 where id = :'fiche_re';
insert into public.inst_fiche_versions (fiche_id, version, donnees, indicateurs, anomalies, destinataire_id, departement_id, region_id, en_retard, publie_par)
values (:'fiche_re', 2, '{}', '{}', '[]', :'res_ddes', :'res_dep', :'res_region', false, '66666666-0000-0000-0000-000000000003');
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'marquer_fiche_examinee', '{"nom": "Collège Résultats", "periode": "t1", "annee_scolaire": "2039-2040", "appreciation": "Merveilleux"}');
  raise exception 'appréciation inventée';
exception when sqlstate 'P0001' then raise notice 'ok : IA délégation : appréciation inconnue refusée (liste proposée)'; end $$;
select code as appr_code, libelle as appr_libelle from public.inst_appreciations where actif order by ordre limit 1 \gset
select public.api_institution_actions(:'cle_grok', 'marquer_fiche_examinee',
  jsonb_build_object('nom', 'Collège Résultats', 'periode', 't1', 'annee_scolaire', '2039-2040', 'appreciation', lower(:'appr_libelle'), 'confirmer', true)) \g /dev/null
select pg_temp.verifier((select statut = 'examinee' and appreciation = :'appr_code' from public.inst_fiches where id = :'fiche_re'),
  'IA délégation : fiche republiée marquée examinée, appréciation retrouvée par son libellé');
do $$ begin perform public.api_institution_actions(current_setting('app.cle_collab'), 'marquer_fiche_examinee', '{"nom": "Collège Résultats", "periode": "t1", "annee_scolaire": "2039-2040"}');
  raise exception 'permission ignorée';
exception when insufficient_privilege then raise notice 'ok : IA délégation : collaborateur sans la permission « examen » refusé dès l''aperçu'; end $$;

-- 2. Synthèse départementale : rédaction, publication vers la DRES, examen par la DRES
insert into public.inst_campagnes (niveau, type, exercice_libelle, periode, ouverture, echeance, region_id)
values ('departement', 'pedagogique', '2039-2040', 't1', public._aujourdhui() - 10, public._aujourdhui() + 10, :'res_region');
select pg_temp.verifier((select x #>> '{donnees,statut}' = 'non_commencee' and (x #>> '{donnees,documents_recus}')::int = 1 and (x #>> '{donnees,documents_attendus}')::int = 2
     and x #>> '{donnees,avertissement}' like '1 document(s)%'
   from (select public.api_institution_actions(:'cle_lecture', 'ma_synthese', '{"periode": "t1", "annee_scolaire": "2039-2040"}') x) s),
  'IA délégation : état de la synthèse consultable (documents reçus et attendus, consolidation partielle signalée)');
select pg_temp.verifier((public.api_institution_actions(:'cle_grok', 'rediger_synthese', '{"periode": "t1", "annee_scolaire": "2039-2040", "observations": "Bonne couverture."}') ->> 'apercu')::boolean
    and not exists (select 1 from public.inst_fiches where delegation_id = :'res_ddes'),
  'IA délégation : aperçu de la synthèse, rien n''est créé');
select public.api_institution_actions(:'cle_grok', 'rediger_synthese',
  '{"periode": "t1", "annee_scolaire": "2039-2040", "observations": "Bonne couverture.", "recommandations": "Renforcer les TP.", "confirmer": true}') \g /dev/null
select pg_temp.verifier((select statut = 'brouillon' and brouillon ->> 'observations' = 'Bonne couverture.' and brouillon ->> 'recommandations' = 'Renforcer les TP.'
     and brouillon ? 'responsable' from public.inst_fiches where delegation_id = :'res_ddes'),
  'IA délégation : synthèse enregistrée en brouillon (champs fusionnés avec le modèle)');
select public.api_institution_actions(:'cle_grok', 'rediger_synthese', '{"periode": "t1", "annee_scolaire": "2039-2040", "difficultes": "Retards.", "confirmer": true}') \g /dev/null
select pg_temp.verifier((select brouillon ->> 'observations' = 'Bonne couverture.' and brouillon ->> 'difficultes' = 'Retards.' from public.inst_fiches where delegation_id = :'res_ddes'),
  'IA délégation : une nouvelle rédaction complète la synthèse sans effacer les autres champs');
select public.api_institution_actions(:'cle_grok', 'publier_synthese', '{"periode": "t1", "annee_scolaire": "2039-2040", "confirmer": true}') as pub \gset
select pg_temp.verifier((select statut = 'publiee' and version_courante = 1 from public.inst_fiches where delegation_id = :'res_ddes')
    and (select destinataire_id from public.inst_fiche_versions v join public.inst_fiches f on f.id = v.fiche_id where f.delegation_id = :'res_ddes') = :'res_dres'
    and :'pub'::jsonb #>> '{donnees,destinataire}' = 'DRES Région Résultats',
  'IA délégation : synthèse publiée vers la délégation régionale');
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'rediger_synthese', '{"periode": "t1", "annee_scolaire": "2039-2040", "observations": "x"}');
  raise exception 'synthèse publiée modifiée';
exception when sqlstate 'P0001' then raise notice 'ok : IA délégation : synthèse publiée non modifiable sans demande de correction'; end $$;
select public.api_institution_actions(:'cle_dres_act', 'marquer_fiche_examinee', '{"nom": "Département Résultats", "periode": "t1", "annee_scolaire": "2039-2040", "confirmer": true}') \g /dev/null
select pg_temp.verifier((select statut from public.inst_fiches where delegation_id = :'res_ddes') = 'examinee',
  'IA délégation (DRES) : synthèse départementale reçue marquée examinée (désignée par le département)');

-- 3. Campagnes (titulaire seulement)
select pg_temp.verifier((select (x #>> '{donnees,peut_modifier}')::boolean and x #> '{donnees,campagnes_de_mes_destinataires}' @> '[{"annee_scolaire": "2039-2040", "periode": "t1"}]'
   from (select public.api_institution_actions(:'cle_lecture', 'campagnes', '{}') x) s), 'IA délégation : campagnes consultables');
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'enregistrer_campagne', '{"periode": "t2", "annee_scolaire": "2040-2041", "ouverture": "2041-01-10", "echeance": "2041-01-05"}');
  raise exception 'dates incohérentes';
exception when sqlstate 'P0001' then raise notice 'ok : IA délégation : dates incohérentes signalées dès l''aperçu'; end $$;
select pg_temp.verifier((select x #>> '{donnees,operation}' = 'création' and (x ->> 'apercu')::boolean from (select public.api_institution_actions(:'cle_grok', 'enregistrer_campagne',
     '{"periode": "t2", "annee_scolaire": "2040-2041", "ouverture": "2041-01-10", "echeance": "2041-02-10"}') x) s)
    and not exists (select 1 from public.inst_campagnes where exercice_libelle = '2040-2041'),
  'IA délégation : aperçu de création de campagne, rien n''est créé');
select public.api_institution_actions(:'cle_grok', 'enregistrer_campagne', '{"periode": "t2", "annee_scolaire": "2040-2041", "ouverture": "2041-01-10", "echeance": "2041-02-10", "confirmer": true}') \g /dev/null
select public.api_institution_actions(:'cle_grok', 'enregistrer_campagne', '{"periode": "t2", "annee_scolaire": "2040-2041", "prolongation": "2041-02-20", "confirmer": true}') as camp2 \gset
select pg_temp.verifier((select count(*) = 1 and bool_and(niveau = 'etablissement' and departement_id = :'res_dep' and delegation_id = :'res_ddes' and ouverture = '2041-01-10'
       and echeance = '2041-02-10' and prolongation = '2041-02-20') from public.inst_campagnes where exercice_libelle = '2040-2041')
    and :'camp2'::jsonb #>> '{donnees,operation}' = 'modification',
  'IA délégation : campagne créée pour les établissements du département, puis prolongée sans perdre ses dates');
do $$ begin perform public.api_institution_actions(current_setting('app.cle_collab'), 'enregistrer_campagne', '{"periode": "t3", "annee_scolaire": "2040-2041", "ouverture": "2041-04-01", "echeance": "2041-05-01"}');
  raise exception 'collaborateur';
exception when insufficient_privilege then raise notice 'ok : IA délégation : seul le titulaire fixe les campagnes'; end $$;
-- 0075 : la DRES fixe aussi la campagne de sa propre synthèse régionale (pour = ma_synthese)
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'enregistrer_campagne', '{"pour": "ma_synthese", "periode": "t2", "annee_scolaire": "2040-2041", "ouverture": "2041-03-01", "echeance": "2041-03-20"}');
  raise exception 'DDES';
exception when insufficient_privilege then raise notice 'ok : IA délégation : seule une DRES fixe la campagne de sa synthèse régionale'; end $$;
select pg_temp.verifier((select x #>> '{donnees,operation}' = 'création' and (x ->> 'apercu')::boolean from (select public.api_institution_actions(:'cle_dres_act', 'enregistrer_campagne',
     '{"pour": "ma_synthese", "periode": "t2", "annee_scolaire": "2040-2041", "ouverture": "2041-03-01", "echeance": "2041-03-20"}') x) s)
    and not exists (select 1 from public.inst_campagnes where exercice_libelle = '2040-2041' and niveau = 'region'),
  'IA délégation (DRES) : aperçu de la campagne de sa synthèse régionale, rien n''est créé');
select public.api_institution_actions(:'cle_dres_act', 'enregistrer_campagne', '{"pour": "ma_synthese", "periode": "t2", "annee_scolaire": "2040-2041", "ouverture": "2041-03-01", "echeance": "2041-03-20", "confirmer": true}') \g /dev/null
select public.api_institution_actions(:'cle_dres_act', 'enregistrer_campagne', '{"pour": "ma_synthese", "periode": "t2", "annee_scolaire": "2040-2041", "prolongation": "2041-03-31", "confirmer": true}') as campr \gset
select pg_temp.verifier((select count(*) = 1 and bool_and(region_id = :'res_region' and departement_id is null and delegation_id = :'res_dres' and ouverture = '2041-03-01'
       and echeance = '2041-03-20' and prolongation = '2041-03-31') from public.inst_campagnes where exercice_libelle = '2040-2041' and niveau = 'region')
    and :'campr'::jsonb #>> '{donnees,operation}' = 'modification'
    and (public.api_institution_actions(:'cle_dres_act', 'campagnes', '{}') #> '{donnees,campagnes_de_ma_synthese}') @> '[{"annee_scolaire": "2040-2041", "periode": "t2"}]',
  'IA délégation (DRES) : campagne de sa synthèse régionale créée dans sa région, prolongée, puis visible dans ses campagnes');

-- 4. Accès exceptionnels (DRES, titulaire)
do $$ begin perform public.api_institution_actions(current_setting('app.cle_grok'), 'acces_exceptionnels', '{}'); raise exception 'DDES';
exception when insufficient_privilege then raise notice 'ok : IA délégation : accès exceptionnels réservés aux délégations régionales'; end $$;
select public.api_institution_actions(:'cle_dres_act', 'accorder_acces_exceptionnel', '{"etablissement": "Lycée Résultats Deux", "jours": 10, "motif": "Contrôle de cohérence", "confirmer": true}') \g /dev/null
select pg_temp.verifier(exists (select 1 from public.inst_derogations g join public.etablissements e on e.id = g.etablissement_id
     where g.delegation_id = :'res_dres' and e.nom = 'Lycée Résultats Deux' and g.revoquee_le is null and g.fin > now() + interval '9 days')
    and exists (select 1 from public.inst_notifications where delegation_id = :'res_ddes' and type = 'derogation'),
  'IA délégation (DRES) : accès exceptionnel accordé ; la DDES est prévenue');
select pg_temp.verifier((public.api_institution_actions(:'cle_dres_act', 'acces_exceptionnels', '{}') #> '{donnees,acces}') @> '[{"etablissement": "Lycée Résultats Deux", "actif": true}]',
  'IA délégation (DRES) : accès exceptionnels consultables');
select public.api_institution_actions(:'cle_dres_act', 'retirer_acces_exceptionnel', '{"etablissement": "lycee resultats deux", "confirmer": true}') \g /dev/null
select pg_temp.verifier(not exists (select 1 from public.inst_derogations where delegation_id = :'res_dres' and revoquee_le is null),
  'IA délégation (DRES) : accès exceptionnel retiré');
select pg_temp.verifier((public.api_institution_actions(:'cle_grok', 'notifications', '{}') #>> '{donnees,non_lues}')::int >= 1,
  'IA délégation : les outils du lot 2 restent disponibles');
reset role;
update public.inst_delegations set ia_categories = '{statuts,indicateurs}' where id = :'res_ddes';
