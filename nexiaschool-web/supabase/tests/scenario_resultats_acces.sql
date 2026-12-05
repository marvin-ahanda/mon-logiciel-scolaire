-- 0067 : consultation des résultats automatiques par l'établissement, la DDES et la DRES.
-- Suite de scenario_resultats.sql (Collège Résultats « re », département « res_dep », DDES « res_ddes », région « res_region »).
-- État hérité pour re (2030-2031) : T1 officiel version 2 (6 élèves classés, 5 admis), évaluation régionale s2 version 2.
reset role;
insert into auth.users (id, email) values ('66666666-0000-0000-0000-000000000002', 'dres.resultats@example.com'),
  ('66666666-0000-0000-0000-000000000003', 'admin.resultats@example.com') on conflict do nothing;
insert into public.inst_delegations (niveau, region_id, nom) values ('region', :'res_region', 'DRES Région Résultats') returning id as res_dres \gset
insert into public.inst_membres (delegation_id, user_id, role) values (:'res_dres', '66666666-0000-0000-0000-000000000002', 'titulaire');
insert into public.personnels (id, etablissement_id, nom, role, code_hash) values ('66666666-0000-0000-0000-000000000003', :'re', 'Admin', 'admin', 'x');
insert into public.inst_departements (region_id, nom, nom_norm) values (:'res_region', 'Département Résultats B', 'departementresultatsb') returning id as res_dep_b \gset
create or replace function pg_temp.ecole(p_nom text, p_dep uuid, p_statut text) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into public.etablissements (nom, nom_normalise, code_hash, departement_id, rattachement_statut) values (p_nom, public._normaliser(p_nom), 'x', p_dep, p_statut)
  returning id into v;
  insert into public.fonctions_etablissement (etablissement_id, fonction, active) values (v, 'plafonds', true);
  update public.etablissements set offre = 'premium', offre_expire_le = null where id = v;
  insert into public.exercices (etablissement_id, libelle, actif) values (v, '2030-2031', true);
  return v;
end $$;
create or replace function pg_temp.classe(p_etab uuid, p_libelle text, p_niveau text, p_matiere text, p_eleves text[]) returns void language plpgsql as $$
declare c uuid; m uuid; x uuid := (select id from public.exercices where etablissement_id = p_etab);
begin
  insert into public.classes (etablissement_id, libelle, niveau) values (p_etab, p_libelle, p_niveau) returning id into c;
  select id into m from public.matieres where etablissement_id = p_etab and libelle = p_matiere;
  if m is null then insert into public.matieres (etablissement_id, code, libelle) values (p_etab, left(upper(public._normaliser(p_matiere)), 10), p_matiere) returning id into m; end if;
  insert into public.attributions (etablissement_id, exercice_id, classe_id, matiere_id, coefficient) values (p_etab, x, c, m, 2);
  insert into public.eleves (etablissement_id, matricule, nom, sexe) select p_etab, split_part(e, ':', 1), 'Élève', split_part(e, ':', 2) from unnest(p_eleves) e;
  insert into public.inscriptions (etablissement_id, exercice_id, classe_id, eleve_id)
  select p_etab, x, c, id from public.eleves where etablissement_id = p_etab and matricule in (select split_part(e, ':', 1) from unnest(p_eleves) e);
end $$;
-- R2 (même département, vérifié) : provisoire — 6e : P1 (F) 14, P2 (M) 6 → 2 classés, 1 admis
select pg_temp.ecole('Lycée Résultats Deux', :'res_dep', 'verifie') as r2 \gset
select pg_temp.classe(:'r2', '6e Unique', '6e', 'Mathématiques', array['P1:F', 'P2:M']) \g /dev/null
select pg_temp.note(:'r2', 'P1', 'MATHEMATIQ', 1, 14), pg_temp.note(:'r2', 'P2', 'MATHEMATIQ', 1, 6) \g /dev/null
-- R4 (même département, rattachement seulement déclaré) : exclu
select pg_temp.ecole('Collège Résultats Déclaré', :'res_dep', 'declare') as r4 \gset
select pg_temp.classe(:'r4', '6e X', '6e', 'Mathématiques', array['Q1:F']) \g /dev/null
select pg_temp.note(:'r4', 'Q1', 'MATHEMATIQ', 1, 18) \g /dev/null
select set_config('app.r4', :'r4', false), set_config('app.re', :'re', false), set_config('app.dep_b', :'res_dep_b', false) \g /dev/null

