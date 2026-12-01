-- 0065 — Fiches statistiques des résultats des évaluations régionales (classes d'examen), par trimestre.
--
-- Chaque trimestre, les élèves des classes d'examen (3e, 1re, Terminale de toutes séries ; équivalents anglophones Form 5,
-- Lower Sixth, Upper Sixth ; enseignement technique commercial et industriel, dont la 4e année) composent dans toutes les
-- matières sur des sujets communs à la région. Après correction, chaque enseignant dresse la fiche statistique de sa matière :
--   classe | présents (F, G, T) | absents (F, G, T) | moyennes ≥ 10 (F, G, T) | taux de réussite % (F, G, T).
-- Taux de réussite = moyennes ≥ 10 ÷ présents × 100 (par sexe et au total).
--
-- Même circuit que les fiches de couverture des programmes (0062) :
--   campagne ouverte par l'administration → fiche de l'enseignant (une par matière, toutes ses classes d'examen)
--   → fiche du département (animateur pédagogique) → fiche de l'établissement (ensemble ou par section, une ligne par
--   niveau et par matière) → fiche transmise à la délégation départementale (DDES) → synthèse départementale → DRES.
-- Saisie manuelle uniquement ; rien n'est inventé ; toutes les autorisations sont vérifiées dans ces fonctions.
-- Les campagnes des délégations reçoivent un type (« pedagogique » : fiches existantes, « regionale » : ces fiches).

-- ---------------------------------------------------------------------------------------------------------
-- 1. Tables de l'établissement
-- ---------------------------------------------------------------------------------------------------------
create table if not exists public.er_parametres (
  etablissement_id uuid primary key references public.etablissements (id) on delete cascade,
  niveaux text[]                       -- niveaux des classes d'examen choisis par l'administration (null : détection automatique)
);

create table if not exists public.er_campagnes (
  id uuid primary key default gen_random_uuid(),
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  exercice_id uuid not null references public.exercices (id) on delete cascade,
  trimestre smallint not null check (trimestre between 1 and 3),
  ouverture date not null,
  cloture date not null,
  cree_par uuid,
  cree_le timestamptz not null default now(),
  check (cloture >= ouverture),
  unique (exercice_id, trimestre)
);

create table if not exists public.er_fiches (
  id uuid primary key default gen_random_uuid(),
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  campagne_id uuid not null references public.er_campagnes (id) on delete cascade,
  niveau text not null check (niveau in ('enseignant', 'departement', 'etablissement')),
  enseignant_id uuid references public.personnels (id) on delete cascade,
  matiere_id uuid references public.matieres (id) on delete cascade,
  section_id uuid references public.sections (id) on delete cascade,
  departement_id uuid references public.fs_departements (id) on delete cascade,
  statut text not null default 'brouillon' check (statut in ('brouillon', 'terminee', 'publiee', 'a_corriger')),
  destinataire text check (destinataire in ('animateur', 'administration')),
  donnees jsonb not null default '{}'::jsonb,
  motif_retour text not null default '' check (char_length(motif_retour) <= 1000),
  publiee_le timestamptz,
  publiee_par uuid,
  maj_le timestamptz not null default now(),
  maj_par uuid
);
create unique index if not exists er_fiche_enseignant on public.er_fiches (campagne_id, enseignant_id, matiere_id) where niveau = 'enseignant';
create unique index if not exists er_fiche_departement on public.er_fiches (campagne_id, departement_id) where niveau = 'departement';
create unique index if not exists er_fiche_etablissement on public.er_fiches (campagne_id, coalesce(section_id, '00000000-0000-0000-0000-000000000000'::uuid)) where niveau = 'etablissement';

create table if not exists public.er_historique (
  id bigint generated always as identity primary key,
  fiche_id uuid not null references public.er_fiches (id) on delete cascade,
  de text, a text not null, par uuid, motif text not null default '', le timestamptz not null default now()
);
create index if not exists er_historique_fiche on public.er_historique (fiche_id, le);

alter table public.er_parametres enable row level security;
alter table public.er_campagnes enable row level security;
alter table public.er_fiches enable row level security;
alter table public.er_historique enable row level security;
revoke all on public.er_parametres, public.er_campagnes, public.er_fiches, public.er_historique from anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 2. Classes d'examen
-- ---------------------------------------------------------------------------------------------------------
/** Rang d'un niveau d'examen pour l'ordre des fiches : 3e (et équivalents), puis 1re, puis Terminale ; autres niveaux ensuite. */
create or replace function public._er_rang(p_niveau text) returns int
language sql immutable set search_path = '' as $$
  select case when n ~ '^(3e|3eme|3ieme|troisieme)' and n !~ 'annee' or n ~ '^(4e|4eme|4ieme|quatrieme)annee' or n ~ '^(form5|formv|fifthform|f5)' then 1
              when n ~ '^(1re|1ere|1iere|premiere)' and n !~ 'annee' or n ~ '^(lowersixth|lower6|lowervi|l6)' then 2
              when n ~ '^(tle|term|terminale)' or n ~ '^(uppersixth|upper6|uppervi|u6)' then 3 else 9 end
    from (select public._normaliser(p_niveau) n) x
$$;

/** Niveau d'une classe tel qu'il est regroupé sur les fiches (champ « niveau », sinon le libellé). */
create or replace function public._er_niveau(p_niveau text, p_libelle text) returns text
language sql immutable set search_path = '' as $$ select coalesce(nullif(btrim(p_niveau), ''), btrim(p_libelle)) $$;

/**
 * Détection par défaut d'un niveau d'examen (forme normalisée, sans accents ni espaces) :
 * 3e, 1re, Terminale (toutes séries, enseignement général et technique) ; 4e année (technique, CAP) ;
 * Form 5, Lower Sixth, Upper Sixth (sous-système anglophone, général et technique).
 */
create or replace function public._er_examen_defaut(p_niveau text) returns boolean
language sql immutable set search_path = '' as $$
  select n ~ '^(3e|3eme|3ieme|troisieme)' and n !~ '^(3e|3eme|3ieme|troisieme)annee'
      or n ~ '^(1re|1ere|1iere|premiere)' and n !~ '^(1re|1ere|1iere|premiere)annee'
      or n ~ '^(tle|term|terminale)'
      or n ~ '^(4e|4eme|4ieme|quatrieme)annee'
      or n ~ '^(form5|formv|fifthform|f5)'
      or n ~ '^(lowersixth|lower6|lowervi|l6|uppersixth|upper6|uppervi|u6)'
    from (select public._normaliser(p_niveau) n) x
$$;



/** Classe d'examen pour l'établissement : niveaux choisis par l'administration, sinon détection par défaut. */
create or replace function public._er_examen(p_etab uuid, p_niveau text) returns boolean
language sql stable security definer set search_path = '' as $$
  select case when p.niveaux is not null then public._normaliser(p_niveau) = any (array(select public._normaliser(x) from unnest(p.niveaux) x))
              else public._er_examen_defaut(p_niveau) end
    from (select (select niveaux from public.er_parametres where etablissement_id = p_etab) niveaux) p
$$;

/** Classes d'examen d'un enseignant dans une matière : effectif total, filles, garçons, section (exercice donné). */
create or replace function public._er_classes(p_exercice uuid, p_enseignant uuid, p_matiere uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('classe_id', c.id, 'classe', c.libelle, 'niveau', public._er_niveau(c.niveau, c.libelle),
           'section_id', c.section_id, 'section', (select s.libelle from public.sections s where s.id = c.section_id),
           'effectif', (select count(*) from public.inscriptions i where i.classe_id = c.id and i.exercice_id = p_exercice),
           'effectif_f', (select count(*) from public.inscriptions i join public.eleves e on e.id = i.eleve_id where i.classe_id = c.id and i.exercice_id = p_exercice and e.sexe = 'F'),
           'effectif_g', (select count(*) from public.inscriptions i join public.eleves e on e.id = i.eleve_id where i.classe_id = c.id and i.exercice_id = p_exercice and e.sexe = 'M'))
           order by public._er_rang(public._er_niveau(c.niveau, c.libelle)), c.ordre, c.libelle), '[]'::jsonb)
    from (select distinct c.* from public.attributions a join public.classes c on c.id = a.classe_id
           where a.exercice_id = p_exercice and a.enseignant_id = p_enseignant and a.matiere_id = p_matiere
             and public._er_examen(c.etablissement_id, public._er_niveau(c.niveau, c.libelle))) c
$$;

-- ---------------------------------------------------------------------------------------------------------
-- 3. Outils, nettoyage et contrôles
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._er_champs() returns text[]
language sql immutable set search_path = '' as $$ select array['pres_f', 'pres_g', 'abs_f', 'abs_g', 'moy_f', 'moy_g'] $$;

create or replace function public._er_historiser(p_fiche uuid, p_de text, p_a text, p_motif text default '') returns void
language sql volatile security definer set search_path = '' as $$
  insert into public.er_historique (fiche_id, de, a, par, motif) values (p_fiche, p_de, p_a, auth.uid(), left(coalesce(p_motif, ''), 1000))
$$;

create or replace function public._er_campagne(p_id uuid, p_etab uuid) returns public.er_campagnes
language plpgsql stable security definer set search_path = '' as $$
declare c public.er_campagnes;
begin
  select * into c from public.er_campagnes where id = p_id and etablissement_id = p_etab;
  if c.id is null then raise exception 'Campagne introuvable.' using errcode = 'P0001'; end if;
  return c;
end $$;

create or replace function public._er_campagne_json(c public.er_campagnes) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'trimestre', c.trimestre, 'ouverture', c.ouverture, 'cloture', c.cloture,
    'exercice', (select libelle from public.exercices where id = c.exercice_id),
    'etat', case when public._aujourdhui() < c.ouverture then 'programmee' when public._aujourdhui() <= c.cloture then 'ouverte' else 'close' end)
$$;

/** Lignes d'une fiche d'enseignant : seulement ses classes d'examen, nombres entiers positifs (ou vides). */
create or replace function public._er_nettoyer(p jsonb, p_classes jsonb) returns jsonb
language plpgsql stable set search_path = '' as $$
declare e jsonb; o jsonb; k text; v numeric; cl jsonb; r jsonb := '[]'::jsonb;
begin
  -- une ligne par classe d'examen de l'enseignant (dans son ordre) ; lignes d'autres classes ignorées
  for cl in select value from jsonb_array_elements(coalesce(p_classes, '[]'::jsonb)) loop
    e := coalesce((select x from jsonb_array_elements(case when jsonb_typeof(p -> 'lignes') = 'array' then p -> 'lignes' else '[]'::jsonb end) x
                    where x ->> 'classe_id' = cl ->> 'classe_id' limit 1), '{}'::jsonb);
    o := jsonb_build_object('classe_id', cl ->> 'classe_id', 'classe', cl ->> 'classe', 'niveau', cl ->> 'niveau', 'section_id', cl ->> 'section_id',
                            'section', cl ->> 'section', 'effectif', (cl ->> 'effectif')::int, 'effectif_f', (cl ->> 'effectif_f')::int,
                            'effectif_g', (cl ->> 'effectif_g')::int);
    foreach k in array public._er_champs() loop
      v := case when jsonb_typeof(e -> k) = 'number' then (e ->> k)::numeric end;
      if v is not null and (v < 0 or v <> trunc(v) or v > 10000) then
        raise exception '% : indiquez des nombres entiers positifs (valeur « % » refusée).', cl ->> 'classe', v using errcode = 'P0001';
      end if;
      o := o || jsonb_build_object(k, v);
    end loop;
    r := r || jsonb_build_array(o);
  end loop;
  return jsonb_build_object('lignes', r, 'observations', left(btrim(coalesce(p ->> 'observations', '')), 2000));
