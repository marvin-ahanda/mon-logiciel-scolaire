-- 0070 — IA des délégations (lot 1) : connexion OAuth (coller l'adresse du serveur MCP dans Claude, ChatGPT…).
--
-- Jusqu'ici, une délégation (DDES, DRES) ne pouvait connecter son assistant qu'avec une clé « nxd_ » ; or les connecteurs
-- de Claude.ai n'acceptent que l'OAuth. La page d'autorisation reconnaît désormais un membre de délégation connecté :
--   * le jeton d'accès émis est une clé « nxd_ » valable une heure, enregistrée dans inst_acces_ia (type « oauth ») : elle
--     passe par les mêmes contrôles que les clés (api_institution inchangée : membre actif, délégation active, catégories) ;
--   * le jeton de rafraîchissement « nxk_ » (30 jours) est à usage unique ; le réutiliser révoque tout l'accès de cette
--     application pour ce membre ;
--   * le membre choisit, comme pour une clé, s'il autorise les actions (colonne « actions ») ; ce choix est enregistré dès
--     maintenant et sera appliqué par les outils d'action (lot 2). Sans actions, l'accès reste en lecture seule.
-- Les clés personnelles restent proposées (Grok et autres assistants) avec le même choix.

alter table public.inst_acces_ia
  add column if not exists type text not null default 'cle' check (type in ('cle', 'oauth')),
  add column if not exists client_id text references public.oauth_clients (id) on delete cascade,
  add column if not exists rafraichissement_hash text unique,
  add column if not exists rafraichissement_expire_le timestamptz,
  add column if not exists actions boolean not null default false;
create index if not exists inst_acces_ia_membre on public.inst_acces_ia (membre_id, type);

create table if not exists public.oauth_codes_delegations (
  code_hash text primary key,
  client_id text not null references public.oauth_clients (id) on delete cascade,
  membre_id uuid not null references public.inst_membres (id) on delete cascade,
  redirect_uri text not null,
  code_challenge text not null,
  actions boolean not null default false,
  expire_le timestamptz not null
);
alter table public.oauth_codes_delegations enable row level security;
revoke all on public.oauth_codes_delegations from public, anon, authenticated;

-- Clés personnelles : choix « actions » ; la limite de cinq ne compte que les clés (pas les accès OAuth, renouvelés chaque heure)
create or replace function public.inst_ia_creer_cle(p_libelle text, p_actions boolean) returns text
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); v_cle text;
begin
  if (select count(*) from public.inst_acces_ia where membre_id = m.id and type = 'cle' and revoque_le is null and expire_le > now()) >= 5 then
    raise exception 'Cinq clés actives au maximum : révoquez-en une.' using errcode = 'P0001';
  end if;
  v_cle := 'nxd_' || encode(extensions.gen_random_bytes(24), 'hex');
  insert into public.inst_acces_ia (membre_id, delegation_id, libelle, acces_hash, apercu, actions)
  values (m.id, m.delegation_id, left(btrim(coalesce(p_libelle, '')), 80), encode(extensions.digest(v_cle, 'sha256'), 'hex'),
          left(v_cle, 8) || '…' || right(v_cle, 4), coalesce(p_actions, false));
  perform public._inst_journaliser('clé IA créée', 'inst_delegation', m.delegation_id, jsonb_build_object('actions', coalesce(p_actions, false)));
  return v_cle;
end $$;
create or replace function public.inst_ia_creer_cle(p_libelle text default '') returns text
language sql volatile security definer set search_path = '' as $$ select public.inst_ia_creer_cle(p_libelle, false) $$;

/** Accès IA du membre : clés, et applications connectées par OAuth (une ligne par application, quel que soit le nombre de renouvellements). */
create or replace function public.inst_ia_cles() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger();
begin
  return jsonb_build_object('categories', (select ia_categories from public.inst_delegations where id = m.delegation_id),
    'cles', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'type', 'cle', 'libelle', a.libelle, 'apercu', a.apercu, 'cree_le', a.cree_le,
                'expire_le', a.expire_le, 'revoque_le', a.revoque_le, 'dernier_usage', a.dernier_usage, 'actions', a.actions) order by a.cree_le desc), '[]'::jsonb)
               from public.inst_acces_ia a where a.membre_id = m.id and a.type = 'cle'),
    'applications', (select coalesce(jsonb_agg(x order by x ->> 'cree_le' desc), '[]'::jsonb) from (
        select jsonb_build_object('id', (array_agg(a.id order by a.cree_le desc))[1], 'type', 'oauth', 'libelle', coalesce(o.nom, 'Application'),
               'cree_le', min(a.cree_le), 'expire_le', max(a.rafraichissement_expire_le), 'dernier_usage', max(a.dernier_usage),
               'actions', bool_or(a.actions)) x
          from public.inst_acces_ia a left join public.oauth_clients o on o.id = a.client_id
         where a.membre_id = m.id and a.type = 'oauth' and a.revoque_le is null and a.rafraichissement_expire_le > now()
         group by a.client_id, o.nom) s),
    'appels', (select coalesce(jsonb_agg(jsonb_build_object('le', j.le, 'outil', j.details ->> 'outil', 'resultat', j.resultat) order by j.le desc), '[]'::jsonb)
                 from (select * from public.inst_journal where objet = 'mcp' and objet_id = m.delegation_id order by le desc limit 50) j));
