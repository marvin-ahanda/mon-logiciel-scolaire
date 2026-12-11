-- 0083 — Statistiques de réussite par sexe, par tranche d'âge et croisées sexe × âge (établissement, DDES, DRES).
--
-- Aucune saisie nouvelle : tout vient des fiches des élèves (sexe, date de naissance) et du moteur des résultats
-- automatiques (0066). Les règles sont exactement celles de res_classes : même élève « concerné » (au moins une note),
-- même « résultat valide » (élève classé, incomplets exclus si l'établissement l'a choisi), même « admis » (moyenne ≥ seuil
-- de l'établissement), même recalcul ciblé après toute modification. Le moteur compte simplement, en plus, chaque classe et
-- chaque période par sexe et par âge (res_demo) ; par discipline, la réussite est la note de la période ≥ seuil (res_demo_matieres).
--
-- Âge : calculé à une date de référence FIXE par année scolaire (identique pour T1, T2, T3 et l'année) : celle réglée par
-- l'établissement, sinon le 1er janvier de la seconde année (« 2026-2027 » → 1er janvier 2027), règle déjà employée par
-- l'onglet « Effectifs par sexe et âge ». Jamais l'âge à la date de consultation. Date manquante : âge -1 ; date impossible
-- (postérieure à la référence, moins de 3 ans ou plus de 60 ans) : âge -2. Ces élèves restent comptés, à part.
-- Versions officielles : chaque ligne figée porte désormais ses comptes par sexe et âge (« demo ») et la date de référence :
-- l'historique ne bouge plus quand une fiche d'élève change ensuite.
-- Tranches d'âge : réglables (bornes) par l'établissement et par chaque délégation, appliquées à la lecture.
-- Confidentialité (côté serveur) : les détails d'un groupe de moins de N élèves évalués (5 par défaut, réglable) sont
-- masqués ; un second groupe est masqué quand le premier pourrait se déduire d'un total affiché. Aucune donnée individuelle,
-- aucun nom, aucune date de naissance ne sort : uniquement des effectifs agrégés. Les lignes par classe transmises aux
-- délégations et à l'IA (_res_vue) ne contiennent pas ces comptes détaillés.
-- Agrégats : toujours somme des admis / somme des élèves ayant un résultat valide, jamais une moyenne de taux.

-- ---------------------------------------------------------------------------------------------------------
-- 1. Réglages et tables
-- ---------------------------------------------------------------------------------------------------------
/** Bornes de tranches d'âge valides : 1 à 12 bornes strictement croissantes, de 4 à 30 ans (tranches exhaustives, sans chevauchement). */
create or replace function public._res_bornes_valides(p smallint[]) returns boolean
language sql immutable set search_path = '' as $$
  select p is not null and cardinality(p) between 1 and 12 and array_position(p, null) is null
     and not exists (select 1 from unnest(p) b where b < 4 or b > 30)
     and not exists (select 1 from unnest(p) with ordinality u(b, o) join unnest(p) with ordinality v(b, o) on v.o = u.o + 1 where v.b <= u.b)
$$;

alter table public.res_reglages add column if not exists tranches_age smallint[] not null default '{12,14,16,18,20}';
alter table public.res_reglages add column if not exists seuil_confidentialite smallint not null default 5;
alter table public.res_reglages drop constraint if exists res_reglages_tranches_age;
alter table public.res_reglages add constraint res_reglages_tranches_age check (public._res_bornes_valides(tranches_age));
alter table public.res_reglages drop constraint if exists res_reglages_seuil_confidentialite;
alter table public.res_reglages add constraint res_reglages_seuil_confidentialite check (seuil_confidentialite between 3 and 30);

create table if not exists public.res_reglages_delegation (
  delegation_id uuid primary key references public.inst_delegations (id) on delete cascade,
  tranches_age smallint[] not null default '{12,14,16,18,20}' check (public._res_bornes_valides(tranches_age)),
  seuil_confidentialite smallint not null default 5 check (seuil_confidentialite between 3 and 30),
  maj_le timestamptz not null default now(),
  maj_par uuid
);

/** Date de référence de l'âge d'une année scolaire, si l'établissement en a réglé une (sinon : 1er janvier de la seconde année). */
create table if not exists public.res_dates_reference (
  exercice_id uuid primary key references public.exercices (id) on delete cascade,
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  date_reference date not null,
  maj_le timestamptz not null default now(),
  maj_par uuid
);

/** Comptes d'une classe pour une période (t1, t2, t3, a), par sexe (F, M, X non renseigné) et âge (-1 manquant, -2 incohérent). */
create table if not exists public.res_demo (
  exercice_id uuid not null references public.exercices (id) on delete cascade,
  classe_id uuid not null references public.classes (id) on delete cascade,
  periode text not null check (periode in ('t1', 't2', 't3', 'a')),
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  sexe text not null check (sexe in ('F', 'M', 'X')),
  age smallint not null,
  inscrits int not null, concernes int not null, valides int not null, admis int not null, incomplets int not null, non_classes int not null,
  primary key (exercice_id, classe_id, periode, sexe, age)
);
create index if not exists res_demo_etab on public.res_demo (etablissement_id, exercice_id, periode);

/** Réussite par discipline : élèves inscrits, élèves ayant une note de la période, notes ≥ seuil. */
create table if not exists public.res_demo_matieres (
  exercice_id uuid not null references public.exercices (id) on delete cascade,
  classe_id uuid not null references public.classes (id) on delete cascade,
  periode text not null check (periode in ('t1', 't2', 't3', 'a')),
  matiere_id uuid not null references public.matieres (id) on delete cascade,
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  sexe text not null check (sexe in ('F', 'M', 'X')),
  age smallint not null,
  inscrits int not null, evalues int not null, admis int not null,
  primary key (exercice_id, classe_id, periode, matiere_id, sexe, age)
);
create index if not exists res_demo_matieres_etab on public.res_demo_matieres (etablissement_id, exercice_id, periode, matiere_id);

do $$
declare t text;
begin
  foreach t in array array['res_reglages_delegation', 'res_dates_reference', 'res_demo', 'res_demo_matieres'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 2. Âge et calcul par classe
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._res_date_reference(p_exercice uuid) returns date
language sql stable security definer set search_path = '' as $$
  select coalesce((select date_reference from public.res_dates_reference where exercice_id = p_exercice),
                  (select make_date(split_part(libelle, '-', 2)::int, 1, 1) from public.exercices where id = p_exercice))
$$;

/** Âge en années révolues à la date de référence ; -1 : date manquante ; -2 : date impossible. */
create or replace function public._res_age(p_naissance date, p_ref date) returns smallint
language sql immutable set search_path = '' as $$
  select (case when p_naissance is null or p_ref is null then -1
               when p_naissance > p_ref then -2
               else (select case when a < 3 or a > 60 then -2 else a end from (select extract(year from age(p_ref, p_naissance))::int a) x) end)::smallint
$$;

/** Comptes par sexe et âge d'une classe (mêmes définitions que res_classes) et réussite par discipline. */
create or replace function public._res_demo_calculer(p_classe uuid, p_exercice uuid, p_etab uuid, p_seuil numeric, p_excl boolean) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare v_ref date := public._res_date_reference(p_exercice);
begin
  insert into public.res_demo (exercice_id, classe_id, periode, etablissement_id, sexe, age, inscrits, concernes, valides, admis, incomplets, non_classes)
  select p_exercice, p_classe, m.periode, p_etab, m.sx, m.ag,
         count(*), count(*) filter (where m.nb > 0), count(*) filter (where m.v), count(*) filter (where m.v and m.moyenne >= p_seuil),
         count(*) filter (where m.inc), count(*) filter (where m.nb > 0 and not m.classe)
    from (select x.*, case when e.sexe in ('F', 'M') then e.sexe else 'X' end sx, public._res_age(e.date_naissance, v_ref) ag,
                 x.classe and x.nb < x.nb_ev inc, x.classe and not (p_excl and x.nb < x.nb_ev) v
            from public._res_moyennes(p_classe, p_exercice) x
            join public.inscriptions i on i.id = x.inscription_id join public.eleves e on e.id = i.eleve_id) m
   group by m.periode, m.sx, m.ag;

  -- par discipline : note de la période (mêmes règles d'arrondi que _res_moyennes) ≥ seuil, parmi les élèves notés
  insert into public.res_demo_matieres (exercice_id, classe_id, periode, matiere_id, etablissement_id, sexe, age, inscrits, evalues, admis)
  with ins as (select i.id, case when e.sexe in ('F', 'M') then e.sexe else 'X' end sx, public._res_age(e.date_naissance, v_ref) ag
                 from public.inscriptions i join public.eleves e on e.id = i.eleve_id where i.classe_id = p_classe and i.exercice_id = p_exercice),
       att as (select a.id, a.matiere_id from public.attributions a where a.classe_id = p_classe and a.exercice_id = p_exercice),
       n as (select n.inscription_id, n.attribution_id, s.trimestre, round(n.valeur * 100)::bigint c
               from public.notes n join public.sequences s on s.id = n.sequence_id and s.exercice_id = p_exercice
               join att on att.id = n.attribution_id join ins on ins.id = n.inscription_id),
       tri as (select n.inscription_id, n.attribution_id, n.trimestre, floor(sum(n.c)::numeric / count(*) + 0.5)::bigint c from n group by 1, 2, 3),
       ann as (select tri.inscription_id, tri.attribution_id, floor(sum(tri.c)::numeric / count(*) + 0.5)::bigint c from tri group by 1, 2),
       pn as (select 't' || tri.trimestre periode, tri.inscription_id, tri.attribution_id, tri.c from tri
              union all select 'a', ann.inscription_id, ann.attribution_id, ann.c from ann),
       nm as (select pn.periode, pn.inscription_id, att.matiere_id, floor(sum(pn.c)::numeric / count(*) + 0.5)::bigint c
                from pn join att on att.id = pn.attribution_id group by 1, 2, 3),
       ev as (select distinct nm.periode, nm.matiere_id from nm)
  select p_exercice, p_classe, ev.periode, ev.matiere_id, p_etab, ins.sx, ins.ag,
         count(*), count(nm.c), count(*) filter (where nm.c >= p_seuil * 100)
    from ev cross join ins
    left join nm on nm.periode = ev.periode and nm.matiere_id = ev.matiere_id and nm.inscription_id = ins.id
   group by ev.periode, ev.matiere_id, ins.sx, ins.ag;
end $$;

/** Recalcul d'une classe (0066), complété des comptes par sexe et âge. */
create or replace function public._res_calculer_classe(p_classe uuid, p_exercice uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid; v_seuil numeric; v_excl boolean;
begin
  delete from public.res_classes where classe_id = p_classe and exercice_id = p_exercice;
  delete from public.res_regionales where classe_id = p_classe and exercice_id = p_exercice;
  delete from public.res_demo where classe_id = p_classe and exercice_id = p_exercice;
  delete from public.res_demo_matieres where classe_id = p_classe and exercice_id = p_exercice;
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
  perform public._res_demo_calculer(p_classe, p_exercice, v_etab, v_seuil, v_excl);   -- 0083 : par sexe et âge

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

-- Recalcul ciblé : la date de naissance compte désormais comme le sexe ; une date de référence modifiée recalcule l'année.
drop trigger if exists res_eleves_sexe on public.eleves;
create trigger res_eleves_sexe after update of sexe, date_naissance on public.eleves
  for each row execute function public._res_ligne_modifiee();

create or replace function public._res_date_ref_modifiee() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_x uuid := case when tg_op = 'DELETE' then old.exercice_id else new.exercice_id end;
begin
  insert into public.res_a_recalculer (classe_id, exercice_id, etablissement_id)
  select c.id, x.id, x.etablissement_id from public.exercices x join public.classes c on c.etablissement_id = x.etablissement_id where x.id = v_x
  on conflict do nothing;
  return null;
end $$;
drop trigger if exists res_dates_reference_maj on public.res_dates_reference;
create trigger res_dates_reference_maj after insert or update or delete on public.res_dates_reference
  for each row execute function public._res_date_ref_modifiee();

-- ---------------------------------------------------------------------------------------------------------
-- 3. Versions officielles : comptes par sexe et âge figés avec chaque ligne ; jamais transmis tels quels
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._res_demo_ligne(p_exercice uuid, p_classe uuid, p_periode text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('s', d.sexe, 'a', d.age, 'i', d.inscrits, 'c', d.concernes, 'v', d.valides, 'ad', d.admis,
                                               'inc', d.incomplets, 'nc', d.non_classes) order by d.sexe, d.age), '[]'::jsonb)
    from public.res_demo d where d.exercice_id = p_exercice and d.classe_id = p_classe and d.periode = p_periode
$$;

/** Lignes sans les comptes par sexe et âge (ce qui sort vers les écrans de lignes, les délégations et l'IA). */
create or replace function public._res_sans_demo_lignes(p jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(l - 'demo' - 'date_reference'), '[]'::jsonb) from jsonb_array_elements(coalesce(p, '[]'::jsonb)) l
$$;

/** Deux contenus de version sont-ils identiques ? Une ancienne version sans comptes par sexe et âge est comparée sans eux. */
create or replace function public._res_versions_egales(p_ancienne jsonb, p_nouvelle jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select case when exists (select 1 from jsonb_array_elements(coalesce(p_ancienne -> 'lignes', '[]'::jsonb)) l where l ? 'demo')
              then p_ancienne - 'demo_complete_le' = p_nouvelle
              else jsonb_set(p_ancienne, '{lignes}', public._res_sans_demo_lignes(p_ancienne -> 'lignes'))
                   = jsonb_set(p_nouvelle, '{lignes}', public._res_sans_demo_lignes(p_nouvelle -> 'lignes')) end
$$;

/** Instantané (0066) : chaque ligne trimestrielle porte ses comptes par sexe et âge et la date de référence. */
create or replace function public._res_instantane(p_etab uuid, p_exercice uuid, p_type text, p_periode text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_lignes jsonb; v_totaux jsonb;
begin
  if p_type = 'trimestriel' then
    select coalesce(jsonb_agg(to_jsonb(r) - 'exercice_id' - 'etablissement_id' - 'periode' - 'calcule_le' - 'ordre' - 'sordre'
                              order by r.sordre, r.ordre, r.classe), '[]'::jsonb)
      into v_lignes
      from (select rc.*, c.libelle classe, public._er_niveau(c.niveau, c.libelle) niveau, c.ordre, coalesce(s.ordre, 0) sordre,
                   c.section_id, s.libelle section, public._res_examen(c.id) examen,
                   public._res_demo_ligne(rc.exercice_id, rc.classe_id, rc.periode) demo, public._res_date_reference(rc.exercice_id) date_reference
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

/** Finalisation (0066) : comparaison tenant compte des anciennes versions sans comptes par sexe et âge. */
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
    if v_der.id is not null and public._res_versions_egales(v_der.donnees, v_inst - 'totaux') and v_der.totaux = v_inst -> 'totaux' then continue; end if;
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

/** Vue agrégée (0067) : les lignes détaillées transmises ne portent pas les comptes par sexe et âge. */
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
      || case when p_detail then jsonb_build_object('lignes', public._res_sans_demo_lignes(v_lf)) else '{}'::jsonb end);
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

-- ---------------------------------------------------------------------------------------------------------
-- 4. Tableaux agrégés et confidentialité
-- ---------------------------------------------------------------------------------------------------------
/** Indice de tranche : 0 (sous la 1re borne) … n (à partir de la dernière) ; -1 : âge non renseigné ou incohérent. */
create or replace function public._res_tranche(p_age int, p_bornes smallint[]) returns int
language sql immutable set search_path = '' as $$
  select case when p_age is null or p_age < 0 then -1 else (select count(*) from unnest(p_bornes) b where b <= p_age)::int end
$$;

/** Groupe de base : effectifs bruts (avant confidentialité). */
create or replace function public._res_demo_groupe(p_base jsonb, i bigint, c bigint, v bigint, ad bigint, inc bigint, nc bigint) returns jsonb
language sql immutable set search_path = '' as $$
  select p_base || jsonb_build_object('inscrits', coalesce(i, 0), 'concernes', coalesce(c, 0), 'valides', coalesce(v, 0), 'admis', coalesce(ad, 0),
    'non_admis', coalesce(v, 0) - coalesce(ad, 0), 'incomplets', coalesce(inc, 0), 'non_classes', coalesce(nc, 0),
    'sans_resultat', coalesce(i, 0) - coalesce(v, 0), 'masque', false)
$$;

/** Masquage complémentaire : si un seul groupe d'un ensemble (dont le total est affiché) est masqué, le plus petit autre groupe
 *  non vide l'est aussi, pour que la valeur masquée ne se retrouve pas par soustraction. p_champ/p_val : sous-ensemble (null : tout). */
create or replace function public._res_demo_completer(p jsonb, p_champ text, p_val text) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare n_m int; idx int;
begin
  select count(*) into n_m from jsonb_array_elements(p) g where (p_champ is null or g ->> p_champ = p_val) and (g ->> 'masque')::boolean;
  if n_m <> 1 then return p; end if;
  select o - 1 into idx from jsonb_array_elements(p) with ordinality t(g, o)
   where (p_champ is null or g ->> p_champ = p_val) and not (g ->> 'masque')::boolean and (g ->> 'valides')::int > 0
   order by (g ->> 'valides')::int, o limit 1;
  if idx is null then return p; end if;
  return jsonb_set(p, array[idx::text, 'masque'], 'true'::jsonb);
end $$;

/** Taux et parts ; détails effacés d'un groupe masqué (seul l'effectif inscrit, déjà connu de l'établissement, reste). */
create or replace function public._res_demo_formater(g jsonb, p_total_valides int) returns jsonb
language sql immutable set search_path = '' as $$
  select case when (g ->> 'masque')::boolean
    then g || jsonb_build_object('concernes', null, 'valides', null, 'admis', null, 'non_admis', null, 'incomplets', null, 'non_classes', null,
                                 'sans_resultat', null, 'taux', null, 'taux_echec', null, 'part', null)
    else g || jsonb_build_object('taux', public._res_taux((g ->> 'admis')::numeric, (g ->> 'valides')::numeric),
                                 'taux_echec', public._res_taux((g ->> 'non_admis')::numeric, (g ->> 'valides')::numeric),
                                 'part', public._res_taux((g ->> 'valides')::numeric, p_total_valides)) end
$$;

create or replace function public._res_demo_formater_tous(p jsonb, p_total_valides int) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(public._res_demo_formater(g, p_total_valides) order by o), '[]'::jsonb) from jsonb_array_elements(coalesce(p, '[]'::jsonb)) with ordinality t(g, o)
$$;

/**
 * Vue complète à partir de cellules [{ s, a, i, c, v, ad, inc, nc }] (sexe, âge, inscrits, concernés, valides, admis, incomplets,
 * non classés) : total, groupes par sexe, par tranche d'âge, croisement, écart filles − garçons et qualité des données.
 * p_bornes : bornes des tranches ; p_seuil : effectif évalué minimal pour publier le détail d'un groupe.
 */
create or replace function public._res_demo_vue(p jsonb, p_bornes smallint[], p_seuil int) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare v_cel jsonb; v_tot jsonb; v_sex jsonb; v_tr jsonb; v_cr jsonb; v_q jsonb; k int; r record; v_n int := cardinality(p_bornes); v_tv int; v_fg jsonb; v_mg jsonb;
begin
  -- cellules normalisées (sexe, indice de tranche), relues ensuite par chaque regroupement
  select coalesce(jsonb_agg(jsonb_build_object('s', case when x.s in ('F', 'M') then x.s else 'X' end, 'tr', public._res_tranche(x.a, p_bornes), 'a', x.a,
           'i', coalesce(x.i, 0), 'c', coalesce(x.c, x.v, 0), 'v', coalesce(x.v, 0), 'ad', coalesce(x.ad, 0), 'inc', coalesce(x.inc, 0), 'nc', coalesce(x.nc, 0))), '[]'::jsonb)
    into v_cel from jsonb_to_recordset(coalesce(p, '[]'::jsonb)) as x(s text, a int, i int, c int, v int, ad int, inc int, nc int);

  select public._res_demo_groupe('{}'::jsonb, sum(i), sum(c), sum(v), sum(ad), sum(inc), sum(nc)) into v_tot from jsonb_to_recordset(v_cel) as c(s text, tr int, a int, i int, c int, v int, ad int, inc int, nc int);
  select coalesce(jsonb_agg(public._res_demo_groupe(jsonb_build_object('cle', z.s), z.i, z.c, z.v, z.ad, z.inc, z.nc) order by z.o), '[]'::jsonb) into v_sex
    from (select x.s, x.o, sum(c.i) i, sum(c.c) c, sum(c.v) v, sum(c.ad) ad, sum(c.inc) inc, sum(c.nc) nc
            from (values ('F', 1), ('M', 2), ('X', 3)) x(s, o) left join jsonb_to_recordset(v_cel) as c(s text, tr int, a int, i int, c int, v int, ad int, inc int, nc int) on c.s = x.s
           group by x.s, x.o having x.s <> 'X' or coalesce(sum(c.i), 0) > 0) z;
  select coalesce(jsonb_agg(public._res_demo_groupe(jsonb_build_object('cle', z.tr, 'min', z.mn, 'max', z.mx), z.i, z.c, z.v, z.ad, z.inc, z.nc)
                            order by case when z.tr < 0 then 99 else z.tr end), '[]'::jsonb) into v_tr
    from (select t.tr, case when t.tr > 0 then p_bornes[t.tr] end mn, case when t.tr between 0 and v_n - 1 then p_bornes[t.tr + 1] - 1 end mx,
                 sum(c.i) i, sum(c.c) c, sum(c.v) v, sum(c.ad) ad, sum(c.inc) inc, sum(c.nc) nc
            from (select generate_series(0, v_n) tr union all select -1) t left join jsonb_to_recordset(v_cel) as c(s text, tr int, a int, i int, c int, v int, ad int, inc int, nc int) on c.tr = t.tr
           group by t.tr having t.tr >= 0 or coalesce(sum(c.i), 0) > 0) z;
  select coalesce(jsonb_agg(public._res_demo_groupe(jsonb_build_object('tranche', z.tr, 'sexe', z.s), z.i, z.c, z.v, z.ad, z.inc, z.nc)
                            order by case when z.tr < 0 then 99 else z.tr end, z.o), '[]'::jsonb) into v_cr
    from (select (gt.value ->> 'cle')::int tr, (gs.value ->> 'cle') s, case gs.value ->> 'cle' when 'F' then 1 when 'M' then 2 else 3 end o,
                 sum(c.i) i, sum(c.c) c, sum(c.v) v, sum(c.ad) ad, sum(c.inc) inc, sum(c.nc) nc
            from jsonb_array_elements(v_tr) gt cross join jsonb_array_elements(v_sex) gs
            left join jsonb_to_recordset(v_cel) as c(s text, tr int, a int, i int, c int, v int, ad int, inc int, nc int) on c.tr = (gt.value ->> 'cle')::int and c.s = gs.value ->> 'cle'
           group by 1, 2, 3) z;
  select jsonb_build_object('eleves', coalesce(sum(i), 0), 'sexe_renseigne', coalesce(sum(i) filter (where s in ('F', 'M')), 0),
           'sexe_non_renseigne', coalesce(sum(i) filter (where s not in ('F', 'M')), 0), 'age_calculable', coalesce(sum(i) filter (where a >= 0), 0),
           'age_manquant', coalesce(sum(i) filter (where a = -1), 0), 'age_incoherent', coalesce(sum(i) filter (where a = -2 or a < -2), 0),
           'donnees_incompletes', coalesce(sum(i) filter (where s not in ('F', 'M') or a < 0), 0))
    into v_q from jsonb_to_recordset(v_cel) as c(s text, tr int, a int, i int, c int, v int, ad int, inc int, nc int);

  -- confidentialité : petits groupes, puis masquage complémentaire (totaux affichés en ligne et en colonne)
  v_tot := v_tot || jsonb_build_object('masque', (v_tot ->> 'valides')::int between 1 and p_seuil - 1);
  select coalesce(jsonb_agg(g || jsonb_build_object('masque', (g ->> 'valides')::int between 1 and p_seuil - 1) order by o), '[]'::jsonb) into v_sex from jsonb_array_elements(v_sex) with ordinality t(g, o);
  select coalesce(jsonb_agg(g || jsonb_build_object('masque', (g ->> 'valides')::int between 1 and p_seuil - 1) order by o), '[]'::jsonb) into v_tr from jsonb_array_elements(v_tr) with ordinality t(g, o);
  select coalesce(jsonb_agg(g || jsonb_build_object('masque', (g ->> 'valides')::int between 1 and p_seuil - 1) order by o), '[]'::jsonb) into v_cr from jsonb_array_elements(v_cr) with ordinality t(g, o);
  for k in 1 .. 4 loop
    if not (v_tot ->> 'masque')::boolean then v_sex := public._res_demo_completer(v_sex, null, null); v_tr := public._res_demo_completer(v_tr, null, null); end if;
    for r in select g ->> 'cle' cle from jsonb_array_elements(v_tr) g where not (g ->> 'masque')::boolean loop
      v_cr := public._res_demo_completer(v_cr, 'tranche', r.cle);
    end loop;
    for r in select g ->> 'cle' cle from jsonb_array_elements(v_sex) g where not (g ->> 'masque')::boolean loop
      v_cr := public._res_demo_completer(v_cr, 'sexe', r.cle);
    end loop;
  end loop;

  v_tv := case when (v_tot ->> 'masque')::boolean then null else (v_tot ->> 'valides')::int end;
  v_sex := public._res_demo_formater_tous(v_sex, v_tv);
  v_tr := public._res_demo_formater_tous(v_tr, v_tv);
  v_cr := public._res_demo_formater_tous(v_cr, v_tv);
  v_tot := public._res_demo_formater(v_tot, v_tv);
  select x into v_fg from jsonb_array_elements(v_sex) x where x ->> 'cle' = 'F';
  select x into v_mg from jsonb_array_elements(v_sex) x where x ->> 'cle' = 'M';
  return jsonb_build_object('total', v_tot, 'sexes', v_sex, 'tranches', v_tr, 'croise', v_cr, 'qualite', v_q,
    'ecart_sexes', case when v_fg ->> 'taux' is not null and v_mg ->> 'taux' is not null then round((v_fg ->> 'taux')::numeric - (v_mg ->> 'taux')::numeric, 2) end);
end $$;

/** Masquage complémentaire entre plusieurs vues dont la somme est affichée (départements d'une région) : par sexe et par tranche. */
create or replace function public._res_demo_completer_vues(p jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare v jsonb := p; v_cle text; v_liste jsonb; v_res jsonb; i int; k int; champ text;
begin
  foreach champ in array array['sexes', 'tranches'] loop
    for v_cle in select distinct g ->> 'cle' from jsonb_array_elements(v) d, jsonb_array_elements(d -> champ) g loop
      select coalesce(jsonb_agg(coalesce((select g from jsonb_array_elements(d -> champ) g where g ->> 'cle' = v_cle), '{"valides": 0, "masque": false}'::jsonb)
                                || jsonb_build_object('_i', o - 1) order by o), '[]'::jsonb) into v_liste
        from jsonb_array_elements(v) with ordinality t(d, o);
      -- seuls les groupes non encore formatés portent 'valides' ; un groupe masqué porte 'masque' = true
      v_res := public._res_demo_completer(v_liste, null, null);
      for i in 0 .. jsonb_array_length(v_res) - 1 loop
        if (v_res -> i ->> 'masque')::boolean and not (v_liste -> i ->> 'masque')::boolean then
          select o - 1 into k from jsonb_array_elements(v -> i -> champ) with ordinality t(g, o) where g ->> 'cle' = v_cle;
          if k is not null then
            v := jsonb_set(v, array[i::text, champ, k::text], public._res_demo_formater((v -> i -> champ -> k) || '{"masque": true}'::jsonb, null));
          end if;
        end if;
      end loop;
    end loop;
  end loop;
  return v;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 5. Établissement
-- ---------------------------------------------------------------------------------------------------------
/** Cellules d'un établissement pour une période ; filtres : classe_id, niveau, matiere_id (réussite dans la discipline). */
create or replace function public._res_demo_cellules_etab(p_etab uuid, p_exercice uuid, p_periode text, p_filtres jsonb) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when coalesce(p_filtres ->> 'matiere_id', '') <> '' then
    (select coalesce(jsonb_agg(jsonb_build_object('s', d.sexe, 'a', d.age, 'i', d.inscrits, 'c', d.evalues, 'v', d.evalues, 'ad', d.admis, 'inc', 0, 'nc', 0)), '[]'::jsonb)
       from public.res_demo_matieres d join public.classes c on c.id = d.classe_id
      where d.etablissement_id = p_etab and d.exercice_id = p_exercice and d.periode = p_periode and d.matiere_id::text = p_filtres ->> 'matiere_id'
        and (coalesce(p_filtres ->> 'classe_id', '') = '' or c.id::text = p_filtres ->> 'classe_id')
        and (coalesce(p_filtres ->> 'niveau', '') = '' or public._normaliser(public._er_niveau(c.niveau, c.libelle)) = public._normaliser(p_filtres ->> 'niveau')))
  else
    (select coalesce(jsonb_agg(jsonb_build_object('s', d.sexe, 'a', d.age, 'i', d.inscrits, 'c', d.concernes, 'v', d.valides, 'ad', d.admis,
                                                  'inc', d.incomplets, 'nc', d.non_classes)), '[]'::jsonb)
       from public.res_demo d join public.classes c on c.id = d.classe_id
      where d.etablissement_id = p_etab and d.exercice_id = p_exercice and d.periode = p_periode
        -- comme les résultats trimestriels : une classe sans aucun élève concerné ne donne pas de résultat
        and exists (select 1 from public.res_classes rc where rc.classe_id = d.classe_id and rc.exercice_id = d.exercice_id and rc.periode = d.periode and rc.concernes > 0)
        and (coalesce(p_filtres ->> 'classe_id', '') = '' or c.id::text = p_filtres ->> 'classe_id')
        and (coalesce(p_filtres ->> 'niveau', '') = '' or public._normaliser(public._er_niveau(c.niveau, c.libelle)) = public._normaliser(p_filtres ->> 'niveau')))
  end
$$;

/**
 * Statistiques de réussite par sexe, âge et sexe × âge de l'établissement (administration), en direct.
 * p_filtres : classe_id, niveau, matiere_id. Renvoie la vue de la période, la série T1 → année, la comparaison des années,
 * les réglages (tranches, seuil de confidentialité, date de référence) et les listes des filtres.
 */
create or replace function public.res_demo_etablissement(p_exercice uuid default null, p_periode text default null, p_filtres jsonb default '{}')
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); x public.exercices; y public.exercices; v_f jsonb := coalesce(p_filtres, '{}'); v_b smallint[]; v_s int;
        v_p text; p text; v_series jsonb := '[]'; v_annees jsonb := '[]';
begin
  select * into x from public.exercices where etablissement_id = v_etab and (id = p_exercice or (p_exercice is null and actif));
  if x.id is null then select * into x from public.exercices where etablissement_id = v_etab order by libelle desc limit 1; end if;
  if x.id is null then return jsonb_build_object('exercices', '[]'::jsonb); end if;
  v_f := (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from jsonb_each(v_f) e(k, v) where k in ('classe_id', 'niveau', 'matiere_id') and v <> '""'::jsonb);
  if v_f ? 'classe_id' and not exists (select 1 from public.classes where id::text = v_f ->> 'classe_id' and etablissement_id = v_etab) then
    raise exception 'Classe inconnue.' using errcode = '22023';
  end if;
  if v_f ? 'matiere_id' and not exists (select 1 from public.matieres where id::text = v_f ->> 'matiere_id' and etablissement_id = v_etab) then
    raise exception 'Discipline inconnue.' using errcode = '22023';
  end if;
  if p_periode is not null and p_periode not in ('t1', 't2', 't3', 'a') then raise exception 'Période inconnue.' using errcode = '22023'; end if;
  perform public._res_rafraichir(v_etab, x.id);
  select coalesce(r.tranches_age, '{12,14,16,18,20}'), coalesce(r.seuil_confidentialite, 5) into v_b, v_s
    from (select 1) z left join public.res_reglages r on r.etablissement_id = v_etab;
  v_p := coalesce(p_periode, (select rc.periode from public.res_classes rc where rc.etablissement_id = v_etab and rc.exercice_id = x.id and rc.periode <> 'a'
                                and rc.concernes > 0 order by rc.periode desc limit 1), 't1');
  foreach p in array array['t1', 't2', 't3', 'a'] loop
    v_series := v_series || jsonb_build_array(jsonb_build_object('periode', p, 'statut', public._res_statut(v_etab, x.id, 'trimestriel', p,
        exists (select 1 from public.res_classes where exercice_id = x.id and periode = p and concernes > 0)))
      || public._res_demo_vue(public._res_demo_cellules_etab(v_etab, x.id, p, v_f), v_b, v_s));
  end loop;
  for y in select * from public.exercices where etablissement_id = v_etab order by libelle desc limit 5 loop
    perform public._res_rafraichir(v_etab, y.id);
    v_annees := v_annees || jsonb_build_array(jsonb_build_object('exercice', y.libelle, 'date_reference', public._res_date_reference(y.id))
      || (public._res_demo_vue(public._res_demo_cellules_etab(v_etab, y.id, v_p, v_f), v_b, v_s) - 'croise' - 'qualite'));
  end loop;
  return jsonb_build_object(
    'etablissement', (select nom from public.etablissements where id = v_etab),
    'exercice', jsonb_build_object('id', x.id, 'libelle', x.libelle),
    'exercices', (select jsonb_agg(jsonb_build_object('id', id, 'libelle', libelle, 'actif', actif) order by libelle desc) from public.exercices where etablissement_id = v_etab),
    'periode', v_p, 'filtres', v_f,
    'vue', (select s from jsonb_array_elements(v_series) s where s ->> 'periode' = v_p),
    'series', v_series, 'annees', v_annees,
    'seuil_reussite', public._res_seuil(v_etab),
    'reglages', jsonb_build_object('tranches_age', to_jsonb(v_b), 'seuil_confidentialite', v_s,
       'date_reference', public._res_date_reference(x.id),
       'date_reference_reglee', exists (select 1 from public.res_dates_reference where exercice_id = x.id),
       'date_reference_modifiable', not exists (select 1 from public.res_versions where exercice_id = x.id and type = 'trimestriel'),
       'exclure_incomplets', coalesce((select exclure_incomplets from public.res_reglages where etablissement_id = v_etab), false)),
    'options', jsonb_build_object(
       'classes', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'libelle', c.libelle, 'niveau', public._er_niveau(c.niveau, c.libelle)) order by c.ordre, c.libelle), '[]'::jsonb)
                     from public.classes c where c.etablissement_id = v_etab and exists (select 1 from public.inscriptions i where i.classe_id = c.id and i.exercice_id = x.id)),
       'niveaux', (select coalesce(jsonb_agg(n order by public._res_ordre_niveau(n), n), '[]'::jsonb) from (select distinct public._er_niveau(c.niveau, c.libelle) n
                     from public.classes c where c.etablissement_id = v_etab and exists (select 1 from public.inscriptions i where i.classe_id = c.id and i.exercice_id = x.id)) z where n is not null),
       'matieres', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'libelle', m.libelle) order by m.libelle), '[]'::jsonb) from public.matieres m
                     where m.etablissement_id = v_etab and exists (select 1 from public.attributions a where a.matiere_id = m.id and a.exercice_id = x.id))));
