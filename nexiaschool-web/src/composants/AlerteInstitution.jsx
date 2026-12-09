import { useCallback, useEffect, useState } from "react"
import { useLocation, useNavigate } from "react-router-dom"
import { rpc } from "../supabase.js"
import { t } from "../i18n.jsx"
import { notificationsAOuvrir } from "../lib/notificationsInstitution.js"

/**
 * Bulle « délégation » (administrateurs de l'établissement) : notifications non lues de la délégation départementale
 * (nouvelle campagne de fiches statistiques, calendrier modifié, relances, corrections demandées, courriers…). Un clic ouvre la liste ;
 * seule l'ouverture d'une notification la marque lue : 4 notifications, une ouverte, la bulle affiche 3 ; elle disparaît quand
 * toutes ont été ouvertes. Le compte suit la liste (les doublons regroupés comptent une fois).
 */
export default function AlerteInstitution() {
  const naviguer = useNavigate()
  const { pathname } = useLocation()
  const [n, setN] = useState(0)
  const charger = useCallback(() => rpc("inst_notifications_lire").then((liste) => setN(notificationsAOuvrir(liste || []))).catch(() => {}), [])
  useEffect(() => {
    charger()
    const minuterie = setInterval(charger, 5 * 60 * 1000)
    window.addEventListener("institution:maj", charger)
    return () => { clearInterval(minuterie); window.removeEventListener("institution:maj", charger) }
  }, [charger])
  useEffect(() => { charger() }, [pathname, charger])
  if (!n || pathname === "/fiches-statistiques/notifications") return null
  return (
    <button type="button" className="bulle-alerte bulle-institution no-print" onClick={() => naviguer("/fiches-statistiques/notifications")}
            title={t("Délégation : {v0} notification(s) à ouvrir", { v0: n })}
            aria-label={t("Délégation : {v0} notification(s) à ouvrir, voir la liste", { v0: n })}>
      <svg width="26" height="26" viewBox="0 0 24 24" aria-hidden="true" fill="currentColor"><path d="M12 2 2 7v2h20V7L12 2Zm-7 9v7h2v-7H5Zm4 0v7h2v-7H9Zm4 0v7h2v-7h-2Zm4 0v7h2v-7h-2ZM3 20v2h18v-2H3Z" /></svg>
      <span className="bulle-alerte-compte">{n > 99 ? "99+" : n}</span>
    </button>
  )
}