end $$;

/** Révocation : une clé, ou tout l'accès OAuth d'une application (jetons d'accès et de rafraîchissement). */
create or replace function public.inst_ia_revoquer(p_id uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); a public.inst_acces_ia;
begin
  select * into a from public.inst_acces_ia where id = p_id and membre_id = m.id;
  if a.id is null then raise exception 'Clé introuvable.' using errcode = 'P0001'; end if;
  if a.type = 'oauth' then
    update public.inst_acces_ia set revoque_le = now() where membre_id = m.id and type = 'oauth' and client_id = a.client_id and revoque_le is null;
  else
    update public.inst_acces_ia set revoque_le = now() where id = a.id and revoque_le is null;
  end if;
  if not found then raise exception 'Clé introuvable.' using errcode = 'P0001'; end if;
  perform public._inst_journaliser(case when a.type = 'oauth' then 'application IA déconnectée' else 'clé IA révoquée' end, 'inst_delegation', m.delegation_id, '{}');
end $$;

/** OAuth : accord donné par le membre de délégation connecté (code 5 minutes, usage unique, PKCE S256). */
create or replace function public.oauth_autoriser_delegation(p_client_id text, p_redirect_uri text, p_code_challenge text, p_methode text,
                                                             p_actions boolean default false) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); v_code text;
begin
  if not exists (select 1 from public.oauth_clients where id = p_client_id and p_redirect_uri = any (redirect_uris)) then
    raise exception 'Application inconnue ou adresse de retour non enregistrée.' using errcode = 'P0001';
  end if;
  if coalesce(p_methode, '') <> 'S256' or coalesce(p_code_challenge, '') !~ '^[A-Za-z0-9_-]{43,128}$' then
    raise exception 'PKCE (S256) obligatoire.' using errcode = 'P0001';
  end if;
  if not (select actif from public.inst_delegations where id = m.delegation_id) then
    raise exception 'Compte de délégation inactif.' using errcode = '42501';
  end if;
  v_code := encode(extensions.gen_random_bytes(32), 'hex');
  delete from public.oauth_codes_delegations where expire_le < now();
  insert into public.oauth_codes_delegations (code_hash, client_id, membre_id, redirect_uri, code_challenge, actions, expire_le)
  values (encode(extensions.digest(v_code, 'sha256'), 'hex'), p_client_id, m.id, p_redirect_uri, p_code_challenge, coalesce(p_actions, false), now() + interval '5 minutes');
  perform public._inst_journaliser('application IA autorisée', 'inst_delegation', m.delegation_id,
    jsonb_build_object('application', (select nom from public.oauth_clients where id = p_client_id), 'actions', coalesce(p_actions, false)));
  return json_build_object('code', v_code);
end $$;

create or replace function public._oauth_emettre_delegation(p_membre uuid, p_client text, p_actions boolean) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare acces text := 'nxd_' || encode(extensions.gen_random_bytes(24), 'hex'); rafr text := 'nxk_' || encode(extensions.gen_random_bytes(24), 'hex');
        m public.inst_membres;
begin
  select * into m from public.inst_membres where id = p_membre;
  insert into public.inst_acces_ia (membre_id, delegation_id, type, client_id, libelle, acces_hash, apercu, expire_le, rafraichissement_hash,
                                    rafraichissement_expire_le, actions)
  values (m.id, m.delegation_id, 'oauth', p_client, left(coalesce((select nom from public.oauth_clients where id = p_client), ''), 80),
          encode(extensions.digest(acces, 'sha256'), 'hex'), 'OAuth', now() + interval '1 hour',
          encode(extensions.digest(rafr, 'sha256'), 'hex'), now() + interval '30 days', p_actions);
  return json_build_object('access_token', acces, 'token_type', 'Bearer', 'expires_in', 3600, 'refresh_token', rafr,
                           'scope', case when p_actions then 'delegation actions' else 'delegation' end);
end $$;
revoke execute on function public._oauth_emettre_delegation(uuid, text, boolean) from public, anon, authenticated;

create or replace function public._oauth_membre_actif(p_membre uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select m.actif and dl.actif from public.inst_membres m join public.inst_delegations dl on dl.id = m.delegation_id where m.id = p_membre), false)
$$;
revoke execute on function public._oauth_membre_actif(uuid) from public, anon, authenticated;

