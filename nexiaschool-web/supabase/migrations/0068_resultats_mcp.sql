-- 0068 — Résultats automatiques (lot 4) : outil MCP « resultats_scolaires » des délégations (lecture seule).
--
-- api_institution (clés nxd_…) reçoit un outil qui ne dépend d'aucune campagne : il renvoie les résultats trimestriels ou
-- d'évaluation régionale calculés automatiquement (res_delegation, mêmes règles et même périmètre que l'écran).
-- Catégorie requise : « indicateurs » ; le détail par classe d'un établissement exige en plus « detail_lignes ».
-- Les autres outils sont inchangés : l'ancienne fonction devient _api_institution_fiches, appelée telle quelle.

do $$ begin
  if not exists (select 1 from pg_proc where proname = '_api_institution_fiches' and pronamespace = 'public'::regnamespace) then
    alter function public.api_institution(text, text, jsonb) rename to _api_institution_fiches;
  end if;
end $$;
revoke execute on function public._api_institution_fiches(text, text, jsonb) from public, anon, authenticated;

create or replace function public.api_institution(p_cle text, p_outil text, p_args jsonb default '{}') returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare a public.inst_acces_ia; m public.inst_membres; dl public.inst_delegations; v_cat text[]; v_res jsonb; v_f jsonb := '{}'; v_per jsonb;
        v_id text; v_type text; v_periode text;
begin
  if p_outil is distinct from 'resultats_scolaires' then return public._api_institution_fiches(p_cle, p_outil, p_args); end if;
  if p_cle is null or p_cle !~ '^nxd_[0-9a-f]{48}$' then raise exception 'Clé invalide.' using errcode = '42501'; end if;
  select * into a from public.inst_acces_ia where acces_hash = encode(extensions.digest(p_cle, 'sha256'), 'hex');
  if a.id is null or a.revoque_le is not null or a.expire_le < now() then raise exception 'Clé invalide, expirée ou révoquée.' using errcode = '42501'; end if;
  select * into m from public.inst_membres where id = a.membre_id;
  select * into dl from public.inst_delegations where id = a.delegation_id;
  if not m.actif or not dl.actif or m.delegation_id <> dl.id then raise exception 'Compte de délégation inactif.' using errcode = '42501'; end if;
  if (select count(*) from public.inst_journal where objet = 'mcp' and objet_id = dl.id and le > now() - interval '1 hour') >= 300 then
    raise exception 'Trop de requêtes : réessayez dans une heure.' using errcode = 'P0001';
  end if;
  v_cat := dl.ia_categories;
  if not ('indicateurs' = any (v_cat)) then raise exception 'Catégorie « indicateurs » non autorisée pour cette délégation.' using errcode = '42501'; end if;
  update public.inst_acces_ia set dernier_usage = now() where id = a.id;

  v_type := case when p_args ->> 'type' in ('regional', 'regionale') then 'regional' else 'trimestriel' end;
  v_periode := nullif(lower(btrim(coalesce(p_args ->> 'periode', ''))), '');
  v_periode := case when v_periode in ('annee', 'année', 'a') then 'a' when v_periode ~ '^[1-6]$' then 's' || v_periode else v_periode end;
  -- Département et établissement désignés par leur nom, résolus dans le périmètre de la délégation (jamais d'identifiant reçu)
  v_per := public._res_perimetre(dl.id, '{}');
  if nullif(p_args ->> 'departement', '') is not null then
    select x ->> 'departement_id' into v_id from jsonb_array_elements(v_per) x
     where public._normaliser(x ->> 'departement') like '%' || public._normaliser(p_args ->> 'departement') || '%' limit 1;
    if v_id is null then raise exception 'Aucun département de votre périmètre ne correspond à « % ».', p_args ->> 'departement' using errcode = 'P0001'; end if;
    v_f := v_f || jsonb_build_object('departement_id', v_id);
  end if;
  if nullif(p_args ->> 'etablissement', '') is not null then
    select x ->> 'id' into v_id from jsonb_array_elements(v_per) x
     where public._normaliser(x ->> 'nom') like '%' || public._normaliser(p_args ->> 'etablissement') || '%' order by length(x ->> 'nom') limit 1;
    if v_id is null then raise exception 'Aucun établissement vérifié de votre périmètre ne correspond à « % ».', p_args ->> 'etablissement' using errcode = 'P0001'; end if;
    v_f := v_f || jsonb_build_object('etablissement_id', v_id);
  end if;
  if nullif(p_args ->> 'niveau', '') is not null then v_f := v_f || jsonb_build_object('niveau', p_args ->> 'niveau'); end if;
  if nullif(p_args ->> 'matiere', '') is not null then v_f := v_f || jsonb_build_object('matiere', p_args ->> 'matiere'); end if;
  if coalesce((p_args ->> 'classes_examen')::boolean, false) then v_f := v_f || '{"examen": true}'; end if;

  perform set_config('request.jwt.claim.sub', m.user_id::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', m.user_id::text, 'role', 'authenticated')::text, true);
  v_res := public.res_delegation(nullif(p_args ->> 'annee_scolaire', ''), v_type, v_periode, v_f, coalesce((p_args ->> 'inclure_provisoires')::boolean, false));
  -- Réponse compacte : pas d'identifiants internes ; détail par classe seulement si la catégorie est autorisée
  v_res := v_res - 'etablissements_perimetre' - 'departements_perimetre' - 'filtres'
    || jsonb_build_object('etablissements', (select coalesce(jsonb_agg(e - 'id' - 'departement_id'
            - case when 'detail_lignes' = any (v_cat) then '' else 'lignes' end), '[]'::jsonb) from jsonb_array_elements(v_res -> 'etablissements') e),
       'departements', case when jsonb_typeof(v_res -> 'departements') = 'array'
                            then (select coalesce(jsonb_agg(d - 'id'), '[]'::jsonb) from jsonb_array_elements(v_res -> 'departements') d) end);
  if 'detail_lignes' = any (v_cat) then
    v_res := jsonb_set(v_res, '{etablissements}', (select coalesce(jsonb_agg(case when e ? 'lignes' then jsonb_set(e, '{lignes}',
               (select coalesce(jsonb_agg(l - 'classe_id' - 'section_id' - 'matiere_id' - 'etablissement_id' - 'departement_id'), '[]'::jsonb)
                  from jsonb_array_elements(e -> 'lignes') l)) else e end), '[]'::jsonb) from jsonb_array_elements(v_res -> 'etablissements') e));
  end if;
  insert into public.inst_journal (auteur, action, objet, objet_id, details) values (m.user_id, 'appel MCP', 'mcp', dl.id,
    jsonb_build_object('outil', p_outil, 'type', v_type, 'periode', v_res ->> 'periode'));
  return jsonb_build_object('perimetre', dl.nom, 'periode', upper(coalesce(v_res ->> 'periode', '')) || ' ' || coalesce(v_res ->> 'exercice', ''),
    'type', v_type, 'nb_etablissements_comptes', v_res -> 'compteurs' -> 'comptes', 'provisoires_inclus', v_res -> 'provisoires_inclus',
    'lecture_seule', true, 'donnees', v_res);
end $$;
revoke execute on function public.api_institution(text, text, jsonb) from public, authenticated;
grant execute on function public.api_institution(text, text, jsonb) to anon;
