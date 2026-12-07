-- Campagnes : prérogative des délégations (et des établissements pour leurs campagnes internes), plus de la Console.
-- 1. La Console ne crée ni ne modifie plus aucune campagne (console_inst_campagne refuse toujours).
-- 2. Les campagnes nationales existantes restent en lecture seule, sans effet : elles ne servent plus de campagne par défaut
--    et ne bloquent plus la création d'une campagne par une délégation. Elles restent visibles seulement là où des fiches
--    y sont rattachées (historique).
-- 3. La DRES fixe elle-même la campagne de sa synthèse régionale (niveau « region », limitée à sa région), en plus de celles
--    des synthèses départementales de sa région. La DDES fixe celles des établissements de son département.
-- Les campagnes internes des établissements (fs_campagnes, Paramètres → Fiches statistiques) sont inchangées.

-- 0. Une campagne de synthèse régionale est rattachée à sa région
alter table public.inst_campagnes drop constraint if exists inst_campagnes_perimetre_check;
alter table public.inst_campagnes add constraint inst_campagnes_perimetre_check
  check ((departement_id is null or niveau = 'etablissement') and (region_id is null or niveau in ('departement', 'region')));

-- 1. Une campagne s'applique à un périmètre si elle lui est propre ; une campagne nationale seulement si des fiches de ce périmètre y sont rattachées.
create or replace function public._inst_campagne_applicable(c public.inst_campagnes, p_departement uuid, p_region uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(case
    when c.id is null then false
    when c.departement_id is null and c.region_id is null then
      case c.niveau
        when 'etablissement' then exists (select 1 from public.inst_fiches f left join public.etablissements e on e.id = f.etablissement_id
                                           where f.campagne_id = c.id and coalesce(f.departement_id, e.departement_id) = p_departement)
        else exists (select 1 from public.inst_fiches f left join public.inst_delegations d on d.id = f.delegation_id
                      where f.campagne_id = c.id and coalesce(f.region_id, d.region_id) = p_region) end
    when c.niveau = 'etablissement' then c.departement_id = p_departement
    else c.region_id = p_region end, false)
$$;

-- 2. Niveaux de campagne fixés par une délégation
create or replace function public._inst_niveaux_geres(dl public.inst_delegations) returns text[]
language sql immutable set search_path = '' as $$
  select case dl.niveau when 'departement' then array['etablissement'] when 'region' then array['departement', 'region'] end
$$;

create or replace function public._hist_inst_campagne_enregistrer(p jsonb) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); dl public.inst_delegations; v_niv text; c public.inst_campagnes; v_avant public.inst_campagnes;
        v_id uuid := nullif(p ->> 'id', '')::uuid; v_dep uuid; v_reg uuid;
