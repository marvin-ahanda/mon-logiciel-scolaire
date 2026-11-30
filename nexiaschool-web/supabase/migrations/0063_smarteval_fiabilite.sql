-- 0063 — SmartEval : fiabilité de la réception des copies (audit).
--
-- Failles corrigées :
--  1. Composition chronométrée : à l'échéance (ou à l'envoi), une question obligatoire laissée vide faisait échouer la
--     création de la copie ; la tentative restait « en cours », la copie n'apparaissait jamais chez l'enseignant, et
--     l'erreur interrompait aussi la clôture des autres tentatives du lot. Désormais : copie toujours créée (réponse vide = 0),
--     et une tentative en erreur ne bloque plus jamais les autres.
--  2. Copies chronométrées clôturées seulement par le travailleur horaire ou l'ouverture du suivi : la page des résultats
--     clôture d'abord les compositions terminées, puis affiche les copies.
--  3. Envoi répété (réseau coupé après l'enregistrement, avant l'accusé) : l'élève recevait « déjà envoyé » sans accusé ;
--     désormais, le même envoi renvoie l'accusé de réception d'origine.
--  4. Homonymes dans une même classe : le second élève était refusé ; il est accepté s'il indique un matricule différent.
--     Le refus indique la date et le numéro d'accusé de l'envoi déjà reçu.

