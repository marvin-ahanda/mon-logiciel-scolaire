-- Emploi du temps : maximum d'heures d'une même matière dans la journée d'une classe (contrainte obligatoire).
-- Le test de résistance (66 classes, 120 enseignants) a montré jusqu'à 6 h d'une même matière dans une journée : seules
-- les heures consécutives étaient limitées. Le moteur (src/lib/edt/moteur.js) applique désormais un maximum journalier
-- par matière : réglage de la matière (generales.matieres[discipline].max_jour, valable dans toutes les classes), sinon
-- de la classe (classes[id].max_jour_matiere), sinon valeur générale (generales.classe.max_jour_matiere) ; vide = sans limite.
-- Le serveur vérifie la même règle avant tout enregistrement d'une version (même fonction que 0027, deux ajouts marqués).
-- Les versions déjà enregistrées ne sont pas revérifiées.

/**
 * Vérifie une configuration et sa grille ; lève une exception à la première contrainte obligatoire violée.
 * Mêmes règles que le moteur (src/lib/edt/moteur.js, verifierGrille).
 */
create or replace function public._edt_valider(p_etab uuid, p_c jsonb, p_g jsonb) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_jours int[]; v_per jsonb := p_c #> '{horaires,periodes}'; v_np int; v_strict boolean;
  gen_ens jsonb := p_c #> '{generales,enseignant}'; gen_cls jsonb := p_c #> '{generales,classe}';
  v_x jsonb; v_i int; v_prec int := -1;
