-- 0067 — Résultats automatiques (lot 2) : consultation par l'établissement et par les délégations.
--
-- Établissement (administration) : résultats en direct (provisoires tant que la période n'est pas close), statut officiel
--   de chaque période, détail par classe, niveau, classes d'examen, matière (évaluations régionales), courbe et historique
--   des versions.
-- Délégations : DDES (établissements rattachés et vérifiés de son département) et DRES (toute la région, par département).
--   Seules les versions officielles entrent dans les agrégats, sauf demande explicite (p_provisoires) ; chaque établissement
--   est présenté avec son statut (officiel, réouvert pour correction, provisoire, indisponible). Aucune donnée d'élève :
--   uniquement des effectifs agrégés par classe.
-- Les taux sont toujours pondérés par les effectifs (somme des admis / somme des élèves classés), jamais des moyennes de taux.
-- Tout identifiant reçu est revérifié côté serveur : un établissement hors du périmètre de la délégation est ignoré.

-- ---------------------------------------------------------------------------------------------------------
-- 1. Outils
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._res_taux(n numeric, d numeric) returns numeric
language sql immutable set search_path = '' as $$ select case when d > 0 then round(100 * n / d, 2) end $$;

/** Ordre d'affichage des niveaux (6e → Terminale, Form 1 → Upper Sixth), les autres ensuite. */
create or replace function public._res_ordre_niveau(p_niveau text) returns int
language sql immutable set search_path = '' as $$
  select case when n ~ '^(6|sixieme)' then 1 when n ~ '^(5|cinquieme)' then 2 when n ~ '^(4|quatrieme)' then 3
              when n ~ '^(3|troisieme)' then 4 when n ~ '^(2|seconde)' then 5 when n ~ '^(1|premiere)' then 6
              when n ~ '^(tle|term)' then 7 when n ~ '^form([1-5])' then 10 + substring(n from '^form([1-5])')::int
              when n ~ '^(lower)' then 16 when n ~ '^(upper)' then 17 else 50 end
    from (select public._normaliser(p_niveau) n) x
$$;

/** Agrégat pondéré de lignes trimestrielles (une ligne = une classe). */
create or replace function public._res_agreger_trim(p jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('classes', count(*), 'inscrits', coalesce(sum(inscrits), 0), 'concernes', coalesce(sum(concernes), 0),
           'valides', coalesce(sum(valides), 0), 'valides_f', coalesce(sum(valides_f), 0), 'valides_g', coalesce(sum(valides_g), 0),
           'admis', coalesce(sum(admis), 0), 'admis_f', coalesce(sum(admis_f), 0), 'admis_g', coalesce(sum(admis_g), 0),
           'incomplets', coalesce(sum(incomplets), 0), 'non_classes', coalesce(sum(non_classes), 0),
           'taux', public._res_taux(sum(admis), sum(valides)), 'taux_f', public._res_taux(sum(admis_f), sum(valides_f)),
           'taux_g', public._res_taux(sum(admis_g), sum(valides_g)),
           'moyenne', case when sum(valides) > 0 then round(sum(somme_moyennes) / sum(valides), 2) end)
    from jsonb_to_recordset(coalesce(p, '[]'::jsonb)) as r(inscrits int, concernes int, valides int, valides_f int, valides_g int,
           admis int, admis_f int, admis_g int, incomplets int, non_classes int, somme_moyennes numeric)
$$;

/** Agrégat pondéré de lignes d'évaluation régionale (une ligne = une classe × une matière). */
create or replace function public._res_agreger_reg(p jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('nb_lignes', count(*), 'effectif', coalesce(sum(effectif), 0),
           'pres', coalesce(sum(pres), 0), 'pres_f', coalesce(sum(pres_f), 0), 'pres_g', coalesce(sum(pres_g), 0),
           'abs', coalesce(sum(abs), 0), 'abs_f', coalesce(sum(abs_f), 0), 'abs_g', coalesce(sum(abs_g), 0),
           'moy', coalesce(sum(moy), 0), 'moy_f', coalesce(sum(moy_f), 0), 'moy_g', coalesce(sum(moy_g), 0),
           'taux', public._res_taux(sum(moy), sum(pres)), 'taux_f', public._res_taux(sum(moy_f), sum(pres_f)),
           'taux_g', public._res_taux(sum(moy_g), sum(pres_g)), 'taux_presence', public._res_taux(sum(pres), sum(effectif)),
           'moyenne', case when sum(pres) > 0 then round(sum(somme_notes) / sum(pres), 2) end)
    from jsonb_to_recordset(coalesce(p, '[]'::jsonb)) as r(effectif int, pres int, pres_f int, pres_g int, abs int, abs_f int, abs_g int,
           moy int, moy_f int, moy_g int, somme_notes numeric)
$$;

create or replace function public._res_agreger(p_type text, p jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select case when p_type = 'regional' then public._res_agreger_reg(p) else public._res_agreger_trim(p) end
$$;

/** Périodes proposées : T1, T2, T3, année ; ou les séquences régionales de l'établissement (s2, s4, s6 par défaut). */
create or replace function public._res_periodes(p_type text, p_etab uuid) returns text[]
language sql stable security definer set search_path = '' as $$
  select case when p_type = 'regional' then array(select 's' || s from unnest(public._res_sequences_regionales(p_etab)) s order by s)
              else array['t1', 't2', 't3', 'a'] end
$$;

/** Statut d'une période : officiel, reouvert (version officielle, période déverrouillée pour correction), provisoire, indisponible. */
create or replace function public._res_statut(p_etab uuid, p_exercice uuid, p_type text, p_periode text, p_donnees boolean) returns text
language sql stable security definer set search_path = '' as $$
  select case when v then case when close then 'officiel' else 'reouvert' end when p_donnees then 'provisoire' else 'indisponible' end
    from (select exists (select 1 from public.res_versions where etablissement_id = p_etab and exercice_id = p_exercice and type = p_type and periode = p_periode) v,
                 case when p_type = 'regional'
                      then coalesce((select verrouillee from public.sequences where exercice_id = p_exercice and numero = substr(p_periode, 2)::smallint), false)
                      else p_periode = any (public._res_periodes_closes(p_exercice)) end close) x
$$;

/**
 * Résultats d'un établissement pour une période : { statut, version, finalise_le, seuil, source, lignes }.
 * p_direct : données en direct (vue de l'établissement) ; sinon dernière version officielle si elle existe (délégations).
 */
create or replace function public._res_lignes(p_etab uuid, p_exercice text, p_type text, p_periode text, p_direct boolean) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_x uuid; v public.res_versions; v_inst jsonb; v_statut text;
begin
  select id into v_x from public.exercices where etablissement_id = p_etab and libelle = p_exercice;
  if v_x is null then return jsonb_build_object('statut', 'indisponible', 'lignes', '[]'::jsonb); end if;
  select * into v from public.res_versions where etablissement_id = p_etab and exercice_id = v_x and type = p_type and periode = p_periode
   order by version desc limit 1;
  if v.id is not null and not p_direct then
    return jsonb_build_object('statut', public._res_statut(p_etab, v_x, p_type, p_periode, true), 'version', v.version, 'finalise_le', v.finalise_le,
      'seuil', v.donnees -> 'seuil', 'source', 'officiel', 'lignes', v.donnees -> 'lignes');
  end if;
  perform public._res_rafraichir(p_etab, v_x);
  v_inst := public._res_instantane(p_etab, v_x, p_type, p_periode);
  if p_type = 'trimestriel' then        -- une classe sans aucun élève concerné ne donne pas de résultat
    v_inst := jsonb_set(v_inst, '{lignes}', coalesce((select jsonb_agg(l) from jsonb_array_elements(v_inst -> 'lignes') l where (l ->> 'concernes')::int > 0), '[]'::jsonb));
  end if;
  v_statut := public._res_statut(p_etab, v_x, p_type, p_periode, jsonb_array_length(v_inst -> 'lignes') > 0);
  return jsonb_build_object('statut', v_statut, 'version', v.version, 'finalise_le', v.finalise_le, 'seuil', v_inst -> 'seuil', 'source', 'direct',
    'lignes', v_inst -> 'lignes');
end $$;

/** Filtre de lignes : niveau, classes d'examen seulement, matière (comparaisons sans accents ni casse). */
create or replace function public._res_filtrer(p_lignes jsonb, p_filtres jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(l), '[]'::jsonb) from jsonb_array_elements(coalesce(p_lignes, '[]'::jsonb)) l
   where (coalesce(p_filtres ->> 'niveau', '') = '' or public._normaliser(l ->> 'niveau') = public._normaliser(p_filtres ->> 'niveau'))
     and (p_filtres ->> 'examen' is null or not (p_filtres ->> 'examen')::boolean or coalesce((l ->> 'examen')::boolean, true))
     and (coalesce(p_filtres ->> 'matiere', '') = '' or public._normaliser(l ->> 'matiere') = public._normaliser(p_filtres ->> 'matiere'))
$$;

/** Regroupement : par niveau (ordre scolaire) ou par matière (ordre alphabétique), chaque groupe agrégé et pondéré. */
create or replace function public._res_grouper(p_type text, p_lignes jsonb, p_cle text) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(p_cle, g.libelle) || public._res_agreger(p_type, g.lignes) order by g.ordre, g.libelle), '[]'::jsonb)
    from (select min(l ->> p_cle) libelle, jsonb_agg(l) lignes,
                 case when p_cle = 'niveau' then public._res_ordre_niveau(min(l ->> p_cle)) else 0 end ordre
            from jsonb_array_elements(coalesce(p_lignes, '[]'::jsonb)) l group by public._normaliser(l ->> p_cle)) g
$$;

-- ---------------------------------------------------------------------------------------------------------
-- 2. Vue agrégée commune (établissement seul, département, région)
-- ---------------------------------------------------------------------------------------------------------
/**
 * p_etabs : [{ id, nom, departement_id, departement }] (périmètre déjà contrôlé).
 * Renvoie total, compteurs de statuts, établissements, départements, niveaux, classes d'examen, matières, seuils.
 */
create or replace function public._res_vue(p_etabs jsonb, p_exercice text, p_type text, p_periode text, p_filtres jsonb,
                                           p_provisoires boolean, p_direct boolean, p_detail boolean) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare e record; r jsonb; v_lf jsonb; v_compte boolean; v_tout jsonb := '[]'; v_etabs jsonb := '[]'; v_seuils numeric[] := '{}';
        v_lignes_etab jsonb;
begin
  for e in select * from jsonb_to_recordset(p_etabs) as x(id uuid, nom text, departement_id uuid, departement text) order by x.nom loop
    r := public._res_lignes(e.id, p_exercice, p_type, p_periode, p_direct);
    v_lf := public._res_filtrer(r -> 'lignes', p_filtres);
    v_compte := r ->> 'statut' in ('officiel', 'reouvert') or (r ->> 'statut' = 'provisoire' and (p_provisoires or p_direct));
    if v_compte and jsonb_array_length(v_lf) > 0 then
      v_tout := v_tout || (select coalesce(jsonb_agg(l || jsonb_build_object('etablissement_id', e.id, 'departement_id', e.departement_id)), '[]'::jsonb)
                             from jsonb_array_elements(v_lf) l);
      if r ? 'seuil' and r ->> 'seuil' is not null then v_seuils := v_seuils || (r ->> 'seuil')::numeric; end if;
    end if;
    v_etabs := v_etabs || jsonb_build_array(jsonb_build_object('id', e.id, 'nom', e.nom, 'departement_id', e.departement_id, 'departement', e.departement,
        'statut', r ->> 'statut', 'version', r -> 'version', 'finalise_le', r -> 'finalise_le', 'corrige', coalesce((r ->> 'version')::int, 0) > 1,
        'seuil', r -> 'seuil', 'compte', v_compte and jsonb_array_length(v_lf) > 0)
      || public._res_agreger(p_type, v_lf)
      || case when p_detail then jsonb_build_object('lignes', v_lf) else '{}'::jsonb end);
  end loop;
  return jsonb_build_object(
    'total', public._res_agreger(p_type, v_tout),
    'compteurs', jsonb_build_object('etablissements', jsonb_array_length(v_etabs),
       'officiels', (select count(*) from jsonb_array_elements(v_etabs) x where x ->> 'statut' in ('officiel', 'reouvert')),
       'reouverts', (select count(*) from jsonb_array_elements(v_etabs) x where x ->> 'statut' = 'reouvert'),
       'corriges', (select count(*) from jsonb_array_elements(v_etabs) x where (x ->> 'corrige')::boolean),
       'provisoires', (select count(*) from jsonb_array_elements(v_etabs) x where x ->> 'statut' = 'provisoire'),
       'indisponibles', (select count(*) from jsonb_array_elements(v_etabs) x where x ->> 'statut' = 'indisponible'),
       'comptes', (select count(*) from jsonb_array_elements(v_etabs) x where (x ->> 'compte')::boolean)),
    'etablissements', v_etabs,
    'departements', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'nom', d.nom, 'etablissements', d.n, 'comptes', d.c)
                        || public._res_agreger(p_type, (select coalesce(jsonb_agg(l), '[]'::jsonb) from jsonb_array_elements(v_tout) l where (l ->> 'departement_id')::uuid = d.id))
                        order by d.nom), '[]'::jsonb)
                       from (select (x ->> 'departement_id')::uuid id, min(x ->> 'departement') nom, count(*) n, count(*) filter (where (x ->> 'compte')::boolean) c
                               from jsonb_array_elements(v_etabs) x where x ->> 'departement_id' is not null group by 1) d),
    'niveaux', public._res_grouper(p_type, v_tout, 'niveau'),
    'examens', case when p_type = 'trimestriel'
                    then public._res_agreger(p_type, (select coalesce(jsonb_agg(l), '[]'::jsonb) from jsonb_array_elements(v_tout) l where (l ->> 'examen')::boolean)) end,
    'niveaux_examen', case when p_type = 'trimestriel'
                    then public._res_grouper(p_type, (select coalesce(jsonb_agg(l), '[]'::jsonb) from jsonb_array_elements(v_tout) l where (l ->> 'examen')::boolean), 'niveau') end,
    'matieres', case when p_type = 'regional' then public._res_grouper(p_type, v_tout, 'matiere') end,
    'seuils', (select coalesce(jsonb_agg(distinct s), '[]'::jsonb) from unnest(v_seuils) s));
