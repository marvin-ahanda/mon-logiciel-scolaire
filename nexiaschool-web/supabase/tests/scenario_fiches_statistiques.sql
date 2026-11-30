-- Fiches statistiques internes (0062) : campagne, enseignant, animateur pédagogique rattaché à un département précis,
-- compilation par niveau, établissement, préremplissage de la fiche de la délégation, droits.
reset role;
insert into public.matieres (etablissement_id, code, libelle) select etablissement_id, 'FR', 'Français' from public.classes where id = :'classe_a' returning id as fr_a \gset
insert into public.classes (etablissement_id, libelle, niveau, ordre) select etablissement_id, '6e B', '6e', 2 from public.classes where id = :'classe_a' returning id as classe_b6 \gset
insert into public.classes (etablissement_id, libelle, niveau, ordre) select etablissement_id, '5e A', '5e', 3 from public.classes where id = :'classe_a' returning id as classe_5a \gset
insert into public.attributions (etablissement_id, exercice_id, classe_id, matiere_id, enseignant_id)
select etablissement_id, :'ex_a', x.c, :'fr_a', :'prof_a' from public.classes, (values (:'classe_a'::uuid), (:'classe_b6'::uuid), (:'classe_5a'::uuid)) x(c) where id = :'classe_a';
insert into public.eleves (etablissement_id, matricule, nom, sexe) select etablissement_id, 'FS' || g, 'Élève FS' || g, 'F' from public.classes, generate_series(1, 3) g where id = :'classe_a';
insert into public.inscriptions (etablissement_id, exercice_id, classe_id, eleve_id)
select e.etablissement_id, :'ex_a', :'classe_b6', e.id from public.eleves e where e.matricule like 'FS%' and e.etablissement_id = (select etablissement_id from public.classes where id = :'classe_a');
set role authenticated;
select set_config('request.jwt.claim.sub', :'admin_a', false) \g /dev/null
select (public.creer_personnel('Abena', 'Jean', 'enseignant', 'E9', '') ->> 'id') as abena \gset

-- 1. Paramètres : un département par matière par défaut ; M. ABENA désigné animateur pédagogique du département « Français »
select public.fs_parametres() as par \gset
select (select d ->> 'id' from jsonb_array_elements(:'par'::jsonb -> 'departements') d where d ->> 'nom' = 'Français') as dep_fr \gset
select pg_temp.verifier(:'dep_fr' <> '' and (select jsonb_array_length(m -> 'sous_disciplines') from jsonb_array_elements(:'par'::jsonb -> 'matieres') m where m ->> 'id' = :'fr_a') = 3,
  'paramètres : département « Français » créé par défaut, sous-disciplines du Français proposées (3)');
select pg_temp.verifier(public.fs_animateur_definir(:'abena', array[:'dep_fr'::uuid]) -> 0 ->> 'nom' = 'Français',
  'M. ABENA désigné animateur pédagogique, rattaché au département Français');
select pg_temp.verifier((select d ->> 'animateur' from jsonb_array_elements(public.fs_departements_liste()) d where d ->> 'id' = :'dep_fr') like 'ABENA%',
  'liste des départements : animateur affiché');
select pg_temp.verifier((public.fs_sous_disciplines_definir(:'math_a', array['Algèbre', 'Géométrie', 'Algèbre', ' '])) = '["Algèbre", "Géométrie"]'::jsonb,
  'sous-disciplines d''une matière définies par l''administration (doublons et vides retirés)');
select public.fs_sous_disciplines_definir(:'math_a', '{}') \g /dev/null
do $$ begin perform public.fs_campagne_enregistrer(1, current_date, current_date - 1); raise exception 'ÉCHEC : clôture avant ouverture';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : campagne : clôture avant ouverture refusée'; end $$;
select public.fs_campagne_enregistrer(1, current_date - 1, current_date + 10) ->> 'id' as camp1 \gset
select set_config('app.camp1', :'camp1', false), set_config('app.fr_a', :'fr_a', false), set_config('app.dep_fr', :'dep_fr', false) \g /dev/null

