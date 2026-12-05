-- =========================================================================================================
-- Collaborateurs des délégations créés directement par le titulaire (DDES, DRES), sans compte préalable.
--
-- Même logique que le personnel d'un établissement : le titulaire saisit le nom, le prénom et les droits ;
-- un code d'accès personnel est généré et affiché une seule fois. Le collaborateur se connecte à l'espace de
-- sa délégation avec ce seul code (page de connexion des délégations). Le code se compose d'un identifiant
-- public (6 caractères, unique) et d'une partie secrète (8 caractères) enregistrée chiffrée.
-- Comme pour le personnel, un mot de passe de session aléatoire (usage unique) est remis à Supabase Auth :
-- le code ne peut jamais être essayé directement contre l'API d'authentification.
-- L'ajout d'un collaborateur par son adresse e-mail (compte existant) reste possible.
-- =========================================================================================================

alter table public.inst_membres
  add column code_id text,
  add column code_hash text,
  add column code_genere_le timestamptz,
  add column echecs int not null default 0,
  add column bloque_jusqu_a timestamptz,
  add column derniere_connexion timestamptz;
create unique index inst_membres_code_id on public.inst_membres (code_id) where code_id is not null;

-- Compte d'authentification technique d'un collaborateur (adresse jamais utilisée pour écrire)
create or replace function public._inst_creer_compte_auth(p_id uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare email text := 'c-' || p_id::text || '@delegation.nexiaschool.invalid';
begin
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, recovery_token, email_change_token_new, email_change)
  values ('00000000-0000-0000-0000-000000000000', p_id, 'authenticated', 'authenticated', email,
          public._hacher(encode(extensions.gen_random_bytes(32), 'hex')), now(),
          '{"provider": "email", "providers": ["email"]}', '{}', now(), now(), '', '', '', '');
  insert into auth.identities (provider_id, user_id, identity_data, provider, created_at, updated_at)
  values (p_id::text, p_id, jsonb_build_object('sub', p_id::text, 'email', email, 'email_verified', true),
          'email', now(), now());
end $$;

-- Nouveau code pour un membre : renvoie le code en clair (affiché une fois), au format XXXXXX-XXXXXXXX
create or replace function public._inst_nouveau_code(p_membre uuid) returns text
language plpgsql volatile security definer set search_path = '' as $$
declare v_id text; v_secret text := public._generer_code(8);
begin
  loop
    v_id := public._generer_code(6);
    exit when not exists (select 1 from public.inst_membres where code_id = v_id);
  end loop;
  update public.inst_membres set code_id = v_id, code_hash = public._hacher(v_secret), code_genere_le = now(), echecs = 0, bloque_jusqu_a = null
   where id = p_membre;
  return upper(v_id || '-' || v_secret);
end $$;

-- Le titulaire crée le compte d'un collaborateur : nom, prénom, fonction (facultative) et droits
create or replace function public.inst_collaborateur_creer(p_nom text, p_prenom text, p_permissions text[], p_fonction text default '')
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); dl public.inst_delegations; v_user uuid := gen_random_uuid(); v_membre uuid; v_code text;
begin
  if m.role <> 'titulaire' then raise exception 'Seul le titulaire gère les collaborateurs.' using errcode = '42501'; end if;
  select * into dl from public.inst_delegations where id = m.delegation_id;
  if not dl.collaborateurs_autorises then raise exception 'Les collaborateurs ne sont pas activés pour cette délégation (administrateur de NexIA School).' using errcode = 'P0001'; end if;
  if not (coalesce(p_permissions, '{}') <@ array['examen', 'courriers', 'synthese']::text[]) then raise exception 'Permission inconnue.' using errcode = 'P0001'; end if;
  if char_length(btrim(coalesce(p_nom, ''))) < 1 then raise exception 'Le nom est obligatoire.' using errcode = 'P0001'; end if;
  if (select count(*) from public.inst_membres where delegation_id = dl.id and role = 'collaborateur' and actif) >= 50 then
    raise exception 'Nombre maximal de collaborateurs atteint (50).' using errcode = 'P0001';
  end if;
  perform public._inst_creer_compte_auth(v_user);
  insert into public.inst_membres (delegation_id, user_id, role, permissions, nom, prenom, fonction)
  values (dl.id, v_user, 'collaborateur', coalesce(p_permissions, '{}'), upper(left(btrim(p_nom), 100)), left(btrim(coalesce(p_prenom, '')), 100),
          left(btrim(coalesce(p_fonction, '')), 100))
  returning id into v_membre;
  v_code := public._inst_nouveau_code(v_membre);
  perform public._inst_journaliser('ajout de collaborateur', 'inst_delegation', dl.id,
    jsonb_build_object('membre', v_membre, 'nom', public._libelle(p_nom, p_prenom), 'permissions', coalesce(p_permissions, '{}'), 'mode', 'code'));
  return jsonb_build_object('id', v_membre, 'nom', public._libelle(p_nom, p_prenom), 'code', v_code);
