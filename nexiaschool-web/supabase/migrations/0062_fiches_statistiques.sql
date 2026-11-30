-- 0062 — Fiches statistiques internes (taux de couverture des programmes et des heures, assiduité), par trimestre.
--
-- Circuit : campagne ouverte par l'administration (trimestre, ouverture, clôture)
--   → fiche de l'enseignant (une par classe et par matière enseignée, sous-disciplines facultatives)
--   → fiche du département, compilée par l'animateur pédagogique du département (ex. « Français »)
--   → fiche de l'établissement, compilée par l'administration (une ligne par niveau et par discipline),
--     pour l'ensemble de l'établissement ou séparément par section (francophone, anglophone, technique…)
--   → préremplissage de la fiche de synthèse transmise à la délégation (DDES), logique existante (0055/0057).
-- Principes :
--   * l'animateur pédagogique est un membre du personnel (quel que soit son rôle) rattaché à un département précis ;
--   * un département regroupe une ou plusieurs matières ; une matière appartient à un seul département ;
--     sans animateur, les fiches des enseignants vont directement à l'administration ;
--   * valeurs annuelles cumulées : prévues et dues pour l'année, faites depuis la rentrée (reprises du trimestre précédent) ;
--   * rien n'est inventé : une valeur absente reste absente ; les taux sont calculés à partir des sommes (jamais une moyenne de %) ;
--   * toutes les autorisations sont vérifiées dans ces fonctions (tables fermées à l'accès direct).

-- ---------------------------------------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------------------------------------
create table if not exists public.fs_departements (
  id uuid primary key default gen_random_uuid(),
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  nom text not null check (char_length(btrim(nom)) between 1 and 100),
  matieres uuid[] not null default '{}',
  animateur_id uuid,
  cree_le timestamptz not null default now(),
  unique (etablissement_id, nom),
  foreign key (animateur_id, etablissement_id) references public.personnels (id, etablissement_id) on delete set null (animateur_id)
);

create table if not exists public.fs_sous_disciplines (
  matiere_id uuid primary key references public.matieres (id) on delete cascade,
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  liste text[] not null default '{}'
);

create table if not exists public.fs_campagnes (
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

create table if not exists public.fs_fiches (
  id uuid primary key default gen_random_uuid(),
  etablissement_id uuid not null references public.etablissements (id) on delete cascade,
  campagne_id uuid not null references public.fs_campagnes (id) on delete cascade,
  niveau text not null check (niveau in ('enseignant', 'departement', 'etablissement')),
  enseignant_id uuid references public.personnels (id) on delete cascade,
  matiere_id uuid references public.matieres (id) on delete cascade,
  classe_id uuid references public.classes (id) on delete cascade,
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
create unique index if not exists fs_fiche_enseignant on public.fs_fiches (campagne_id, enseignant_id, matiere_id, classe_id) where niveau = 'enseignant';
create unique index if not exists fs_fiche_departement on public.fs_fiches (campagne_id, departement_id) where niveau = 'departement';
create unique index if not exists fs_fiche_etablissement on public.fs_fiches (campagne_id, coalesce(section_id, '00000000-0000-0000-0000-000000000000'::uuid)) where niveau = 'etablissement';

create table if not exists public.fs_historique (
  id bigint generated always as identity primary key,
  fiche_id uuid not null references public.fs_fiches (id) on delete cascade,
  de text, a text not null, par uuid, motif text not null default '', le timestamptz not null default now()
);
create index if not exists fs_historique_fiche on public.fs_historique (fiche_id, le);

-- notifications lues (par personne) : ouverture de campagne, fiche renvoyée, fiches reçues
create table if not exists public.fs_lus (
  personnel_id uuid not null references public.personnels (id) on delete cascade,
  cle text not null,
  lu_le timestamptz not null default now(),
  primary key (personnel_id, cle)
);

alter table public.fs_departements enable row level security;
alter table public.fs_sous_disciplines enable row level security;
alter table public.fs_campagnes enable row level security;
alter table public.fs_fiches enable row level security;
alter table public.fs_historique enable row level security;
alter table public.fs_lus enable row level security;
revoke all on public.fs_departements, public.fs_sous_disciplines, public.fs_campagnes, public.fs_fiches, public.fs_historique, public.fs_lus
  from anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 2. Outils
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._fs_moi() returns public.personnels
language plpgsql stable security definer set search_path = '' as $$
declare p public.personnels;
begin
  select * into p from public.personnels where id = auth.uid() and actif;
  if p.id is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  return p;
end $$;

create or replace function public._fs_exercice(p_etab uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.exercices where etablissement_id = p_etab and actif limit 1
$$;

/** Sous-disciplines d'une matière : réglage de l'établissement, sinon modèle par défaut pour le Français. */
create or replace function public._fs_sous_disciplines(p_matiere uuid) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce((select liste from public.fs_sous_disciplines where matiere_id = p_matiere),
    case when public._normaliser(m.libelle) in ('francais', 'langue francaise', 'french') or public._normaliser(m.code) in ('fr', 'fra', 'franc', 'francais')
         then array['Orthographe / Vocabulaire / Conjugaison / Grammaire', 'Expression écrite / Expression orale', 'Lecture méthodique / Lecture suivie']
         else '{}'::text[] end)
  from public.matieres m where m.id = p_matiere
$$;

/** Départements par défaut : un par matière (fusionnables ensuite), créés une seule fois. */
create or replace function public._fs_initialiser(p_etab uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if exists (select 1 from public.fs_departements where etablissement_id = p_etab) then return; end if;
  perform pg_advisory_xact_lock(hashtext('fs_init:' || p_etab::text));
  if exists (select 1 from public.fs_departements where etablissement_id = p_etab) then return; end if;
  insert into public.fs_departements (etablissement_id, nom, matieres)
  select p_etab, left(btrim(m.libelle), 100), array[m.id] from public.matieres m where m.etablissement_id = p_etab
  on conflict (etablissement_id, nom) do nothing;
end $$;

create or replace function public._fs_departement_de(p_matiere uuid) returns public.fs_departements
language sql stable security definer set search_path = '' as $$
  select d.* from public.fs_departements d where p_matiere = any (d.matieres) limit 1
$$;

create or replace function public._fs_historiser(p_fiche uuid, p_de text, p_a text, p_motif text default '') returns void
language sql volatile security definer set search_path = '' as $$
  insert into public.fs_historique (fiche_id, de, a, par, motif) values (p_fiche, p_de, p_a, auth.uid(), left(coalesce(p_motif, ''), 1000))
$$;

create or replace function public._fs_campagne(p_id uuid, p_etab uuid) returns public.fs_campagnes
language plpgsql stable security definer set search_path = '' as $$
declare c public.fs_campagnes;
begin
  select * into c from public.fs_campagnes where id = p_id and etablissement_id = p_etab;
  if c.id is null then raise exception 'Campagne introuvable.' using errcode = 'P0001'; end if;
  return c;
end $$;

create or replace function public._fs_campagne_json(c public.fs_campagnes) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'trimestre', c.trimestre, 'ouverture', c.ouverture, 'cloture', c.cloture,
    'exercice', (select libelle from public.exercices where id = c.exercice_id),
    'etat', case when public._aujourdhui() < c.ouverture then 'programmee' when public._aujourdhui() <= c.cloture then 'ouverte' else 'close' end)
$$;

/** Classe(s) enseignée(s) par un enseignant dans une matière, avec effectif et section (exercice de la campagne). */
create or replace function public._fs_classes(p_exercice uuid, p_enseignant uuid, p_matiere uuid, p_classe uuid default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('classe_id', c.id, 'classe', c.libelle, 'niveau', coalesce(nullif(btrim(c.niveau), ''), c.libelle),
           'section_id', c.section_id, 'section', (select s.libelle from public.sections s where s.id = c.section_id),
           'effectif', (select count(*) from public.inscriptions i where i.classe_id = c.id and i.exercice_id = p_exercice))
           order by c.ordre, c.libelle), '[]'::jsonb)
    from public.attributions a join public.classes c on c.id = a.classe_id
   where a.exercice_id = p_exercice and a.enseignant_id = p_enseignant and a.matiere_id = p_matiere and (p_classe is null or c.id = p_classe)
$$;

/** Heures d'absence relevées à l'appel pour une classe pendant le trimestre (toutes matières) : aide à la saisie. */
create or replace function public._fs_appel(p_exercice uuid, p_classe uuid, p_trimestre smallint) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('heures', coalesce(sum(ab.heures_justifiees + ab.heures_non_justifiees), 0), 'eleves', count(distinct ab.inscription_id))
    from public.absences ab join public.sequences sq on sq.id = ab.sequence_id join public.inscriptions i on i.id = ab.inscription_id
   where sq.exercice_id = p_exercice and sq.trimestre = p_trimestre and i.classe_id = p_classe
$$;

-- ---------------------------------------------------------------------------------------------------------
-- 3. Nettoyage d'une fiche d'enseignant (classes autorisées, nombres positifs) et contrôles avant envoi
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._fs_champs() returns text[]
language sql immutable set search_path = '' as $$
  select array['prevues_t', 'prevues_p', 'faites_t', 'faites_p', 'digit_t', 'digit_p',
               'heures_dues_t', 'heures_dues_p', 'heures_faites_t', 'heures_faites_p', 'abs_enseignant', 'abs_eleves']
$$;

create or replace function public._fs_nettoyer(p jsonb, p_classes jsonb) returns jsonb
language plpgsql stable set search_path = '' as $$
declare e jsonb; o jsonb; k text; v numeric; cl jsonb; r jsonb := '[]'::jsonb; n int := 0; vus text[] := '{}'; cle text;
begin
  for e in select value from jsonb_array_elements(case when jsonb_typeof(p -> 'lignes') = 'array' then p -> 'lignes' else '[]'::jsonb end) loop
    n := n + 1;
    if n > 300 then raise exception 'Trop de lignes (300 au maximum).' using errcode = 'P0001'; end if;
    cl := (select x from jsonb_array_elements(p_classes) x where x ->> 'classe_id' = e ->> 'classe_id' limit 1);
    if cl is null then continue; end if;                                         -- classe non enseignée : ignorée
    cle := (e ->> 'classe_id') || '|' || btrim(coalesce(e ->> 'sous_discipline', ''));
    if cle = any (vus) then raise exception 'Ligne en double : % — %.', cl ->> 'classe', coalesce(nullif(btrim(e ->> 'sous_discipline'), ''), 'ensemble de la matière') using errcode = 'P0001'; end if;
    vus := vus || cle;
    o := jsonb_build_object('classe_id', cl ->> 'classe_id', 'classe', cl ->> 'classe', 'niveau', cl ->> 'niveau', 'effectif', (cl ->> 'effectif')::int,
                            'section_id', cl ->> 'section_id', 'section', cl ->> 'section',
                            'sous_discipline', left(btrim(coalesce(e ->> 'sous_discipline', '')), 100));
    foreach k in array public._fs_champs() loop
      v := case when jsonb_typeof(e -> k) = 'number' then (e ->> k)::numeric end;
      if v is not null and (v < 0 or v > 100000) then
        raise exception '% — valeur impossible (%).', cl ->> 'classe', v using errcode = 'P0001';
      end if;
      o := o || jsonb_build_object(k, v);
    end loop;
    r := r || jsonb_build_array(o);
  end loop;
  return jsonb_build_object('lignes', r, 'sous_disciplines', coalesce((p ->> 'sous_disciplines')::boolean, false),
                            'observations', left(btrim(coalesce(p ->> 'observations', '')), 2000));
end $$;

create or replace function public._fs_controler(p jsonb) returns void
language plpgsql stable set search_path = '' as $$
declare e jsonb; lib text; dues numeric; hf numeric;
begin
  if jsonb_array_length(p -> 'lignes') = 0 then raise exception 'La fiche ne contient aucune ligne.' using errcode = 'P0001'; end if;
  for e in select value from jsonb_array_elements(p -> 'lignes') loop
    lib := (e ->> 'classe') || case when coalesce(e ->> 'sous_discipline', '') <> '' then ' — ' || (e ->> 'sous_discipline') else '' end;
    if (e -> 'prevues_t') = 'null'::jsonb and (e -> 'prevues_p') = 'null'::jsonb then
      raise exception '% : indiquez le nombre de leçons prévues.', lib using errcode = 'P0001'; end if;
    if (e -> 'heures_dues_t') = 'null'::jsonb and (e -> 'heures_dues_p') = 'null'::jsonb then
      raise exception '% : indiquez le nombre d''heures dues.', lib using errcode = 'P0001'; end if;
    dues := coalesce((e ->> 'heures_dues_t')::numeric, 0) + coalesce((e ->> 'heures_dues_p')::numeric, 0);
    hf := coalesce((e ->> 'heures_faites_t')::numeric, 0) + coalesce((e ->> 'heures_faites_p')::numeric, 0);
    if coalesce((e ->> 'abs_enseignant')::numeric, 0) > dues then
      raise exception '% : les heures d''absence de l''enseignant dépassent les heures dues.', lib using errcode = 'P0001'; end if;
    if coalesce((e ->> 'abs_eleves')::numeric, 0) > coalesce((e ->> 'effectif')::numeric, 0) * hf then
      raise exception '% : les heures d''absence des élèves dépassent le total possible (effectif × heures faites).', lib using errcode = 'P0001'; end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 4. Paramètres (administration) : départements et animateurs, sous-disciplines, campagnes
-- ---------------------------------------------------------------------------------------------------------
create or replace function public.fs_parametres() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); v_ex uuid := public._fs_exercice(v_etab);
begin
  perform public._fs_initialiser(v_etab);
  return jsonb_build_object(
    'exercice', (select libelle from public.exercices where id = v_ex),
    'departements', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'nom', d.nom, 'matieres', to_jsonb(d.matieres), 'animateur_id', d.animateur_id,
                       'animateur', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = d.animateur_id)) order by d.nom), '[]'::jsonb)
                     from public.fs_departements d where d.etablissement_id = v_etab),
    'matieres', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'libelle', m.libelle, 'code', m.code,
                    'sous_disciplines', to_jsonb(public._fs_sous_disciplines(m.id)),
                    'departement_id', (select d.id from public.fs_departements d where m.id = any (d.matieres) limit 1)) order by m.libelle), '[]'::jsonb)
                 from public.matieres m where m.etablissement_id = v_etab),
    'personnels', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'nom', public._libelle(p.nom, p.prenom), 'role', p.role) order by p.nom, p.prenom), '[]'::jsonb)
                   from public.personnels p where p.etablissement_id = v_etab and p.actif),
    'campagnes', (select coalesce(jsonb_agg(public._fs_campagne_json(c) order by c.trimestre), '[]'::jsonb)
                  from public.fs_campagnes c where c.etablissement_id = v_etab and c.exercice_id = v_ex));
