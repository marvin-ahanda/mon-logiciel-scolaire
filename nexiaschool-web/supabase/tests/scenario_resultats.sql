-- 0066 : résultats calculés automatiquement à partir des notes (moteur, recalcul ciblé, versions officielles).
-- Établissement dédié, valeurs attendues calculées à la main (voir chaque cas).
reset role;
insert into auth.users (id, email) values ('66666666-0000-0000-0000-000000000001', 'ddes.resultats@example.com') on conflict do nothing;
insert into public.inst_regions (nom, nom_norm) values ('Région Résultats', 'regionresultats') returning id as res_region \gset
insert into public.inst_departements (region_id, nom, nom_norm) values (:'res_region', 'Département Résultats', 'departementresultats') returning id as res_dep \gset
insert into public.inst_delegations (niveau, region_id, departement_id, nom) values ('departement', :'res_region', :'res_dep', 'DDES Département Résultats')
  returning id as res_ddes \gset
insert into public.inst_membres (delegation_id, user_id, role) values (:'res_ddes', '66666666-0000-0000-0000-000000000001', 'titulaire');
insert into public.etablissements (nom, nom_normalise, code_hash, departement_id, rattachement_statut)
  values ('Collège Résultats', 'collegeresultats', 'x', :'res_dep', 'verifie') returning id as re \gset
insert into public.fonctions_etablissement (etablissement_id, fonction, active) values (:'re', 'plafonds', true);
update public.etablissements set offre = 'premium', offre_expire_le = null where id = :'re';
insert into public.exercices (etablissement_id, libelle, actif) values (:'re', '2030-2031', true) returning id as rx \gset
insert into public.classes (etablissement_id, libelle, niveau, coef_min) values (:'re', '6e A', '6e', 3) returning id as c6a \gset
insert into public.classes (etablissement_id, libelle, niveau) values (:'re', '6e B', '6e') returning id as c6b \gset
insert into public.classes (etablissement_id, libelle, niveau) values (:'re', '3e A', '3e') returning id as c3a \gset
insert into public.matieres (etablissement_id, code, libelle) values (:'re', 'MATH', 'Mathématiques') returning id as mm \gset
insert into public.matieres (etablissement_id, code, libelle) values (:'re', 'FR', 'Français') returning id as mf \gset
insert into public.matieres (etablissement_id, code, libelle) values (:'re', 'ANG', 'Anglais') returning id as ma \gset
insert into public.attributions (etablissement_id, exercice_id, classe_id, matiere_id, coefficient) values
  (:'re', :'rx', :'c6a', :'mm', 4), (:'re', :'rx', :'c6a', :'mf', 2), (:'re', :'rx', :'c6a', :'ma', 1),
  (:'re', :'rx', :'c6b', :'mm', 4), (:'re', :'rx', :'c3a', :'mm', 5), (:'re', :'rx', :'c3a', :'mf', 3);
-- Élèves : (matricule, sexe, classe)
insert into public.eleves (etablissement_id, matricule, nom, sexe)
select :'re', m, 'Élève ' || m, s from (values ('F1', 'F'), ('F2', 'F'), ('G1', 'M'), ('G2', 'M'), ('G3', 'M'), ('H1', 'M'), ('A1', 'F'), ('B1', 'M'), ('C1', 'F')) v(m, s);
insert into public.inscriptions (etablissement_id, exercice_id, classe_id, eleve_id)
select :'re', :'rx', case when e.matricule in ('H1') then :'c6b'::uuid when e.matricule in ('A1', 'B1', 'C1') then :'c3a'::uuid else :'c6a'::uuid end, e.id
  from public.eleves e where e.etablissement_id = :'re';
create or replace function pg_temp.note(p_etab uuid, p_mat text, p_matiere text, p_seq int, p_val numeric) returns void language sql as $$
  insert into public.notes (etablissement_id, inscription_id, attribution_id, sequence_id, valeur)
  select p_etab, i.id, a.id, s.id, p_val from public.eleves e join public.inscriptions i on i.eleve_id = e.id
    join public.attributions a on a.classe_id = i.classe_id and a.exercice_id = i.exercice_id join public.matieres m on m.id = a.matiere_id and m.code = p_matiere
    join public.sequences s on s.exercice_id = i.exercice_id and s.numero = p_seq
   where e.etablissement_id = p_etab and e.matricule = p_mat
  on conflict (inscription_id, attribution_id, sequence_id) do update set valeur = excluded.valeur
