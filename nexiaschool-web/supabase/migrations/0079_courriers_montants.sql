-- 0079 — Courriers montants : une DDES écrit à sa DRES (courrier signé) ; un établissement écrit à sa DDES et/ou à sa DRES.
-- 1. inst_courriers : l'expéditeur est soit une délégation (delegation_id), soit un établissement (etablissement_id) ;
--    « montant » marque un courrier adressé à la hiérarchie ; « signature » garde le bloc signé (nom, qualité, image facultative).
--    Les courriers existants ne changent pas (délégation expéditrice, montant = false, signature nulle).
-- 2. Nouveaux types : demande, compte_rendu, transmission (courriers montants).
-- 3. DDES → DRES : inst_courrier_enregistrer accepte « montant » ; inst_courrier_envoyer refuse un brouillon montant ;
--    inst_courrier_envoyer_dres envoie à la DRES de la région, signature (nom et qualité) obligatoire.
-- 4. Établissement → DDES/DRES : etab_courrier_destinataires, etab_courrier_enregistrer, etab_courrier_envoyer, etab_courriers_envoyes ;
--    réservé à l'administration d'un établissement dont le rattachement est confirmé par la DDES.
-- 5. Réponses, archivage, pièces jointes et lecture adaptés à l'établissement expéditeur ; JSON du courrier : expéditeur établissement,
--    signature, montant.
-- Aucune donnée existante n'est modifiée ni supprimée ; les droits des délégations sur leurs courriers restent les mêmes.
--
-- Retour arrière (sans perte tant qu'aucun courrier montant n'existe) : rejouer les définitions de 0055 pour les fonctions redéfinies ici,
--   drop des fonctions inst_courrier_envoyer_dres, etab_courrier_*, etab_courriers_envoyes, _inst_signature,
--   update public.inst_courrier_types set actif = false where code in ('demande', 'compte_rendu', 'transmission').

-- 1. Schéma ------------------------------------------------------------------------------------------------
alter table public.inst_courriers alter column delegation_id drop not null;
alter table public.inst_courriers add column if not exists etablissement_id uuid references public.etablissements (id);
alter table public.inst_courriers add column if not exists montant boolean not null default false;
alter table public.inst_courriers add column if not exists signature jsonb;
alter table public.inst_courriers drop constraint if exists inst_courriers_expediteur;
alter table public.inst_courriers add constraint inst_courriers_expediteur check ((delegation_id is null) <> (etablissement_id is null));
alter table public.inst_courriers drop constraint if exists inst_courriers_etab_montant;
alter table public.inst_courriers add constraint inst_courriers_etab_montant check (etablissement_id is null or montant);
create unique index if not exists inst_courriers_reference_etab on public.inst_courriers (etablissement_id, reference) where etablissement_id is not null;
create index if not exists inst_courriers_etab on public.inst_courriers (etablissement_id) where etablissement_id is not null;

create or replace function public._inst_courrier_immuable() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    if old.statut <> 'brouillon' then raise exception 'Un courrier envoyé ne peut pas être supprimé.' using errcode = '42501'; end if;
    return old;
  end if;
  if old.statut <> 'brouillon' and (new.objet, new.corps, new.type, new.pieces, new.date_limite, new.reference, new.delegation_id, new.envoye_le,
                                    new.etablissement_id, new.montant, new.signature)
       is distinct from (old.objet, old.corps, old.type, old.pieces, old.date_limite, old.reference, old.delegation_id, old.envoye_le,
                         old.etablissement_id, old.montant, old.signature) then
    raise exception 'Un courrier envoyé ne peut plus être modifié.' using errcode = '42501';
  end if;
  return new;
end $$;

-- 2. Types montants ----------------------------------------------------------------------------------------
insert into public.inst_courrier_types (code, libelle, ordre) values
  ('demande', 'Demande', 9), ('compte_rendu', 'Compte rendu', 10), ('transmission', 'Transmission de documents', 11)
on conflict (code) do nothing;

