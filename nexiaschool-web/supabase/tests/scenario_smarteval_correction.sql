-- SmartEval : correction renforcée (0060). Cas réels relevés sur des copies d'élèves, pièges à ne jamais accepter,
-- corrigé obligatoire, corrigé modifié après réception des copies (recorrection), appréciation par l'enseignant, droits.
reset role;

-- 1. Moteur : la bonne réponse obtient toujours son point ; les pièges ne passent jamais en silence
create or replace function pg_temp.etat(p_attendu text, p_reponse text, p_mode text default 'souple', p_min int default null, p_tol boolean default false) returns text
language sql as $$ select public._smarteval_courte(jsonb_build_object('mode', p_mode, 'minimum', p_min, 'tolerance', p_tol,
  'acceptees', to_jsonb(string_to_array(p_attendu, ' ; '))), p_reponse) ->> 'etat' $$;

select pg_temp.verifier(pg_temp.etat('une IA multimodale', 'Une IA MULTIMODAL') = 'juste'
  and pg_temp.etat('une IA multimodale', 'IA Multimodales') = 'juste'
  and pg_temp.etat('une IA multimodale', 'une I.A multimodale.') = 'juste', 'copies réelles : « IA MULTIMODAL », « IA Multimodales » justes (casse, article, pluriel, féminin)');
select pg_temp.verifier(pg_temp.etat('rédige, corrige', 'Rédiger, corriger') = 'juste' and pg_temp.etat('rédige, corrige', 'rédigé et corrigé') = 'juste'
  and pg_temp.etat('rédige / corrige', 'corriger, rédiger') = 'juste', 'copies réelles : « Rédiger, corriger » juste (terminaisons des verbes)');
select pg_temp.verifier(pg_temp.etat('Gamma : présentations.', 'Gamma présentation PowerPoint') = 'juste'
  and pg_temp.etat('Yaoundé', 'La capitale du Cameroun est Yaoundé.') = 'juste', 'réponse attendue contenue dans la réponse de l''élève : juste');
select pg_temp.verifier(pg_temp.etat('une IA multimodale', 'Une IA générative') = 'faux' and pg_temp.etat('Gamma : présentations', 'ChatGPT, Canva') = 'faux'
  and pg_temp.etat('Yaoundé', 'Douala') = 'faux', 'mauvaise réponse : faux');
select pg_temp.verifier(pg_temp.etat('une IA multimodale', 'L'' IA multi-motal') = 'a_verifier'
  and (public._smarteval_courte('{"acceptees":["une IA multimodale"]}', 'L'' IA multi-motal') ->> 'suggestion') = 'une IA multimodale',
  'faute d''orthographe probable (« multi-motal ») : à vérifier, avec la réponse attendue proche');
select pg_temp.verifier(pg_temp.etat('une IA multimodale', 'L'' IA multi-motal', 'souple', null, true) = 'juste',
  'orthographe tolérée sur la question : point accordé');
select pg_temp.verifier(pg_temp.etat('absorption', 'adsorption') = 'a_verifier' and pg_temp.etat('hypertonique', 'hypotonique') = 'a_verifier'
  and pg_temp.etat('réversible', 'irréversible') = 'faux', 'mots voisins de sens différent : jamais acceptés automatiquement');
select pg_temp.verifier(pg_temp.etat('renouvelable', 'non renouvelable') = 'a_verifier' and pg_temp.etat('renouvelable', 'pas renouvelable') = 'a_verifier'
  and pg_temp.etat('non renouvelable', 'renouvelable') = 'faux', 'négation : « non renouvelable » n''est pas « renouvelable »');
select pg_temp.verifier(pg_temp.etat('Yaoundé', 'Douala ou Yaoundé') = 'a_verifier' and pg_temp.etat('Yaoundé', 'Douala, Yaoundé, Garoua') = 'a_verifier',
  'plusieurs réponses proposées : à vérifier, jamais accordé d''office');
