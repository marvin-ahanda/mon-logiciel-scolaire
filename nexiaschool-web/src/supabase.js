import { createClient } from "@supabase/supabase-js"
import { t, traduireErreur } from "./i18n.jsx"
import { viderDonneesAppareil } from "./lib/viderAppareil.js"

const url = import.meta.env.VITE_SUPABASE_URL
const cle = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY

if (!url || !cle) {
  throw new Error("Configuration manquante : VITE_SUPABASE_URL et VITE_SUPABASE_PUBLISHABLE_KEY (voir .env.example).")
}

export const supabase = createClient(url, cle, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, flowType: "pkce", storageKey: "nexiaschool.session" },
})

/**
 * Client sans aucune session : accès publics (élève qui ouvre le lien d'une évaluation), indépendants de la session éventuellement
 * gardée sur l'appareil (autre compte, session expirée conservée pour le hors ligne). Ne lit ni n'écrit la session de l'application.
 */
export const supabaseAnonyme = createClient(url, cle, {
  auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false, storageKey: "nexiaschool.anonyme" },
})

// Toute déconnexion (bouton, compte désactivé, session expirée, changement de compte) efface les données d'élèves gardées
// sur l'appareil pour l'usage hors ligne.
supabase.auth.onAuthStateChange((evenement) => { if (evenement === "SIGNED_OUT") viderDonneesAppareil() })

/**
 * Session gardée sur l'appareil, utilisée seulement hors ligne : sans réseau, une session expirée ne peut pas être
 * renouvelée ; l'application reste utilisable (dernières données, saisies mises en attente) et la renouvelle au retour du réseau.
 */
export function sessionLocale() {
  try { const s = JSON.parse(localStorage.getItem("nexiaschool.session") || "null"); return s?.user?.id ? s : null } catch { return null }
}

/** Message d'erreur lisible à partir d'une erreur Supabase. */
export function messageErreur(e) {
  if (!e) return ""
  const m = e.message || String(e)
  if (/row-level security|permission denied|42501/i.test(m + (e.code || ""))) return t("Action non autorisée pour votre rôle.");
  if (/duplicate key|23505/.test(m + (e.code || ""))) return t("Cette valeur existe déjà.");
  if (/foreign key|23503/.test(m + (e.code || ""))) return t("Élément encore utilisé ailleurs : suppression ou liaison impossible.");
  if (/Failed to fetch|NetworkError/i.test(m)) return t("Connexion au serveur impossible. Vérifiez votre accès à Internet.");
  if (/already registered|already exists|user_already_exists/i.test(m + (e.code || ""))) return t("Cette adresse e-mail a déjà servi à créer un compte : la création est impossible. Connectez-vous avec cette adresse, ou utilisez une autre adresse e-mail.");
  if (/password should be|weak_password|at least \d+ characters/i.test(m + (e.code || ""))) return t("Mot de passe trop court : 8 caractères au moins.");
  if (/rate limit|too many requests|over_email_send_rate_limit|429/i.test(m + (e.code || e.status || ""))) return t("Trop de tentatives : patientez une minute puis réessayez.");
  if (/invalid email|email address .* is invalid|validation_failed/i.test(m + (e.code || ""))) return t("Adresse e-mail invalide.");
  return traduireErreur(m)
}

/** Lève une erreur lisible si la réponse Supabase en contient une, sinon renvoie les données. */
export function verifier({ data, error }) {
  if (error) throw new Error(messageErreur(error))
  return data
}

/** Charge toutes les lignes d'une requête, par pages de 1000 (limite de l'API). */
export async function toutCharger(construire) {
  const lignes = []
  for (let debut = 0; ; debut += 1000) {
    const page = verifier(await construire().range(debut, debut + 999))
    lignes.push(...page)
    if (page.length < 1000) return lignes
  }
}

/** Appel d'une fonction sécurisée (RPC). */
export async function rpc(nom, params) {
  return verifier(await supabase.rpc(nom, params))
}

/** Appel d'une fonction publique sans session (pages ouvertes par un lien : évaluation SmartEval d'un élève…). */
export async function rpcAnonyme(nom, params) {
  return verifier(await supabaseAnonyme.rpc(nom, params))
}

/** Connexion avec Google (le retour se fait sur `chemin` du même site). */
export async function connexionGoogle(chemin = "/") {
  const { error } = await supabase.auth.signInWithOAuth({
    provider: "google",
    options: { redirectTo: `${window.location.origin}${import.meta.env.BASE_URL.replace(/\/$/, "")}${chemin}`, queryParams: { prompt: "select_account" } },
  })
  if (error) throw new Error(messageErreur(error))
}

/**
 * Création d'un compte par adresse e-mail et mot de passe, sans lien de confirmation : le compte est ouvert aussitôt.
 * Renvoie { ouvert: true } quand la session est ouverte ; { aConfirmer: true } seulement si le projet Supabase exige
 * encore la confirmation des adresses (option « Confirm email » à désactiver dans Authentication → Providers → Email).
 */
export async function creerCompteEmail(email, motDePasse, parcours = "") {
  const adresse = email.trim()
  // le parcours choisi (etablissement, smarteval, delegation) est noté sur le compte : la console l'affiche tant que l'espace n'est pas finalisé
  const { data, error } = await supabase.auth.signUp({ email: adresse, password: motDePasse, options: parcours ? { data: { parcours } } : undefined })
  if (error) throw new Error(messageErreur(error))
  if (data?.session) return { ouvert: true }
  const r = await supabase.auth.signInWithPassword({ email: adresse, password: motDePasse })
  if (!r.error && r.data?.session) return { ouvert: true }
  return { aConfirmer: true }
}

/** Connexion par adresse e-mail et mot de passe (fondateurs d'établissement, enseignants SmartEval, délégations). */
export async function connexionEmail(email, motDePasse) {
  const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password: motDePasse })
  if (error) throw new Error(/confirm/i.test(error.message) ? "Adresse e-mail non encore activée : réessayez dans un instant ou contactez NexIA School."
                                                             : "Adresse e-mail ou mot de passe incorrect.")
}