end $$;

/** Contrôles avant envoi : tout est rempli, moyennes ≥ 10 au plus égales aux présents, présents + absents au plus égaux à l'effectif. */
create or replace function public._er_controler(p jsonb) returns void
language plpgsql stable set search_path = '' as $$
declare e jsonb; k text; lib text; ef int; ff int; fg int;
begin
  if jsonb_array_length(coalesce(p -> 'lignes', '[]'::jsonb)) = 0 then raise exception 'La fiche ne contient aucune classe d''examen.' using errcode = 'P0001'; end if;
  for e in select value from jsonb_array_elements(p -> 'lignes') loop
    lib := e ->> 'classe';
    foreach k in array public._er_champs() loop
      if jsonb_typeof(e -> k) <> 'number' then
        raise exception '% : complétez toutes les cases (présents, absents et moyennes ≥ 10, filles et garçons ; 0 si aucun).', lib using errcode = 'P0001';
      end if;
    end loop;
    if (e ->> 'moy_f')::int > (e ->> 'pres_f')::int then raise exception '% : les moyennes ≥ 10 des filles dépassent le nombre de filles présentes.', lib using errcode = 'P0001'; end if;
    if (e ->> 'moy_g')::int > (e ->> 'pres_g')::int then raise exception '% : les moyennes ≥ 10 des garçons dépassent le nombre de garçons présents.', lib using errcode = 'P0001'; end if;
    ef := coalesce((e ->> 'effectif')::int, 0); ff := coalesce((e ->> 'effectif_f')::int, 0); fg := coalesce((e ->> 'effectif_g')::int, 0);
    if ef > 0 and (e ->> 'pres_f')::int + (e ->> 'pres_g')::int + (e ->> 'abs_f')::int + (e ->> 'abs_g')::int > ef then
      raise exception '% : présents et absents (%) dépassent l''effectif de la classe (%).', lib,
        (e ->> 'pres_f')::int + (e ->> 'pres_g')::int + (e ->> 'abs_f')::int + (e ->> 'abs_g')::int, ef using errcode = 'P0001';
    end if;
    if ef > 0 and ff + fg = ef then
      if (e ->> 'pres_f')::int + (e ->> 'abs_f')::int > ff then raise exception '% : filles présentes et absentes dépassent le nombre de filles inscrites (%).', lib, ff using errcode = 'P0001'; end if;
      if (e ->> 'pres_g')::int + (e ->> 'abs_g')::int > fg then raise exception '% : garçons présents et absents dépassent le nombre de garçons inscrits (%).', lib, fg using errcode = 'P0001'; end if;
    end if;
    if (e ->> 'pres_f')::int + (e ->> 'pres_g')::int = 0 then raise exception '% : aucun élève présent indiqué.', lib using errcode = 'P0001'; end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 4. Paramètres (administration) : niveaux d'examen, campagnes
-- ---------------------------------------------------------------------------------------------------------
create or replace function public.er_parametres() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); v_ex uuid := public._fs_exercice(v_etab);
begin
  perform public._fs_initialiser(v_etab);
  return jsonb_build_object(
    'exercice', (select libelle from public.exercices where id = v_ex),
    'personnalise', exists (select 1 from public.er_parametres where etablissement_id = v_etab and niveaux is not null),
    'niveaux', (select coalesce(jsonb_agg(jsonb_build_object('niveau', n.niveau, 'classes', n.classes, 'examen', public._er_examen(v_etab, n.niveau),
                   'examen_defaut', public._er_examen_defaut(n.niveau)) order by n.ordre, n.niveau), '[]'::jsonb)
                from (select public._er_niveau(c.niveau, c.libelle) niveau, min(c.ordre) ordre,
                             jsonb_agg(c.libelle order by c.ordre, c.libelle) classes
                        from public.classes c where c.etablissement_id = v_etab group by 1) n),
    'campagnes', (select coalesce(jsonb_agg(public._er_campagne_json(c) order by c.trimestre), '[]'::jsonb)
                  from public.er_campagnes c where c.etablissement_id = v_etab and c.exercice_id = v_ex));
end $$;

/** Niveaux des classes d'examen (null ou tableau vide : retour à la détection automatique). */
create or replace function public.er_niveaux_definir(p_niveaux text[]) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); v text[];
begin
  select array_agg(distinct left(btrim(x), 50)) into v from unnest(coalesce(p_niveaux, '{}')) x where btrim(x) <> '';
  insert into public.er_parametres (etablissement_id, niveaux) values (v_etab, v)
  on conflict (etablissement_id) do update set niveaux = excluded.niveaux;
  return public.er_parametres();
end $$;

create or replace function public.er_campagne_enregistrer(p_trimestre int, p_ouverture date, p_cloture date) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); v_ex uuid := public._fs_exercice(v_etab); c public.er_campagnes;
begin
  if v_ex is null then raise exception 'Aucune année scolaire active.' using errcode = 'P0001'; end if;
  if p_trimestre not between 1 and 3 then raise exception 'Trimestre 1, 2 ou 3.' using errcode = 'P0001'; end if;
  if p_ouverture is null or p_cloture is null then raise exception 'Indiquez les dates d''ouverture et de clôture.' using errcode = 'P0001'; end if;
  if p_cloture < p_ouverture then raise exception 'La date de clôture précède la date d''ouverture.' using errcode = 'P0001'; end if;
  insert into public.er_campagnes (etablissement_id, exercice_id, trimestre, ouverture, cloture, cree_par)
  values (v_etab, v_ex, p_trimestre, p_ouverture, p_cloture, auth.uid())
  on conflict (exercice_id, trimestre) do update set ouverture = excluded.ouverture, cloture = excluded.cloture
  returning * into c;
  return public._er_campagne_json(c);
end $$;

create or replace function public.er_campagne_supprimer(p_id uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin();
begin
  if exists (select 1 from public.er_fiches where campagne_id = p_id and statut = 'publiee') then
    raise exception 'Des fiches ont déjà été publiées pour cette campagne : modifiez ses dates plutôt que de la supprimer.' using errcode = 'P0001'; end if;
  delete from public.er_campagnes where id = p_id and etablissement_id = v_etab;
  if not found then raise exception 'Campagne introuvable.' using errcode = 'P0001'; end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 5. Enseignant : une fiche par matière (toutes ses classes d'examen), saisie, envoi
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._er_fiche_json(f public.er_fiches) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', f.id, 'niveau', f.niveau, 'statut', f.statut, 'destinataire', f.destinataire, 'donnees', f.donnees,
    'motif_retour', f.motif_retour, 'publiee_le', f.publiee_le, 'maj_le', f.maj_le,
    'campagne', (select public._er_campagne_json(c) from public.er_campagnes c where c.id = f.campagne_id),
    'enseignant_id', f.enseignant_id, 'enseignant', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = f.enseignant_id),
    'matiere_id', f.matiere_id, 'matiere', (select m.libelle from public.matieres m where m.id = f.matiere_id),
    'section_id', f.section_id, 'section', (select x.libelle from public.sections x where x.id = f.section_id),
    'departement_id', f.departement_id, 'departement', (select d.nom from public.fs_departements d where d.id = f.departement_id),
    'historique', (select coalesce(jsonb_agg(jsonb_build_object('de', h.de, 'a', h.a, 'motif', h.motif, 'le', h.le,
                     'par', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = h.par)) order by h.le), '[]'::jsonb)
                   from public.er_historique h where h.fiche_id = f.id))
$$;

/** Tableau de bord : campagnes ouvertes, fiches à remplir (matières enseignées en classe d'examen), départements animés. */
create or replace function public.er_accueil() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); v_ex uuid := public._fs_exercice(moi.etablissement_id);
begin
  perform public._fs_initialiser(moi.etablissement_id);
  return jsonb_build_object(
    'admin', moi.role = 'admin',
    'departements_animes', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'nom', d.nom) order by d.nom), '[]'::jsonb)
                            from public.fs_departements d where d.etablissement_id = moi.etablissement_id and d.animateur_id = moi.id),
    'campagnes', (select coalesce(jsonb_agg(public._er_campagne_json(c) || jsonb_build_object('fiches', (
        select coalesce(jsonb_agg(jsonb_build_object('matiere_id', m.id, 'matiere', m.libelle,
                 'classes', (select coalesce(jsonb_agg(x ->> 'classe'), '[]'::jsonb) from jsonb_array_elements(public._er_classes(c.exercice_id, moi.id, m.id)) x),
                 'fiche', (select jsonb_build_object('id', f.id, 'statut', f.statut, 'destinataire', f.destinataire, 'motif_retour', f.motif_retour, 'maj_le', f.maj_le)
                             from public.er_fiches f where f.campagne_id = c.id and f.niveau = 'enseignant' and f.enseignant_id = moi.id and f.matiere_id = m.id))
                 order by m.libelle), '[]'::jsonb)
          from public.matieres m
         where exists (select 1 from public.attributions a join public.classes cl on cl.id = a.classe_id
                        where a.exercice_id = c.exercice_id and a.enseignant_id = moi.id and a.matiere_id = m.id
                          and public._er_examen(cl.etablissement_id, public._er_niveau(cl.niveau, cl.libelle)))))
        order by c.trimestre desc), '[]'::jsonb)
      from public.er_campagnes c where c.etablissement_id = moi.etablissement_id and c.exercice_id = v_ex and public._aujourdhui() >= c.ouverture));
end $$;

/** Ouvre la fiche d'une matière pour une campagne (créée au premier accès, une ligne par classe d'examen, cases vides). */
create or replace function public.er_fiche_ouvrir(p_campagne uuid, p_matiere uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); c public.er_campagnes := public._er_campagne(p_campagne, moi.etablissement_id);
        f public.er_fiches; v_classes jsonb; v_lignes jsonb := '[]'::jsonb; cl jsonb; o jsonb; k text;
