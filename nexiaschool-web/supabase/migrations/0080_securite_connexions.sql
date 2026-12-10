-- 0080 — Sécurité des connexions (audit, lot A).
-- 1. Espace parents : un code d'accès famille (8 caractères), propre à chaque élève, est désormais exigé en plus du nom et du
--    matricule. Le matricule figure sur les bulletins et les cartes : il ne suffit plus à ouvrir le dossier d'un enfant.
--    L'administration génère les codes (codes_parents_generer) et imprime une fiche par élève ; seul le hachage est conservé.
--    Les sessions parents déjà ouvertes restent valides jusqu'à leur expiration.
-- 2. Limites d'essais par adresse (en plus de la limite par compte) :
--    - parents : 5 échecs par élève et par adresse, 20 échecs par établissement et par adresse, 30 échecs par élève toutes adresses ;
--    - personnel : 5 échecs par compte et par adresse ; le blocage du compte lui-même n'intervient plus qu'après 30 échecs,
--      pour qu'une personne malveillante ne puisse plus bloquer un enseignant en tapant 5 faux codes ; 30 échecs par établissement
--      et par adresse.
--    Les compteurs s'effacent après une heure sans nouvel échec.
-- 3. Notes : une note d'une séquence verrouillée ne peut plus être déplacée vers une autre séquence (contrôle de la séquence d'origine).
-- Aucune donnée existante n'est modifiée ni supprimée.
--
-- Retour arrière : rejouer parent_connexion (0023), connexion_personnel (0003) et verifier_note (version précédente),
--   drop des fonctions codes_parents_*, _echec_fenetre, _bloque ; drop table public.codes_parents.

-- 1. Compteur d'échecs avec fenêtre d'une heure ------------------------------------------------------------------
create or replace function public._echec_fenetre(p_cle text, p_max int, p_minutes int) returns int
language plpgsql volatile set search_path = '' as $$
declare n int;
begin
  insert into public.tentatives as t (cle, echecs, maj) values (p_cle, 1, now())
  on conflict (cle) do update set echecs = case when t.maj < now() - interval '1 hour' then 1 else t.echecs + 1 end, maj = now()
  returning echecs into n;
  if n >= p_max then
    update public.tentatives set echecs = 0, bloque_jusqu_a = now() + make_interval(mins => p_minutes) where cle = p_cle;
  end if;
  return n;
end $$;

-- minutes de blocage restantes, la plus longue de plusieurs clés
create or replace function public._bloque(p_cles text[]) returns int
language sql stable set search_path = '' as $$
  select coalesce(max(ceil(extract(epoch from (t.bloque_jusqu_a - now())) / 60))::int, 0)
    from public.tentatives t where t.cle = any (p_cles) and t.bloque_jusqu_a > now()
$$;

revoke all on function public._echec_fenetre(text, int, int) from public, anon, authenticated;
revoke all on function public._bloque(text[]) from public, anon, authenticated;

-- 2. Codes d'accès famille ------------------------------------------------------------------------------------
create table if not exists public.codes_parents (
  eleve_id uuid primary key references public.eleves (id) on delete cascade,
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  code_hash text not null,
  cree_le timestamptz not null default now(),
  cree_par uuid
);
create index if not exists codes_parents_etab on public.codes_parents (etablissement_id);
alter table public.codes_parents enable row level security;   -- aucune politique : accès uniquement par les fonctions ci-dessous
revoke all on public.codes_parents from anon, authenticated;

-- État des codes des élèves inscrits cette année (sans jamais renvoyer un code)
create or replace function public.codes_parents_etat()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin();
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('eleve_id', e.id, 'cree_le', cp.cree_le)), '[]'::jsonb)
    from public.eleves e
    join public.inscriptions i on i.eleve_id = e.id
    join public.exercices x on x.id = i.exercice_id and x.actif
    left join public.codes_parents cp on cp.eleve_id = e.id
   where e.etablissement_id = v_etab);
end $$;