set role authenticated;
-- 1. Établissement
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000003', false) \g /dev/null
select public.res_etablissement() as e1 \gset
select set_config('app.e1', :'e1', false) \g /dev/null
select pg_temp.verifier((select v ->> 'periode' = 't1' and v ->> 'statut' = 'officiel' and (v -> 'total' ->> 'valides')::int = 6 and (v -> 'total' ->> 'admis')::int = 5
     and (v -> 'total' ->> 'taux')::numeric = 83.33 and jsonb_array_length(v -> 'lignes') = 3
     and (select count(*) from jsonb_array_elements(v -> 'periodes') p where p ->> 'statut' = 'officiel') = 1
     and (select p ->> 'statut' from jsonb_array_elements(v -> 'periodes') p where p ->> 'periode' = 't2') = 'indisponible'
   from (select current_setting('app.e1')::jsonb v) x),
  'établissement : T1 officiel par défaut, 5 admis sur 6 (83,33 %), détail par classe, T2 indisponible');
select pg_temp.verifier((select (v -> 'niveaux' -> 0 ->> 'niveau') = '6e' and (v -> 'niveaux' -> 0 ->> 'valides')::int = 4 and (v -> 'niveaux' -> 0 ->> 'taux')::numeric = 75
     and (v -> 'examens' ->> 'valides')::int = 2 and (v -> 'examens' ->> 'taux')::numeric = 100 and jsonb_array_length(v -> 'courbe') = 4
     and (select count(*) from jsonb_array_elements(v -> 'versions')) = 2
   from (select current_setting('app.e1')::jsonb v) x),
  'établissement : niveau 6e pondéré (75 %), classes d''examen (100 %), courbe des 4 périodes, historique des versions');
select pg_temp.verifier((public.res_etablissement(null, 'trimestriel', 't1', '{"examen": true}') -> 'total' ->> 'valides')::int = 2,
  'établissement : filtre « classes d''examen »');
select public.res_reglages_enregistrer(true) \g /dev/null
select pg_temp.verifier((public.res_etablissement(null, 'trimestriel', 't1') -> 'total' ->> 'valides')::int = 5, 'établissement : réglage « exclure les incomplets » pris en compte');
select public.res_reglages_enregistrer(false) \g /dev/null
do $$ begin perform public.res_etablissement(null, 'trimestriel', 's9'); raise exception 'période inconnue';
exception when sqlstate '22023' then raise notice 'ok : période inconnue refusée'; end $$;
do $$ begin perform public.res_delegation(); raise exception 'admin lit la délégation';
exception when insufficient_privilege then raise notice 'ok : un établissement n''accède pas aux résultats des délégations'; end $$;

-- 2. DRES : séquences régionales (la région avait été réglée sur 1, 3, 5)
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
do $$ begin perform public.res_sequences_regionales_regler('{2,4}'); raise exception 'DDES règle';
exception when insufficient_privilege then raise notice 'ok : seule la DRES règle les séquences régionales'; end $$;
do $$ begin perform public.res_etablissement(); raise exception 'DDES lit établissement';
exception when insufficient_privilege then raise notice 'ok : une délégation n''ouvre pas la vue interne d''un établissement'; end $$;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000002', false) \g /dev/null
select pg_temp.verifier(public.res_sequences_regionales_regler('{6,2,4,2}') -> 'sequences' = '[2, 4, 6]', 'DRES : séquences régionales réglées (dédoublonnées, triées)');
do $$ begin perform public.res_sequences_regionales_regler('{7}'); raise exception 'séquence 7';
exception when sqlstate '22023' then raise notice 'ok : séquence régionale hors 1-6 refusée'; end $$;
reset role;
select pg_temp.verifier((select count(*) from public.res_versions where etablissement_id = :'re') = 4, 'DRES : réglage sans création de version inutile');
-- R3 (autre département de la région) : 3e — Z1 (M) Math 12 et 13 ; T1 verrouillé → officiel
select pg_temp.ecole('Lycée Résultats Trois', :'res_dep_b', 'verifie') as r3 \gset
select pg_temp.classe(:'r3', '3e Unique', '3e', 'mathematiques', array['Z1:M']) \g /dev/null
select pg_temp.note(:'r3', 'Z1', 'MATHEMATIQ', 1, 12), pg_temp.note(:'r3', 'Z1', 'MATHEMATIQ', 2, 13) \g /dev/null
update public.sequences set verrouillee = true where etablissement_id = :'r3' and numero in (1, 2);
select pg_temp.verifier((select array_agg(periode order by periode) from public.res_versions where etablissement_id = :'r3') = '{s2,t1}',
  'R3 : versions officielles T1 et séquence régionale 2');

