-- 0078 — Publication d'une synthèse (départementale ou régionale) restée sur une ancienne campagne nationale fermée (0074).
-- 1. Si la synthèse n'a encore jamais été publiée et qu'une campagne locale ouverte existe pour la même année, la même
--    période et le même type, la synthèse y est rattachée avant la publication (comme les fiches des établissements depuis
--    0065). Les synthèses déjà publiées gardent leur campagne : leurs versions publiées ne bougent pas.
-- 2. Si la campagne reste fermée (synthèse ou fiche d'établissement), le message dit quelle période, qui a fixé la campagne, son échéance, que les textes sont
--    conservés et à qui s'adresser.
-- 3. Publication en retard : la notification du destinataire donne la date de l'échéance retenue.
-- Le reste (droits, consolidation, transmission) est inchangé : la fonction précédente est appelée telle quelle.
--
-- Retour arrière :
--   drop function public.inst_fiche_publier(uuid, boolean);
--   alter function public._inst_fiche_publier_lot5(uuid, boolean) rename to inst_fiche_publier;
--   grant execute on function public.inst_fiche_publier(uuid, boolean) to authenticated;
--   drop function public._inst_campagne_fermee_message(public.inst_campagnes, text);
--   drop function public._inst_publication_datee(uuid, jsonb);
-- (les rattachements déjà faits restent valables : ils pointent vers une campagne locale de la même période.)

do $$
begin
  if to_regprocedure('public._inst_fiche_publier_lot5(uuid, boolean)') is null then
    alter function public.inst_fiche_publier(uuid, boolean) rename to _inst_fiche_publier_lot5;
  end if;
end $$;
revoke execute on function public._inst_fiche_publier_lot5(uuid, boolean) from public, anon, authenticated;

/** Message de blocage d'une campagne fermée : période, auteur, échéance, travail conservé, démarche. */
create or replace function public._inst_campagne_fermee_message(c public.inst_campagnes, p_niveau text) returns text
language sql stable security definer set search_path = '' as $$
  select format('La campagne du %s %s, fixée par %s (échéance : %s), est fermée : la publication n''est plus possible. '
                'Votre travail est conservé. %s',
    case c.periode when 't1' then '1er trimestre' when 't2' then '2e trimestre' when 't3' then '3e trimestre' else 'bilan annuel' end,
    c.exercice_libelle,
    coalesce((select nom from public.inst_delegations where id = c.delegation_id), 'NexIA School'),
    to_char(public._inst_echeance(c), 'DD/MM/YYYY'),
    case p_niveau
      when 'etablissement' then 'Pour publier, demandez à votre délégation départementale de fixer une campagne ouverte pour cette période.'
      when 'departement' then 'Pour publier, demandez à votre délégation régionale de fixer une campagne ouverte pour cette période.'
      else 'Pour publier, fixez une campagne ouverte pour cette période dans « Campagnes et formules ».' end)
$$;
revoke execute on function public._inst_campagne_fermee_message(public.inst_campagnes, text) from public, anon, authenticated;

/** Publication en retard : la notification envoyée au destinataire précise l'échéance retenue (« … du 04/12/2026. »). */
create or replace function public._inst_publication_datee(p_fiche uuid, r jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if coalesce((r ->> 'en_retard')::boolean, false) then
    update public.inst_notifications n
       set corps = format('Transmise après l''échéance du %s.', to_char(public._inst_echeance(c), 'DD/MM/YYYY'))
      from public.inst_fiches f join public.inst_campagnes c on c.id = f.campagne_id
     where f.id = p_fiche and n.objet_id = p_fiche and n.type = 'publication' and n.cree_le = now() and n.corps = 'Transmise après l''échéance.';
  end if;
  return r;
end $$;
revoke execute on function public._inst_publication_datee(uuid, jsonb) from public, anon, authenticated;

create or replace function public.inst_fiche_publier(p_fiche uuid, p_confirmer boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare f public.inst_fiches; c public.inst_campagnes; dl public.inst_delegations; v_loc public.inst_campagnes; e public.etablissements;
begin
  select * into f from public.inst_fiches where id = p_fiche;
  select * into c from public.inst_campagnes where id = f.campagne_id;
  -- seules les fiches de l'auteur, encore modifiables, sur une campagne fermée sont concernées ; tout le reste suit la fonction précédente
  if f.id is null or c.id is null or c.ouvert or c.type = 'regionale' or f.statut not in ('brouillon', 'prete', 'correction_demandee', 'corrigee')
     or public._inst_acces_fiche(p_fiche) <> 'proprietaire' then
    return public._inst_publication_datee(p_fiche, public._inst_fiche_publier_lot5(p_fiche, p_confirmer));
  end if;

  if f.niveau = 'etablissement' then
    -- même ordre de contrôle que la fonction précédente, qui rattache déjà la fiche à la campagne de son département :
    -- seul le message de la campagne fermée est détaillé ici
    select * into e from public.etablissements where id = f.etablissement_id;
    if e.departement_id is not null and e.rattachement_statut = 'verifie' then
      v_loc := public._inst_campagne_pour('etablissement', f.exercice_libelle, f.periode, e.departement_id,
                                          (select region_id from public.inst_departements where id = e.departement_id), c.type);
      if v_loc.id is not null and not v_loc.ouvert
         and (v_loc.id = c.id or not exists (select 1 from public.inst_fiches x where x.niveau = 'etablissement' and x.etablissement_id = e.id and x.campagne_id = v_loc.id)) then
        raise exception '%', public._inst_campagne_fermee_message(v_loc, 'etablissement') using errcode = 'P0001', hint = 'campagne_fermee';
      end if;
    end if;
    return public._inst_publication_datee(p_fiche, public._inst_fiche_publier_lot5(p_fiche, p_confirmer));
  end if;

  -- synthèse jamais publiée : rattachement à la campagne locale ouverte de la même période
  select * into dl from public.inst_delegations where id = f.delegation_id;
  v_loc := public._inst_campagne_pour(f.niveau, f.exercice_libelle, f.periode, dl.departement_id, dl.region_id, c.type);
  if f.version_courante = 0 and v_loc.id is not null and v_loc.id <> c.id and v_loc.ouvert
     and (v_loc.departement_id is not null or v_loc.region_id is not null) then
    if exists (select 1 from public.inst_fiches x where x.campagne_id = v_loc.id and x.niveau = f.niveau and x.delegation_id = f.delegation_id) then
      raise exception 'Une autre synthèse existe déjà pour la campagne ouverte de cette période : publiez celle-là. Le travail de celle-ci est conservé.'
        using errcode = 'P0001', hint = 'campagne_fermee';
    end if;
    update public.inst_fiches set campagne_id = v_loc.id where id = f.id;
    return public._inst_publication_datee(p_fiche, public._inst_fiche_publier_lot5(p_fiche, p_confirmer));
  end if;
  raise exception '%', public._inst_campagne_fermee_message(c, f.niveau) using errcode = 'P0001', hint = 'campagne_fermee';
end $$;

revoke execute on function public.inst_fiche_publier(uuid, boolean) from public, anon;
grant execute on function public.inst_fiche_publier(uuid, boolean) to authenticated;
