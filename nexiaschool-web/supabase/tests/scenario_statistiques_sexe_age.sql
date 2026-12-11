-- 0083 : statistiques de réussite par sexe, par tranche d'âge et croisées sexe × âge (établissement, DDES, DRES).
-- Effectifs fictifs, valeurs attendues calculées à la main. Seuil de réussite 10 ; âge au 1er janvier 2041 (année 2040-2041).
reset role;
insert into auth.users (id, email) values ('83000000-0000-0000-0000-000000000001', 'admin.demo@example.com'),
  ('83000000-0000-0000-0000-000000000002', 'prof.demo@example.com'), ('83000000-0000-0000-0000-000000000003', 'ddes.demo@example.com'),
  ('83000000-0000-0000-0000-000000000004', 'dres.demo@example.com'), ('83000000-0000-0000-0000-000000000005', 'ddes2.demo@example.com'),
  ('83000000-0000-0000-0000-000000000006', 'collab.demo@example.com'), ('83000000-0000-0000-0000-000000000007', 'admin2.demo@example.com')
on conflict do nothing;
insert into public.inst_regions (nom, nom_norm) values ('Région Démo', 'regiondemo') returning id as dm_reg \gset
insert into public.inst_departements (region_id, nom, nom_norm) values (:'dm_reg', 'Département Démo', 'departementdemo') returning id as dm_dep \gset
insert into public.inst_departements (region_id, nom, nom_norm) values (:'dm_reg', 'Département Démo B', 'departementdemob') returning id as dm_dep_b \gset
insert into public.inst_delegations (niveau, region_id, departement_id, nom) values ('departement', :'dm_reg', :'dm_dep', 'DDES Démo') returning id as dm_ddes \gset
insert into public.inst_delegations (niveau, region_id, departement_id, nom) values ('departement', :'dm_reg', :'dm_dep_b', 'DDES Démo B') returning id as dm_ddes_b \gset
insert into public.inst_delegations (niveau, region_id, nom) values ('region', :'dm_reg', 'DRES Démo') returning id as dm_dres \gset
insert into public.inst_membres (delegation_id, user_id, role) values (:'dm_ddes', '83000000-0000-0000-0000-000000000003', 'titulaire'),
  (:'dm_dres', '83000000-0000-0000-0000-000000000004', 'titulaire'), (:'dm_ddes_b', '83000000-0000-0000-0000-000000000005', 'titulaire'),
  (:'dm_ddes', '83000000-0000-0000-0000-000000000006', 'collaborateur');

create or replace function pg_temp.d_ecole(p_nom text, p_dep uuid, p_statut text) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into public.etablissements (nom, nom_normalise, code_hash, departement_id, rattachement_statut) values (p_nom, public._normaliser(p_nom), 'x', p_dep, p_statut)
  returning id into v;
  insert into public.fonctions_etablissement (etablissement_id, fonction, active) values (v, 'plafonds', true);
  update public.etablissements set offre = 'premium', offre_expire_le = null where id = v;
  insert into public.exercices (etablissement_id, libelle, actif) values (v, '2040-2041', true);
  return v;
end $$;
create or replace function pg_temp.d_x(p_etab uuid, p_libelle text) returns uuid language sql as $$
  select id from public.exercices where etablissement_id = p_etab and libelle = p_libelle $$;
/** Classe avec Mathématiques (coef. 2) et Français (coef. 1). */
create or replace function pg_temp.d_classe(p_etab uuid, p_libelle text, p_niveau text) returns uuid language plpgsql as $$
declare c uuid; x uuid := pg_temp.d_x(p_etab, '2040-2041');
begin
  insert into public.classes (etablissement_id, libelle, niveau) values (p_etab, p_libelle, p_niveau) returning id into c;
  insert into public.matieres (etablissement_id, code, libelle) values (p_etab, 'MATH', 'Mathématiques'), (p_etab, 'FR', 'Français') on conflict do nothing;
  insert into public.attributions (etablissement_id, exercice_id, classe_id, matiere_id, coefficient)
  select p_etab, x, c, id, case code when 'MATH' then 2 else 1 end from public.matieres where etablissement_id = p_etab and code in ('MATH', 'FR');
  return c;