end $$;

/** Crée ou modifie un département : nom, matières (chacune dans un seul département), animateur pédagogique. */
create or replace function public.fs_departement_enregistrer(p jsonb) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); v_id uuid; v_nom text := btrim(coalesce(p ->> 'nom', '')); v_mat uuid[]; v_anim uuid; m uuid;
begin
  if v_nom = '' then raise exception 'Donnez un nom au département (ex. Français).' using errcode = 'P0001'; end if;
  select coalesce(array_agg(distinct x::uuid), '{}') into v_mat from jsonb_array_elements_text(coalesce(p -> 'matieres', '[]'::jsonb)) x;
  if cardinality(v_mat) = 0 then raise exception 'Choisissez au moins une matière pour le département.' using errcode = 'P0001'; end if;
  foreach m in array v_mat loop
    if not exists (select 1 from public.matieres where id = m and etablissement_id = v_etab) then raise exception 'Matière inconnue.' using errcode = 'P0001'; end if;
  end loop;
  begin v_anim := nullif(p ->> 'animateur_id', '')::uuid; exception when others then v_anim := null; end;
  if v_anim is not null and not exists (select 1 from public.personnels where id = v_anim and etablissement_id = v_etab and actif) then
    raise exception 'Animateur pédagogique inconnu.' using errcode = 'P0001'; end if;
  begin v_id := nullif(p ->> 'id', '')::uuid; exception when others then v_id := null; end;
  if v_id is not null and not exists (select 1 from public.fs_departements where id = v_id and etablissement_id = v_etab) then
    raise exception 'Département introuvable.' using errcode = 'P0001'; end if;
  if exists (select 1 from public.fs_departements where etablissement_id = v_etab and lower(nom) = lower(v_nom) and id is distinct from v_id) then
    raise exception 'Un département porte déjà le nom « % ».', v_nom using errcode = 'P0001'; end if;
  -- une matière n'appartient qu'à un département : retirée des autres
  update public.fs_departements set matieres = array(select x from unnest(matieres) x where not x = any (v_mat))
   where etablissement_id = v_etab and id is distinct from v_id and matieres && v_mat;
  if v_id is null then
    insert into public.fs_departements (etablissement_id, nom, matieres, animateur_id) values (v_etab, left(v_nom, 100), v_mat, v_anim) returning id into v_id;
  else
    update public.fs_departements set nom = left(v_nom, 100), matieres = v_mat, animateur_id = v_anim where id = v_id;
  end if;
  delete from public.fs_departements d where d.etablissement_id = v_etab and cardinality(d.matieres) = 0 and d.id <> v_id
    and not exists (select 1 from public.fs_fiches f where f.departement_id = d.id);
  return v_id;