end $$;

/** Courbe : total et taux de chaque période du type (mêmes règles d'inclusion que la vue). */
create or replace function public._res_courbe(p_etabs jsonb, p_exercice text, p_type text, p_periodes text[], p_filtres jsonb,
                                              p_provisoires boolean, p_direct boolean) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare p text; v jsonb; v_c jsonb := '[]';
begin
  foreach p in array p_periodes loop
    v := public._res_vue(p_etabs, p_exercice, p_type, p, p_filtres, p_provisoires, p_direct, false);
    v_c := v_c || jsonb_build_array(jsonb_build_object('periode', p, 'compteurs', v -> 'compteurs') || (v -> 'total'));
  end loop;
  return v_c;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 3. Établissement
-- ---------------------------------------------------------------------------------------------------------
/**
 * Résultats de l'établissement : p_type 'trimestriel' (t1, t2, t3, a) ou 'regional' (séquences régionales).
 * Exercice par défaut : l'année active ; période par défaut : la dernière ayant des résultats.
 */
create or replace function public.res_etablissement(p_exercice uuid default null, p_type text default 'trimestriel', p_periode text default null,
                                                    p_filtres jsonb default '{}') returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); x public.exercices; v_etabs jsonb; v_per text[]; v_p text; v_vue jsonb; v_statuts jsonb;