end $$;
create or replace function pg_temp.d_eleve(p_etab uuid, p_mat text, p_sexe text, p_naissance date, p_classe uuid, p_ex text default '2040-2041') returns void language plpgsql as $$
declare e uuid := (select id from public.eleves where etablissement_id = p_etab and matricule = p_mat);
begin
  if e is null then
    insert into public.eleves (etablissement_id, matricule, nom, sexe, date_naissance) values (p_etab, p_mat, 'Élève ' || p_mat, p_sexe, p_naissance) returning id into e;
  end if;
  insert into public.inscriptions (etablissement_id, exercice_id, classe_id, eleve_id) values (p_etab, pg_temp.d_x(p_etab, p_ex), p_classe, e);
end $$;
/** Note d'un élève dans une matière (code) à une séquence, pour une année. */
create or replace function pg_temp.d_note(p_etab uuid, p_mat text, p_code text, p_seq int, p_val numeric, p_ex text default '2040-2041') returns void language sql as $$
  insert into public.notes (etablissement_id, inscription_id, attribution_id, sequence_id, valeur)
  select p_etab, i.id, a.id, s.id, p_val from public.eleves e
    join public.inscriptions i on i.eleve_id = e.id and i.exercice_id = pg_temp.d_x(p_etab, p_ex)
    join public.attributions a on a.classe_id = i.classe_id and a.exercice_id = i.exercice_id join public.matieres m on m.id = a.matiere_id and m.code = p_code
    join public.sequences s on s.exercice_id = i.exercice_id and s.numero = p_seq
   where e.etablissement_id = p_etab and e.matricule = p_mat
  on conflict (inscription_id, attribution_id, sequence_id) do update set valeur = excluded.valeur
$$;
/** Même note en mathématiques et en français (moyenne générale = cette note). */
create or replace function pg_temp.d_notes(p_etab uuid, p_mat text, p_seq int, p_val numeric) returns void language sql as $$
  select pg_temp.d_note(p_etab, p_mat, 'MATH', p_seq, p_val); select pg_temp.d_note(p_etab, p_mat, 'FR', p_seq, p_val) $$;
create or replace function pg_temp.g(p jsonb, p_cle text) returns jsonb language sql as $$ select x from jsonb_array_elements(p) x where x ->> 'cle' = p_cle $$;
create or replace function pg_temp.c(p jsonb, p_tr text, p_s text) returns jsonb language sql as $$
  select x from jsonb_array_elements(p) x where x ->> 'tranche' = p_tr and x ->> 'sexe' = p_s $$;

-- Lycée Démo (rattaché et vérifié) : 4e A (12 élèves) et 3e A (2 élèves). Âges au 1er janvier 2041.
select pg_temp.d_ecole('Lycée Démo', :'dm_dep', 'verifie') as s1 \gset
insert into public.personnels (id, etablissement_id, nom, role, code_hash) values ('83000000-0000-0000-0000-000000000001', :'s1', 'Admin Démo', 'admin', 'x'),
  ('83000000-0000-0000-0000-000000000002', :'s1', 'Prof Démo', 'enseignant', 'x');
select pg_temp.d_classe(:'s1', '4e A', '4e') as c4a \gset
select pg_temp.d_classe(:'s1', '3e A', '3e') as c3a \gset
select pg_temp.d_eleve(:'s1', m, s, d::date, :'c4a') from (values
  ('F1', 'F', '2028-06-01'),   -- 12 ans
  ('F2', 'F', '2028-03-01'),   -- 12 ans
  ('F3', 'F', '2027-02-01'),   -- 13 ans
  ('F4', 'F', '2026-12-31'),   -- 14 ans
  ('F5', 'F', '2027-05-05'),   -- 13 ans
  ('F6', 'F', null),           -- âge non renseigné
  ('M1', 'M', '2028-01-02'),   -- 12 ans (anniversaire le lendemain de la référence)
  ('M2', 'M', '2027-01-01'),   -- 14 ans (anniversaire le jour de la référence)
  ('M3', 'M', '2026-05-01'),   -- 14 ans
  ('M4', 'M', '2025-06-01'),   -- 15 ans
  ('M5', 'M', '2045-01-01'),   -- date impossible (postérieure à la référence)
  ('M6', 'M', '2027-08-08')    -- 13 ans, aucune note : pas de résultat (jamais compté comme un échec)
) v(m, s, d);
select pg_temp.d_eleve(:'s1', m, s, d::date, :'c3a') from (values ('F7', 'F', '2026-01-10'), ('M7', 'M', '2025-02-02')) v(m, s, d);
-- T1 (séquence 1) : F1 14, F2 8, F3 12, F4 15, F5 9, F6 11 ; M1 10, M2 7 (français 12), M3 13, M4 6, M5 12 ; 3e A : F7 16, M7 5
select pg_temp.d_notes(:'s1', m, 1, v) from (values ('F1', 14), ('F2', 8), ('F3', 12), ('F4', 15), ('F5', 9), ('F6', 11),
  ('M1', 10), ('M2', 7), ('M3', 13), ('M4', 6), ('M5', 12), ('F7', 16), ('M7', 5)) v(m, v);