end $$;

create or replace function public.fs_departement_supprimer(p_id uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin();
begin
  if exists (select 1 from public.fs_fiches where departement_id = p_id and statut = 'publiee') then
    raise exception 'Ce département a déjà publié une fiche : il ne peut pas être supprimé (retirez seulement son animateur ou ses matières).' using errcode = 'P0001'; end if;
  delete from public.fs_departements where id = p_id and etablissement_id = v_etab;
  if not found then raise exception 'Département introuvable.' using errcode = 'P0001'; end if;
end $$;

/**
 * Désigner un membre du personnel animateur pédagogique d'un ou plusieurs départements précis (ex. M. ABENA : Français).
 * p_departements vide : il n'est plus animateur. Un département n'a qu'un animateur : le précédent est remplacé.
 */
create or replace function public.fs_animateur_definir(p_personnel uuid, p_departements uuid[]) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); d uuid;
begin
  if not exists (select 1 from public.personnels where id = p_personnel and etablissement_id = v_etab) then
    raise exception 'Membre du personnel introuvable.' using errcode = 'P0001'; end if;
  perform public._fs_initialiser(v_etab);
  foreach d in array coalesce(p_departements, '{}') loop
    if not exists (select 1 from public.fs_departements where id = d and etablissement_id = v_etab) then raise exception 'Département introuvable.' using errcode = 'P0001'; end if;
  end loop;
  update public.fs_departements set animateur_id = null
   where etablissement_id = v_etab and animateur_id = p_personnel and not id = any (coalesce(p_departements, '{}'));
  update public.fs_departements set animateur_id = p_personnel where etablissement_id = v_etab and id = any (coalesce(p_departements, '{}'));
  return public.fs_animateur_de(p_personnel);
end $$;

/** Départements animés par un membre du personnel (administration ; ou soi-même). */
create or replace function public.fs_animateur_de(p_personnel uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi();
begin
  if p_personnel <> moi.id and moi.role <> 'admin' then raise exception 'Réservé à l''administration.' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'nom', d.nom) order by d.nom), '[]'::jsonb)
            from public.fs_departements d where d.etablissement_id = moi.etablissement_id and d.animateur_id = p_personnel);
end $$;

/** Liste des départements (pour désigner un animateur depuis la fiche d'un membre du personnel). */
create or replace function public.fs_departements_liste() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin();
begin
  perform public._fs_initialiser(v_etab);
  return (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'nom', d.nom, 'animateur_id', d.animateur_id,
            'animateur', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = d.animateur_id)) order by d.nom), '[]'::jsonb)
            from public.fs_departements d where d.etablissement_id = v_etab);
end $$;

create or replace function public.fs_sous_disciplines_definir(p_matiere uuid, p_liste text[]) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); v text[];
begin
  if not exists (select 1 from public.matieres where id = p_matiere and etablissement_id = v_etab) then raise exception 'Matière inconnue.' using errcode = 'P0001'; end if;
  select coalesce(array_agg(distinct left(btrim(x), 100)), '{}') into v from unnest(coalesce(p_liste, '{}')) x where btrim(x) <> '';
  if cardinality(v) > 12 then raise exception '12 sous-disciplines au plus.' using errcode = 'P0001'; end if;
  -- ordre de saisie conservé
  v := array(select left(btrim(x), 100) from unnest(coalesce(p_liste, '{}')) with ordinality u(x, o) where btrim(x) <> '' group by left(btrim(x), 100) order by min(o));
  insert into public.fs_sous_disciplines (matiere_id, etablissement_id, liste) values (p_matiere, v_etab, v)
  on conflict (matiere_id) do update set liste = excluded.liste;
  return to_jsonb(v);
end $$;

/** Ouvre (ou modifie) la campagne d'un trimestre de l'exercice actif : dates d'ouverture et de clôture. */
create or replace function public.fs_campagne_enregistrer(p_trimestre int, p_ouverture date, p_cloture date) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); v_ex uuid := public._fs_exercice(v_etab); c public.fs_campagnes;
begin
  if v_ex is null then raise exception 'Aucune année scolaire active.' using errcode = 'P0001'; end if;
  if p_trimestre not between 1 and 3 then raise exception 'Trimestre 1, 2 ou 3.' using errcode = 'P0001'; end if;
  if p_ouverture is null or p_cloture is null then raise exception 'Indiquez les dates d''ouverture et de clôture.' using errcode = 'P0001'; end if;
  if p_cloture < p_ouverture then raise exception 'La date de clôture précède la date d''ouverture.' using errcode = 'P0001'; end if;
  insert into public.fs_campagnes (etablissement_id, exercice_id, trimestre, ouverture, cloture, cree_par)
  values (v_etab, v_ex, p_trimestre, p_ouverture, p_cloture, auth.uid())
  on conflict (exercice_id, trimestre) do update set ouverture = excluded.ouverture, cloture = excluded.cloture
  returning * into c;
  return public._fs_campagne_json(c);
end $$;