begin
  if p_type not in ('trimestriel', 'regional') then raise exception 'Type de résultats inconnu.' using errcode = '22023'; end if;
  select * into x from public.exercices where etablissement_id = v_etab and (id = p_exercice or (p_exercice is null and actif));
  if x.id is null then select * into x from public.exercices where etablissement_id = v_etab order by libelle desc limit 1; end if;
  if x.id is null then return jsonb_build_object('exercices', '[]'::jsonb, 'periodes', '[]'::jsonb); end if;
  perform public._res_rafraichir(v_etab, x.id);
  v_per := public._res_periodes(p_type, v_etab);
  select coalesce(jsonb_agg(jsonb_build_object('periode', p, 'statut', public._res_statut(v_etab, x.id, p_type, p,
             case when p_type = 'regional' then exists (select 1 from public.res_regionales where exercice_id = x.id and sequence = substr(p, 2)::smallint)
                  else exists (select 1 from public.res_classes where exercice_id = x.id and periode = p and concernes > 0) end),
             'versions', (select count(*) from public.res_versions where etablissement_id = v_etab and exercice_id = x.id and type = p_type and periode = p))
           order by o), '[]'::jsonb)
    into v_statuts from unnest(v_per) with ordinality u(p, o);
  if p_periode is not null and not (p_periode = any (v_per)) then raise exception 'Période inconnue.' using errcode = '22023'; end if;
  v_p := coalesce(p_periode, (select s ->> 'periode' from jsonb_array_elements(v_statuts) with ordinality t(s, o)
                               where s ->> 'statut' <> 'indisponible' and s ->> 'periode' <> 'a' order by o desc limit 1), v_per[1]);
  select jsonb_build_array(jsonb_build_object('id', e.id, 'nom', e.nom, 'departement_id', e.departement_id, 'departement', d.nom)) into v_etabs
    from public.etablissements e left join public.inst_departements d on d.id = e.departement_id where e.id = v_etab;
  v_vue := public._res_vue(v_etabs, x.libelle, p_type, v_p, p_filtres, true, true, true);
  return jsonb_build_object('exercice', jsonb_build_object('id', x.id, 'libelle', x.libelle),
      'exercices', (select jsonb_agg(jsonb_build_object('id', id, 'libelle', libelle, 'actif', actif) order by libelle desc) from public.exercices where etablissement_id = v_etab),
      'type', p_type, 'periode', v_p, 'periodes', v_statuts, 'filtres', p_filtres,
      'reglages', jsonb_build_object('exclure_incomplets', coalesce((select exclure_incomplets from public.res_reglages where etablissement_id = v_etab), false),
                                     'seuil', public._res_seuil(v_etab), 'sequences_regionales', public._res_sequences_regionales(v_etab)),
      'statut', v_vue -> 'etablissements' -> 0 -> 'statut',
      'total', v_vue -> 'total', 'niveaux', v_vue -> 'niveaux', 'examens', v_vue -> 'examens', 'niveaux_examen', v_vue -> 'niveaux_examen',
      'matieres', v_vue -> 'matieres', 'lignes', v_vue -> 'etablissements' -> 0 -> 'lignes',
      'courbe', public._res_courbe(v_etabs, x.libelle, p_type, v_per, p_filtres, true, true),
      'versions', (select coalesce(jsonb_agg(jsonb_build_object('periode', periode, 'version', version, 'finalise_le', finalise_le, 'totaux', totaux)
                     order by periode, version desc), '[]'::jsonb)
                     from public.res_versions where etablissement_id = v_etab and exercice_id = x.id and type = p_type));
