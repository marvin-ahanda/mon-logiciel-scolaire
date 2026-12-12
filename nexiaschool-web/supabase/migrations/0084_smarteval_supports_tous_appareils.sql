-- 0084 — SmartEval : les documents supports d'une évaluation ouverte se téléchargent depuis n'importe quel appareil.
--
-- Avant : la lecture « élèves » (évaluation ouverte) ne valait que pour un visiteur SANS session (rôle anon). Un appareil
-- portant une autre session NexIA School (espace parents, compte SmartEval enseignant, autre établissement, compte resté
-- connecté) passait en rôle authenticated : ni la règle des élèves ni celle du personnel ne s'appliquaient, et le document
-- était refusé. L'auteur, lui, y arrivait depuis son propre appareil grâce à sa session de l'établissement.
-- Après : la règle des élèves s'applique quel que soit le rôle. Rien ne s'ouvre davantage : un document n'est lisible que
-- s'il est joint à une évaluation publiée et ouverte (même contrôle qu'avant), et son chemin n'est connu que par le lien.
-- Le navigateur demande désormais le lien sans session (src/lib/supports.js) ; cette règle couvre aussi le cas contraire.

drop policy if exists "smarteval : lecture par les élèves (évaluation ouverte)" on storage.objects;
create policy "smarteval : lecture par les élèves (évaluation ouverte)" on storage.objects for select to anon, authenticated
  using (bucket_id = 'smarteval' and public._smarteval_support_ouvert(name));
