-- 0058 — Création des comptes sans confirmation par e-mail (enseignants SmartEval, établissements, délégations DDES / DRES).
-- Le compte est créé dès que l'utilisateur renseigne son adresse e-mail et son mot de passe (ou se connecte avec Google) :
-- plus aucune fonction n'exige une adresse « confirmée ». Côté Supabase, l'option « Confirm email » du fournisseur
-- e-mail doit être désactivée (Authentication → Sign In / Providers → Email) pour que l'inscription ouvre la session aussitôt.
-- Les fonctions ci-dessous sont reprises à l'identique, sans le contrôle de confirmation.

-- Compte enseignant SmartEval : créé dès l'inscription (adresse e-mail ou Google), sans lien de confirmation.
create or replace function public.enseignant_inscription(p_nom text, p_prenom text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare u record; v_gratuit boolean; cfg public.config_commerciale := public._config();
begin
  select id, email, email_confirmed_at into u from auth.users where id = auth.uid();
  if u.id is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  if coalesce(u.email, '') = '' or u.email like '%.invalid' then raise exception 'Une adresse e-mail réelle est nécessaire.' using errcode = 'P0001'; end if;
  if exists (select 1 from public.personnels where id = u.id) then
    raise exception 'Ce compte est celui d''un établissement : créez votre espace SmartEval avec une autre adresse e-mail.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.comptes_enseignants where id = u.id) then return public.enseignant_contexte(); end if;
  -- une adresse e-mail ne sert qu'à un seul compte SmartEval (majuscules ignorées), même si un autre accès porte la même adresse
  if exists (select 1 from public.comptes_enseignants where type = 'email' and lower(email) = lower(u.email)) then
    raise exception 'Cette adresse e-mail a déjà servi à créer un compte SmartEval : la création d''un nouveau compte est impossible. Connectez-vous avec cette adresse, ou utilisez une autre adresse e-mail.' using errcode = 'P0001';
  end if;
  if char_length(btrim(coalesce(p_nom, ''))) < 1 then raise exception 'Indiquez votre nom.' using errcode = 'P0001'; end if;
  v_gratuit := public._essai_gratuit(u.email, 'smarteval', cfg.se_decouverte_duree_jours);
  insert into public.comptes_enseignants (id, type, nom, prenom, email, decouverte_fin)
  values (u.id, 'email', upper(left(btrim(p_nom), 100)), left(btrim(coalesce(p_prenom, '')), 100), lower(u.email),
          case when v_gratuit then now() + make_interval(days => cfg.se_decouverte_duree_jours) end);
  return public.enseignant_contexte() || jsonb_build_object('offre_gratuite_refusee', not v_gratuit);
end $$;

-- Délégations : la demande de compte se soumet sans confirmation de l'adresse e-mail (la désignation reste vérifiée par l'administrateur).
create or replace function public.inst_demande_soumettre() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare u record; d public.inst_demandes;
begin
  select id, email_confirmed_at into u from auth.users where id = auth.uid();
  if u.id is null then raise exception 'Connexion requise.' using errcode = '42501'; end if;
  select * into d from public.inst_demandes where user_id = u.id and statut = 'brouillon' for update;
  if d.id is null then raise exception 'Aucune demande en brouillon.' using errcode = 'P0001'; end if;
  if char_length(d.nom) < 2 or char_length(d.telephone) < 6 or (d.niveau = 'departement' and char_length(d.fonction) < 3) then
    raise exception 'Complétez votre nom, votre téléphone professionnel et votre fonction.' using errcode = 'P0001';
  end if;
  if d.justificatif is null then raise exception 'Joignez un justificatif de désignation (acte, note de service ou document équivalent).' using errcode = 'P0001'; end if;
  if public._inst_circonscription_prise(d.niveau, d.region_id, d.departement_id) then
    raise exception 'Une délégation est déjà enregistrée pour cette circonscription administrative. Si vous êtes le nouveau responsable de cette délégation, veuillez contacter l''administrateur de NexIA School pour procéder à la mise à jour de la désignation.'
      using errcode = 'P0001';
  end if;
  update public.inst_demandes set statut = 'soumise', soumise_le = now() where id = d.id;
  perform public._inst_journaliser('demande soumise', 'inst_demande', d.id, jsonb_build_object('niveau', d.niveau));
  return public.inst_ma_demande();
end $$;