create or replace function public.fs_campagne_supprimer(p_id uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin();
begin
  if exists (select 1 from public.fs_fiches where campagne_id = p_id and statut = 'publiee') then
    raise exception 'Des fiches ont déjà été publiées pour cette campagne : modifiez ses dates plutôt que de la supprimer.' using errcode = 'P0001'; end if;
  delete from public.fs_campagnes where id = p_id and etablissement_id = v_etab;
  if not found then raise exception 'Campagne introuvable.' using errcode = 'P0001'; end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 5. Enseignant : ses fiches (une par matière enseignée), saisie, envoi
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._fs_fiche_json(f public.fs_fiches) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', f.id, 'niveau', f.niveau, 'statut', f.statut, 'destinataire', f.destinataire, 'donnees', f.donnees,
    'motif_retour', f.motif_retour, 'publiee_le', f.publiee_le, 'maj_le', f.maj_le,
    'campagne', (select public._fs_campagne_json(c) from public.fs_campagnes c where c.id = f.campagne_id),
    'enseignant_id', f.enseignant_id, 'enseignant', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = f.enseignant_id),
    'matiere_id', f.matiere_id, 'matiere', (select m.libelle from public.matieres m where m.id = f.matiere_id),
    'classe_id', f.classe_id, 'classe', (select c.libelle from public.classes c where c.id = f.classe_id),
    'section_id', f.section_id, 'section', (select x.libelle from public.sections x where x.id = f.section_id),
    'departement_id', f.departement_id, 'departement', (select d.nom from public.fs_departements d where d.id = f.departement_id),
    'historique', (select coalesce(jsonb_agg(jsonb_build_object('de', h.de, 'a', h.a, 'motif', h.motif, 'le', h.le,
                     'par', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = h.par)) order by h.le), '[]'::jsonb)
                   from public.fs_historique h where h.fiche_id = f.id))
$$;

/** Tableau de bord de la personne connectée : campagnes, fiches à remplir, départements animés, rôle d'administration. */
create or replace function public.fs_accueil() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); v_ex uuid := public._fs_exercice(moi.etablissement_id);
begin
  perform public._fs_initialiser(moi.etablissement_id);
  return jsonb_build_object(
    'admin', moi.role = 'admin',
    'departements_animes', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'nom', d.nom) order by d.nom), '[]'::jsonb)
                            from public.fs_departements d where d.etablissement_id = moi.etablissement_id and d.animateur_id = moi.id),
    'campagnes', (select coalesce(jsonb_agg(public._fs_campagne_json(c) || jsonb_build_object('fiches', (
        select coalesce(jsonb_agg(jsonb_build_object('matiere_id', m.id, 'matiere', m.libelle, 'classe_id', cl.id, 'classe', cl.libelle,
                 'effectif', (select count(*) from public.inscriptions i where i.classe_id = cl.id and i.exercice_id = c.exercice_id),
                 'fiche', (select jsonb_build_object('id', f.id, 'statut', f.statut, 'destinataire', f.destinataire, 'motif_retour', f.motif_retour, 'maj_le', f.maj_le)
                             from public.fs_fiches f where f.campagne_id = c.id and f.niveau = 'enseignant' and f.enseignant_id = moi.id and f.matiere_id = m.id and f.classe_id = cl.id))
                 order by m.libelle, cl.ordre, cl.libelle), '[]'::jsonb)
          from public.attributions a join public.matieres m on m.id = a.matiere_id join public.classes cl on cl.id = a.classe_id
         where a.exercice_id = c.exercice_id and a.enseignant_id = moi.id))
        order by c.trimestre desc), '[]'::jsonb)
      from public.fs_campagnes c where c.etablissement_id = moi.etablissement_id and c.exercice_id = v_ex and public._aujourdhui() >= c.ouverture));
end $$;

/** Ouvre la fiche d'une classe et d'une matière pour une campagne (créée au premier accès, préremplie et cumulée sur le trimestre précédent). */
create or replace function public.fs_fiche_ouvrir(p_campagne uuid, p_matiere uuid, p_classe uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); c public.fs_campagnes := public._fs_campagne(p_campagne, moi.etablissement_id);
        f public.fs_fiches; v_classes jsonb; v_prec jsonb; v_lignes jsonb := '[]'::jsonb; cl jsonb; p jsonb; k text; o jsonb;
begin
  if public._aujourdhui() < c.ouverture then raise exception 'La campagne n''est pas encore ouverte.' using errcode = 'P0001'; end if;
  v_classes := public._fs_classes(c.exercice_id, moi.id, p_matiere, p_classe);
  if jsonb_array_length(v_classes) = 0 then raise exception 'Vous n''enseignez pas cette matière dans cette classe cette année.' using errcode = '42501'; end if;
  select * into f from public.fs_fiches where campagne_id = c.id and niveau = 'enseignant' and enseignant_id = moi.id and matiere_id = p_matiere and classe_id = p_classe;
  if f.id is null then
    -- valeurs cumulées : reprise de la fiche du trimestre précédent (même enseignant, même matière)
    select pf.donnees -> 'lignes' into v_prec from public.fs_fiches pf join public.fs_campagnes pc on pc.id = pf.campagne_id
     where pc.exercice_id = c.exercice_id and pc.trimestre < c.trimestre and pf.niveau = 'enseignant' and pf.enseignant_id = moi.id and pf.matiere_id = p_matiere
       and pf.classe_id = p_classe
     order by pc.trimestre desc limit 1;
    if v_prec is not null and jsonb_array_length(v_prec) > 0 then
      for p in select value from jsonb_array_elements(v_prec) loop
        if exists (select 1 from jsonb_array_elements(v_classes) x where x ->> 'classe_id' = p ->> 'classe_id') then v_lignes := v_lignes || jsonb_build_array(p); end if;
      end loop;
    end if;
    for cl in select value from jsonb_array_elements(v_classes) loop
      if not exists (select 1 from jsonb_array_elements(v_lignes) x where x ->> 'classe_id' = cl ->> 'classe_id') then
        o := jsonb_build_object('classe_id', cl ->> 'classe_id', 'sous_discipline', '');
        foreach k in array public._fs_champs() loop o := o || jsonb_build_object(k, null); end loop;
        v_lignes := v_lignes || jsonb_build_array(o);
      end if;
    end loop;
    insert into public.fs_fiches (etablissement_id, campagne_id, niveau, enseignant_id, matiere_id, classe_id, section_id, donnees, maj_par)
    values (moi.etablissement_id, c.id, 'enseignant', moi.id, p_matiere, p_classe, (select section_id from public.classes where id = p_classe),
            public._fs_nettoyer(jsonb_build_object('lignes', v_lignes, 'sous_disciplines',
              exists (select 1 from jsonb_array_elements(v_lignes) x where coalesce(x ->> 'sous_discipline', '') <> '')), v_classes), moi.id)
    on conflict do nothing returning * into f;
    if f.id is null then
      select * into f from public.fs_fiches where campagne_id = c.id and niveau = 'enseignant' and enseignant_id = moi.id and matiere_id = p_matiere and classe_id = p_classe;
    else
      perform public._fs_historiser(f.id, null, 'brouillon', case when v_prec is not null then 'Création (valeurs du trimestre précédent reprises)' else 'Création' end);
    end if;
  end if;
  return public._fs_fiche_json(f) || jsonb_build_object(
    'classes', (select coalesce(jsonb_agg(x || jsonb_build_object('appel', public._fs_appel(c.exercice_id, (x ->> 'classe_id')::uuid, c.trimestre))), '[]'::jsonb)
                from jsonb_array_elements(v_classes) x),
    'sous_disciplines_matiere', to_jsonb(public._fs_sous_disciplines(p_matiere)),
    'departement', (select jsonb_build_object('id', d.id, 'nom', d.nom, 'animateur', (select public._libelle(pp.nom, pp.prenom) from public.personnels pp where pp.id = d.animateur_id))
                      from public.fs_departements d where d.id = (public._fs_departement_de(p_matiere)).id),
    'modifiable', f.statut <> 'publiee');
end $$;

create or replace function public._fs_ma_fiche(p_fiche uuid) returns public.fs_fiches
language plpgsql stable security definer set search_path = '' as $$
declare f public.fs_fiches;
begin
  select * into f from public.fs_fiches where id = p_fiche and niveau = 'enseignant' and enseignant_id = auth.uid();
  if f.id is null then raise exception 'Fiche introuvable.' using errcode = 'P0001'; end if;
  return f;