select pg_temp.d_note(:'s1', 'M2', 'FR', 1, 12);      -- M2 : (2 × 7 + 12) / 3 = 8,67 → non admis ; mais admis en français
-- T2 (séquence 3) : mêmes notes, sauf F2 11 (admise)
select pg_temp.d_notes(:'s1', m, 3, v) from (values ('F1', 14), ('F2', 11), ('F3', 12), ('F4', 15), ('F5', 9), ('F6', 11),
  ('M1', 10), ('M2', 7), ('M3', 13), ('M4', 6), ('M5', 12)) v(m, v);

set role authenticated;
select set_config('request.jwt.claim.sub', '83000000-0000-0000-0000-000000000001', false) \g /dev/null
select public.res_demo_etablissement(null, 't1', jsonb_build_object('classe_id', :'c4a')) as v \gset
select pg_temp.verifier((:'v')::jsonb -> 'reglages' ->> 'date_reference' = '2041-01-01' and ((:'v')::jsonb -> 'reglages' -> 'tranches_age') = '[12,14,16,18,20]'
  and ((:'v')::jsonb -> 'reglages' ->> 'seuil_confidentialite')::int = 5, 'D1 : date de référence par défaut (1er janvier 2041), tranches et seuil initiaux');
select (:'v')::jsonb -> 'vue' as vue \gset
-- Filles : 6 inscrites, 6 classées, 4 admises (F1, F3, F4, F6) → 66,67 % ; garçons : 6 inscrits, 5 classés, 3 admis (M1, M3, M5) → 60 %
select pg_temp.verifier((pg_temp.g((:'vue')::jsonb -> 'sexes', 'F') ->> 'valides')::int = 6 and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'F') ->> 'admis')::int = 4
  and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'F') ->> 'taux')::numeric = 66.67 and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'F') ->> 'non_admis')::int = 2,
  'D2 : taux de réussite des filles = 4 / 6 = 66,67 %');
select pg_temp.verifier((pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'inscrits')::int = 6 and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'valides')::int = 5
  and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'admis')::int = 3 and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'taux')::numeric = 60
  and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'sans_resultat')::int = 1 and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'taux_echec')::numeric = 40,
  'D3 : garçons 3 / 5 = 60 % ; l''élève sans note n''est compté ni dans les évalués ni comme un échec');
select pg_temp.verifier(((:'vue')::jsonb -> 'total' ->> 'valides')::int = 11 and ((:'vue')::jsonb -> 'total' ->> 'admis')::int = 7
  and ((:'vue')::jsonb -> 'total' ->> 'inscrits')::int = 12 and ((:'vue')::jsonb -> 'total' ->> 'taux')::numeric = 63.64
  and ((:'vue')::jsonb ->> 'ecart_sexes')::numeric = 6.67 and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'F') ->> 'part')::numeric = 54.55,
  'D4 : ensemble 7 / 11 = 63,64 % (somme des effectifs, pas moyenne des taux), écart filles − garçons 6,67 points, part des filles 6 / 11');
select pg_temp.verifier(pg_temp.g((:'vue')::jsonb -> 'sexes', 'X') is null, 'D5 : sexe non renseigné absent quand tous les élèves en ont un (colonne affichée seulement si utile)');
-- Tranches : 11 ans et moins vide ; 12-13 ans : F1 F2 F3 F5 M1 (+ M6 sans résultat) → 5 évalués, 3 admis ; 14-15 ans : F4 M2 M3 M4 → 4 évalués ;
-- âge non renseigné : F6 (date manquante) et M5 (date impossible) → 2 évalués
select pg_temp.verifier((pg_temp.g((:'vue')::jsonb -> 'tranches', '1') ->> 'valides')::int = 5 and (pg_temp.g((:'vue')::jsonb -> 'tranches', '1') ->> 'admis')::int = 3
  and (pg_temp.g((:'vue')::jsonb -> 'tranches', '1') ->> 'inscrits')::int = 6 and (pg_temp.g((:'vue')::jsonb -> 'tranches', '1') ->> 'taux')::numeric = 60
  and (pg_temp.g((:'vue')::jsonb -> 'tranches', '1') ->> 'min')::int = 12 and (pg_temp.g((:'vue')::jsonb -> 'tranches', '1') ->> 'max')::int = 13,
  'D6 : âge calculé à la date de référence (anniversaire du lendemain non compté) ; 12 à 13 ans : 3 / 5 = 60 %');