begin
  if m.role <> 'titulaire' then raise exception 'Seul le titulaire de la délégation fixe le calendrier des campagnes.' using errcode = '42501'; end if;
  select * into dl from public.inst_delegations where id = m.delegation_id;
  if public._inst_niveaux_geres(dl) is null then raise exception 'Niveau de délégation inconnu.' using errcode = 'P0001'; end if;
  if v_id is not null then
    select * into v_avant from public.inst_campagnes where id = v_id and delegation_id = dl.id;
    if v_avant.id is null or not (v_avant.niveau = any (public._inst_niveaux_geres(dl))) then
      raise exception 'Cette campagne n''a pas été créée par votre délégation : elle ne peut pas être modifiée ici.' using errcode = '42501';
    end if;
    v_niv := v_avant.niveau;
  else
    -- la DRES choisit : synthèses départementales (par défaut) ou sa propre synthèse régionale ; la DDES : fiches des établissements
    v_niv := coalesce(nullif(p ->> 'niveau', ''), public._inst_niveau_gere(dl));
    if not (v_niv = any (public._inst_niveaux_geres(dl))) then
      raise exception 'Votre délégation ne fixe pas ce niveau de campagne.' using errcode = '42501';
    end if;
  end if;
  v_dep := case when v_niv = 'etablissement' then dl.departement_id end;
  v_reg := case when v_niv in ('departement', 'region') then dl.region_id end;
  if v_avant.id is not null then
    c := public._inst_campagne_ecrire(p || jsonb_build_object('niveau', v_niv, 'type', v_avant.type, 'exercice', v_avant.exercice_libelle, 'periode', v_avant.periode,
                                        'ouvert', coalesce(p -> 'ouvert', to_jsonb(v_avant.ouvert))), v_dep, v_reg, dl.id);
  else
    c := public._inst_campagne_ecrire(p || jsonb_build_object('niveau', v_niv), v_dep, v_reg, dl.id);
  end if;
  if v_avant.id is null or v_avant.ouverture <> c.ouverture or public._inst_echeance(v_avant) <> public._inst_echeance(c) or v_avant.ouvert <> c.ouvert then
    perform public._inst_campagne_annoncer(c, v_avant.id is null, dl.nom);
  end if;
  perform public._inst_journaliser(case when v_avant.id is null then 'campagne créée' else 'campagne modifiée' end, 'inst_campagne', c.id, p);
  return c.id;
end $$;

create or replace function public.inst_campagnes_gerer() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); dl public.inst_delegations; v_niv text; v_nivs text[];
begin
  select * into dl from public.inst_delegations where id = m.delegation_id;
  v_niv := public._inst_niveau_gere(dl);
  v_nivs := public._inst_niveaux_geres(dl);
  return jsonb_build_object(
    'niveau', v_niv, 'niveaux', to_jsonb(coalesce(v_nivs, '{}')), 'peut_modifier', m.role = 'titulaire',
    'campagnes', (select coalesce(jsonb_agg(public._inst_campagne_json(c) || jsonb_build_object(
                     'modifiable', c.delegation_id = dl.id,
                     'fiches_publiees', (select count(*) from public.inst_fiches f where f.campagne_id = c.id and f.version_courante > 0))
                   order by c.exercice_libelle desc, c.periode desc), '[]'::jsonb)
                  from public.inst_campagnes c where c.niveau = any (v_nivs) and public._inst_campagne_applicable(c, dl.departement_id, dl.region_id)),
    'parametres', (select jsonb_build_object('inclure_digitalise', inclure_digitalise, 'formules_validees', formules_validees) from public.inst_parametres where id = 1),
    'annees', (select coalesce(jsonb_agg(distinct x.libelle order by x.libelle desc), '[]'::jsonb) from public.exercices x
                where x.libelle ~ '^[0-9]{4}-[0-9]{4}$' and exists (select 1 from public.etablissements e where e.id = x.etablissement_id
                  and (e.departement_id = dl.departement_id or e.departement_id in (select id from public.inst_departements where region_id = dl.region_id)))),
    'destinataires', case when v_niv = 'etablissement'
                       then (select count(*) from public.etablissements e where e.departement_id = dl.departement_id and e.rattachement_statut in ('declare', 'verifie'))
                       else (select count(*) from public.inst_delegations d where d.niveau = 'departement' and d.actif and d.region_id = dl.region_id) end);
end $$;

-- 3. La Console ne fixe plus de campagne
create or replace function public.console_inst_campagne(p jsonb) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform public._exiger_proprietaire();
  raise exception 'Les campagnes sont fixées par les délégations départementales et régionales (et par les établissements pour leurs campagnes internes), plus par la Console.'
    using errcode = '42501';
end $$;

revoke execute on function public._inst_niveaux_geres(public.inst_delegations) from public, anon, authenticated;

-- 4. Anciennes campagnes nationales : définitivement fermées (lecture seule ; aucune nouvelle fiche ni publication)
update public.inst_campagnes set ouvert = false where departement_id is null and region_id is null and ouvert;