end $$;

/** Enregistre le brouillon ; p_terminer : contrôles puis état « terminée » (aperçu avant publication). */
create or replace function public.fs_fiche_enregistrer(p_fiche uuid, p_donnees jsonb, p_terminer boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare f public.fs_fiches := public._fs_ma_fiche(p_fiche); c public.fs_campagnes; v jsonb; v_statut text;
begin
  if f.statut = 'publiee' then raise exception 'Fiche déjà publiée : elle ne peut plus être modifiée (l''animateur peut vous la renvoyer pour correction).' using errcode = 'P0001'; end if;
  select * into c from public.fs_campagnes where id = f.campagne_id;
  v := public._fs_nettoyer(p_donnees, public._fs_classes(c.exercice_id, f.enseignant_id, f.matiere_id, f.classe_id));
  if p_terminer then perform public._fs_controler(v); end if;
  v_statut := case when p_terminer then 'terminee' when f.statut = 'a_corriger' then 'a_corriger' else 'brouillon' end;
  update public.fs_fiches set donnees = v, statut = v_statut, maj_le = now(), maj_par = auth.uid() where id = f.id returning * into f;
  if p_terminer then perform public._fs_historiser(f.id, 'brouillon', 'terminee'); end if;
  return public._fs_fiche_json(f);
end $$;

create or replace function public.fs_fiche_rouvrir(p_fiche uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare f public.fs_fiches := public._fs_ma_fiche(p_fiche);
begin
  if f.statut <> 'terminee' then return public._fs_fiche_json(f); end if;
  update public.fs_fiches set statut = 'brouillon', maj_le = now() where id = f.id returning * into f;
  return public._fs_fiche_json(f);
end $$;

/** Publie la fiche : vers l'animateur du département de la matière, sinon vers l'administration. */
create or replace function public.fs_fiche_publier(p_fiche uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare f public.fs_fiches := public._fs_ma_fiche(p_fiche); d public.fs_departements; v_dest text;
begin
  if f.statut <> 'terminee' then raise exception 'Terminez la fiche et vérifiez l''aperçu avant de la publier.' using errcode = 'P0001'; end if;
  perform public._fs_controler(f.donnees);
  d := public._fs_departement_de(f.matiere_id);
  v_dest := case when d.animateur_id is not null then 'animateur' else 'administration' end;
  update public.fs_fiches set statut = 'publiee', destinataire = v_dest, departement_id = d.id, motif_retour = '', publiee_le = now(), publiee_par = auth.uid(),
         maj_le = now() where id = f.id returning * into f;
  perform public._fs_historiser(f.id, 'terminee', 'publiee', case when v_dest = 'animateur' then 'Envoyée à l''animateur pédagogique (' || d.nom || ')' else 'Envoyée à l''administration' end);
  return public._fs_fiche_json(f);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 6. Lecture d'une fiche, animateur pédagogique : suivi, renvoi, compilation, publication
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._fs_peut_animer(p_departement uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.fs_departements d join public.personnels p on p.id = auth.uid() and p.actif and p.etablissement_id = d.etablissement_id
                  where d.id = p_departement and (d.animateur_id = p.id or p.role = 'admin'))
$$;

create or replace function public.fs_fiche_lire(p_fiche uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); f public.fs_fiches;
begin
  select * into f from public.fs_fiches where id = p_fiche and etablissement_id = moi.etablissement_id;
  if f.id is null or not (f.enseignant_id = moi.id or moi.role = 'admin'
       or (f.niveau = 'enseignant' and f.statut = 'publiee' and public._fs_peut_animer(coalesce(f.departement_id, (public._fs_departement_de(f.matiere_id)).id)))
       or (f.niveau = 'departement' and public._fs_peut_animer(f.departement_id))) then
    raise exception 'Fiche introuvable.' using errcode = 'P0001';
  end if;
  return public._fs_fiche_json(f);
end $$;

/** Fiches attendues d'un département (enseignants × matières), leur état, et les lignes des fiches publiées. */
create or replace function public.fs_departement_suivi(p_campagne uuid, p_departement uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); c public.fs_campagnes := public._fs_campagne(p_campagne, moi.etablissement_id); d public.fs_departements;
begin
  select * into d from public.fs_departements where id = p_departement and etablissement_id = moi.etablissement_id;
  if d.id is null or not public._fs_peut_animer(d.id) then raise exception 'Réservé à l''animateur pédagogique du département.' using errcode = '42501'; end if;
  return jsonb_build_object('campagne', public._fs_campagne_json(c), 'departement', jsonb_build_object('id', d.id, 'nom', d.nom,
      'animateur', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = d.animateur_id)),
    'attendues', (select coalesce(jsonb_agg(jsonb_build_object('enseignant_id', a.enseignant_id, 'enseignant', public._libelle(p.nom, p.prenom),
                    'matiere_id', a.matiere_id, 'matiere', m.libelle, 'classe_id', cl.id, 'classe', cl.libelle,
                    'fiche', (select jsonb_build_object('id', f.id, 'statut', f.statut, 'publiee_le', f.publiee_le, 'motif_retour', f.motif_retour, 'destinataire', f.destinataire)
                                from public.fs_fiches f where f.campagne_id = c.id and f.niveau = 'enseignant' and f.enseignant_id = a.enseignant_id
                                 and f.matiere_id = a.matiere_id and f.classe_id = a.classe_id))
                    order by m.libelle, p.nom, cl.ordre, cl.libelle), '[]'::jsonb)
                  from public.attributions a join public.personnels p on p.id = a.enseignant_id join public.matieres m on m.id = a.matiere_id
                  join public.classes cl on cl.id = a.classe_id
                 where a.exercice_id = c.exercice_id and a.matiere_id = any (d.matieres)),
    'lignes', public._fs_lignes_departement(c.id, d.id),
    'fiche', (select jsonb_build_object('id', f.id, 'statut', f.statut, 'publiee_le', f.publiee_le, 'donnees', f.donnees)
                from public.fs_fiches f where f.campagne_id = c.id and f.niveau = 'departement' and f.departement_id = d.id));
end $$;

/** Lignes des fiches d'enseignants publiées pour les matières d'un département (avec enseignant et matière). */
create or replace function public._fs_lignes_departement(p_campagne uuid, p_departement uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(l || jsonb_build_object('enseignant', public._libelle(p.nom, p.prenom), 'matiere', m.libelle, 'fiche_id', f.id)
                            order by m.libelle, p.nom, l ->> 'classe', l ->> 'sous_discipline'), '[]'::jsonb)
    from public.fs_fiches f join public.fs_departements d on d.id = p_departement
    join public.personnels p on p.id = f.enseignant_id join public.matieres m on m.id = f.matiere_id,
    jsonb_array_elements(f.donnees -> 'lignes') l
   where f.campagne_id = p_campagne and f.niveau = 'enseignant' and f.statut = 'publiee' and f.matiere_id = any (d.matieres)
$$;

/** Renvoi d'une fiche à l'enseignant pour correction (animateur du département ou administration), avec motif. */
create or replace function public.fs_fiche_renvoyer(p_fiche uuid, p_motif text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); f public.fs_fiches;
begin
  select * into f from public.fs_fiches where id = p_fiche and etablissement_id = moi.etablissement_id and niveau = 'enseignant';
  if f.id is null or not (moi.role = 'admin' or public._fs_peut_animer(coalesce(f.departement_id, (public._fs_departement_de(f.matiere_id)).id))) then
    raise exception 'Fiche introuvable.' using errcode = 'P0001'; end if;
  if f.statut <> 'publiee' then raise exception 'Seule une fiche publiée peut être renvoyée pour correction.' using errcode = 'P0001'; end if;
  if char_length(btrim(coalesce(p_motif, ''))) < 3 then raise exception 'Indiquez ce qu''il faut corriger.' using errcode = 'P0001'; end if;
  update public.fs_fiches set statut = 'a_corriger', motif_retour = left(btrim(p_motif), 1000), maj_le = now() where id = f.id returning * into f;
  perform public._fs_historiser(f.id, 'publiee', 'a_corriger', p_motif);
  return public._fs_fiche_json(f);
end $$;

/** Publication de la fiche du département (compilation des fiches publiées) vers l'administration. */
create or replace function public.fs_departement_publier(p_campagne uuid, p_departement uuid, p_observations text default '') returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); c public.fs_campagnes := public._fs_campagne(p_campagne, moi.etablissement_id);
        d public.fs_departements; v_lignes jsonb; v_manq jsonb; f public.fs_fiches; v_de text;
begin
  select * into d from public.fs_departements where id = p_departement and etablissement_id = moi.etablissement_id;
  if d.id is null or not public._fs_peut_animer(d.id) then raise exception 'Réservé à l''animateur pédagogique du département.' using errcode = '42501'; end if;
  v_lignes := public._fs_lignes_departement(c.id, d.id);
  if jsonb_array_length(v_lignes) = 0 then raise exception 'Aucune fiche d''enseignant publiée : rien à compiler.' using errcode = 'P0001'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('enseignant', public._libelle(p.nom, p.prenom), 'matiere', m.libelle, 'classe', cl.libelle) order by m.libelle, p.nom, cl.libelle), '[]'::jsonb) into v_manq
    from public.attributions x join public.personnels p on p.id = x.enseignant_id join public.matieres m on m.id = x.matiere_id join public.classes cl on cl.id = x.classe_id
   where x.exercice_id = c.exercice_id and x.matiere_id = any (d.matieres)
     and not exists (select 1 from public.fs_fiches f2 where f2.campagne_id = c.id and f2.niveau = 'enseignant' and f2.enseignant_id = x.enseignant_id
                       and f2.matiere_id = x.matiere_id and f2.classe_id = x.classe_id and f2.statut = 'publiee');
  select statut into v_de from public.fs_fiches where campagne_id = c.id and niveau = 'departement' and departement_id = d.id;
  insert into public.fs_fiches (etablissement_id, campagne_id, niveau, departement_id, statut, destinataire, donnees, publiee_le, publiee_par, maj_par)
  values (moi.etablissement_id, c.id, 'departement', d.id, 'publiee', 'administration',
          jsonb_build_object('lignes', v_lignes, 'manquantes', v_manq, 'observations', left(btrim(coalesce(p_observations, '')), 2000),
                             'animateur', public._libelle(moi.nom, moi.prenom)), now(), moi.id, moi.id)
  on conflict (campagne_id, departement_id) where niveau = 'departement'
  do update set donnees = excluded.donnees, statut = 'publiee', publiee_le = now(), publiee_par = moi.id, maj_le = now(), maj_par = moi.id
  returning * into f;
  perform public._fs_historiser(f.id, v_de, 'publiee', 'Fiche du département publiée vers l''administration'
    || case when jsonb_array_length(v_manq) > 0 then ' (' || jsonb_array_length(v_manq) || ' fiche(s) manquante(s))' else '' end);
  return public._fs_fiche_json(f);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 7. Administration : suivi général, fiche de l'établissement (une ligne par niveau et par discipline)