select pg_temp.verifier(pg_temp.etat('1/2', '2/1') = 'faux' and pg_temp.etat('1/2', '1 / 2') = 'juste' and pg_temp.etat('-3', '3') = 'faux'
  and pg_temp.etat('x > 2', 'x < 2') = 'faux' and pg_temp.etat('x - 3', 'x + 3') = 'faux' and pg_temp.etat('3,5', '3.50') = 'juste'
  and pg_temp.etat('12', '2') = 'faux' and pg_temp.etat('2', 'x = 2') = 'juste' and pg_temp.etat('COVID-19', 'covid 19') = 'juste',
  'nombres et formules : exacts et dans l''ordre (1/2 ≠ 2/1, -3 ≠ 3, x > 2 ≠ x < 2 ; 3,5 = 3.50)');
select pg_temp.verifier(pg_temp.etat('Paul Biya', 'Biya Paul') = 'juste' and pg_temp.etat('le chat mange la souris', 'la souris mange le chat') = 'a_verifier',
  'ordre des mots : inversion de deux mots acceptée, phrase inversée à vérifier');
select pg_temp.verifier(pg_temp.etat('Yaoundé', 'yaounde', 'stricte') = 'juste' and pg_temp.etat('Yaoundé', 'Yaoundee', 'stricte') = 'faux'
  and pg_temp.etat('rédige', 'rédiger', 'stricte') = 'faux', 'mode strict : orthographe exigée (casse et accents ignorés)');
select pg_temp.verifier(pg_temp.etat('rédiger ; corriger ; résumer ; traduire', 'Rédiger, corriger', 'mots', 2) = 'juste'
  and pg_temp.etat('rédiger ; corriger ; résumer ; traduire', 'résumé', 'mots', 2) = 'partiel'
  and pg_temp.etat('rédiger ; corriger ; résumer ; traduire', 'chanter', 'mots', 2) = 'faux'
  and (public._smarteval_courte('{"mode":"mots","minimum":2,"acceptees":["rédiger","corriger","résumer"]}', 'résumer') ->> 'part')::numeric = 0.5,
  'mode mots-clés (« Citez deux verbes d''action ») : 2 trouvés = juste, 1 = moitié des points, 0 = faux');

-- 2. Note honnête : toutes les questions notées comptent ; provisoire tant qu'une réponse attend l'enseignant
select public._smarteval_noter('[{"id":"a","type":"choix","options":["x","y"],"bonnes":[],"points":2},
  {"id":"b","type":"courte","acceptees":["Yaoundé"],"points":1},{"id":"c","type":"paragraphe","points":2},{"id":"d","type":"echelle","points":0}]',
  '{"a":0,"b":"yaounde","c":"Texte","d":3}', '{}') as n \gset
select pg_temp.verifier((:'n'::jsonb ->> 'total')::numeric = 5 and (:'n'::jsonb ->> 'points')::numeric = 1 and (:'n'::jsonb ->> 'note20')::numeric = 4
  and (:'n'::jsonb ->> 'a_corriger')::int = 2 and :'n'::jsonb #>> '{details,0,etat}' = 'sans_corrige' and :'n'::jsonb #>> '{details,2,etat}' = 'a_apprecier'
  and :'n'::jsonb #>> '{details,3,etat}' = 'non_note',
  'note calculée sur 5 points (et non sur 1) : 4/20 provisoire, 2 réponses en attente (question sans corrigé, paragraphe)');
select (public._smarteval_noter('[{"id":"a","type":"choix","options":["x","y"],"bonnes":[],"points":2},{"id":"c","type":"paragraphe","points":2}]',
  '{"a":0,"c":"Texte"}', '{}') ->> 'note20') is null as n0 \gset
select pg_temp.verifier(:'n0', 'aucune réponse encore évaluée : pas de note (et non 0/20)');

-- 3. Établissement : corrigé obligatoire, recorrection, appréciation, essai, droits
set role authenticated;
select set_config('request.jwt.claim.sub', :'prof_a', false) \g /dev/null
do $$ begin perform public.smarteval_enregistrer(jsonb_build_object('titre', 'Sans corrigé', 'competence', 'C', 'matiere_id', current_setting('app.math_a'),
    'classes', jsonb_build_array(current_setting('app.classe_a')),
    'questions', '[{"id":"q1","type":"choix","intitule":"Quel outil ?","options":["Gamma","Excel"],"points":1}]'::jsonb));
  raise exception 'ÉCHEC : question notée sans bonne réponse acceptée';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' or sqlerrm not like '%indiquez la bonne réponse%' then raise; end if;
  raise notice 'ok : question à choix notée sans bonne réponse cochée : enregistrement refusé — %', left(sqlerrm, 70); end $$;