begin
  if jsonb_typeof(p_c) <> 'object' or jsonb_typeof(p_g) <> 'array' then raise exception 'Emploi du temps refusé : données illisibles.' using errcode = 'P0001'; end if;
  if pg_column_size(p_c) > 3000000 or jsonb_array_length(p_g) > 20000 then raise exception 'Emploi du temps refusé : données trop volumineuses.' using errcode = 'P0001'; end if;
  -- horaires
  v_jours := public._edt_jours(p_c #> '{horaires,jours}');
  if cardinality(v_jours) = 0 then raise exception 'Emploi du temps refusé : aucun jour de fonctionnement.' using errcode = 'P0001'; end if;
  if jsonb_typeof(v_per) <> 'array' or jsonb_array_length(v_per) not between 1 and 16 then raise exception 'Emploi du temps refusé : périodes de cours invalides.' using errcode = 'P0001'; end if;
  v_np := jsonb_array_length(v_per);
  for v_i in 0 .. v_np - 1 loop
    if public._edt_min(v_per -> v_i ->> 'debut') >= public._edt_min(v_per -> v_i ->> 'fin') or public._edt_min(v_per -> v_i ->> 'debut') < v_prec then
      raise exception 'Emploi du temps refusé : périodes de cours invalides.' using errcode = 'P0001';
    end if;
    v_prec := public._edt_min(v_per -> v_i ->> 'fin');
  end loop;
  if jsonb_typeof(coalesce(p_c #> '{horaires,pauses}', '[]')) <> 'array' or jsonb_array_length(coalesce(p_c #> '{horaires,pauses}', '[]')) > 30 then
    raise exception 'Emploi du temps refusé : pauses invalides.' using errcode = 'P0001';
  end if;
  for v_x in select * from jsonb_array_elements(coalesce(p_c #> '{horaires,pauses}', '[]')) loop
    if coalesce(v_x ->> 'type', '') not in ('pause', 'midi', 'interruption') or public._edt_min(v_x ->> 'debut') >= public._edt_min(v_x ->> 'fin') then
      raise exception 'Emploi du temps refusé : pauses invalides.' using errcode = 'P0001';
    end if;
    perform public._edt_jours(v_x -> 'jours');
  end loop;
  -- salles, enseignants, affectations : appartiennent à l'établissement
  if exists (select 1 from jsonb_array_elements(coalesce(p_c -> 'salles', '[]')) sl
              where not exists (select 1 from public.salles r where r.id::text = sl ->> 'id' and r.etablissement_id = p_etab)) then
    raise exception 'Emploi du temps refusé : salle inconnue.' using errcode = 'P0001';
  end if;
  if jsonb_array_length(coalesce(p_c -> 'enseignants', '[]')) > 1000 or jsonb_array_length(coalesce(p_c -> 'affectations', '[]')) > 3000 then
    raise exception 'Emploi du temps refusé : données trop volumineuses.' using errcode = 'P0001';
  end if;
  if (select count(*) <> count(distinct e ->> 'cle') or bool_or(coalesce(e ->> 'cle', '') = '') from jsonb_array_elements(coalesce(p_c -> 'enseignants', '[]')) e) then
    raise exception 'Emploi du temps refusé : enseignants invalides.' using errcode = 'P0001';
  end if;
  for v_x in select * from jsonb_array_elements(coalesce(p_c -> 'enseignants', '[]')) loop
    perform public._edt_jours(v_x -> 'jours'); perform public._edt_jours(v_x -> 'jours_preferes');
    perform public._edt_int(v_x -> 'max_jour', 1, 16); perform public._edt_int(v_x -> 'max_consecutives', 1, 16); perform public._edt_int(v_x -> 'max_semaine', 1, 80);
    if nullif(v_x ->> 'personnel_id', '') is not null and not exists (select 1 from public.personnels pe where pe.id::text = v_x ->> 'personnel_id' and pe.etablissement_id = p_etab) then
      raise exception 'Emploi du temps refusé : enseignant d''un autre établissement.' using errcode = 'P0001';
    end if;
    if jsonb_typeof(coalesce(v_x -> 'creneaux', '[]')) <> 'array' then raise exception 'Emploi du temps refusé : enseignants invalides.' using errcode = 'P0001'; end if;
    perform public._edt_min(y ->> 'debut') + public._edt_min(y ->> 'fin') from jsonb_array_elements(coalesce(v_x -> 'creneaux', '[]')) y;
  end loop;
  if (select count(*) <> count(distinct a ->> 'id') from jsonb_array_elements(coalesce(p_c -> 'affectations', '[]')) a) then
    raise exception 'Emploi du temps refusé : affectations invalides.' using errcode = 'P0001';
  end if;
  if exists (select 1 from jsonb_array_elements(coalesce(p_c -> 'affectations', '[]')) a
              where coalesce(a ->> 'volume', '') !~ '^\d{1,2}$' or (a ->> 'volume')::int not between 1 and 40
                 or not exists (select 1 from public.classes k where k.id::text = a ->> 'classe_id' and k.etablissement_id = p_etab)
                 or not exists (select 1 from jsonb_array_elements(p_c -> 'enseignants') e where e ->> 'cle' = a ->> 'enseignant')
                 or char_length(btrim(coalesce(a ->> 'discipline', ''))) not between 1 and 100
                 or (nullif(a ->> 'matiere_id', '') is not null and not exists (select 1 from public.matieres m where m.id::text = a ->> 'matiere_id' and m.etablissement_id = p_etab))) then
    raise exception 'Emploi du temps refusé : affectations invalides.' using errcode = 'P0001';
  end if;
  if exists (select 1 from jsonb_each(coalesce(p_c -> 'classes', '{}')) k
              where not exists (select 1 from public.classes z where z.id::text = k.key and z.etablissement_id = p_etab)) then
    raise exception 'Emploi du temps refusé : classe d''un autre établissement.' using errcode = 'P0001';
  end if;
  perform public._edt_int(gen_ens -> 'max_jour', 1, 16), public._edt_int(gen_ens -> 'max_consecutives', 1, 16), public._edt_int(gen_cls -> 'max_jour', 1, 16),
          public._edt_int(gen_cls -> 'max_consecutives', 1, 16), public._edt_int(gen_cls -> 'max_jour_matiere', 1, 16);
  -- réglages des classes et des matières (maximum d'heures d'une même matière par jour)
  for v_x in select value from jsonb_each(coalesce(p_c -> 'classes', '{}')) loop
    if jsonb_typeof(v_x) <> 'object' then raise exception 'Emploi du temps refusé : réglages de classe invalides.' using errcode = 'P0001'; end if;
    perform public._edt_int(v_x -> 'max_jour', 1, 16), public._edt_int(v_x -> 'max_consecutives', 1, 16), public._edt_int(v_x -> 'max_jour_matiere', 1, 16);
  end loop;
  if jsonb_typeof(coalesce(p_c #> '{generales,matieres}', '{}')) <> 'object' or (select count(*) from jsonb_object_keys(coalesce(p_c #> '{generales,matieres}', '{}'))) > 300 then
    raise exception 'Emploi du temps refusé : réglages des matières invalides.' using errcode = 'P0001';
  end if;
  for v_x in select value from jsonb_each(coalesce(p_c #> '{generales,matieres}', '{}')) loop
    if jsonb_typeof(v_x) <> 'object' then raise exception 'Emploi du temps refusé : réglages des matières invalides.' using errcode = 'P0001'; end if;
    perform public._edt_int(v_x -> 'max_jour', 1, 16);
  end loop;
  v_strict := coalesce(gen_ens ->> 'disponibilites', 'strictes') <> 'preferences';

  -- grille : lignes lues une fois
  create temp table if not exists _edt_g (c text, j int, p int, a text, s text, ens text, disc text, salle_type text) on commit drop;
  truncate pg_temp._edt_g;
  begin
    insert into pg_temp._edt_g (c, j, p, a, s)
    select r.c, r.j, r.p, nullif(r.a, ''), nullif(r.s, '') from jsonb_to_recordset(p_g) as r(c text, j int, p int, a text, s text);
  exception when others then raise exception 'Emploi du temps refusé : grille illisible.' using errcode = 'P0001';
  end;
  update pg_temp._edt_g t set ens = af ->> 'enseignant', disc = af ->> 'discipline',
         salle_type = nullif(p_c #>> array['classes', af ->> 'classe_id', 'salles', af ->> 'discipline'], '')
    from jsonb_array_elements(p_c -> 'affectations') af where af ->> 'id' = t.a;

  if exists (select 1 from pg_temp._edt_g where c is null or j is null or p is null or not (j = any (v_jours)) or p not between 0 and v_np - 1) then
    raise exception 'Emploi du temps refusé : cours placé hors des jours ou des périodes de cours.' using errcode = 'P0001';
  end if;
  -- créneau fermé par une pause ou une interruption de ce jour
  if exists (select 1 from pg_temp._edt_g t, jsonb_array_elements(coalesce(p_c #> '{horaires,pauses}', '[]')) x
              where (jsonb_array_length(coalesce(x -> 'jours', '[]')) = 0 or (x -> 'jours') @> to_jsonb(t.j))
                and public._edt_min(v_per -> t.p ->> 'debut') < public._edt_min(x ->> 'fin') and public._edt_min(v_per -> t.p ->> 'fin') > public._edt_min(x ->> 'debut')) then
    raise exception 'Emploi du temps refusé : cours placé pendant une pause ou une interruption.' using errcode = 'P0001';
  end if;
  if exists (select 1 from pg_temp._edt_g t where coalesce(p_c #> array['classes', t.c, 'interdits'], '[]') @> to_jsonb(t.j || '-' || t.p)) then
    raise exception 'Emploi du temps refusé : cours placé sur un créneau interdit à la classe.' using errcode = 'P0001';
  end if;
  if exists (select 1 from pg_temp._edt_g group by c, j, p having count(*) > 1) then
    raise exception 'Emploi du temps refusé : deux cours en même temps dans une classe.' using errcode = 'P0001';
  end if;
  if exists (select 1 from pg_temp._edt_g t where t.a is not null and (t.ens is null
              or not exists (select 1 from jsonb_array_elements(p_c -> 'affectations') af where af ->> 'id' = t.a and af ->> 'classe_id' = t.c))) then
    raise exception 'Emploi du temps refusé : cours sans affectation dans sa classe.' using errcode = 'P0001';
  end if;
  if exists (select 1 from pg_temp._edt_g where ens is not null group by ens, j, p having count(*) > 1) then
    raise exception 'Emploi du temps refusé : un enseignant a deux cours en même temps.' using errcode = 'P0001';
  end if;
  -- disponibilités strictes des enseignants
  if v_strict and exists (
      select 1 from pg_temp._edt_g t join lateral (select e from jsonb_array_elements(p_c -> 'enseignants') e where e ->> 'cle' = t.ens) z on true
       where (jsonb_array_length(coalesce(z.e -> 'jours', '[]')) > 0 and not (z.e -> 'jours') @> to_jsonb(t.j))
          or (jsonb_array_length(coalesce(z.e -> 'creneaux', '[]')) > 0 and not exists (
                select 1 from jsonb_array_elements(z.e -> 'creneaux') y
                 where public._edt_min(y ->> 'debut') <= public._edt_min(v_per -> t.p ->> 'debut') and public._edt_min(y ->> 'fin') >= public._edt_min(v_per -> t.p ->> 'fin')))) then
    raise exception 'Emploi du temps refusé : cours placé hors des disponibilités d''un enseignant.' using errcode = 'P0001';
  end if;
  -- volumes horaires exacts
  if exists (select 1 from jsonb_array_elements(p_c -> 'affectations') af
              where (select count(*) from pg_temp._edt_g t where t.a = af ->> 'id') <> (af ->> 'volume')::int) then
    raise exception 'Emploi du temps refusé : volume horaire non respecté.' using errcode = 'P0001';
  end if;
  -- permanences : nombre exact, jours et plage autorisés
  if exists (select 1 from (select distinct t.c from pg_temp._edt_g t
                             union select k.key from jsonb_each(coalesce(p_c -> 'classes', '{}')) k
                              where coalesce(public._edt_int(k.value #> '{permanences,heures}', 0, 40), 0) > 0) z
              where (select count(*) from pg_temp._edt_g t where t.c = z.c and t.a is null)
                    <> coalesce(public._edt_int(p_c #> array['classes', z.c, 'permanences', 'heures'], 0, 40), 0)) then
    raise exception 'Emploi du temps refusé : nombre d''heures de permanence non respecté.' using errcode = 'P0001';
  end if;
  if exists (select 1 from pg_temp._edt_g t, lateral (select p_c #> array['classes', t.c, 'permanences'] pm) z
              where t.a is null and z.pm is not null
                and ((jsonb_array_length(coalesce(z.pm -> 'jours', '[]')) > 0 and not (z.pm -> 'jours') @> to_jsonb(t.j))
                  or (coalesce(z.pm ->> 'debut', '') <> '' and public._edt_min(v_per -> t.p ->> 'debut') < public._edt_min(z.pm ->> 'debut'))
                  or (coalesce(z.pm ->> 'fin', '') <> '' and public._edt_min(v_per -> t.p ->> 'fin') > public._edt_min(z.pm ->> 'fin')))) then
    raise exception 'Emploi du temps refusé : permanence placée hors de sa plage autorisée.' using errcode = 'P0001';
  end if;
  -- salles : de l'établissement, du type exigé, jamais deux cours à la fois
  if exists (select 1 from pg_temp._edt_g t where t.s is not null and not exists (select 1 from public.salles r where r.id::text = t.s and r.etablissement_id = p_etab))
     or exists (select 1 from pg_temp._edt_g t where t.salle_type is not null and not exists (select 1 from public.salles r where r.id::text = t.s and r.etablissement_id = p_etab and r.type = t.salle_type)) then
    raise exception 'Emploi du temps refusé : salle spécialisée manquante ou inadaptée.' using errcode = 'P0001';
  end if;
  if exists (select 1 from pg_temp._edt_g where s is not null group by s, j, p having count(*) > 1) then
    raise exception 'Emploi du temps refusé : une salle est occupée par deux cours en même temps.' using errcode = 'P0001';
  end if;
  -- maximums d'heures par jour
  if exists (select 1 from pg_temp._edt_g t where t.a is not null group by t.c, t.j
              having count(*) > coalesce(public._edt_int(p_c #> array['classes', t.c, 'max_jour'], 1, 16), public._edt_int(gen_cls -> 'max_jour', 1, 16), 99)) then
    raise exception 'Emploi du temps refusé : trop d''heures de cours dans la journée pour une classe.' using errcode = 'P0001';
  end if;
  if exists (select 1 from pg_temp._edt_g t join lateral (select e from jsonb_array_elements(p_c -> 'enseignants') e where e ->> 'cle' = t.ens) z on true
              group by t.ens, t.j, z.e having count(*) > coalesce(public._edt_int(z.e -> 'max_jour', 1, 16), public._edt_int(gen_ens -> 'max_jour', 1, 16), 99)) then
    raise exception 'Emploi du temps refusé : trop d''heures dans la journée pour un enseignant.' using errcode = 'P0001';
  end if;
  -- maximum d'heures d'une même matière dans la journée d'une classe : réglage de la matière, sinon de la classe, sinon général
  if exists (select 1 from pg_temp._edt_g t where t.a is not null group by t.c, t.j, t.disc
              having count(*) > coalesce(public._edt_int(p_c #> array['generales', 'matieres', t.disc, 'max_jour'], 1, 16),
                                         public._edt_int(p_c #> array['classes', t.c, 'max_jour_matiere'], 1, 16),
                                         public._edt_int(gen_cls -> 'max_jour_matiere', 1, 16), 99)) then
    raise exception 'Emploi du temps refusé : trop d''heures d''une même matière dans la journée pour une classe.' using errcode = 'P0001';
  end if;
  -- heures consécutives : deux périodes s'enchaînent si aucune pause de midi ni interruption ne les sépare ce jour-là
  create temp table if not exists _edt_seg (j int, p int, seg int) on commit drop;
  truncate pg_temp._edt_seg;
  insert into pg_temp._edt_seg
  select j, p, (select count(*) from generate_series(0, p - 1) q
                 where exists (select 1 from jsonb_array_elements(coalesce(p_c #> '{horaires,pauses}', '[]')) x
                                where x ->> 'type' in ('midi', 'interruption')
                                  and (jsonb_array_length(coalesce(x -> 'jours', '[]')) = 0 or (x -> 'jours') @> to_jsonb(j))
                                  and public._edt_min(x ->> 'debut') >= public._edt_min(v_per -> q ->> 'fin')
                                  and public._edt_min(x ->> 'fin') <= public._edt_min(v_per -> (q + 1) ->> 'debut')))
    from unnest(v_jours) j, generate_series(0, v_np - 1) p;
  if exists (
      select 1 from (select t.ens, t.j, s.seg, t.p - row_number() over (partition by t.ens, t.j, s.seg order by t.p) grp
                       from pg_temp._edt_g t join pg_temp._edt_seg s on s.j = t.j and s.p = t.p where t.ens is not null) r
        join lateral (select e from jsonb_array_elements(p_c -> 'enseignants') e where e ->> 'cle' = r.ens) z on true
       group by r.ens, r.j, r.seg, r.grp, z.e
      having count(*) > coalesce(public._edt_int(z.e -> 'max_consecutives', 1, 16), public._edt_int(gen_ens -> 'max_consecutives', 1, 16), 99)) then
    raise exception 'Emploi du temps refusé : trop d''heures consécutives pour un enseignant.' using errcode = 'P0001';
  end if;
  if exists (
      select 1 from (select t.c, t.j, t.disc, s.seg, t.p - row_number() over (partition by t.c, t.j, t.disc, s.seg order by t.p) grp
                       from pg_temp._edt_g t join pg_temp._edt_seg s on s.j = t.j and s.p = t.p where t.a is not null) r
       group by r.c, r.j, r.disc, r.seg, r.grp
      having count(*) > coalesce(public._edt_int(p_c #> array['classes', r.c, 'max_consecutives'], 1, 16), public._edt_int(gen_cls -> 'max_consecutives', 1, 16), 99)) then
    raise exception 'Emploi du temps refusé : trop d''heures consécutives d''une même matière dans une classe.' using errcode = 'P0001';
  end if;
end $$;
