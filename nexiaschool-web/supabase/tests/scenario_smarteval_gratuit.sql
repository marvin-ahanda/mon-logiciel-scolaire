-- SmartEval gratuit (Découverte, 0061) : 3 évaluations publiées, 50 réponses par évaluation, connexion « IA et API » (MCP).
reset role;
select pg_temp.verifier((public.offres_publiques() #>> '{smarteval,decouverte,evaluations}')::int = 3
  and (public.offres_publiques() #>> '{smarteval,decouverte,soumissions}')::int = 50, 'offre gratuite affichée : 3 évaluations, 50 réponses par évaluation');
insert into auth.users (id, email, email_confirmed_at) values ('e1e1e1e1-0000-4000-8000-0000000000a1', 'gratuit.decouverte@gmail.com', now());
\set ensg e1e1e1e1-0000-4000-8000-0000000000a1
set role authenticated;
select set_config('request.jwt.claim.sub', :'ensg', false) \g /dev/null
select public.enseignant_inscription('Tchoumi', 'Aline') -> 'offre' as og \gset
select pg_temp.verifier(:'og'::jsonb ->> 'offre' = 'decouverte' and (:'og'::jsonb ->> 'credits_total')::int = 3 and (:'og'::jsonb ->> 'soumissions_max')::int = 50,
  'nouvel enseignant : Découverte, 3 crédits et 50 réponses par évaluation');

-- trois évaluations publiées, la quatrième refusée
create or replace function pg_temp.creer_eval(p_titre text) returns uuid language sql as $$
  select (public.se_enregistrer(jsonb_build_object('titre', p_titre, 'competence', 'Calculer', 'matiere', 'Mathématiques', 'classe', '6e', 'groupes', '["A"]'::jsonb,
    'questions', '[{"id":"q1","type":"choix","intitule":"2 + 2 = ?","options":["4","5"],"bonnes":[0],"points":1}]'::jsonb)) ->> 'id')::uuid $$;
select pg_temp.creer_eval('Évaluation 1') as g1 \gset
select pg_temp.creer_eval('Évaluation 2') as g2 \gset
select pg_temp.creer_eval('Évaluation 3') as g3 \gset
select pg_temp.creer_eval('Évaluation 4') as g4 \gset
select public.se_publier(:'g1', 2, 'jours', '{}') ->> 'jeton' as jg1 \gset
select public.se_publier(:'g2', 2, 'jours', '{}') \g /dev/null
select public.se_publier(:'g3', 2, 'jours', '{}') \g /dev/null
select pg_temp.verifier((public.enseignant_contexte() -> 'offre' ->> 'credits_restants')::int = 0, 'Découverte : trois évaluations publiées');
select set_config('app.g4', :'g4', false) \g /dev/null
do $$ begin perform public.se_publier(current_setting('app.g4')::uuid, 2, 'jours', '{}');
  raise exception 'ÉCHEC : quatrième publication en Découverte';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : Découverte : quatrième évaluation refusée — %', left(sqlerrm, 80); end $$;

-- cinquante réponses acceptées, la cinquante et unième refusée
reset role; set role anon; select set_config('request.jwt.claim.sub', '', false) \g /dev/null
select public.smarteval_soumettre(:'jg1', jsonb_build_object('nom', 'Élève' || i, 'prenom', 'Test', 'classe_id', '6e A', 'reponses', '{"q1":0}'::jsonb))
  from generate_series(1, 50) i \g /dev/null
select set_config('app.jg1', :'jg1', false) \g /dev/null
do $$ begin perform public.smarteval_soumettre(current_setting('app.jg1'), jsonb_build_object('nom', 'Élève51', 'prenom', 'Test', 'classe_id', '6e A', 'reponses', '{"q1":0}'::jsonb));
  raise exception 'ÉCHEC : 51e réponse acceptée en Découverte';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' or sqlerrm not like '%offre Découverte%' then raise; end if;
  raise notice 'ok : Découverte : 51e réponse refusée, message clair'; end $$;
reset role;
select pg_temp.verifier((select count(*) from public.se_soumissions where evaluation_id = :'g1') = 50
  and (select count(*) filter (where note20 = 20) from public.se_soumissions where evaluation_id = :'g1') = 50, 'Découverte : 50 réponses reçues et corrigées');

-- connexion « IA et API » ouverte à l'offre gratuite
set role authenticated;
select set_config('request.jwt.claim.sub', :'ensg', false) \g /dev/null
select public.enseignant_ia_creer_cle('Claude') ->> 'cle' as cle_g \gset
reset role; set role anon;
select pg_temp.verifier(jsonb_array_length(public.api_enseignant(:'cle_g', 'smarteval_lister', '{}')) = 4
  and jsonb_array_length(public.api_enseignant(:'cle_g', 'smarteval_resultats', jsonb_build_object('evaluation', :'g1')) -> 'soumissions') = 50,
  'Découverte : l''assistant IA (MCP) liste les évaluations et lit les 50 réponses');
reset role;