end $$;

/** Réglage de l'établissement : exclure des taux les élèves sans note dans une matière évaluée. */
create or replace function public.res_reglages_enregistrer(p_exclure_incomplets boolean) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin();
begin
  insert into public.res_reglages (etablissement_id, exclure_incomplets, maj_par) values (v_etab, coalesce(p_exclure_incomplets, false), auth.uid())
  on conflict (etablissement_id) do update set exclure_incomplets = excluded.exclure_incomplets, maj_le = now(), maj_par = auth.uid();
  return jsonb_build_object('exclure_incomplets', coalesce(p_exclure_incomplets, false));
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 4. Délégations
-- ---------------------------------------------------------------------------------------------------------
/** Établissements rattachés et vérifiés du périmètre d'une délégation, avec filtres département et établissement. */
create or replace function public._res_perimetre(p_delegation uuid, p_filtres jsonb) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'nom', e.nom, 'departement_id', dp.id, 'departement', dp.nom) order by e.nom), '[]'::jsonb)
    from public.inst_delegations dl
    join public.inst_departements dp on (dl.niveau = 'departement' and dp.id = dl.departement_id) or (dl.niveau = 'region' and dp.region_id = dl.region_id)
    join public.etablissements e on e.departement_id = dp.id and e.rattachement_statut = 'verifie'
   where dl.id = p_delegation
     and (coalesce(p_filtres ->> 'departement_id', '') = '' or dp.id::text = p_filtres ->> 'departement_id')
     and (coalesce(p_filtres ->> 'etablissement_id', '') = '' or e.id::text = p_filtres ->> 'etablissement_id')
