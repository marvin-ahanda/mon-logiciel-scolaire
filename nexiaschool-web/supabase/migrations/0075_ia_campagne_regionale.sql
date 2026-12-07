-- 0075 — Assistant IA des délégations : la DRES crée ou modifie aussi la campagne de sa propre synthèse régionale
-- (niveau « region », ouvert par 0074), avec enregistrer_campagne et pour = "ma_synthese". Sans ce paramètre, l'outil
-- garde son comportement (0072) : campagne des destinataires (établissements pour une DDES, synthèses départementales
-- pour une DRES). Mêmes garanties : au nom du membre, accès « actions » exigé, titulaire seulement, aperçu puis confirmer=true.

do $$
begin
  if to_regprocedure('public._api_institution_actions_lot3(text, text, jsonb)') is null then
    alter function public.api_institution_actions(text, text, jsonb) rename to _api_institution_actions_lot3;
  end if;
end $$;
revoke execute on function public._api_institution_actions_lot3(text, text, jsonb) from public, anon, authenticated;

create or replace function public._inst_ia_campagne_synthese(p_cle text, p_args jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare a public.inst_acces_ia; m public.inst_membres; dl public.inst_delegations; c public.inst_campagnes;
        v_args jsonb := coalesce(p_args, '{}'); v_conf boolean := coalesce((p_args ->> 'confirmer')::boolean, false); v_p jsonb; v_res jsonb;
begin
  a := public._inst_ia_acces(p_cle);
  select * into m from public.inst_membres where id = a.membre_id;
  select * into dl from public.inst_delegations where id = a.delegation_id;
  perform set_config('request.jwt.claim.sub', m.user_id::text, true);
  if not a.actions then
    raise exception 'Cet accès est en consultation seule. Pour agir depuis l''assistant, reconnectez-le en cochant « Autoriser aussi les actions » (ou créez une clé avec actions) dans IA & API.'
      using errcode = '42501';
  end if;
  if dl.niveau <> 'region' then
    raise exception 'Seule une délégation régionale fixe la campagne de sa propre synthèse (une DDES fixe celles de ses établissements : omettez « pour »).' using errcode = '42501';
  end if;
  if m.role <> 'titulaire' then raise exception 'Seul le titulaire de la délégation fixe le calendrier des campagnes.' using errcode = '42501'; end if;
  if v_args ->> 'type' in ('regionale', 'regional') then
    raise exception 'Les évaluations régionales sont calculées automatiquement à partir des notes : plus de campagne de saisie.' using errcode = 'P0001';
  end if;
  select * into c from public.inst_campagnes where delegation_id = dl.id and niveau = 'region' and region_id = dl.region_id and type = 'pedagogique'
     and exercice_libelle = btrim(coalesce(v_args ->> 'annee_scolaire', '')) and periode = lower(coalesce(v_args ->> 'periode', ''));
  v_p := jsonb_build_object('type', 'pedagogique', 'niveau', 'region', 'exercice', btrim(coalesce(v_args ->> 'annee_scolaire', '')), 'periode', lower(coalesce(v_args ->> 'periode', '')),
    'ouverture', coalesce(v_args ->> 'ouverture', c.ouverture::text), 'echeance', coalesce(v_args ->> 'echeance', c.echeance::text),
    'prolongation', case when v_args ? 'prolongation' then v_args ->> 'prolongation' else c.prolongation::text end,
    'ouvert', coalesce((v_args ->> 'ouvert')::boolean, c.ouvert, true),
    'alertes_jours', coalesce(case when jsonb_typeof(v_args -> 'alertes_jours') = 'array' then v_args -> 'alertes_jours' end, to_jsonb(c.alertes_jours), '[7, 3, 1, 0, -1]'::jsonb));
  perform public._inst_campagne_valider(v_p);   -- erreurs de saisie signalées dès l'aperçu
  v_res := jsonb_build_object('operation', case when c.id is null then 'création' else 'modification' end,
    'campagne_pour', 'synthèse régionale de la délégation (' || dl.nom || ')',
    'annee_scolaire', v_p ->> 'exercice', 'periode', v_p ->> 'periode', 'ouverture', v_p ->> 'ouverture', 'echeance', v_p ->> 'echeance',
    'prolongation', v_p ->> 'prolongation', 'ouverte', (v_p ->> 'ouvert')::boolean, 'alertes_jours', v_p -> 'alertes_jours');
  if v_conf then
    perform public.inst_campagne_enregistrer(v_p || case when c.id is not null then jsonb_build_object('id', c.id) else '{}'::jsonb end);
    v_res := v_res || jsonb_build_object('message', 'Campagne de la synthèse régionale enregistrée.');
  else
    v_res := v_res || jsonb_build_object('message', 'Rien n''a été fait. Montrez ce récapitulatif à l''utilisateur, puis rappelez l''outil avec confirmer=true s''il le confirme explicitement.');
  end if;
  insert into public.inst_journal (auteur, action, objet, objet_id, details)
  values (m.user_id, 'appel MCP', 'mcp', dl.id, jsonb_build_object('outil', 'enregistrer_campagne', 'pour', 'ma_synthese', 'confirme', v_conf));
  return jsonb_build_object('perimetre', dl.nom, 'outil', 'enregistrer_campagne', 'apercu', not v_conf, 'donnees', v_res);
end $$;

create or replace function public.api_institution_actions(p_cle text, p_outil text, p_args jsonb default '{}') returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if p_outil = 'enregistrer_campagne' and lower(coalesce(p_args ->> 'pour', '')) in ('ma_synthese', 'synthese_regionale', 'region') then
    return public._inst_ia_campagne_synthese(p_cle, p_args);
  end if;
  return public._api_institution_actions_lot3(p_cle, p_outil, p_args);
end $$;

revoke execute on function public._inst_ia_campagne_synthese(text, jsonb) from public, anon, authenticated;
revoke execute on function public.api_institution_actions(text, text, jsonb) from public, authenticated;
grant execute on function public.api_institution_actions(text, text, jsonb) to anon;