-- 3. DDES : son département seulement, versions officielles seules dans les agrégats
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
select public.res_delegation('2030-2031', 'trimestriel', 't1') as d1 \gset
select set_config('app.d1', :'d1', false) \g /dev/null
select pg_temp.verifier((select (v -> 'total' ->> 'valides')::int = 6 and (v -> 'total' ->> 'admis')::int = 5 and (v -> 'total' ->> 'taux')::numeric = 83.33
     and (v -> 'compteurs' ->> 'officiels')::int = 1 and (v -> 'compteurs' ->> 'provisoires')::int = 1 and (v -> 'compteurs' ->> 'corriges')::int = 1
     and jsonb_array_length(v -> 'etablissements') = 2 and v -> 'departements' = 'null'::jsonb
   from (select current_setting('app.d1')::jsonb v) x),
  'DDES : établissements vérifiés du département (officiel corrigé + provisoire), agrégat sur les seules versions officielles');
select pg_temp.verifier((select bool_and(e ->> 'nom' <> 'Collège Résultats Déclaré' and e ->> 'nom' <> 'Lycée Résultats Trois') and
     bool_or(e ->> 'statut' = 'provisoire' and not (e ->> 'compte')::boolean and (e ->> 'taux')::numeric = 50)
   from jsonb_array_elements(current_setting('app.d1')::jsonb -> 'etablissements') e),
  'DDES : provisoire affiché comme tel (50 %) sans entrer dans l''agrégat ; rattachement non vérifié et autre département exclus');
select pg_temp.verifier(not (:'d1' ~ 'Élève|matricule|inscription_id|"lignes"'), 'DDES : aucune donnée d''élève ni détail de classe sans le demander');
select pg_temp.verifier((select (v -> 'total' ->> 'valides')::int = 8 and (v -> 'total' ->> 'admis')::int = 6 and (v -> 'total' ->> 'taux')::numeric = 75
     and (v ->> 'provisoires_inclus')::boolean
   from (select public.res_delegation('2030-2031', 'trimestriel', 't1', '{}', true) v) x),
  'DDES : provisoires inclus sur demande (6 admis / 8, 75 %)');
select pg_temp.verifier((select (v -> 'total' ->> 'valides')::int = 4 and (v -> 'total' ->> 'admis')::int = 3
   from (select public.res_delegation('2030-2031', 'trimestriel', 't1', '{"niveau": "6E"}') v) x),
  'DDES : filtre par niveau (casse ignorée)');
select pg_temp.verifier((select jsonb_array_length(v -> 'etablissements') = 0
   from (select public.res_delegation('2030-2031', 'trimestriel', 't1', jsonb_build_object('etablissement_id', current_setting('app.r4'))) v) x)
   and (select jsonb_array_length(v -> 'etablissements') = 0
   from (select public.res_delegation('2030-2031', 'trimestriel', 't1', jsonb_build_object('departement_id', current_setting('app.dep_b'), 'etablissement_id', current_setting('app.r4'))) v) x),
  'DDES : identifiant hors périmètre ignoré (établissement non vérifié, autre département)');
select pg_temp.verifier((select jsonb_array_length(v -> 'etablissements' -> 0 -> 'lignes') = 3
   from (select public.res_delegation('2030-2031', 'trimestriel', 't1', jsonb_build_object('etablissement_id', current_setting('app.re'))) v) x),
  'DDES : détail par classe d''un établissement de son département');
