// Effacement des données d'élèves gardées sur l'appareil pour l'usage hors ligne (caches du service worker).
// Appelé à chaque déconnexion, quel qu'en soit le chemin (bouton, compte désactivé, session expirée, changement de compte),
// pour qu'une autre personne utilisant le même appareil ne les retrouve pas. Les saisies faites hors ligne et pas encore
// envoyées (IndexedDB, horsLigne.js) ne sont pas touchées : elles partent à la prochaine connexion.
export const CACHES_DONNEES = ["nexiaschool-donnees", "nexiaschool-images"]     // mêmes noms que dans sw.js

export function viderDonneesAppareil() {
  try { navigator.serviceWorker?.controller?.postMessage("vider-donnees") } catch { /* pas de service worker */ }
  try {
    // directement aussi depuis la page : le service worker peut ne pas contrôler encore la page
    if (typeof caches !== "undefined") for (const c of CACHES_DONNEES) caches.delete(c).catch(() => {})
  } catch { /* Cache Storage indisponible */ }
}
