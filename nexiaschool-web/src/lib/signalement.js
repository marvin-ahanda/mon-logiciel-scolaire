// Signalement automatique des erreurs rencontrées par les utilisateurs (console → Surveillance).
// Aucune donnée saisie n'est envoyée : seulement le message technique, la pile, la page (sans paramètres) et le navigateur.
import { supabase } from "../supabase.js"

const MAX_PAR_SESSION = 10
const BRUIT = /ResizeObserver loop|Script error\.?$|Non-Error promise rejection|AbortError|The user aborted|Load failed|NetworkError|Failed to fetch|dynamically imported module|Importing a module script failed|error loading dynamically|chrome-extension:|moz-extension:|safari-extension:/i
const deja = new Set()
let envoyes = 0

export const VERSION = typeof __NEXIA_VERSION__ !== "undefined" ? __NEXIA_VERSION__ : "dev"

/** Prépare le signalement ; renvoie null s'il faut l'ignorer (bruit, doublon, quota atteint, hors ligne). */
export function preparerSignalement(erreur, contexte = {}) {
  const message = String(erreur?.message ?? erreur ?? "").trim().slice(0, 500)
  const pile = String(erreur?.stack ?? "").slice(0, 2000)
  if (!message || BRUIT.test(message) || BRUIT.test(pile.split("\n")[1] || "")) return null
  if (typeof navigator !== "undefined" && navigator.onLine === false) return null
  const cle = message + "|" + (contexte.page ?? "")
  if (deja.has(cle) || envoyes >= MAX_PAR_SESSION) return null
  deja.add(cle); envoyes++
  return {
    message, pile: (contexte.composant ? `${pile}\n--- composant ---${String(contexte.composant).slice(0, 600)}` : pile).slice(0, 2000),
    page: contexte.page ?? (typeof location !== "undefined" ? location.pathname : ""),
    version: VERSION,
    navigateur: typeof navigator !== "undefined" ? navigator.userAgent.slice(0, 200) : "",
  }
}

export function signalerErreur(erreur, contexte) {
  const p = preparerSignalement(erreur, contexte)
  if (!p) return
  try { supabase.rpc("signaler_erreur", { p }).then(() => {}, () => {}) } catch { /* jamais bloquant */ }
}

export function installerSignalement() {
  if (typeof window === "undefined" || window.__signalementInstalle) return
  window.__signalementInstalle = true
  window.addEventListener("error", (e) => signalerErreur(e.error || e.message))
  window.addEventListener("unhandledrejection", (e) => signalerErreur(e.reason))
}

export function _reinitialiserSignalement() { deja.clear(); envoyes = 0 }