begin
  if public._aujourdhui() < c.ouverture then raise exception 'La campagne n''est pas encore ouverte.' using errcode = 'P0001'; end if;
  v_classes := public._er_classes(c.exercice_id, moi.id, p_matiere);
  if jsonb_array_length(v_classes) = 0 then raise exception 'Vous n''enseignez pas cette matière dans une classe d''examen cette année.' using errcode = '42501'; end if;
  select * into f from public.er_fiches where campagne_id = c.id and niveau = 'enseignant' and enseignant_id = moi.id and matiere_id = p_matiere;
  if f.id is null then
    for cl in select value from jsonb_array_elements(v_classes) loop
      o := jsonb_build_object('classe_id', cl ->> 'classe_id');
      foreach k in array public._er_champs() loop o := o || jsonb_build_object(k, null); end loop;
      v_lignes := v_lignes || jsonb_build_array(o);
    end loop;
    insert into public.er_fiches (etablissement_id, campagne_id, niveau, enseignant_id, matiere_id, donnees, maj_par)
    values (moi.etablissement_id, c.id, 'enseignant', moi.id, p_matiere, public._er_nettoyer(jsonb_build_object('lignes', v_lignes), v_classes), moi.id)
    on conflict do nothing returning * into f;
    if f.id is null then
      select * into f from public.er_fiches where campagne_id = c.id and niveau = 'enseignant' and enseignant_id = moi.id and matiere_id = p_matiere;
    else
      perform public._er_historiser(f.id, null, 'brouillon', 'Création');
    end if;
  elsif f.statut <> 'publiee' then
    -- classes d'examen ajoutées depuis la création : nouvelles lignes vides, valeurs déjà saisies conservées
    for cl in select value from jsonb_array_elements(v_classes) loop
      if not exists (select 1 from jsonb_array_elements(f.donnees -> 'lignes') x where x ->> 'classe_id' = cl ->> 'classe_id') then
        o := jsonb_build_object('classe_id', cl ->> 'classe_id');
        foreach k in array public._er_champs() loop o := o || jsonb_build_object(k, null); end loop;
        v_lignes := v_lignes || jsonb_build_array(o);
      end if;
    end loop;
    if jsonb_array_length(v_lignes) > 0 then
      update public.er_fiches set donnees = public._er_nettoyer(jsonb_build_object('lignes', (f.donnees -> 'lignes') || v_lignes,
             'observations', f.donnees ->> 'observations'), v_classes) where id = f.id returning * into f;
    end if;
  end if;
  return public._er_fiche_json(f) || jsonb_build_object('classes', v_classes,
    'departement', (select jsonb_build_object('id', d.id, 'nom', d.nom, 'animateur', (select public._libelle(pp.nom, pp.prenom) from public.personnels pp where pp.id = d.animateur_id))
                      from public.fs_departements d where d.id = (public._fs_departement_de(p_matiere)).id),
    'modifiable', f.statut <> 'publiee');
end $$;

create or replace function public._er_ma_fiche(p_fiche uuid) returns public.er_fiches
language plpgsql stable security definer set search_path = '' as $$
declare f public.er_fiches;
begin
  select * into f from public.er_fiches where id = p_fiche and niveau = 'enseignant' and enseignant_id = auth.uid();
  if f.id is null then raise exception 'Fiche introuvable.' using errcode = 'P0001'; end if;
  return f;
end $$;

create or replace function public.er_fiche_enregistrer(p_fiche uuid, p_donnees jsonb, p_terminer boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare f public.er_fiches := public._er_ma_fiche(p_fiche); c public.er_campagnes; v jsonb; v_statut text;
begin
  if f.statut = 'publiee' then raise exception 'Fiche déjà publiée : elle ne peut plus être modifiée (l''animateur peut vous la renvoyer pour correction).' using errcode = 'P0001'; end if;
  select * into c from public.er_campagnes where id = f.campagne_id;
  v := public._er_nettoyer(p_donnees, public._er_classes(c.exercice_id, f.enseignant_id, f.matiere_id));
  if p_terminer then perform public._er_controler(v); end if;
  v_statut := case when p_terminer then 'terminee' when f.statut = 'a_corriger' then 'a_corriger' else 'brouillon' end;
  update public.er_fiches set donnees = v, statut = v_statut, maj_le = now(), maj_par = auth.uid() where id = f.id returning * into f;
  if p_terminer then perform public._er_historiser(f.id, 'brouillon', 'terminee'); end if;
  return public._er_fiche_json(f);
end $$;

create or replace function public.er_fiche_rouvrir(p_fiche uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare f public.er_fiches := public._er_ma_fiche(p_fiche);
begin
  if f.statut <> 'terminee' then return public._er_fiche_json(f); end if;
  update public.er_fiches set statut = 'brouillon', maj_le = now() where id = f.id returning * into f;
  return public._er_fiche_json(f);
end $$;

/** Publication : vers l'animateur pédagogique du département de la matière, sinon vers l'administration. */
create or replace function public.er_fiche_publier(p_fiche uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare f public.er_fiches := public._er_ma_fiche(p_fiche); d public.fs_departements; v_dest text;
begin
  if f.statut <> 'terminee' then raise exception 'Terminez la fiche et vérifiez l''aperçu avant de la publier.' using errcode = 'P0001'; end if;
  perform public._er_controler(f.donnees);
  d := public._fs_departement_de(f.matiere_id);
  v_dest := case when d.animateur_id is not null then 'animateur' else 'administration' end;
  update public.er_fiches set statut = 'publiee', destinataire = v_dest, departement_id = d.id, motif_retour = '', publiee_le = now(), publiee_par = auth.uid(),
         maj_le = now() where id = f.id returning * into f;
  perform public._er_historiser(f.id, 'terminee', 'publiee', case when v_dest = 'animateur' then 'Envoyée à l''animateur pédagogique (' || d.nom || ')' else 'Envoyée à l''administration' end);
  return public._er_fiche_json(f);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 6. Lecture, animateur pédagogique : suivi, renvoi, publication de la fiche du département
-- ---------------------------------------------------------------------------------------------------------
create or replace function public.er_fiche_lire(p_fiche uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); f public.er_fiches;
begin
  select * into f from public.er_fiches where id = p_fiche and etablissement_id = moi.etablissement_id;
  if f.id is null or not (f.enseignant_id = moi.id or moi.role = 'admin'
       or (f.niveau = 'enseignant' and f.statut = 'publiee' and public._fs_peut_animer(coalesce(f.departement_id, (public._fs_departement_de(f.matiere_id)).id)))
       or (f.niveau = 'departement' and public._fs_peut_animer(f.departement_id))) then
    raise exception 'Fiche introuvable.' using errcode = 'P0001';
  end if;
  return public._er_fiche_json(f);
end $$;

/** Lignes des fiches d'enseignants publiées pour les matières d'un département. */
create or replace function public._er_lignes_departement(p_campagne uuid, p_departement uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(l || jsonb_build_object('enseignant', public._libelle(p.nom, p.prenom), 'matiere', m.libelle, 'matiere_id', m.id, 'fiche_id', f.id)
                            order by m.libelle, l ->> 'niveau', l ->> 'classe'), '[]'::jsonb)
    from public.er_fiches f join public.fs_departements d on d.id = p_departement
    join public.personnels p on p.id = f.enseignant_id join public.matieres m on m.id = f.matiere_id,
    jsonb_array_elements(f.donnees -> 'lignes') l
   where f.campagne_id = p_campagne and f.niveau = 'enseignant' and f.statut = 'publiee' and f.matiere_id = any (d.matieres)
$$;

/** Fiches attendues (enseignant × matière enseignée en classe d'examen) d'un département et leur état. */
create or replace function public._er_attendues(p_campagne uuid, p_exercice uuid, p_matieres uuid[], p_section uuid default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('enseignant_id', z.enseignant_id, 'enseignant', public._libelle(p.nom, p.prenom),
           'matiere_id', z.matiere_id, 'matiere', m.libelle, 'classes', z.classes,
           'fiche', (select jsonb_build_object('id', f.id, 'statut', f.statut, 'publiee_le', f.publiee_le, 'motif_retour', f.motif_retour, 'destinataire', f.destinataire)
                       from public.er_fiches f where f.campagne_id = p_campagne and f.niveau = 'enseignant' and f.enseignant_id = z.enseignant_id and f.matiere_id = z.matiere_id),
           'departement', (public._fs_departement_de(z.matiere_id)).nom)
           order by m.libelle, p.nom), '[]'::jsonb)
    from (select a.enseignant_id, a.matiere_id, jsonb_agg(distinct c.libelle) classes
            from public.attributions a join public.classes c on c.id = a.classe_id
           where a.exercice_id = p_exercice and a.enseignant_id is not null and (p_matieres is null or a.matiere_id = any (p_matieres))
             and (p_section is null or c.section_id = p_section)
             and public._er_examen(c.etablissement_id, public._er_niveau(c.niveau, c.libelle))
           group by 1, 2) z
    join public.personnels p on p.id = z.enseignant_id join public.matieres m on m.id = z.matiere_id
$$;

create or replace function public.er_departement_suivi(p_campagne uuid, p_departement uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); c public.er_campagnes := public._er_campagne(p_campagne, moi.etablissement_id); d public.fs_departements;
begin
  select * into d from public.fs_departements where id = p_departement and etablissement_id = moi.etablissement_id;
  if d.id is null or not public._fs_peut_animer(d.id) then raise exception 'Réservé à l''animateur pédagogique du département.' using errcode = '42501'; end if;
  return jsonb_build_object('campagne', public._er_campagne_json(c), 'departement', jsonb_build_object('id', d.id, 'nom', d.nom,
      'animateur', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = d.animateur_id)),
    'attendues', public._er_attendues(c.id, c.exercice_id, d.matieres),
    'lignes', public._er_lignes_departement(c.id, d.id),
    'fiche', (select jsonb_build_object('id', f.id, 'statut', f.statut, 'publiee_le', f.publiee_le, 'donnees', f.donnees)
                from public.er_fiches f where f.campagne_id = c.id and f.niveau = 'departement' and f.departement_id = d.id));
end $$;

create or replace function public.er_fiche_renvoyer(p_fiche uuid, p_motif text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); f public.er_fiches;
begin
  select * into f from public.er_fiches where id = p_fiche and etablissement_id = moi.etablissement_id and niveau = 'enseignant';
  if f.id is null or not (moi.role = 'admin' or public._fs_peut_animer(coalesce(f.departement_id, (public._fs_departement_de(f.matiere_id)).id))) then
    raise exception 'Fiche introuvable.' using errcode = 'P0001'; end if;
  if f.statut <> 'publiee' then raise exception 'Seule une fiche publiée peut être renvoyée pour correction.' using errcode = 'P0001'; end if;
  if char_length(btrim(coalesce(p_motif, ''))) < 3 then raise exception 'Indiquez ce qu''il faut corriger.' using errcode = 'P0001'; end if;
  update public.er_fiches set statut = 'a_corriger', motif_retour = left(btrim(p_motif), 1000), maj_le = now() where id = f.id returning * into f;
  perform public._er_historiser(f.id, 'publiee', 'a_corriger', p_motif);
  return public._er_fiche_json(f);
end $$;

create or replace function public.er_departement_publier(p_campagne uuid, p_departement uuid, p_observations text default '') returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); c public.er_campagnes := public._er_campagne(p_campagne, moi.etablissement_id);
        d public.fs_departements; v_lignes jsonb; v_manq jsonb; f public.er_fiches; v_de text;