end $$;

/** Réglages de l'établissement : bornes des tranches d'âge et seuil de confidentialité. */
create or replace function public.res_demo_regler(p_tranches_age smallint[], p_seuil_confidentialite int) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); v smallint[] := array(select b from unnest(p_tranches_age) b order by b);
begin
  if not public._res_bornes_valides(v) then
    raise exception 'Tranches d''âge invalides : de 1 à 12 bornes différentes, chacune entre 4 et 30 ans.' using errcode = '22023';
  end if;
  if p_seuil_confidentialite is null or p_seuil_confidentialite not between 3 and 30 then
    raise exception 'Le seuil de confidentialité doit être compris entre 3 et 30 élèves.' using errcode = '22023';
  end if;
  insert into public.res_reglages (etablissement_id, tranches_age, seuil_confidentialite, maj_par) values (v_etab, v, p_seuil_confidentialite, auth.uid())
  on conflict (etablissement_id) do update set tranches_age = excluded.tranches_age, seuil_confidentialite = excluded.seuil_confidentialite,
    maj_le = now(), maj_par = auth.uid();
  return jsonb_build_object('tranches_age', to_jsonb(v), 'seuil_confidentialite', p_seuil_confidentialite);
end $$;

/** Date de référence de l'âge d'une année scolaire (null : règle par défaut). Figée dès qu'une version officielle existe. */
create or replace function public.res_demo_date_reference(p_exercice uuid, p_date date) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); x public.exercices;
begin
  select * into x from public.exercices where id = p_exercice and etablissement_id = v_etab;
  if x.id is null then raise exception 'Année scolaire inconnue.' using errcode = '22023'; end if;
  if exists (select 1 from public.res_versions where exercice_id = x.id and type = 'trimestriel') then
    raise exception 'Des résultats officiels existent déjà pour cette année : la date de référence de l''âge ne peut plus changer.' using errcode = 'P0001';
  end if;
  if p_date is not null and (p_date < make_date(split_part(x.libelle, '-', 1)::int, 1, 1) or p_date > make_date(split_part(x.libelle, '-', 2)::int, 12, 31)) then
    raise exception 'La date de référence doit se situer dans l''année scolaire %.', x.libelle using errcode = '22023';
  end if;
  if p_date is null then delete from public.res_dates_reference where exercice_id = x.id;
  else
    insert into public.res_dates_reference (exercice_id, etablissement_id, date_reference, maj_par) values (x.id, v_etab, p_date, auth.uid())
    on conflict (exercice_id) do update set date_reference = excluded.date_reference, maj_le = now(), maj_par = auth.uid();
  end if;
  return jsonb_build_object('date_reference', public._res_date_reference(x.id), 'date_reference_reglee', p_date is not null);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 6. Délégations (DDES : son département ; DRES : sa région, par département)
