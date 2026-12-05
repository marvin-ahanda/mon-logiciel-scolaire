// Bandeau du retrait de la saisie manuelle des évaluations régionales (migration 0069) : où trouver désormais les résultats.
import { Link } from "react-router-dom"
import { t } from "../i18n.jsx"

/** Bandeau du retrait de la saisie manuelle : où trouver désormais les résultats. */
export default function BandeauRetraitRegionales({ delegation = false }) {
  return (
    <div className="alert alert-info small bandeau-retrait-regionales" role="status">
      <strong>{t("La saisie manuelle des évaluations régionales est remplacée par le calcul automatique à partir des notes.")}</strong>{" "}
      {delegation ? t("Les résultats des établissements de votre périmètre sont dans « Résultats scolaires ». Les fiches déjà reçues restent consultables ci-dessous.")
        : t("Les fiches déjà établies sont conservées en lecture seule.")}{" "}
      <Link to={delegation ? "/institution/resultats" : "/statistiques/resultats"} className="alert-link">
        {delegation ? t("Ouvrir les résultats scolaires") : t("Voir les résultats automatiques")}</Link>
    </div>
  )
}