select pg_temp.verifier((select (v -> 'courbe' -> 0 ->> 'taux')::numeric = 83.33 and v -> 'courbe' -> 1 ->> 'taux' is null and jsonb_array_length(v -> 'courbe') = 4
   from (select current_setting('app.d1')::jsonb v) x), 'DDES : courbe par période (T2 sans résultat : pas de taux)');

-- 4. DRES : toute la région, par département
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000002', false) \g /dev/null
select public.res_delegation('2030-2031', 'trimestriel', 't1') as d2 \gset
select set_config('app.d2', :'d2', false) \g /dev/null
select pg_temp.verifier((select (v -> 'total' ->> 'valides')::int = 7 and (v -> 'total' ->> 'admis')::int = 6 and (v -> 'total' ->> 'taux')::numeric = 85.71
     and jsonb_array_length(v -> 'etablissements') = 3 and jsonb_array_length(v -> 'departements') = 2
     and (v -> 'examens' ->> 'valides')::int = 3 and (v -> 'examens' ->> 'admis')::int = 3
   from (select current_setting('app.d2')::jsonb v) x),
  'DRES : région entière (3 établissements vérifiés, 2 départements), 6 admis / 7 (85,71 %), classes d''examen');
select pg_temp.verifier((select (d ->> 'valides')::int = 1 and (d ->> 'taux')::numeric = 100 from jsonb_array_elements(current_setting('app.d2')::jsonb -> 'departements') d
   where d ->> 'nom' = 'Département Résultats B'), 'DRES : agrégat pondéré par département');
select pg_temp.verifier((select jsonb_array_length(v -> 'etablissements') = 1 and (v -> 'total' ->> 'valides')::int = 1
   from (select public.res_delegation('2030-2031', 'trimestriel', 't1', jsonb_build_object('departement_id', current_setting('app.dep_b'))) v) x),
  'DRES : filtre par département');
select public.res_delegation('2030-2031', 'regional', 's2') as d3 \gset
select set_config('app.d3', :'d3', false) \g /dev/null
--   s2 : re Math 2 présents / 2 ≥ 10, Fr 2 présents / 0 ; R3 Math 1 / 1 → 5 présents, 3 notes ≥ 10 (60 %)
select pg_temp.verifier((select (v -> 'total' ->> 'pres')::int = 5 and (v -> 'total' ->> 'moy')::int = 3 and (v -> 'total' ->> 'taux')::numeric = 60
     and jsonb_array_length(v -> 'matieres') = 2
     and (select (m ->> 'pres')::int = 3 and (m ->> 'taux')::numeric = 100 from jsonb_array_elements(v -> 'matieres') m where m ->> 'matiere' ilike 'math%')
     and v -> 'periodes' = '["s2", "s4", "s6"]'
   from (select current_setting('app.d3')::jsonb v) x),
  'DRES : évaluation régionale séq. 2 consolidée par matière (libellés rapprochés), 60 %');
select pg_temp.verifier((select not (current_setting('app.d3')::jsonb -> 'etablissements' -> 0 ? 'lignes')
     and jsonb_typeof(v -> 'etablissements' -> 0 -> 'lignes') = 'array' and jsonb_array_length(v -> 'etablissements' -> 0 -> 'lignes') = 2
   from (select public.res_delegation('2030-2031', 'regional', 's2', jsonb_build_object('etablissement_id', current_setting('app.re'))) v) x),
  'DRES : détail régional par classe et matière seulement sur demande (aucun champ « lignes » ambigu)');
do $$ begin perform public.res_delegation('2030-2031', 'regional', 's1'); raise exception 'séquence non régionale';
exception when sqlstate '22023' then raise notice 'ok : séquence hors évaluations régionales refusée'; end $$;
reset role;
select pg_temp.verifier((select count(*) from public.inst_journal where objet = 'resultats' and action = 'consultation') >= 3, 'consultations des délégations journalisées');
set role anon;
do $$ begin perform public.res_delegation(); raise exception 'anonyme';
exception when insufficient_privilege then raise notice 'ok : résultats fermés aux anonymes'; end $$;
reset role;
