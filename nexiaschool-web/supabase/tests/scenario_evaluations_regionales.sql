-- Fiches statistiques des évaluations régionales (0065) : classes d'examen, fiche de l'enseignant (une par matière),
-- contrôles, animateur pédagogique, fiche de l'établissement par niveau et par section, transmission à la DDES (campagne
-- « regionale », distincte des fiches pédagogiques), synthèse départementale et consolidation régionale (DRES).
-- Suite du scénario du pilotage institutionnel et des campagnes des délégations (mêmes comptes : E1, D1N, R1, P).
reset role;
-- 0069 a retiré la saisie manuelle : ce scénario reconstitue l'historique tel qu'il était établi avant le retrait, en
-- rendant temporairement aux fonctions d'origine (_hist_*) leur nom public ; scenario_retrait_regionales.sql rétablit et
-- vérifie ensuite le retrait.
create or replace function pg_temp.permuter_saisie_regionale(p_historique boolean) returns void language plpgsql as $$
declare f text; n text;
begin
  foreach f in array array['er_campagne_enregistrer(integer, date, date)', 'er_fiche_ouvrir(uuid, uuid)', 'er_fiche_enregistrer(uuid, jsonb, boolean)',
    'er_fiche_rouvrir(uuid)', 'er_fiche_publier(uuid)', 'er_fiche_renvoyer(uuid, text)', 'er_departement_publier(uuid, uuid, text)',
    'er_etablissement_publier(uuid, jsonb)', 'inst_campagne_enregistrer(jsonb)', 'console_inst_campagne(jsonb)', 'inst_fiche_preparer(uuid)',
    'inst_synthese_preparer(uuid)', 'inst_fiche_publier(uuid, boolean)', 'inst_fiche_enregistrer(uuid, jsonb, boolean)'] loop
    n := split_part(f, '(', 1);
    if p_historique then
      execute format('alter function public.%s rename to %I', f, n || '_retire');
      execute format('alter function public.%s rename to %I', '_hist_' || f, n);
      execute format('grant execute on function public.%s to authenticated', f);
    else
      execute format('revoke execute on function public.%s from public, anon, authenticated', f);
      execute format('alter function public.%s rename to %I', f, '_hist_' || n);
      execute format('alter function public.%s rename to %I', n || '_retire' || substr(f, length(n) + 1), n);
    end if;
  end loop;
end $$;
select pg_temp.permuter_saisie_regionale(true) \g /dev/null
select id as ex1 from public.exercices where etablissement_id = :'etab1' and actif \gset
insert into public.sections (etablissement_id, libelle) values (:'etab1', 'Francophone ER') returning id as sec_fr \gset
insert into public.sections (etablissement_id, libelle) values (:'etab1', 'Anglophone ER') returning id as sec_en \gset
insert into public.classes (etablissement_id, libelle, niveau, ordre, section_id) values (:'etab1', '3e E1', '3e', 30, :'sec_fr') returning id as c3e \gset
insert into public.classes (etablissement_id, libelle, niveau, ordre, section_id) values (:'etab1', '1re D2', '1re', 31, :'sec_fr') returning id as c1re \gset
insert into public.classes (etablissement_id, libelle, niveau, ordre, section_id) values (:'etab1', 'Form 5 A', 'Form 5', 32, :'sec_en') returning id as cf5 \gset
insert into public.classes (etablissement_id, libelle, niveau, ordre, section_id) values (:'etab1', '4e B', '4e', 29, :'sec_fr') returning id as c4e \gset
insert into public.matieres (etablissement_id, code, libelle) values (:'etab1', 'HIST', 'Histoire ER') returning id as hist \gset
insert into public.matieres (etablissement_id, code, libelle) values (:'etab1', 'PHY', 'Physique ER') returning id as phy \gset
-- 3e E1 : 6 filles, 6 garçons ; 1re D2 : 4 filles, 4 garçons ; Form 5 A : 3 filles, 3 garçons
insert into public.eleves (etablissement_id, matricule, nom, sexe)
select :'etab1', 'ER' || c || g, 'Élève ER ' || c || g, case when g % 2 = 0 then 'F' else 'M' end
  from (values ('3', 12), ('1', 8), ('F', 6)) x(c, n), generate_series(1, x.n) g;