select pg_temp.verifier(jsonb_array_length((:'vue')::jsonb -> 'tranches') = 7 and (pg_temp.g((:'vue')::jsonb -> 'tranches', '0') ->> 'inscrits')::int = 0
  and (pg_temp.g((:'vue')::jsonb -> 'tranches', '0') ->> 'max')::int = 11 and pg_temp.g((:'vue')::jsonb -> 'tranches', '5') ->> 'max' is null
  and (pg_temp.g((:'vue')::jsonb -> 'tranches', '5') ->> 'min')::int = 20,
  'D7 : six tranches exhaustives (11 ans et moins … 20 ans et plus), plus « âge non renseigné »');
select pg_temp.verifier((pg_temp.g((:'vue')::jsonb -> 'tranches', '2') ->> 'masque')::boolean and pg_temp.g((:'vue')::jsonb -> 'tranches', '2') ->> 'admis' is null
  and (pg_temp.g((:'vue')::jsonb -> 'tranches', '2') ->> 'inscrits')::int = 4
  and (pg_temp.g((:'vue')::jsonb -> 'tranches', '-1') ->> 'masque')::boolean and (pg_temp.g((:'vue')::jsonb -> 'tranches', '-1') ->> 'inscrits')::int = 2,
  'D8 : groupes de moins de 5 évalués masqués côté serveur (14-15 ans : 4 ; âge non renseigné : 2), effectif inscrit conservé');
select pg_temp.verifier(((:'vue')::jsonb -> 'qualite' ->> 'eleves')::int = 12 and ((:'vue')::jsonb -> 'qualite' ->> 'age_calculable')::int = 10
  and ((:'vue')::jsonb -> 'qualite' ->> 'age_manquant')::int = 1 and ((:'vue')::jsonb -> 'qualite' ->> 'age_incoherent')::int = 1
  and ((:'vue')::jsonb -> 'qualite' ->> 'sexe_renseigne')::int = 12 and ((:'vue')::jsonb -> 'qualite' ->> 'donnees_incompletes')::int = 2,
  'D9 : qualité des données : date manquante et date impossible signalées séparément, jamais classées dans une tranche');
select pg_temp.verifier((select sum((x ->> 'inscrits')::int) from jsonb_array_elements((:'vue')::jsonb -> 'croise') x) = 12
  and (select sum((x ->> 'inscrits')::int) from jsonb_array_elements((:'vue')::jsonb -> 'tranches') x) = 12
  and (select sum((x ->> 'inscrits')::int) from jsonb_array_elements((:'vue')::jsonb -> 'sexes') x) = 12,
  'D10 : aucun double comptage : sexes, tranches et croisement totalisent chacun les 12 élèves');

-- Seuil de confidentialité 3 : masquage complémentaire
select public.res_demo_regler('{20,12,14,16,18}', 3) \g /dev/null
select (public.res_demo_etablissement(null, 't1', jsonb_build_object('classe_id', :'c4a')) -> 'vue') as vue \gset
select pg_temp.verifier((pg_temp.g((:'vue')::jsonb -> 'tranches', '-1') ->> 'masque')::boolean and (pg_temp.g((:'vue')::jsonb -> 'tranches', '2') ->> 'masque')::boolean
  and not (pg_temp.g((:'vue')::jsonb -> 'tranches', '1') ->> 'masque')::boolean and (pg_temp.g((:'vue')::jsonb -> 'tranches', '1') ->> 'admis')::int = 3,
  'D11 : seuil 3 : « âge non renseigné » (2) masqué, et 14-15 ans (4, le plus petit autre groupe) aussi : pas de déduction par soustraction');
-- 12-13 ans × garçons : 1 évalué (masqué) ; seule autre case non vide de la ligne : 12-13 ans × filles (4), masquée à son tour
select pg_temp.verifier((pg_temp.c((:'vue')::jsonb -> 'croise', '1', 'M') ->> 'masque')::boolean and (pg_temp.c((:'vue')::jsonb -> 'croise', '1', 'F') ->> 'masque')::boolean,
  'D12 : croisement : masquage complémentaire dans la ligne 12-13 ans');