-- Bloc signé : nom et qualité du signataire, signature et cachet (images PNG/JPEG facultatives), date de signature.
create or replace function public._inst_signature(p jsonb, p_obligatoire boolean) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  if jsonb_typeof(p) is distinct from 'object' then
    if p_obligatoire then raise exception 'Le courrier doit être signé : indiquez le nom et la qualité du signataire.' using errcode = 'P0001'; end if;
    return null;
  end if;
  v := jsonb_strip_nulls(jsonb_build_object(
    'nom', nullif(left(btrim(coalesce(p ->> 'nom', '')), 150), ''),
    'qualite', nullif(left(btrim(coalesce(p ->> 'qualite', '')), 100), ''),
    'signature', public._image_signature(p ->> 'signature'),
    'cachet', public._image_signature(p ->> 'cachet'),
    'le', now()));
  if not (v ? 'nom' and v ? 'qualite') then
    if p_obligatoire then raise exception 'Le courrier doit être signé : indiquez le nom et la qualité du signataire.' using errcode = 'P0001'; end if;
    return null;
  end if;
  return v;
end $$;
revoke execute on function public._inst_signature(jsonb, boolean) from public, anon, authenticated;

-- 3. DDES → DRES -------------------------------------------------------------------------------------------
create or replace function public.inst_courrier_enregistrer(p jsonb) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger('courriers'); v_id uuid := nullif(p ->> 'id', '')::uuid; v_pieces text[];
        v_montant boolean := coalesce((p ->> 'montant')::boolean, false);
begin
  if not exists (select 1 from public.inst_courrier_types where code = p ->> 'type' and actif) then raise exception 'Type de courrier inconnu.' using errcode = 'P0001'; end if;
  if v_montant and not exists (select 1 from public.inst_delegations where id = m.delegation_id and niveau = 'departement') then
    raise exception 'Seule une délégation départementale peut écrire à sa délégation régionale.' using errcode = '42501';
  end if;
  select coalesce(array_agg(x), '{}') into v_pieces from jsonb_array_elements_text(coalesce(p -> 'pieces', '[]')) x;
  v_pieces := public._inst_pieces_valides(v_pieces, 'courriers/' || m.delegation_id::text || '/');
  if v_id is null then
    insert into public.inst_courriers (delegation_id, type, objet, corps, date_limite, pieces, auteur, auteur_nom, fonction, montant)
    values (m.delegation_id, p ->> 'type', btrim(coalesce(p ->> 'objet', '')), coalesce(p ->> 'corps', ''), nullif(p ->> 'date_limite', '')::date, v_pieces,
            auth.uid(), coalesce(nullif(btrim(m.prenom || ' ' || m.nom), ''), m.email), m.fonction, v_montant)
    returning id into v_id;
  else
    update public.inst_courriers set type = p ->> 'type', objet = btrim(coalesce(p ->> 'objet', '')), corps = coalesce(p ->> 'corps', ''),
           date_limite = nullif(p ->> 'date_limite', '')::date, pieces = v_pieces, montant = v_montant, maj_le = now()
     where id = v_id and delegation_id = m.delegation_id and statut = 'brouillon';
    if not found then raise exception 'Brouillon introuvable.' using errcode = 'P0001'; end if;
  end if;
  return v_id;
end $$;