create or replace function public._smarteval_corriger(p_questions jsonb, p_reponses jsonb, p_strict boolean) returns jsonb
language plpgsql stable set search_path = '' as $$
declare q jsonb; v jsonb; rep jsonb := '{}'::jsonb; nb int;
begin
  for q in select * from jsonb_array_elements(p_questions) loop
    v := p_reponses -> (q ->> 'id');
    nb := jsonb_array_length(coalesce(q -> 'options', '[]'::jsonb));
    if v is null or jsonb_typeof(v) = 'null' then v := null;
    elsif q ->> 'type' in ('courte', 'paragraphe') then
      v := case when jsonb_typeof(v) in ('string', 'number') and btrim(v #>> '{}') <> ''
                then to_jsonb(left(btrim(v #>> '{}'), case when q ->> 'type' = 'courte' then 1000 else 20000 end)) end;
    elsif q ->> 'type' in ('choix', 'liste') then
      v := case when jsonb_typeof(v) = 'number' and (v #>> '{}')::numeric = trunc((v #>> '{}')::numeric) and (v #>> '{}')::numeric between 0 and nb - 1 then v end;
    elsif q ->> 'type' = 'cases' then
      if jsonb_typeof(v) <> 'array' then v := null;
      else
        select coalesce(jsonb_agg(distinct (z #>> '{}')::int order by (z #>> '{}')::int), '[]'::jsonb) into v
          from jsonb_array_elements(v) z where jsonb_typeof(z) = 'number' and (z #>> '{}')::numeric = trunc((z #>> '{}')::numeric) and (z #>> '{}')::numeric between 0 and nb - 1;
        if jsonb_array_length(v) = 0 then v := null; end if;
      end if;
    elsif q ->> 'type' = 'echelle' then
      v := case when jsonb_typeof(v) = 'number' and (v #>> '{}')::numeric = trunc((v #>> '{}')::numeric)
                 and (v #>> '{}')::numeric between (q #>> '{echelle,min}')::numeric and (q #>> '{echelle,max}')::numeric then v end;
    end if;
    if v is null and p_strict and coalesce((q ->> 'obligatoire')::boolean, false) then
      raise exception 'La question « % » est obligatoire.', left(q ->> 'intitule', 80) using errcode = 'P0001';
    end if;
    if v is not null then rep := rep || jsonb_build_object(q ->> 'id', v); end if;
  end loop;
  return jsonb_build_object('reponses', rep) || public._smarteval_noter(p_questions, rep, '{}'::jsonb);
end $$;

create or replace function public._smarteval_corriger(p_questions jsonb, p_reponses jsonb) returns jsonb
language sql stable set search_path = '' as $$ select public._smarteval_corriger(p_questions, p_reponses, true) $$;
revoke execute on function public._smarteval_corriger(jsonb, jsonb, boolean), public._smarteval_corriger(jsonb, jsonb) from public, anon, authenticated;

create or replace function public._smarteval_finaliser(p_tentative uuid, p_statut text, p_reponses jsonb default null) returns public.smarteval_tentatives
language plpgsql volatile security definer set search_path = '' as $$
declare t public.smarteval_tentatives; e public.evaluations; s public.se_evaluations; r jsonb; v_num int; v_ins uuid; x int; v_fin timestamptz; v_auto boolean;
        v_expire boolean;
begin
  select * into t from public.smarteval_tentatives where id = p_tentative;
  if t.id is null then return t; end if;
  if t.evaluation_id is not null then
    select * into e from public.evaluations where id = t.evaluation_id for update;
    v_auto := e.chrono_auto;
  else
    select * into s from public.se_evaluations where id = t.se_evaluation_id for update;
    v_auto := s.chrono_auto;
  end if;
  select * into t from public.smarteval_tentatives where id = p_tentative for update;
  if t.statut <> 'en_cours' then return t; end if;                               -- idempotence : déjà soumise ou expirée
  t := public._smarteval_borner(t, coalesce(e.ferme_le, s.ferme_le));            -- évaluation clôturée plus tôt par l'enseignant
  v_expire := now() > t.expire_le;
  if p_statut = 'expiree' and not v_expire then return t; end if;               -- pas encore l'échéance : rien à faire
  if v_expire then p_statut := 'expiree'; end if;
  if p_statut = 'soumise' and jsonb_typeof(p_reponses) = 'object' and pg_column_size(p_reponses) <= 1000000 then
    update public.smarteval_tentatives set reponses = p_reponses, sauve_le = now() where id = t.id returning * into t;   -- reçues avant l'échéance
  end if;
  v_fin := case when p_statut = 'expiree' then t.expire_le else now() end;     -- heure officielle de fin
  if p_statut = 'expiree' and not v_auto then                                     -- soumission automatique désactivée : pas de copie
    update public.smarteval_tentatives set statut = 'expiree', soumis_le = null where id = t.id returning * into t;
    return t;
  end if;
  if t.evaluation_id is not null then
    if exists (select 1 from public.soumissions where evaluation_id = e.id and identite = t.identite) then
      update public.smarteval_tentatives set statut = p_statut, soumis_le = v_fin where id = t.id returning * into t; return t;
    end if;
    r := public._smarteval_corriger(e.questions, t.reponses, false);
    select min(i.id::text)::uuid, count(*) into v_ins, x from public.inscriptions i join public.eleves el on el.id = i.eleve_id
     where i.classe_id = t.classe_id::uuid and i.exercice_id = e.exercice_id
       and (public._normaliser(el.nom || el.prenom) = public._normaliser(t.nom || t.prenom)
         or public._normaliser(el.nom || el.prenom) = public._normaliser(t.prenom || t.nom));
    if x <> 1 then v_ins := null; end if;
    if v_ins is null and t.matricule <> '' then
      select min(i.id::text)::uuid, count(*) into v_ins, x from public.inscriptions i join public.eleves el on el.id = i.eleve_id
       where i.classe_id = t.classe_id::uuid and i.exercice_id = e.exercice_id and upper(btrim(el.matricule)) = t.matricule;
      if x <> 1 then v_ins := null; end if;
    end if;
    select coalesce(max(numero), 0) + 1 into v_num from public.soumissions where evaluation_id = e.id;
    insert into public.soumissions (evaluation_id, etablissement_id, numero, nom, prenom, classe_id, classe, inscription_id, identite,
                                    reponses, details, points, total, note20, a_corriger, matricule_saisi, soumis_le)
    values (e.id, e.etablissement_id, v_num, t.nom, t.prenom, t.classe_id::uuid, t.classe, v_ins, t.identite, r -> 'reponses', r -> 'details',
            (r ->> 'points')::numeric, (r ->> 'total')::numeric, (r ->> 'note20')::numeric, (r ->> 'a_corriger')::int, nullif(t.matricule, ''), v_fin);
  else
    if exists (select 1 from public.se_soumissions where evaluation_id = s.id and identite = t.identite) then
      update public.smarteval_tentatives set statut = p_statut, soumis_le = v_fin where id = t.id returning * into t; return t;
    end if;
    r := public._smarteval_corriger(s.questions, t.reponses, false);
    select coalesce(max(numero), 0) + 1 into v_num from public.se_soumissions where evaluation_id = s.id;
    insert into public.se_soumissions (evaluation_id, numero, nom, prenom, matricule, classe, identite, reponses, details, points, total, note20, a_corriger, soumis_le)
    values (s.id, v_num, t.nom, t.prenom, t.matricule, t.classe_id, t.identite, r -> 'reponses', r -> 'details', (r ->> 'points')::numeric,
            (r ->> 'total')::numeric, (r ->> 'note20')::numeric, (r ->> 'a_corriger')::int, v_fin);
  end if;
  update public.smarteval_tentatives set statut = p_statut, soumis_le = v_fin, numero = v_num where id = t.id returning * into t;
  return t;
end $$;

create or replace function public._smarteval_expirer(p_etab uuid, p_se uuid, p_limite integer default 100) returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare v_id uuid; n int := 0;
begin
  for v_id in select t.id from public.smarteval_tentatives t
                 left join public.evaluations e on e.id = t.evaluation_id left join public.se_evaluations s on s.id = t.se_evaluation_id
               where t.statut = 'en_cours' and least(t.expire_le, coalesce(e.ferme_le, s.ferme_le)) < now()
                 and (p_etab is null or t.evaluation_id = p_etab) and (p_se is null or t.se_evaluation_id = p_se)
               order by t.expire_le limit least(greatest(p_limite, 1), 5000) loop
    begin                                                                       -- une tentative en erreur ne bloque jamais les autres
      perform public._smarteval_finaliser(v_id, 'expiree'); n := n + 1;
    exception when others then
      raise warning 'SmartEval : clôture de la tentative % impossible : %', v_id, sqlerrm;
    end;
  end loop;
  return n;
end $$;

create or replace function public.smarteval_soumettre(p_jeton text, p jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  e public.evaluations; r jsonb; v_nom text := left(btrim(coalesce(p ->> 'nom', '')), 100); v_prenom text := left(btrim(coalesce(p ->> 'prenom', '')), 100);
  v_classe uuid; v_classe_lib text; v_ident text; v_num int; v_ins uuid; v_n int; x int; so record;
  v_mat text := upper(left(btrim(coalesce(p ->> 'matricule', '')), 40));
begin
  if coalesce(p_jeton, '') !~ '^[A-Za-z0-9_-]{20,40}$' then raise exception 'Lien invalide.' using errcode = 'P0001'; end if;
  if p is null or jsonb_typeof(p) <> 'object' or pg_column_size(p) > 1000000 then raise exception 'Formulaire invalide.' using errcode = 'P0001'; end if;
  if (public._smarteval_cible(p_jeton, false)).chrono_secondes is not null then
    return public._smarteval_soumettre_chrono(p_jeton, p);
  end if;
  select * into e from public.evaluations where id = (public._smarteval_par_jeton(p_jeton)).id for update;
  if e.id is null then
    r := public._se_soumettre(p_jeton, p);
    if r is null then raise exception 'Lien invalide : cette évaluation n''existe pas.' using errcode = 'P0001'; end if;
    return r;
  end if;
  if now() < e.publiee_le or now() > e.ferme_le then
    raise exception 'Cette évaluation est close : les réponses ne sont plus acceptées.' using errcode = 'P0001';
  end if;
  if v_nom = '' or v_prenom = '' then raise exception 'Indiquez votre nom et votre prénom.' using errcode = 'P0001'; end if;
  begin v_classe := (p ->> 'classe_id')::uuid; exception when others then v_classe := null; end;
  if v_classe is null or not v_classe = any (e.classes) then raise exception 'Choisissez votre classe.' using errcode = 'P0001'; end if;
  if e.anonyme_ia and v_mat = '' then raise exception 'Indiquez votre matricule.' using errcode = 'P0001'; end if;
  select libelle into v_classe_lib from public.classes where id = v_classe;
  v_ident := public._normaliser(v_nom) || '|' || public._normaliser(v_prenom) || '|' || v_classe;
  r := public._smarteval_corriger(e.questions, coalesce(p -> 'reponses', '{}'::jsonb));
  select * into so from public.soumissions where evaluation_id = e.id and identite = v_ident;
  if found then
    if so.reponses = r -> 'reponses' then                                       -- même envoi répété (réseau coupé avant l'accusé) : accusé renvoyé
      return jsonb_build_object('numero', so.numero, 'recu', upper(substr(md5(e.id::text || so.numero), 1, 4)) || '-' || lpad(so.numero::text, 4, '0'),
                                'soumis_le', so.soumis_le, 'nom', so.nom, 'prenom', so.prenom, 'classe', so.classe, 'evaluation', e.titre, 'deja_recu', true);
    end if;
    if v_mat <> '' and coalesce(so.matricule_saisi, '') <> '' and upper(so.matricule_saisi) <> v_mat then
      v_ident := v_ident || '#' || v_mat;                                        -- homonyme dans la classe, distingué par son matricule
      if exists (select 1 from public.soumissions where evaluation_id = e.id and identite = v_ident) then
        raise exception 'Vous avez déjà envoyé votre formulaire pour cette évaluation.' using errcode = 'P0001';
      end if;
    else
      raise exception 'Vous avez déjà envoyé votre formulaire pour cette évaluation (reçu le %, accusé n° %). Si vous êtes un autre élève portant le même nom, indiquez votre matricule.',
        to_char(so.soumis_le at time zone 'Africa/Douala', 'DD/MM/YYYY à HH24:MI'), upper(substr(md5(e.id::text || so.numero), 1, 4)) || '-' || lpad(so.numero::text, 4, '0')
        using errcode = 'P0001';
    end if;
  end if;
  select count(*) into v_n from public.soumissions where evaluation_id = e.id;
  if v_n >= 3000 then raise exception 'Nombre maximal de réponses atteint pour cette évaluation.' using errcode = 'P0001'; end if;
  select min(i.id::text)::uuid, count(*) into v_ins, x from public.inscriptions i join public.eleves el on el.id = i.eleve_id
   where i.classe_id = v_classe and i.exercice_id = e.exercice_id
     and (public._normaliser(el.nom || el.prenom) = public._normaliser(v_nom || v_prenom)
       or public._normaliser(el.nom || el.prenom) = public._normaliser(v_prenom || v_nom));
  if x <> 1 then v_ins := null; end if;
  if v_ins is null and v_mat <> '' then
    select min(i.id::text)::uuid, count(*) into v_ins, x from public.inscriptions i join public.eleves el on el.id = i.eleve_id
     where i.classe_id = v_classe and i.exercice_id = e.exercice_id and upper(btrim(el.matricule)) = v_mat;
    if x <> 1 then v_ins := null; end if;
  end if;
  select coalesce(max(numero), 0) + 1 into v_num from public.soumissions where evaluation_id = e.id;
  insert into public.soumissions (evaluation_id, etablissement_id, numero, nom, prenom, classe_id, classe, inscription_id, identite,
                                  reponses, details, points, total, note20, a_corriger, matricule_saisi)
  values (e.id, e.etablissement_id, v_num, upper(v_nom), v_prenom, v_classe, v_classe_lib, v_ins, v_ident, r -> 'reponses', r -> 'details',
          (r ->> 'points')::numeric, (r ->> 'total')::numeric, (r ->> 'note20')::numeric, (r ->> 'a_corriger')::int, nullif(v_mat, ''))
  returning numero, soumis_le, nom, prenom, classe into so;
  return jsonb_build_object('numero', so.numero, 'recu', upper(substr(md5(e.id::text || so.numero), 1, 4)) || '-' || lpad(so.numero::text, 4, '0'),
                            'soumis_le', so.soumis_le, 'nom', so.nom, 'prenom', so.prenom, 'classe', so.classe, 'evaluation', e.titre);
end $$;
alter function public.smarteval_soumettre(text, jsonb) set plan_cache_mode = force_custom_plan;

create or replace function public._se_soumettre(p_jeton text, p jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare e public.se_evaluations; c public.comptes_enseignants; o jsonb; r jsonb; v_n int; v_num int; v_ident text; so record;
        v_nom text := left(btrim(coalesce(p ->> 'nom', '')), 100); v_prenom text := left(btrim(coalesce(p ->> 'prenom', '')), 100);
        v_classe text := left(btrim(coalesce(p ->> 'classe_id', '')), 90); v_mat text := left(btrim(coalesce(p ->> 'matricule', '')), 40);
begin
  select * into e from public.se_evaluations where jeton = btrim(p_jeton) for update;
  if e.id is null then return null; end if;
  select * into c from public.comptes_enseignants where id = e.compte_id and actif;
  if c.id is null then raise exception 'Lien invalide : cette évaluation n''existe pas.' using errcode = 'P0001'; end if;
  if now() < e.publiee_le or now() > e.ferme_le then raise exception 'Cette évaluation est close : les réponses ne sont plus acceptées.' using errcode = 'P0001'; end if;
  if v_nom = '' or v_prenom = '' then raise exception 'Indiquez votre nom et votre prénom.' using errcode = 'P0001'; end if;
  if not exists (select 1 from jsonb_array_elements(public._se_classes(e)) x where x ->> 'id' = v_classe) then
    raise exception 'Choisissez votre classe.' using errcode = 'P0001';
  end if;
  if (e.demande_matricule or e.anonyme_ia) and v_mat = '' then raise exception 'Indiquez votre matricule.' using errcode = 'P0001'; end if;
  v_ident := public._normaliser(v_nom) || '|' || public._normaliser(v_prenom) || '|' || public._normaliser(v_classe);
  r := public._smarteval_corriger(e.questions, coalesce(p -> 'reponses', '{}'::jsonb));
  select * into so from public.se_soumissions where evaluation_id = e.id and identite = v_ident;
  if found then
    if so.reponses = r -> 'reponses' then                                       -- même envoi répété (réseau coupé avant l'accusé) : accusé renvoyé
      return jsonb_build_object('numero', so.numero, 'recu', upper(substr(md5(e.id::text || so.numero), 1, 4)) || '-' || lpad(so.numero::text, 4, '0'),
                                'soumis_le', so.soumis_le, 'nom', so.nom, 'prenom', so.prenom, 'classe', so.classe, 'evaluation', e.titre, 'deja_recu', true);
    end if;
    if v_mat <> '' and coalesce(so.matricule, '') <> '' and upper(so.matricule) <> upper(v_mat) then
      v_ident := v_ident || '#' || public._normaliser(v_mat);                    -- homonyme dans la classe, distingué par son matricule
      if exists (select 1 from public.se_soumissions where evaluation_id = e.id and identite = v_ident) then
        raise exception 'Vous avez déjà envoyé votre formulaire pour cette évaluation.' using errcode = 'P0001';
      end if;
    else
      raise exception 'Vous avez déjà envoyé votre formulaire pour cette évaluation (reçu le %, accusé n° %). Si vous êtes un autre élève portant le même nom, indiquez votre matricule.',
        to_char(so.soumis_le at time zone 'Africa/Douala', 'DD/MM/YYYY à HH24:MI'), upper(substr(md5(e.id::text || so.numero), 1, 4)) || '-' || lpad(so.numero::text, 4, '0')
        using errcode = 'P0001';
    end if;
  end if;
  o := public._se_offre(c);
  select count(*) into v_n from public.se_soumissions where evaluation_id = e.id;
  if v_n >= (o ->> 'soumissions_max')::int then
    if o ->> 'offre' in ('decouverte', 'aucune') and (o ->> 'soumissions_max')::int < (public._config()).se_soumissions_max then
      raise exception 'Cette évaluation a atteint le nombre maximal de réponses de l''offre Découverte. Prévenez votre enseignant : il peut passer à SmartEval Enseignant pour permettre à davantage d''élèves de composer.'
        using errcode = 'P0001', hint = 'smarteval:soumissions';
    end if;
    raise exception 'Nombre maximal de réponses atteint pour cette évaluation.' using errcode = 'P0001', hint = 'smarteval:soumissions';
  end if;
  select coalesce(max(numero), 0) + 1 into v_num from public.se_soumissions where evaluation_id = e.id;
  insert into public.se_soumissions (evaluation_id, numero, nom, prenom, matricule, classe, identite, reponses, details, points, total, note20, a_corriger)
  values (e.id, v_num, upper(v_nom), v_prenom, upper(v_mat), v_classe, v_ident, r -> 'reponses', r -> 'details', (r ->> 'points')::numeric,
          (r ->> 'total')::numeric, (r ->> 'note20')::numeric, (r ->> 'a_corriger')::int)
  returning numero, soumis_le, nom, prenom, classe into so;
  return jsonb_build_object('numero', so.numero, 'recu', upper(substr(md5(e.id::text || so.numero), 1, 4)) || '-' || lpad(so.numero::text, 4, '0'),
                            'soumis_le', so.soumis_le, 'nom', so.nom, 'prenom', so.prenom, 'classe', so.classe, 'evaluation', e.titre);
end $$;
revoke execute on function public._se_soumettre(text, jsonb) from public, anon, authenticated;

create or replace function public.smarteval_detail(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare e public.evaluations;
begin
  e := public._smarteval_mienne(p_id);
  perform public._smarteval_expirer(e.id, null, 5000);                    -- compositions chronométrées terminées : copies créées avant l'affichage
  return public._smarteval_json(e, true) || jsonb_build_object('soumissions', coalesce((select jsonb_agg(jsonb_build_object(
      'id', so.id, 'numero', so.numero, 'nom', so.nom, 'prenom', so.prenom, 'classe', so.classe, 'classe_id', so.classe_id,
      'matricule', el.matricule, 'reponses', so.reponses, 'details', so.details, 'points', so.points, 'total', so.total,
      'note20', so.note20, 'a_corriger', so.a_corriger, 'soumis_le', so.soumis_le) order by so.numero)
    from public.soumissions so left join public.inscriptions i on i.id = so.inscription_id left join public.eleves el on el.id = i.eleve_id
   where so.evaluation_id = e.id), '[]'::jsonb));
end $$;

create or replace function public.se_detail(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare e public.se_evaluations := public._se_mienne(p_id); c public.comptes_enseignants; o jsonb;
begin
  perform public._smarteval_expirer(null, e.id, 5000);                    -- compositions chronométrées terminées : copies créées avant l'affichage
  select * into c from public.comptes_enseignants where id = auth.uid();
  o := public._se_offre(c);
  return public._se_json(e, true) || jsonb_build_object(
    'soumissions_max', (o ->> 'soumissions_max')::int,
    'soumissions', coalesce((select jsonb_agg(jsonb_build_object(
      'id', s.id, 'numero', s.numero, 'nom', s.nom, 'prenom', s.prenom, 'classe', s.classe, 'matricule', nullif(s.matricule, ''),
      'reponses', s.reponses, 'details', s.details, 'points', s.points, 'total', s.total, 'note20', s.note20, 'a_corriger', s.a_corriger,
      'soumis_le', s.soumis_le) order by s.numero) from public.se_soumissions s where s.evaluation_id = e.id), '[]'::jsonb));
end $$;
