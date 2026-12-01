import { useCallback, useEffect, useState } from "react"
import { useLocation, useNavigate } from "react-router-dom"
import { rpc } from "../supabase.js"
import { t } from "../i18n.jsx"

/**
 * Bulle des fiches statistiques : campagne ouverte (« Fiches statistiques du trimestre 1 attendues jusqu'au 12/12/2026 »),
 * fiche renvoyée pour correction, fiches reçues (animateur pédagogique, administration). Lecture propre à chaque compte.
 */
export default function AlerteFiches() {
  const naviguer = useNavigate()
  const { pathname } = useLocation()
  const [a, setA] = useState(null)
  // fiches de couverture des programmes et fiches des évaluations régionales (bulle commune)
  const charger = useCallback(() => Promise.all([rpc("fs_alertes"), rpc("er_alertes").catch(() => ({ alertes: [], non_lues: 0 }))])
    .then(([x, y]) => setA({ alertes: [...y.alertes.map((a) => ({ ...a, regionale: true })), ...x.alertes], non_lues: x.non_lues + y.non_lues })).catch(() => {}), [])
  useEffect(() => {
    charger()
    const minuterie = setInterval(charger, 5 * 60 * 1000)
    window.addEventListener("fiches:maj", charger)
    return () => { clearInterval(minuterie); window.removeEventListener("fiches:maj", charger) }
  }, [charger])
  useEffect(() => { charger() }, [pathname, charger])
  if (!a || !a.non_lues || pathname === "/fiches" || pathname === "/fiches/regionales") return null
  const messages = a.alertes.filter((x) => !x.lue).map((x) => x.message)
  const cible = a.alertes.some((x) => !x.lue && x.regionale) && !a.alertes.some((x) => !x.lue && !x.regionale) ? "/fiches/regionales" : "/fiches"
  return (
    <button type="button" className="bulle-alerte bulle-fiches no-print" onClick={() => { setA({ ...a, non_lues: 0 }); naviguer(cible) }}
            title={messages.join("\n")} aria-label={t("{v0} notification(s) des fiches statistiques : {v1}", { v0: a.non_lues, v1: messages[0] || "" })}>
      <svg width="26" height="26" viewBox="0 0 24 24" aria-hidden="true" fill="currentColor">
        <path d="M5 3h10l4 4v14H5V3Zm2 2v14h10V8h-3V5H7Zm2 6h2v6H9v-6Zm4-2h2v8h-2V9Z" />
      </svg>
      <span className="bulle-alerte-compte">{a.non_lues > 99 ? "99+" : a.non_lues}</span>
    </button>
  )
}