/** Envoi descendant (inchangé), sauf pour un brouillon destiné à la DRES. */
create or replace function public.inst_courrier_envoyer(p_courrier uuid, p_destinataires uuid[], p_tous boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger('courriers'); dl public.inst_delegations; c public.inst_courriers; v_cibles uuid[]; x uuid; v_ref text; v_n integer;
begin
  select * into dl from public.inst_delegations where id = m.delegation_id for update;
  select * into c from public.inst_courriers where id = p_courrier and delegation_id = dl.id for update;
  if c.id is null or c.statut <> 'brouillon' then raise exception 'Brouillon introuvable ou déjà envoyé.' using errcode = 'P0001'; end if;
  if c.montant then raise exception 'Ce courrier est adressé à votre délégation régionale : envoyez-le avec « Envoyer à la DRES ».' using errcode = 'P0001'; end if;
  if dl.niveau = 'departement' then
    select coalesce(array_agg(id), '{}') into v_cibles from public.etablissements
     where departement_id = dl.departement_id and rattachement_statut = 'verifie' and (p_tous or id = any (coalesce(p_destinataires, '{}')));
  else
    select coalesce(array_agg(d.id), '{}') into v_cibles from public.inst_delegations d join public.inst_departements dp on dp.id = d.departement_id
     where d.niveau = 'departement' and d.actif and dp.region_id = dl.region_id and (p_tous or d.id = any (coalesce(p_destinataires, '{}')));
  end if;
  if not p_tous and cardinality(v_cibles) <> cardinality(array(select distinct unnest(coalesce(p_destinataires, '{}')))) then
    raise exception 'Un destinataire ne relève pas de votre circonscription.' using errcode = '42501';
  end if;
  if cardinality(v_cibles) = 0 then raise exception 'Aucun destinataire.' using errcode = 'P0001'; end if;
  select count(*) + 1 into v_n from public.inst_courriers where delegation_id = dl.id and reference is not null and extract(year from envoye_le) = extract(year from now());
  v_ref := case when dl.niveau = 'departement' then 'DDES' else 'DRES' end || '/' || to_char(now(), 'YYYY') || '/' || lpad(v_n::text, 4, '0');
  update public.inst_courriers set statut = 'envoye', envoye_le = now(), reference = v_ref, maj_le = now() where id = c.id;
  foreach x in array v_cibles loop
    if dl.niveau = 'departement' then
      insert into public.inst_courrier_destinataires (courrier_id, etablissement_id) values (c.id, x);
      perform public._inst_notifier(x, null, 'courrier', 'Courrier reçu : ' || c.objet, dl.nom || ' — réf. ' || v_ref, '/courriers-institutionnels', c.id);
    else
      insert into public.inst_courrier_destinataires (courrier_id, delegation_id) values (c.id, x);
      perform public._inst_notifier(null, x, 'courrier', 'Courrier reçu : ' || c.objet, dl.nom || ' — réf. ' || v_ref, '/institution/courriers', c.id);
    end if;
  end loop;
  perform public._inst_journaliser('courrier envoyé', 'inst_courrier', c.id, jsonb_build_object('reference', v_ref, 'destinataires', cardinality(v_cibles)));
  return jsonb_build_object('reference', v_ref, 'destinataires', cardinality(v_cibles));
end $$;

/** DDES → DRES de sa région : courrier signé (nom et qualité du signataire obligatoires). */
create or replace function public.inst_courrier_envoyer_dres(p_courrier uuid, p_signature jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_exiger('courriers'); dl public.inst_delegations; c public.inst_courriers; v_dres public.inst_delegations;
        v_sig jsonb := public._inst_signature(p_signature, true); v_ref text; v_n integer;
begin
  select * into dl from public.inst_delegations where id = m.delegation_id for update;
  if dl.niveau <> 'departement' then raise exception 'Seule une délégation départementale peut écrire à sa délégation régionale.' using errcode = '42501'; end if;
  select * into c from public.inst_courriers where id = p_courrier and delegation_id = dl.id for update;
  if c.id is null or c.statut <> 'brouillon' then raise exception 'Brouillon introuvable ou déjà envoyé.' using errcode = 'P0001'; end if;
  if char_length(btrim(c.corps)) < 10 then raise exception 'Le corps du courrier est vide.' using errcode = 'P0001'; end if;
  select * into v_dres from public.inst_delegations where niveau = 'region' and actif and region_id = dl.region_id;
  if v_dres.id is null then raise exception 'Votre délégation régionale n''est pas encore inscrite : le courrier ne peut pas lui être remis.' using errcode = 'P0001'; end if;
  select count(*) + 1 into v_n from public.inst_courriers where delegation_id = dl.id and reference is not null and extract(year from envoye_le) = extract(year from now());
  v_ref := 'DDES/' || to_char(now(), 'YYYY') || '/' || lpad(v_n::text, 4, '0');
  update public.inst_courriers set statut = 'envoye', envoye_le = now(), reference = v_ref, montant = true, signature = v_sig, maj_le = now() where id = c.id;
  insert into public.inst_courrier_destinataires (courrier_id, delegation_id) values (c.id, v_dres.id);
  perform public._inst_notifier(null, v_dres.id, 'courrier', 'Courrier reçu : ' || c.objet, dl.nom || ' — réf. ' || v_ref, '/institution/courriers', c.id);
  perform public._inst_journaliser('courrier envoyé à la DRES', 'inst_courrier', c.id, jsonb_build_object('reference', v_ref, 'destinataire', v_dres.id));
  return jsonb_build_object('reference', v_ref, 'destinataires', 1, 'destinataire', v_dres.nom);
end $$;

-- 4. Établissement → DDES et/ou DRES -----------------------------------------------------------------------
/** Délégations auxquelles l'établissement peut écrire (DDES de son département, DRES de sa région). */
create or replace function public.etab_courrier_destinataires() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); e public.etablissements; v_region uuid;
begin
  select * into e from public.etablissements where id = v_etab;
  select region_id into v_region from public.inst_departements where id = e.departement_id;
  return jsonb_build_object('rattachement', e.rattachement_statut, 'departement_id', e.departement_id,
    'ddes', (select jsonb_build_object('id', d.id, 'nom', d.nom) from public.inst_delegations d where d.niveau = 'departement' and d.actif and d.departement_id = e.departement_id),
    'dres', (select jsonb_build_object('id', d.id, 'nom', d.nom) from public.inst_delegations d where d.niveau = 'region' and d.actif and d.region_id = v_region));
end $$;

create or replace function public.etab_courrier_enregistrer(p jsonb) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); v_id uuid := nullif(p ->> 'id', '')::uuid; v_pieces text[]; v_nom text;
begin
  if not exists (select 1 from public.inst_courrier_types where code = p ->> 'type' and actif) then raise exception 'Type de courrier inconnu.' using errcode = 'P0001'; end if;
  select coalesce(array_agg(x), '{}') into v_pieces from jsonb_array_elements_text(coalesce(p -> 'pieces', '[]')) x;
  v_pieces := public._inst_pieces_valides(v_pieces, 'courriers/' || v_etab::text || '/');
  v_nom := coalesce((select nullif(btrim(nom || ' ' || prenom), '') from public.personnels where id = auth.uid()), '');
  if v_id is null then
    insert into public.inst_courriers (etablissement_id, type, objet, corps, date_limite, pieces, auteur, auteur_nom, fonction, montant)
    values (v_etab, p ->> 'type', btrim(coalesce(p ->> 'objet', '')), coalesce(p ->> 'corps', ''), nullif(p ->> 'date_limite', '')::date, v_pieces,
            auth.uid(), v_nom, '', true)
    returning id into v_id;
  else
    update public.inst_courriers set type = p ->> 'type', objet = btrim(coalesce(p ->> 'objet', '')), corps = coalesce(p ->> 'corps', ''),
           date_limite = nullif(p ->> 'date_limite', '')::date, pieces = v_pieces, maj_le = now()
     where id = v_id and etablissement_id = v_etab and statut = 'brouillon';
    if not found then raise exception 'Brouillon introuvable.' using errcode = 'P0001'; end if;
  end if;
  return v_id;
