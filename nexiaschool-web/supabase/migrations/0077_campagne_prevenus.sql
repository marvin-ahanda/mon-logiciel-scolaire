-- 0077 — Création ou modification d'une campagne par une délégation : renvoie aussi le nombre réel de destinataires prévenus,
-- pour que le message affiché après l'enregistrement dise la vérité (et non le nombre de destinataires possibles).
-- Les règles (titulaire seulement, niveaux gérés, annonce aux destinataires) restent celles de inst_campagne_enregistrer :
-- cette fonction l'appelle puis compte les notifications « campagne » créées dans la même transaction (même now()).
--
-- Retour arrière : drop function if exists public.inst_campagne_enregistrer_detail(jsonb);

create or replace function public.inst_campagne_enregistrer_detail(p jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_id uuid;
begin
  v_id := public.inst_campagne_enregistrer(p);
  return jsonb_build_object('id', v_id,
    'prevenus', (select count(*) from public.inst_notifications n where n.objet_id = v_id and n.type = 'campagne' and n.cree_le = now()));
end $$;

revoke execute on function public.inst_campagne_enregistrer_detail(jsonb) from public, anon;
grant execute on function public.inst_campagne_enregistrer_detail(jsonb) to authenticated;