select pg_temp.verifier(not exists (select 1 from jsonb_array_elements((:'vue')::jsonb -> 'croise') x where (x ->> 'masque')::boolean and x ->> 'admis' is not null),
  'D13 : aucune case masquée ne révèle ses admis');
do $$ begin perform public.res_demo_regler('{12,12}', 5); raise exception 'ÉCHEC : bornes en double acceptées';
exception when sqlstate '22023' then raise notice 'ok : D14 tranches qui se chevauchent refusées'; end $$;
do $$ begin perform public.res_demo_regler('{12,14}', 2); raise exception 'ÉCHEC : seuil de 2 accepté';
exception when sqlstate '22023' then raise notice 'ok : D15 seuil de confidentialité inférieur à 3 refusé'; end $$;
select public.res_demo_regler('{12,14,16,18,20}', 5) \g /dev/null

-- Filtres : niveau, classe, discipline
select (public.res_demo_etablissement(null, 't1', '{}') -> 'vue') as vue \gset
select pg_temp.verifier((pg_temp.g((:'vue')::jsonb -> 'sexes', 'F') ->> 'valides')::int = 7 and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'F') ->> 'admis')::int = 5
  and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'valides')::int = 6 and ((:'vue')::jsonb -> 'total' ->> 'inscrits')::int = 14,
  'D16 : sans filtre, l''établissement entier (4e A + 3e A) : filles 5 / 7, garçons 3 / 6');
select (public.res_demo_etablissement(null, 't1', '{"niveau": "3e"}') -> 'vue' -> 'total') as tot \gset
select pg_temp.verifier(((:'tot')::jsonb ->> 'inscrits')::int = 2 and (:'tot')::jsonb ->> 'admis' is null, 'D17 : filtre par niveau (3e : 2 élèves, détail masqué)');
select (public.res_demo_etablissement(null, 't1', jsonb_build_object('classe_id', :'c4a', 'matiere_id', (select id from public.matieres where etablissement_id = :'s1' and code = 'FR'))) -> 'vue') as vue \gset
select pg_temp.verifier((pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'valides')::int = 5 and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'admis')::int = 4
  and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'taux')::numeric = 80,
  'D18 : filtre par discipline (français) : réussite = note de la période ≥ 10 ; garçons 4 / 5 (M2 admis en français)');
do $$ begin perform public.res_demo_etablissement(null, 't1', '{"classe_id": "00000000-0000-0000-0000-000000000000"}'); raise exception 'ÉCHEC : classe étrangère acceptée';
exception when sqlstate '22023' then raise notice 'ok : D19 classe hors de l''établissement refusée'; end $$;

-- Progression : T1 → T2 ; recalcul après modification d'une note
select public.res_demo_etablissement(null, 't2', jsonb_build_object('classe_id', :'c4a')) as v \gset
select pg_temp.verifier((pg_temp.g((select s -> 'sexes' from jsonb_array_elements((:'v')::jsonb -> 'series') s where s ->> 'periode' = 't2'), 'F') ->> 'admis')::int = 5
  and (pg_temp.g((select s -> 'sexes' from jsonb_array_elements((:'v')::jsonb -> 'series') s where s ->> 'periode' = 't1'), 'F') ->> 'admis')::int = 4
  and jsonb_array_length((:'v')::jsonb -> 'series') = 4,
  'D20 : série T1 → année : filles admises 4 au T1, 5 au T2 (F2 passe de 8 à 11)');
reset role;
select pg_temp.d_note(:'s1', 'M2', 'MATH', 1, 11);   -- M2 : (22 + 12) / 3 = 11,33 → admis
set role authenticated;
select (public.res_demo_etablissement(null, 't1', jsonb_build_object('classe_id', :'c4a')) -> 'vue') as vue \gset
select pg_temp.verifier((pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'admis')::int = 4 and (pg_temp.g((:'vue')::jsonb -> 'sexes', 'M') ->> 'taux')::numeric = 80,
  'D21 : recalcul automatique après modification d''une note : garçons 4 / 5 = 80 %');