$$;
-- 6e A (coef. min 3) : Math 4, Français 2, Anglais 1 — séquences 1 et 2 (trimestre 1)
--   F1 : Math 12 et 13 → 12,5 ; Fr 8 et 9 → 8,5 ; Ang 10        → (50 + 17 + 10) / 7 = 11,00  admise
--   F2 : Math 6 et 7 → 6,5 ; Fr 10 et 11 → 10,5 ; Ang 9         → (26 + 21 + 9) / 7 = 8,00    non admise
--   G1 : Math 15 ; Fr 14 et 15 → 14,5 ; pas d'anglais           → 89 / 6 = 14,83              admis, incomplet
--   G2 : Fr 9 seulement (coef. 2 < 3)                           → non classé
--   G3 : aucune note                                            → non concerné (reste inscrit)
select pg_temp.note(:'re', 'F1', 'MATH', 1, 12), pg_temp.note(:'re', 'F1', 'MATH', 2, 13), pg_temp.note(:'re', 'F1', 'FR', 1, 8), pg_temp.note(:'re', 'F1', 'FR', 2, 9),
       pg_temp.note(:'re', 'F1', 'ANG', 1, 10),
       pg_temp.note(:'re', 'F2', 'MATH', 1, 6), pg_temp.note(:'re', 'F2', 'MATH', 2, 7), pg_temp.note(:'re', 'F2', 'FR', 1, 10), pg_temp.note(:'re', 'F2', 'FR', 2, 11),
       pg_temp.note(:'re', 'F2', 'ANG', 1, 9),
       pg_temp.note(:'re', 'G1', 'MATH', 1, 15), pg_temp.note(:'re', 'G1', 'FR', 1, 14), pg_temp.note(:'re', 'G1', 'FR', 2, 15),
       pg_temp.note(:'re', 'G2', 'FR', 1, 9),
-- 6e B : H1 Math 15 → admis
       pg_temp.note(:'re', 'H1', 'MATH', 1, 15),