-- ---------------------------------------------------------------------------------------------------------
/** Lignes reçues par l'administration : fiches de départements publiées + fiches d'enseignants envoyées directement. */
create or replace function public._fs_lignes_etablissement(p_campagne uuid, p_section uuid default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(l order by l ->> 'matiere', l ->> 'niveau') filter (where p_section is null or l ->> 'section_id' = p_section::text), '[]'::jsonb) from (
    select l from public.fs_fiches f, jsonb_array_elements(f.donnees -> 'lignes') l
     where f.campagne_id = p_campagne and f.niveau = 'departement' and f.statut = 'publiee'
    union all
    select l || jsonb_build_object('enseignant', public._libelle(p.nom, p.prenom), 'matiere', m.libelle, 'fiche_id', f.id)
      from public.fs_fiches f join public.personnels p on p.id = f.enseignant_id join public.matieres m on m.id = f.matiere_id,
           jsonb_array_elements(f.donnees -> 'lignes') l
     where f.campagne_id = p_campagne and f.niveau = 'enseignant' and f.statut = 'publiee' and f.destinataire = 'administration') z
$$;

/** Agrégation par discipline et par niveau (5 classes de 6e = une ligne « 6e ») : sommes brutes, taux calculés à l'affichage. */
create or replace function public._fs_agreger(p_lignes jsonb) returns jsonb
language sql stable security definer set search_path = '' as $$
  with x as (select l ->> 'matiere' matiere, l ->> 'niveau' niveau, l from jsonb_array_elements(coalesce(p_lignes, '[]'::jsonb)) l),
       g as (select matiere, niveau from x group by 1, 2)
  select coalesce(jsonb_agg(jsonb_build_object('matiere', t.matiere, 'niveau', t.niveau, 'classes', t.classes, 'effectif', t.effectif, 'base_eleves', t.base_eleves)
                            || coalesce(t.sommes, '{}'::jsonb) order by t.matiere, t.ordre, t.niveau), '[]'::jsonb)
    from (select g.matiere, g.niveau,
            (select min(coalesce(c.ordre, 0)) from x left join public.classes c on c.id = (x.l ->> 'classe_id')::uuid
              where x.matiere = g.matiere and x.niveau = g.niveau) ordre,
            (select count(distinct x.l ->> 'classe_id') from x where x.matiere = g.matiere and x.niveau = g.niveau) classes,
            (select sum(q.e) from (select distinct on (x.l ->> 'classe_id') (x.l ->> 'effectif')::int e from x
                                    where x.matiere = g.matiere and x.niveau = g.niveau order by x.l ->> 'classe_id') q) effectif,
            (select jsonb_object_agg(z.k, z.s) from (select k, sum((x.l ->> k)::numeric) s from x, unnest(public._fs_champs()) k
                                                      where x.matiere = g.matiere and x.niveau = g.niveau group by k) z) sommes,
            (select sum(coalesce((x.l ->> 'effectif')::numeric, 0) * (coalesce((x.l ->> 'heures_faites_t')::numeric, 0) + coalesce((x.l ->> 'heures_faites_p')::numeric, 0)))
               from x where x.matiere = g.matiere and x.niveau = g.niveau) base_eleves
          from g) t
$$;