-- 2. Enseignant : notification d'ouverture, fiche préremplie, contrôles, publication vers l'animateur
select set_config('request.jwt.claim.sub', :'prof_a', false) \g /dev/null
select pg_temp.verifier((public.fs_alertes() ->> 'non_lues')::int >= 1
  and exists (select 1 from jsonb_array_elements(public.fs_alertes() -> 'alertes') a where a ->> 'message' like 'Fiches statistiques du trimestre 1 attendues jusqu''au %'),
  'enseignant notifié : « Fiches statistiques du trimestre 1 attendues jusqu''au … »');
select pg_temp.verifier((select count(*) from jsonb_array_elements(public.fs_accueil() -> 'campagnes' -> 0 -> 'fiches') f where f ->> 'matiere_id' = :'fr_a') = 3,
  'tableau de bord : une fiche par classe (Français : 6e A, 6e B, 5e A = 3 fiches)');
select public.fs_fiche_ouvrir(:'camp1', :'fr_a', :'classe_a') as f1 \gset
select :'f1'::jsonb ->> 'id' as fiche1 \gset
select public.fs_fiche_ouvrir(:'camp1', :'fr_a', :'classe_b6') as fb \gset
select :'fb'::jsonb ->> 'id' as fiche_b \gset
select public.fs_fiche_ouvrir(:'camp1', :'fr_a', :'classe_5a') ->> 'id' as fiche_c \gset
select set_config('app.fiche1', :'fiche1', false), set_config('app.fiche_b', :'fiche_b', false) \g /dev/null
select pg_temp.verifier(jsonb_array_length(:'f1'::jsonb -> 'donnees' -> 'lignes') = 1 and :'f1'::jsonb ->> 'classe' = '6e A' and (:'fb'::jsonb -> 'classes' -> 0 ->> 'effectif')::int = 3
  and :'f1'::jsonb #>> '{departement,animateur}' like 'ABENA%' and jsonb_array_length(:'f1'::jsonb -> 'sous_disciplines_matiere') = 3 and :'fiche1' <> :'fiche_b',
  'fiche préremplie pour une seule classe (6e A), effectif, département et animateur, sous-disciplines proposées');
create or replace function pg_temp.ligne(c text, sd text, pv int, pr int, dg int, hd int, hf int, ae int default 0, ael int default 0) returns jsonb language sql as $$
  select jsonb_build_object('classe_id', c, 'sous_discipline', sd, 'prevues_t', pv, 'prevues_p', null, 'faites_t', pr, 'faites_p', null, 'digit_t', dg, 'digit_p', null,
                            'heures_dues_t', hd, 'heures_dues_p', null, 'heures_faites_t', hf, 'heures_faites_p', null, 'abs_enseignant', ae, 'abs_eleves', ael) $$;
select jsonb_build_object('sous_disciplines', true, 'lignes', jsonb_build_array(
  pg_temp.ligne(:'classe_a', 'Orthographe / Vocabulaire / Conjugaison / Grammaire', 108, 98, 10, 108, 108),
  pg_temp.ligne(:'classe_a', 'Expression écrite / Expression orale', 108, 108, 0, 108, 108),
  pg_temp.ligne(:'classe_b6', '', 100, 80, 0, 100, 90, 4, 10))) as don_a \gset
select jsonb_build_object('lignes', jsonb_build_array(pg_temp.ligne(:'classe_b6', '', 100, 80, 0, 100, 90, 4, 10))) as don \gset
select set_config('app.don', :'don', false) \g /dev/null
select public.fs_fiche_enregistrer(:'fiche1', :'don_a'::jsonb) -> 'donnees' as d1 \gset
select pg_temp.verifier(jsonb_array_length(:'d1'::jsonb -> 'lignes') = 2 and (:'d1'::jsonb ->> 'sous_disciplines')::boolean,
  'brouillon enregistré : sous-disciplines activées, ligne d''une autre classe ignorée');
do $$ begin perform public.fs_fiche_publier(current_setting('app.fiche1')::uuid); raise exception 'ÉCHEC : publication sans aperçu';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : publication refusée avant « Terminer » (aperçu)'; end $$;
do $$ begin perform public.fs_fiche_enregistrer(current_setting('app.fiche_b')::uuid,
    jsonb_set(current_setting('app.don')::jsonb, '{lignes,0,prevues_t}', 'null'), true); raise exception 'ÉCHEC : leçons prévues manquantes acceptées';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : terminer : leçons prévues obligatoires — %', sqlerrm; end $$;
