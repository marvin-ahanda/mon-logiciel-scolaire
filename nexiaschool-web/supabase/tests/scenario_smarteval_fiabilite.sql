-- SmartEval : fiabilité de la réception des copies (0063). Aucune copie d'élève ne doit se perdre.
reset role; set role authenticated;
select set_config('request.jwt.claim.sub', :'prof_a', false) \g /dev/null

-- 1. Composition chronométrée : question obligatoire laissée vide, temps écoulé → la copie est quand même créée
select public.smarteval_enregistrer(jsonb_build_object('titre', 'Chrono fiabilité', 'competence', 'C', 'matiere_id', :'math_a', 'classes', jsonb_build_array(:'classe_a'),
  'questions', '[{"id":"q1","type":"choix","intitule":"2+2 ?","options":["4","5"],"bonnes":[0],"points":1,"obligatoire":true},
                 {"id":"q2","type":"courte","intitule":"Capitale ?","acceptees":["Yaoundé"],"points":1,"obligatoire":true}]'::jsonb)) ->> 'id' as evf \gset
select public.smarteval_chrono_definir(:'evf'::uuid, 600, true) \g /dev/null
select public.smarteval_publier(:'evf'::uuid, 1, 'heures', '{}'::jsonb) ->> 'jeton' as jf \gset
reset role; set role anon; select set_config('request.jwt.claim.sub', '', false) \g /dev/null
select public.smarteval_demarrer(:'jf', jsonb_build_object('nom', 'Mballa', 'prenom', 'Ruth', 'classe_id', :'classe_a')) ->> 'tentative' as tf1 \gset
select public.smarteval_sauver(:'jf', :'tf1', '{"q1": 0}'::jsonb) \g /dev/null
select public.smarteval_demarrer(:'jf', jsonb_build_object('nom', 'Ngono', 'prenom', 'Lise', 'classe_id', :'classe_a')) ->> 'tentative' as tf2 \gset
reset role;
update public.smarteval_tentatives set debut = now() - interval '20 minutes', expire_le = now() - interval '1 minute' where evaluation_id = :'evf';
-- le travailleur horaire clôture toutes les tentatives, même si l'une d'elles posait problème
select set_config('request.headers', '{"x-nexia-tache": "cle-de-test-du-worker-0123456789abcdef"}', false) \g /dev/null
select pg_temp.verifier(public.smarteval_expirer() >= 2, 'travailleur horaire : les deux compositions expirées sont clôturées (aucune erreur bloquante)');
select pg_temp.verifier((select count(*) from public.soumissions where evaluation_id = :'evf') = 2
  and (select note20 from public.soumissions where evaluation_id = :'evf' and nom = 'MBALLA') = 10,
  'temps écoulé avec une question obligatoire vide : copie créée quand même (réponse vide = 0), 10/20');
-- envoi par l'élève avec une question obligatoire vide : accepté en mode chronométré
set role authenticated; select set_config('request.jwt.claim.sub', :'prof_a', false) \g /dev/null
select public.smarteval_enregistrer(jsonb_build_object('titre', 'Chrono fiabilité 2', 'competence', 'C', 'matiere_id', :'math_a', 'classes', jsonb_build_array(:'classe_a'),
  'questions', '[{"id":"q1","type":"choix","intitule":"2+2 ?","options":["4","5"],"bonnes":[0],"points":1,"obligatoire":true}]'::jsonb)) ->> 'id' as evf2 \gset
select public.smarteval_chrono_definir(:'evf2'::uuid, 600, true) \g /dev/null
select public.smarteval_publier(:'evf2'::uuid, 1, 'heures', '{}'::jsonb) ->> 'jeton' as jf2 \gset
reset role; set role anon;
select public.smarteval_demarrer(:'jf2', jsonb_build_object('nom', 'Owona', 'prenom', 'Lea', 'classe_id', :'classe_a')) ->> 'tentative' as tf3 \gset
select pg_temp.verifier(public.smarteval_soumettre(:'jf2', jsonb_build_object('tentative', :'tf3', 'reponses', '{}'::jsonb)) ->> 'statut' = 'soumise',
  'chronométré : envoi avec une question obligatoire vide accepté (la copie n''est jamais perdue)');

-- 2. Page des résultats : les compositions terminées sont clôturées avant l'affichage
reset role; set role authenticated; select set_config('request.jwt.claim.sub', :'prof_a', false) \g /dev/null
select public.smarteval_enregistrer(jsonb_build_object('titre', 'Chrono fiabilité 3', 'competence', 'C', 'matiere_id', :'math_a', 'classes', jsonb_build_array(:'classe_a'),
  'questions', '[{"id":"q1","type":"choix","intitule":"2+2 ?","options":["4","5"],"bonnes":[0],"points":1}]'::jsonb)) ->> 'id' as evf3 \gset
select public.smarteval_chrono_definir(:'evf3'::uuid, 600, true) \g /dev/null
select public.smarteval_publier(:'evf3'::uuid, 1, 'heures', '{}'::jsonb) ->> 'jeton' as jf3 \gset
reset role; set role anon;
select public.smarteval_demarrer(:'jf3', jsonb_build_object('nom', 'Atangana', 'prenom', 'Eve', 'classe_id', :'classe_a')) ->> 'tentative' as tf4 \gset
select public.smarteval_sauver(:'jf3', :'tf4', '{"q1": 0}'::jsonb) \g /dev/null
reset role; update public.smarteval_tentatives set debut = now() - interval '20 minutes', expire_le = now() - interval '1 minute' where evaluation_id = :'evf3';
set role authenticated; select set_config('request.jwt.claim.sub', :'prof_a', false) \g /dev/null
select pg_temp.verifier(jsonb_array_length(public.smarteval_detail(:'evf3'::uuid) -> 'soumissions') = 1,
  'résultats : la copie d''une composition terminée apparaît dès l''ouverture de la page (sans attendre le travailleur horaire)');

-- 3. Envoi répété après une coupure réseau : même accusé de réception, aucune erreur
select public.smarteval_enregistrer(jsonb_build_object('titre', 'Fiabilité envoi', 'competence', 'C', 'matiere_id', :'math_a', 'classes', jsonb_build_array(:'classe_a'),
  'questions', '[{"id":"q1","type":"courte","intitule":"Capitale ?","acceptees":["Yaoundé"],"points":1}]'::jsonb)) ->> 'id' as evr \gset
select public.smarteval_publier(:'evr'::uuid, 1, 'heures', '{}'::jsonb) ->> 'jeton' as jr \gset
reset role; set role anon;
select public.smarteval_soumettre(:'jr', jsonb_build_object('nom', 'Bella', 'prenom', 'Anne', 'classe_id', :'classe_a', 'reponses', '{"q1":"Yaoundé"}'::jsonb)) ->> 'recu' as recu1 \gset
select pg_temp.verifier(public.smarteval_soumettre(:'jr', jsonb_build_object('nom', 'BELLA', 'prenom', 'anne', 'classe_id', :'classe_a', 'reponses', '{"q1":"Yaoundé"}'::jsonb)) ->> 'recu' = :'recu1',
  'même envoi répété (réseau coupé avant l''accusé) : l''accusé d''origine est renvoyé, sans doublon');
select set_config('app.jr', :'jr', false), set_config('app.classe_a', :'classe_a', false) \g /dev/null
do $$ begin perform public.smarteval_soumettre(current_setting('app.jr'), jsonb_build_object('nom', 'Bella', 'prenom', 'Anne', 'classe_id', current_setting('app.classe_a'), 'reponses', '{"q1":"Douala"}'::jsonb));
  raise exception 'ÉCHEC : second envoi différent accepté';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' or sqlerrm not like '%accusé n°%' then raise; end if;
  raise notice 'ok : second envoi différent refusé, avec la date et le numéro d''accusé du premier — %', left(sqlerrm, 110); end $$;
-- 4. Homonymes dans la même classe : distingués par leur matricule
select public.smarteval_soumettre(:'jr', jsonb_build_object('nom', 'Ngo', 'prenom', 'Marie', 'classe_id', :'classe_a', 'matricule', 'A101', 'reponses', '{"q1":"Yaoundé"}'::jsonb)) \g /dev/null
select pg_temp.verifier((public.smarteval_soumettre(:'jr', jsonb_build_object('nom', 'Ngo', 'prenom', 'Marie', 'classe_id', :'classe_a', 'matricule', 'A202', 'reponses', '{"q1":"Douala"}'::jsonb)) ->> 'numero')::int = 3,
  'deux élèves homonymes de la même classe : le second est accepté grâce à son matricule');
reset role;
select pg_temp.verifier((select count(*) from public.soumissions where evaluation_id = :'evr') = 3, 'trois copies reçues, aucune perdue, aucun doublon');
