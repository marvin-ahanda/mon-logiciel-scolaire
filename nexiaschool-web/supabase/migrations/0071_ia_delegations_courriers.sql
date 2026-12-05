-- 0071 — IA des délégations (lot 2) : courriers, relances et notifications depuis l'assistant, en langage naturel.
--
-- Nouveau point d'entrée api_institution_actions(clé, outil, arguments), appelé par la fonction mcp pour les outils du lot :
--   * la clé (ou le jeton OAuth) est contrôlée comme dans api_institution (membre et délégation actifs, 300 appels par heure) ;
--   * l'appel est fait AU NOM du membre : request.jwt.claim.sub reçoit son identifiant pour la durée de la transaction, puis
--     ce sont les fonctions de l'application (inst_courrier_envoyer, inst_relancer…) qui agissent. Mêmes règles qu'à l'écran :
--     circonscription, permissions des collaborateurs (« courriers », « examen »), numérotation, notifications, journal ;
--   * toute écriture exige un accès autorisé « actions » (case cochée lors de la connexion ou de la création de la clé) et se
--     fait en deux temps : aperçu (confirmer absent ou false, rien n'est enregistré), puis confirmer=true ;
--   * marquer un courrier ou une notification comme lu n'exige pas d'aperçu (aucun effet pour les destinataires) ;
--   * les courriers restent soumis à la catégorie « courriers » choisie par l'administrateur de NexIA School ;
--   * établissements, délégations et courriers sont désignés par leur nom ou leur référence, jamais par un identifiant interne.
-- Les pièces jointes ne sont pas transmises par l'assistant (dépôt de fichiers dans l'application).

/** Contrôle d'une clé ou d'un jeton « nxd_ » (mêmes règles que api_institution) ; renvoie l'accès. */
create or replace function public._inst_ia_acces(p_cle text) returns public.inst_acces_ia
language plpgsql volatile security definer set search_path = '' as $$
declare a public.inst_acces_ia; m public.inst_membres; dl public.inst_delegations;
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
  update public.inst_acces_ia set dernier_usage = now() where id = a.id;
  return a;
end $$;

/** Un candidat désigné par son nom (accents, casse et espaces ignorés) : égalité d'abord, sinon un seul nom qui le contient. */
create or replace function public._inst_ia_trouver(p_candidats jsonb, p_nom text, p_quoi text) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare q text := public._normaliser(p_nom); v jsonb; n integer;
begin
  if q = '' then raise exception '% : nom manquant.', p_quoi using errcode = 'P0001'; end if;
  select jsonb_agg(x), count(*) into v, n from jsonb_array_elements(p_candidats) x where public._normaliser(x ->> 'nom') = q;
  if n = 1 then return v -> 0; end if;
  if n = 0 then
    select jsonb_agg(x), count(*) into v, n from jsonb_array_elements(p_candidats) x where public._normaliser(x ->> 'nom') like '%' || q || '%';
    if n = 1 then return v -> 0; end if;
  end if;
  if n = 0 then raise exception '% « % » introuvable dans votre circonscription.', p_quoi, p_nom using errcode = 'P0001'; end if;
  raise exception '% « % » ambigu : %. Précisez.', p_quoi, p_nom,
    (select string_agg(x ->> 'nom', ' ; ' order by x ->> 'nom') from jsonb_array_elements(v) x) using errcode = 'P0001';
end $$;

/** Courrier désigné par sa référence (ex. DRES/2026/0003) ou une partie de son objet. */
create or replace function public._inst_ia_courrier(p_candidats jsonb, p_texte text) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare q text := public._normaliser(p_texte); v jsonb; n integer;
begin
  if q = '' then raise exception 'Précisez la référence ou l''objet du courrier.' using errcode = 'P0001'; end if;
  select jsonb_agg(x), count(*) into v, n from jsonb_array_elements(p_candidats) x where public._normaliser(x ->> 'reference') = q;
  if n = 1 then return v -> 0; end if;
  select jsonb_agg(x), count(*) into v, n from jsonb_array_elements(p_candidats) x where public._normaliser(x ->> 'objet') like '%' || q || '%';
  if n = 1 then return v -> 0; end if;
  if n = 0 then raise exception 'Courrier « % » introuvable.', p_texte using errcode = 'P0001'; end if;
  raise exception 'Plusieurs courriers correspondent à « % » : %. Précisez la référence.', p_texte,
    (select string_agg(coalesce(x ->> 'reference', 'brouillon') || ' (' || (x ->> 'objet') || ')', ' ; ') from jsonb_array_elements(v) x) using errcode = 'P0001';