end $$;

-- Nouveau code (perte ou fuite) : l'ancien ne fonctionne plus
create or replace function public.inst_collaborateur_nouveau_code(p_membre uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); c public.inst_membres;
begin
  if m.role <> 'titulaire' then raise exception 'Seul le titulaire gère les collaborateurs.' using errcode = '42501'; end if;
  select * into c from public.inst_membres where id = p_membre and delegation_id = m.delegation_id and role = 'collaborateur' and actif and code_id is not null;
  if c.id is null then raise exception 'Collaborateur introuvable ou connecté par son adresse e-mail.' using errcode = 'P0001'; end if;
  perform public._inst_journaliser('nouveau code de collaborateur', 'inst_delegation', m.delegation_id, jsonb_build_object('membre', c.id));
  return jsonb_build_object('nom', public._libelle(c.nom, c.prenom), 'code', public._inst_nouveau_code(c.id));
end $$;

-- Modification des droits d'un collaborateur
create or replace function public.inst_collaborateur_droits(p_membre uuid, p_permissions text[]) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger();
begin
  if m.role <> 'titulaire' then raise exception 'Seul le titulaire gère les collaborateurs.' using errcode = '42501'; end if;
  if not (coalesce(p_permissions, '{}') <@ array['examen', 'courriers', 'synthese']::text[]) then raise exception 'Permission inconnue.' using errcode = 'P0001'; end if;
  update public.inst_membres set permissions = coalesce(p_permissions, '{}')
   where id = p_membre and delegation_id = m.delegation_id and role = 'collaborateur' and actif;
  if not found then raise exception 'Collaborateur introuvable.' using errcode = 'P0001'; end if;
  perform public._inst_journaliser('droits de collaborateur modifiés', 'inst_delegation', m.delegation_id,
    jsonb_build_object('membre', p_membre, 'permissions', coalesce(p_permissions, '{}')));
end $$;