$$;

/** Séquences régionales de la région d'une délégation. */
create or replace function public._res_sequences_delegation(p_delegation uuid) returns smallint[]
language sql stable security definer set search_path = '' as $$
  select coalesce((select r.sequences from public.inst_delegations dl join public.res_sequences_regionales r on r.region_id = dl.region_id
                    where dl.id = p_delegation), '{2,4,6}'::smallint[])
$$;

/**
 * Résultats consolidés pour la délégation connectée (DDES : son département ; DRES : sa région).
 * p_filtres : departement_id (DRES), etablissement_id (détail des classes), niveau, examen (true), matiere (régional).
 * p_provisoires : inclure dans les agrégats les résultats provisoires (sinon seules les versions officielles comptent).
 */
create or replace function public.res_delegation(p_exercice text default null, p_type text default 'trimestriel', p_periode text default null,
                                                 p_filtres jsonb default '{}', p_provisoires boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); dl public.inst_delegations; v_etabs jsonb; v_tous jsonb; v_ex text; v_per text[]; v_p text;
        v_vue jsonb; v_f jsonb := coalesce(p_filtres, '{}');
begin
  if p_type not in ('trimestriel', 'regional') then raise exception 'Type de résultats inconnu.' using errcode = '22023'; end if;
  select * into dl from public.inst_delegations where id = m.delegation_id;
  if dl.niveau = 'departement' then v_f := v_f - 'departement_id'; end if;
  v_tous := public._res_perimetre(dl.id, '{}');
  v_etabs := public._res_perimetre(dl.id, v_f);
  v_ex := coalesce(nullif(p_exercice, ''),
    (select max(x.libelle) from public.exercices x where x.actif and x.etablissement_id in (select (e ->> 'id')::uuid from jsonb_array_elements(v_tous) e)),
    (select max(x.libelle) from public.exercices x where x.etablissement_id in (select (e ->> 'id')::uuid from jsonb_array_elements(v_tous) e)));
  v_per := case when p_type = 'regional' then array(select 's' || s from unnest(public._res_sequences_delegation(dl.id)) s order by s)
                else array['t1', 't2', 't3', 'a'] end;
  if p_periode is not null and not (p_periode = any (v_per)) then raise exception 'Période inconnue.' using errcode = '22023'; end if;
  v_p := coalesce(p_periode,
    (select p from unnest(v_per) with ordinality u(p, o) where p <> 'a' and exists (
       select 1 from public.res_versions v join jsonb_array_elements(v_etabs) e on (e ->> 'id')::uuid = v.etablissement_id
        where v.exercice_libelle = v_ex and v.type = p_type and v.periode = u.p) order by o desc limit 1),
    v_per[1]);
  v_vue := public._res_vue(v_etabs, v_ex, p_type, v_p, v_f, coalesce(p_provisoires, false), false, coalesce(v_f ->> 'etablissement_id', '') <> '');
  perform public._inst_journaliser('consultation', 'resultats', dl.id, jsonb_build_object('type', p_type, 'periode', v_p, 'exercice', v_ex));
  return jsonb_build_object('perimetre', jsonb_build_object('niveau', dl.niveau, 'nom', dl.nom),
      'exercice', v_ex,
      'exercices', (select coalesce(jsonb_agg(distinct x.libelle), '[]'::jsonb) from public.exercices x
                     where x.etablissement_id in (select (e ->> 'id')::uuid from jsonb_array_elements(v_tous) e)),
      'type', p_type, 'periode', v_p, 'periodes', to_jsonb(v_per), 'filtres', v_f, 'provisoires_inclus', coalesce(p_provisoires, false),
      'sequences_regionales', to_jsonb(public._res_sequences_delegation(dl.id)),
      'departements_perimetre', case when dl.niveau = 'region' then (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'nom', nom) order by nom), '[]'::jsonb)
                                    from public.inst_departements where region_id = dl.region_id and actif) end,
      'etablissements_perimetre', (select coalesce(jsonb_agg(jsonb_build_object('id', e ->> 'id', 'nom', e ->> 'nom', 'departement_id', e ->> 'departement_id')), '[]'::jsonb)
                                     from jsonb_array_elements(v_tous) e),
      'courbe', public._res_courbe(v_etabs, v_ex, p_type, v_per, v_f, coalesce(p_provisoires, false), false))
    || (v_vue - 'departements')
    || jsonb_build_object('departements', case when dl.niveau = 'region' then v_vue -> 'departements' end);