end $$;

/** Envoi : p_cibles ⊂ {ddes, dres} ; rattachement confirmé par la DDES exigé ; signature facultative. */
create or replace function public.etab_courrier_envoyer(p_courrier uuid, p_cibles text[], p_signature jsonb default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin(); e public.etablissements; c public.inst_courriers; v_region uuid; v_ids uuid[] := '{}'; v_noms text[] := '{}';
        d public.inst_delegations; x text; v_ref text; v_n integer; v_cibles text[] := array(select distinct unnest(coalesce(p_cibles, '{}')));
begin
  select * into e from public.etablissements where id = v_etab for update;
  if e.rattachement_statut is distinct from 'verifie' then
    raise exception 'Votre rattachement à la délégation départementale n''est pas encore confirmé : vous pourrez écrire à vos délégations après sa confirmation.' using errcode = 'P0001';
  end if;
  select * into c from public.inst_courriers where id = p_courrier and etablissement_id = v_etab for update;
  if c.id is null or c.statut <> 'brouillon' then raise exception 'Brouillon introuvable ou déjà envoyé.' using errcode = 'P0001'; end if;
  if char_length(btrim(c.corps)) < 10 then raise exception 'Le corps du courrier est vide.' using errcode = 'P0001'; end if;
  if cardinality(v_cibles) = 0 or not (v_cibles <@ array['ddes', 'dres']) then raise exception 'Choisissez la DDES, la DRES, ou les deux.' using errcode = 'P0001'; end if;
  select region_id into v_region from public.inst_departements where id = e.departement_id;
  foreach x in array v_cibles loop
    select * into d from public.inst_delegations
     where actif and ((x = 'ddes' and niveau = 'departement' and departement_id = e.departement_id) or (x = 'dres' and niveau = 'region' and region_id = v_region));
    if d.id is null then
      raise exception '%', case when x = 'ddes' then 'Votre délégation départementale n''est pas encore inscrite : le courrier ne peut pas lui être remis.'
                                else 'Votre délégation régionale n''est pas encore inscrite : le courrier ne peut pas lui être remis.' end using errcode = 'P0001';
    end if;
    v_ids := v_ids || d.id; v_noms := v_noms || d.nom;
  end loop;
  select count(*) + 1 into v_n from public.inst_courriers where etablissement_id = v_etab and reference is not null and extract(year from envoye_le) = extract(year from now());
  v_ref := 'ETAB/' || to_char(now(), 'YYYY') || '/' || lpad(v_n::text, 4, '0');
  update public.inst_courriers set statut = 'envoye', envoye_le = now(), reference = v_ref, signature = public._inst_signature(p_signature, false), maj_le = now() where id = c.id;
  for i in 1 .. cardinality(v_ids) loop
    insert into public.inst_courrier_destinataires (courrier_id, delegation_id) values (c.id, v_ids[i]);
    perform public._inst_notifier(null, v_ids[i], 'courrier', 'Courrier reçu : ' || c.objet, e.nom || ' — réf. ' || v_ref, '/institution/courriers', c.id);
  end loop;
  perform public._inst_journaliser('courrier envoyé par un établissement', 'inst_courrier', c.id, jsonb_build_object('reference', v_ref, 'destinataires', cardinality(v_ids)));
  return jsonb_build_object('reference', v_ref, 'destinataires', cardinality(v_ids), 'noms', to_jsonb(v_noms));
end $$;

-- 5. Lecture, réponses, archivage, pièces ------------------------------------------------------------------
create or replace function public._inst_courrier_json(c public.inst_courriers) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'reference', c.reference, 'type', c.type, 'type_libelle', (select libelle from public.inst_courrier_types where code = c.type),
           'objet', c.objet, 'corps', c.corps, 'date_limite', c.date_limite, 'pieces', c.pieces, 'auteur', c.auteur_nom, 'fonction', c.fonction,
           'statut', c.statut, 'envoye_le', c.envoye_le, 'cree_le', c.cree_le, 'montant', c.montant, 'signature', c.signature,
           'expediteur', coalesce(
             (select jsonb_build_object('nom', d.nom, 'niveau', d.niveau, 'region', r.nom, 'departement', dp.nom)
                from public.inst_delegations d join public.inst_regions r on r.id = d.region_id left join public.inst_departements dp on dp.id = d.departement_id where d.id = c.delegation_id),
             (select jsonb_build_object('nom', e.nom, 'niveau', 'etablissement', 'ville', e.ville, 'departement', dp.nom, 'region', r.nom)
                from public.etablissements e left join public.inst_departements dp on dp.id = e.departement_id left join public.inst_regions r on r.id = dp.region_id
               where e.id = c.etablissement_id)))