-- ---------------------------------------------------------------------------------------------------------
/** Cellules agrégées des établissements d'un périmètre pour une période (versions officielles, ou provisoires si demandé). */
create or replace function public._res_demo_perimetre(p_etabs jsonb, p_exercice text, p_periode text, p_filtres jsonb, p_provisoires boolean) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare e record; r jsonb; v_lf jsonb; v_cel jsonb := '[]'; v_dates text[] := '{}'; v_n int := 0; v_res int := 0; v_demo int := 0; v_sans int := 0;
        v_parties jsonb := '[]'; v_c jsonb; v_niv text[] := '{}';
begin
  for e in select * from jsonb_to_recordset(p_etabs) as x(id uuid, nom text, departement_id uuid, departement text) order by x.nom loop
    v_n := v_n + 1;
    r := public._res_lignes(e.id, p_exercice, 'trimestriel', p_periode, false);
    if not (r ->> 'statut' in ('officiel', 'reouvert') or (r ->> 'statut' = 'provisoire' and p_provisoires)) then continue; end if;
    v_niv := v_niv || array(select distinct l ->> 'niveau' from jsonb_array_elements(r -> 'lignes') l where l ->> 'niveau' is not null);
    v_lf := public._res_filtrer(r -> 'lignes', p_filtres - 'departement_id' - 'etablissement_id');
    v_lf := coalesce((select jsonb_agg(l) from jsonb_array_elements(v_lf) l where (l ->> 'concernes')::int > 0), '[]'::jsonb);
    if jsonb_array_length(v_lf) = 0 then continue; end if;
    v_res := v_res + 1;
    -- une ancienne version officielle sans comptes par sexe et âge n'est pas mélangée aux autres : établissement compté à part
    if exists (select 1 from jsonb_array_elements(v_lf) l where not (l ? 'demo')) then v_sans := v_sans + 1; continue; end if;
    v_demo := v_demo + 1;
    v_c := (select coalesce(jsonb_agg(d), '[]'::jsonb) from jsonb_array_elements(v_lf) l, jsonb_array_elements(l -> 'demo') d);
    v_cel := v_cel || v_c;
    v_parties := v_parties || jsonb_build_array(jsonb_build_object('departement_id', e.departement_id, 'departement', e.departement, 'cellules', v_c));
    v_dates := v_dates || array(select distinct l ->> 'date_reference' from jsonb_array_elements(v_lf) l where l ->> 'date_reference' is not null);
  end loop;
  return jsonb_build_object('cellules', v_cel, 'parties', v_parties,
    'etablissements', jsonb_build_object('perimetre', v_n, 'avec_resultats', v_res, 'avec_donnees', v_demo, 'sans_donnees', v_sans),
    'dates_reference', (select coalesce(jsonb_agg(distinct d), '[]'::jsonb) from unnest(v_dates) d),
    'niveaux', (select coalesce(jsonb_agg(n order by public._res_ordre_niveau(n), n), '[]'::jsonb) from (select distinct n from unnest(v_niv) n) z));