-- Date de référence réglable tant qu'aucune version officielle n'existe ; l'âge change pour toute l'année, pas selon le jour de consultation
select public.res_demo_date_reference(pg_temp.d_x(:'s1', '2040-2041'), '2040-09-01') \g /dev/null
select (public.res_demo_etablissement(null, 't1', jsonb_build_object('classe_id', :'c4a')) -> 'vue') as vue \gset
select pg_temp.verifier((pg_temp.g((:'vue')::jsonb -> 'tranches', '1') ->> 'inscrits')::int = 8,
  'D22 : référence au 1er septembre 2040 : F4 (13 ans) et M2 (13 ans) rejoignent les 12-13 ans (6 → 8)');
select public.res_demo_date_reference(pg_temp.d_x(:'s1', '2040-2041'), null) \g /dev/null
do $$ begin perform public.res_demo_date_reference((select id from public.exercices where libelle = '2040-2041' and etablissement_id = (select id from public.etablissements where nom = 'Lycée Démo')), '2035-01-01');
  raise exception 'ÉCHEC : date hors année acceptée';
exception when sqlstate '22023' then raise notice 'ok : D23 date de référence hors de l''année scolaire refusée'; end $$;

-- Comparaison des années : 2039-2040 (F1 seule, 13 sur 20)
reset role;
insert into public.exercices (etablissement_id, libelle, actif) values (:'s1', '2039-2040', false);
insert into public.attributions (etablissement_id, exercice_id, classe_id, matiere_id, coefficient)
select :'s1', pg_temp.d_x(:'s1', '2039-2040'), :'c4a', id, 1 from public.matieres where etablissement_id = :'s1' and code = 'MATH';
select pg_temp.d_eleve(:'s1', 'F1', 'F', null, :'c4a', '2039-2040');
select pg_temp.d_note(:'s1', 'F1', 'MATH', 1, 13, '2039-2040');
set role authenticated;
select public.res_demo_etablissement(null, 't1', jsonb_build_object('classe_id', :'c4a')) as v \gset
select pg_temp.verifier(jsonb_array_length((:'v')::jsonb -> 'annees') = 2
  and (select (a -> 'total' ->> 'inscrits')::int from jsonb_array_elements((:'v')::jsonb -> 'annees') a where a ->> 'exercice' = '2039-2040') = 1
  and (select (a -> 'total' ->> 'masque')::boolean from jsonb_array_elements((:'v')::jsonb -> 'annees') a where a ->> 'exercice' = '2039-2040')
  and (select a ->> 'date_reference' from jsonb_array_elements((:'v')::jsonb -> 'annees') a where a ->> 'exercice' = '2039-2040') = '2040-01-01',
  'D24 : comparaison des années (2039-2040 : âge au 1er janvier 2040, petit effectif masqué)');

-- Permissions : un enseignant n'y a pas accès ; les lignes par classe sortantes ne portent pas les comptes par sexe et âge
select set_config('request.jwt.claim.sub', '83000000-0000-0000-0000-000000000002', false) \g /dev/null
do $$ begin perform public.res_demo_etablissement(); raise exception 'ÉCHEC : un enseignant lit les statistiques';
exception when insufficient_privilege then raise notice 'ok : D25 réservé à l''administration de l''établissement'; end $$;
select set_config('request.jwt.claim.sub', '83000000-0000-0000-0000-000000000001', false) \g /dev/null
select pg_temp.verifier(not exists (select 1 from jsonb_array_elements(public.res_etablissement(null, 'trimestriel', 't1', '{}') -> 'lignes') l where l ? 'demo' or l ? 'date_reference'),
  'D26 : les lignes par classe de res_etablissement restent sans comptes détaillés');

-- Second établissement du département (6 élèves), un établissement non confirmé, une autre DDES
reset role;
select pg_temp.d_ecole('Collège Démo', :'dm_dep', 'verifie') as s2 \gset
select pg_temp.d_classe(:'s2', '4e B', '4e') as c4b \gset
select pg_temp.d_eleve(:'s2', m, s, d::date, :'c4b') from (values ('G1', 'F', '2028-02-02'), ('G2', 'F', '2028-02-02'), ('G3', 'F', '2027-09-09'),
  ('H1', 'M', '2028-02-02'), ('H2', 'M', '2027-03-03'), ('H3', 'M', '2026-03-03')) v(m, s, d);