-- Génère les codes des élèves demandés. p_remplacer = false : seuls les élèves sans code en reçoivent un.
-- Les codes en clair ne sont renvoyés qu'une fois, pour l'impression des fiches.
create or replace function public.codes_parents_generer(p_eleves uuid[], p_remplacer boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); e record; code text; r jsonb := '[]'::jsonb;
begin
  if p_eleves is null or cardinality(p_eleves) = 0 then return r; end if;
  if cardinality(p_eleves) > 200 then raise exception '200 élèves au plus à la fois.' using errcode = 'P0001'; end if;
  for e in select el.id from public.eleves el
            where el.etablissement_id = v_etab and el.id = any (p_eleves)
              and (p_remplacer or not exists (select 1 from public.codes_parents cp where cp.eleve_id = el.id))
  loop
    code := public._generer_code(8);
    insert into public.codes_parents as cp (eleve_id, etablissement_id, code_hash, cree_le, cree_par)
    values (e.id, v_etab, public._hacher(code), now(), auth.uid())
    on conflict (eleve_id) do update set code_hash = excluded.code_hash, cree_le = now(), cree_par = auth.uid();
    -- un nouveau code ferme les sessions ouvertes avec l'ancien
    if p_remplacer then delete from public.sessions_parents where eleve_id = e.id; end if;
    r := r || jsonb_build_object('eleve_id', e.id, 'code', code);
  end loop;
  return r;
end $$;

revoke all on function public.codes_parents_etat() from public, anon;
revoke all on function public.codes_parents_generer(uuid[], boolean) from public, anon;
grant execute on function public.codes_parents_etat() to authenticated;
grant execute on function public.codes_parents_generer(uuid[], boolean) to authenticated;