end $$;

create or replace function public.api_institution_actions(p_cle text, p_outil text, p_args jsonb default '{}') returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare a public.inst_acces_ia; m public.inst_membres; dl public.inst_delegations; c public.inst_campagnes;
        v_args jsonb := coalesce(p_args, '{}'); v_conf boolean := coalesce((p_args ->> 'confirmer')::boolean, false);
        v_res jsonb; v_cand jsonb; v_x jsonb; v_ids uuid[] := '{}'; v_noms text[] := '{}'; v_type text; v_id uuid; v_tous boolean; v_n integer; v_lignes jsonb;
        v_ecriture boolean := p_outil in ('envoyer_courrier', 'repondre_courrier', 'archiver_courrier', 'relancer');
        v_courriers boolean := p_outil in ('courriers_recus', 'destinataires', 'envoyer_courrier', 'repondre_courrier', 'archiver_courrier', 'marquer_courrier_lu');
        v_apercu constant text := 'Rien n''a été fait. Montrez ce récapitulatif à l''utilisateur, puis rappelez l''outil avec confirmer=true s''il le confirme explicitement.';
begin
  a := public._inst_ia_acces(p_cle);
  select * into m from public.inst_membres where id = a.membre_id;
  select * into dl from public.inst_delegations where id = a.delegation_id;
  perform set_config('request.jwt.claim.sub', m.user_id::text, true);   -- les fonctions de l'application agissent au nom du membre

  if p_outil not in ('droits', 'notifications', 'marquer_notifications_lues', 'courriers_recus', 'destinataires', 'envoyer_courrier', 'repondre_courrier',
                     'archiver_courrier', 'marquer_courrier_lu', 'relancer') then
    raise exception 'Outil inconnu : %', p_outil using errcode = 'P0001';
  end if;
  if v_ecriture and not a.actions then
    raise exception 'Cet accès est en consultation seule. Pour agir depuis l''assistant, reconnectez-le en cochant « Autoriser aussi les actions » (ou créez une clé avec actions) dans IA & API.'
      using errcode = '42501';
  end if;
  if v_courriers and not ('courriers' = any (dl.ia_categories)) then
    raise exception 'Catégorie « courriers » non autorisée pour cette délégation.' using errcode = '42501';
  end if;

  if p_outil = 'droits' then
    v_res := jsonb_build_object('actions_autorisees', a.actions, 'role', m.role,
      'permissions', case when m.role = 'titulaire' then '["examen", "courriers", "synthese"]'::jsonb else to_jsonb(m.permissions) end);

  elsif p_outil = 'notifications' then
    v_x := public.inst_notifications_lire();
    v_res := jsonb_build_object('non_lues', (select count(*) from jsonb_array_elements(v_x) n where not (n ->> 'lu')::boolean),
      'notifications', (select coalesce(jsonb_agg(jsonb_build_object('id', n ->> 'id', 'type', n ->> 'type', 'titre', n ->> 'titre', 'texte', n ->> 'corps',
                          'lue', (n ->> 'lu')::boolean, 'le', n ->> 'cree_le')), '[]'::jsonb)
                          from (select n from jsonb_array_elements(v_x) n
                                 where not coalesce((v_args ->> 'non_lues_seulement')::boolean, false) or not (n ->> 'lu')::boolean limit 50) s));

  elsif p_outil = 'marquer_notifications_lues' then
    perform public.inst_notification_lue(nullif(v_args ->> 'id', '')::uuid);
    v_res := jsonb_build_object('fait', true, 'message', case when nullif(v_args ->> 'id', '') is null then 'Toutes les notifications sont marquées comme lues.' else 'Notification marquée comme lue.' end);

  elsif p_outil = 'courriers_recus' then
    v_res := (select coalesce(jsonb_agg(jsonb_build_object('reference', x ->> 'reference', 'objet', x ->> 'objet', 'type', x ->> 'type_libelle', 'texte', x ->> 'corps',
                'expediteur', x #>> '{expediteur,nom}', 'signataire', x ->> 'auteur', 'envoye_le', x ->> 'envoye_le',
                'date_limite', x ->> 'date_limite', 'statut', x ->> 'statut_reception', 'lu', (x ->> 'lu_le') is not null, 'reponses', x -> 'reponses')), '[]'::jsonb)
                from jsonb_array_elements(public.inst_courriers_recus()) x);

  elsif p_outil = 'destinataires' then
    v_res := jsonb_build_object(
      'destinataires', case when dl.niveau = 'departement'
        then (select coalesce(jsonb_agg(jsonb_build_object('nom', e.nom, 'ville', e.ville) order by e.nom), '[]'::jsonb) from public.etablissements e
               where e.departement_id = dl.departement_id and e.rattachement_statut = 'verifie')
        else (select coalesce(jsonb_agg(jsonb_build_object('nom', d.nom, 'departement', dp.nom) order by dp.nom), '[]'::jsonb) from public.inst_delegations d
               join public.inst_departements dp on dp.id = d.departement_id where d.niveau = 'departement' and d.actif and dp.region_id = dl.region_id) end,
      'types_de_courrier', (select coalesce(jsonb_agg(jsonb_build_object('code', code, 'libelle', libelle) order by ordre), '[]'::jsonb) from public.inst_courrier_types where actif));

  elsif p_outil = 'envoyer_courrier' then
    select code into v_type from public.inst_courrier_types where actif and (code = v_args ->> 'type' or public._normaliser(libelle) = public._normaliser(v_args ->> 'type'));
    v_type := coalesce(v_type, case when nullif(v_args ->> 'type', '') is null then 'libre' end);
    if v_type is null then
      raise exception 'Type de courrier inconnu. Types possibles : %.', (select string_agg(code || ' (' || libelle || ')', ', ' order by ordre) from public.inst_courrier_types where actif)
        using errcode = 'P0001';
    end if;
    if btrim(coalesce(v_args ->> 'objet', '')) = '' or btrim(coalesce(v_args ->> 'texte', '')) = '' then
      raise exception 'Objet et texte du courrier obligatoires.' using errcode = 'P0001';
    end if;
    v_tous := coalesce((v_args ->> 'tous')::boolean, false);
    v_cand := case when dl.niveau = 'departement'
      then (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'nom', e.nom)), '[]'::jsonb) from public.etablissements e
             where e.departement_id = dl.departement_id and e.rattachement_statut = 'verifie')
      else (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'nom', d.nom)), '[]'::jsonb) from public.inst_delegations d
             join public.inst_departements dp on dp.id = d.departement_id where d.niveau = 'departement' and d.actif and dp.region_id = dl.region_id) end;
    if v_tous then
      select array_agg((x ->> 'id')::uuid), array_agg(x ->> 'nom' order by x ->> 'nom') into v_ids, v_noms from jsonb_array_elements(v_cand) x;
    else
      if jsonb_typeof(v_args -> 'destinataires') is distinct from 'array' or jsonb_array_length(v_args -> 'destinataires') = 0 then
        raise exception 'Indiquez les destinataires (noms) ou tous=true.' using errcode = 'P0001';
      end if;
      for v_x in select x from jsonb_array_elements(v_args -> 'destinataires') x loop
        v_x := public._inst_ia_trouver(v_cand, v_x #>> '{}', case when dl.niveau = 'departement' then 'Établissement' else 'Délégation' end);
        if not ((v_x ->> 'id')::uuid = any (v_ids)) then v_ids := v_ids || (v_x ->> 'id')::uuid; v_noms := v_noms || (v_x ->> 'nom'); end if;
      end loop;
    end if;
    if coalesce(cardinality(v_ids), 0) = 0 then raise exception 'Aucun destinataire.' using errcode = 'P0001'; end if;
    v_res := jsonb_build_object('type', (select libelle from public.inst_courrier_types where code = v_type), 'objet', btrim(v_args ->> 'objet'),
      'texte', v_args ->> 'texte', 'date_limite', nullif(v_args ->> 'date_limite', ''), 'destinataires', to_jsonb(v_noms), 'nombre_destinataires', cardinality(v_ids));
    if not v_conf then
      v_res := v_res || jsonb_build_object('message', v_apercu);
    else
      v_id := public.inst_courrier_enregistrer(jsonb_build_object('type', v_type, 'objet', v_args ->> 'objet', 'corps', v_args ->> 'texte',
                                                                  'date_limite', nullif(v_args ->> 'date_limite', '')));
      v_res := v_res || jsonb_build_object('reference', public.inst_courrier_envoyer(v_id, v_ids, v_tous) ->> 'reference', 'message', 'Courrier envoyé.');
    end if;

  elsif p_outil in ('repondre_courrier', 'marquer_courrier_lu') then
    v_cand := (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'reference', c2.reference, 'objet', c2.objet, 'statut', d.statut)), '[]'::jsonb)
                 from public.inst_courrier_destinataires d join public.inst_courriers c2 on c2.id = d.courrier_id where d.delegation_id = dl.id);
    v_x := public._inst_ia_courrier(v_cand, v_args ->> 'courrier');
    if p_outil = 'marquer_courrier_lu' then
      perform public.inst_courrier_lu((v_x ->> 'id')::uuid);
      v_res := jsonb_build_object('reference', v_x ->> 'reference', 'objet', v_x ->> 'objet', 'message', 'Courrier marqué comme lu.');
    else
      if btrim(coalesce(v_args ->> 'message', '')) = '' then raise exception 'Le texte de la réponse est obligatoire.' using errcode = 'P0001'; end if;
      v_res := jsonb_build_object('reference', v_x ->> 'reference', 'objet', v_x ->> 'objet', 'reponse', v_args ->> 'message');
      if not v_conf then
        v_res := v_res || jsonb_build_object('message', v_apercu);
      else
        perform public.inst_courrier_repondre((v_x ->> 'id')::uuid, v_args ->> 'message', '{}');
        v_res := v_res || jsonb_build_object('message', 'Réponse envoyée.');
      end if;
    end if;

  elsif p_outil = 'archiver_courrier' then
    v_cand := (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
        select jsonb_build_object('id', c2.id, 'reference', c2.reference, 'objet', c2.objet, 'sens', 'envoyé') x
          from public.inst_courriers c2 where c2.delegation_id = dl.id and c2.statut = 'envoye'
        union all
        select jsonb_build_object('id', c2.id, 'reference', c2.reference, 'objet', c2.objet, 'sens', 'reçu')
          from public.inst_courrier_destinataires d join public.inst_courriers c2 on c2.id = d.courrier_id where d.delegation_id = dl.id and d.statut <> 'archive') s);
    v_x := public._inst_ia_courrier(v_cand, v_args ->> 'courrier');
    v_res := jsonb_build_object('reference', v_x ->> 'reference', 'objet', v_x ->> 'objet', 'courrier', v_x ->> 'sens');
    if not v_conf then
      v_res := v_res || jsonb_build_object('message', v_apercu);
    else
      perform public.inst_courrier_archiver((v_x ->> 'id')::uuid);
      v_res := v_res || jsonb_build_object('message', 'Courrier archivé.');
    end if;

  elsif p_outil = 'relancer' then
    if v_args ->> 'type' in ('regionale', 'regional') then
      raise exception 'Les évaluations régionales sont calculées automatiquement à partir des notes : il n''y a plus de fiche à relancer.' using errcode = 'P0001';
    end if;
    select x.* into c from public.inst_campagnes x
     where x.niveau = case when dl.niveau = 'departement' then 'etablissement' else 'departement' end and x.type = 'pedagogique'
       and public._inst_campagne_applicable(x, dl.departement_id, dl.region_id)
       and (nullif(v_args ->> 'periode', '') is null or x.periode = lower(v_args ->> 'periode'))
       and (nullif(v_args ->> 'annee_scolaire', '') is null or x.exercice_libelle = v_args ->> 'annee_scolaire')
       and x.ouverture <= public._aujourdhui()
     order by x.ouverture desc limit 1;
    if c.id is null then raise exception 'Aucune campagne correspondante.' using errcode = 'P0001'; end if;
    if dl.niveau = 'departement' then
      v_lignes := (select coalesce(jsonb_agg(jsonb_build_object('id', x ->> 'id', 'nom', x ->> 'nom', 'en_retard', x -> 'en_retard',
                    'attendue', x ->> 'statut' = 'non_publiee' and x ->> 'rattachement' = 'verifie')), '[]'::jsonb)
                     from jsonb_array_elements(public.inst_tableau_departement(c.id) -> 'etablissements') x);
    else
      v_lignes := (select coalesce(jsonb_agg(jsonb_build_object('id', x ->> 'delegation_id', 'nom', x ->> 'delegation', 'en_retard', x -> 'en_retard',
                    'attendue', x ->> 'statut' = 'non_publiee' and (x ->> 'active')::boolean)), '[]'::jsonb)
                     from jsonb_array_elements(public.inst_tableau_region(c.id) -> 'departements') x where x ->> 'delegation_id' is not null);
    end if;
    if jsonb_typeof(v_args -> 'cibles') = 'array' and jsonb_array_length(v_args -> 'cibles') > 0 then
      for v_x in select x from jsonb_array_elements(v_args -> 'cibles') x loop
        v_x := public._inst_ia_trouver(v_lignes, v_x #>> '{}', case when dl.niveau = 'departement' then 'Établissement' else 'Délégation' end);
        if not ((v_x ->> 'id')::uuid = any (v_ids)) then v_ids := v_ids || (v_x ->> 'id')::uuid; v_noms := v_noms || (v_x ->> 'nom'); end if;
      end loop;
    else       -- par défaut : toutes les fiches attendues et en retard
      select coalesce(array_agg((x ->> 'id')::uuid), '{}'), coalesce(array_agg(x ->> 'nom' order by x ->> 'nom'), '{}') into v_ids, v_noms
        from jsonb_array_elements(v_lignes) x where (x ->> 'attendue')::boolean and (x ->> 'en_retard')::boolean;
    end if;
    if cardinality(v_ids) = 0 then raise exception 'Personne à relancer : aucune fiche attendue en retard pour cette campagne.' using errcode = 'P0001'; end if;
    v_res := jsonb_build_object('campagne', upper(c.periode) || ' ' || c.exercice_libelle, 'echeance', public._inst_echeance(c),
      'destinataires', to_jsonb(v_noms), 'nombre', cardinality(v_ids), 'message_relance', nullif(btrim(coalesce(v_args ->> 'message', '')), ''));
    if not v_conf then
      v_res := v_res || jsonb_build_object('message', v_apercu);
    else
      v_n := public.inst_relancer(c.id, v_ids, coalesce(v_args ->> 'message', ''));
      v_res := v_res || jsonb_build_object('relances_envoyees', v_n, 'message', 'Relance envoyée (notification dans l''espace de chaque destinataire).');
    end if;
  end if;

  insert into public.inst_journal (auteur, action, objet, objet_id, details)
  values (m.user_id, 'appel MCP', 'mcp', dl.id, jsonb_build_object('outil', p_outil, 'confirme', v_ecriture and v_conf));
  return jsonb_build_object('perimetre', dl.nom, 'outil', p_outil, 'apercu', v_ecriture and not v_conf, 'donnees', v_res);
end $$;

revoke execute on function public._inst_ia_acces(text), public._inst_ia_trouver(jsonb, text, text), public._inst_ia_courrier(jsonb, text) from public, anon, authenticated;
revoke execute on function public.api_institution_actions(text, text, jsonb) from public, authenticated;
grant execute on function public.api_institution_actions(text, text, jsonb) to anon;