do $$ begin perform public.fs_fiche_enregistrer(current_setting('app.fiche_b')::uuid,
    jsonb_set(current_setting('app.don')::jsonb, '{lignes,0,faites_t}', '-3'), false); raise exception 'ÉCHEC : valeur négative acceptée';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : valeur négative refusée'; end $$;
do $$ begin perform public.fs_fiche_enregistrer(current_setting('app.fiche_b')::uuid,
    jsonb_set(current_setting('app.don')::jsonb, '{lignes,0,abs_enseignant}', '500'), true); raise exception 'ÉCHEC : absences > heures dues';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : absences de l''enseignant supérieures aux heures dues refusées'; end $$;
select pg_temp.verifier(public.fs_fiche_enregistrer(:'fiche1', :'don_a'::jsonb, true) ->> 'statut' = 'terminee', 'fiche terminée : aperçu');
select pg_temp.verifier(public.fs_fiche_publier(:'fiche1') ->> 'destinataire' = 'animateur', 'publiée : envoyée à l''animateur pédagogique de Français');
select public.fs_fiche_enregistrer(:'fiche_b', :'don'::jsonb, true) \g /dev/null
select public.fs_fiche_publier(:'fiche_b') \g /dev/null
select public.fs_fiche_enregistrer(:'fiche_c', jsonb_build_object('lignes', jsonb_build_array(pg_temp.ligne(:'classe_5a', '', 50, 40, 5, 60, 50))), true) \g /dev/null
select public.fs_fiche_publier(:'fiche_c') \g /dev/null
do $$ begin perform public.fs_fiche_enregistrer(current_setting('app.fiche1')::uuid, current_setting('app.don')::jsonb); raise exception 'ÉCHEC : fiche publiée modifiée';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : fiche publiée non modifiable par l''enseignant'; end $$;
do $$ begin perform public.fs_departement_suivi(current_setting('app.camp1')::uuid, current_setting('app.dep_fr')::uuid); raise exception 'ÉCHEC : enseignant voit le département';
exception when insufficient_privilege then raise notice 'ok : suivi du département réservé à son animateur (et à l''administration)'; end $$;
do $$ begin perform public.fs_parametres(); raise exception 'ÉCHEC : enseignant aux paramètres';
exception when insufficient_privilege or sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : paramètres réservés à l''administration'; end $$;
-- Mathématiques : aucun animateur → directement à l'administration
select public.fs_fiche_ouvrir(:'camp1', :'math_a', :'classe_a') ->> 'id' as fiche_m \gset
select public.fs_fiche_enregistrer(:'fiche_m', jsonb_build_object('lignes', jsonb_build_array(pg_temp.ligne(:'classe_a', '', 90, 81, 0, 120, 120, 6, 0))), true) \g /dev/null
select set_config('app.fiche_m', :'fiche_m', false) \g /dev/null
select pg_temp.verifier(public.fs_fiche_publier(:'fiche_m') ->> 'destinataire' = 'administration', 'matière sans animateur : fiche envoyée directement à l''administration');

-- 3. Animateur pédagogique (M. ABENA) : fiche reçue, renvoi pour correction, compilation, publication
select set_config('request.jwt.claim.sub', :'abena', false) \g /dev/null
select pg_temp.verifier(exists (select 1 from jsonb_array_elements(public.fs_alertes() -> 'alertes') a where a ->> 'type' = 'recue')
  and public.fs_accueil() -> 'departements_animes' -> 0 ->> 'nom' = 'Français', 'animateur notifié : fiche reçue ; département Français dans son espace');
select public.fs_departement_suivi(:'camp1', :'dep_fr') as sd \gset
select pg_temp.verifier(jsonb_array_length(:'sd'::jsonb -> 'lignes') = 4 and :'sd'::jsonb #>> '{attendues,0,fiche,statut}' = 'publiee',
  'suivi du département : fiche publiée, 4 lignes à compiler');
select pg_temp.verifier(public.fs_fiche_lire(:'fiche1') ->> 'statut' = 'publiee', 'l''animateur lit la fiche de l''enseignant');
do $$ begin perform public.fs_fiche_lire(current_setting('app.fiche_m')::uuid);
  raise exception 'ÉCHEC : animateur lit une autre matière';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : l''animateur ne lit que les fiches de son département'; end $$;