insert into public.inscriptions (etablissement_id, exercice_id, classe_id, eleve_id)
select :'etab1', :'ex1', case left(substr(e.matricule, 3), 1) when '3' then :'c3e'::uuid when '1' then :'c1re'::uuid else :'cf5'::uuid end, e.id
  from public.eleves e where e.etablissement_id = :'etab1' and e.matricule like 'ER%';
set role authenticated;
select pg_temp.etre(:'E1') \g /dev/null
select (public.creer_personnel('Mbida', 'Rose', 'enseignant', 'ER1', '') ->> 'id') as mbida \gset
select (public.creer_personnel('Tchoua', 'Paul', 'enseignant', 'ER2', '') ->> 'id') as tchoua \gset
reset role;
insert into public.attributions (etablissement_id, exercice_id, classe_id, matiere_id, enseignant_id) values
  (:'etab1', :'ex1', :'c3e', :'hist', :'mbida'), (:'etab1', :'ex1', :'c1re', :'hist', :'mbida'), (:'etab1', :'ex1', :'c4e', :'hist', :'mbida'),
  (:'etab1', :'ex1', :'cf5', :'phy', :'tchoua');
set role authenticated;
select set_config('app.hist', :'hist', false), set_config('app.phy', :'phy', false), set_config('app.mbida', :'mbida', false) \g /dev/null

-- 1. Paramètres : classes d'examen détectées (3e, 1re, Form 5 ; pas la 4e), campagne du trimestre 1
select pg_temp.etre(:'E1') \g /dev/null
select public.er_parametres() as par \gset
select pg_temp.verifier(exists (select 1 from jsonb_array_elements(:'par'::jsonb -> 'niveaux') n where n ->> 'niveau' = '3e' and (n ->> 'examen')::boolean)
  and exists (select 1 from jsonb_array_elements(:'par'::jsonb -> 'niveaux') n where n ->> 'niveau' = 'Form 5' and (n ->> 'examen')::boolean)
  and exists (select 1 from jsonb_array_elements(:'par'::jsonb -> 'niveaux') n where n ->> 'niveau' = '4e' and not (n ->> 'examen')::boolean),
  'classes d''examen détectées : 3e, 1re, Form 5 (équivalent anglophone) ; la 4e n''en est pas une');
select pg_temp.verifier(not ((public.er_niveaux_definir(array['3e', '4e']) -> 'niveaux') @> '[{"niveau": "1re", "examen": true}]')
  and (public.er_parametres() -> 'niveaux') @> '[{"niveau": "4e", "examen": true}]',
  'niveaux d''examen modifiables par l''administration');