-- filles : 12, 15, 9 → 2 admises sur 3 ; garçons : 11, 10, 4 → 2 admis sur 3
select pg_temp.d_notes(:'s2', m, 1, v) from (values ('G1', 12), ('G2', 15), ('G3', 9), ('H1', 11), ('H2', 10), ('H3', 4)) v(m, v);
select pg_temp.d_ecole('École Non Confirmée', :'dm_dep', 'declare') as s3 \gset
select pg_temp.d_classe(:'s3', '4e Z', '4e') as c4z \gset
select pg_temp.d_eleve(:'s3', 'Z1', 'F', '2028-01-01', :'c4z');
select pg_temp.d_notes(:'s3', 'Z1', 1, 18);
-- T1 verrouillé dans les trois établissements : versions officielles figées (avec comptes par sexe et âge)
update public.sequences set verrouillee = true where numero in (1, 2) and exercice_id in (pg_temp.d_x(:'s1', '2040-2041'), pg_temp.d_x(:'s2', '2040-2041'), pg_temp.d_x(:'s3', '2040-2041'));
select pg_temp.verifier((select bool_and(l ? 'demo' and l ->> 'date_reference' = '2041-01-01') from public.res_versions v, jsonb_array_elements(v.donnees -> 'lignes') l
                          where v.etablissement_id = :'s1' and v.periode = 't1'),
  'D27 : la version officielle T1 fige les comptes par sexe et âge et la date de référence');
set role authenticated;
select set_config('request.jwt.claim.sub', '83000000-0000-0000-0000-000000000001', false) \g /dev/null
do $$ begin perform public.res_demo_date_reference((select id from public.exercices where libelle = '2040-2041' and etablissement_id = (select id from public.etablissements where nom = 'Lycée Démo')), '2040-10-01');
  raise exception 'ÉCHEC : date modifiée après une version officielle';
exception when sqlstate 'P0001' then raise notice 'ok : D28 date de référence figée dès la première version officielle'; end $$;

-- DDES : Lycée Démo (T1 : filles 5 / 7, garçons 4 / 6 après correction) + Collège Démo (2 / 3 et 2 / 3) ; l'école non confirmée est exclue
select set_config('request.jwt.claim.sub', '83000000-0000-0000-0000-000000000003', false) \g /dev/null
select public.res_demo_delegation(null, 't1') as v \gset
select pg_temp.verifier((pg_temp.g((:'v')::jsonb -> 'vue' -> 'sexes', 'F') ->> 'valides')::int = 10 and (pg_temp.g((:'v')::jsonb -> 'vue' -> 'sexes', 'F') ->> 'admis')::int = 7
  and (pg_temp.g((:'v')::jsonb -> 'vue' -> 'sexes', 'F') ->> 'taux')::numeric = 70
  and (pg_temp.g((:'v')::jsonb -> 'vue' -> 'sexes', 'M') ->> 'valides')::int = 9 and (pg_temp.g((:'v')::jsonb -> 'vue' -> 'sexes', 'M') ->> 'admis')::int = 6,
  'D29 : DDES : filles (5 + 2) / (7 + 3) = 70 % — somme des admis sur somme des évalués, pas moyenne des taux (71,4 % et 66,7 %)');
select pg_temp.verifier(((:'v')::jsonb -> 'vue' -> 'etablissements' ->> 'perimetre')::int = 2 and ((:'v')::jsonb -> 'vue' -> 'etablissements' ->> 'avec_donnees')::int = 2
  and ((:'v')::jsonb -> 'vue' -> 'total' ->> 'inscrits')::int = 20 and (:'v')::jsonb -> 'departements' = 'null'::jsonb,
  'D30 : périmètre DDES : 2 établissements confirmés (l''école non confirmée est exclue), part des établissements disponibles');
select pg_temp.verifier(not exists (select 1 from jsonb_array_elements(public.res_delegation(null, 'trimestriel', 't1', jsonb_build_object('etablissement_id', :'s1')) -> 'etablissements') e,
                                                jsonb_array_elements(coalesce(e -> 'lignes', '[]')) l where l ? 'demo'),
  'D31 : le détail par classe transmis à la délégation (et à l''IA) ne contient pas les comptes par sexe et âge');
select set_config('request.jwt.claim.sub', '83000000-0000-0000-0000-000000000005', false) \g /dev/null
select pg_temp.verifier(((public.res_demo_delegation(null, 't1', jsonb_build_object('etablissement_id', :'s1'))) -> 'vue' -> 'total' ->> 'inscrits')::int = 0,
  'D32 : une autre DDES ne voit rien d''un établissement hors de son département, même en le demandant');