end $$;

/** DRES : séquences des évaluations régionales de sa région ; les versions officielles des séquences déjà verrouillées sont figées. */
create or replace function public.res_sequences_regionales_regler(p_sequences smallint[]) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger('examen'); dl public.inst_delegations; v smallint[]; r record;
begin
  select * into dl from public.inst_delegations where id = m.delegation_id;
  if dl.niveau <> 'region' then raise exception 'Réservé aux délégations régionales.' using errcode = '42501'; end if;
  v := array(select distinct s from unnest(p_sequences) s where s is not null order by s);
  if cardinality(v) = 0 or not (v <@ '{1,2,3,4,5,6}'::smallint[]) then
    raise exception 'Choisissez entre une et six séquences (1 à 6).' using errcode = '22023';
  end if;
  insert into public.res_sequences_regionales (region_id, sequences, maj_par) values (dl.region_id, v, auth.uid())
  on conflict (region_id) do update set sequences = excluded.sequences, maj_le = now(), maj_par = auth.uid();
  for r in select distinct s.etablissement_id, s.exercice_id from public.sequences s
             join public.etablissements e on e.id = s.etablissement_id join public.inst_departements d on d.id = e.departement_id
            where d.region_id = dl.region_id and s.verrouillee and s.numero = any (v) loop
    perform public._res_finaliser(r.etablissement_id, r.exercice_id);
  end loop;
  perform public._inst_journaliser('reglage', 'sequences_regionales', dl.id, jsonb_build_object('sequences', v));
  return jsonb_build_object('sequences', to_jsonb(v));
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 5. Droits
-- ---------------------------------------------------------------------------------------------------------
revoke execute on function public._res_taux(numeric, numeric), public._res_ordre_niveau(text), public._res_agreger_trim(jsonb),
  public._res_agreger_reg(jsonb), public._res_agreger(text, jsonb), public._res_periodes(text, uuid),
  public._res_statut(uuid, uuid, text, text, boolean), public._res_lignes(uuid, text, text, text, boolean), public._res_filtrer(jsonb, jsonb),
  public._res_grouper(text, jsonb, text), public._res_vue(jsonb, text, text, text, jsonb, boolean, boolean, boolean),
  public._res_courbe(jsonb, text, text, text[], jsonb, boolean, boolean), public._res_perimetre(uuid, jsonb), public._res_sequences_delegation(uuid)
  from public, anon, authenticated;
revoke execute on function public.res_etablissement(uuid, text, text, jsonb), public.res_reglages_enregistrer(boolean),
  public.res_delegation(text, text, text, jsonb, boolean), public.res_sequences_regionales_regler(smallint[]) from public, anon;
grant execute on function public.res_etablissement(uuid, text, text, jsonb), public.res_reglages_enregistrer(boolean),
  public.res_delegation(text, text, text, jsonb, boolean), public.res_sequences_regionales_regler(smallint[]) to authenticated;
