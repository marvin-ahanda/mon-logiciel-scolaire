-- 0064 — Courriers aux parents : signature et cachet du chef d'établissement apposés automatiquement.
-- L'administration choisit, à l'envoi, d'apposer la signature et le cachet en service (Paramètres → Signature et cachet).
-- Les images, lues par l'administration dans le compartiment privé, sont jointes à l'envoi : le parent les voit sur le courrier
-- sans jamais accéder au compartiment des signatures.
alter table public.courriers_envois add column if not exists signature jsonb;

do $$ begin
  if to_regprocedure('public._courrier_admin_envoyer_base(jsonb)') is null then
    alter function public.courrier_admin_envoyer(jsonb) rename to _courrier_admin_envoyer_base;
  end if;
end $$;
revoke execute on function public._courrier_admin_envoyer_base(jsonb) from public, anon, authenticated;

/** Image d'un cachet ou d'une signature : PNG ou JPEG en data URL, 700 Ko au plus. */
create or replace function public._image_signature(v text) returns text
language sql immutable set search_path = '' as $$
  select case when v ~ '^data:image/(png|jpeg);base64,[A-Za-z0-9+/=]+$' and char_length(v) <= 700000 then v end
$$;

create or replace function public.courrier_admin_envoyer(p jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb; v_sig jsonb;
begin
  r := public._courrier_admin_envoyer_base(p - 'signature');
  if jsonb_typeof(p -> 'signature') = 'object' then
    v_sig := jsonb_strip_nulls(jsonb_build_object(
      'signature', public._image_signature(p #>> '{signature,signature}'),
      'cachet', public._image_signature(p #>> '{signature,cachet}'),
      'nom', nullif(left(btrim(coalesce(p #>> '{signature,nom}', '')), 150), ''),
      'qualite', nullif(left(btrim(coalesce(p #>> '{signature,qualite}', '')), 100), '')));
    if v_sig ? 'signature' or v_sig ? 'cachet' then
      update public.courriers_envois set signature = v_sig where id = (r ->> 'envoi_id')::uuid and etablissement_id = public.etab_courant();
      r := r || jsonb_build_object('signe', true);
    end if;
  end if;
  return r;
end $$;
revoke execute on function public.courrier_admin_envoyer(jsonb) from public, anon;
grant execute on function public.courrier_admin_envoyer(jsonb) to authenticated;
revoke execute on function public._image_signature(text) from public, anon, authenticated;

create or replace function public.parent_courriers_ecole(p_session text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare s record;
begin
  select * into s from public._parent_session(p_session);
  perform public._courriers_admin_liberer(s.etab);
  return (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'reference', c.reference, 'categorie', c.categorie, 'sujet', ev.sujet,
      'objet', c.objet, 'corps', c.corps, 'envoye_le', c.envoye_le, 'lu_le', c.lu_le, 'accuse_le', c.accuse_le,
      'piece', (select pc.nom from public.courriers_pieces pc where pc.id = ev.piece_id),
      'signature', ev.signature,
      'confirmation', c.categorie <> 'administratif' or coalesce(ev.confirmation_lecture, false),
      'reponses', (select coalesce(jsonb_agg(jsonb_build_object('auteur', r.auteur, 'auteur_nom', case when r.auteur = 'ecole' then r.auteur_nom else '' end,
                     'message', r.message, 'envoye_le', r.envoye_le) order by r.envoye_le), '[]'::jsonb)
                     from public.courriers_ecole_reponses r where r.courrier_id = c.id)) order by c.envoye_le desc), '[]'::jsonb)
    from public.courriers_ecole c left join public.courriers_envois ev on ev.id = c.envoi_id
   where c.eleve_id = s.eleve and c.etablissement_id = s.etab and c.statut = 'envoye');
end $$;
