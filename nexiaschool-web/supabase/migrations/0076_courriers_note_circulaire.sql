-- 0076 — Courriers des délégations : type « Note circulaire » et couverture réelle des destinataires.
-- 1. Nouveau type « note_circulaire » (Note circulaire), distinct de « note » (Note administrative). Aucun courrier existant
--    n'est modifié : seuls l'ajout du type et l'ordre d'affichage des deux derniers types changent. La référence (DDES/AAAA/NNNN,
--    DRES/AAAA/NNNN) ne dépend pas du type ; la date limite reste facultative pour tous les types.
-- 2. inst_courrier_couverture() : ce que « Tous » couvre réellement (DRES : délégations inscrites et actives sur le nombre de
--    départements de la région, et départements sans délégation ; DDES : établissements vérifiés et en attente de confirmation).
--
-- Retour arrière (sans perte, possible tant qu'aucun courrier n'utilise le nouveau type) :
--   drop function if exists public.inst_courrier_couverture();
--   update public.inst_courrier_types set ordre = 6 where code = 'rapport';
--   update public.inst_courrier_types set ordre = 7 where code = 'libre';
--   delete from public.inst_courrier_types where code = 'note_circulaire'
--     and not exists (select 1 from public.inst_courriers where type = 'note_circulaire');
--   (s'il existe déjà des notes circulaires : update public.inst_courrier_types set actif = false where code = 'note_circulaire')

insert into public.inst_courrier_types (code, libelle, ordre) values ('note_circulaire', 'Note circulaire', 6)
on conflict (code) do nothing;
update public.inst_courrier_types set ordre = 7 where code = 'rapport' and ordre = 6;
update public.inst_courrier_types set ordre = 8 where code = 'libre' and ordre = 7;

create or replace function public.inst_courrier_couverture() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); dl public.inst_delegations;
begin
  select * into dl from public.inst_delegations where id = m.delegation_id;
  if dl.niveau = 'departement' then
    return jsonb_build_object('niveau', 'departement',
      'destinataires', (select count(*) from public.etablissements e where e.departement_id = dl.departement_id and e.rattachement_statut = 'verifie'),
      'a_confirmer', (select count(*) from public.etablissements e where e.departement_id = dl.departement_id and e.rattachement_statut = 'declare'));
  end if;
  return jsonb_build_object('niveau', 'region',
    'destinataires', (select count(*) from public.inst_delegations d join public.inst_departements dp on dp.id = d.departement_id
                       where d.niveau = 'departement' and d.actif and dp.region_id = dl.region_id),
    'departements', (select count(*) from public.inst_departements dp where dp.region_id = dl.region_id),
    'sans_delegation', (select coalesce(jsonb_agg(dp.nom order by dp.nom), '[]'::jsonb) from public.inst_departements dp
                         where dp.region_id = dl.region_id and not exists (select 1 from public.inst_delegations d
                           where d.niveau = 'departement' and d.actif and d.departement_id = dp.id)));
end $$;

revoke execute on function public.inst_courrier_couverture() from public, anon;
grant execute on function public.inst_courrier_couverture() to authenticated;
