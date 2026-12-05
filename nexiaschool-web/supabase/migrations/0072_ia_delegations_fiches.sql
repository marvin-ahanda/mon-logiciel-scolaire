-- 0072 — IA des délégations (lot 3) : examen des fiches, synthèse, campagnes et accès exceptionnels depuis l'assistant.
--
-- Même principe que 0071 (au nom du membre, fonctions de l'application, aperçu puis confirmer=true, accès « actions » exigé
-- pour écrire). api_institution_actions (0071) devient _api_institution_actions_courriers ; la nouvelle fonction traite les
-- outils de ce lot et transmet les autres telle quelle.
--   * fiches reçues (campagne pédagogique) : commenter, demander une correction, marquer examinée (permission « examen ») ;
--   * synthèse de la délégation : consulter, rédiger (responsable, observations, difficultés, recommandations), publier
--     (permission « synthese ») ; les indicateurs restent consolidés automatiquement à la publication ;
--   * campagnes du niveau géré (établissements pour une DDES, délégations départementales pour une DRES) : consulter, créer ou
--     modifier une campagne pédagogique (titulaire seulement, comme à l'écran) ;
--   * DRES : accès exceptionnels aux fiches d'un établissement ou d'un département (consulter, accorder, retirer ; titulaire).
-- Les évaluations régionales restent calculées automatiquement : aucune fiche régionale n'est examinée, rédigée ni publiée ici.

do $$
begin
  if to_regprocedure('public._api_institution_actions_courriers(text, text, jsonb)') is null then
    alter function public.api_institution_actions(text, text, jsonb) rename to _api_institution_actions_courriers;
  end if;
end $$;
revoke execute on function public._api_institution_actions_courriers(text, text, jsonb) from public, anon, authenticated;

/** Campagne pédagogique d'un niveau, applicable à la délégation : désignée par période et année, sinon la plus récente ouverte. */
create or replace function public._inst_ia_campagne(dl public.inst_delegations, p_niveau text, p_args jsonb) returns public.inst_campagnes
language plpgsql stable security definer set search_path = '' as $$
declare c public.inst_campagnes;
begin
  if p_args ->> 'type' in ('regionale', 'regional') then
    raise exception 'Les évaluations régionales sont calculées automatiquement à partir des notes : il n''y a plus de fiche régionale à traiter.' using errcode = 'P0001';
  end if;
  select x.* into c from public.inst_campagnes x
   where x.niveau = p_niveau and x.type = 'pedagogique' and public._inst_campagne_applicable(x, dl.departement_id, dl.region_id)
     and (nullif(p_args ->> 'periode', '') is null or x.periode = lower(p_args ->> 'periode'))
     and (nullif(p_args ->> 'annee_scolaire', '') is null or x.exercice_libelle = p_args ->> 'annee_scolaire')
     and x.ouverture <= public._aujourdhui()
   order by x.ouverture desc limit 1;
  if c.id is null then raise exception 'Aucune campagne correspondante (précisez la période et l''année scolaire).' using errcode = 'P0001'; end if;
  return c;
end $$;

create or replace function public.api_institution_actions(p_cle text, p_outil text, p_args jsonb default '{}') returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare a public.inst_acces_ia; m public.inst_membres; dl public.inst_delegations; c public.inst_campagnes; cb public.inst_campagnes; f public.inst_fiches;
        v_args jsonb := coalesce(p_args, '{}'); v_conf boolean := coalesce((p_args ->> 'confirmer')::boolean, false);
        v_res jsonb; v_cand jsonb; v_x jsonb; v_id uuid; v_txt text; v_compteurs jsonb; v_recus integer; v_attendus integer; v_brouillon jsonb;
        v_niv text; v_p jsonb;
        v_lot3 constant text[] := array['commenter_fiche', 'demander_correction', 'marquer_fiche_examinee', 'ma_synthese', 'rediger_synthese', 'publier_synthese',
                                        'campagnes', 'enregistrer_campagne', 'acces_exceptionnels', 'accorder_acces_exceptionnel', 'retirer_acces_exceptionnel'];
        v_ecriture boolean := p_outil in ('commenter_fiche', 'demander_correction', 'marquer_fiche_examinee', 'rediger_synthese', 'publier_synthese',
                                          'enregistrer_campagne', 'accorder_acces_exceptionnel', 'retirer_acces_exceptionnel');
        v_apercu constant text := 'Rien n''a été fait. Montrez ce récapitulatif à l''utilisateur, puis rappelez l''outil avec confirmer=true s''il le confirme explicitement.';
begin
  if not (p_outil = any (v_lot3)) then return public._api_institution_actions_courriers(p_cle, p_outil, p_args); end if;
  a := public._inst_ia_acces(p_cle);
  select * into m from public.inst_membres where id = a.membre_id;
  select * into dl from public.inst_delegations where id = a.delegation_id;
  perform set_config('request.jwt.claim.sub', m.user_id::text, true);   -- les fonctions de l'application agissent au nom du membre
  if v_ecriture and not a.actions then
    raise exception 'Cet accès est en consultation seule. Pour agir depuis l''assistant, reconnectez-le en cochant « Autoriser aussi les actions » (ou créez une clé avec actions) dans IA & API.'
      using errcode = '42501';
  end if;

  -- 1. Fiches reçues : examen ------------------------------------------------------------------------------------
  if p_outil in ('commenter_fiche', 'demander_correction', 'marquer_fiche_examinee') then
    perform public._inst_exiger('examen');
    c := public._inst_ia_campagne(dl, case when dl.niveau = 'departement' then 'etablissement' else 'departement' end, v_args);
    if dl.niveau = 'departement' then
      v_cand := (select coalesce(jsonb_agg(jsonb_build_object('id', x ->> 'fiche_id', 'nom', x ->> 'nom', 'statut', x ->> 'statut', 'version', x -> 'version')), '[]'::jsonb)
                   from jsonb_array_elements(public.inst_tableau_departement(c.id) -> 'etablissements') x where x ->> 'statut' <> 'non_publiee');
    else
      v_cand := (select coalesce(jsonb_agg(jsonb_build_object('id', x ->> 'fiche_id', 'nom', (x ->> 'delegation') || ' (' || (x ->> 'departement') || ')',
                    'statut', x ->> 'statut', 'version', x -> 'version')), '[]'::jsonb)
                   from jsonb_array_elements(public.inst_tableau_region(c.id) -> 'departements') x where x ->> 'statut' <> 'non_publiee');
    end if;
    v_x := public._inst_ia_trouver(v_cand, v_args ->> 'nom', 'Fiche reçue de');
    v_id := (v_x ->> 'id')::uuid;
    v_res := jsonb_build_object('fiche', v_x ->> 'nom', 'campagne', upper(c.periode) || ' ' || c.exercice_libelle, 'statut_actuel', v_x ->> 'statut', 'version', v_x -> 'version');
    if p_outil = 'commenter_fiche' then
      if char_length(btrim(coalesce(v_args ->> 'texte', ''))) = 0 then raise exception 'Le texte du commentaire est obligatoire.' using errcode = 'P0001'; end if;
      v_res := v_res || jsonb_build_object('commentaire', btrim(v_args ->> 'texte'));
      if v_conf then perform public.inst_fiche_commenter(v_id, v_args ->> 'texte'); v_res := v_res || jsonb_build_object('message', 'Commentaire envoyé (l''auteur de la fiche est notifié).'); end if;
    elsif p_outil = 'demander_correction' then
      if char_length(btrim(coalesce(v_args ->> 'texte', ''))) < 5 then raise exception 'Précisez la correction demandée.' using errcode = 'P0001'; end if;
      if v_x ->> 'statut' not in ('publiee', 'republiee', 'en_examen', 'examinee') then raise exception 'Une correction est déjà demandée pour cette fiche.' using errcode = 'P0001'; end if;
      v_res := v_res || jsonb_build_object('correction_demandee', btrim(v_args ->> 'texte'), 'elements', coalesce(v_args -> 'elements', '[]'::jsonb));
      if v_conf then
        perform public.inst_fiche_demander_correction(v_id, v_args ->> 'texte',
          coalesce((select array_agg(x) from jsonb_array_elements_text(case when jsonb_typeof(v_args -> 'elements') = 'array' then v_args -> 'elements' else '[]'::jsonb end) x), '{}'));
        v_res := v_res || jsonb_build_object('message', 'Correction demandée (la fiche redevient modifiable par son auteur, qui est notifié).');
      end if;
    else
      if v_x ->> 'statut' not in ('publiee', 'republiee', 'en_examen') then raise exception 'Cette fiche ne peut pas être marquée examinée dans son état actuel (%).', v_x ->> 'statut' using errcode = 'P0001'; end if;
      v_txt := null;
      if nullif(btrim(coalesce(v_args ->> 'appreciation', '')), '') is not null then
        select code into v_txt from public.inst_appreciations where actif and (code = v_args ->> 'appreciation' or public._normaliser(libelle) = public._normaliser(v_args ->> 'appreciation'));
        if v_txt is null then
          raise exception 'Appréciation inconnue. Possibles : %.', (select string_agg(libelle, ', ' order by ordre) from public.inst_appreciations where actif) using errcode = 'P0001';
        end if;
      end if;
      v_res := v_res || jsonb_build_object('appreciation', (select libelle from public.inst_appreciations where code = v_txt));
      if v_conf then perform public.inst_fiche_examinee(v_id, v_txt); v_res := v_res || jsonb_build_object('message', 'Fiche marquée examinée (l''auteur est notifié).'); end if;
    end if;

  -- 2. Synthèse de la délégation ----------------------------------------------------------------------------------
  elsif p_outil in ('ma_synthese', 'rediger_synthese', 'publier_synthese') then
    if p_outil <> 'ma_synthese' then perform public._inst_exiger('synthese'); end if;
    c := public._inst_ia_campagne(dl, dl.niveau, v_args);
    select * into f from public.inst_fiches where delegation_id = dl.id and campagne_id = c.id and niveau = dl.niveau;
    if dl.niveau = 'departement' then
      cb := public._inst_campagne_pour('etablissement', c.exercice_libelle, c.periode, dl.departement_id, dl.region_id, c.type);
      v_compteurs := public.inst_tableau_departement(cb.id) -> 'compteurs';
      v_recus := coalesce((v_compteurs ->> 'publiees')::int, 0); v_attendus := coalesce((v_compteurs ->> 'attendues')::int, 0);
    else
      cb := public._inst_campagne_pour('departement', c.exercice_libelle, c.periode, null, dl.region_id, c.type);
      v_compteurs := public.inst_tableau_region(cb.id) -> 'compteurs';
      v_recus := coalesce((v_compteurs ->> 'recues')::int, 0); v_attendus := coalesce((v_compteurs ->> 'departements')::int, 0);
    end if;
    v_brouillon := coalesce(f.brouillon, '{}'::jsonb);
    v_res := jsonb_build_object('campagne', upper(c.periode) || ' ' || c.exercice_libelle, 'echeance', public._inst_echeance(c), 'campagne_ouverte', c.ouvert,
      'statut', coalesce(f.statut, 'non_commencee'), 'version_publiee', coalesce(f.version_courante, 0),
      'documents_recus', v_recus, 'documents_attendus', v_attendus,
      'responsable', v_brouillon ->> 'responsable', 'observations', v_brouillon ->> 'observations', 'difficultes', v_brouillon ->> 'difficultes',
      'recommandations', v_brouillon ->> 'recommandations');
    if v_recus < v_attendus then
      v_res := v_res || jsonb_build_object('avertissement', (v_attendus - v_recus) || ' document(s) attendu(s) non reçu(s) : la consolidation sera partielle.');
    end if;
    if p_outil = 'rediger_synthese' then
      v_p := (select coalesce(jsonb_object_agg(k, btrim(v_args ->> k)), '{}'::jsonb) from unnest(array['responsable', 'observations', 'difficultes', 'recommandations']) k
               where v_args ? k and jsonb_typeof(v_args -> k) = 'string');
      if v_p = '{}'::jsonb then raise exception 'Indiquez au moins un champ : responsable, observations, difficultes ou recommandations.' using errcode = 'P0001'; end if;
      if f.id is not null and f.statut not in ('brouillon', 'prete', 'correction_demandee', 'corrigee') then
        raise exception 'La synthèse publiée n''est modifiable qu''après une demande de correction.' using errcode = 'P0001';
      end if;
      v_res := v_res || v_p || jsonb_build_object('modifications', v_p);
      if v_conf then
        v_id := public.inst_synthese_preparer(c.id);
        perform public.inst_fiche_enregistrer(v_id, (select brouillon from public.inst_fiches where id = v_id) || v_p, coalesce((v_args ->> 'prete')::boolean, false));
        v_res := v_res || jsonb_build_object('statut', (select statut from public.inst_fiches where id = v_id), 'message', 'Synthèse enregistrée (non publiée).');
      end if;
    elsif p_outil = 'publier_synthese' then
      if f.id is null then raise exception 'Aucune synthèse rédigée pour cette campagne : utilisez d''abord rediger_synthese.' using errcode = 'P0001'; end if;
      if f.statut not in ('brouillon', 'prete', 'correction_demandee', 'corrigee') then raise exception 'Cette version est déjà publiée.' using errcode = 'P0001'; end if;
      v_res := v_res || jsonb_build_object('destinataire', case when dl.niveau = 'departement' then 'Délégation régionale' else 'Archives de la délégation régionale' end);
      if v_conf then
        v_res := v_res || public.inst_fiche_publier(f.id, true) || jsonb_build_object('message', 'Synthèse publiée.');
      end if;
    end if;

  -- 3. Campagnes du niveau géré --------------------------------------------------------------------------------------
  elsif p_outil in ('campagnes', 'enregistrer_campagne') then
    v_niv := public._inst_niveau_gere(dl);
    if p_outil = 'campagnes' then
      v_res := jsonb_build_object('campagnes_de_mes_destinataires', (select coalesce(jsonb_agg(jsonb_build_object('annee_scolaire', x ->> 'exercice', 'periode', x ->> 'periode',
                   'type', x ->> 'type', 'ouverture', x ->> 'ouverture', 'echeance', x ->> 'echeance_effective', 'etat', x ->> 'etat', 'nationale', (x ->> 'nationale')::boolean)), '[]'::jsonb)
                   from jsonb_array_elements(public.inst_campagnes_lire(v_niv)) x),
        'campagnes_de_ma_synthese', (select coalesce(jsonb_agg(jsonb_build_object('annee_scolaire', x ->> 'exercice', 'periode', x ->> 'periode',
                   'type', x ->> 'type', 'ouverture', x ->> 'ouverture', 'echeance', x ->> 'echeance_effective', 'etat', x ->> 'etat')), '[]'::jsonb)
                   from jsonb_array_elements(public.inst_campagnes_lire(dl.niveau)) x),
        'peut_modifier', m.role = 'titulaire');
    else
      if m.role <> 'titulaire' then raise exception 'Seul le titulaire de la délégation fixe le calendrier des campagnes.' using errcode = '42501'; end if;
      if v_args ->> 'type' in ('regionale', 'regional') then
        raise exception 'Les évaluations régionales sont calculées automatiquement à partir des notes : plus de campagne de saisie.' using errcode = 'P0001';
      end if;
      select * into c from public.inst_campagnes where delegation_id = dl.id and niveau = v_niv and type = 'pedagogique'
         and exercice_libelle = btrim(coalesce(v_args ->> 'annee_scolaire', '')) and periode = lower(coalesce(v_args ->> 'periode', ''));
      v_p := jsonb_build_object('type', 'pedagogique', 'exercice', btrim(coalesce(v_args ->> 'annee_scolaire', '')), 'periode', lower(coalesce(v_args ->> 'periode', '')),
        'ouverture', coalesce(v_args ->> 'ouverture', c.ouverture::text), 'echeance', coalesce(v_args ->> 'echeance', c.echeance::text),
        'prolongation', case when v_args ? 'prolongation' then v_args ->> 'prolongation' else c.prolongation::text end,
        'ouvert', coalesce((v_args ->> 'ouvert')::boolean, c.ouvert, true),
        'alertes_jours', coalesce(case when jsonb_typeof(v_args -> 'alertes_jours') = 'array' then v_args -> 'alertes_jours' end, to_jsonb(c.alertes_jours), '[7, 3, 1, 0, -1]'::jsonb));
      perform public._inst_campagne_valider(v_p || jsonb_build_object('niveau', v_niv));   -- erreurs de saisie signalées dès l'aperçu
      v_res := jsonb_build_object('operation', case when c.id is null then 'création' else 'modification' end,
        'destinataires', case when v_niv = 'etablissement' then 'établissements du département' else 'délégations départementales de la région' end,
        'annee_scolaire', v_p ->> 'exercice', 'periode', v_p ->> 'periode', 'ouverture', v_p ->> 'ouverture', 'echeance', v_p ->> 'echeance',
        'prolongation', v_p ->> 'prolongation', 'ouverte', (v_p ->> 'ouvert')::boolean, 'alertes_jours', v_p -> 'alertes_jours');
      if v_conf then
        perform public.inst_campagne_enregistrer(v_p || case when c.id is not null then jsonb_build_object('id', c.id) else '{}'::jsonb end);
        v_res := v_res || jsonb_build_object('message', 'Campagne enregistrée ; les destinataires sont prévenus si les dates changent.');
      end if;
    end if;

  -- 4. Accès exceptionnels (DRES) ----------------------------------------------------------------------------------
  else
    v_x := public.inst_derogations();      -- réservé aux délégations régionales (refus sinon)
    if p_outil = 'acces_exceptionnels' then
      v_res := jsonb_build_object('peut_modifier', (v_x ->> 'peut_modifier')::boolean,
        'acces', (select coalesce(jsonb_agg(jsonb_build_object('etablissement', g ->> 'etablissement', 'departement', g ->> 'departement', 'motif', g ->> 'motif',
                    'debut', g ->> 'debut', 'fin', g ->> 'fin', 'actif', (g ->> 'active')::boolean, 'retire_le', g ->> 'revoquee_le')), '[]'::jsonb)
                  from jsonb_array_elements(v_x -> 'derogations') g));
    else
      if not (v_x ->> 'peut_modifier')::boolean then raise exception 'Seul le titulaire de la délégation accorde ou retire un accès exceptionnel.' using errcode = '42501'; end if;
      if p_outil = 'accorder_acces_exceptionnel' then
        if nullif(btrim(coalesce(v_args ->> 'etablissement', '')), '') is not null then
          v_cand := public._inst_ia_trouver(v_x -> 'etablissements', v_args ->> 'etablissement', 'Établissement');
          v_res := jsonb_build_object('perimetre', 'établissement', 'nom', v_cand ->> 'nom');
        else
          v_cand := public._inst_ia_trouver(v_x -> 'departements', v_args ->> 'departement', 'Département');
          v_res := jsonb_build_object('perimetre', 'tout le département', 'nom', v_cand ->> 'nom');
        end if;
        if coalesce((v_args ->> 'jours')::int, 0) not between 1 and 90 then raise exception 'Durée : 1 à 90 jours.' using errcode = 'P0001'; end if;
        if char_length(btrim(coalesce(v_args ->> 'motif', ''))) not between 5 and 500 then raise exception 'Indiquez le motif de l''accès (5 à 500 caractères).' using errcode = 'P0001'; end if;
        v_res := v_res || jsonb_build_object('jours', (v_args ->> 'jours')::int, 'motif', btrim(v_args ->> 'motif'),
          'information', 'La délégation départementale concernée sera prévenue.');
        if v_conf then
          perform public.inst_derogation_accorder(case when v_res ->> 'perimetre' = 'établissement' then null else (v_cand ->> 'id')::uuid end,
            case when v_res ->> 'perimetre' = 'établissement' then (v_cand ->> 'id')::uuid end, (v_args ->> 'jours')::int, v_args ->> 'motif');
          v_res := v_res || jsonb_build_object('message', 'Accès exceptionnel accordé.');
        end if;
      else
        v_cand := (select coalesce(jsonb_agg(jsonb_build_object('id', g ->> 'id', 'nom', coalesce(g ->> 'etablissement', 'Tout le département ' || (g ->> 'departement')),
                      'fin', g ->> 'fin', 'motif', g ->> 'motif')), '[]'::jsonb)
                     from jsonb_array_elements(v_x -> 'derogations') g where (g ->> 'active')::boolean);
        v_cand := public._inst_ia_trouver(v_cand, coalesce(nullif(v_args ->> 'etablissement', ''), v_args ->> 'departement'), 'Accès exceptionnel actif pour');
        v_res := jsonb_build_object('acces', v_cand ->> 'nom', 'fin_prevue', v_cand ->> 'fin', 'motif', v_cand ->> 'motif');
        if v_conf then perform public.inst_derogation_revoquer((v_cand ->> 'id')::uuid); v_res := v_res || jsonb_build_object('message', 'Accès exceptionnel retiré.'); end if;
      end if;
    end if;
  end if;

  if v_ecriture and not v_conf then v_res := v_res || jsonb_build_object('message', v_apercu); end if;
  insert into public.inst_journal (auteur, action, objet, objet_id, details)
  values (m.user_id, 'appel MCP', 'mcp', dl.id, jsonb_build_object('outil', p_outil, 'confirme', v_ecriture and v_conf));
  return jsonb_build_object('perimetre', dl.nom, 'outil', p_outil, 'apercu', v_ecriture and not v_conf, 'donnees', v_res);
end $$;

revoke execute on function public._inst_ia_campagne(public.inst_delegations, text, jsonb) from public, anon, authenticated;
revoke execute on function public.api_institution_actions(text, text, jsonb) from public, authenticated;
grant execute on function public.api_institution_actions(text, text, jsonb) to anon;