-- Connexion d'un collaborateur avec son code (visiteur non connecté)
create or replace function public.connexion_collaborateur(p_code text) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare
  cle text := 'collaborateur:' || public._ip(); attente int := public._minutes_de_blocage(cle);
  v_code text := lower(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  c record; secret text;
begin
  if attente > 0 then
    return json_build_object('erreur', format('Trop d''essais erronés depuis cet appareil. Réessayez dans %s min.', attente));
  end if;
  select m.* into c from public.inst_membres m join public.inst_delegations d on d.id = m.delegation_id
   where m.code_id = left(v_code, 6) and m.actif and d.actif and m.role = 'collaborateur' for update of m;
  if c.id is null or char_length(v_code) <> 14 then
    perform public._verifier('leurre', public._hacher('leurre'));            -- même temps de réponse
    perform public._echec(cle, 10, 15);
    return json_build_object('erreur', 'Code incorrect.');
  end if;
  if c.bloque_jusqu_a > now() then
    return json_build_object('erreur', format('Trop de codes erronés : accès bloqué pendant encore %s min. Le titulaire de la délégation peut vous remettre un nouveau code.',
                                              ceil(extract(epoch from (c.bloque_jusqu_a - now())) / 60)));
  end if;
  if not public._verifier(substr(v_code, 7), c.code_hash) then
    perform public._echec(cle, 10, 15);
    if c.echecs + 1 >= 5 then
      update public.inst_membres set echecs = 0, bloque_jusqu_a = now() + interval '15 minutes' where id = c.id;
      return json_build_object('erreur', 'Code incorrect. Après 5 essais erronés, l''accès est bloqué pendant 15 min.');
    end if;
    update public.inst_membres set echecs = echecs + 1 where id = c.id;
    return json_build_object('erreur', 'Code incorrect.');
  end if;
  perform public._reussite(cle);
  secret := encode(extensions.gen_random_bytes(24), 'hex');
  update auth.users set encrypted_password = public._hacher(secret), updated_at = now() where id = c.user_id;
  update public.inst_membres set echecs = 0, bloque_jusqu_a = null, derniere_connexion = now() where id = c.id;
  return json_build_object('email', (select email from auth.users where id = c.user_id), 'secret', secret);
end $$;

-- Espace : la liste des collaborateurs donne aussi le nom, le mode de connexion et la dernière connexion
create or replace function public.inst_mon_espace() returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when m.id is null then jsonb_build_object('membre', null, 'demande', public.inst_ma_demande())
    else jsonb_build_object(
      'membre', jsonb_build_object('id', m.id, 'role', m.role, 'permissions', case when m.role = 'titulaire' then array['examen', 'courriers', 'synthese'] else m.permissions end,
                                   'nom', m.nom, 'prenom', m.prenom, 'fonction', m.fonction, 'email', m.email),
      'delegation', jsonb_build_object('id', d.id, 'niveau', d.niveau, 'nom', d.nom, 'region', r.nom, 'region_id', r.id, 'departement', dp.nom, 'departement_id', dp.id,
                                       'collaborateurs_autorises', d.collaborateurs_autorises, 'ia_categories', d.ia_categories),
      'collaborateurs', case when m.role = 'titulaire' then (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'email', c.email, 'nom', c.nom, 'prenom', c.prenom,
                            'fonction', c.fonction, 'permissions', c.permissions, 'debut', c.debut, 'mode', case when c.code_id is not null then 'code' else 'email' end,
                            'code_genere_le', c.code_genere_le, 'derniere_connexion', c.derniere_connexion) order by c.nom, c.prenom, c.debut), '[]'::jsonb)
                          from public.inst_membres c where c.delegation_id = d.id and c.role = 'collaborateur' and c.actif) end,
      'non_lues', (select count(*) from public.inst_notifications n where n.delegation_id = d.id and n.lu_le is null)) end
    from (select 1) x left join public.inst_membres m on m.id = (public._inst_moi()).id
    left join public.inst_delegations d on d.id = m.delegation_id left join public.inst_regions r on r.id = d.region_id
    left join public.inst_departements dp on dp.id = d.departement_id
$$;

-- Console de la plateforme : un collaborateur créé par code apparaît sans adresse technique, connexion « code »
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
      'titulaire', nullif(public._libelle(m.nom, m.prenom), ''), 'email', coalesce(nullif(m.email, ''), case when u.email not like '%.invalid' then u.email end),
      'connexion', case when m.code_id is not null then 'code' else public._console_connexion(m.user_id) end, 'forfait', 'gratuit', 'echeance', null,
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

revoke execute on function public._inst_creer_compte_auth(uuid), public._inst_nouveau_code(uuid) from public, anon, authenticated;
revoke execute on function public.inst_collaborateur_creer(text, text, text[], text), public.inst_collaborateur_nouveau_code(uuid),
  public.inst_collaborateur_droits(uuid, text[]) from public, anon;
grant execute on function public.inst_collaborateur_creer(text, text, text[], text), public.inst_collaborateur_nouveau_code(uuid),
  public.inst_collaborateur_droits(uuid, text[]) to authenticated;
revoke execute on function public.connexion_collaborateur(text) from public;
grant execute on function public.connexion_collaborateur(text) to anon, authenticated;
