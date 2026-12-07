-- 0078 — Synthèse restée sur une ancienne campagne nationale fermée : message de blocage détaillé, puis rattachement
-- à la campagne locale ouverte de la même période ; une synthèse déjà publiée garde sa campagne.
-- Suite du scénario du pilotage institutionnel (mêmes comptes : D1N titulaire DDES du Mfoundi, R1 titulaire DRES du Centre).
reset role;
select set_config('request.jwt.claims', '{"app_metadata": {"provider": "google"}}', false) \g /dev/null
select d.id as dl_mf, d.departement_id as dep_mf, d.region_id as reg_mf from public.inst_delegations d
 join public.inst_membres m on m.delegation_id = d.id where m.user_id = :'D1N' and m.actif \gset
-- campagnes nationales fermées (comme après 0074) et synthèses non publiées / publiée dessus
insert into public.inst_campagnes (niveau, exercice_libelle, periode, ouverture, echeance, ouvert)
  values ('departement', '2031-2032', 't2', '2032-01-05', '2032-02-10', false) returning id as cn_a \gset
insert into public.inst_campagnes (niveau, exercice_libelle, periode, ouverture, echeance, ouvert)
  values ('departement', '2031-2032', 't3', '2032-04-05', '2032-05-10', false) returning id as cn_b \gset
insert into public.inst_fiches (niveau, campagne_id, delegation_id, departement_id, region_id, exercice_libelle, periode, brouillon)
  values ('departement', :'cn_a', :'dl_mf', :'dep_mf', :'reg_mf', '2031-2032', 't2', '{"observations": "Texte conservé"}') returning id as sy_a \gset
insert into public.inst_fiches (niveau, campagne_id, delegation_id, departement_id, region_id, exercice_libelle, periode, statut, version_courante)
  values ('departement', :'cn_b', :'dl_mf', :'dep_mf', :'reg_mf', '2031-2032', 't3', 'correction_demandee', 1) returning id as sy_b \gset
select set_config('app.sy_a', :'sy_a', false), set_config('app.sy_b', :'sy_b', false) \g /dev/null
set role authenticated;

-- 1. Aucune campagne locale : message détaillé, texte conservé
select pg_temp.etre(:'D1N') \g /dev/null
do $$ begin perform public.inst_fiche_publier(current_setting('app.sy_a')::uuid, true);
  raise exception 'ÉCHEC : publication sur une campagne fermée';
exception when sqlstate 'P0001' then
  if sqlerrm not like 'La campagne du 2e trimestre 2031-2032, fixée par NexIA School (échéance : 10/02/2032), est fermée%'
     or sqlerrm not like '%Votre travail est conservé.%' or sqlerrm not like '%demandez à votre délégation régionale%' then raise; end if;
  raise notice 'ok : synthèse sur campagne fermée : période, auteur, échéance, travail conservé et démarche expliqués';
end $$;
reset role;
select pg_temp.verifier((select brouillon ->> 'observations' from public.inst_fiches where id = :'sy_a') = 'Texte conservé'
  and (select campagne_id from public.inst_fiches where id = :'sy_a') = :'cn_a'::uuid, 'synthèse bloquée : texte et campagne inchangés');
set role authenticated;

-- 2. La DRES fixe la campagne de la période : la synthèse jamais publiée y est rattachée et publiée
select pg_temp.etre(:'R1') \g /dev/null
select public.inst_campagne_enregistrer(json_build_object('exercice', '2031-2032', 'periode', 't2',
  'ouverture', public._aujourdhui() - 1, 'echeance', public._aujourdhui() + 10)::jsonb) as cl_a \gset
select pg_temp.etre(:'D1N') \g /dev/null
select public.inst_fiche_publier(:'sy_a', true) ->> 'version' as v_a \gset
reset role;
select pg_temp.verifier(:'v_a' = '1' and (select campagne_id from public.inst_fiches where id = :'sy_a') = :'cl_a'::uuid
  and (select statut from public.inst_fiches where id = :'sy_a') = 'publiee',
  'synthèse jamais publiée : rattachée à la campagne locale ouverte puis publiée');
set role authenticated;

-- 3. Synthèse déjà publiée (en correction) : sa campagne ne change pas, même si une campagne locale existe
select pg_temp.etre(:'R1') \g /dev/null
select public.inst_campagne_enregistrer(json_build_object('exercice', '2031-2032', 'periode', 't3',
  'ouverture', public._aujourdhui() - 1, 'echeance', public._aujourdhui() + 10)::jsonb) \g /dev/null
select pg_temp.etre(:'D1N') \g /dev/null
do $$ begin perform public.inst_fiche_publier(current_setting('app.sy_b')::uuid, true);
  raise exception 'ÉCHEC : synthèse publiée déplacée';
exception when sqlstate 'P0001' then
  if sqlerrm not like 'La campagne du 3e trimestre 2031-2032, fixée par NexIA School%' then raise; end if;
  raise notice 'ok : synthèse déjà publiée : reste sur sa campagne, message détaillé';
end $$;
reset role;
select pg_temp.verifier((select campagne_id from public.inst_fiches where id = :'sy_b') = :'cn_b'::uuid, 'synthèse déjà publiée : campagne inchangée');
set role authenticated;
select pg_temp.etre(:'D1N') \g /dev/null

-- 4. Publication après l'échéance : la notification du destinataire donne la date retenue
reset role;
insert into public.inst_campagnes (niveau, exercice_libelle, periode, ouverture, echeance, ouvert, region_id)
  values ('departement', '2031-2032', 'annuel', public._aujourdhui() - 20, public._aujourdhui() - 2, true, :'reg_mf') returning id as cl_r \gset
insert into public.inst_fiches (niveau, campagne_id, delegation_id, departement_id, region_id, exercice_libelle, periode)
  values ('departement', :'cl_r', :'dl_mf', :'dep_mf', :'reg_mf', '2031-2032', 'annuel') returning id as sy_r \gset
set role authenticated;
select pg_temp.etre(:'D1N') \g /dev/null
select (public.inst_fiche_publier(:'sy_r', true) ->> 'en_retard') as r_retard \gset
reset role;
select pg_temp.verifier(:'r_retard' = 'true' and exists (select 1 from public.inst_notifications where objet_id = :'sy_r' and type = 'publication'
    and corps = 'Transmise après l''échéance du ' || to_char(public._aujourdhui() - 2, 'DD/MM/YYYY') || '.'),
  'publication en retard : notification datée de l''échéance retenue');
set role authenticated;
select pg_temp.etre(:'D1N') \g /dev/null
