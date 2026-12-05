-- 0068 : outil MCP « resultats_scolaires » des délégations (suite de scenario_resultats_acces.sql).
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
select public.inst_ia_creer_cle('Résultats') as cle_ddes \gset
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000002', false) \g /dev/null
select public.inst_ia_creer_cle('Résultats') as cle_dres \gset
reset role;
select set_config('app.cle_ddes', :'cle_ddes', false) \g /dev/null
set role anon;
select public.api_institution(:'cle_ddes', 'resultats_scolaires', '{"periode": "t1", "annee_scolaire": "2030-2031"}') as m1 \gset
select set_config('app.m1', :'m1', false) \g /dev/null
select pg_temp.verifier((select v ->> 'type' = 'trimestriel' and v ->> 'periode' = 'T1 2030-2031' and (v ->> 'nb_etablissements_comptes')::int = 1
     and (v #>> '{donnees,total,taux}')::numeric = 83.33 and (v ->> 'lecture_seule')::boolean
     and jsonb_array_length(v #> '{donnees,etablissements}') = 2 and not (v::text ~ '"id"|etablissement_id|departement_id|Élève|matricule')
   from (select current_setting('app.m1')::jsonb v) x),
  'MCP resultats_scolaires : mêmes chiffres que l''écran (83,33 %), périmètre et période cités, aucun identifiant interne ni donnée d''élève');
select pg_temp.verifier((public.api_institution(:'cle_ddes', 'resultats_scolaires', '{"periode": "t1", "inclure_provisoires": true}') #>> '{donnees,total,taux}')::numeric = 75,
  'MCP resultats_scolaires : provisoires inclus sur demande');
select pg_temp.verifier((public.api_institution(:'cle_ddes', 'resultats_scolaires', '{"periode": "t1", "etablissement": "lycee resultats deux", "inclure_provisoires": true}')
   #>> '{donnees,total,valides}')::int = 2, 'MCP resultats_scolaires : établissement désigné par son nom (accents et casse ignorés)');
select pg_temp.verifier((select not (v #> '{donnees,etablissements,0}' ? 'lignes') and jsonb_array_length(v #> '{donnees,etablissements}') = 1
   from (select public.api_institution(:'cle_ddes', 'resultats_scolaires', '{"periode": "t1", "etablissement": "Collège Résultats"}') v) x),
  'MCP resultats_scolaires : détail par classe retiré sans la catégorie « détail des lignes »');
do $$ begin perform public.api_institution(current_setting('app.cle_ddes'), 'resultats_scolaires', '{"etablissement": "Lycée Résultats Trois"}'); raise exception 'hors périmètre';
exception when sqlstate 'P0001' then raise notice 'ok : MCP resultats_scolaires : établissement hors périmètre introuvable'; end $$;
do $$ begin perform public.api_institution(current_setting('app.cle_ddes'), 'resultats_scolaires', '{"etablissement": "Collège Résultats Déclaré"}');
  raise exception 'non vérifié';
exception when sqlstate 'P0001' then raise notice 'ok : MCP resultats_scolaires : établissement au rattachement non vérifié introuvable'; end $$;
select pg_temp.verifier((select (v #>> '{donnees,total,pres}')::int = 5 and (v #>> '{donnees,total,taux}')::numeric = 60 and v ->> 'type' = 'regional'
     and jsonb_array_length(v #> '{donnees,departements}') = 2
   from (select public.api_institution(:'cle_dres', 'resultats_scolaires', '{"type": "regionale", "periode": "2"}') v) x),
  'MCP resultats_scolaires (DRES) : évaluation régionale séquence 2 de la région, par département');
select pg_temp.verifier((public.api_institution(:'cle_dres', 'resultats_scolaires', '{"periode": "t1", "departement": "résultats b"}') #>> '{donnees,total,valides}')::int = 1,
  'MCP resultats_scolaires (DRES) : département désigné par son nom');
select pg_temp.verifier((public.api_institution(:'cle_dres', 'contexte', '{}') ->> 'lecture_seule')::boolean, 'MCP : les autres outils fonctionnent comme avant');
reset role;
update public.inst_delegations set ia_categories = '{statuts}' where id = :'res_ddes';
select set_config('app.cle_ddes', :'cle_ddes', false) \g /dev/null
set role anon;
do $$ begin perform public.api_institution(current_setting('app.cle_ddes'), 'resultats_scolaires', '{}'); raise exception 'catégorie';
exception when insufficient_privilege then raise notice 'ok : MCP resultats_scolaires : catégorie « indicateurs » exigée'; end $$;
do $$ begin perform public._api_institution_fiches(current_setting('app.cle_ddes'), 'contexte', '{}'); raise exception 'interne';
exception when insufficient_privilege then raise notice 'ok : ancienne fonction MCP non appelable directement'; end $$;
reset role;
update public.inst_delegations set ia_categories = '{statuts,indicateurs}' where id = :'res_ddes';