begin
  select * into d from public.fs_departements where id = p_departement and etablissement_id = moi.etablissement_id;
  if d.id is null or not public._fs_peut_animer(d.id) then raise exception 'Réservé à l''animateur pédagogique du département.' using errcode = '42501'; end if;
  v_lignes := public._er_lignes_departement(c.id, d.id);
  if jsonb_array_length(v_lignes) = 0 then raise exception 'Aucune fiche d''enseignant publiée : rien à compiler.' using errcode = 'P0001'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('enseignant', x ->> 'enseignant', 'matiere', x ->> 'matiere')), '[]'::jsonb) into v_manq
    from jsonb_array_elements(public._er_attendues(c.id, c.exercice_id, d.matieres)) x where coalesce(x -> 'fiche' ->> 'statut', '') <> 'publiee';
  select statut into v_de from public.er_fiches where campagne_id = c.id and niveau = 'departement' and departement_id = d.id;
  insert into public.er_fiches (etablissement_id, campagne_id, niveau, departement_id, statut, destinataire, donnees, publiee_le, publiee_par, maj_par)
  values (moi.etablissement_id, c.id, 'departement', d.id, 'publiee', 'administration',
          jsonb_build_object('lignes', v_lignes, 'manquantes', v_manq, 'observations', left(btrim(coalesce(p_observations, '')), 2000),
                             'animateur', public._libelle(moi.nom, moi.prenom)), now(), moi.id, moi.id)
  on conflict (campagne_id, departement_id) where niveau = 'departement'
  do update set donnees = excluded.donnees, statut = 'publiee', publiee_le = now(), publiee_par = moi.id, maj_le = now(), maj_par = moi.id
  returning * into f;
  perform public._er_historiser(f.id, v_de, 'publiee', 'Fiche du département publiée vers l''administration'
    || case when jsonb_array_length(v_manq) > 0 then ' (' || jsonb_array_length(v_manq) || ' fiche(s) manquante(s))' else '' end);
  return public._er_fiche_json(f);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 7. Administration : fiche de l'établissement (une ligne par niveau d'examen et par matière)
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._er_lignes_etablissement(p_campagne uuid, p_section uuid default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(l order by l ->> 'matiere', l ->> 'niveau', l ->> 'classe') filter (where p_section is null or l ->> 'section_id' = p_section::text), '[]'::jsonb) from (
    select l from public.er_fiches f, jsonb_array_elements(f.donnees -> 'lignes') l
     where f.campagne_id = p_campagne and f.niveau = 'departement' and f.statut = 'publiee'
    union all
    select l || jsonb_build_object('enseignant', public._libelle(p.nom, p.prenom), 'matiere', m.libelle, 'matiere_id', m.id, 'fiche_id', f.id)
      from public.er_fiches f join public.personnels p on p.id = f.enseignant_id join public.matieres m on m.id = f.matiere_id,
           jsonb_array_elements(f.donnees -> 'lignes') l
     where f.campagne_id = p_campagne and f.niveau = 'enseignant' and f.statut = 'publiee' and f.destinataire = 'administration') z
$$;

/** Agrégation par niveau d'examen et par matière : nombre de classes, effectif, sommes des présents, absents, moyennes ≥ 10. */
create or replace function public._er_agreger(p_lignes jsonb) returns jsonb
language sql stable security definer set search_path = '' as $$
  with x as (select l ->> 'matiere' matiere, l ->> 'niveau' niveau, l from jsonb_array_elements(coalesce(p_lignes, '[]'::jsonb)) l),
       g as (select niveau, matiere from x group by 1, 2)
  select coalesce(jsonb_agg(jsonb_build_object('niveau', t.niveau, 'matiere', t.matiere, 'classes', t.classes, 'effectif', t.effectif)
                            || coalesce(t.sommes, '{}'::jsonb) order by public._er_rang(t.niveau), t.ordre, t.niveau, t.matiere), '[]'::jsonb)
    from (select g.niveau, g.matiere,
            (select min(coalesce(c.ordre, 0)) from x left join public.classes c on c.id = (x.l ->> 'classe_id')::uuid where x.niveau = g.niveau) ordre,
            (select count(distinct x.l ->> 'classe_id') from x where x.matiere = g.matiere and x.niveau = g.niveau) classes,
            (select sum(q.e) from (select distinct on (x.l ->> 'classe_id') (x.l ->> 'effectif')::int e from x
                                    where x.matiere = g.matiere and x.niveau = g.niveau order by x.l ->> 'classe_id') q) effectif,
            (select jsonb_object_agg(z.k, z.s) from (select k, sum((x.l ->> k)::numeric) s from x, unnest(public._er_champs()) k
                                                      where x.matiere = g.matiere and x.niveau = g.niveau group by k) z) sommes
          from g) t
$$;

create or replace function public.er_etablissement_suivi(p_campagne uuid, p_section uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); c public.er_campagnes := public._er_campagne(p_campagne, v_etab);
begin
  if p_section is not null and not exists (select 1 from public.sections where id = p_section and etablissement_id = v_etab) then
    raise exception 'Section introuvable.' using errcode = 'P0001'; end if;
  return jsonb_build_object('campagne', public._er_campagne_json(c),
    'section', (select jsonb_build_object('id', x.id, 'libelle', x.libelle) from public.sections x where x.id = p_section),
    'sections', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'libelle', x.libelle,
                   'fiche', (select jsonb_build_object('statut', f.statut, 'publiee_le', f.publiee_le) from public.er_fiches f
                               where f.campagne_id = c.id and f.niveau = 'etablissement' and f.section_id = x.id)) order by x.ordre, x.libelle), '[]'::jsonb)
                 from public.sections x where x.etablissement_id = v_etab and exists (select 1 from public.classes cl where cl.section_id = x.id)),
    'departements', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'nom', d.nom,
        'animateur', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = d.animateur_id),
        'fiche', (select jsonb_build_object('id', f.id, 'statut', f.statut, 'publiee_le', f.publiee_le, 'manquantes', f.donnees -> 'manquantes')
                    from public.er_fiches f where f.campagne_id = c.id and f.niveau = 'departement' and f.departement_id = d.id)) order by d.nom), '[]'::jsonb)
      from public.fs_departements d where d.etablissement_id = v_etab and cardinality(d.matieres) > 0),
    'enseignants', public._er_attendues(c.id, c.exercice_id, null, p_section),
    'lignes_par_niveau', public._er_agreger(public._er_lignes_etablissement(c.id, p_section)),
    'fiche', (select jsonb_build_object('id', f.id, 'statut', f.statut, 'publiee_le', f.publiee_le, 'donnees', f.donnees)
                from public.er_fiches f where f.campagne_id = c.id and f.niveau = 'etablissement' and f.section_id is not distinct from p_section),
    'chef', (select nom_chef from public.etablissements where id = v_etab));
end $$;

create or replace function public.er_etablissement_publier(p_campagne uuid, p_options jsonb default '{}'::jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); c public.er_campagnes := public._er_campagne(p_campagne, v_etab); v_lignes jsonb; f public.er_fiches; v_de text;
        v_section uuid;
begin
  begin v_section := nullif(p_options ->> 'section_id', '')::uuid; exception when others then v_section := null; end;
  if v_section is not null and not exists (select 1 from public.sections where id = v_section and etablissement_id = v_etab) then
    raise exception 'Section introuvable.' using errcode = 'P0001'; end if;
  v_lignes := public._er_agreger(public._er_lignes_etablissement(c.id, v_section));
  if jsonb_array_length(v_lignes) = 0 then raise exception 'Aucune fiche reçue : rien à compiler.' using errcode = 'P0001'; end if;
  select statut into v_de from public.er_fiches where campagne_id = c.id and niveau = 'etablissement' and section_id is not distinct from v_section;
  insert into public.er_fiches (etablissement_id, campagne_id, niveau, section_id, statut, destinataire, donnees, publiee_le, publiee_par, maj_par)
  values (v_etab, c.id, 'etablissement', v_section, 'publiee', 'administration',
          jsonb_build_object('lignes', v_lignes, 'observations', left(btrim(coalesce(p_options ->> 'observations', '')), 2000),
                             'signature', coalesce((p_options ->> 'signature')::boolean, false), 'cachet', coalesce((p_options ->> 'cachet')::boolean, false),
                             'section', (select libelle from public.sections where id = v_section),
                             'chef', (select nom_chef from public.etablissements where id = v_etab)), now(), auth.uid(), auth.uid())
  on conflict (campagne_id, coalesce(section_id, '00000000-0000-0000-0000-000000000000'::uuid)) where niveau = 'etablissement'
  do update set donnees = excluded.donnees, statut = 'publiee', publiee_le = now(), publiee_par = auth.uid(), maj_le = now(), maj_par = auth.uid()
  returning * into f;
  perform public._er_historiser(f.id, v_de, 'publiee', 'Fiche ' || coalesce('de la section ' || (f.donnees ->> 'section'), 'de l''établissement') || ' publiée');
  return public._er_fiche_json(f);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 8. Notifications (bulle commune aux fiches statistiques : clés préfixées « er: »)
-- ---------------------------------------------------------------------------------------------------------
create or replace function public.er_alertes() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); v_ex uuid := public._fs_exercice(moi.etablissement_id); v jsonb := '[]'::jsonb;
begin
  v := v || coalesce((select jsonb_agg(jsonb_build_object('cle', 'er:ouverture:' || c.id, 'type', 'ouverture', 'campagne_id', c.id,
            'message', format('Fiches des évaluations régionales du trimestre %s attendues jusqu''au %s', c.trimestre, to_char(c.cloture, 'DD/MM/YYYY'))))
      from public.er_campagnes c
     where c.etablissement_id = moi.etablissement_id and c.exercice_id = v_ex and public._aujourdhui() between c.ouverture and c.cloture
       and exists (select 1 from jsonb_array_elements(public._er_attendues(c.id, c.exercice_id, null)) x
                    where (x ->> 'enseignant_id')::uuid = moi.id and coalesce(x -> 'fiche' ->> 'statut', '') <> 'publiee')), '[]'::jsonb);
  v := v || coalesce((select jsonb_agg(jsonb_build_object('cle', 'er:retour:' || f.id || ':' || extract(epoch from f.maj_le)::bigint, 'type', 'retour', 'campagne_id', f.campagne_id,
            'message', format('Fiche des évaluations régionales de %s renvoyée pour correction : %s', (select libelle from public.matieres where id = f.matiere_id), f.motif_retour)))
      from public.er_fiches f where f.enseignant_id = moi.id and f.niveau = 'enseignant' and f.statut = 'a_corriger'), '[]'::jsonb);
  v := v || coalesce((select jsonb_agg(jsonb_build_object('cle', 'er:recue:' || f.id || ':' || extract(epoch from f.publiee_le)::bigint, 'type', 'recue', 'campagne_id', f.campagne_id,
            'departement_id', d.id, 'message', format('Fiche des évaluations régionales reçue : %s (%s)', public._libelle(p.nom, p.prenom),
                                                       (select libelle from public.matieres where id = f.matiere_id))))
      from public.er_fiches f join public.fs_departements d on d.id = f.departement_id join public.personnels p on p.id = f.enseignant_id
     where d.animateur_id = moi.id and f.niveau = 'enseignant' and f.statut = 'publiee' and f.destinataire = 'animateur'), '[]'::jsonb);
  if moi.role = 'admin' then
    v := v || coalesce((select jsonb_agg(jsonb_build_object('cle', 'er:admin:' || f.id || ':' || extract(epoch from f.publiee_le)::bigint, 'type', 'recue_admin', 'campagne_id', f.campagne_id,
              'message', case when f.niveau = 'departement' then format('Évaluations régionales : fiche du département %s reçue', (select nom from public.fs_departements where id = f.departement_id))
                              else format('Fiche des évaluations régionales reçue : %s (%s)', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = f.enseignant_id),
                                          (select libelle from public.matieres where id = f.matiere_id)) end))
        from public.er_fiches f join public.er_campagnes c on c.id = f.campagne_id
       where f.etablissement_id = moi.etablissement_id and c.exercice_id = v_ex and f.statut = 'publiee'
         and (f.niveau = 'departement' or (f.niveau = 'enseignant' and f.destinataire = 'administration'))), '[]'::jsonb);
  end if;
  return jsonb_build_object('alertes', (select coalesce(jsonb_agg(a || jsonb_build_object('lue', exists (select 1 from public.fs_lus l where l.personnel_id = moi.id and l.cle = a ->> 'cle'))), '[]'::jsonb)
                                         from jsonb_array_elements(v) a),
                            'non_lues', (select count(*) from jsonb_array_elements(v) a where not exists (select 1 from public.fs_lus l where l.personnel_id = moi.id and l.cle = a ->> 'cle')));