end $$;

/**
 * Statistiques par sexe, âge et sexe × âge de la délégation connectée. p_filtres : departement_id (DRES), etablissement_id, niveau.
 * Agrégats pondérés (sommes des admis et des élèves ayant un résultat valide), confidentialité appliquée ici.
 */
create or replace function public.res_demo_delegation(p_exercice text default null, p_periode text default null, p_filtres jsonb default '{}',
                                                      p_provisoires boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); dl public.inst_delegations; v_f jsonb; v_tous jsonb; v_etabs jsonb; v_ex text; v_p text; p text;
        v_b smallint[]; v_s int; v_series jsonb := '[]'; v_annees jsonb := '[]'; y text; v_calc jsonb; v_vue jsonb; v_deps jsonb; v_prov boolean := coalesce(p_provisoires, false);
begin
  select * into dl from public.inst_delegations where id = m.delegation_id;
  v_f := (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from jsonb_each(coalesce(p_filtres, '{}')) e(k, v)
           where k in ('departement_id', 'etablissement_id', 'niveau') and v <> '""'::jsonb);
  if dl.niveau = 'departement' then v_f := v_f - 'departement_id'; end if;
  if p_periode is not null and p_periode not in ('t1', 't2', 't3', 'a') then raise exception 'Période inconnue.' using errcode = '22023'; end if;
  v_tous := public._res_perimetre(dl.id, '{}');
  v_etabs := public._res_perimetre(dl.id, v_f);
  v_ex := coalesce(nullif(p_exercice, ''),
    (select max(x.libelle) from public.exercices x where x.actif and x.etablissement_id in (select (e ->> 'id')::uuid from jsonb_array_elements(v_tous) e)),
    (select max(x.libelle) from public.exercices x where x.etablissement_id in (select (e ->> 'id')::uuid from jsonb_array_elements(v_tous) e)));
  select coalesce(r.tranches_age, '{12,14,16,18,20}'), coalesce(r.seuil_confidentialite, 5) into v_b, v_s
    from (select 1) z left join public.res_reglages_delegation r on r.delegation_id = dl.id;
  v_p := coalesce(p_periode,
    (select u.p from unnest(array['t3', 't2', 't1']) u(p) where exists (
       select 1 from public.res_versions v join jsonb_array_elements(v_etabs) e on (e ->> 'id')::uuid = v.etablissement_id
        where v.exercice_libelle = v_ex and v.type = 'trimestriel' and v.periode = u.p) limit 1), 't1');
  foreach p in array array['t1', 't2', 't3', 'a'] loop
    v_calc := public._res_demo_perimetre(v_etabs, v_ex, p, v_f, v_prov);
    v_vue := public._res_demo_vue(v_calc -> 'cellules', v_b, v_s);
    v_series := v_series || jsonb_build_array(jsonb_build_object('periode', p, 'etablissements', v_calc -> 'etablissements',
      'dates_reference', v_calc -> 'dates_reference', 'niveaux', v_calc -> 'niveaux') || v_vue);
    if p = v_p and dl.niveau = 'region' and coalesce(v_f ->> 'etablissement_id', '') = '' then
      select coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'nom', z.nom) || (public._res_demo_vue(z.cel, v_b, v_s) - 'croise' - 'qualite') order by z.nom), '[]'::jsonb)
        into v_deps
        from (select (x ->> 'departement_id') id, min(x ->> 'departement') nom, jsonb_agg(c) cel
                from jsonb_array_elements(v_calc -> 'parties') x, jsonb_array_elements(x -> 'cellules') c group by 1) z;
      v_deps := public._res_demo_completer_vues(v_deps);   -- la région est la somme de ses départements
    end if;
  end loop;
  for y in select distinct x.libelle from public.exercices x where x.etablissement_id in (select (e ->> 'id')::uuid from jsonb_array_elements(v_etabs) e)
             order by x.libelle desc limit 3 loop
    v_calc := public._res_demo_perimetre(v_etabs, y, v_p, v_f, v_prov);
    v_annees := v_annees || jsonb_build_array(jsonb_build_object('exercice', y, 'etablissements', v_calc -> 'etablissements', 'dates_reference', v_calc -> 'dates_reference')
      || (public._res_demo_vue(v_calc -> 'cellules', v_b, v_s) - 'croise' - 'qualite'));
  end loop;
  perform public._inst_journaliser('consultation', 'statistiques_sexe_age', dl.id, jsonb_build_object('periode', v_p, 'exercice', v_ex));
  return jsonb_build_object('perimetre', jsonb_build_object('niveau', dl.niveau, 'nom', dl.nom),
    'exercice', v_ex, 'periode', v_p, 'filtres', v_f, 'provisoires_inclus', v_prov,
    'exercices', (select coalesce(jsonb_agg(distinct x.libelle), '[]'::jsonb) from public.exercices x
                   where x.etablissement_id in (select (e ->> 'id')::uuid from jsonb_array_elements(v_tous) e)),
    'vue', (select s from jsonb_array_elements(v_series) s where s ->> 'periode' = v_p),
    'series', v_series, 'annees', v_annees, 'departements', v_deps,
    'reglages', jsonb_build_object('tranches_age', to_jsonb(v_b), 'seuil_confidentialite', v_s, 'modifiable', m.role = 'titulaire'),
    'departements_perimetre', case when dl.niveau = 'region' then (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'nom', nom) order by nom), '[]'::jsonb)
                                    from public.inst_departements where region_id = dl.region_id and actif) end,
    'etablissements_perimetre', (select coalesce(jsonb_agg(jsonb_build_object('id', e ->> 'id', 'nom', e ->> 'nom', 'departement_id', e ->> 'departement_id')), '[]'::jsonb)
                                   from jsonb_array_elements(v_tous) e));