/** Suivi de l'administration et fiche de l'établissement : ensemble (p_section null) ou une section (francophone, anglophone, technique…). */
create or replace function public.fs_etablissement_suivi(p_campagne uuid, p_section uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); c public.fs_campagnes := public._fs_campagne(p_campagne, v_etab); v_lignes jsonb;
begin
  if p_section is not null and not exists (select 1 from public.sections where id = p_section and etablissement_id = v_etab) then
    raise exception 'Section introuvable.' using errcode = 'P0001'; end if;
  v_lignes := public._fs_lignes_etablissement(c.id, p_section);
  return jsonb_build_object('campagne', public._fs_campagne_json(c),
    'section', (select jsonb_build_object('id', x.id, 'libelle', x.libelle) from public.sections x where x.id = p_section),
    'sections', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'libelle', x.libelle,
                   'fiche', (select jsonb_build_object('statut', f.statut, 'publiee_le', f.publiee_le) from public.fs_fiches f
                               where f.campagne_id = c.id and f.niveau = 'etablissement' and f.section_id = x.id)) order by x.ordre, x.libelle), '[]'::jsonb)
                 from public.sections x where x.etablissement_id = v_etab
                   and exists (select 1 from public.classes cl where cl.section_id = x.id)),
    'departements', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'nom', d.nom,
        'animateur', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = d.animateur_id),
        'fiche', (select jsonb_build_object('id', f.id, 'statut', f.statut, 'publiee_le', f.publiee_le, 'manquantes', f.donnees -> 'manquantes')
                    from public.fs_fiches f where f.campagne_id = c.id and f.niveau = 'departement' and f.departement_id = d.id)) order by d.nom), '[]'::jsonb)
      from public.fs_departements d where d.etablissement_id = v_etab and cardinality(d.matieres) > 0),
    'enseignants', (select coalesce(jsonb_agg(jsonb_build_object('enseignant', public._libelle(p.nom, p.prenom), 'matiere', m.libelle, 'classe', cl.libelle,
        'departement', (public._fs_departement_de(m.id)).nom,
        'statut', coalesce((select f.statut from public.fs_fiches f where f.campagne_id = c.id and f.niveau = 'enseignant' and f.enseignant_id = a.enseignant_id
                              and f.matiere_id = a.matiere_id and f.classe_id = a.classe_id), 'non_commencee'),
        'fiche_id', (select f.id from public.fs_fiches f where f.campagne_id = c.id and f.niveau = 'enseignant' and f.enseignant_id = a.enseignant_id
                       and f.matiere_id = a.matiere_id and f.classe_id = a.classe_id)) order by p.nom, m.libelle, cl.ordre, cl.libelle), '[]'::jsonb)
      from public.attributions a join public.personnels p on p.id = a.enseignant_id join public.matieres m on m.id = a.matiere_id join public.classes cl on cl.id = a.classe_id
     where a.exercice_id = c.exercice_id and (p_section is null or cl.section_id = p_section)),
    'lignes_par_niveau', public._fs_agreger(v_lignes),
    'fiche', (select jsonb_build_object('id', f.id, 'statut', f.statut, 'publiee_le', f.publiee_le, 'donnees', f.donnees)
                from public.fs_fiches f where f.campagne_id = c.id and f.niveau = 'etablissement' and f.section_id is not distinct from p_section),
    'chef', (select nom_chef from public.etablissements where id = v_etab));
end $$;

/** Publication de la fiche de l'établissement ou d'une section (instantané) : signature du chef d'établissement, cachet facultatifs. */
create or replace function public.fs_etablissement_publier(p_campagne uuid, p_options jsonb default '{}'::jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); c public.fs_campagnes := public._fs_campagne(p_campagne, v_etab); v_lignes jsonb; f public.fs_fiches; v_de text;
        v_section uuid;
begin
  begin v_section := nullif(p_options ->> 'section_id', '')::uuid; exception when others then v_section := null; end;
  if v_section is not null and not exists (select 1 from public.sections where id = v_section and etablissement_id = v_etab) then
    raise exception 'Section introuvable.' using errcode = 'P0001'; end if;
  v_lignes := public._fs_agreger(public._fs_lignes_etablissement(c.id, v_section));
  if jsonb_array_length(v_lignes) = 0 then raise exception 'Aucune fiche reçue : rien à compiler.' using errcode = 'P0001'; end if;
  select statut into v_de from public.fs_fiches where campagne_id = c.id and niveau = 'etablissement' and section_id is not distinct from v_section;
  insert into public.fs_fiches (etablissement_id, campagne_id, niveau, section_id, statut, destinataire, donnees, publiee_le, publiee_par, maj_par)
  values (v_etab, c.id, 'etablissement', v_section, 'publiee', 'administration',
          jsonb_build_object('lignes', v_lignes, 'observations', left(btrim(coalesce(p_options ->> 'observations', '')), 2000),
                             'signature', coalesce((p_options ->> 'signature')::boolean, false), 'cachet', coalesce((p_options ->> 'cachet')::boolean, false),
                             'section', (select libelle from public.sections where id = v_section),
                             'chef', (select nom_chef from public.etablissements where id = v_etab)), now(), auth.uid(), auth.uid())
  on conflict (campagne_id, coalesce(section_id, '00000000-0000-0000-0000-000000000000'::uuid)) where niveau = 'etablissement'
  do update set donnees = excluded.donnees, statut = 'publiee', publiee_le = now(), publiee_par = auth.uid(), maj_le = now(), maj_par = auth.uid()
  returning * into f;
  perform public._fs_historiser(f.id, v_de, 'publiee', 'Fiche ' || coalesce('de la section ' || (f.donnees ->> 'section'), 'de l''établissement') || ' publiée');
  return public._fs_fiche_json(f);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 8. Notifications (bulle) : ouverture de campagne, fiche renvoyée, fiches reçues
-- ---------------------------------------------------------------------------------------------------------
create or replace function public.fs_alertes() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi(); v_ex uuid := public._fs_exercice(moi.etablissement_id); v jsonb := '[]'::jsonb;
begin
  -- enseignant : campagne ouverte et fiches à faire
  v := v || coalesce((select jsonb_agg(jsonb_build_object('cle', 'ouverture:' || c.id, 'type', 'ouverture', 'campagne_id', c.id,
            'message', format('Fiches statistiques du trimestre %s attendues jusqu''au %s', c.trimestre, to_char(c.cloture, 'DD/MM/YYYY'))))
      from public.fs_campagnes c
     where c.etablissement_id = moi.etablissement_id and c.exercice_id = v_ex and public._aujourdhui() between c.ouverture and c.cloture
       and exists (select 1 from public.attributions a where a.exercice_id = c.exercice_id and a.enseignant_id = moi.id
                     and not exists (select 1 from public.fs_fiches f where f.campagne_id = c.id and f.niveau = 'enseignant' and f.enseignant_id = moi.id
                                       and f.matiere_id = a.matiere_id and f.classe_id = a.classe_id and f.statut = 'publiee'))), '[]'::jsonb);
  -- enseignant : fiche renvoyée pour correction
  v := v || coalesce((select jsonb_agg(jsonb_build_object('cle', 'retour:' || f.id || ':' || extract(epoch from f.maj_le)::bigint, 'type', 'retour', 'campagne_id', f.campagne_id,
            'message', format('Fiche statistique de %s (%s) renvoyée pour correction : %s', (select libelle from public.matieres where id = f.matiere_id),
                              (select libelle from public.classes where id = f.classe_id), f.motif_retour)))
      from public.fs_fiches f where f.enseignant_id = moi.id and f.niveau = 'enseignant' and f.statut = 'a_corriger'), '[]'::jsonb);
  -- animateur : fiches reçues
  v := v || coalesce((select jsonb_agg(jsonb_build_object('cle', 'recue:' || f.id || ':' || extract(epoch from f.publiee_le)::bigint, 'type', 'recue', 'campagne_id', f.campagne_id,
            'departement_id', d.id, 'message', format('Fiche statistique reçue : %s (%s, %s)', public._libelle(p.nom, p.prenom), (select libelle from public.matieres where id = f.matiere_id),
                                                       (select libelle from public.classes where id = f.classe_id))))
      from public.fs_fiches f join public.fs_departements d on d.id = f.departement_id join public.personnels p on p.id = f.enseignant_id
     where d.animateur_id = moi.id and f.niveau = 'enseignant' and f.statut = 'publiee' and f.destinataire = 'animateur'), '[]'::jsonb);
  -- administration : fiches de départements (et fiches envoyées directement) reçues
  if moi.role = 'admin' then
    v := v || coalesce((select jsonb_agg(jsonb_build_object('cle', 'admin:' || f.id || ':' || extract(epoch from f.publiee_le)::bigint, 'type', 'recue_admin', 'campagne_id', f.campagne_id,
              'message', case when f.niveau = 'departement' then format('Fiche du département %s reçue', (select nom from public.fs_departements where id = f.departement_id))
                              else format('Fiche statistique reçue : %s (%s)', (select public._libelle(p.nom, p.prenom) from public.personnels p where p.id = f.enseignant_id),
                                          (select libelle from public.matieres where id = f.matiere_id)) end))
        from public.fs_fiches f join public.fs_campagnes c on c.id = f.campagne_id
       where f.etablissement_id = moi.etablissement_id and c.exercice_id = v_ex and f.statut = 'publiee'
         and (f.niveau = 'departement' or (f.niveau = 'enseignant' and f.destinataire = 'administration'))), '[]'::jsonb);
  end if;
  return jsonb_build_object('alertes', (select coalesce(jsonb_agg(a || jsonb_build_object('lue', exists (select 1 from public.fs_lus l where l.personnel_id = moi.id and l.cle = a ->> 'cle'))), '[]'::jsonb)
                                         from jsonb_array_elements(v) a),
                            'non_lues', (select count(*) from jsonb_array_elements(v) a where not exists (select 1 from public.fs_lus l where l.personnel_id = moi.id and l.cle = a ->> 'cle')));