$$;

/** Courriers envoyés par mon établissement, avec suivi des destinataires et réponses. */
create or replace function public.etab_courriers_envoyes() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_etab uuid := public._exiger_admin();
begin
  return (select coalesce(jsonb_agg(public._inst_courrier_json(c) || jsonb_build_object(
            'destinataires', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'nom', dd.nom, 'niveau', dd.niveau, 'statut', d.statut, 'lu_le', d.lu_le,
                                'reponses', (select coalesce(jsonb_agg(jsonb_build_object('auteur', r.auteur_nom, 'texte', r.texte, 'pieces', r.pieces, 'le', r.le) order by r.le), '[]'::jsonb)
                                               from public.inst_courrier_reponses r where r.destinataire_id = d.id)) order by dd.niveau), '[]'::jsonb)
                                from public.inst_courrier_destinataires d join public.inst_delegations dd on dd.id = d.delegation_id where d.courrier_id = c.id)) order by c.cree_le desc), '[]'::jsonb)
    from public.inst_courriers c where c.etablissement_id = v_etab);
end $$;

create or replace function public.inst_courrier_repondre(p_destinataire uuid, p_texte text, p_pieces text[] default '{}') returns void
language plpgsql volatile security definer set search_path = '' as $$
declare d public.inst_courrier_destinataires := public._inst_mon_destinataire(p_destinataire); m public.inst_membres := public._inst_moi(); c public.inst_courriers; v_nom text;
begin
  if m.id is not null and m.role <> 'titulaire' and not ('courriers' = any (m.permissions)) then raise exception 'Action non autorisée pour votre profil.' using errcode = '42501'; end if;
  perform public._inst_pieces_valides(p_pieces, 'reponses/' || coalesce(d.etablissement_id, d.delegation_id)::text || '/');
  select * into c from public.inst_courriers where id = d.courrier_id;
  v_nom := coalesce(public._inst_nom_membre(), (select btrim(nom || ' ' || prenom) from public.personnels where id = auth.uid()) || ' — ' || (select nom from public.etablissements where id = d.etablissement_id), '');
  insert into public.inst_courrier_reponses (destinataire_id, auteur, auteur_nom, texte, pieces) values (d.id, auth.uid(), v_nom, btrim(p_texte), coalesce(p_pieces, '{}'));
  update public.inst_courrier_destinataires set statut = 'repondu', lu_le = coalesce(lu_le, now()) where id = d.id;
  perform public._inst_notifier(c.etablissement_id, c.delegation_id, 'reponse', 'Réponse reçue : ' || c.objet, left(v_nom, 200) || ' — réf. ' || c.reference,
                                case when c.etablissement_id is not null then '/courriers-institutionnels' else '/institution/courriers' end, c.id);
  perform public._inst_journaliser('réponse à un courrier', 'inst_courrier', c.id, jsonb_build_object('destinataire', d.id));