select public.smarteval_enregistrer(jsonb_build_object('titre', 'Initiation à l''intelligence artificielle', 'competence', 'Utiliser l''IA', 'matiere_id', :'math_a',
  'classes', jsonb_build_array(:'classe_a'), 'questions', '[
    {"id":"q1","type":"choix","intitule":"Outil de présentations ?","options":["Gamma","Excel"],"bonnes":[0],"points":1},
    {"id":"q2","type":"courte","intitule":"IA qui traite texte, image et son ?","acceptees":["une IA multimodale"],"points":1},
    {"id":"q3","type":"courte","intitule":"Citez deux verbes d''action","acceptees":["rédiger","corriger","résumer"],"mode":"mots","minimum":2,"points":2},
    {"id":"q4","type":"paragraphe","intitule":"Expliquez le rôle du prompt","points":2},
    {"id":"q5","type":"courte","intitule":"Énergie solaire","acceptees":["renouvelable"],"points":1}]'::jsonb)) ->> 'id' as ev_ia \gset
select set_config('app.ev_ia', :'ev_ia', false) \g /dev/null
select pg_temp.verifier((select q ->> 'mode' || '/' || (q ->> 'minimum') from jsonb_array_elements(public.smarteval_detail(:'ev_ia'::uuid) -> 'questions') q where q ->> 'id' = 'q3') = 'mots/2',
  'mode de correction et nombre d''éléments exigés enregistrés');
do $$ begin perform public.smarteval_enregistrer(jsonb_build_object('titre', 'X', 'competence', 'C', 'matiere_id', current_setting('app.math_a'),
    'classes', jsonb_build_array(current_setting('app.classe_a')),
    'questions', '[{"id":"q1","type":"courte","intitule":"Q","acceptees":["a","b"],"mode":"mots","minimum":3,"points":1}]'::jsonb));
  raise exception 'ÉCHEC : minimum supérieur au nombre d''éléments';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : mots-clés : minimum impossible à atteindre refusé'; end $$;
select public.smarteval_publier(:'ev_ia'::uuid, 1, 'heures', '{}'::jsonb) ->> 'jeton' as jeton_ia \gset
reset role; set role anon; select set_config('request.jwt.claim.sub', '', false) \g /dev/null
select pg_temp.verifier(not exists (select 1 from jsonb_array_elements(public.smarteval_formulaire(:'jeton_ia') -> 'questions') q where q ? 'acceptees' or q ? 'bonnes'),
  'formulaire de l''élève : aucun corrigé transmis');
select public.smarteval_soumettre(:'jeton_ia', jsonb_build_object('nom', 'Mbida', 'prenom', 'Rose', 'classe_id', :'classe_a',
  'reponses', '{"q1":0,"q2":"IA Multimodales","q3":"Rédiger, corriger","q4":"Le prompt guide l''IA.","q5":"non renouvelable"}'::jsonb)) \g /dev/null
select public.smarteval_soumettre(:'jeton_ia', jsonb_build_object('nom', 'Owona', 'prenom', 'Luc', 'classe_id', :'classe_a',
  'reponses', '{"q1":1,"q2":"Une IA générative","q3":"résumer","q5":"renouvelable"}'::jsonb)) \g /dev/null
reset role; set role authenticated; select set_config('request.jwt.claim.sub', :'prof_a', false) \g /dev/null
select public.smarteval_detail(:'ev_ia'::uuid) as dia \gset
select set_config('app.dia', :'dia', false) \g /dev/null
create or replace function pg_temp.d(p_copie int, p_q text, p_cle text) returns text language sql as $$
  select d ->> p_cle from jsonb_array_elements(current_setting('app.dia')::jsonb -> 'soumissions' -> p_copie -> 'details') d where d ->> 'id' = p_q $$;
select pg_temp.verifier(pg_temp.d(0, 'q2', 'etat') = 'juste' and pg_temp.d(0, 'q3', 'etat') = 'juste' and pg_temp.d(0, 'q3', 'obtenu')::numeric = 2
  and pg_temp.d(0, 'q4', 'etat') = 'a_apprecier' and pg_temp.d(0, 'q5', 'etat') = 'a_verifier' and pg_temp.d(0, 'q5', 'motif') = 'negation',
  'copie 1 : « IA Multimodales » et « Rédiger, corriger » justes ; paragraphe à apprécier ; « non renouvelable » à vérifier');
select pg_temp.verifier((current_setting('app.dia')::jsonb #>> '{soumissions,0,points}')::numeric = 4 and (current_setting('app.dia')::jsonb #>> '{soumissions,0,total}')::numeric = 7
  and (current_setting('app.dia')::jsonb #>> '{soumissions,0,a_corriger}')::int = 2,
  'copie 1 : 4 points sur 7, note provisoire (2 réponses attendent l''enseignant)');
select pg_temp.verifier(pg_temp.d(1, 'q3', 'etat') = 'partiel' and pg_temp.d(1, 'q3', 'obtenu')::numeric = 1 and pg_temp.d(1, 'q4', 'etat') = 'vide'
  and (current_setting('app.dia')::jsonb #>> '{soumissions,1,points}')::numeric = 2 and (current_setting('app.dia')::jsonb #>> '{soumissions,1,a_corriger}')::int = 0,
  'copie 2 : un verbe sur deux = 1 point ; paragraphe vide = 0 ; note définitive 2/7');

-- appréciation par l'enseignant
select (public.smarteval_ajuster((:'dia'::jsonb #>> '{soumissions,0,id}')::uuid, 'q4', 1.5) ->> 'a_corriger')::int as reste \gset
select pg_temp.verifier(:'reste' = '1', 'paragraphe apprécié (1,5/2) : il reste une réponse à vérifier');
select public.smarteval_ajuster((:'dia'::jsonb #>> '{soumissions,0,id}')::uuid, 'q5', 0) as aj \gset
select pg_temp.verifier((:'aj'::jsonb ->> 'points')::numeric = 5.5 and (:'aj'::jsonb ->> 'a_corriger')::int = 0 and (:'aj'::jsonb ->> 'note20')::numeric = 15.71
  and (select (d ->> 'ajuste')::boolean from jsonb_array_elements(:'aj'::jsonb -> 'details') d where d ->> 'id' = 'q5'),
  'enseignant : « non renouvelable » refusé ; note définitive 5,5/7 soit 15,71/20');
select :'dia'::jsonb #>> '{soumissions,0,id}' as copie1 \gset
select set_config('app.copie1', :'copie1', false) \g /dev/null
do $$ begin perform public.smarteval_ajuster(current_setting('app.copie1')::uuid, 'q4', 3);
  raise exception 'ÉCHEC : note supérieure au barème';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : note manuelle limitée au barème — %', sqlerrm; end $$;
select public.smarteval_ajuster(:'copie1'::uuid, 'q5', null) -> 'details' as aj2 \gset
select pg_temp.verifier((select d ->> 'etat' from jsonb_array_elements(:'aj2'::jsonb) d where d ->> 'id' = 'q5') = 'a_verifier',
  'annuler l''ajustement : la correction automatique reprend la main');
select public.smarteval_ajuster(:'copie1'::uuid, 'q5', 0) \g /dev/null

-- corrigé incomplet à la publication (évaluations antérieures à 0060) puis complété : toutes les copies sont recorrigées
reset role;
update public.evaluations set questions = jsonb_set(questions, '{0,bonnes}', '[]') where id = :'ev_ia';
select public._smarteval_recorriger(:'ev_ia') \g /dev/null
set role authenticated; select set_config('request.jwt.claim.sub', :'prof_a', false) \g /dev/null
select public.smarteval_detail(:'ev_ia'::uuid) as dia \gset
select set_config('app.dia', :'dia', false) \g /dev/null
select pg_temp.verifier(pg_temp.d(0, 'q1', 'etat') = 'sans_corrige' and pg_temp.d(1, 'q1', 'etat') = 'sans_corrige'
  and (current_setting('app.dia')::jsonb #>> '{soumissions,0,a_corriger}')::int = 1, 'question sans corrigé : en attente (et non comptée fausse)');
select (public.smarteval_corrige_modifier(:'ev_ia'::uuid, '[{"id":"q1","bonnes":[0]},{"id":"q2","acceptees":["une IA multimodale","IA générative"]}]') ->> 'copies')::int as nb \gset
select public.smarteval_detail(:'ev_ia'::uuid) as dia \gset
select set_config('app.dia', :'dia', false) \g /dev/null
select pg_temp.verifier(:'nb' = '2' and pg_temp.d(0, 'q1', 'etat') = 'juste' and pg_temp.d(1, 'q1', 'etat') = 'faux' and pg_temp.d(1, 'q2', 'etat') = 'juste'
  and (current_setting('app.dia')::jsonb #>> '{soumissions,0,note20}')::numeric = 15.71 and pg_temp.d(0, 'q4', 'obtenu')::numeric = 1.5,
  'corrigé complété après réception : 2 copies recorrigées, appréciations de l''enseignant conservées');
select pg_temp.verifier((select q ->> 'intitule' from jsonb_array_elements(public.smarteval_detail(:'ev_ia'::uuid) -> 'questions') q where q ->> 'id' = 'q1') = 'Outil de présentations ?'
  and (select jsonb_array_length(q -> 'options') from jsonb_array_elements(public.smarteval_detail(:'ev_ia'::uuid) -> 'questions') q where q ->> 'id' = 'q1') = 2,
  'modification du corrigé : intitulés et options inchangés');
do $$ begin perform public.smarteval_corrige_modifier(current_setting('app.ev_ia')::uuid, '[{"id":"q1","bonnes":[]}]');
  raise exception 'ÉCHEC : corrigé vidé accepté';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : corrigé : une question notée garde sa bonne réponse'; end $$;

-- essai du corrigé dans l'éditeur
select pg_temp.verifier(public.smarteval_essayer('{"type":"courte","acceptees":["une IA multimodale"]}', 'IA multimodales') ->> 'etat' = 'juste'
  and public.smarteval_essayer('{"type":"courte","acceptees":["une IA multimodale"]}', 'IA multi-motal') ->> 'etat' = 'a_verifier',
  'éditeur : l''enseignant essaie une réponse d''élève avant de publier');

-- droits : seul l'auteur modifie le corrigé ou apprécie une copie
select set_config('request.jwt.claim.sub', :'admin_a', false) \g /dev/null
do $$ begin perform public.smarteval_ajuster(current_setting('app.copie1')::uuid, 'q4', 2);
  raise exception 'ÉCHEC : un autre membre du personnel modifie une copie';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : un autre membre du personnel ne note pas les copies'; end $$;
do $$ begin perform public.smarteval_corrige_modifier(current_setting('app.ev_ia')::uuid, '[{"id":"q1","bonnes":[1]}]');
  raise exception 'ÉCHEC : un autre membre du personnel modifie le corrigé';
exception when sqlstate 'P0001' then if sqlerrm like 'ÉCHEC%' then raise; end if; raise notice 'ok : un autre membre du personnel ne modifie pas le corrigé'; end $$;
reset role; set role anon;
do $$ begin perform public.smarteval_essayer('{"type":"courte","acceptees":["a"]}', 'a'); raise exception 'ÉCHEC : essai sans connexion';
exception when insufficient_privilege then raise notice 'ok : essai du corrigé réservé aux comptes connectés'; end $$;
do $$ begin perform public._smarteval_courte('{"acceptees":["a"]}', 'a'); raise exception 'ÉCHEC : moteur appelable par un élève';
exception when insufficient_privilege then raise notice 'ok : moteur de correction inaccessible depuis le formulaire public'; end $$;
reset role;