-- 3e A (classe d'examen) : Math 5, Français 3
--   A1 : Math 10 et 12 → 11 ; Fr 9 et 8 → 8,5      → (55 + 25,5) / 8 = 10,0625 → 10,06  admise
--   B1 : Math 8 (absent séq. 2) ; Fr 11 et 7 → 9    → (40 + 27) / 8 = 8,375 → 8,38 (moitié arrondie vers le haut)
--   C1 : aucune note au trimestre 1
       pg_temp.note(:'re', 'A1', 'MATH', 1, 10), pg_temp.note(:'re', 'A1', 'MATH', 2, 12), pg_temp.note(:'re', 'A1', 'FR', 1, 9), pg_temp.note(:'re', 'A1', 'FR', 2, 8),
       pg_temp.note(:'re', 'B1', 'MATH', 1, 8), pg_temp.note(:'re', 'B1', 'FR', 1, 11), pg_temp.note(:'re', 'B1', 'FR', 2, 7) \g /dev/null

select pg_temp.verifier((select count(*) from public.res_a_recalculer where etablissement_id = :'re') = 3, 'résultats : chaque classe touchée est marquée à recalculer');
select public._res_rafraichir(:'re') as n_recalc \gset
select pg_temp.verifier(:n_recalc = 3 and not exists (select 1 from public.res_a_recalculer where etablissement_id = :'re'),
  'résultats : recalcul des seules classes marquées, file vidée');
select pg_temp.verifier((select array_agg(moyenne order by moyenne) from public._res_moyennes(:'c6a', :'rx') where periode = 't1' and moyenne is not null) = '{8.00,9.00,11.00,14.83}'::numeric[],
  'résultats : moyennes T1 identiques aux bulletins (pondération, arrondi au centième)');
select pg_temp.verifier((select moyenne from public._res_moyennes(:'c3a', :'rx') m join public.inscriptions i on i.id = m.inscription_id join public.eleves e on e.id = i.eleve_id
   where periode = 't1' and e.matricule = 'B1') = 8.38, 'résultats : 8,375 arrondi à 8,38 comme dans l''application');
select pg_temp.verifier((select row(inscrits, inscrits_f, inscrits_g, concernes, valides, valides_f, valides_g, admis, admis_f, admis_g, incomplets, non_classes, somme_moyennes)
     = row(5, 2, 3, 4, 3, 2, 1, 2, 1, 1, 1, 1, 33.83::numeric) from public.res_classes where classe_id = :'c6a' and periode = 't1'),
  'résultats 6e A T1 : 5 inscrits, 4 concernés, 3 résultats valides, 2 admis (1 fille, 1 garçon), 1 incomplet, 1 non classé');
select pg_temp.verifier((select concernes = 0 and valides = 0 from public.res_classes where classe_id = :'c6a' and periode = 't2'),
  'résultats : trimestre sans note → aucun résultat (pas de taux à 0 %)');
select pg_temp.verifier((select valides = 2 and admis = 1 and concernes = 2 and inscrits = 3 from public.res_classes where classe_id = :'c3a' and periode = 't1'),
  'résultats 3e A T1 : élève sans note exclu des taux mais compté dans l''effectif');
select pg_temp.verifier((select sum(valides) = 6 and sum(admis) = 4 from public.res_classes where etablissement_id = :'re' and periode = 't1'),
  'résultats établissement T1 : taux pondéré par les effectifs (4 admis / 6), pas une moyenne des taux de classes');
select pg_temp.verifier((select sum(valides) = 4 and sum(admis) = 3 from public.res_classes where etablissement_id = :'re' and periode = 't1'
   and classe_id in (:'c6a', :'c6b')), 'résultats niveau 6e : 3 admis sur 4 (75 %), et non la moyenne 66,7 % / 100 %');
select pg_temp.verifier((select valides = 3 and admis = 2 and somme_moyennes = 33.83 from public.res_classes where classe_id = :'c6a' and periode = 'a'),
  'résultats annuels : moyenne des notes trimestrielles disponibles');

-- Évaluations régionales (classe d'examen seulement) : séquence 2
--   Math : A1 12 présent, B1 absent → effectif 2, 1 présent, 1 absent (garçon), 1 note ≥ 10
--   Fr   : A1 8, B1 7               → 2 présents, aucune note ≥ 10
select pg_temp.verifier((select row(effectif, pres, pres_f, abs, abs_g, moy, somme_notes) = row(2, 1, 1, 1, 1, 1, 12::numeric)
   from public.res_regionales where classe_id = :'c3a' and sequence = 2 and matiere_id = :'mm'),
  'évaluation régionale séq. 2, Math : présents, absents et notes ≥ seuil par sexe');
select pg_temp.verifier((select pres = 2 and abs = 0 and moy = 0 from public.res_regionales where classe_id = :'c3a' and sequence = 2 and matiere_id = :'mf'),
  'évaluation régionale séq. 2, Français : 2 présents, aucune note ≥ 10');
select pg_temp.verifier(not exists (select 1 from public.res_regionales where classe_id in (:'c6a', :'c6b')),
  'évaluations régionales : classes hors examen ignorées');
select pg_temp.verifier(not exists (select 1 from public.res_regionales where classe_id = :'c3a' and sequence = 3),
  'évaluations régionales : séquence sans note → pas de ligne (jamais « tous absents »)');

-- Recalcul ciblé : une note modifiée ne marque que sa classe
select pg_temp.note(:'re', 'F2', 'MATH', 2, 9) \g /dev/null
select pg_temp.verifier((select array_agg(classe_id) from public.res_a_recalculer where etablissement_id = :'re') = array[:'c6a'::uuid],
  'recalcul ciblé : seule la classe de la note modifiée est marquée');
select public._res_rafraichir(:'re') \g /dev/null
-- F2 : Math 6 et 9 → 7,5 ; (30 + 21 + 9) / 7 = 8,57
select pg_temp.verifier((select somme_moyennes = 34.40 from public.res_classes where classe_id = :'c6a' and periode = 't1'), 'recalcul ciblé : résultats mis à jour');

-- Réglages : exclusion des incomplets, seuil de réussite de l'établissement
insert into public.res_reglages (etablissement_id, exclure_incomplets) values (:'re', true);
select public._res_rafraichir(:'re') \g /dev/null
select pg_temp.verifier((select valides = 2 and admis = 1 and incomplets = 1 from public.res_classes where classe_id = :'c6a' and periode = 't1'),
  'réglage : élèves incomplets exclus des taux sur demande (et toujours comptés)');
update public.res_reglages set exclure_incomplets = false where etablissement_id = :'re';
insert into public.pv_reglages (etablissement_id, seuil_reussite) values (:'re', 12);
select pg_temp.verifier((select count(*) from public.res_a_recalculer where etablissement_id = :'re') = 3, 'seuil modifié : tout l''établissement est à recalculer');
select public._res_rafraichir(:'re') \g /dev/null
select pg_temp.verifier((select admis = 1 from public.res_classes where classe_id = :'c6a' and periode = 't1')
   and (select moy = 1 from public.res_regionales where classe_id = :'c3a' and sequence = 2 and matiere_id = :'mm'),
  'seuil de réussite de l''établissement (12) appliqué aux deux chaînes');
update public.pv_reglages set seuil_reussite = 10 where etablissement_id = :'re';

-- Versions officielles : verrouillage du trimestre 1
update public.sequences set verrouillee = true where exercice_id = :'rx' and numero = 1;
select pg_temp.verifier(not exists (select 1 from public.res_versions where etablissement_id = :'re'), 'version officielle : rien tant que le trimestre n''est pas clos');
update public.sequences set verrouillee = true where exercice_id = :'rx' and numero = 2;
select pg_temp.verifier((select array_agg(type || ':' || periode || ':' || version order by periode) from public.res_versions where etablissement_id = :'re')
   = '{regional:s2:1,trimestriel:t1:1}', 'trimestre 1 verrouillé : version officielle 1 du T1 et de l''évaluation régionale séq. 2');
select pg_temp.verifier((select (totaux->>'valides')::int = 6 and (totaux->>'admis')::int = 4 and donnees->>'seuil' = '10.00' and departement_id = :'res_dep'
     and jsonb_array_length(donnees->'lignes') = 3 and not (donnees::text ~ 'inscription_id|F1|Élève')
   from public.res_versions where etablissement_id = :'re' and periode = 't1'),
  'version officielle : agrégats seuls (aucun élève), seuil et rattachement figés');
update public.sequences set verrouillee = true where exercice_id = :'rx' and numero = 2;
select public._res_finaliser(:'re', :'rx') as n_versions \gset
select pg_temp.verifier(:n_versions = 0 and (select count(*) from public.res_versions where etablissement_id = :'re') = 2,
  'version officielle : pas de doublon si rien n''a changé');
select set_config('app.re', :'re', false) \g /dev/null
do $$ begin perform pg_temp.note(current_setting('app.re')::uuid, 'B1', 'MATH', 2, 14); raise exception 'note sur séquence verrouillée';
exception when sqlstate 'P0001' then raise notice 'ok : version officielle protégée (séquence verrouillée)'; end $$;

-- Correction : déverrouillage, note ajoutée, reverrouillage → version 2, historique conservé, DDES prévenue
update public.sequences set verrouillee = false where exercice_id = :'rx' and numero = 2;
select pg_temp.note(:'re', 'B1', 'MATH', 2, 14) \g /dev/null
update public.sequences set verrouillee = true where exercice_id = :'rx' and numero = 2;
select pg_temp.verifier((select array_agg(version order by version) from public.res_versions where etablissement_id = :'re' and periode = 't1') = '{1,2}'
   and (select (totaux->>'admis')::int from public.res_versions where etablissement_id = :'re' and periode = 't1' and version = 1) = 4
   and (select (totaux->>'admis')::int from public.res_versions where etablissement_id = :'re' and periode = 't1' and version = 2) = 5,
  'correction après finalisation : version 2 créée (5 admis), version 1 conservée (4 admis)');
select pg_temp.verifier((select (totaux->>'pres')::int = 4 and (totaux->>'abs')::int = 0 from public.res_versions where etablissement_id = :'re' and periode = 's2' and version = 2),
  'correction : évaluation régionale séq. 2 recalculée (absent devenu présent)');
select pg_temp.verifier((select count(*) from public.inst_notifications where delegation_id = :'res_ddes' and type = 'resultats') = 2,
  'correction : la délégation départementale est prévenue de chaque nouvelle version');

-- Classes d'examen réglées par l'établissement : la 3e n'en est plus une → plus d'évaluation régionale
insert into public.er_parametres (etablissement_id, niveaux) values (:'re', '{Tle}');
select public._res_rafraichir(:'re') \g /dev/null
select pg_temp.verifier(not exists (select 1 from public.res_regionales where etablissement_id = :'re'), 'classes d''examen : réglage de l''établissement respecté');
delete from public.er_parametres where etablissement_id = :'re';

-- Séquences régionales réglées par la DRES (région de rattachement)
insert into public.res_sequences_regionales (region_id, sequences) values (:'res_region', '{1,3,5}');
select pg_temp.verifier(public._res_sequences_regionales(:'re'::uuid) = '{1,3,5}'::smallint[] and public._res_sequences_regionales(gen_random_uuid()) = '{2,4,6}'::smallint[],
  'séquences régionales : réglage de la région, sinon 2, 4 et 6');
do $$ begin update public.res_sequences_regionales set sequences = '{7}';
  raise exception 'séquence 7 acceptée';
exception when check_violation then raise notice 'ok : séquences régionales limitées à 1-6'; end $$;

-- Droits : rien n'est lisible ni appelable directement
set role authenticated;
do $$ begin perform * from public.res_classes; raise exception 'lecture directe';
exception when insufficient_privilege then raise notice 'ok : résultats calculés fermés à la lecture directe'; end $$;
do $$ begin perform public._res_finaliser(gen_random_uuid(), gen_random_uuid()); raise exception 'appel interne';
exception when insufficient_privilege then raise notice 'ok : fonctions internes du moteur non appelables'; end $$;
reset role;