select pg_temp.verifier((public.er_niveaux_definir(null) ->> 'personnalise')::boolean = false, 'retour à la détection automatique');
select public.er_campagne_enregistrer(1, public._aujourdhui() - 1, public._aujourdhui() + 10) ->> 'id' as ecamp \gset
select set_config('app.ecamp', :'ecamp', false) \g /dev/null
-- département « Histoire ER » : animatrice Mme MBIDA ; Physique sans animateur (fiche directe à l'administration)
select public.fs_parametres() as fsp \gset
select (select d ->> 'id' from jsonb_array_elements(:'fsp'::jsonb -> 'departements') d where d ->> 'nom' = 'Histoire ER') as dep_h \gset
select public.fs_animateur_definir(:'mbida', array[:'dep_h'::uuid]) \g /dev/null

-- 2. Enseignante : une fiche par matière, ses classes d'examen seulement (3e E1, 1re D2 ; pas la 4e B)
select pg_temp.etre(:'mbida') \g /dev/null
select pg_temp.verifier(exists (select 1 from jsonb_array_elements(public.er_alertes() -> 'alertes') a where a ->> 'message' like 'Fiches des évaluations régionales du trimestre 1%'),
  'enseignante notifiée de l''ouverture de la campagne des évaluations régionales');
select public.er_accueil() as acc \gset
select pg_temp.verifier(jsonb_array_length(:'acc'::jsonb -> 'campagnes' -> 0 -> 'fiches') = 1
  and :'acc'::jsonb -> 'campagnes' -> 0 -> 'fiches' -> 0 -> 'classes' = '["3e E1", "1re D2"]'::jsonb,
  'tableau de bord : une fiche (Histoire ER) couvrant 3e E1 et 1re D2');
select public.er_fiche_ouvrir(:'ecamp', :'hist') as fo \gset
select :'fo'::jsonb ->> 'id' as efiche \gset
select set_config('app.efiche', :'efiche', false) \g /dev/null
select pg_temp.verifier(jsonb_array_length(:'fo'::jsonb -> 'donnees' -> 'lignes') = 2
  and (:'fo'::jsonb -> 'classes' -> 0 ->> 'effectif_f')::int = 6 and (:'fo'::jsonb -> 'classes' -> 0 ->> 'effectif_g')::int = 6
  and :'fo'::jsonb -> 'donnees' -> 'lignes' -> 0 -> 'pres_f' = 'null'::jsonb,
  'fiche créée : une ligne par classe d''examen, effectifs filles et garçons, cases vides (saisie manuelle)');
select pg_temp.verifier(public.er_fiche_ouvrir(:'ecamp', :'hist') ->> 'id' = :'efiche', 'une seule fiche par matière et par campagne');
create or replace function pg_temp.ler(c text, pf int, pg int, af int, ag int, mf int, mg int) returns jsonb language sql as $$
  select jsonb_build_object('classe_id', c, 'pres_f', pf, 'pres_g', pg, 'abs_f', af, 'abs_g', ag, 'moy_f', mf, 'moy_g', mg) $$;
-- contrôles
do $$ begin perform public.er_fiche_enregistrer(current_setting('app.efiche')::uuid, jsonb_build_object('lignes', jsonb_build_array(
    jsonb_build_object('classe_id', (select c.id from public.classes c where c.libelle = '3e E1'), 'pres_f', 2.5))));
  raise exception 'ÉCHEC : décimal accepté';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : nombres entiers exigés'; end $$;
select public.er_fiche_enregistrer(:'efiche', jsonb_build_object('lignes', jsonb_build_array(pg_temp.ler(:'c3e', 5, 6, 1, 0, 3, 7)))) \g /dev/null
do $$ begin perform public.er_fiche_enregistrer(current_setting('app.efiche')::uuid, public.er_fiche_lire(current_setting('app.efiche')::uuid) -> 'donnees', true);
  raise exception 'ÉCHEC : moyennes > présents';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' or sqlerrm not like '%moyennes ≥ 10 des garçons dépassent%' then raise; end if;
  raise notice 'ok : moyennes ≥ 10 supérieures aux présents refusées'; end $$;
do $$ begin perform public.er_fiche_enregistrer(current_setting('app.efiche')::uuid, jsonb_build_object('lignes', jsonb_build_array(
    pg_temp.ler((select c.id::text from public.classes c where c.libelle = '3e E1'), 6, 6, 1, 0, 3, 4),
    pg_temp.ler((select c.id::text from public.classes c where c.libelle = '1re D2'), 4, 4, 0, 0, 2, 1))), true);
  raise exception 'ÉCHEC : effectif dépassé';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' or sqlerrm not like '%dépassent l''effectif%' then raise; end if; raise notice 'ok : présents + absents au-delà de l''effectif refusés'; end $$;
do $$ begin perform public.er_fiche_enregistrer(current_setting('app.efiche')::uuid, jsonb_build_object('lignes', jsonb_build_array(
    pg_temp.ler((select c.id::text from public.classes c where c.libelle = '3e E1'), 5, 6, 1, 0, 3, 4))), true);
  raise exception 'ÉCHEC : fiche incomplète';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' or sqlerrm not like '1re D2 : complétez toutes les cases%' then raise; end if; raise notice 'ok : fiche incomplète refusée'; end $$;
-- saisie complète : 3e E1 (F 5 présentes, 1 absente, 3 ≥ 10 ; G 6, 0, 4) ; 1re D2 (F 4, 0, 2 ; G 3, 1, 1)
select public.er_fiche_enregistrer(:'efiche', jsonb_build_object('lignes', jsonb_build_array(pg_temp.ler(:'c3e', 5, 6, 1, 0, 3, 4), pg_temp.ler(:'c1re', 4, 3, 0, 1, 2, 1),
  pg_temp.ler(:'c4e', 1, 1, 1, 1, 1, 1))), true) as fe \gset
select pg_temp.verifier(:'fe'::jsonb ->> 'statut' = 'terminee' and jsonb_array_length(:'fe'::jsonb -> 'donnees' -> 'lignes') = 2,
  'fiche terminée (la ligne d''une classe qui n''est pas d''examen est ignorée)');
select pg_temp.verifier(public.er_fiche_publier(:'efiche') ->> 'destinataire' = 'animateur', 'publiée vers l''animatrice pédagogique du département');
do $$ begin perform public.er_fiche_enregistrer(current_setting('app.efiche')::uuid, '{}'::jsonb); raise exception 'ÉCHEC : fiche publiée modifiée';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : fiche publiée non modifiable'; end $$;
-- autre enseignant : Physique (Form 5), sans animateur → administration
select pg_temp.etre(:'tchoua') \g /dev/null
select public.er_fiche_ouvrir(:'ecamp', :'phy') ->> 'id' as efp \gset
select public.er_fiche_enregistrer(:'efp', jsonb_build_object('lignes', jsonb_build_array(pg_temp.ler(:'cf5', 3, 2, 0, 1, 3, 1))), true) \g /dev/null
select pg_temp.verifier(public.er_fiche_publier(:'efp') ->> 'destinataire' = 'administration', 'sans animateur : fiche envoyée directement à l''administration');
do $$ begin perform public.er_fiche_lire(current_setting('app.efiche')::uuid); raise exception 'ÉCHEC : fiche d''un collègue lue';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : un enseignant ne lit pas la fiche d''un collègue'; end $$;

-- 3. Animatrice : suivi, renvoi pour correction, puis fiche du département
select pg_temp.etre(:'mbida') \g /dev/null
select public.er_departement_suivi(:'ecamp', :'dep_h') as ds \gset
select pg_temp.verifier(jsonb_array_length(:'ds'::jsonb -> 'lignes') = 2 and :'ds'::jsonb -> 'attendues' -> 0 #>> '{fiche,statut}' = 'publiee',
  'animatrice : fiches attendues et lignes reçues du département');
select public.er_fiche_renvoyer(:'efiche', 'Vérifiez les absents de la 1re D2.') \g /dev/null
select pg_temp.verifier(exists (select 1 from jsonb_array_elements(public.er_alertes() -> 'alertes') a where a ->> 'type' = 'retour'),
  'fiche renvoyée pour correction : l''enseignante est alertée');
select public.er_fiche_enregistrer(:'efiche', public.er_fiche_lire(:'efiche') -> 'donnees', true) \g /dev/null
select public.er_fiche_publier(:'efiche') \g /dev/null
select pg_temp.verifier(public.er_departement_publier(:'ecamp', :'dep_h', 'RAS') ->> 'statut' = 'publiee', 'fiche du département publiée vers l''administration');

-- 4. Administration : fiche de l'établissement (niveau × matière), sections séparées
select pg_temp.etre(:'E1') \g /dev/null
select public.er_etablissement_suivi(:'ecamp') as es \gset
select pg_temp.verifier(jsonb_array_length(:'es'::jsonb -> 'lignes_par_niveau') = 3
  and exists (select 1 from jsonb_array_elements(:'es'::jsonb -> 'lignes_par_niveau') l where l ->> 'niveau' = '3e' and l ->> 'matiere' = 'Histoire ER'
                and (l ->> 'pres_f')::int = 5 and (l ->> 'moy_g')::int = 4 and (l ->> 'classes')::int = 1)
  and exists (select 1 from jsonb_array_elements(:'es'::jsonb -> 'lignes_par_niveau') l where l ->> 'niveau' = 'Form 5' and l ->> 'matiere' = 'Physique ER'),
  'fiche de l''établissement : une ligne par niveau d''examen et par matière (3e, 1re, Form 5)');
select pg_temp.verifier(jsonb_array_length(public.er_etablissement_suivi(:'ecamp', :'sec_en') -> 'lignes_par_niveau') = 1,
  'section anglophone séparée : seulement la Form 5');
select pg_temp.verifier(public.er_etablissement_publier(:'ecamp', jsonb_build_object('signature', true, 'cachet', true)) ->> 'statut' = 'publiee'
  and public.er_etablissement_publier(:'ecamp', jsonb_build_object('section_id', :'sec_fr')) -> 'donnees' ->> 'section' = 'Francophone ER',
  'fiches de l''établissement et de la section francophone publiées');
do $$ begin perform public.er_campagne_supprimer(current_setting('app.ecamp')::uuid); raise exception 'ÉCHEC : campagne publiée supprimée';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : campagne avec fiches publiées non supprimable'; end $$;
select pg_temp.etre(:'tchoua') \g /dev/null
do $$ begin perform public.er_etablissement_suivi(current_setting('app.ecamp')::uuid); raise exception 'ÉCHEC : enseignant';
exception when insufficient_privilege or sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : fiche de l''établissement réservée à l''administration'; end $$;

-- 5. Délégations : campagne « évaluations régionales », distincte de la campagne pédagogique de la même période
-- (campagnes fixées par les délégations : DDES du Mfoundi pour les établissements, DRES du Centre pour les synthèses)
select pg_temp.etre(:'D1N') \g /dev/null
select public.inst_campagne_enregistrer(json_build_object('type', 'regionale', 'exercice', '2026-2027', 'periode', 't1',
  'ouverture', public._aujourdhui() - 2, 'echeance', public._aujourdhui() + 10)::jsonb) as rcamp \gset
do $$ begin perform public.inst_campagne_enregistrer(jsonb_build_object('type', 'autre', 'exercice', '2026-2027', 'periode', 't2',
    'ouverture', public._aujourdhui(), 'echeance', public._aujourdhui() + 3)); raise exception 'ÉCHEC : type inconnu';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : type de campagne inconnu refusé'; end $$;
select pg_temp.etre(:'R1') \g /dev/null
select public.inst_campagne_enregistrer(json_build_object('type', 'regionale', 'exercice', '2026-2027', 'periode', 't1',
  'ouverture', public._aujourdhui() - 2, 'echeance', public._aujourdhui() + 20)::jsonb) as rcamp_d \gset
reset role;
select pg_temp.verifier((select count(*) from public.inst_campagnes where niveau = 'etablissement' and exercice_libelle = '2026-2027' and periode = 't1'
                          and departement_id = pg_temp.dep('Mfoundi')) = 2,
  'même période : une campagne pédagogique et une campagne des évaluations régionales coexistent');
set role authenticated;
select pg_temp.etre(:'E1') \g /dev/null
select pg_temp.verifier(exists (select 1 from jsonb_array_elements(public.inst_mes_fiches() -> 'campagnes') x where x ->> 'id' = :'rcamp' and x ->> 'type' = 'regionale'),
  'établissement : la campagne des évaluations régionales est proposée (avec son type)');
select public.inst_fiche_preparer(:'rcamp') as rfiche \gset
select public.inst_fiche_lire(:'rfiche') as rf \gset
select pg_temp.verifier(:'rf'::jsonb -> 'brouillon' ->> 'type' = 'regionale' and :'rf'::jsonb #>> '{brouillon,sources,lignes}' = 'fiche_interne'
  and exists (select 1 from jsonb_array_elements(:'rf'::jsonb -> 'brouillon' -> 'lignes') l where l ->> 'niveau' = '1re' and l ->> 'discipline' = 'Histoire ER'
                and (l ->> 'pres_g')::int = 3 and (l ->> 'abs_g')::int = 1 and (l ->> 'moy_f')::int = 2),
  'fiche pour la délégation préremplie avec la fiche des évaluations régionales de l''établissement');
select public.inst_apercu(:'rf'::jsonb -> 'brouillon') as ap \gset
-- réussite : filles (3 + 2 + 3) / (5 + 4 + 3) = 66,67 % ; garçons (4 + 1 + 1) / (6 + 3 + 2) = 54,55 % ; total 14 / 23 = 60,87 %
select pg_temp.verifier((:'ap'::jsonb -> 'indicateurs' -> 'reussite_filles' ->> 'taux')::numeric = 66.67
  and (:'ap'::jsonb -> 'indicateurs' -> 'reussite_garcons' ->> 'taux')::numeric = 54.55
  and (:'ap'::jsonb -> 'indicateurs' -> 'reussite_total' ->> 'taux')::numeric = 60.87
  and (:'ap'::jsonb -> 'indicateurs' -> 'presence' ->> 'taux')::numeric = 88.46,
  'taux de réussite calculés sur les présents (filles 66,67 %, garçons 54,55 %, total 60,87 %), présence 88,46 %');
select pg_temp.verifier((pg_temp.ind('{"type": "regionale", "lignes": [{"niveau": "3e", "discipline": "X", "pres_f": 2, "pres_g": 2, "abs_f": 0, "abs_g": 0, "moy_f": 3, "moy_g": 0}]}')
  -> 'anomalies') @> '[{"niveau": "bloquant", "code": "incoherent"}]', 'délégation : moyennes supérieures aux présents bloquantes');
select pg_temp.verifier((public.inst_fiche_publier(:'rfiche', true) ->> 'version')::int = 1, 'fiche des évaluations régionales publiée vers la DDES');
select pg_temp.etre(:'D1N') \g /dev/null
select public.inst_consolidation(:'rcamp') as rco \gset
select pg_temp.verifier((:'rco'::jsonb ->> 'recus')::int = 1 and (:'rco'::jsonb -> 'indicateurs' -> 'reussite_total' ->> 'taux')::numeric = 60.87
  and :'rco'::jsonb -> 'par_discipline' ? '3e — Histoire ER',
  'DDES : consolidation des évaluations régionales (taux pondéré, détail par niveau et matière)');
select public.inst_ia_creer_cle('Assistant ER') as rcle \gset
reset role; set role anon;
select public.api_institution(:'rcle', 'consolidation', '{"periode": "t1", "annee_scolaire": "2026-2027", "type": "regionale"}') as rmcp \gset
select public.api_institution(:'rcle', 'consolidation', '{"periode": "t1", "annee_scolaire": "2026-2027"}') as pmcp \gset
select pg_temp.verifier((:'rmcp'::jsonb ->> 'campagne_id') = :'rcamp' and (:'rmcp'::jsonb #>> '{donnees,indicateurs,reussite_total,taux}')::numeric = 60.87
  and (:'pmcp'::jsonb ->> 'campagne_id') = :'camp_t1'
  and exists (select 1 from jsonb_array_elements(public.api_institution(:'rcle', 'contexte', '{}') #> '{donnees,campagnes}') x where x ->> 'id' = :'rcamp' and x ->> 'type' = 'regionale'),
  'assistant IA de la DDES : type « regionale » → consolidation des évaluations régionales ; sans type → fiches pédagogiques');
reset role; set role authenticated;
select pg_temp.etre(:'D1N') \g /dev/null
select pg_temp.verifier(not exists (select 1 from jsonb_array_elements(public.inst_tableau_departement(:'camp_t1') -> 'etablissements') x where x ->> 'fiche_id' = :'rfiche'),
  'la fiche régionale n''apparaît pas dans le suivi de la campagne pédagogique');
select public.inst_synthese_preparer(:'rcamp_d') as rsyn \gset
select pg_temp.verifier(public.inst_fiche_lire(:'rsyn') -> 'brouillon' ->> 'type' = 'regionale', 'synthèse départementale des évaluations régionales préparée');
select pg_temp.verifier((public.inst_fiche_publier(:'rsyn', true) ->> 'version')::int = 1, 'synthèse départementale publiée vers la DRES');
select pg_temp.etre(:'R1') \g /dev/null
select public.inst_consolidation(:'rcamp_d') as rcr \gset
select pg_temp.verifier((:'rcr'::jsonb ->> 'recus')::int = 1 and (:'rcr'::jsonb -> 'indicateurs' -> 'reussite_total' ->> 'taux')::numeric = 60.87
  and ((:'rcr'::jsonb -> 'synthese' -> 'presents' ->> 'total')::int = 23),
  'DRES : consolidation régionale des évaluations régionales (taux et effectifs présents)');
reset role;
select pg_temp.permuter_saisie_regionale(false) \g /dev/null