end $$;

/** Réglages de la délégation (titulaire) : bornes des tranches d'âge et seuil de confidentialité. */
create or replace function public.res_demo_regler_delegation(p_tranches_age smallint[], p_seuil_confidentialite int) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); v smallint[] := array(select b from unnest(p_tranches_age) b order by b);
begin
  if m.role <> 'titulaire' then raise exception 'Réservé au titulaire de la délégation.' using errcode = '42501'; end if;
  if not public._res_bornes_valides(v) then
    raise exception 'Tranches d''âge invalides : de 1 à 12 bornes différentes, chacune entre 4 et 30 ans.' using errcode = '22023';
  end if;
  if p_seuil_confidentialite is null or p_seuil_confidentialite not between 3 and 30 then
    raise exception 'Le seuil de confidentialité doit être compris entre 3 et 30 élèves.' using errcode = '22023';
  end if;
  insert into public.res_reglages_delegation (delegation_id, tranches_age, seuil_confidentialite, maj_par) values (m.delegation_id, v, p_seuil_confidentialite, auth.uid())
  on conflict (delegation_id) do update set tranches_age = excluded.tranches_age, seuil_confidentialite = excluded.seuil_confidentialite, maj_le = now(), maj_par = auth.uid();
  perform public._inst_journaliser('reglage', 'statistiques_sexe_age', m.delegation_id, jsonb_build_object('tranches_age', v, 'seuil', p_seuil_confidentialite));
  return jsonb_build_object('tranches_age', to_jsonb(v), 'seuil_confidentialite', p_seuil_confidentialite);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 7. Versions officielles déjà figées : ajout des comptes par sexe et âge seulement s'ils concordent exactement