end $$;

create or replace function public.er_alertes_lues() returns void
language plpgsql volatile security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi();
begin
  insert into public.fs_lus (personnel_id, cle) select moi.id, a ->> 'cle' from jsonb_array_elements(public.er_alertes() -> 'alertes') a
  on conflict do nothing;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 9. Délégations : type de campagne (fiches pédagogiques existantes ou évaluations régionales)
-- ---------------------------------------------------------------------------------------------------------
alter table public.inst_campagnes add column if not exists type text not null default 'pedagogique';
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'inst_campagnes_type_check') then
    alter table public.inst_campagnes add constraint inst_campagnes_type_check check (type in ('pedagogique', 'regionale'));
  end if;
end $$;
drop index if exists public.inst_campagnes_unique_perimetre;
create unique index inst_campagnes_unique_perimetre on public.inst_campagnes (niveau, type, exercice_libelle, periode,
  coalesce(departement_id, '00000000-0000-0000-0000-000000000000'::uuid), coalesce(region_id, '00000000-0000-0000-0000-000000000000'::uuid));

create or replace function public._inst_type_libelle(p_type text, p_niveau text) returns text
language sql immutable set search_path = '' as $$
  select case when p_type = 'regionale' then case when p_niveau = 'etablissement' then 'résultats des évaluations régionales '
                                                  else 'synthèse des évaluations régionales ' end
              when p_niveau = 'etablissement' then 'fiche statistique ' else 'synthèse départementale ' end
$$;

create or replace function public._inst_campagne_applicable(c public.inst_campagnes, p_departement uuid, p_region uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(case
    when c.id is null then false
    when c.niveau = 'etablissement' then c.departement_id = p_departement
      or (c.departement_id is null and not exists (select 1 from public.inst_campagnes x where x.niveau = 'etablissement' and x.departement_id = p_departement
                                                    and x.type = c.type and x.exercice_libelle = c.exercice_libelle and x.periode = c.periode))
    when c.niveau = 'departement' then c.region_id = p_region
      or (c.region_id is null and not exists (select 1 from public.inst_campagnes x where x.niveau = 'departement' and x.region_id = p_region
                                               and x.type = c.type and x.exercice_libelle = c.exercice_libelle and x.periode = c.periode))
    else c.departement_id is null and c.region_id is null end, false)
$$;

create or replace function public._inst_campagne_pour(p_niveau text, p_exercice text, p_periode text, p_departement uuid, p_region uuid, p_type text) returns public.inst_campagnes
language sql stable security definer set search_path = '' as $$
  select c.* from public.inst_campagnes c
   where c.niveau = p_niveau and c.type = coalesce(p_type, 'pedagogique') and c.exercice_libelle = p_exercice and c.periode = p_periode
     and public._inst_campagne_applicable(c, p_departement, p_region)
   order by (c.departement_id is not null or c.region_id is not null) desc limit 1
$$;
create or replace function public._inst_campagne_pour(p_niveau text, p_exercice text, p_periode text, p_departement uuid, p_region uuid) returns public.inst_campagnes
language sql stable security definer set search_path = '' as $$
  select * from public._inst_campagne_pour(p_niveau, p_exercice, p_periode, p_departement, p_region, 'pedagogique')
$$;

create or replace function public._inst_campagne_json(c public.inst_campagnes) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'niveau', c.niveau, 'type', c.type, 'exercice', c.exercice_libelle, 'periode', c.periode, 'ouverture', c.ouverture,
           'echeance', c.echeance, 'prolongation', c.prolongation, 'echeance_effective', public._inst_echeance(c), 'ouvert', c.ouvert,
           'alertes_jours', c.alertes_jours,
           'etat', case when not c.ouvert then 'fermee' when public._aujourdhui() < c.ouverture then 'a_venir'
                        when public._aujourdhui() > public._inst_echeance(c) then 'echue' else 'ouverte' end,
           'nationale', c.departement_id is null and c.region_id is null,
           'departement_id', c.departement_id, 'departement', (select nom from public.inst_departements where id = c.departement_id),
           'region_id', c.region_id, 'region', (select nom from public.inst_regions where id = c.region_id),
           'auteur', (select nom from public.inst_delegations where id = c.delegation_id))
$$;

-- validation : le type s'ajoute aux champs contrôlés
do $$ begin
  if to_regprocedure('public._inst_campagne_valider_base(jsonb)') is null then
    alter function public._inst_campagne_valider(jsonb) rename to _inst_campagne_valider_base;
  end if;
end $$;
create or replace function public._inst_campagne_valider(p jsonb) returns jsonb
language plpgsql stable set search_path = '' as $$
begin
  if coalesce(nullif(p ->> 'type', ''), 'pedagogique') not in ('pedagogique', 'regionale') then
    raise exception 'Type de campagne inconnu (fiches pédagogiques ou évaluations régionales).' using errcode = 'P0001';
  end if;
  return public._inst_campagne_valider_base(p) || jsonb_build_object('type', coalesce(nullif(p ->> 'type', ''), 'pedagogique'));
end $$;

create or replace function public._inst_campagne_ecrire(p jsonb, p_departement uuid, p_region uuid, p_delegation uuid) returns public.inst_campagnes
language plpgsql volatile security definer set search_path = '' as $$
declare v jsonb := public._inst_campagne_valider(p); v_id uuid := nullif(p ->> 'id', '')::uuid; c public.inst_campagnes; v_al smallint[];
begin
  select array_agg(x::smallint) into v_al from jsonb_array_elements_text(v -> 'alertes') x;
  if v_id is null then
    begin
      insert into public.inst_campagnes (niveau, type, exercice_libelle, periode, ouverture, echeance, prolongation, ouvert, alertes_jours, departement_id, region_id, delegation_id)
      values (v ->> 'niveau', v ->> 'type', v ->> 'exercice', v ->> 'periode', (v ->> 'ouverture')::date, (v ->> 'echeance')::date, (v ->> 'prolongation')::date,
              (v ->> 'ouvert')::boolean, v_al, p_departement, p_region, p_delegation)
      returning * into c;
    exception when unique_violation then
      raise exception 'Une campagne existe déjà pour cette année scolaire, cette période et ce type de fiche : modifiez-la dans le tableau.' using errcode = 'P0001';
    end;
  else
    update public.inst_campagnes set ouverture = (v ->> 'ouverture')::date, echeance = (v ->> 'echeance')::date, prolongation = (v ->> 'prolongation')::date,
           ouvert = (v ->> 'ouvert')::boolean, alertes_jours = v_al
     where id = v_id and departement_id is not distinct from p_departement and region_id is not distinct from p_region
     returning * into c;
    if c.id is null then raise exception 'Campagne introuvable dans votre périmètre.' using errcode = 'P0001'; end if;
  end if;
  return c;
end $$;

create or replace function public._inst_campagne_annoncer(c public.inst_campagnes, p_nouvelle boolean, p_auteur text) returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare v_titre text; v_corps text; r record; n integer := 0;
begin
  v_titre := case when p_nouvelle then 'Nouvelle campagne' when not c.ouvert then 'Campagne fermée' else 'Calendrier modifié' end
          || ' : ' || public._inst_type_libelle(c.type, c.niveau) || upper(c.periode) || ' ' || c.exercice_libelle;
  v_corps := 'Ouverture le ' || to_char(c.ouverture, 'DD/MM/YYYY') || ', échéance le ' || to_char(public._inst_echeance(c), 'DD/MM/YYYY')
          || case when c.prolongation is not null then ' (prolongée)' else '' end || '. Fixée par ' || coalesce(p_auteur, 'NexIA School') || '.';
  if c.niveau = 'etablissement' then
    for r in select e.id from public.etablissements e
              where e.rattachement_statut in ('declare', 'verifie')
                and (e.departement_id = c.departement_id
                     or (c.departement_id is null and e.departement_id is not null and public._inst_campagne_applicable(c, e.departement_id,
                           (select region_id from public.inst_departements where id = e.departement_id))
                         and exists (select 1 from public.inst_delegations d where d.niveau = 'departement' and d.departement_id = e.departement_id and d.actif))) loop
      perform public._inst_notifier(r.id, null, 'campagne', v_titre, v_corps, '/fiches-statistiques', c.id); n := n + 1;
    end loop;
  elsif c.niveau = 'departement' then
    for r in select d.id from public.inst_delegations d
              where d.niveau = 'departement' and d.actif and (d.region_id = c.region_id or (c.region_id is null and public._inst_campagne_applicable(c, d.departement_id, d.region_id))) loop
      perform public._inst_notifier(null, r.id, 'campagne', v_titre, v_corps, '/institution/synthese', c.id); n := n + 1;
    end loop;
  end if;
  return n;
end $$;

create or replace function public.inst_campagne_enregistrer(p jsonb) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); dl public.inst_delegations; v_niv text; c public.inst_campagnes; v_avant public.inst_campagnes;
        v_id uuid := nullif(p ->> 'id', '')::uuid; v_dep uuid; v_reg uuid;