select pg_temp.verifier(public.fs_fiche_renvoyer(:'fiche_b', 'Vérifiez les heures faites en 6e B.') ->> 'statut' = 'a_corriger', 'fiche renvoyée pour correction avec motif');
select set_config('request.jwt.claim.sub', :'prof_a', false) \g /dev/null
select pg_temp.verifier(exists (select 1 from jsonb_array_elements(public.fs_alertes() -> 'alertes') a where a ->> 'type' = 'retour' and a ->> 'message' like '%6e B%'),
  'enseignant notifié du renvoi, avec le motif');
select public.fs_fiche_enregistrer(:'fiche_b', jsonb_set(:'don'::jsonb, '{lignes,0,heures_faites_t}', '95'), true) \g /dev/null
select public.fs_fiche_publier(:'fiche_b') \g /dev/null
select public.fs_alertes_lues() \g /dev/null
select pg_temp.verifier(not exists (select 1 from jsonb_array_elements(public.fs_alertes() -> 'alertes') a where not (a ->> 'lue')::boolean), 'alertes marquées comme lues');
select set_config('request.jwt.claim.sub', :'abena', false) \g /dev/null
select pg_temp.verifier(public.fs_departement_publier(:'camp1', :'dep_fr', 'RAS') ->> 'statut' = 'publiee', 'fiche du département publiée vers l''administration');

-- 4. Administration : suivi, fiche de l'établissement par niveau (6e A + 6e B = « 6e »), signature et cachet
select set_config('request.jwt.claim.sub', :'admin_a', false) \g /dev/null
select public.fs_etablissement_suivi(:'camp1') as se \gset
select set_config('app.se', :'se', false) \g /dev/null
create or replace function pg_temp.niv(m text, n text, k text) returns numeric language sql as $$
  select (l ->> k)::numeric from jsonb_array_elements(current_setting('app.se')::jsonb -> 'lignes_par_niveau') l where l ->> 'matiere' = m and l ->> 'niveau' = n $$;
select pg_temp.verifier(pg_temp.niv('Français', '6e', 'classes') = 2 and pg_temp.niv('Français', '6e', 'prevues_t') = 316 and pg_temp.niv('Français', '6e', 'heures_faites_t') = 311
  and pg_temp.niv('Français', '5e', 'prevues_t') = 50 and pg_temp.niv('Mathématiques', '6e', 'faites_t') = 81,
  'établissement : une ligne par niveau et par discipline (6e A et 6e B regroupées en « 6e »), sommes exactes');