-- ---------------------------------------------------------------------------------------------------------
/**
 * Complète une version trimestrielle sans comptes par sexe et âge, uniquement si chacune de ses lignes est identique aux
 * résultats actuels de la classe (aucune note, inscription ni sexe n'a changé depuis) ; sinon la version reste telle quelle et
 * les délégations la voient « sans données par sexe et âge ». Renvoie le nombre de versions complétées.
 */
create or replace function public._res_demo_completer_versions(p_etab uuid default null) returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare v public.res_versions; v_ok boolean; v_n int := 0; v_nouv jsonb; v_ligne jsonb; rc public.res_classes; v_cles text[];
begin
  for v in select * from public.res_versions where type = 'trimestriel' and (p_etab is null or etablissement_id = p_etab)
             and not exists (select 1 from jsonb_array_elements(donnees -> 'lignes') l where l ? 'demo') loop
    perform public._res_rafraichir(v.etablissement_id, v.exercice_id);
    v_ok := jsonb_array_length(coalesce(v.donnees -> 'lignes', '[]'::jsonb)) > 0; v_nouv := '[]';
    for v_ligne in select value from jsonb_array_elements(v.donnees -> 'lignes') loop
      rc := null;
      select * into rc from public.res_classes where exercice_id = v.exercice_id and classe_id = (v_ligne ->> 'classe_id')::uuid and periode = v.periode;
      v_cles := array(select jsonb_object_keys(to_jsonb(rc) - 'calcule_le' - 'exercice_id' - 'etablissement_id' - 'periode'));
      if rc.classe_id is null or (to_jsonb(rc) - 'calcule_le' - 'exercice_id' - 'etablissement_id' - 'periode')
           <> (select coalesce(jsonb_object_agg(e.k, e.x), '{}'::jsonb) from jsonb_each(v_ligne) e(k, x) where e.k = any (v_cles)) then
        v_ok := false; exit;
      end if;
      v_nouv := v_nouv || jsonb_build_array(v_ligne || jsonb_build_object('demo', public._res_demo_ligne(v.exercice_id, rc.classe_id, v.periode),
                                                                     'date_reference', public._res_date_reference(v.exercice_id)));
    end loop;
    if v_ok then
      update public.res_versions set donnees = jsonb_set(donnees, '{lignes}', v_nouv) || jsonb_build_object('demo_complete_le', now()) where id = v.id;
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 8. Droits et reprise de l'existant
-- ---------------------------------------------------------------------------------------------------------
revoke execute on function public._res_bornes_valides(smallint[]), public._res_date_reference(uuid), public._res_age(date, date),
  public._res_demo_calculer(uuid, uuid, uuid, numeric, boolean), public._res_date_ref_modifiee(), public._res_demo_ligne(uuid, uuid, text),
  public._res_sans_demo_lignes(jsonb), public._res_versions_egales(jsonb, jsonb), public._res_tranche(int, smallint[]),
  public._res_demo_groupe(jsonb, bigint, bigint, bigint, bigint, bigint, bigint), public._res_demo_completer(jsonb, text, text),
  public._res_demo_formater(jsonb, int), public._res_demo_formater_tous(jsonb, int), public._res_demo_vue(jsonb, smallint[], int),
  public._res_demo_completer_vues(jsonb), public._res_demo_cellules_etab(uuid, uuid, text, jsonb),
  public._res_demo_perimetre(jsonb, text, text, jsonb, boolean), public._res_demo_completer_versions(uuid)
  from public, anon, authenticated;
revoke execute on function public.res_demo_etablissement(uuid, text, jsonb), public.res_demo_regler(smallint[], int),
  public.res_demo_date_reference(uuid, date), public.res_demo_delegation(text, text, jsonb, boolean),
  public.res_demo_regler_delegation(smallint[], int) from public, anon;
grant execute on function public.res_demo_etablissement(uuid, text, jsonb), public.res_demo_regler(smallint[], int),
  public.res_demo_date_reference(uuid, date), public.res_demo_delegation(text, text, jsonb, boolean),
  public.res_demo_regler_delegation(smallint[], int) to authenticated;

-- Toutes les classes sont à recalculer (comptes par sexe et âge) ; les versions déjà figées sont complétées si elles concordent.
insert into public.res_a_recalculer (classe_id, exercice_id, etablissement_id)
select c.id, x.id, c.etablissement_id from public.classes c join public.exercices x on x.etablissement_id = c.etablissement_id
on conflict do nothing;
do $$ begin perform public._res_demo_completer_versions(); end $$;
