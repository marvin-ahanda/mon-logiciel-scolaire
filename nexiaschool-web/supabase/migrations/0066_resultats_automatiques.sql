-- 0066 — Résultats scolaires calculés automatiquement à partir des notes des séquences (lot 1 : moteur de calcul).
--
-- Deux chaînes de résultats, sans aucune saisie supplémentaire :
--   * résultats trimestriels (T1, T2, T3, année) de chaque classe : élèves ayant un résultat, admis, incomplets… ;
--   * évaluations régionales (séquences 2, 4 et 6 par défaut, réglables par la DRES) des classes d'examen, par matière :
--     présents, absents, notes ≥ seuil.
-- Les moyennes reprennent exactement les règles de l'application (src/lib/calculs.js, bulletins) :
--   note de trimestre = moyenne simple des notes de séquence présentes ; note annuelle = moyenne des notes trimestrielles ;
--   moyenne générale = moyenne pondérée par les coefficients des matières notées ; arrondi au centième, moitié vers le haut ;
--   élève non classé si le total de ses coefficients est inférieur au minimum de la classe ; sans note = pas de résultat.
-- Seuil de réussite : celui de l'établissement (réglages des PV, 10 par défaut).
-- Recalcul ciblé : toute modification (notes, coefficients, inscriptions, seuil, classes d'examen…) marque seulement la
-- classe concernée ; elle est recalculée à la consultation suivante (aucune campagne, aucune tâche planifiée).
-- Versions officielles : le verrouillage des séquences d'une période fige une version datée ; une correction après
-- déverrouillage crée une nouvelle version au reverrouillage (l'historique est conservé, la DDES est prévenue).
-- Seuls des effectifs agrégés sont conservés : aucune note ni aucun nom d'élève ne quitte l'établissement.

-- ---------------------------------------------------------------------------------------------------------
-- 1. Réglages
-- ---------------------------------------------------------------------------------------------------------
create table if not exists public.res_reglages (
  etablissement_id uuid primary key references public.etablissements (id) on delete cascade,
  exclure_incomplets boolean not null default false,      -- élèves sans note dans une matière évaluée : exclus des taux
  maj_le timestamptz not null default now(),
  maj_par uuid
);

/** Séquences des évaluations régionales d'une région (2, 4 et 6 si la DRES n'a rien réglé). */
create table if not exists public.res_sequences_regionales (
  region_id uuid primary key references public.inst_regions (id) on delete cascade,
  sequences smallint[] not null default '{2,4,6}' check (cardinality(sequences) between 1 and 6 and sequences <@ '{1,2,3,4,5,6}'::smallint[]),
  maj_le timestamptz not null default now(),
  maj_par uuid
);

-- ---------------------------------------------------------------------------------------------------------
-- 2. Résultats calculés (cache) et classes à recalculer
-- ---------------------------------------------------------------------------------------------------------
create table if not exists public.res_a_recalculer (
  classe_id uuid not null references public.classes (id) on delete cascade,
  exercice_id uuid not null references public.exercices (id) on delete cascade,
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  depuis timestamptz not null default now(),
  primary key (classe_id, exercice_id)
);
create index if not exists res_a_recalculer_etab on public.res_a_recalculer (etablissement_id, exercice_id);

/** Résultats d'une classe pour une période (t1, t2, t3, a) : effectifs total, filles (_f) et garçons (_g). */
create table if not exists public.res_classes (
  exercice_id uuid not null references public.exercices (id) on delete cascade,
  classe_id uuid not null references public.classes (id) on delete cascade,
  periode text not null check (periode in ('t1', 't2', 't3', 'a')),
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  inscrits int not null, inscrits_f int not null, inscrits_g int not null,           -- effectif administratif
  concernes int not null, concernes_f int not null, concernes_g int not null,        -- au moins une note sur la période
  valides int not null, valides_f int not null, valides_g int not null,              -- résultat valide (classé)
  admis int not null, admis_f int not null, admis_g int not null,                    -- moyenne ≥ seuil
  incomplets int not null, incomplets_f int not null, incomplets_g int not null,     -- classés, mais une matière évaluée sans note
  non_classes int not null, non_classes_f int not null, non_classes_g int not null,  -- total des coefficients < minimum de la classe
  somme_moyennes numeric not null default 0,                                         -- somme des moyennes valides (moyenne générale pondérée)
  matieres_evaluees int not null default 0,
  matieres int not null default 0,
  calcule_le timestamptz not null default now(),
  primary key (exercice_id, classe_id, periode)
);
create index if not exists res_classes_etab on public.res_classes (etablissement_id, exercice_id, periode);

/** Évaluation d'une séquence dans une classe d'examen, par matière (base des évaluations régionales). */
create table if not exists public.res_regionales (
  exercice_id uuid not null references public.exercices (id) on delete cascade,
  classe_id uuid not null references public.classes (id) on delete cascade,
  sequence smallint not null check (sequence between 1 and 6),
  matiere_id uuid not null references public.matieres (id) on delete cascade,
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  effectif int not null, effectif_f int not null, effectif_g int not null,   -- élèves concernés par le trimestre de la séquence
  pres int not null, pres_f int not null, pres_g int not null,               -- ont une note
  abs int not null, abs_f int not null, abs_g int not null,                  -- sans note (absents une fois la séquence verrouillée)
  moy int not null, moy_f int not null, moy_g int not null,                  -- note ≥ seuil
  somme_notes numeric not null default 0,
  calcule_le timestamptz not null default now(),
  primary key (exercice_id, classe_id, sequence, matiere_id)
);
create index if not exists res_regionales_etab on public.res_regionales (etablissement_id, exercice_id, sequence);

/** Versions officielles (figées) : trimestrielles (t1, t2, t3, a) et régionales (s1 à s6). Jamais modifiées. */
create table if not exists public.res_versions (
  id uuid primary key default gen_random_uuid(),
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  exercice_id uuid not null references public.exercices (id) on delete cascade,
  exercice_libelle text not null,
  type text not null check (type in ('trimestriel', 'regional')),
  periode text not null check (periode ~ '^(t[1-3]|a|s[1-6])$'),
  version int not null check (version >= 1),
  donnees jsonb not null,                    -- { seuil, exclure_incomplets, lignes: [...] }
  totaux jsonb not null,
  departement_id uuid,                       -- rattachement au moment de la finalisation
  region_id uuid,
  finalise_le timestamptz not null default now(),
  finalise_par uuid,
  unique (etablissement_id, exercice_id, type, periode, version)
);
create index if not exists res_versions_lecture on public.res_versions (exercice_libelle, type, periode, etablissement_id, version desc);

do $$
declare t text;
begin
  foreach t in array array['res_reglages', 'res_sequences_regionales', 'res_a_recalculer', 'res_classes', 'res_regionales', 'res_versions'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 3. Règles
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._res_seuil(p_etab uuid) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce((select seuil_reussite from public.pv_reglages where etablissement_id = p_etab), 10)
$$;

/** Classe d'examen : niveaux réglés par l'administration, sinon niveau « fin de cycle » du référentiel ou libellé reconnu. */
create or replace function public._res_examen(p_classe uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(public._er_examen(c.etablissement_id, public._er_niveau(c.niveau, c.libelle))
           or (not exists (select 1 from public.er_parametres p where p.etablissement_id = c.etablissement_id and p.niveaux is not null)
               and coalesce((select n.fin_de_cycle from public.niveaux n where n.id = c.niveau_id), false)), false)
    from public.classes c where c.id = p_classe
$$;

/** Séquences des évaluations régionales applicables à un établissement (région de rattachement, sinon 2, 4, 6). */
create or replace function public._res_sequences_regionales(p_etab uuid) returns smallint[]
language sql stable security definer set search_path = '' as $$
  select coalesce((select r.sequences from public.etablissements e join public.inst_departements d on d.id = e.departement_id
                     join public.res_sequences_regionales r on r.region_id = d.region_id where e.id = p_etab), '{2,4,6}'::smallint[])
$$;

/**
 * Moyennes des élèves d'une classe (mêmes règles que les bulletins). Une ligne par élève inscrit et par période :
 * coef (total des coefficients notés), moyenne (null sans note), nb (matières notées), nb_ev (matières évaluées dans la classe).
 */
create or replace function public._res_moyennes(p_classe uuid, p_exercice uuid)
returns table (periode text, inscription_id uuid, sexe text, coef bigint, moyenne numeric, classe boolean, nb bigint, nb_ev bigint)
language sql stable security definer set search_path = '' as $$
  with ins as (select i.id, e.sexe from public.inscriptions i join public.eleves e on e.id = i.eleve_id
                where i.classe_id = p_classe and i.exercice_id = p_exercice),
       att as (select a.id, a.coefficient from public.attributions a where a.classe_id = p_classe and a.exercice_id = p_exercice),
       n as (select n.inscription_id, n.attribution_id, s.trimestre, round(n.valeur * 100)::bigint c
               from public.notes n join public.sequences s on s.id = n.sequence_id and s.exercice_id = p_exercice
               join att on att.id = n.attribution_id join ins on ins.id = n.inscription_id),
       tri as (select n.inscription_id, n.attribution_id, n.trimestre, floor(sum(n.c)::numeric / count(*) + 0.5)::bigint c
                 from n group by 1, 2, 3),
       ann as (select tri.inscription_id, tri.attribution_id, floor(sum(tri.c)::numeric / count(*) + 0.5)::bigint c from tri group by 1, 2),
       pn as (select 't' || tri.trimestre periode, tri.inscription_id, tri.attribution_id, tri.c from tri
              union all select 'a', ann.inscription_id, ann.attribution_id, ann.c from ann),
       gen as (select pn.periode, pn.inscription_id, sum(att.coefficient)::bigint coef, sum(pn.c * att.coefficient) cent, count(*) nb
                 from pn join att on att.id = pn.attribution_id group by 1, 2),
       ev as (select pn.periode, count(distinct pn.attribution_id) nb_ev from pn group by 1),
       per as (select unnest(array['t1', 't2', 't3', 'a']) periode)
  select per.periode, ins.id, ins.sexe, coalesce(g.coef, 0),
         case when g.coef > 0 then floor(g.cent::numeric / g.coef + 0.5) / 100 end,
         g.coef is not null and g.coef >= (select c.coef_min from public.classes c where c.id = p_classe),
         coalesce(g.nb, 0), coalesce(ev.nb_ev, 0)
    from ins cross join per
    left join gen g on g.periode = per.periode and g.inscription_id = ins.id
    left join ev on ev.periode = per.periode
$$;

/** Recalcule entièrement une classe (toutes périodes, séquences des classes d'examen). Idempotent. */
create or replace function public._res_calculer_classe(p_classe uuid, p_exercice uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid; v_seuil numeric; v_excl boolean;
begin
  delete from public.res_classes where classe_id = p_classe and exercice_id = p_exercice;
  delete from public.res_regionales where classe_id = p_classe and exercice_id = p_exercice;
  select c.etablissement_id into v_etab from public.classes c join public.exercices x on x.id = p_exercice and x.etablissement_id = c.etablissement_id
   where c.id = p_classe;
  if v_etab is null then return; end if;
  v_seuil := public._res_seuil(v_etab);
  v_excl := coalesce((select exclure_incomplets from public.res_reglages where etablissement_id = v_etab), false);

  insert into public.res_classes (exercice_id, classe_id, periode, etablissement_id,
    inscrits, inscrits_f, inscrits_g, concernes, concernes_f, concernes_g, valides, valides_f, valides_g,
    admis, admis_f, admis_g, incomplets, incomplets_f, incomplets_g, non_classes, non_classes_f, non_classes_g,
    somme_moyennes, matieres_evaluees, matieres)
  select p_exercice, p_classe, m.periode, v_etab,
         count(*), count(*) filter (where m.sexe = 'F'), count(*) filter (where m.sexe = 'M'),
         count(*) filter (where m.nb > 0), count(*) filter (where m.nb > 0 and m.sexe = 'F'), count(*) filter (where m.nb > 0 and m.sexe = 'M'),
         count(*) filter (where v), count(*) filter (where v and m.sexe = 'F'), count(*) filter (where v and m.sexe = 'M'),
         count(*) filter (where v and m.moyenne >= v_seuil), count(*) filter (where v and m.moyenne >= v_seuil and m.sexe = 'F'),
         count(*) filter (where v and m.moyenne >= v_seuil and m.sexe = 'M'),
         count(*) filter (where inc), count(*) filter (where inc and m.sexe = 'F'), count(*) filter (where inc and m.sexe = 'M'),
         count(*) filter (where m.nb > 0 and not m.classe), count(*) filter (where m.nb > 0 and not m.classe and m.sexe = 'F'),
         count(*) filter (where m.nb > 0 and not m.classe and m.sexe = 'M'),
         coalesce(sum(m.moyenne) filter (where v), 0), max(m.nb_ev),
         (select count(*) from public.attributions a where a.classe_id = p_classe and a.exercice_id = p_exercice)
    from (select x.*, x.classe and x.nb < x.nb_ev inc, x.classe and not (v_excl and x.nb < x.nb_ev) v
            from public._res_moyennes(p_classe, p_exercice) x) m
   group by m.periode;

  if public._res_examen(p_classe) then
    insert into public.res_regionales (exercice_id, classe_id, sequence, matiere_id, etablissement_id,
      effectif, effectif_f, effectif_g, pres, pres_f, pres_g, abs, abs_f, abs_g, moy, moy_f, moy_g, somme_notes)
    select p_exercice, p_classe, z.numero, z.matiere_id, v_etab,
           count(*), count(*) filter (where z.sexe = 'F'), count(*) filter (where z.sexe = 'M'),
           count(z.valeur), count(z.valeur) filter (where z.sexe = 'F'), count(z.valeur) filter (where z.sexe = 'M'),
           count(*) - count(z.valeur), count(*) filter (where z.sexe = 'F' and z.valeur is null), count(*) filter (where z.sexe = 'M' and z.valeur is null),
           count(*) filter (where z.valeur >= v_seuil), count(*) filter (where z.valeur >= v_seuil and z.sexe = 'F'),
           count(*) filter (where z.valeur >= v_seuil and z.sexe = 'M'), coalesce(sum(z.valeur), 0)
      from (select s.numero, a.matiere_id, e.sexe, n.valeur
              from public.attributions a
              join public.sequences s on s.exercice_id = p_exercice
              join public.inscriptions i on i.classe_id = p_classe and i.exercice_id = p_exercice
              join public.eleves e on e.id = i.eleve_id
              left join public.notes n on n.inscription_id = i.id and n.attribution_id = a.id and n.sequence_id = s.id
             where a.classe_id = p_classe and a.exercice_id = p_exercice
               -- élève concerné par le trimestre de la séquence (sinon : abandon, transfert, arrivée ultérieure)
               and exists (select 1 from public.notes n2 join public.sequences s2 on s2.id = n2.sequence_id
                            where n2.inscription_id = i.id and s2.exercice_id = p_exercice and s2.trimestre = s.trimestre)) z
     group by z.numero, z.matiere_id
    having count(z.valeur) > 0;          -- matière non évaluée à cette séquence : pas de ligne (jamais « tous absents »)
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 4. Marquage des classes à recalculer (déclencheurs)
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._res_marquer(p_classe uuid, p_exercice uuid) returns void
language sql volatile security definer set search_path = '' as $$
  insert into public.res_a_recalculer (classe_id, exercice_id, etablissement_id)
  select c.id, x.id, c.etablissement_id from public.classes c join public.exercices x on x.id = p_exercice and x.etablissement_id = c.etablissement_id
   where c.id = p_classe
  on conflict do nothing
$$;

create or replace function public._res_marquer_etablissement(p_etab uuid) returns void
language sql volatile security definer set search_path = '' as $$
  insert into public.res_a_recalculer (classe_id, exercice_id, etablissement_id)
  select c.id, x.id, p_etab from public.classes c join public.exercices x on x.etablissement_id = p_etab where c.etablissement_id = p_etab
  on conflict do nothing
$$;

create or replace function public._res_notes_modifiees() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op in ('INSERT', 'UPDATE') then
    insert into public.res_a_recalculer (classe_id, exercice_id, etablissement_id)
    select distinct a.classe_id, a.exercice_id, a.etablissement_id from nouvelles n join public.attributions a on a.id = n.attribution_id
    on conflict do nothing;
  end if;
  if tg_op in ('UPDATE', 'DELETE') then
    insert into public.res_a_recalculer (classe_id, exercice_id, etablissement_id)
    select distinct a.classe_id, a.exercice_id, a.etablissement_id from anciennes n join public.attributions a on a.id = n.attribution_id
    on conflict do nothing;
  end if;
  return null;
end $$;
drop trigger if exists res_notes_ajout on public.notes;
drop trigger if exists res_notes_maj on public.notes;
drop trigger if exists res_notes_suppr on public.notes;
create trigger res_notes_ajout after insert on public.notes referencing new table as nouvelles
  for each statement execute function public._res_notes_modifiees();
create trigger res_notes_maj after update on public.notes referencing old table as anciennes new table as nouvelles
  for each statement execute function public._res_notes_modifiees();
create trigger res_notes_suppr after delete on public.notes referencing old table as anciennes
  for each statement execute function public._res_notes_modifiees();

create or replace function public._res_ligne_modifiee() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name in ('attributions', 'inscriptions') then
    if tg_op <> 'INSERT' then perform public._res_marquer(old.classe_id, old.exercice_id); end if;
    if tg_op <> 'DELETE' then perform public._res_marquer(new.classe_id, new.exercice_id); end if;
  elsif tg_table_name = 'classes' then
    insert into public.res_a_recalculer (classe_id, exercice_id, etablissement_id)
    select new.id, x.id, new.etablissement_id from public.exercices x where x.etablissement_id = new.etablissement_id on conflict do nothing;
  elsif tg_table_name = 'eleves' then
    insert into public.res_a_recalculer (classe_id, exercice_id, etablissement_id)
    select i.classe_id, i.exercice_id, i.etablissement_id from public.inscriptions i where i.eleve_id = new.id on conflict do nothing;
  elsif tg_table_name = 'niveaux' then
    insert into public.res_a_recalculer (classe_id, exercice_id, etablissement_id)
    select c.id, x.id, c.etablissement_id from public.classes c join public.exercices x on x.etablissement_id = c.etablissement_id
     where c.niveau_id = new.id on conflict do nothing;
  else      -- pv_reglages, res_reglages, er_parametres : tout l'établissement
    perform public._res_marquer_etablissement(case when tg_op = 'DELETE' then old.etablissement_id else new.etablissement_id end);
  end if;
  return null;
end $$;
drop trigger if exists res_attributions on public.attributions;
create trigger res_attributions after insert or delete or update of coefficient, classe_id, exercice_id on public.attributions
  for each row execute function public._res_ligne_modifiee();
drop trigger if exists res_inscriptions on public.inscriptions;
create trigger res_inscriptions after insert or delete or update of classe_id, exercice_id, eleve_id on public.inscriptions
  for each row execute function public._res_ligne_modifiee();
drop trigger if exists res_classes_maj on public.classes;
create trigger res_classes_maj after update of coef_min, niveau, niveau_id, libelle on public.classes
  for each row execute function public._res_ligne_modifiee();
drop trigger if exists res_eleves_sexe on public.eleves;
create trigger res_eleves_sexe after update of sexe on public.eleves
  for each row execute function public._res_ligne_modifiee();
drop trigger if exists res_niveaux_examen on public.niveaux;
create trigger res_niveaux_examen after update of fin_de_cycle on public.niveaux
  for each row execute function public._res_ligne_modifiee();
drop trigger if exists res_pv_seuil on public.pv_reglages;
create trigger res_pv_seuil after insert or update of seuil_reussite on public.pv_reglages
  for each row execute function public._res_ligne_modifiee();
drop trigger if exists res_reglages_maj on public.res_reglages;
create trigger res_reglages_maj after insert or update of exclure_incomplets on public.res_reglages
  for each row execute function public._res_ligne_modifiee();
drop trigger if exists res_examens on public.er_parametres;
create trigger res_examens after insert or update or delete on public.er_parametres
  for each row execute function public._res_ligne_modifiee();

/** Recalcule les classes marquées d'un établissement (d'une année, ou de toutes). Renvoie le nombre de classes recalculées. */
create or replace function public._res_rafraichir(p_etab uuid, p_exercice uuid default null) returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare r record; n integer := 0;
begin
  for r in delete from public.res_a_recalculer where etablissement_id = p_etab and (p_exercice is null or exercice_id = p_exercice)
           returning classe_id, exercice_id loop
    perform public._res_calculer_classe(r.classe_id, r.exercice_id);
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 5. Instantanés et versions officielles
-- ---------------------------------------------------------------------------------------------------------
/** Instantané agrégé (sans donnée individuelle) : trimestriel (t1, t2, t3, a) ou régional (s1 à s6). */
create or replace function public._res_instantane(p_etab uuid, p_exercice uuid, p_type text, p_periode text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_lignes jsonb; v_totaux jsonb;
begin
  if p_type = 'trimestriel' then
    select coalesce(jsonb_agg(to_jsonb(r) - 'exercice_id' - 'etablissement_id' - 'periode' - 'calcule_le' - 'ordre' - 'sordre'
                              order by r.sordre, r.ordre, r.classe), '[]'::jsonb)
      into v_lignes
      from (select rc.*, c.libelle classe, public._er_niveau(c.niveau, c.libelle) niveau, c.ordre, coalesce(s.ordre, 0) sordre,
                   c.section_id, s.libelle section, public._res_examen(c.id) examen
              from public.res_classes rc join public.classes c on c.id = rc.classe_id left join public.sections s on s.id = c.section_id
             where rc.etablissement_id = p_etab and rc.exercice_id = p_exercice and rc.periode = p_periode and rc.inscrits > 0) r;
    select jsonb_build_object('classes', count(*), 'inscrits', coalesce(sum(inscrits), 0), 'concernes', coalesce(sum(concernes), 0),
             'valides', coalesce(sum(valides), 0), 'valides_f', coalesce(sum(valides_f), 0), 'valides_g', coalesce(sum(valides_g), 0),
             'admis', coalesce(sum(admis), 0), 'admis_f', coalesce(sum(admis_f), 0), 'admis_g', coalesce(sum(admis_g), 0),
             'incomplets', coalesce(sum(incomplets), 0), 'non_classes', coalesce(sum(non_classes), 0),
             'somme_moyennes', coalesce(sum(somme_moyennes), 0))
      into v_totaux from public.res_classes where etablissement_id = p_etab and exercice_id = p_exercice and periode = p_periode and inscrits > 0;
  else
    select coalesce(jsonb_agg(to_jsonb(r) - 'exercice_id' - 'etablissement_id' - 'sequence' - 'calcule_le' - 'ordre'
                              order by r.ordre, r.classe, r.matiere), '[]'::jsonb)
      into v_lignes
      from (select rr.*, c.libelle classe, public._er_niveau(c.niveau, c.libelle) niveau, c.ordre, c.section_id, s.libelle section, m.libelle matiere
              from public.res_regionales rr join public.classes c on c.id = rr.classe_id join public.matieres m on m.id = rr.matiere_id
              left join public.sections s on s.id = c.section_id
             where rr.etablissement_id = p_etab and rr.exercice_id = p_exercice and rr.sequence = substr(p_periode, 2)::smallint) r;
    select jsonb_build_object('lignes', count(*), 'effectif', coalesce(sum(effectif), 0), 'pres', coalesce(sum(pres), 0),
             'pres_f', coalesce(sum(pres_f), 0), 'pres_g', coalesce(sum(pres_g), 0), 'abs', coalesce(sum(abs), 0),
             'moy', coalesce(sum(moy), 0), 'moy_f', coalesce(sum(moy_f), 0), 'moy_g', coalesce(sum(moy_g), 0))
      into v_totaux from public.res_regionales
     where etablissement_id = p_etab and exercice_id = p_exercice and sequence = substr(p_periode, 2)::smallint;
  end if;
  return jsonb_build_object('lignes', v_lignes, 'totaux', v_totaux, 'seuil', public._res_seuil(p_etab),
    'exclure_incomplets', coalesce((select exclure_incomplets from public.res_reglages where etablissement_id = p_etab), false));
end $$;

/** Périodes dont toutes les séquences sont verrouillées. */
create or replace function public._res_periodes_closes(p_exercice uuid) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(p order by p), '{}') from (
    select 't' || trimestre p from public.sequences where exercice_id = p_exercice group by trimestre having bool_and(verrouillee)
    union all
    select 'a' from public.sequences where exercice_id = p_exercice having count(*) > 0 and bool_and(verrouillee)) z
$$;

/**
 * Fige une version officielle pour chaque période close (et chaque séquence régionale verrouillée) dont les résultats
 * diffèrent de la dernière version. Une nouvelle version (correction) est signalée à la délégation départementale.
 * Renvoie le nombre de versions créées.
 */
create or replace function public._res_finaliser(p_etab uuid, p_exercice uuid) returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare v_p text; v_type text; v_inst jsonb; v_der public.res_versions; v_n integer := 0; v_ex text; v_dep uuid; v_reg uuid; v_ddes uuid;
        v_periodes text[];
begin
  select libelle into v_ex from public.exercices where id = p_exercice and etablissement_id = p_etab;
  if v_ex is null then return 0; end if;
  perform public._res_rafraichir(p_etab, p_exercice);
  select e.departement_id, d.region_id into v_dep, v_reg from public.etablissements e left join public.inst_departements d on d.id = e.departement_id
   where e.id = p_etab;
  v_periodes := public._res_periodes_closes(p_exercice)
    || array(select 's' || s.numero from public.sequences s where s.exercice_id = p_exercice and s.verrouillee
              and s.numero = any (public._res_sequences_regionales(p_etab)) order by s.numero);
  foreach v_p in array v_periodes loop
    v_type := case when v_p like 's%' then 'regional' else 'trimestriel' end;
    v_inst := public._res_instantane(p_etab, p_exercice, v_type, v_p);
    if jsonb_array_length(v_inst -> 'lignes') = 0 then continue; end if;
    select * into v_der from public.res_versions where etablissement_id = p_etab and exercice_id = p_exercice and type = v_type and periode = v_p
     order by version desc limit 1;
    if v_der.id is not null and v_der.donnees = (v_inst - 'totaux') and v_der.totaux = v_inst -> 'totaux' then continue; end if;
    insert into public.res_versions (etablissement_id, exercice_id, exercice_libelle, type, periode, version, donnees, totaux,
                                     departement_id, region_id, finalise_par)
    values (p_etab, p_exercice, v_ex, v_type, v_p, coalesce(v_der.version, 0) + 1, v_inst - 'totaux', v_inst -> 'totaux', v_dep, v_reg, auth.uid());
    v_n := v_n + 1;
    if v_der.id is not null then
      v_ddes := public._inst_delegation_etablissement(p_etab);
      if v_ddes is not null then
        perform public._inst_notifier(null, v_ddes, 'resultats',
          'Résultats corrigés : ' || (select nom from public.etablissements where id = p_etab) || ' (' ||
            case when v_type = 'regional' then 'évaluation régionale, séquence ' || substr(v_p, 2) else upper(case when v_p = 'a' then 'année' else v_p end) end
            || ' ' || v_ex || ', version ' || (v_der.version + 1) || ')',
          'Une correction a été apportée après la finalisation : les statistiques ont été recalculées.', '/institution/resultats', null,
          'res:' || p_etab || ':' || p_exercice || ':' || v_type || ':' || v_p || ':' || (v_der.version + 1));
      end if;
    end if;
  end loop;
  return v_n;
end $$;

create or replace function public._res_sequence_verrouillee() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.verrouillee and not old.verrouillee then perform public._res_finaliser(new.etablissement_id, new.exercice_id); end if;
  return null;
end $$;
drop trigger if exists res_sequences_verrou on public.sequences;
create trigger res_sequences_verrou after update of verrouillee on public.sequences
  for each row execute function public._res_sequence_verrouillee();

-- ---------------------------------------------------------------------------------------------------------
-- 6. Droits et reprise de l'existant
-- ---------------------------------------------------------------------------------------------------------
revoke execute on function public._res_seuil(uuid), public._res_examen(uuid), public._res_sequences_regionales(uuid),
  public._res_moyennes(uuid, uuid), public._res_calculer_classe(uuid, uuid), public._res_marquer(uuid, uuid),
  public._res_marquer_etablissement(uuid), public._res_notes_modifiees(), public._res_ligne_modifiee(), public._res_rafraichir(uuid, uuid),
  public._res_instantane(uuid, uuid, text, text), public._res_periodes_closes(uuid), public._res_finaliser(uuid, uuid),
  public._res_sequence_verrouillee()
  from public, anon, authenticated;

-- Toutes les classes existantes sont à calculer ; les périodes déjà verrouillées reçoivent leur version officielle 1.
insert into public.res_a_recalculer (classe_id, exercice_id, etablissement_id)
select c.id, x.id, c.etablissement_id from public.classes c join public.exercices x on x.etablissement_id = c.etablissement_id
on conflict do nothing;
do $$
declare r record;
begin
  for r in select distinct s.etablissement_id, s.exercice_id from public.sequences s where s.verrouillee loop
    perform public._res_finaliser(r.etablissement_id, r.exercice_id);
  end loop;
end $$;
