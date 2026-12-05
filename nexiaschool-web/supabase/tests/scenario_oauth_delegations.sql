-- 0070 : connexion OAuth des délégations (suite de scenario_resultats_mcp.sql : DDES 66666666-…-0001, délégation :'res_ddes').
reset role; set role anon;
select public.oauth_enregistrer_client('Claude', array['https://claude.ai/api/mcp/auth_callback']) ->> 'client_id' as client_del \gset
reset role; set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
select public.oauth_autoriser_delegation(:'client_del', 'https://claude.ai/api/mcp/auth_callback', 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM', 'S256', true) ->> 'code' as dcode1 \gset
reset role; set role anon;
select pg_temp.verifier((public.oauth_echanger_code(:'dcode1', 'mauvais-verificateur', :'client_del', 'https://claude.ai/api/mcp/auth_callback') ->> 'error') = 'invalid_grant',
  'OAuth délégation : mauvais vérificateur PKCE refusé');
reset role; set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
select public.oauth_autoriser_delegation(:'client_del', 'https://claude.ai/api/mcp/auth_callback', 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM', 'S256', true) ->> 'code' as dcode2 \gset
do $$ begin perform public.oauth_autoriser_delegation(current_setting('app.x', true), 'https://evil.example/cb', 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM', 'S256', false);
  raise exception 'client inconnu accepté';
exception when sqlstate 'P0001' then raise notice 'ok : OAuth délégation : application inconnue refusée'; end $$;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-0000000000ff', false) \g /dev/null
select set_config('app.client_del', :'client_del', false) \g /dev/null
do $$ begin perform public.oauth_autoriser_delegation(current_setting('app.client_del'), 'https://claude.ai/api/mcp/auth_callback', 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM', 'S256', false);
  raise exception 'non membre accepté';
exception when insufficient_privilege then raise notice 'ok : OAuth délégation : réservé aux membres de délégation'; end $$;
reset role; set role anon;
do $$ begin perform public.oauth_autoriser_delegation(current_setting('app.client_del'), 'https://claude.ai/api/mcp/auth_callback', 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM', 'S256', false);
  raise exception 'anonyme accepté';
exception when insufficient_privilege then raise notice 'ok : OAuth délégation : autorisation impossible sans connexion'; end $$;
do $$ begin perform public._oauth_emettre_delegation(gen_random_uuid(), current_setting('app.client_del'), true); raise exception 'interne';
exception when insufficient_privilege then raise notice 'ok : émission de jetons non appelable directement'; end $$;

select public.oauth_echanger_code(:'dcode2', 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk', :'client_del', 'https://claude.ai/api/mcp/auth_callback') as djetons \gset
select pg_temp.verifier((:'djetons'::json ->> 'access_token') ~ '^nxd_[0-9a-f]{48}$' and (:'djetons'::json ->> 'refresh_token') like 'nxk_%'
    and (:'djetons'::json ->> 'expires_in')::int = 3600 and :'djetons'::json ->> 'scope' = 'delegation actions',
  'OAuth délégation : code échangé contre un jeton « nxd_ » d''une heure et un jeton de rafraîchissement');
select pg_temp.verifier((public.oauth_echanger_code(:'dcode2', 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk', :'client_del', 'https://claude.ai/api/mcp/auth_callback') ->> 'error') = 'invalid_grant',
  'OAuth délégation : code à usage unique');
select pg_temp.verifier((public.api_institution(:'djetons'::json ->> 'access_token', 'contexte', '{}') #>> '{donnees,delegation}') is not null,
  'OAuth délégation : le jeton ouvre les outils MCP de la délégation');
select pg_temp.verifier((public.api_institution(:'djetons'::json ->> 'access_token', 'resultats_scolaires', '{"periode": "t1", "inclure_provisoires": true}') #>> '{donnees,total,taux}')::numeric = 75,
  'OAuth délégation : mêmes résultats qu''avec une clé');

select public.oauth_rafraichir(:'djetons'::json ->> 'refresh_token', :'client_del') as djetons2 \gset
select pg_temp.verifier((:'djetons2'::json ->> 'access_token') like 'nxd_%' and (:'djetons2'::json ->> 'scope') = 'delegation actions',
  'OAuth délégation : rafraîchissement (choix « actions » conservé)');
select set_config('app.dacces1', :'djetons'::json ->> 'access_token', false) \g /dev/null
do $$ begin perform public.api_institution(current_setting('app.dacces1'), 'contexte', '{}'); raise exception 'ancien jeton accepté';
exception when insufficient_privilege then raise notice 'ok : OAuth délégation : l''ancien jeton d''accès ne sert plus après rafraîchissement'; end $$;
select pg_temp.verifier((public.api_institution(:'djetons2'::json ->> 'access_token', 'contexte', '{}') #>> '{donnees,delegation}') is not null, 'OAuth délégation : nouveau jeton valide');

reset role; set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
select public.inst_ia_cles() as dcles \gset
select pg_temp.verifier((select jsonb_array_length(v -> 'applications') = 1 and v #>> '{applications,0,libelle}' = 'Claude' and (v #>> '{applications,0,actions}')::boolean
     and not exists (select 1 from jsonb_array_elements(v -> 'cles') c where c ->> 'type' <> 'cle')
   from (select :'dcles'::jsonb v) x),
  'IA & API : une seule ligne par application connectée (pas une par renouvellement), séparée des clés');
select public.inst_ia_creer_cle('Grok', true) as cle_grok \gset
select public.inst_ia_creer_cle('Lecture') as cle_lecture \gset
select pg_temp.verifier((select bool_and(case c ->> 'libelle' when 'Grok' then (c ->> 'actions')::boolean when 'Lecture' then not (c ->> 'actions')::boolean else true end)
   from jsonb_array_elements(public.inst_ia_cles() -> 'cles') c), 'Clés : choix « actions » enregistré (par défaut : lecture seule)');

-- Réutiliser un jeton de rafraîchissement déjà consommé révoque toute la lignée de l'application
reset role; set role anon;
select pg_temp.verifier((public.oauth_rafraichir(:'djetons'::json ->> 'refresh_token', :'client_del') ->> 'error') = 'invalid_grant',
  'OAuth délégation : jeton de rafraîchissement à usage unique');
select set_config('app.dacces2', :'djetons2'::json ->> 'access_token', false) \g /dev/null
do $$ begin perform public.api_institution(current_setting('app.dacces2'), 'contexte', '{}'); raise exception 'lignée non révoquée';
exception when insufficient_privilege then raise notice 'ok : OAuth délégation : réutilisation détectée, accès de l''application révoqué'; end $$;

-- Déconnexion depuis « IA & API » et membre désactivé
reset role; set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
select public.oauth_autoriser_delegation(:'client_del', 'https://claude.ai/api/mcp/auth_callback', 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM', 'S256', false) ->> 'code' as dcode3 \gset
reset role; set role anon;
select public.oauth_echanger_code(:'dcode3', 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk', :'client_del', 'https://claude.ai/api/mcp/auth_callback') as djetons3 \gset
select pg_temp.verifier(:'djetons3'::json ->> 'scope' = 'delegation', 'OAuth délégation : sans case cochée, accès en lecture seule');
reset role; set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
select public.inst_ia_revoquer((public.inst_ia_cles() #>> '{applications,0,id}')::uuid) \g /dev/null
select pg_temp.verifier(jsonb_array_length(public.inst_ia_cles() -> 'applications') = 0, 'IA & API : application déconnectée');
reset role; set role anon;
select set_config('app.dacces3', :'djetons3'::json ->> 'access_token', false) \g /dev/null
do $$ begin perform public.api_institution(current_setting('app.dacces3'), 'contexte', '{}'); raise exception 'déconnexion inopérante';
exception when insufficient_privilege then raise notice 'ok : OAuth délégation : jeton refusé après déconnexion'; end $$;
select pg_temp.verifier((public.oauth_rafraichir(:'djetons3'::json ->> 'refresh_token', :'client_del') ->> 'error') = 'invalid_grant',
  'OAuth délégation : rafraîchissement refusé après déconnexion');

reset role; set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
select public.oauth_autoriser_delegation(:'client_del', 'https://claude.ai/api/mcp/auth_callback', 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM', 'S256', false) ->> 'code' as dcode4 \gset
reset role; set role anon;
select public.oauth_echanger_code(:'dcode4', 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk', :'client_del', 'https://claude.ai/api/mcp/auth_callback') as djetons4 \gset
reset role;
update public.inst_membres set actif = false where user_id = '66666666-0000-0000-0000-000000000001';
set role anon;
select pg_temp.verifier((public.oauth_rafraichir(:'djetons4'::json ->> 'refresh_token', :'client_del') ->> 'error') = 'invalid_grant',
  'OAuth délégation : rafraîchissement refusé pour un membre désactivé');
reset role;
update public.inst_membres set actif = true where user_id = '66666666-0000-0000-0000-000000000001';