-- Console : une demande de délégation s'approuve sans exiger d'adresse e-mail confirmée.
create or replace function public.console_inst_decider(p_demande uuid, p_decision text, p_motif text default '') returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare d public.inst_demandes; v_del uuid; u record;
begin
  perform public._exiger_proprietaire();
  select * into d from public.inst_demandes where id = p_demande for update;
  if d.id is null or (d.statut = 'brouillon' and p_decision <> 'rejetee') then raise exception 'Demande introuvable ou non soumise.' using errcode = 'P0001'; end if;
  if p_decision not in ('en_verification', 'approuvee', 'rejetee', 'suspendue') then raise exception 'Décision inconnue.' using errcode = 'P0001'; end if;
  if d.statut = 'approuvee' and p_decision <> 'suspendue' then
    raise exception 'Une demande approuvée ne peut qu''être suspendue (ce qui retire l''accès).' using errcode = 'P0001';
  end if;
  if d.statut in ('rejetee', 'suspendue') then raise exception 'Cette demande est déjà close.' using errcode = 'P0001'; end if;
  if p_decision in ('rejetee', 'suspendue') and char_length(btrim(coalesce(p_motif, ''))) < 3 then raise exception 'Le motif est obligatoire.' using errcode = 'P0001'; end if;
  if p_decision = 'approuvee' then
    if d.statut not in ('soumise', 'en_verification') then raise exception 'Seule une demande soumise ou en vérification peut être approuvée.' using errcode = 'P0001'; end if;
    if public._inst_circonscription_prise(d.niveau, d.region_id, d.departement_id) then
      raise exception 'Cette circonscription a déjà un titulaire actif : utilisez le changement de titulaire.' using errcode = 'P0001';
    end if;
    v_del := public._inst_delegation_de(d.niveau, d.region_id, d.departement_id);
    insert into public.inst_membres (delegation_id, user_id, role, nom, prenom, fonction, email, demande_id)
    values (v_del, d.user_id, 'titulaire', d.nom, d.prenom, d.fonction, d.email, d.id);
  elsif p_decision = 'suspendue' then
    update public.inst_membres set actif = false, revoque_le = now(), motif_revocation = left(btrim(p_motif), 300) where demande_id = d.id and actif;
  end if;
  update public.inst_demandes set statut = p_decision, motif_decision = left(btrim(coalesce(p_motif, '')), 500), decide_par = auth.uid(), decide_le = now() where id = d.id;
  perform public._inst_journaliser('décision sur demande', 'inst_demande', d.id, jsonb_build_object('decision', p_decision, 'motif', nullif(btrim(coalesce(p_motif, '')), ''), 'delegation', v_del));
  perform public._journal_plateforme('délégation : ' || p_decision, d.email, jsonb_build_object('demande', d.id));
  return jsonb_build_object('statut', p_decision, 'delegation_id', v_del);
end $$;

-- Console : changement de titulaire sans exiger d'adresse e-mail confirmée.
create or replace function public.console_inst_changer_titulaire(p_delegation uuid, p_demande uuid, p_motif text) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare dl public.inst_delegations; d public.inst_demandes; anc public.inst_membres;
begin
  perform public._exiger_proprietaire();
  if char_length(btrim(coalesce(p_motif, ''))) < 3 then raise exception 'Le motif du changement est obligatoire.' using errcode = 'P0001'; end if;
  select * into dl from public.inst_delegations where id = p_delegation for update;
  select * into d from public.inst_demandes where id = p_demande for update;
  if dl.id is null or d.id is null then raise exception 'Délégation ou demande introuvable.' using errcode = 'P0001'; end if;
  if d.statut not in ('brouillon', 'soumise', 'en_verification') or d.justificatif is null then
    raise exception 'La demande du nouveau titulaire doit être complète (justificatif joint) et non traitée.' using errcode = 'P0001';
  end if;
  if d.niveau <> dl.niveau or (dl.niveau = 'region' and d.region_id <> dl.region_id) or (dl.niveau = 'departement' and d.departement_id <> dl.departement_id) then
    raise exception 'La demande ne concerne pas cette circonscription.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from auth.users where id = d.user_id) then raise exception 'Compte du nouveau titulaire introuvable.' using errcode = 'P0001'; end if;
  select * into anc from public.inst_membres where delegation_id = dl.id and role = 'titulaire' and actif for update;
  update public.inst_membres set actif = false, revoque_le = now(), motif_revocation = left(btrim(p_motif), 300) where id = anc.id;
  update public.inst_acces_ia set revoque_le = now() where membre_id = anc.id and revoque_le is null;
  insert into public.inst_membres (delegation_id, user_id, role, nom, prenom, fonction, email, demande_id)
  values (dl.id, d.user_id, 'titulaire', d.nom, d.prenom, d.fonction, d.email, d.id);
  update public.inst_demandes set statut = 'approuvee', motif_decision = 'Changement de titulaire : ' || left(btrim(p_motif), 450), decide_par = auth.uid(), decide_le = now() where id = d.id;
  perform public._inst_journaliser('changement de titulaire', 'inst_delegation', dl.id, jsonb_build_object('ancien', anc.user_id, 'nouveau', d.user_id, 'motif', left(btrim(p_motif), 300)));
end $$;

