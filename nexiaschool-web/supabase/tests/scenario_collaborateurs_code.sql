-- 0073 : collaborateurs créés par le titulaire (nom, prénom, droits) et connexion avec un code personnel.
-- Suite de scenario_ia_delegations_fiches.sql : DDES titulaire 66666666-…-0001 de la délégation :'res_ddes'.
reset role;
update public.inst_delegations set collaborateurs_autorises = false where id = :'res_ddes';
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
do $$ begin perform public.inst_collaborateur_creer('Ngono', 'Paul', '{examen}');
  raise exception 'collaborateurs non activés acceptés';
exception when sqlstate 'P0001' then raise notice 'ok : Collaborateurs : création refusée si l''administrateur ne les a pas activés'; end $$;
reset role;
update public.inst_delegations set collaborateurs_autorises = true where id = :'res_ddes';
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
select x ->> 'id' as collab_id, x ->> 'code' as collab_code from (select public.inst_collaborateur_creer('  Ngono ', 'Paul', '{examen,courriers}', 'Inspecteur pédagogique') x) s \gset
select pg_temp.verifier(:'collab_code' ~ '^[A-Z0-9]{6}-[A-Z0-9]{8}$', 'Collaborateurs : code affiché au format XXXXXX-XXXXXXXX');
select pg_temp.verifier((select c ->> 'nom' = 'NGONO' and c ->> 'prenom' = 'Paul' and c ->> 'mode' = 'code' and c -> 'permissions' = '["examen", "courriers"]'::jsonb
    from jsonb_array_elements(public.inst_mon_espace() -> 'collaborateurs') c where c ->> 'id' = :'collab_id'),
  'Collaborateurs : le titulaire voit le collaborateur créé (nom, droits, connexion par code)');
do $$ begin perform public.inst_collaborateur_creer('X', '', '{admin}');
  raise exception 'permission inconnue acceptée';
exception when sqlstate 'P0001' then raise notice 'ok : Collaborateurs : permission inconnue refusée'; end $$;
do $$ begin perform public.inst_collaborateur_creer('  ', 'Y', '{}');
  raise exception 'nom vide accepté';
exception when sqlstate 'P0001' then raise notice 'ok : Collaborateurs : nom obligatoire'; end $$;
reset role;
select pg_temp.verifier((select m.code_hash is not null and m.code_hash not like '%' || lower(right(:'collab_code', 8)) || '%' and u.email like 'c-%@delegation.nexiaschool.invalid'
    from public.inst_membres m join auth.users u on u.id = m.user_id where m.id = :'collab_id'),
  'Collaborateurs : compte technique créé, code enregistré chiffré');
select pg_temp.verifier((select count(*) from public.inst_journal where action = 'ajout de collaborateur' and details ->> 'mode' = 'code') = 1,
  'Collaborateurs : création inscrite au journal');

-- Connexion avec le code (visiteur)
set role anon;
select pg_temp.verifier(public.connexion_collaborateur('ZZZZZZ-ZZZZZZZZ') ->> 'erreur' = 'Code incorrect.', 'Collaborateurs : code inconnu refusé');
select pg_temp.verifier(public.connexion_collaborateur(left(:'collab_code', 7) || 'abcdefgh') ->> 'erreur' like 'Code incorrect%', 'Collaborateurs : partie secrète erronée refusée');
select x ->> 'email' as collab_email, x ->> 'secret' as collab_secret from (select public.connexion_collaborateur(' ' || lower(replace(:'collab_code', '-', ' ')) || ' ') x) s \gset
reset role;
select pg_temp.verifier((select extensions.crypt(:'collab_secret', encrypted_password) = encrypted_password from auth.users where email = :'collab_email')
    and (select echecs = 0 and derniere_connexion is not null from public.inst_membres where id = :'collab_id'),
  'Collaborateurs : connexion avec le code (minuscules, espaces tolérés), mot de passe de session remis');

-- Espace du collaborateur : son rôle, ses droits, son propre accès IA
select user_id as collab_user from public.inst_membres where id = :'collab_id' \gset
set role authenticated;
select set_config('request.jwt.claim.sub', :'collab_user', false) \g /dev/null
select pg_temp.verifier((select e #>> '{membre,role}' = 'collaborateur' and e #> '{membre,permissions}' = '["examen", "courriers"]'::jsonb and e -> 'collaborateurs' = 'null'::jsonb
    and e #>> '{delegation,id}' = :'res_ddes' from (select public.inst_mon_espace() e) s),
  'Collaborateurs : le collaborateur entre dans l''espace de sa délégation avec ses droits');
select public.inst_ia_creer_cle('Claude de Paul', true) as cle_collab_code \gset
select pg_temp.verifier(:'cle_collab_code' like 'nxd_%', 'Collaborateurs : chaque collaborateur crée son propre accès IA');
do $$ begin perform public.inst_collaborateur_creer('A', 'B', '{}');
  raise exception 'collaborateur qui crée un collaborateur';
exception when insufficient_privilege then raise notice 'ok : Collaborateurs : seul le titulaire crée des comptes'; end $$;
reset role;
select pg_temp.verifier((public.api_institution_actions(:'cle_collab_code', 'droits', '{}') #>> '{donnees,actions_autorisees}')::boolean,
  'Collaborateurs : l''assistant d''IA du collaborateur fonctionne avec sa clé');

-- Droits, nouveau code, blocage, retrait
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
select public.inst_collaborateur_droits(:'collab_id', '{synthese}') \g /dev/null
select public.inst_collaborateur_nouveau_code(:'collab_id') ->> 'code' as collab_code2 \gset
set role anon;
select pg_temp.verifier(public.connexion_collaborateur(:'collab_code') ->> 'erreur' is not null and public.connexion_collaborateur(:'collab_code2') ->> 'secret' is not null,
  'Collaborateurs : nouveau code, l''ancien ne fonctionne plus');
reset role;
select pg_temp.verifier((select permissions = '{synthese}' from public.inst_membres where id = :'collab_id'), 'Collaborateurs : droits modifiés par le titulaire');
delete from public.tentatives where cle like 'collaborateur:%';
set role anon;
select public.connexion_collaborateur(left(:'collab_code2', 7) || 'aaaaaaaa') from generate_series(1, 5) \g /dev/null
select pg_temp.verifier(public.connexion_collaborateur(:'collab_code2') ->> 'erreur' like 'Trop de codes erronés%', 'Collaborateurs : 5 codes erronés bloquent l''accès 15 min');
reset role;
update public.inst_membres set bloque_jusqu_a = null where id = :'collab_id';
delete from public.tentatives where cle like 'collaborateur:%';
set role authenticated;
select set_config('request.jwt.claim.sub', '66666666-0000-0000-0000-000000000001', false) \g /dev/null
select public.inst_collaborateur_retirer(:'collab_id') \g /dev/null
set role anon;
select pg_temp.verifier(public.connexion_collaborateur(:'collab_code2') ->> 'erreur' = 'Code incorrect.', 'Collaborateurs : collaborateur retiré, son code ne fonctionne plus');
reset role;
select pg_temp.verifier(not has_function_privilege('authenticated', 'public._inst_nouveau_code(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.inst_collaborateur_creer(text, text, text[], text)', 'execute'),
  'Collaborateurs : fonctions internes non exposées');
delete from public.tentatives where cle like 'collaborateur:%';