begin
  if m.role <> 'titulaire' then raise exception 'Seul le titulaire de la délégation fixe le calendrier des campagnes.' using errcode = '42501'; end if;
  select * into dl from public.inst_delegations where id = m.delegation_id;
  v_niv := public._inst_niveau_gere(dl);
  if v_niv is null then raise exception 'Niveau de délégation inconnu.' using errcode = 'P0001'; end if;
  v_dep := case when v_niv = 'etablissement' then dl.departement_id end;
  v_reg := case when v_niv = 'departement' then dl.region_id end;
  if v_id is not null then
    select * into v_avant from public.inst_campagnes where id = v_id and delegation_id = dl.id
       and departement_id is not distinct from v_dep and region_id is not distinct from v_reg;
    if v_avant.id is null then raise exception 'Cette campagne n''a pas été créée par votre délégation : elle ne peut pas être modifiée ici.' using errcode = '42501'; end if;
    c := public._inst_campagne_ecrire(p || jsonb_build_object('niveau', v_niv, 'type', v_avant.type, 'exercice', v_avant.exercice_libelle, 'periode', v_avant.periode,
                                        'ouvert', coalesce(p -> 'ouvert', to_jsonb(v_avant.ouvert))), v_dep, v_reg, dl.id);
  else
    if exists (select 1 from public.inst_campagnes n join public.inst_fiches f on f.campagne_id = n.id
                where n.niveau = v_niv and n.departement_id is null and n.region_id is null and n.type = coalesce(nullif(p ->> 'type', ''), 'pedagogique')
                  and n.exercice_libelle = btrim(coalesce(p ->> 'exercice', '')) and n.periode = p ->> 'periode'
                  and ((v_niv = 'etablissement' and f.departement_id = dl.departement_id) or (v_niv = 'departement' and f.region_id = dl.region_id))) then
      raise exception 'Une campagne nationale est déjà en cours pour cette période et des fiches y ont été commencées dans votre circonscription : elle reste la référence.'
        using errcode = 'P0001';
    end if;
    c := public._inst_campagne_ecrire(p || jsonb_build_object('niveau', v_niv), v_dep, v_reg, dl.id);
  end if;
  if v_avant.id is null or v_avant.ouverture <> c.ouverture or public._inst_echeance(v_avant) <> public._inst_echeance(c) or v_avant.ouvert <> c.ouvert then
    perform public._inst_campagne_annoncer(c, v_avant.id is null, dl.nom);
  end if;
  perform public._inst_journaliser(case when v_avant.id is null then 'campagne créée' else 'campagne modifiée' end, 'inst_campagne', c.id, p);
  return c.id;
end $$;

create or replace function public.console_inst_campagne(p jsonb) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare c public.inst_campagnes; v_avant public.inst_campagnes; v_id uuid := nullif(p ->> 'id', '')::uuid;
begin
  perform public._exiger_proprietaire();
  if v_id is not null then
    select * into v_avant from public.inst_campagnes where id = v_id;
    if v_avant.id is null then raise exception 'Campagne introuvable.' using errcode = 'P0001'; end if;
    c := public._inst_campagne_ecrire(p || jsonb_build_object('niveau', v_avant.niveau, 'type', v_avant.type, 'exercice', v_avant.exercice_libelle, 'periode', v_avant.periode,
                                        'ouvert', coalesce(p -> 'ouvert', to_jsonb(v_avant.ouvert))),
                                      v_avant.departement_id, v_avant.region_id, v_avant.delegation_id);
  else
    c := public._inst_campagne_ecrire(p, null, null, null);
  end if;
  if v_avant.id is null or v_avant.ouverture <> c.ouverture or public._inst_echeance(v_avant) <> public._inst_echeance(c) or v_avant.ouvert <> c.ouvert then
    perform public._inst_campagne_annoncer(c, v_avant.id is null, coalesce((select nom from public.inst_delegations where id = c.delegation_id), 'NexIA School'));
  end if;
  perform public._inst_journaliser('campagne', 'inst_campagne', c.id, p);
  return c.id;
end $$;

-- --- Contenu d'une fiche « évaluations régionales » : nettoyage, indicateurs (même consolidation pondérée que les autres fiches) ---
do $$ begin
  if to_regprocedure('public._inst_nettoyer_pedagogique(jsonb)') is null then
    alter function public._inst_nettoyer(jsonb) rename to _inst_nettoyer_pedagogique;
  end if;
  if to_regprocedure('public._inst_indicateurs_pedagogique(jsonb)') is null then
    alter function public._inst_indicateurs(jsonb) rename to _inst_indicateurs_pedagogique;
  end if;
end $$;

