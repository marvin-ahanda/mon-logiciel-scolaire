-- SmartEval indépendant : corrigé modifié après réception des copies, appréciation par l'enseignant, droits (0060).
reset role; set role authenticated;
select set_config('request.jwt.claim.sub', :'ens1', false) \g /dev/null
select public.se_detail(:'se1'::uuid) as dse \gset
select set_config('app.dse', :'dse', false) \g /dev/null
select pg_temp.verifier((select count(*) from jsonb_array_elements(current_setting('app.dse')::jsonb -> 'soumissions') s
                          where (s ->> 'note20')::numeric = 10 and (s ->> 'a_corriger')::int = 1) = 1,
  'indépendant : copie avec paragraphe à apprécier, note provisoire');
select s ->> 'id' as copie_se from jsonb_array_elements(:'dse'::jsonb -> 'soumissions') s where (s ->> 'a_corriger')::int = 1 \gset
select public.se_ajuster(:'copie_se'::uuid, 'q2', 2) as ajs \gset
select pg_temp.verifier((:'ajs'::jsonb ->> 'note20')::numeric = 20 and (:'ajs'::jsonb ->> 'a_corriger')::int = 0, 'indépendant : paragraphe apprécié, note définitive 20/20');
select (public.se_corrige_modifier(:'se1'::uuid, '[{"id":"q1","bonnes":[1]}]') ->> 'copies')::int as nbse \gset
select pg_temp.verifier(:'nbse' = '2' and (select (s ->> 'note20')::numeric from jsonb_array_elements(public.se_detail(:'se1'::uuid) -> 'soumissions') s where s ->> 'id' = :'copie_se') = 10,
  'indépendant : corrigé modifié après réception, copies recorrigées (appréciation conservée)');
select public.se_corrige_modifier(:'se1'::uuid, '[{"id":"q1","bonnes":[0]}]') \g /dev/null
select set_config('app.copie_se', :'copie_se', false) \g /dev/null
select set_config('request.jwt.claim.sub', :'ens2', false) \g /dev/null
do $$ begin perform public.se_ajuster(current_setting('app.copie_se')::uuid, 'q2', 0);
  raise exception 'ÉCHEC : un autre enseignant note la copie';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : indépendant : un autre enseignant ne note pas les copies'; end $$;
do $$ begin perform public.se_corrige_modifier(current_setting('app.se1')::uuid, '[{"id":"q1","bonnes":[1]}]');
  raise exception 'ÉCHEC : un autre enseignant modifie le corrigé';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : indépendant : un autre enseignant ne modifie pas le corrigé'; end $$;
reset role;