-- Échange du code : personnel (0008), parent (0048), enseignant indépendant (0052) ou membre de délégation
create or replace function public.oauth_echanger_code(p_code text, p_verifier text, p_client_id text, p_redirect_uri text)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare k record; kp record; ke record; kd record; h text := encode(extensions.digest(coalesce(p_code, ''), 'sha256'), 'hex');
begin
  delete from public.oauth_codes where code_hash = h returning * into k;
  if k.code_hash is not null then
    if k.expire_le < now() or k.client_id <> p_client_id or k.redirect_uri <> p_redirect_uri
       or public._b64url_sha256(coalesce(p_verifier, '')) <> k.code_challenge then
      return json_build_object('error', 'invalid_grant', 'error_description', 'Code invalide, expiré ou déjà utilisé.');
    end if;
    return public._oauth_emettre(k.etablissement_id, k.personnel_id, k.client_id, k.ecriture);
  end if;
  delete from public.oauth_codes_parents where code_hash = h returning * into kp;
  if kp.code_hash is not null then
    if kp.expire_le < now() or kp.client_id <> p_client_id or kp.redirect_uri <> p_redirect_uri
       or public._b64url_sha256(coalesce(p_verifier, '')) <> kp.code_challenge then
      return json_build_object('error', 'invalid_grant', 'error_description', 'Code invalide, expiré ou déjà utilisé.');
    end if;
    return public._oauth_emettre_parent(kp.etablissement_id, kp.eleve_id, kp.client_id);
  end if;
  delete from public.oauth_codes_delegations where code_hash = h returning * into kd;
  if kd.code_hash is not null then
    if kd.expire_le < now() or kd.client_id <> p_client_id or kd.redirect_uri <> p_redirect_uri
       or public._b64url_sha256(coalesce(p_verifier, '')) <> kd.code_challenge or not public._oauth_membre_actif(kd.membre_id) then
      return json_build_object('error', 'invalid_grant', 'error_description', 'Code invalide, expiré ou déjà utilisé.');
    end if;
    return public._oauth_emettre_delegation(kd.membre_id, kd.client_id, kd.actions);
  end if;
  delete from public.oauth_codes_enseignants where code_hash = h returning * into ke;
  if ke.code_hash is null or ke.expire_le < now() or ke.client_id <> p_client_id or ke.redirect_uri <> p_redirect_uri
     or public._b64url_sha256(coalesce(p_verifier, '')) <> ke.code_challenge then
    return json_build_object('error', 'invalid_grant', 'error_description', 'Code invalide, expiré ou déjà utilisé.');
  end if;
  return public._oauth_emettre_enseignant(ke.compte_id, ke.client_id);
end $$;

-- Rafraîchissement : délégation (« nxk_ »), puis comme avant (enseignant « nxf_ », parent « nxq_ », personnel)
do $$
begin
  if to_regprocedure('public._oauth_rafraichir_avant_delegations(text, text)') is null then
    alter function public.oauth_rafraichir(text, text) rename to _oauth_rafraichir_avant_delegations;
  end if;
end $$;
revoke execute on function public._oauth_rafraichir_avant_delegations(text, text) from public, anon, authenticated;

create or replace function public.oauth_rafraichir(p_refresh text, p_client_id text)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare ad public.inst_acces_ia; ancien public.inst_acces_ia; h text := encode(extensions.digest(coalesce(p_refresh, ''), 'sha256'), 'hex');
begin
  if coalesce(p_refresh, '') not like 'nxk_%' then return public._oauth_rafraichir_avant_delegations(p_refresh, p_client_id); end if;
  update public.inst_acces_ia set revoque_le = now()
   where type = 'oauth' and rafraichissement_hash = h and client_id = p_client_id and revoque_le is null and rafraichissement_expire_le > now()
  returning * into ad;
  if ad.id is null then
    select * into ancien from public.inst_acces_ia where type = 'oauth' and rafraichissement_hash = h and client_id = p_client_id;
    if ancien.id is not null then      -- jeton déjà utilisé : toute la lignée de cette application est révoquée
      update public.inst_acces_ia set revoque_le = now() where membre_id = ancien.membre_id and type = 'oauth' and client_id = ancien.client_id and revoque_le is null;
    end if;
    return json_build_object('error', 'invalid_grant', 'error_description', 'Jeton de rafraîchissement invalide ou révoqué.');
  end if;
  if not public._oauth_membre_actif(ad.membre_id) then
    return json_build_object('error', 'invalid_grant', 'error_description', 'Jeton de rafraîchissement invalide ou révoqué.');
  end if;
  return public._oauth_emettre_delegation(ad.membre_id, ad.client_id, ad.actions);
end $$;

revoke execute on function public.oauth_autoriser_delegation(text, text, text, text, boolean), public.inst_ia_creer_cle(text, boolean) from public, anon;
grant execute on function public.oauth_autoriser_delegation(text, text, text, text, boolean), public.inst_ia_creer_cle(text, boolean) to authenticated;
revoke execute on function public.oauth_echanger_code(text, text, text, text), public.oauth_rafraichir(text, text) from public;
grant execute on function public.oauth_echanger_code(text, text, text, text), public.oauth_rafraichir(text, text) to anon, authenticated;
