-- 0059 — Console : registre de tous les comptes créés (propriétaire de la plateforme uniquement).
-- Une ligne par compte : établissements (fondateur, mode de connexion, forfait), enseignants SmartEval (forfait, crédits),
-- délégations DDES / DRES (gratuites : pas de forfait) et comptes créés dont l'espace n'est pas encore finalisé.
-- Les accès du personnel par code (adresses techniques « .invalid ») ne sont pas des inscriptions : ils sont exclus.

create or replace function public._console_connexion(p_user uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when u.id is null then 'inconnu'
              when coalesce(u.raw_app_meta_data ->> 'provider', '') = 'google'
                   or coalesce(u.raw_app_meta_data -> 'providers', '[]'::jsonb) ? 'google' then 'google'
              else 'email' end
  from (select 1) x left join auth.users u on u.id = p_user
$$;
revoke execute on function public._console_connexion(uuid) from public, anon, authenticated;

create or replace function public.console_comptes() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  perform public._exiger_proprietaire();
  with
  -- 1. établissements : fondateur = premier administrateur disposant de son propre compte (Google ou e-mail)
  etabs as (
    select jsonb_build_object(
      'type', 'etablissement', 'id', e.id, 'cree_le', e.cree_le, 'nom', e.nom, 'detail', nullif(btrim(coalesce(e.ville, '')), ''),
      'titulaire', public._libelle(f.nom, f.prenom), 'email', u.email, 'connexion', public._console_connexion(f.id),
      'forfait', public._offre_effective(e.id), 'offre_souscrite', e.offre,
      'echeance', case public._offre_effective(e.id) when 'premium' then e.offre_expire_le when 'decouverte' then e.decouverte_fin else coalesce(e.offre_expire_le, e.decouverte_fin) end,
      'statut', case when e.suspendu_le is not null then 'suspendu' else 'actif' end,
      'derniere_connexion', greatest(f.derniere_connexion, u.last_sign_in_at)) as l
    from public.etablissements e
    left join lateral (select p.* from public.personnels p where p.etablissement_id = e.id and p.compte_google and p.role = 'admin' order by p.cree_le limit 1) f on true
    left join auth.users u on u.id = f.id
  ),
  -- 2. enseignants SmartEval (comptes par e-mail ou Google, et membres de groupe de département connectés par code)
  enseignants as (
    select jsonb_build_object(
      'type', 'enseignant', 'id', c.id, 'cree_le', c.cree_le, 'nom', public._libelle(c.nom, c.prenom),
      'detail', case when c.groupe_id is not null then 'Groupe : ' || coalesce((select g.nom from public.groupes_enseignants g where g.id = c.groupe_id), '')
                                                      || case when c.role_groupe = 'admin' then ' (administrateur)' else ' (membre)' end end,
      'titulaire', public._libelle(c.nom, c.prenom), 'email', nullif(c.email, ''),
      'connexion', case when c.type = 'groupe' then 'code' else public._console_connexion(c.id) end,
      'forfait', o ->> 'offre', 'echeance', (o ->> 'fin')::timestamptz,
      'credits_restants', (o ->> 'credits_restants')::int, 'credits_total', (o ->> 'credits_total')::int,
      'statut', case when c.actif then 'actif' else 'desactive' end,
      'derniere_connexion', greatest(c.derniere_connexion, u.last_sign_in_at)) as l
    from public.comptes_enseignants c
    cross join lateral (select public._se_offre(c) as o) x
    left join auth.users u on u.id = c.id
  ),
  -- 3. délégations : demande de compte la plus récente de chaque utilisateur, puis collaborateurs ajoutés par un titulaire
  demandes as (
    select distinct on (d.user_id) d.* from public.inst_demandes d order by d.user_id, d.cree_le desc
  ),
  delegations as (
    select jsonb_build_object(
      'type', 'delegation', 'id', d.id, 'cree_le', least(d.cree_le, u.created_at), 'nom', case d.niveau when 'region' then 'DRES — ' || r.nom else 'DDES — ' || coalesce(dp.nom, '') end,
      'detail', case when d.statut = 'approuvee' then 'Titulaire' else 'Demande de compte' end,
      'niveau', d.niveau, 'titulaire', nullif(public._libelle(d.nom, d.prenom), ''), 'email', coalesce(nullif(d.email, ''), u.email),
      'connexion', public._console_connexion(d.user_id), 'forfait', 'gratuit', 'echeance', null,
      'statut', d.statut, 'derniere_connexion', u.last_sign_in_at) as l
    from demandes d join public.inst_regions r on r.id = d.region_id
    left join public.inst_departements dp on dp.id = d.departement_id
    left join auth.users u on u.id = d.user_id
    union all
    select jsonb_build_object(
      'type', 'delegation', 'id', m.id, 'cree_le', m.debut, 'nom', dl.nom, 'detail', 'Collaborateur', 'niveau', dl.niveau,
      'titulaire', nullif(public._libelle(m.nom, m.prenom), ''), 'email', coalesce(nullif(m.email, ''), u.email),
      'connexion', public._console_connexion(m.user_id), 'forfait', 'gratuit', 'echeance', null,
      'statut', case when m.actif then 'actif' else 'revoque' end, 'derniere_connexion', u.last_sign_in_at) as l
    from public.inst_membres m join public.inst_delegations dl on dl.id = m.delegation_id
    left join auth.users u on u.id = m.user_id
    where m.role = 'collaborateur'
  ),
  -- 4. comptes créés (Google ou e-mail) sans espace finalisé : ni établissement, ni SmartEval, ni délégation
  inacheves as (
    select jsonb_build_object(
      'type', 'inacheve', 'id', u.id, 'cree_le', u.created_at, 'nom', 'Espace non finalisé',
      'parcours', u.raw_user_meta_data ->> 'parcours',
      'detail', case u.raw_user_meta_data ->> 'parcours' when 'etablissement' then 'Inscription commencée : établissement (espace pas encore créé)'
                                                       when 'smarteval' then 'Inscription commencée : enseignant SmartEval (espace pas encore créé)'
                                                       when 'delegation' then 'Inscription commencée : délégation DDES / DRES (demande pas encore déposée)' end,
      'titulaire', nullif(btrim(coalesce(u.raw_user_meta_data ->> 'full_name', '')), ''), 'email', u.email,
      'connexion', public._console_connexion(u.id), 'forfait', null, 'echeance', null, 'statut', 'inacheve',
      'derniere_connexion', u.last_sign_in_at) as l
    from auth.users u
    where coalesce(u.email, '') <> '' and u.email not like '%.invalid'
      and not exists (select 1 from public.personnels p where p.id = u.id)
      and not exists (select 1 from public.comptes_enseignants c where c.id = u.id)
      and not exists (select 1 from public.inst_demandes d where d.user_id = u.id)
      and not exists (select 1 from public.inst_membres m where m.user_id = u.id)
      and not exists (select 1 from public.plateforme_admins a where a.user_id = u.id)
  ),
  tout as (select l from etabs union all select l from enseignants union all select l from delegations union all select l from inacheves)
  select coalesce(jsonb_agg(l order by (l ->> 'cree_le')::timestamptz desc nulls last), '[]'::jsonb) into v from tout;
  return v;
end $$;
revoke execute on function public.console_comptes() from public, anon;
grant execute on function public.console_comptes() to authenticated;

-- Utilisateurs : mode de connexion réel des fondateurs (Google, ou adresse e-mail et mot de passe depuis 0058 ; sinon code personnel)
create or replace function public.console_utilisateurs() returns json
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._exiger_proprietaire();
  return coalesce((select json_agg(json_build_object(
      'id', p.id, 'nom', public._libelle(p.nom, p.prenom), 'role', p.role, 'actif', p.actif, 'compte_google', p.compte_google,
      'connexion', case when p.compte_google then public._console_connexion(p.id) else 'code' end,
      'email', case when p.compte_google then u.email end, 'cree_le', p.cree_le,
      'derniere_connexion', greatest(p.derniere_connexion, case when p.compte_google then u.last_sign_in_at end),
      'etablissement_id', e.id, 'etablissement', e.nom, 'etablissement_suspendu', e.suspendu_le is not null,
      'proprietaire', exists (select 1 from public.plateforme_admins a where a.user_id = p.id))
    order by e.nom, p.nom) from public.personnels p join public.etablissements e on e.id = p.etablissement_id left join auth.users u on u.id = p.id), '[]');
end $$;