select pg_temp.verifier((select count(*) from jsonb_array_elements(current_setting('app.se')::jsonb -> 'departements') d where d #>> '{fiche,statut}' = 'publiee') = 1
  and exists (select 1 from jsonb_array_elements(current_setting('app.se')::jsonb -> 'enseignants') e where e ->> 'statut' = 'publiee'),
  'suivi : départements et enseignants, avec l''état de chaque fiche');
select pg_temp.verifier((public.fs_etablissement_publier(:'camp1', '{"signature": true, "cachet": true}') -> 'donnees' ->> 'signature')::boolean,
  'fiche de l''établissement publiée, avec signature et cachet du chef d''établissement');
select set_config('request.jwt.claim.sub', :'admin_b', false) \g /dev/null
do $$ begin perform public.fs_fiche_lire(current_setting('app.fiche1')::uuid); raise exception 'ÉCHEC : autre établissement';
exception when sqlstate 'P0001' or insufficient_privilege then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : un autre établissement ne lit pas les fiches'; end $$;
do $$ begin perform public.fs_etablissement_suivi(current_setting('app.camp1')::uuid); raise exception 'ÉCHEC : autre établissement (suivi)';
exception when sqlstate 'P0001' or insufficient_privilege then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : campagne d''un autre établissement introuvable'; end $$;

-- 4 bis. Fiches par section : francophone (6e A, 6e B) et anglophone (5e A), publiées séparément
reset role;
insert into public.sections (etablissement_id, libelle, ordre) select etablissement_id, 'Francophone FS', 1 from public.classes where id = :'classe_a' returning id as sec_fr \gset
insert into public.sections (etablissement_id, libelle, ordre) select etablissement_id, 'Anglophone FS', 2 from public.classes where id = :'classe_a' returning id as sec_en \gset
update public.classes set section_id = :'sec_fr' where id in (:'classe_a', :'classe_b6');
update public.classes set section_id = :'sec_en' where id = :'classe_5a';
-- les lignes des fiches portent la section de la classe à leur création : on les met à jour comme le ferait une nouvelle publication
update public.fs_fiches f set donnees = jsonb_set(donnees, '{lignes}', (select jsonb_agg(l || jsonb_build_object('section_id', (select section_id from public.classes where id = (l ->> 'classe_id')::uuid)))
  from jsonb_array_elements(donnees -> 'lignes') l)) where f.campagne_id = :'camp1' and f.niveau in ('enseignant', 'departement');
set role authenticated; select set_config('request.jwt.claim.sub', :'admin_a', false) \g /dev/null
select public.fs_etablissement_suivi(:'camp1', :'sec_fr') as sfr \gset
select pg_temp.verifier(jsonb_array_length(:'sfr'::jsonb -> 'sections') >= 2
  and not exists (select 1 from jsonb_array_elements(:'sfr'::jsonb -> 'lignes_par_niveau') l where l ->> 'niveau' = '5e')
  and exists (select 1 from jsonb_array_elements(:'sfr'::jsonb -> 'lignes_par_niveau') l where l ->> 'niveau' = '6e' and (l ->> 'prevues_t')::numeric = 316),
  'fiche de la section francophone : seulement ses classes (6e), la 5e anglophone exclue');
select pg_temp.verifier(public.fs_etablissement_publier(:'camp1', jsonb_build_object('section_id', :'sec_en')) -> 'donnees' ->> 'section' = 'Anglophone FS'
  and (public.fs_etablissement_suivi(:'camp1', :'sec_en') -> 'lignes_par_niveau' -> 0 ->> 'niveau') = '5e',
  'fiche de la section anglophone publiée séparément');
select pg_temp.verifier((public.fs_etablissement_suivi(:'camp1') #>> '{fiche,statut}') = 'publiee', 'la fiche d''ensemble de l''établissement reste distincte');

-- 5. Délégation (DDES) : fiche préremplie avec la fiche interne publiée ; trimestre 2 : valeurs cumulées reprises
reset role;
select public._inst_preremplir((select etablissement_id from public.classes where id = :'classe_a'), '2026-2027', 't1') as pre \gset
select pg_temp.verifier(:'pre'::jsonb #>> '{sources,lignes}' = 'fiche_interne'
  and exists (select 1 from jsonb_array_elements(:'pre'::jsonb -> 'lignes') l where l ->> 'classe' = '6e' and l ->> 'discipline' = 'Français' and (l ->> 'prevues_t')::numeric = 316)
  and (:'pre'::jsonb #>> '{assiduite,enseignants,heures_absence}')::numeric = 10,
  'fiche de la délégation préremplie : une ligne par niveau et discipline, assiduité des enseignants');
select pg_temp.verifier(jsonb_array_length(public._inst_preremplir((select etablissement_id from public.classes where id = :'classe_a'), '2026-2027', 't2') -> 'lignes') >= 1,
  'trimestre sans fiche interne : préremplissage habituel conservé');
set role authenticated;
select set_config('request.jwt.claim.sub', :'admin_a', false) \g /dev/null
select public.fs_campagne_enregistrer(2, current_date - 1, current_date + 10) ->> 'id' as camp2 \gset
select set_config('request.jwt.claim.sub', :'prof_a', false) \g /dev/null
select public.fs_fiche_ouvrir(:'camp2', :'fr_a', :'classe_b6') as f2 \gset
select pg_temp.verifier(jsonb_array_length(:'f2'::jsonb -> 'donnees' -> 'lignes') = 1
  and (select (l ->> 'prevues_t')::int from jsonb_array_elements(:'f2'::jsonb -> 'donnees' -> 'lignes') l where l ->> 'classe' = '6e B') = 100,
  'trimestre 2 : valeurs du trimestre 1 reprises (cumul depuis la rentrée)');
select set_config('request.jwt.claim.sub', :'admin_a', false) \g /dev/null
do $$ begin perform public.fs_campagne_supprimer(current_setting('app.camp1')::uuid); raise exception 'ÉCHEC : campagne publiée supprimée';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : campagne avec fiches publiées non supprimable'; end $$;
select pg_temp.verifier(public.fs_animateur_definir(:'abena', '{}') = '[]'::jsonb, 'retrait de la fonction d''animateur pédagogique');
reset role;