end $$;

create or replace function public.inst_courrier_archiver(p_courrier uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare m public.inst_membres := public._inst_moi(); v_etab uuid;
begin
  if m.id is not null then
    if m.role <> 'titulaire' and not ('courriers' = any (m.permissions)) then raise exception 'Action non autorisée pour votre profil.' using errcode = '42501'; end if;
    update public.inst_courriers set statut = 'archive', maj_le = now() where id = p_courrier and delegation_id = m.delegation_id and statut = 'envoye';
    if found then return; end if;
    update public.inst_courrier_destinataires set statut = 'archive' where courrier_id = p_courrier and delegation_id = m.delegation_id;
  else
    v_etab := public._exiger_admin();
    update public.inst_courriers set statut = 'archive', maj_le = now() where id = p_courrier and etablissement_id = v_etab and statut = 'envoye';
    if found then return; end if;
    update public.inst_courrier_destinataires set statut = 'archive' where courrier_id = p_courrier and etablissement_id = v_etab;
  end if;
  if not found then raise exception 'Courrier introuvable.' using errcode = 'P0001'; end if;
end $$;

create or replace function public._inst_piece_deposable(p_nom text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare d text[] := string_to_array(p_nom, '/'); m public.inst_membres := public._inst_moi();
begin
  if cardinality(d) <> 3 or p_nom like '%..%' then return false; end if;
  if d[1] = 'demandes' then return d[2] = auth.uid()::text; end if;
  if d[1] = 'courriers' then
    return (m.id is not null and d[2] = m.delegation_id::text and (m.role = 'titulaire' or 'courriers' = any (m.permissions)))
        or (m.id is null and public.est_admin() and d[2] = public.etab_courant()::text);
  end if;
  if d[1] = 'reponses' then
    return (m.id is not null and d[2] = m.delegation_id::text) or (m.id is null and public.est_admin() and d[2] = public.etab_courant()::text);
  end if;
  return false;
end $$;

create or replace function public._inst_piece_lisible(p_nom text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare d text[] := string_to_array(p_nom, '/'); m public.inst_membres := public._inst_moi(); v_etab uuid := case when public.est_admin() then public.etab_courant() end;
begin
  if public._inst_piece_deposable(p_nom) then return true; end if;
  if d[1] = 'demandes' then return public.est_proprietaire(); end if;
  if d[1] = 'courriers' then
    return exists (select 1 from public.inst_courriers c join public.inst_courrier_destinataires x on x.courrier_id = c.id
                    where p_nom = any (c.pieces) and c.statut <> 'brouillon'
                      and ((m.id is not null and x.delegation_id = m.delegation_id) or (m.id is null and x.etablissement_id = v_etab)));
  end if;
  if d[1] = 'reponses' then
    return exists (select 1 from public.inst_courrier_reponses r join public.inst_courrier_destinataires x on x.id = r.destinataire_id
                    join public.inst_courriers c on c.id = x.courrier_id
                   where p_nom = any (r.pieces) and ((m.id is not null and c.delegation_id = m.delegation_id) or (m.id is null and v_etab is not null and c.etablissement_id = v_etab)));
  end if;
  return false;
end $$;

revoke execute on function public.inst_courrier_envoyer_dres(uuid, jsonb), public.etab_courrier_destinataires(), public.etab_courrier_enregistrer(jsonb),
  public.etab_courrier_envoyer(uuid, text[], jsonb), public.etab_courriers_envoyes() from public, anon;
grant execute on function public.inst_courrier_envoyer_dres(uuid, jsonb), public.etab_courrier_destinataires(), public.etab_courrier_enregistrer(jsonb),
  public.etab_courrier_envoyer(uuid, text[], jsonb), public.etab_courriers_envoyes() to authenticated;