create or replace function public._inst_nettoyer_regionale(p jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare v_lignes jsonb := '[]'; e jsonb; k text; o jsonb; n integer := 0;
        champs text[] := array['classes', 'effectif', 'pres_f', 'pres_g', 'abs_f', 'abs_g', 'moy_f', 'moy_g'];
begin
  p := coalesce(p, '{}');
  if jsonb_typeof(p -> 'lignes') = 'array' then
    for e in select value from jsonb_array_elements(p -> 'lignes') loop
      n := n + 1;
      if n > 1500 then raise exception 'Trop de lignes (1 500 au maximum).' using errcode = 'P0001'; end if;
      o := jsonb_build_object('niveau', left(coalesce(e ->> 'niveau', ''), 60), 'discipline', left(coalesce(e ->> 'discipline', ''), 100),
                              'source', case when e ->> 'source' = 'auto' then 'auto' else 'manuel' end);
      foreach k in array champs loop
        o := o || jsonb_build_object(k, case when jsonb_typeof(e -> k) = 'number' then e -> k else 'null'::jsonb end);
      end loop;
      v_lignes := v_lignes || o;
    end loop;
  end if;
  return jsonb_build_object('type', 'regionale', 'lignes', v_lignes,
    'sources', case when jsonb_typeof(p -> 'sources') = 'object' then p -> 'sources' else '{}'::jsonb end,
    'responsable', left(coalesce(p ->> 'responsable', ''), 150),
    'observations', left(coalesce(p ->> 'observations', ''), 4000),
    'difficultes', left(coalesce(p ->> 'difficultes', ''), 4000),
    'recommandations', left(coalesce(p ->> 'recommandations', ''), 4000));
end $$;

/** Indicateurs : taux de réussite (moyennes ≥ 10 ÷ présents) filles, garçons, total ; taux de présence ; par niveau et matière. */
create or replace function public._inst_indicateurs_regionale(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_ind jsonb; v_disc jsonb; v_anom jsonb; v_nb integer; v_s jsonb;
begin
  with l as (select o idx, e, coalesce(nullif(btrim(e ->> 'niveau'), ''), '?') || ' — ' || coalesce(nullif(btrim(e ->> 'discipline'), ''), '(sans matière)') cle,
                    public._inst_val(e -> 'pres_f') pf, public._inst_val(e -> 'pres_g') pg, public._inst_val(e -> 'abs_f') af, public._inst_val(e -> 'abs_g') ag,
                    public._inst_val(e -> 'moy_f') mf, public._inst_val(e -> 'moy_g') mg
               from jsonb_array_elements(case when jsonb_typeof(p -> 'lignes') = 'array' then p -> 'lignes' else '[]'::jsonb end) with ordinality x(e, o)),
       c as (select l.*, (pf is null or pg is null or af is null or ag is null or mf is null or mg is null) nul from l),
       d as (select idx, cle, nul, code, n, den from c cross join lateral (values ('reussite_filles', mf, pf), ('reussite_garcons', mg, pg),
                                                                             ('reussite_total', mf + mg, pf + pg), ('presence', pf + pg, pf + pg + af + ag)) v(code, n, den))
  select (select count(*) from c),
         (select jsonb_object_agg(code, jsonb_build_object('num', s_n, 'den', s_d, 'taux', public._inst_taux(s_n, s_d), 'lignes', nb, 'manquantes', manq))
            from (select code, sum(n) filter (where not nul) s_n, sum(den) filter (where not nul) s_d, count(*) filter (where not nul) nb,
                         count(*) filter (where nul) manq from d group by code) s),
         (select jsonb_object_agg(cle, x) from (select cle, jsonb_object_agg(code, jsonb_build_object('num', s_n, 'den', s_d)) x
            from (select cle, code, sum(n) s_n, sum(den) s_d from d where not nul group by cle, code) s group by cle) t),
         (select coalesce(jsonb_agg(a order by (a ->> 'ligne')::int nulls last), '[]'::jsonb) from (
            select jsonb_build_object('niveau', 'bloquant', 'code', 'negatif', 'ligne', idx, 'message', 'Valeur négative (ligne ' || idx || ')') a
              from c where least(pf, pg, af, ag, mf, mg) < 0
            union all
            select jsonb_build_object('niveau', 'bloquant', 'code', 'incoherent', 'ligne', idx,
                     'message', 'Moyennes ≥ 10 supérieures au nombre de présents (ligne ' || idx || ')') a
              from c where not nul and (mf > pf or mg > pg)
            union all
            select jsonb_build_object('niveau', 'info', 'code', 'manquant', 'message', count(*) || ' ligne(s) incomplète(s) exclue(s) du calcul') a
              from c where nul having count(*) > 0) z),
         (select jsonb_build_object('presents', sum(pf + pg), 'absents', sum(af + ag), 'moyennes', sum(mf + mg), 'classes', sum(public._inst_val(e -> 'classes')))
            from c where not nul)
    into v_nb, v_ind, v_disc, v_anom, v_s;
  return jsonb_build_object('type', 'regionale', 'indicateurs', coalesce(v_ind, '{}'::jsonb), 'par_discipline', coalesce(v_disc, '{}'::jsonb),
    'synthese', coalesce(v_s, '{}'::jsonb), 'lignes', v_nb,
    'observations', char_length(btrim(coalesce(p ->> 'observations', ''))) > 0,
    'periodes_manquantes', '[]'::jsonb, 'anomalies', coalesce(v_anom, '[]'::jsonb));
end $$;

create or replace function public._inst_nettoyer(p jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select case when p ->> 'type' = 'regionale' then public._inst_nettoyer_regionale(p) else public._inst_nettoyer_pedagogique(p) end
$$;
create or replace function public._inst_indicateurs(p jsonb) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when p ->> 'type' = 'regionale' then public._inst_indicateurs_regionale(p) else public._inst_indicateurs_pedagogique(p) end
$$;

/** Pré-remplissage de la fiche transmise à la DDES : fiche « évaluations régionales » publiée de l'établissement (ensemble), trimestre donné. */
create or replace function public._inst_preremplir_regionale(p_etab uuid, p_exercice text, p_periode text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare f public.er_fiches; v_lignes jsonb := '[]'::jsonb;
begin
  if p_periode ~ '^t[1-3]$' then
    select f2.* into f from public.er_fiches f2 join public.er_campagnes c on c.id = f2.campagne_id join public.exercices e on e.id = c.exercice_id
     where f2.etablissement_id = p_etab and f2.niveau = 'etablissement' and f2.section_id is null and f2.statut = 'publiee' and e.libelle = p_exercice
       and c.trimestre = substr(p_periode, 2, 1)::smallint;
    if f.id is not null then
      select coalesce(jsonb_agg(jsonb_build_object('niveau', l ->> 'niveau', 'discipline', l ->> 'matiere', 'source', 'auto',
               'classes', l -> 'classes', 'effectif', l -> 'effectif', 'pres_f', l -> 'pres_f', 'pres_g', l -> 'pres_g',
               'abs_f', l -> 'abs_f', 'abs_g', l -> 'abs_g', 'moy_f', l -> 'moy_f', 'moy_g', l -> 'moy_g')), '[]'::jsonb)
        into v_lignes from jsonb_array_elements(f.donnees -> 'lignes') l;
    end if;
  end if;
  return public._inst_nettoyer_regionale(jsonb_build_object('lignes', v_lignes,
    'sources', jsonb_build_object('lignes', case when f.id is null then 'manquante' else 'fiche_interne' end, 'fiche_interne_id', f.id),
    'responsable', (select nom_chef from public.etablissements where id = p_etab)));
end $$;

create or replace function public.inst_fiche_preparer(p_campagne uuid) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); c public.inst_campagnes; v_id uuid; e public.etablissements; v_reg uuid;
begin
  select * into e from public.etablissements where id = v_etab;
  select region_id into v_reg from public.inst_departements where id = e.departement_id;
  select * into c from public.inst_campagnes where id = p_campagne and niveau = 'etablissement';
  select id into v_id from public.inst_fiches where niveau = 'etablissement' and etablissement_id = v_etab and campagne_id = c.id;
  if v_id is not null then return v_id; end if;
  if c.id is null or not c.ouvert or not public._inst_campagne_applicable(c, e.departement_id, v_reg) then
    raise exception 'Campagne fermée ou introuvable.' using errcode = 'P0001';
  end if;
  if public._aujourdhui() < c.ouverture then raise exception 'La campagne n''est pas encore ouverte.' using errcode = 'P0001'; end if;
  insert into public.inst_fiches (niveau, campagne_id, etablissement_id, departement_id, region_id, exercice_libelle, periode, brouillon, maj_par)
  values ('etablissement', c.id, v_etab, e.departement_id, v_reg, c.exercice_libelle, c.periode,
          case when c.type = 'regionale' then public._inst_preremplir_regionale(v_etab, c.exercice_libelle, c.periode)
               else public._inst_preremplir(v_etab, c.exercice_libelle, c.periode) end, auth.uid())
  on conflict (etablissement_id, campagne_id) where niveau = 'etablissement' do nothing
  returning id into v_id;
  if v_id is null then
    return (select id from public.inst_fiches where niveau = 'etablissement' and etablissement_id = v_etab and campagne_id = c.id);
  end if;
  insert into public.inst_fiche_statuts (fiche_id, de, a, par, motif) values (v_id, null, 'brouillon', auth.uid(), 'Création (pré-remplissage)');
  return v_id;
end $$;

/** Synthèse d'une délégation : le brouillon porte le type de la campagne (évaluations régionales ou fiches pédagogiques). */
create or replace function public.inst_synthese_preparer(p_campagne uuid) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger('synthese'); dl public.inst_delegations; c public.inst_campagnes; v_id uuid;
begin
  select * into dl from public.inst_delegations where id = m.delegation_id;
  c := public._inst_campagne_delegation(p_campagne, dl, dl.niveau);
  if c.id is null or not c.ouvert then raise exception 'Campagne fermée ou introuvable.' using errcode = 'P0001'; end if;
  select id into v_id from public.inst_fiches where delegation_id = dl.id and campagne_id = c.id;
  if v_id is not null then return v_id; end if;
  insert into public.inst_fiches (niveau, campagne_id, delegation_id, departement_id, region_id, exercice_libelle, periode, brouillon, maj_par)
  values (dl.niveau, c.id, dl.id, dl.departement_id, dl.region_id, c.exercice_libelle, c.periode,
          jsonb_build_object('responsable', btrim(m.prenom || ' ' || m.nom), 'observations', '', 'difficultes', '', 'recommandations', '')
            || case when c.type = 'regionale' then '{"type": "regionale"}'::jsonb else '{}'::jsonb end, auth.uid())
  on conflict (delegation_id, campagne_id) where niveau <> 'etablissement' do nothing
  returning id into v_id;
  if v_id is null then return (select id from public.inst_fiches where delegation_id = dl.id and campagne_id = c.id); end if;
  insert into public.inst_fiche_statuts (fiche_id, de, a, par, motif) values (v_id, null, 'brouillon', auth.uid(), 'Création');
  return v_id;
end $$;

/** Publication : la campagne de rattachement est cherchée parmi celles du même type. */
create or replace function public.inst_fiche_publier(p_fiche uuid, p_confirmer boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare f public.inst_fiches; c public.inst_campagnes; e public.etablissements; v_dest uuid; v_ind jsonb; v_anom jsonb; v_n integer; v_retard boolean;
        m public.inst_membres; dl public.inst_delegations; v_etab_c public.inst_campagnes; v_vers uuid[]; v_attendus integer; v_id uuid;
begin
  if public._inst_acces_fiche(p_fiche) <> 'proprietaire' then raise exception 'Seul l''auteur de la fiche peut la publier.' using errcode = '42501'; end if;
  select * into f from public.inst_fiches where id = p_fiche for update;
  if f.statut not in ('brouillon', 'prete', 'correction_demandee', 'corrigee') then raise exception 'Cette version est déjà publiée.' using errcode = 'P0001'; end if;
  select * into c from public.inst_campagnes where id = f.campagne_id;
  if f.niveau = 'etablissement' then
    select * into e from public.etablissements where id = f.etablissement_id;
    if e.departement_id is null or e.rattachement_statut <> 'verifie' then
      raise exception 'Le rattachement administratif de votre établissement (région, département) doit être renseigné et vérifié avant toute publication.' using errcode = 'P0001';
    end if;
    -- la fiche suit la campagne qui s'applique au département actuel (changement de département, campagne départementale créée entre-temps)
    v_etab_c := public._inst_campagne_pour('etablissement', f.exercice_libelle, f.periode, e.departement_id,
                                           (select region_id from public.inst_departements where id = e.departement_id), c.type);
    if v_etab_c.id is null then
      raise exception 'Aucune campagne de votre département ne correspond à cette période : la fiche ne peut pas être transmise. Elle reste enregistrée.' using errcode = 'P0001';
    end if;
    if v_etab_c.id <> c.id then
      if exists (select 1 from public.inst_fiches x where x.niveau = 'etablissement' and x.etablissement_id = e.id and x.campagne_id = v_etab_c.id) then
        raise exception 'Une autre fiche existe déjà pour la campagne de votre département sur cette période : publiez celle-ci.' using errcode = 'P0001';
      end if;
      update public.inst_fiches set campagne_id = v_etab_c.id where id = f.id;
      c := v_etab_c;
    end if;
  end if;
  if not c.ouvert then raise exception 'La campagne est fermée : la publication n''est plus possible.' using errcode = 'P0001'; end if;
  v_retard := public._aujourdhui() > public._inst_echeance(c);

  if f.niveau = 'etablissement' then
    v_dest := public._inst_delegation_etablissement(e.id);
    if v_dest is null then
      raise exception 'Aucune délégation départementale active n''est encore enregistrée pour votre département : la fiche ne peut pas être transmise. Elle reste enregistrée.' using errcode = 'P0001';
    end if;
    v_ind := public._inst_indicateurs(f.brouillon);
    update public.inst_fiches set departement_id = e.departement_id, region_id = (select region_id from public.inst_departements where id = e.departement_id) where id = f.id;
  else
    m := public._inst_exiger('synthese');
    select * into dl from public.inst_delegations where id = f.delegation_id;
    if f.niveau = 'departement' then
      v_etab_c := public._inst_campagne_pour('etablissement', f.exercice_libelle, f.periode, dl.departement_id, dl.region_id, c.type);
      select array_agg(v.id) into v_vers from public.inst_fiches fe
        join lateral (select id from public.inst_fiche_versions where fiche_id = fe.id and destinataire_id = dl.id order by version desc limit 1) v on true
       where fe.niveau = 'etablissement' and fe.campagne_id = v_etab_c.id;
      select count(*) into v_attendus from public.etablissements where departement_id = dl.departement_id and rattachement_statut = 'verifie';
      v_dest := public._inst_delegation_regionale(dl.id);
      if v_dest is null then raise exception 'Aucune délégation régionale active n''est enregistrée pour votre région : la synthèse ne peut pas être transmise.' using errcode = 'P0001'; end if;
    else
      v_etab_c := public._inst_campagne_pour('departement', f.exercice_libelle, f.periode, null, dl.region_id, c.type);
      select array_agg(v.id) into v_vers from public.inst_fiches fe
        join lateral (select id from public.inst_fiche_versions where fiche_id = fe.id and destinataire_id = dl.id order by version desc limit 1) v on true
       where fe.niveau = 'departement' and fe.campagne_id = v_etab_c.id;
      select count(*) into v_attendus from public.inst_departements where region_id = dl.region_id and actif;
    end if;
    v_ind := public._inst_consolider(coalesce(v_vers, '{}')) || jsonb_build_object('attendus', v_attendus,
               'observations', char_length(btrim(coalesce(f.brouillon ->> 'observations', ''))) > 0, 'anomalies', '[]'::jsonb);
    if coalesce((v_ind ->> 'nb_fiches')::int, 0) < v_attendus then
      v_ind := jsonb_set(v_ind, '{anomalies}', jsonb_build_array(jsonb_build_object('niveau', 'alerte', 'code', 'incomplet',
                 'message', (v_attendus - coalesce((v_ind ->> 'nb_fiches')::int, 0)) || ' document(s) attendu(s) non reçu(s) : la consolidation est partielle.')));
    end if;
  end if;

  v_anom := coalesce(v_ind -> 'anomalies', '[]');
  if exists (select 1 from jsonb_array_elements(v_anom) a where a ->> 'niveau' = 'bloquant') then
    raise exception 'Publication impossible : corrigez d''abord les anomalies bloquantes (valeurs négatives ou incohérentes).' using errcode = 'P0001';
  end if;
  if not p_confirmer and exists (select 1 from jsonb_array_elements(v_anom) a where a ->> 'niveau' = 'alerte') then
    raise exception 'Des anomalies sont signalées : vérifiez-les puis confirmez la publication.' using errcode = 'P0001', hint = 'confirmation';
  end if;

  v_n := f.version_courante + 1;
  insert into public.inst_fiche_versions (fiche_id, version, donnees, indicateurs, anomalies, destinataire_id, departement_id, region_id, en_retard, publie_par)
  values (f.id, v_n, f.brouillon, v_ind, v_anom, v_dest, (select departement_id from public.inst_fiches where id = f.id), (select region_id from public.inst_fiches where id = f.id),
          v_retard, auth.uid())
  returning id into v_id;
  update public.inst_fiches set version_courante = v_n where id = f.id;
  perform public._inst_statut(f.id, case when v_n = 1 then 'publiee' else 'republiee' end, case when v_retard then 'Publication après l''échéance' else '' end);
  if v_dest is not null then
    perform public._inst_notifier(null, v_dest, 'publication',
      case when f.niveau = 'etablissement' then 'Fiche reçue : ' || e.nom else 'Synthèse reçue : ' || dl.nom end
        || ' (' || upper(f.periode) || ' ' || f.exercice_libelle || ', version ' || v_n || ')',
      case when v_retard then 'Transmise après l''échéance.' else '' end, '/institution/fiches/' || f.id, f.id);
  end if;
  perform public._inst_journaliser('publication', 'inst_fiche', f.id, jsonb_build_object('version', v_n, 'destinataire', v_dest, 'en_retard', v_retard, 'niveau', f.niveau));
  return jsonb_build_object('version', v_n, 'en_retard', v_retard, 'destinataire', (select nom from public.inst_delegations where id = v_dest));
end $$;

/** Assistant IA des délégations : argument « type » (pedagogique par défaut, ou regionale). */
create or replace function public.api_institution(p_cle text, p_outil text, p_args jsonb default '{}') returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare a public.inst_acces_ia; m public.inst_membres; dl public.inst_delegations; c public.inst_campagnes; v_res jsonb; v_cat text[];
        v_campagnes jsonb; v_niveau_fiches text;
begin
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
  update public.inst_acces_ia set dernier_usage = now() where id = a.id;
  v_niveau_fiches := case when dl.niveau = 'departement' then 'etablissement' else 'departement' end;
  if nullif(p_args ->> 'campagne_id', '') is not null then
    select * into c from public.inst_campagnes x where x.id = (p_args ->> 'campagne_id')::uuid and x.niveau = v_niveau_fiches
       and public._inst_campagne_applicable(x, dl.departement_id, dl.region_id);
  elsif nullif(p_args ->> 'periode', '') is not null then
    select * into c from public.inst_campagnes x where x.niveau = v_niveau_fiches and x.periode = p_args ->> 'periode' and x.type = coalesce(nullif(p_args ->> 'type', ''), 'pedagogique')
       and public._inst_campagne_applicable(x, dl.departement_id, dl.region_id)
       and (nullif(p_args ->> 'annee_scolaire', '') is null or x.exercice_libelle = p_args ->> 'annee_scolaire') order by x.exercice_libelle desc limit 1;
  else
    select * into c from public.inst_campagnes x where x.niveau = v_niveau_fiches and x.ouverture <= public._aujourdhui() and x.type = coalesce(nullif(p_args ->> 'type', ''), 'pedagogique')
       and public._inst_campagne_applicable(x, dl.departement_id, dl.region_id) order by x.ouverture desc limit 1;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'type', x.type, 'annee_scolaire', x.exercice_libelle, 'periode', x.periode, 'echeance', public._inst_echeance(x))
           order by x.exercice_libelle desc, x.periode desc), '[]'::jsonb) into v_campagnes from public.inst_campagnes x
   where x.niveau = v_niveau_fiches and public._inst_campagne_applicable(x, dl.departement_id, dl.region_id);

  if p_outil = 'contexte' then
    v_res := jsonb_build_object('delegation', dl.nom, 'niveau', dl.niveau, 'categories_autorisees', v_cat, 'campagnes', v_campagnes,
      'avertissement', 'Données transmises dans NexIA School ; NexIA School n''est pas un service officiel du MINESEC. Lecture seule.');
  elsif c.id is null then
    raise exception 'Aucune campagne correspondante.' using errcode = 'P0001';
  elsif p_outil = 'tableau_de_bord' then
    if not ('statuts' = any (v_cat)) then raise exception 'Catégorie « statuts » non autorisée pour cette délégation.' using errcode = '42501'; end if;
    perform set_config('request.jwt.claim.sub', m.user_id::text, true);
    perform set_config('request.jwt.claims', jsonb_build_object('sub', m.user_id::text, 'role', 'authenticated')::text, true);
    v_res := case when dl.niveau = 'departement' then public.inst_tableau_departement(c.id) else public.inst_tableau_region(c.id) end;
    v_res := v_res - 'etablissements' - 'departements' || jsonb_build_object('liste',
      (select coalesce(jsonb_agg(jsonb_build_object('nom', coalesce(x ->> 'nom', x ->> 'departement'), 'statut', x ->> 'statut', 'en_retard', x -> 'en_retard',
         'publie_le', coalesce(x -> 'derniere_publication', x -> 'publie_le'))), '[]'::jsonb)
         from jsonb_array_elements(coalesce(v_res -> 'etablissements', v_res -> 'departements')) x));
  elsif p_outil = 'consolidation' then
    if not ('indicateurs' = any (v_cat)) then raise exception 'Catégorie « indicateurs » non autorisée pour cette délégation.' using errcode = '42501'; end if;
    perform set_config('request.jwt.claim.sub', m.user_id::text, true);
    perform set_config('request.jwt.claims', jsonb_build_object('sub', m.user_id::text, 'role', 'authenticated')::text, true);
    v_res := public.inst_consolidation(c.id);
    if not ('detail_lignes' = any (v_cat)) then v_res := v_res - 'detail' - 'par_discipline'; else
      v_res := jsonb_set(v_res, '{detail}', (select coalesce(jsonb_agg(x - 'fiche_id'), '[]'::jsonb) from jsonb_array_elements(v_res -> 'detail') x));
    end if;
  elsif p_outil = 'detail_fiche' then
    if not ('detail_lignes' = any (v_cat)) then raise exception 'Catégorie « détail des lignes » non autorisée pour cette délégation.' using errcode = '42501'; end if;
    select jsonb_build_object('etablissement', coalesce(e.nom, d2.nom), 'version', v.version, 'publie_le', v.publie_le,
             'indicateurs', case when 'indicateurs' = any (v_cat) then v.indicateurs end,
             'lignes', case when 'noms_enseignants' = any (v_cat) then v.donnees -> 'lignes'
                            else (select coalesce(jsonb_agg(l - 'enseignant'), '[]'::jsonb) from jsonb_array_elements(v.donnees -> 'lignes') l) end)
      into v_res
      from public.inst_fiches f join lateral (select * from public.inst_fiche_versions where fiche_id = f.id and destinataire_id = dl.id order by version desc limit 1) v on true
      left join public.etablissements e on e.id = f.etablissement_id left join public.inst_delegations d2 on d2.id = f.delegation_id
     where f.campagne_id = c.id and (coalesce(e.nom, d2.nom) ilike '%' || coalesce(p_args ->> 'nom', '') || '%') limit 1;
    if v_res is null then raise exception 'Aucune fiche reçue correspondant à ce nom.' using errcode = 'P0001'; end if;
  elsif p_outil = 'courriers' then
    if not ('courriers' = any (v_cat)) then raise exception 'Catégorie « courriers » non autorisée pour cette délégation.' using errcode = '42501'; end if;
    v_res := jsonb_build_object('courriers', (select coalesce(jsonb_agg(jsonb_build_object('reference', k.reference, 'objet', k.objet, 'type', k.type, 'envoye_le', k.envoye_le,
               'date_limite', k.date_limite, 'destinataires', (select count(*) from public.inst_courrier_destinataires where courrier_id = k.id),
               'lus', (select count(*) from public.inst_courrier_destinataires where courrier_id = k.id and lu_le is not null),
               'reponses', (select count(*) from public.inst_courrier_destinataires where courrier_id = k.id and statut = 'repondu')) order by k.envoye_le desc), '[]'::jsonb)
             from (select * from public.inst_courriers where delegation_id = dl.id and statut <> 'brouillon' order by envoye_le desc limit 50) k));
  else
    raise exception 'Outil inconnu.' using errcode = 'P0001';
  end if;
  insert into public.inst_journal (auteur, action, objet, objet_id, details) values (m.user_id, 'appel MCP', 'mcp', dl.id, jsonb_build_object('outil', p_outil, 'campagne', c.id));
  return jsonb_build_object('perimetre', dl.nom, 'periode', case when c.id is not null then upper(c.periode) || ' ' || c.exercice_libelle end,
    'campagne_id', c.id, 'nb_fiches_utilisees', coalesce(v_res -> 'nb_fiches', v_res -> 'compteurs' -> 'publiees', v_res -> 'compteurs' -> 'recues'),
    'lecture_seule', true, 'donnees', v_res);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 10. Droits
-- ---------------------------------------------------------------------------------------------------------
revoke execute on function public._er_niveau(text, text), public._er_examen_defaut(text), public._er_rang(text), public._er_examen(uuid, text), public._er_classes(uuid, uuid, uuid),
  public._er_champs(), public._er_historiser(uuid, text, text, text), public._er_campagne(uuid, uuid), public._er_campagne_json(public.er_campagnes),
  public._er_nettoyer(jsonb, jsonb), public._er_controler(jsonb), public._er_fiche_json(public.er_fiches), public._er_ma_fiche(uuid),
  public._er_lignes_departement(uuid, uuid), public._er_attendues(uuid, uuid, uuid[], uuid), public._er_lignes_etablissement(uuid, uuid), public._er_agreger(jsonb),
  public._inst_type_libelle(text, text), public._inst_campagne_pour(text, text, text, uuid, uuid, text), public._inst_campagne_valider_base(jsonb),
  public._inst_nettoyer_pedagogique(jsonb), public._inst_indicateurs_pedagogique(jsonb), public._inst_nettoyer_regionale(jsonb),
  public._inst_indicateurs_regionale(jsonb), public._inst_preremplir_regionale(uuid, text, text),
  public._inst_campagne_applicable(public.inst_campagnes, uuid, uuid), public._inst_campagne_pour(text, text, text, uuid, uuid),
  public._inst_campagne_valider(jsonb), public._inst_campagne_ecrire(jsonb, uuid, uuid, uuid), public._inst_campagne_annoncer(public.inst_campagnes, boolean, text),
  public._inst_nettoyer(jsonb), public._inst_indicateurs(jsonb)
  from public, anon, authenticated;
revoke execute on function public.er_parametres(), public.er_niveaux_definir(text[]), public.er_campagne_enregistrer(int, date, date), public.er_campagne_supprimer(uuid),
  public.er_accueil(), public.er_fiche_ouvrir(uuid, uuid), public.er_fiche_enregistrer(uuid, jsonb, boolean), public.er_fiche_rouvrir(uuid), public.er_fiche_publier(uuid),
  public.er_fiche_lire(uuid), public.er_departement_suivi(uuid, uuid), public.er_fiche_renvoyer(uuid, text), public.er_departement_publier(uuid, uuid, text),
  public.er_etablissement_suivi(uuid, uuid), public.er_etablissement_publier(uuid, jsonb), public.er_alertes(), public.er_alertes_lues() from public, anon;
grant execute on function public.er_parametres(), public.er_niveaux_definir(text[]), public.er_campagne_enregistrer(int, date, date), public.er_campagne_supprimer(uuid),
  public.er_accueil(), public.er_fiche_ouvrir(uuid, uuid), public.er_fiche_enregistrer(uuid, jsonb, boolean), public.er_fiche_rouvrir(uuid), public.er_fiche_publier(uuid),
  public.er_fiche_lire(uuid), public.er_departement_suivi(uuid, uuid), public.er_fiche_renvoyer(uuid, text), public.er_departement_publier(uuid, uuid, text),
  public.er_etablissement_suivi(uuid, uuid), public.er_etablissement_publier(uuid, jsonb), public.er_alertes(), public.er_alertes_lues() to authenticated;
