-- 0060 — SmartEval : correction renforcée (établissements et enseignants indépendants).
--
-- Constat (copies réelles) : des élèves ayant trouvé la bonne réponse obtenaient 0 ou aucune note.
--   1. Questions à choix publiées sans bonne réponse cochée : jamais notées, alors que la note restait affichée « /20 ».
--   2. Réponses courtes comparées mot pour mot : « IA multimodales », « Rédiger, corriger » ou « Gamma présentation PowerPoint »
--      étaient comptées fausses face à « une IA multimodale », « rédige, corrige » ou « Gamma : présentations ».
--   3. Réponses ouvertes jamais notées, corrigé impossible à rectifier une fois des copies reçues.
--
-- Principe retenu : le système ne se trompe jamais en silence.
--   * Juste avec certitude (même réponse à la casse, aux accents, à la ponctuation, aux articles, au pluriel, au féminin ou à la
--     terminaison du verbe près ; réponse attendue contenue dans une phrase de l'élève) : le point est accordé.
--   * Faux avec certitude : 0.
--   * Doute (faute d'orthographe probable, négation ajoutée, plusieurs réponses proposées, ordre des mots inversé) :
--     « À vérifier », avec la réponse attendue la plus proche ; l'enseignant accorde ou refuse d'un clic.
--   * Nombres, signes et formules : comparaison exacte et dans l'ordre (1/2 ≠ 2/1, -3 ≠ 3, x > 2 ≠ x < 2).
-- La note est calculée sur toutes les questions notées et reste « provisoire » tant qu'une réponse attend l'enseignant.
-- L'enseignant peut à tout moment modifier le corrigé (bonnes réponses, réponses acceptées, barème) : toutes les copies
-- sont recorrigées ; ses notes manuelles (ajustements) sont conservées et priment.

-- ---------------------------------------------------------------------------------------------------------
-- 1. Normalisation du texte et racines des mots
-- ---------------------------------------------------------------------------------------------------------
/** Texte comparable : minuscules, sans accents ni ponctuation, apostrophes d'élision retirées, signes mathématiques isolés. */
create or replace function public._se_texte(p text) returns text
language plpgsql immutable set search_path = '' as $$
declare s text := coalesce(p, '');
begin
  s := regexp_replace(s, '(^|\s)[àÀ](?=\s|$)', '\1 ', 'g');                       -- « à » isolé (préposition)
  s := replace(replace(replace(replace(replace(s, 'Œ', 'oe'), 'œ', 'oe'), 'Æ', 'ae'), 'æ', 'ae'), 'ß', 'ss');
  s := lower(translate(s, 'ÀÁÂÃÄÅàáâãäåÇçÈÉÊËèéêëÌÍÎÏìíîïÑñÒÓÔÕÖØòóôõöøÙÚÛÜùúûüÝýÿ’‘`´−–—×÷',
                          'AAAAAAaaaaaaCcEEEEeeeeIIIIiiiiNnOOOOOOooooooUUUUuuuuYyy''''''''---*/'));
  s := regexp_replace(s, '(\d),(\d)', '\1.\2', 'g');                                -- virgule décimale : 3,5 = 3.5
  s := regexp_replace(s, '(^|[^a-z0-9])(qu|[ldjmtscn])''', '\1 ', 'g');            -- élisions : l', d', qu', n'…
  s := regexp_replace(s, '(^|[^a-z0-9])-(?=[0-9])', '\1 neg', 'g');                 -- nombre négatif : -3 ≠ 3
  s := regexp_replace(s, '([a-z])-(?=[a-z])', '\1 ', 'g');                          -- trait d'union : multi-modal = multi modal
  s := regexp_replace(s, '([a-z]{2})-(?=[0-9])', '\1 ', 'g');                       -- covid-19 = covid 19
  s := regexp_replace(s, '([-+*/=<>%^°²³√π≤≥≠])', ' \1 ', 'g');                    -- signes isolés
  s := regexp_replace(s, '[^a-z0-9.+*/=<>%^°²³√π≤≥≠-]+', ' ', 'g');                -- reste de la ponctuation
  s := regexp_replace(s, '([a-z]{2})\s+[-+*/](?=\s)', '\1', 'g');                   -- « rédige / corrige », « Gamma – présentations » :
  s := regexp_replace(s, '(^|\s)[-+*/]\s+(?=[a-z]{2})', '\1 ', 'g');                --   entre deux mots, ce n'est pas un signe
  s := regexp_replace(s, '\.(?![0-9])|(^|[^0-9])\.', '\1 ', 'g');                   -- point hors d'un nombre décimal
  return btrim(regexp_replace(s, '\s+', ' ', 'g'));
end $$;

/** Racine d'un mot : pluriel, féminin et terminaisons verbales usuelles retirés (rédiger = rédige = rédigé = rédigent). */
create or replace function public._se_racine(w text) returns text
language plpgsql immutable set search_path = '' as $$
declare s text := coalesce(w, ''); suf text; passe int; change boolean;
begin
  if s ~ '^[0-9]+(\.[0-9]+)?$' then                                   -- nombre : 03 = 3, 3.50 = 3.5
    return (s::numeric)::float8::text;
  end if;
  if s ~ '[^a-z]' then return s; end if;                               -- signes, nombres signés : tels quels
  if length(s) > 4 and s like '%aux' then s := left(s, -3) || 'al';
  elsif length(s) > 3 and s ~ '[sx]$' and s !~ 'ss$' then s := left(s, -1);
  end if;
  for passe in 1 .. 2 loop
    change := false;
    foreach suf in array array['eraient', 'erions', 'eriez', 'erons', 'eront', 'erais', 'erait', 'aient', 'ement',
                               'ees', 'ee', 'er', 'ez', 'ir', 'ent', 'ant', 'ait', 'ai', 'e'] loop
      if s like '%' || suf and length(s) - length(suf) >= 3 then s := left(s, -length(suf)); change := true; exit; end if;
    end loop;
    exit when not change;
  end loop;
  return s;
end $$;

/** Mots significatifs (articles et liaisons retirés ; tous les mots si la réponse n'en contient pas d'autres). */
create or replace function public._se_mots(p_brut text[]) returns text[]
language sql immutable set search_path = '' as $$
  select coalesce(nullif(array(select x from unnest(p_brut) with ordinality u(x, o)
                                where x not in ('le', 'la', 'les', 'un', 'une', 'des', 'du', 'de', 'au', 'aux', 'et', 'the', 'an', 'of')
                                order by o), '{}'), p_brut)
$$;

/** Distance d'édition (Levenshtein), limitée aux mots courts. */
create or replace function public._se_distance(a text, b text) returns integer
language plpgsql immutable set search_path = '' as $$
declare la int := length(a); lb int := length(b); prev int[]; cur int[]; i int; j int;
begin
  if a = b then return 0; end if;
  if la = 0 or lb = 0 then return greatest(la, lb); end if;
  if abs(la - lb) > 2 or la > 60 or lb > 60 then return 99; end if;
  prev := array(select generate_series(0, lb));
  for i in 1 .. la loop
    cur := array[i];
    for j in 1 .. lb loop
      cur := cur || least(prev[j + 1] + 1, cur[j] + 1, prev[j] + case when substr(a, i, 1) = substr(b, j, 1) then 0 else 1 end);
    end loop;
    prev := cur;
  end loop;
  return prev[lb + 1];
end $$;

/** Faute d'orthographe probable : mots (sans chiffre) de même initiale, une lettre d'écart (deux pour les mots longs). */
create or replace function public._se_proche(a text, b text) returns boolean
language sql immutable set search_path = '' as $$
  select a ~ '^[a-z]+$' and b ~ '^[a-z]+$' and left(a, 1) = left(b, 1) and length(a) >= 5
     and public._se_distance(a, b) <= case when length(a) >= 9 then 2 else 1 end
$$;

-- ---------------------------------------------------------------------------------------------------------
-- 2. Comparaison d'une réponse avec une réponse acceptée
-- ---------------------------------------------------------------------------------------------------------
/**
 * La réponse attendue se trouve-t-elle dans la réponse de l'élève ?
 * { v: exact | juste | proche | faux, ordre: true si les mots sont dans un autre ordre (3 mots ou plus) }
 */
create or replace function public._se_trouve(p_attendu text, p_reponse text) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare
  na text := public._se_texte(p_attendu); nr text := public._se_texte(p_reponse);
  ea text[]; rf text[]; e text[]; r text[]; big text[]; n int; m int; i int; k int; p int; der int := 0;
  typo boolean := false; desordre boolean := false; ce text; cr text;
begin
  if na = '' or nr = '' then return jsonb_build_object('v', 'faux'); end if;
  if na = nr then return jsonb_build_object('v', 'exact'); end if;
  ea := public._se_mots(string_to_array(na, ' ')); rf := public._se_mots(string_to_array(nr, ' '));
  e := array(select public._se_racine(x) from unnest(ea) with ordinality u(x, o) order by o);
  r := array(select public._se_racine(x) from unnest(rf) with ordinality u(x, o) order by o);
  n := cardinality(e); m := cardinality(r);
  ce := array_to_string(e, ''); cr := array_to_string(r, '');
  if ce = cr then return jsonb_build_object('v', 'juste'); end if;

  -- nombres, signes, formules : suite exacte et dans l'ordre
  if exists (select 1 from unnest(e) x where x ~ '[^a-z]') then
    for i in 1 .. m - n + 1 loop
      if r[i:i + n - 1] = e then return jsonb_build_object('v', 'juste'); end if;
    end loop;
    return jsonb_build_object('v', 'faux');
  end if;

  -- mots : chaque mot attendu doit figurer dans la réponse (ou deux mots accolés : multi modal = multimodal)
  big := array(select public._se_racine(rf[x] || rf[x + 1]) from generate_series(1, m - 1) x order by x);
  for k in 1 .. n loop
    p := array_position(r, e[k]);
    if p is null then p := array_position(big, e[k]); end if;
    if p is null then
      select x into p from generate_series(1, m) x where public._se_proche(e[k], r[x]) order by x limit 1;
      if p is null then select x into p from generate_series(1, m - 1) x where public._se_proche(e[k], big[x]) order by x limit 1; end if;
      if p is null then
        -- dernier recours : toute la réponse, espaces retirés (« multi-motal » pour « multimodal »)
        if public._se_proche(ce, cr) then return jsonb_build_object('v', 'proche'); end if;
        return jsonb_build_object('v', 'faux');
      end if;
      typo := true;
    end if;
    if p < der then desordre := true; end if;
    der := p;
  end loop;
  return jsonb_build_object('v', case when typo then 'proche' else 'juste' end, 'ordre', desordre and n >= 3);
end $$;

/**
 * Réponse courte comparée à une réponse acceptée (mode souple) :
 * { v: juste | proche | negation | liste | ordre | faux }.
 */
create or replace function public._se_comparer(p_attendu text, p_reponse text) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare
  t jsonb := public._se_trouve(p_attendu, p_reponse); v text := t ->> 'v';
  ea text[]; ra text[]; e text[]; seg text; s text[]; hors int := 0; nseg int := 0;
  neg text[] := array['pas', 'non', 'ne', 'jamais', 'aucun', 'aucune', 'ni', 'sans', 'rien', 'not', 'no', 'never', 'none', 'nothing'];
begin
  if v = 'exact' then return jsonb_build_object('v', 'juste'); end if;
  if v = 'faux' then return t; end if;
  ea := string_to_array(public._se_texte(p_attendu), ' '); ra := string_to_array(public._se_texte(p_reponse), ' ');
  -- négation ajoutée par l'élève : « non renouvelable » n'est pas « renouvelable »
  if exists (select 1 from unnest(ra) x where x = any (neg) and not x = any (ea)) then return jsonb_build_object('v', 'negation'); end if;
  -- plusieurs réponses proposées (« Douala, Yaoundé, Garoua » ; « A ou B ») : un élément ne correspond à rien d'attendu
  e := array(select public._se_racine(x) from unnest(public._se_mots(ea)) x);
  foreach seg in array regexp_split_to_array(coalesce(p_reponse, ''), '[,;/]|\m[oO][uU]\M|\m[oO][rR]\M') loop
    s := array(select public._se_racine(x) from unnest(string_to_array(public._se_texte(seg), ' ')) x where x <> '');
    continue when cardinality(s) = 0;
    nseg := nseg + 1;
    if not exists (select 1 from unnest(s) a, unnest(e) b where a = b or public._se_proche(b, a)) then hors := hors + 1; end if;
  end loop;
  if nseg > 1 and hors > 0 then return jsonb_build_object('v', 'liste'); end if;
  if coalesce((t ->> 'ordre')::boolean, false) then return jsonb_build_object('v', 'ordre'); end if;
  return jsonb_build_object('v', v);
end $$;

/**
 * Correction d'une réponse courte selon le mode de la question :
 *   souple (défaut) : une des réponses acceptées, avec les tolérances sûres ci-dessus ;
 *   stricte : identique au texte près (casse, accents, espaces, ponctuation) — orthographe exigée ;
 *   mots : au moins « minimum » éléments de la liste (ex. « Citez deux verbes d'action »), points au prorata.
 * { etat: juste | partiel | faux | a_verifier, part (0..1), motif, suggestion }
 */
create or replace function public._smarteval_courte(q jsonb, p_reponse text) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare
  v_mode text := coalesce(q ->> 'mode', 'souple'); v_tol boolean := coalesce((q ->> 'tolerance')::boolean, false);
  a text; r jsonb; n int; trouve int := 0; tolere boolean := false; proches text[] := '{}'; v_motif text; v_sugg text; rang int := 0; x int;
begin
  if v_mode = 'stricte' then
    if exists (select 1 from jsonb_array_elements_text(q -> 'acceptees') y where public._se_texte(y) = public._se_texte(p_reponse) and public._se_texte(y) <> '') then
      return jsonb_build_object('etat', 'juste', 'part', 1);
    end if;
    return jsonb_build_object('etat', 'faux', 'part', 0);
  end if;

  if v_mode = 'mots' then
    n := least(greatest(coalesce((q ->> 'minimum')::int, 1), 1), greatest(jsonb_array_length(q -> 'acceptees'), 1));
    for a in select * from jsonb_array_elements_text(q -> 'acceptees') loop
      r := public._se_trouve(a, p_reponse);
      if r ->> 'v' in ('exact', 'juste') then trouve := trouve + 1;
      elsif r ->> 'v' = 'proche' then
        if v_tol then trouve := trouve + 1; tolere := true; else proches := proches || a; end if;
      end if;
    end loop;
    if trouve >= n then return jsonb_build_object('etat', 'juste', 'part', 1, 'motif', case when tolere then 'tolere' end, 'trouves', trouve, 'minimum', n); end if;
    if cardinality(proches) > 0 then
      return jsonb_build_object('etat', 'a_verifier', 'motif', 'orthographe', 'suggestion', array_to_string(proches, ' ; '), 'trouves', trouve, 'minimum', n);
    end if;
    return jsonb_build_object('etat', case when trouve > 0 then 'partiel' else 'faux' end, 'part', round(trouve::numeric / n, 4), 'trouves', trouve, 'minimum', n);
  end if;

  -- souple : la meilleure réponse acceptée l'emporte
  for a in select * from jsonb_array_elements_text(q -> 'acceptees') loop
    r := public._se_comparer(a, p_reponse);
    if r ->> 'v' = 'juste' then return jsonb_build_object('etat', 'juste', 'part', 1); end if;
    if r ->> 'v' = 'proche' and v_tol then return jsonb_build_object('etat', 'juste', 'part', 1, 'motif', 'tolere', 'suggestion', a); end if;
    x := case r ->> 'v' when 'proche' then 4 when 'ordre' then 3 when 'negation' then 2 when 'liste' then 1 else 0 end;
    if x > rang then rang := x; v_sugg := a;
      v_motif := case r ->> 'v' when 'proche' then 'orthographe' else r ->> 'v' end; end if;
  end loop;
  if rang > 0 then return jsonb_build_object('etat', 'a_verifier', 'motif', v_motif, 'suggestion', v_sugg); end if;
  return jsonb_build_object('etat', 'faux', 'part', 0);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 3. Notation d'une copie (réponses déjà contrôlées) avec les ajustements de l'enseignant
-- ---------------------------------------------------------------------------------------------------------
/**
 * { details, points, total, note20, a_corriger }
 * details[] : { id, etat, correct, obtenu, max, a_corriger, motif, suggestion, auto, ajuste }
 *   etat : juste | partiel | faux | vide | a_verifier | a_apprecier | sans_corrige | non_note
 * total = toutes les questions notées ; note20 provisoire tant que a_corriger > 0 (réponses en attente comptées 0).
 */
create or replace function public._smarteval_noter(p_questions jsonb, p_reponses jsonb, p_ajust jsonb default '{}'::jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare
  q jsonb; v jsonb; det jsonb := '[]'::jsonb; typ text; pts numeric; vide boolean; r jsonb; aj jsonb;
  v_etat text; o numeric; auto numeric; v_motif text; v_sugg text; tot numeric := 0; obt numeric := 0; note_sur numeric := 0; attente int := 0;
begin
  for q in select * from jsonb_array_elements(coalesce(p_questions, '[]'::jsonb)) loop
    typ := q ->> 'type'; pts := coalesce((q ->> 'points')::numeric, 0);
    v := coalesce(p_reponses, '{}'::jsonb) -> (q ->> 'id');
    vide := v is null or jsonb_typeof(v) = 'null' or (jsonb_typeof(v) = 'string' and btrim(v #>> '{}') = '')
            or (jsonb_typeof(v) = 'array' and jsonb_array_length(v) = 0);
    v_etat := null; o := null; v_motif := null; v_sugg := null; r := null;
    if typ = 'echelle' or pts <= 0 then v_etat := 'non_note';
    elsif vide then v_etat := 'vide'; o := 0;
    elsif typ in ('choix', 'liste', 'cases') then
      if jsonb_array_length(coalesce(q -> 'bonnes', '[]'::jsonb)) = 0 then v_etat := 'sans_corrige';
      elsif typ = 'cases' then v_etat := case when jsonb_typeof(v) = 'array' and (q -> 'bonnes') @> v and v @> (q -> 'bonnes') then 'juste' else 'faux' end;
      else v_etat := case when jsonb_typeof(v) = 'number' and (q -> 'bonnes') @> jsonb_build_array((v #>> '{}')::int) then 'juste' else 'faux' end;
      end if;
      o := case v_etat when 'juste' then pts when 'faux' then 0 end;
    elsif typ = 'courte' and jsonb_array_length(coalesce(q -> 'acceptees', '[]'::jsonb)) > 0 then
      r := public._smarteval_courte(q, v #>> '{}');
      v_etat := r ->> 'etat'; v_motif := r ->> 'motif'; v_sugg := r ->> 'suggestion';
      o := case when v_etat <> 'a_verifier' then round(pts * coalesce((r ->> 'part')::numeric, 0), 2) end;
    else v_etat := 'a_apprecier';                                          -- paragraphe, ou réponse courte sans corrigé
    end if;
    auto := o;
    aj := coalesce(p_ajust, '{}'::jsonb) -> (q ->> 'id');
    if v_etat <> 'non_note' and aj is not null and jsonb_typeof(aj -> 'obtenu') = 'number' then
      o := least(greatest((aj ->> 'obtenu')::numeric, 0), pts);
      v_etat := case when o >= pts then 'juste' when o <= 0 then 'faux' else 'partiel' end;
    else aj := null;
    end if;
    if v_etat <> 'non_note' then
      tot := tot + pts;
      if v_etat in ('a_verifier', 'a_apprecier', 'sans_corrige') then attente := attente + 1;
      else obt := obt + o; note_sur := note_sur + pts; end if;
    end if;
    det := det || jsonb_build_object(
      'id', q ->> 'id', 'etat', v_etat,
      'correct', case when v_etat = 'juste' then true when v_etat in ('faux', 'vide', 'partiel') then false end,
      'obtenu', o, 'max', case when v_etat <> 'non_note' then pts end,
      'a_corriger', v_etat in ('a_verifier', 'a_apprecier', 'sans_corrige'),
      'motif', v_motif, 'suggestion', v_sugg, 'auto', auto, 'ajuste', aj is not null,
      'trouves', (r ->> 'trouves')::int, 'minimum', (r ->> 'minimum')::int);
  end loop;
  return jsonb_build_object('details', det, 'points', case when tot > 0 then obt end, 'total', case when tot > 0 then tot end,
                            'note20', case when tot > 0 and note_sur > 0 then round(obt / tot * 20, 2) end, 'a_corriger', attente);
end $$;

/** Contrôle et correction d'un formulaire : { reponses, details, points, total, note20, a_corriger }. */
create or replace function public._smarteval_corriger(p_questions jsonb, p_reponses jsonb) returns jsonb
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
    if v is null and coalesce((q ->> 'obligatoire')::boolean, false) then
      raise exception 'La question « % » est obligatoire.', left(q ->> 'intitule', 80) using errcode = 'P0001';
    end if;
    if v is not null then rep := rep || jsonb_build_object(q ->> 'id', v); end if;
  end loop;
  return jsonb_build_object('reponses', rep) || public._smarteval_noter(p_questions, rep, '{}'::jsonb);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 4. Questions : mode de correction des réponses courtes, corrigé obligatoire pour les questions à choix notées
-- ---------------------------------------------------------------------------------------------------------
create or replace function public._smarteval_questions(p jsonb) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare
  q jsonb; r jsonb := '[]'::jsonb; n int := 0; ids text[] := '{}'; v_id text; v_type text; v_int text; v_mode text;
  opts jsonb; o jsonb; bonnes jsonb; b jsonb; acc jsonb; a jsonb; nb int; v_min int; v_max int; pts numeric; v_minimum int;
begin
  if p is null or jsonb_typeof(p) <> 'array' or jsonb_array_length(p) = 0 then
    raise exception 'Ajoutez au moins une question.' using errcode = 'P0001';
  end if;
  if jsonb_array_length(p) > 100 then raise exception '100 questions au plus.' using errcode = 'P0001'; end if;
  for q in select * from jsonb_array_elements(p) loop
    n := n + 1;
    if jsonb_typeof(q) <> 'object' then raise exception 'Question % invalide.', n using errcode = 'P0001'; end if;
    v_id := coalesce(nullif(q ->> 'id', ''), 'q' || n);
    if v_id !~ '^[A-Za-z0-9_-]{1,24}$' or v_id = any (ids) then v_id := 'q' || n || '_' || substr(md5(random()::text), 1, 4); end if;
    ids := ids || v_id;
    v_type := coalesce(q ->> 'type', 'courte');
    if v_type not in ('courte', 'paragraphe', 'choix', 'cases', 'liste', 'echelle') then
      raise exception 'Question % : type « % » inconnu.', n, v_type using errcode = 'P0001';
    end if;
    v_int := btrim(coalesce(q ->> 'intitule', ''));
    if v_int = '' then raise exception 'Question % : écrivez l''intitulé de la question.', n using errcode = 'P0001'; end if;
    if char_length(v_int) > 1000 then raise exception 'Question % : intitulé trop long (1 000 caractères au plus).', n using errcode = 'P0001'; end if;
    pts := case when v_type = 'echelle' then 0 when jsonb_typeof(q -> 'points') = 'number' then least(greatest((q ->> 'points')::numeric, 0), 100) else 0 end;
    opts := '[]'::jsonb; bonnes := '[]'::jsonb; acc := '[]'::jsonb; v_mode := null; v_minimum := null;
    if v_type in ('choix', 'cases', 'liste') then
      for o in select * from jsonb_array_elements(coalesce(q -> 'options', '[]'::jsonb)) loop
        if jsonb_typeof(o) = 'string' and btrim(o #>> '{}') <> '' then opts := opts || to_jsonb(left(btrim(o #>> '{}'), 300)); end if;
      end loop;
      nb := jsonb_array_length(opts);
      if nb = 0 then raise exception 'Question % : ajoutez au moins une option de réponse.', n using errcode = 'P0001'; end if;
      if nb > 30 then raise exception 'Question % : 30 options au plus.', n using errcode = 'P0001'; end if;
      for b in select * from jsonb_array_elements(coalesce(q -> 'bonnes', '[]'::jsonb)) loop
        if jsonb_typeof(b) = 'number' and (b #>> '{}')::numeric between 0 and nb - 1 and not bonnes @> jsonb_build_array((b #>> '{}')::int) then
          bonnes := bonnes || jsonb_build_array((b #>> '{}')::int);
        end if;
      end loop;
      if v_type in ('choix', 'liste') and jsonb_array_length(bonnes) > 1 then bonnes := jsonb_build_array(bonnes -> 0); end if;
      if pts > 0 and jsonb_array_length(bonnes) = 0 then
        raise exception 'Question % : indiquez la bonne réponse (bouton ✓), ou mettez 0 point si la question n''est pas notée. Sans corrigé, les élèves ne pourraient pas obtenir leurs points.', n
          using errcode = 'P0001';
      end if;
    elsif v_type = 'courte' then
      for a in select * from jsonb_array_elements(coalesce(q -> 'acceptees', '[]'::jsonb)) loop
        if jsonb_typeof(a) = 'string' and btrim(a #>> '{}') <> '' and jsonb_array_length(acc) < 50 then acc := acc || to_jsonb(left(btrim(a #>> '{}'), 200)); end if;
      end loop;
      v_mode := case when q ->> 'mode' in ('stricte', 'mots') then q ->> 'mode' else 'souple' end;
      if v_mode = 'mots' then
        v_minimum := case when jsonb_typeof(q -> 'minimum') = 'number' then greatest((q ->> 'minimum')::numeric, 1)::int else 1 end;
        if jsonb_array_length(acc) > 0 and v_minimum > jsonb_array_length(acc) then
          raise exception 'Question % : le nombre d''éléments exigés (%) dépasse celui des éléments acceptés (%).', n, v_minimum, jsonb_array_length(acc) using errcode = 'P0001';
        end if;
      end if;
    end if;
    v_min := case when (q #>> '{echelle,min}') = '0' then 0 else 1 end;
    v_max := case when jsonb_typeof(q #> '{echelle,max}') = 'number' then least(greatest((q #>> '{echelle,max}')::numeric, 2), 10)::int else 5 end;
    r := r || jsonb_build_array(jsonb_build_object(
      'id', v_id, 'type', v_type, 'intitule', v_int,
      'aide', left(btrim(coalesce(q ->> 'aide', '')), 500),
      'obligatoire', coalesce(q -> 'obligatoire' = 'true'::jsonb, false),
      'points', pts,
      'notion', left(btrim(coalesce(q ->> 'notion', '')), 120),
      'options', opts, 'bonnes', bonnes, 'acceptees', acc,
      'echelle', case when v_type = 'echelle' then jsonb_build_object('min', v_min, 'max', v_max,
        'libelle_min', left(btrim(coalesce(q #>> '{echelle,libelle_min}', '')), 60), 'libelle_max', left(btrim(coalesce(q #>> '{echelle,libelle_max}', '')), 60)) end)
      || case when v_type = 'courte' then jsonb_build_object('mode', v_mode, 'minimum', v_minimum, 'tolerance', coalesce(q -> 'tolerance' = 'true'::jsonb, false))
              else '{}'::jsonb end);
  end loop;
  return r;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 5. Ajustements de l'enseignant, recorrection des copies
-- ---------------------------------------------------------------------------------------------------------
alter table public.soumissions add column if not exists ajustements jsonb not null default '{}'::jsonb;
alter table public.se_soumissions add column if not exists ajustements jsonb not null default '{}'::jsonb;

/** Recorrige toutes les copies d'une évaluation (établissement) ; renvoie le nombre de copies. */
create or replace function public._smarteval_recorriger(p_eval uuid) returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare n int;
begin
  update public.soumissions s set details = x.r -> 'details', points = (x.r ->> 'points')::numeric, total = (x.r ->> 'total')::numeric,
         note20 = (x.r ->> 'note20')::numeric, a_corriger = (x.r ->> 'a_corriger')::int
    from (select so.id, public._smarteval_noter(e.questions, so.reponses, so.ajustements) r
            from public.soumissions so join public.evaluations e on e.id = so.evaluation_id where so.evaluation_id = p_eval) x
   where x.id = s.id;
  get diagnostics n = row_count;
  return n;
end $$;

/** Recorrige toutes les copies d'une évaluation (enseignant indépendant). */
create or replace function public._se_recorriger(p_eval uuid) returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare n int;
begin
  update public.se_soumissions s set details = x.r -> 'details', points = (x.r ->> 'points')::numeric, total = (x.r ->> 'total')::numeric,
         note20 = (x.r ->> 'note20')::numeric, a_corriger = (x.r ->> 'a_corriger')::int
    from (select so.id, public._smarteval_noter(e.questions, so.reponses, so.ajustements) r
            from public.se_soumissions so join public.se_evaluations e on e.id = so.evaluation_id where so.evaluation_id = p_eval) x
   where x.id = s.id;
  get diagnostics n = row_count;
  return n;
end $$;

/** Nouveau corrigé : seuls barème, bonnes réponses, réponses acceptées et mode de correction changent (questions et options intactes). */
create or replace function public._smarteval_fusion_corrige(p_questions jsonb, p_corrige jsonb) returns jsonb
language plpgsql volatile set search_path = '' as $$
declare q jsonb; c jsonb; r jsonb := '[]'::jsonb;
begin
  if p_corrige is null or jsonb_typeof(p_corrige) <> 'array' then raise exception 'Corrigé invalide.' using errcode = 'P0001'; end if;
  for q in select * from jsonb_array_elements(p_questions) loop
    c := (select x from jsonb_array_elements(p_corrige) x where x ->> 'id' = q ->> 'id' limit 1);
    if c is not null then
      q := q || jsonb_strip_nulls(jsonb_build_object('points', c -> 'points', 'bonnes', c -> 'bonnes', 'acceptees', c -> 'acceptees',
                                                     'mode', c -> 'mode', 'minimum', c -> 'minimum', 'tolerance', c -> 'tolerance'));
      if q ->> 'type' = 'courte' and c ? 'minimum' and jsonb_typeof(c -> 'minimum') = 'null' then q := q - 'minimum'; end if;
    end if;
    r := r || jsonb_build_array(q);
  end loop;
  return public._smarteval_questions(r);
end $$;

create or replace function public.smarteval_corrige_modifier(p_id uuid, p_corrige jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare e public.evaluations := public._smarteval_mienne(p_id); v_q jsonb;
begin
  v_q := public._smarteval_fusion_corrige(e.questions, p_corrige);
  update public.evaluations set questions = v_q where id = e.id;
  return jsonb_build_object('copies', public._smarteval_recorriger(e.id), 'questions', v_q);
end $$;

create or replace function public.se_corrige_modifier(p_id uuid, p_corrige jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare e public.se_evaluations := public._se_mienne(p_id); v_q jsonb;
begin
  v_q := public._smarteval_fusion_corrige(e.questions, p_corrige);
  update public.se_evaluations set questions = v_q where id = e.id;
  return jsonb_build_object('copies', public._se_recorriger(e.id), 'questions', v_q);
end $$;

/** Ajustement d'une note par l'enseignant : p_obtenu entre 0 et le barème ; null rend la main à la correction automatique. */
create or replace function public._smarteval_ajustement(p_ajust jsonb, p_questions jsonb, p_question text, p_obtenu numeric) returns jsonb
language plpgsql stable set search_path = '' as $$
declare q jsonb := (select x from jsonb_array_elements(p_questions) x where x ->> 'id' = p_question limit 1); pts numeric;
begin
  pts := coalesce((q ->> 'points')::numeric, 0);
  if q is null or q ->> 'type' = 'echelle' or pts <= 0 then raise exception 'Question introuvable ou non notée.' using errcode = 'P0001'; end if;
  if p_obtenu is null then return coalesce(p_ajust, '{}'::jsonb) - p_question; end if;
  if p_obtenu < 0 or p_obtenu > pts then
    raise exception 'La note doit être comprise entre 0 et % point(s).', trim_scale(pts) using errcode = 'P0001';
  end if;
  return coalesce(p_ajust, '{}'::jsonb) || jsonb_build_object(p_question, jsonb_build_object('obtenu', p_obtenu, 'par', auth.uid(), 'le', now()));
end $$;

create or replace function public.smarteval_ajuster(p_soumission uuid, p_question text, p_obtenu numeric) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare s public.soumissions; e public.evaluations; aj jsonb; r jsonb;
begin
  select * into s from public.soumissions where id = p_soumission;
  if s.id is null then raise exception 'Copie introuvable.' using errcode = 'P0001'; end if;
  e := public._smarteval_mienne(s.evaluation_id);
  aj := public._smarteval_ajustement(s.ajustements, e.questions, p_question, p_obtenu);
  r := public._smarteval_noter(e.questions, s.reponses, aj);
  update public.soumissions set ajustements = aj, details = r -> 'details', points = (r ->> 'points')::numeric, total = (r ->> 'total')::numeric,
         note20 = (r ->> 'note20')::numeric, a_corriger = (r ->> 'a_corriger')::int where id = s.id;
  return r - 'reponses';
end $$;

create or replace function public.se_ajuster(p_soumission uuid, p_question text, p_obtenu numeric) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare s public.se_soumissions; e public.se_evaluations; aj jsonb; r jsonb;
begin
  select * into s from public.se_soumissions where id = p_soumission;
  if s.id is null then raise exception 'Copie introuvable.' using errcode = 'P0001'; end if;
  e := public._se_mienne(s.evaluation_id);
  aj := public._smarteval_ajustement(s.ajustements, e.questions, p_question, p_obtenu);
  r := public._smarteval_noter(e.questions, s.reponses, aj);
  update public.se_soumissions set ajustements = aj, details = r -> 'details', points = (r ->> 'points')::numeric, total = (r ->> 'total')::numeric,
         note20 = (r ->> 'note20')::numeric, a_corriger = (r ->> 'a_corriger')::int where id = s.id;
  return r - 'reponses';
end $$;

/** Essai du corrigé dans l'éditeur : comment cette réponse d'élève serait-elle corrigée ? */
create or replace function public.smarteval_essayer(p_question jsonb, p_reponse text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare q jsonb;
begin
  if auth.uid() is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  if jsonb_typeof(p_question) <> 'object' or p_question ->> 'type' <> 'courte' then
    raise exception 'L''essai concerne les réponses courtes.' using errcode = 'P0001';
  end if;
  q := public._smarteval_questions(jsonb_build_array(p_question || jsonb_build_object('id', 'essai', 'points', 1, 'intitule', coalesce(nullif(btrim(p_question ->> 'intitule'), ''), 'Essai')))) -> 0;
  return public._smarteval_noter(jsonb_build_array(q), jsonb_build_object('essai', left(btrim(coalesce(p_reponse, '')), 1000)), '{}'::jsonb) -> 'details' -> 0;
end $$;

revoke execute on function public._se_texte(text), public._se_racine(text), public._se_mots(text[]), public._se_distance(text, text),
  public._se_proche(text, text), public._se_trouve(text, text), public._se_comparer(text, text), public._smarteval_courte(jsonb, text),
  public._smarteval_noter(jsonb, jsonb, jsonb), public._smarteval_corriger(jsonb, jsonb), public._smarteval_questions(jsonb),
  public._smarteval_recorriger(uuid), public._se_recorriger(uuid), public._smarteval_fusion_corrige(jsonb, jsonb),
  public._smarteval_ajustement(jsonb, jsonb, text, numeric) from public, anon, authenticated;
revoke execute on function public.smarteval_corrige_modifier(uuid, jsonb), public.se_corrige_modifier(uuid, jsonb),
  public.smarteval_ajuster(uuid, text, numeric), public.se_ajuster(uuid, text, numeric), public.smarteval_essayer(jsonb, text) from public, anon;
grant execute on function public.smarteval_corrige_modifier(uuid, jsonb), public.se_corrige_modifier(uuid, jsonb),
  public.smarteval_ajuster(uuid, text, numeric), public.se_ajuster(uuid, text, numeric), public.smarteval_essayer(jsonb, text) to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 6. Copies déjà reçues : recorrigées avec le nouveau moteur
-- ---------------------------------------------------------------------------------------------------------
update public.soumissions s set details = x.r -> 'details', points = (x.r ->> 'points')::numeric, total = (x.r ->> 'total')::numeric,
       note20 = (x.r ->> 'note20')::numeric, a_corriger = (x.r ->> 'a_corriger')::int
  from (select so.id, public._smarteval_noter(e.questions, so.reponses, so.ajustements) r
          from public.soumissions so join public.evaluations e on e.id = so.evaluation_id) x
 where x.id = s.id;
update public.se_soumissions s set details = x.r -> 'details', points = (x.r ->> 'points')::numeric, total = (x.r ->> 'total')::numeric,
       note20 = (x.r ->> 'note20')::numeric, a_corriger = (x.r ->> 'a_corriger')::int
  from (select so.id, public._smarteval_noter(e.questions, so.reponses, so.ajustements) r
          from public.se_soumissions so join public.se_evaluations e on e.id = so.evaluation_id) x
 where x.id = s.id;