-- Délégations : un collaborateur s'ajoute dès que son compte existe.
create or replace function public.inst_collaborateur_ajouter(p_email text, p_permissions text[]) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger(); dl public.inst_delegations; u record;
begin
  if m.role <> 'titulaire' then raise exception 'Seul le titulaire gère les collaborateurs.' using errcode = '42501'; end if;
  select * into dl from public.inst_delegations where id = m.delegation_id;
  if not dl.collaborateurs_autorises then raise exception 'Les collaborateurs ne sont pas activés pour cette délégation (administrateur de NexIA School).' using errcode = 'P0001'; end if;
  if not (coalesce(p_permissions, '{}') <@ array['examen', 'courriers', 'synthese']::text[]) then raise exception 'Permission inconnue.' using errcode = 'P0001'; end if;
  select id, email, email_confirmed_at into u from auth.users where lower(email) = lower(btrim(coalesce(p_email, '')));
  if u.id is null then raise exception 'Aucun compte avec cette adresse : la personne doit d''abord créer son compte.' using errcode = 'P0001'; end if;
  if exists (select 1 from public.personnels where id = u.id) or exists (select 1 from public.comptes_enseignants where id = u.id)
     or exists (select 1 from public.inst_membres where user_id = u.id and actif) then
    raise exception 'Ce compte est déjà utilisé ailleurs.' using errcode = 'P0001';
  end if;
  insert into public.inst_membres (delegation_id, user_id, role, permissions, email) values (dl.id, u.id, 'collaborateur', coalesce(p_permissions, '{}'), lower(u.email));
  perform public._inst_journaliser('ajout de collaborateur', 'inst_delegation', dl.id, jsonb_build_object('email', lower(u.email), 'permissions', p_permissions));
end $$;

-- Création de l'espace d'un établissement : avec Google OU avec une adresse e-mail et un mot de passe (le nom de la fonction est conservé pour compatibilité ; compte_google = « se connecte avec son propre compte », sans code).
create or replace function public.creer_etablissement_google(p_nom text, p_ville text, p_adresse text, p_telephone text,
                                                             p_devise text, p_nom_chef text, p_admin_nom text, p_admin_prenom text,
                                                             p_site_web text default '')
returns json language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid; code_etab text := public._generer_code(8); v_site text := public._normaliser_site(p_site_web);
begin
  if auth.uid() is null then raise exception 'Connectez-vous d''abord (Google, ou adresse e-mail et mot de passe).' using errcode = '42501'; end if;
  if coalesce((select email from auth.users where id = auth.uid()), '') in ('') or (select email from auth.users where id = auth.uid()) like '%.invalid' then
    raise exception 'Une adresse e-mail réelle est nécessaire pour créer l''espace d''un établissement.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.personnels where id = auth.uid()) then
    raise exception 'Ce compte gère déjà un établissement.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.comptes_enseignants where id = auth.uid()) then
    raise exception 'Ce compte est celui d''un espace SmartEval : créez l''espace de l''établissement avec une autre adresse e-mail.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.inst_membres where user_id = auth.uid() and actif) or exists (select 1 from public.inst_demandes where user_id = auth.uid() and statut not in ('rejetee')) then
    raise exception 'Ce compte est celui d''une délégation : créez l''espace de l''établissement avec une autre adresse e-mail.' using errcode = 'P0001';
  end if;
  if (select count(*) from public.etablissements where cree_le > now() - interval '1 day') >= 100 then
    raise exception 'Limite quotidienne de créations atteinte. Réessayez demain.' using errcode = 'P0001';
  end if;
  if char_length(btrim(coalesce(p_nom, ''))) < 3 or char_length(btrim(coalesce(p_admin_nom, ''))) < 1 then
    raise exception 'Indiquez le nom complet de l''établissement et votre nom.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.etablissements where nom_normalise = public._normaliser(p_nom)) then
    raise exception 'Un établissement porte déjà ce nom (accents et majuscules ignorés).' using errcode = 'P0001';
  end if;
  insert into public.etablissements (nom, nom_normalise, ville, adresse, telephone, devise, nom_chef, site_web, code_hash)
  values (btrim(p_nom), public._normaliser(p_nom), left(btrim(coalesce(p_ville, '')), 100), left(btrim(coalesce(p_adresse, '')), 200),
          left(btrim(coalesce(p_telephone, '')), 50), left(btrim(coalesce(p_devise, '')), 200), left(btrim(coalesce(p_nom_chef, '')), 150),
          v_site, public._hacher(code_etab))
  returning id into v_etab;
  insert into public.personnels (id, etablissement_id, nom, prenom, role, compte_google, code_hash)
  values (auth.uid(), v_etab, upper(left(btrim(p_admin_nom), 150)), left(btrim(coalesce(p_admin_prenom, '')), 150), 'admin', true,
          public._hacher(encode(extensions.gen_random_bytes(16), 'hex')));
  return json_build_object('id', v_etab, 'etablissement', btrim(p_nom), 'code_etablissement', code_etab);
end $$;

-- Unicité des adresses e-mail des comptes SmartEval (majuscules ignorées). Si d'anciens doublons existaient, l'index n'est
-- pas créé (la fonction d'inscription ci-dessus bloque de toute façon tout nouveau doublon) et un avertissement est affiché.
do $$ begin
  if exists (select 1 from public.comptes_enseignants where type = 'email' and coalesce(email, '') <> '' group by lower(email) having count(*) > 1) then
    raise warning 'comptes_enseignants : doublons d''adresses e-mail existants, index d''unicité non créé';
  else
    create unique index if not exists comptes_enseignants_email_unique on public.comptes_enseignants (lower(email)) where type = 'email' and coalesce(email, '') <> '';
  end if;
end $$;