-- DRES : la région = somme des départements
select set_config('request.jwt.claim.sub', '83000000-0000-0000-0000-000000000004', false) \g /dev/null
select public.res_demo_delegation(null, 't1') as v \gset
select pg_temp.verifier(((:'v')::jsonb -> 'vue' -> 'total' ->> 'admis')::int = 13 and ((:'v')::jsonb -> 'vue' -> 'total' ->> 'valides')::int = 19
  and jsonb_array_length((:'v')::jsonb -> 'departements') = 1 and ((:'v')::jsonb -> 'departements' -> 0 -> 'total' ->> 'valides')::int = 19,
  'D33 : DRES : agrégat régional 13 / 19 à partir des départements disponibles');
-- Réglages de délégation : titulaire seulement
select public.res_demo_regler_delegation('{12,15,18}', 4) \g /dev/null
select pg_temp.verifier(jsonb_array_length(public.res_demo_delegation(null, 't1') -> 'vue' -> 'tranches') = 5, 'D34 : tranches propres à la DRES (3 bornes → 4 tranches + non renseigné)');
select set_config('request.jwt.claim.sub', '83000000-0000-0000-0000-000000000006', false) \g /dev/null
do $$ begin perform public.res_demo_regler_delegation('{12,14}', 5); raise exception 'ÉCHEC : un collaborateur règle les tranches';
exception when insufficient_privilege then raise notice 'ok : D35 réglages réservés au titulaire de la délégation'; end $$;
select set_config('request.jwt.claim.sub', '83000000-0000-0000-0000-000000000001', false) \g /dev/null
do $$ begin perform public.res_demo_delegation(); raise exception 'ÉCHEC : un établissement lit les statistiques d''une délégation';
exception when insufficient_privilege then raise notice 'ok : D36 statistiques de délégation réservées aux délégations'; end $$;

-- Version officielle ancienne (sans comptes) : établissement compté à part, puis complétée seulement si elle concorde
reset role;
update public.res_versions set donnees = jsonb_set(donnees, '{lignes}', public._res_sans_demo_lignes(donnees -> 'lignes')) where etablissement_id = :'s2' and periode = 't1';
set role authenticated;
select set_config('request.jwt.claim.sub', '83000000-0000-0000-0000-000000000003', false) \g /dev/null
select pg_temp.verifier(((public.res_demo_delegation(null, 't1') -> 'vue' -> 'etablissements') ->> 'sans_donnees')::int = 1,
  'D37 : une version officielle antérieure, sans comptes par sexe et âge, est signalée et non mélangée');
reset role;
select pg_temp.verifier(public._res_demo_completer_versions(:'s2') = 1, 'D38 : version antérieure complétée quand ses lignes concordent avec les résultats actuels');
update public.res_versions set donnees = jsonb_set(donnees, '{lignes}', public._res_sans_demo_lignes(donnees -> 'lignes')) where etablissement_id = :'s2' and periode = 't1';
update public.sequences set verrouillee = false where numero = 1 and exercice_id = pg_temp.d_x(:'s2', '2040-2041');
select pg_temp.d_notes(:'s2', 'G3', 1, 14);
select pg_temp.verifier(public._res_demo_completer_versions(:'s2') = 0, 'D39 : version antérieure laissée intacte quand les résultats ont changé depuis');
update public.sequences set verrouillee = true where numero = 1 and exercice_id = pg_temp.d_x(:'s2', '2040-2041');
select pg_temp.verifier((select count(*) from public.res_versions where etablissement_id = :'s1' and periode = 't1') = 1,
  'D40 : aucune nouvelle version officielle parasite pour un établissement inchangé');
-- Une version figée avant 0083 (sans comptes) et inchangée depuis ne déclenche pas de nouvelle version au reverrouillage
update public.res_versions set donnees = jsonb_set(donnees, '{lignes}', public._res_sans_demo_lignes(donnees -> 'lignes')) where etablissement_id = :'s1' and periode = 't1';
update public.sequences set verrouillee = false where numero = 2 and exercice_id = pg_temp.d_x(:'s1', '2040-2041');
update public.sequences set verrouillee = true where numero = 2 and exercice_id = pg_temp.d_x(:'s1', '2040-2041');
select pg_temp.verifier((select count(*) from public.res_versions where etablissement_id = :'s1' and periode = 't1') = 1
  and (select count(*) from public.inst_notifications where type = 'resultats' and delegation_id = :'dm_ddes' and titre like 'Résultats corrigés : Lycée Démo%') = 0,
  'D41 : version antérieure sans comptes et inchangée : ni nouvelle version, ni notification « Résultats corrigés » à la DDES');
