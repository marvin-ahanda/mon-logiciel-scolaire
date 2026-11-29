-- Console : registre de tous les comptes créés (0059) — établissements, enseignants SmartEval, délégations (gratuites), comptes inachevés
reset role;
insert into public.plateforme_admins (user_id) values ('11111111-1111-1111-1111-111111111111') on conflict do nothing;
update auth.users set raw_app_meta_data = '{"provider": "google", "providers": ["google"]}' where id = '11111111-1111-1111-1111-111111111111';
insert into auth.users (id, email, raw_app_meta_data, created_at) values
  ('c0c0c0c0-0000-4000-8000-000000000001', 'nouveau.compte@yahoo.fr', '{"provider": "email", "providers": ["email"]}', now()),
  ('c0c0c0c0-0000-4000-8000-000000000002', 'agent.technique@code.invalid', '{"provider": "email"}', now());
select count(*) as n_etab from public.etablissements \gset
select count(*) as n_ens from public.comptes_enseignants \gset
set role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', false) \g /dev/null
do $$ begin perform public.console_comptes(); raise exception 'ÉCHEC : registre ouvert à un non-propriétaire';
exception when insufficient_privilege then raise notice 'ok : registre des comptes réservé au propriétaire de la plateforme'; end $$;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false) \g /dev/null
create temporary table cc as select x as l from jsonb_array_elements(public.console_comptes()) x;
select pg_temp.verifier((select count(distinct l ->> 'type') from cc where l ->> 'type' in ('etablissement', 'enseignant', 'delegation', 'inacheve')) = 4,
  'registre : établissements, enseignants SmartEval, délégations et comptes inachevés réunis');
select pg_temp.verifier(exists (select 1 from cc where l ->> 'type' = 'etablissement' and l ->> 'nom' = 'Collège Saint-Joseph'
  and l ->> 'email' = 'fondateur.a@gmail.com' and l ->> 'connexion' = 'google' and l ->> 'forfait' in ('decouverte', 'premium', 'expiree')),
  'établissement : fondateur, adresse, connexion Google et forfait');
select pg_temp.verifier((select count(*) from cc where l ->> 'type' = 'etablissement') = :n_etab,
  'tous les établissements apparaissent');
select pg_temp.verifier(exists (select 1 from cc where l ->> 'type' = 'enseignant' and l ->> 'email' = 'awa.prof@gmail.com' and l ->> 'connexion' = 'email'
  and l ->> 'forfait' in ('decouverte', 'enseignant', 'aucune') and (l ->> 'credits_total') is not null),
  'enseignant SmartEval : adresse, connexion e-mail, forfait et crédits');
select pg_temp.verifier((select count(*) from cc where l ->> 'type' = 'enseignant') = :n_ens,
  'tous les comptes SmartEval apparaissent (y compris les membres de groupe)');
select pg_temp.verifier(exists (select 1 from cc where l ->> 'type' = 'delegation')
  and not exists (select 1 from cc where l ->> 'type' = 'delegation' and l ->> 'forfait' <> 'gratuit'),
  'délégations : toutes signalées gratuites, sans forfait');
select pg_temp.verifier(exists (select 1 from cc where l ->> 'type' = 'inacheve' and l ->> 'email' = 'nouveau.compte@yahoo.fr' and l ->> 'connexion' = 'email'),
  'compte créé sans espace finalisé : visible');
select pg_temp.verifier(not exists (select 1 from cc where l ->> 'email' like '%.invalid'), 'accès techniques du personnel (code) exclus');
select pg_temp.verifier((select bool_and((l ->> 'cree_le') is not null) from cc where l ->> 'type' <> 'inacheve'), 'date de création renseignée');
select pg_temp.verifier(exists (select 1 from json_array_elements(public.console_utilisateurs()) x where x ->> 'id' = '11111111-1111-1111-1111-111111111111' and x ->> 'connexion' = 'google')
  and not exists (select 1 from json_array_elements(public.console_utilisateurs()) x where (x ->> 'compte_google')::boolean is false and x ->> 'connexion' <> 'code'),
  'utilisateurs : mode de connexion réel (Google / e-mail / code personnel)');
drop table cc;
reset role;
delete from auth.users where id in ('c0c0c0c0-0000-4000-8000-000000000001', 'c0c0c0c0-0000-4000-8000-000000000002');
