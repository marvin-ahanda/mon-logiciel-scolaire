-- 0061 — SmartEval gratuit (Découverte) élargi : 3 évaluations publiées et 50 réponses par évaluation.
-- Les valeurs restent réglables par le propriétaire de la plateforme (Console → Offres et tarifs).
-- Les enseignants en Découverte en bénéficient aussitôt : l'offre est calculée à partir de la configuration.
-- La connexion « IA et API » (clés nxe_, OAuth, serveur MCP) est ouverte à tous les comptes SmartEval, Découverte comprise.
alter table public.config_commerciale alter column se_decouverte_evaluations set default 3;
alter table public.config_commerciale alter column se_decouverte_soumissions set default 50;
update public.config_commerciale
   set se_decouverte_evaluations = greatest(se_decouverte_evaluations, 3),
       se_decouverte_soumissions = greatest(se_decouverte_soumissions, 50);