end $$;

create or replace function public.fs_alertes_lues() returns void
language plpgsql volatile security definer set search_path = '' as $$
declare moi public.personnels := public._fs_moi();
begin
  insert into public.fs_lus (personnel_id, cle) select moi.id, a ->> 'cle' from jsonb_array_elements(public.fs_alertes() -> 'alertes') a
  on conflict do nothing;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 9. Fiche de la délégation (DDES) : préremplie avec la fiche statistique interne publiée du trimestre
-- ---------------------------------------------------------------------------------------------------------
do $$ begin
  if to_regprocedure('public._inst_preremplir_base(uuid, text, text)') is null then
    alter function public._inst_preremplir(uuid, text, text) rename to _inst_preremplir_base;
  end if;
end $$;

create or replace function public._inst_preremplir(p_etab uuid, p_exercice text, p_periode text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare base jsonb := public._inst_preremplir_base(p_etab, p_exercice, p_periode); f public.fs_fiches; v_lignes jsonb; dues numeric; abs_e numeric; b_el numeric; abs_el numeric;
begin
  if p_periode !~ '^t[1-3]$' then return base; end if;
  select f2.* into f from public.fs_fiches f2 join public.fs_campagnes c on c.id = f2.campagne_id join public.exercices e on e.id = c.exercice_id
   where f2.etablissement_id = p_etab and f2.niveau = 'etablissement' and f2.section_id is null and f2.statut = 'publiee' and e.libelle = p_exercice
     and c.trimestre = substr(p_periode, 2, 1)::smallint;
  if f.id is null then return base; end if;
  select coalesce(jsonb_agg(jsonb_build_object('classe', l ->> 'niveau', 'discipline', l ->> 'matiere', 'enseignant', '', 'source', 'auto',
           'prevues_t', l -> 'prevues_t', 'prevues_p', l -> 'prevues_p', 'faites_t', l -> 'faites_t', 'faites_p', l -> 'faites_p',
           'digit_t', l -> 'digit_t', 'digit_p', l -> 'digit_p', 'heures_dues_t', l -> 'heures_dues_t', 'heures_dues_p', l -> 'heures_dues_p',
           'heures_faites_t', l -> 'heures_faites_t', 'heures_faites_p', l -> 'heures_faites_p')), '[]'::jsonb),
         sum(coalesce((l ->> 'heures_dues_t')::numeric, 0) + coalesce((l ->> 'heures_dues_p')::numeric, 0)), sum((l ->> 'abs_enseignant')::numeric),
         sum((l ->> 'base_eleves')::numeric), sum((l ->> 'abs_eleves')::numeric)
    into v_lignes, dues, abs_e, b_el, abs_el
    from jsonb_array_elements(f.donnees -> 'lignes') l;
  return public._inst_nettoyer(base || jsonb_build_object('lignes', v_lignes,
    'assiduite', jsonb_build_object('enseignants', jsonb_build_object('heures_dues', dues, 'heures_absence', abs_e),
                                    'eleves', case when abs_el is not null and b_el > 0 then jsonb_build_object('heures_dues', b_el, 'heures_absence', abs_el)
                                                   else base -> 'assiduite' -> 'eleves' end),
    'sources', coalesce(base -> 'sources', '{}'::jsonb) || jsonb_build_object('lignes', 'fiche_interne', 'fiche_interne_id', f.id)));
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 10. Droits
-- ---------------------------------------------------------------------------------------------------------
revoke execute on function public._fs_moi(), public._fs_exercice(uuid), public._fs_sous_disciplines(uuid), public._fs_initialiser(uuid),
  public._fs_departement_de(uuid), public._fs_historiser(uuid, text, text, text), public._fs_campagne(uuid, uuid), public._fs_campagne_json(public.fs_campagnes),
  public._fs_classes(uuid, uuid, uuid, uuid), public._fs_appel(uuid, uuid, smallint), public._fs_champs(), public._fs_nettoyer(jsonb, jsonb), public._fs_controler(jsonb),
  public._fs_fiche_json(public.fs_fiches), public._fs_ma_fiche(uuid), public._fs_peut_animer(uuid), public._fs_lignes_departement(uuid, uuid),
  public._fs_lignes_etablissement(uuid, uuid), public._fs_agreger(jsonb), public._inst_preremplir(uuid, text, text), public._inst_preremplir_base(uuid, text, text)
  from public, anon, authenticated;
revoke execute on function public.fs_parametres(), public.fs_departement_enregistrer(jsonb), public.fs_departement_supprimer(uuid),
  public.fs_animateur_definir(uuid, uuid[]), public.fs_animateur_de(uuid), public.fs_departements_liste(), public.fs_sous_disciplines_definir(uuid, text[]),
  public.fs_campagne_enregistrer(int, date, date), public.fs_campagne_supprimer(uuid), public.fs_accueil(), public.fs_fiche_ouvrir(uuid, uuid, uuid),
  public.fs_fiche_enregistrer(uuid, jsonb, boolean), public.fs_fiche_rouvrir(uuid), public.fs_fiche_publier(uuid), public.fs_fiche_lire(uuid),
  public.fs_departement_suivi(uuid, uuid), public.fs_fiche_renvoyer(uuid, text), public.fs_departement_publier(uuid, uuid, text),
  public.fs_etablissement_suivi(uuid, uuid), public.fs_etablissement_publier(uuid, jsonb), public.fs_alertes(), public.fs_alertes_lues() from public, anon;
grant execute on function public.fs_parametres(), public.fs_departement_enregistrer(jsonb), public.fs_departement_supprimer(uuid),
  public.fs_animateur_definir(uuid, uuid[]), public.fs_animateur_de(uuid), public.fs_departements_liste(), public.fs_sous_disciplines_definir(uuid, text[]),
  public.fs_campagne_enregistrer(int, date, date), public.fs_campagne_supprimer(uuid), public.fs_accueil(), public.fs_fiche_ouvrir(uuid, uuid, uuid),
  public.fs_fiche_enregistrer(uuid, jsonb, boolean), public.fs_fiche_rouvrir(uuid), public.fs_fiche_publier(uuid), public.fs_fiche_lire(uuid),
  public.fs_departement_suivi(uuid, uuid), public.fs_fiche_renvoyer(uuid, text), public.fs_departement_publier(uuid, uuid, text),
  public.fs_etablissement_suivi(uuid, uuid), public.fs_etablissement_publier(uuid, jsonb), public.fs_alertes(), public.fs_alertes_lues() to authenticated;