-- 3. Connexion des parents : nom + matricule + code famille ------------------------------------------------------
drop function if exists public.parent_connexion(text, text, text);
create or replace function public.parent_connexion(p_jeton text, p_eleve text, p_matricule text, p_code text default null)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_etab uuid := public._etab_du_jeton(p_jeton);
  v_nom text := public._normaliser(p_eleve);
  v_mat text := upper(btrim(coalesce(p_matricule, '')));
  v_code text := lower(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  k_ip text; k_mat_ip text; k_mat text; v_el record; v_hash text; v_session text; attente int; n int;
begin
  if v_etab is null then return json_build_object('erreur', 'jeton'); end if;
  if v_mat = '' or v_nom = '' then return json_build_object('erreur', 'Indiquez le nom et le prénom de l''élève, puis son matricule.'); end if;
  if v_code = '' then return json_build_object('erreur', 'Indiquez le code d''accès famille remis par l''établissement.'); end if;
  k_ip := 'parent-ip:' || v_etab || ':' || public._ip();
  k_mat_ip := 'parent:' || v_etab || ':' || v_mat || ':' || public._ip();
  k_mat := 'parent:' || v_etab || ':' || v_mat;
  attente := public._bloque(array[k_ip, k_mat_ip, k_mat]);
  if attente > 0 then
    return json_build_object('erreur', format('Trop d''essais erronés : réessayez dans %s min.', attente));
  end if;
  select e.id, e.nom, e.prenom, c.libelle as classe into v_el
    from public.eleves e
    join public.inscriptions i on i.eleve_id = e.id
    join public.exercices x on x.id = i.exercice_id and x.actif
    join public.classes c on c.id = i.classe_id
   where e.etablissement_id = v_etab and upper(btrim(e.matricule)) = v_mat
     and (public._normaliser(e.nom || e.prenom) = v_nom or public._normaliser(e.prenom || e.nom) = v_nom)
   limit 1;
  select cp.code_hash into v_hash from public.codes_parents cp where cp.eleve_id = v_el.id;
  -- toujours une vérification bcrypt, pour que la durée de réponse ne révèle pas si l'élève existe
  if not public._verifier(v_code, coalesce(v_hash, public._hacher('leurre'))) or v_el.id is null or v_hash is null then
    perform public._echec_fenetre(k_ip, 20, 15);
    perform public._echec_fenetre(k_mat, 30, 15);
    n := public._echec_fenetre(k_mat_ip, 5, 15);
    if n >= 5 then
      return json_build_object('erreur', 'Accès refusé. Après 5 essais erronés, l''accès est bloqué pendant 15 min.');
    end if;
    return json_build_object('erreur', 'Accès refusé : vérifiez le nom, le prénom, le matricule et le code d''accès famille. '
                                       || 'Sans code, demandez-le à l''établissement.');
  end if;
  delete from public.tentatives where cle in (k_mat_ip, k_mat);
  v_session := 'nxp_' || encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.sessions_parents (jeton_hash, etablissement_id, eleve_id, expire_le)
  values (encode(extensions.digest(v_session, 'sha256'), 'hex'), v_etab, v_el.id, now() + interval '30 days');
  delete from public.sessions_parents where expire_le < now();
  delete from public.tentatives where maj < now() - interval '1 day' and (bloque_jusqu_a is null or bloque_jusqu_a < now());
  return json_build_object('jeton', v_session, 'eleve', btrim(upper(v_el.nom) || ' ' || v_el.prenom), 'classe', v_el.classe,
                           'etablissement', (select nom from public.etablissements where id = v_etab));
end $$;
revoke all on function public.parent_connexion(text, text, text, text) from public;
grant execute on function public.parent_connexion(text, text, text, text) to anon, authenticated;

-- 4. Connexion du personnel : limite par adresse, blocage du compte seulement après 30 échecs -------------------
create or replace function public.connexion_personnel(p_jeton text, p_personnel uuid, p_code text)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_etab uuid := public._etab_du_jeton(p_jeton);
  p record; secret text; attente int; n int; k_ip text; k_compte_ip text;
begin
  if v_etab is null then return json_build_object('erreur', 'jeton'); end if;
  k_ip := 'personnel-ip:' || v_etab || ':' || public._ip();
  k_compte_ip := 'personnel:' || coalesce(p_personnel::text, '') || ':' || public._ip();
  attente := public._bloque(array[k_ip, k_compte_ip]);
  if attente > 0 then
    return json_build_object('erreur', format('Trop de codes erronés : accès bloqué sur cet appareil pendant encore %s min. '
                                              'L''administration peut vous remettre un nouveau code.', attente));
  end if;
  select * into p from public.personnels where id = p_personnel and etablissement_id = v_etab and actif and not compte_google for update;
  if p.id is null then return json_build_object('erreur', 'Choisissez votre nom dans la liste.'); end if;
  if p.bloque_jusqu_a > now() then
    attente := ceil(extract(epoch from (p.bloque_jusqu_a - now())) / 60);
    return json_build_object('erreur', format('Trop de codes erronés : accès bloqué pendant encore %s min. '
                                              'L''administration peut vous remettre un nouveau code.', attente));
  end if;
  if not public._verifier(lower(btrim(coalesce(p_code, ''))), p.code_hash) then
    perform public._echec_fenetre(k_ip, 30, 15);
    n := public._echec_fenetre(k_compte_ip, 5, 15);
    -- blocage du compte pour toutes les adresses : seulement en cas d'attaque répartie (30 échecs)
    if p.echecs + 1 >= 30 then
      update public.personnels set echecs = 0, bloque_jusqu_a = now() + interval '15 minutes' where id = p.id;
    else
      update public.personnels set echecs = echecs + 1 where id = p.id;
    end if;
    if n >= 5 then
      return json_build_object('erreur', 'Code incorrect. Après 5 essais erronés, l''accès est bloqué pendant 15 min sur cet appareil.');
    end if;
    return json_build_object('erreur', format('Code incorrect. Encore %s essai(s) avant blocage temporaire.', 5 - n));
  end if;
  delete from public.tentatives where cle = k_compte_ip;
  secret := encode(extensions.gen_random_bytes(24), 'hex');
  update auth.users set encrypted_password = public._hacher(secret), updated_at = now() where id = p.id;
  update public.personnels set echecs = 0, bloque_jusqu_a = null, derniere_connexion = now() where id = p.id;
  return json_build_object('email', 'p-' || p.id::text || '@personnel.nexiaschool.invalid', 'secret', secret);
end $$;

-- 5. Notes : la séquence d'origine d'une note déplacée doit aussi être ouverte -----------------------------------
create or replace function public.verifier_note() returns trigger
language plpgsql security definer set search_path = '' as $$
declare a record; i record; s record;
begin
  if tg_op in ('DELETE', 'UPDATE') then
    select verrouillee into s from public.sequences where id = old.sequence_id;
    if s.verrouillee then raise exception 'Opération refusée : la séquence est verrouillée.' using errcode = 'P0001'; end if;
    if tg_op = 'DELETE' then return old; end if;
  end if;
  select exercice_id, classe_id into a from public.attributions where id = new.attribution_id;
  select exercice_id, classe_id into i from public.inscriptions where id = new.inscription_id;
  select exercice_id, verrouillee into s from public.sequences where id = new.sequence_id;
  if a.classe_id is distinct from i.classe_id or a.exercice_id is distinct from i.exercice_id
     or a.exercice_id is distinct from s.exercice_id then
    raise exception 'Note incohérente (classe, élève ou séquence).' using errcode = 'P0001';
  end if;
  if s.verrouillee then raise exception 'Opération refusée : la séquence est verrouillée.' using errcode = 'P0001'; end if;
  new.maj := now();
  new.saisi_par := auth.uid();
  return new;
end $$;
