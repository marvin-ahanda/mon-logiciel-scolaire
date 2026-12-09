// Notifications du pilotage institutionnel (sans dépendance : chargé par l'en-tête de toutes les pages).

/**
 * Notifications identiques (même type, même objet, même titre et même texte) regroupées en une seule ligne : la plus
 * récente, avec le nombre de fois. Rien n'est supprimé ; l'ordre de la liste est gardé.
 * nonLus : identifiants des notifications non lues de la ligne (marquées lues ensemble quand la ligne est ouverte).
 */
export function regrouperNotifications(liste = []) {
  const groupes = new Map(), sortie = []
  for (const n of liste) {
    const cle = [n.type, n.objet_id || "", n.titre, n.corps || ""].join("\u0001")
    const g = groupes.get(cle)
    if (g) {
      g.fois += 1
      if (!n.lu) { g.lu = false; g.nonLus.push(n.id) }
      if (String(n.cree_le) > String(g.cree_le)) g.cree_le = n.cree_le
      continue
    }
    const nouveau = { ...n, fois: 1, nonLus: n.lu ? [] : [n.id] }
    groupes.set(cle, nouveau); sortie.push(nouveau)
  }
  return sortie
}

/** Nombre de notifications à ouvrir, compté comme la liste les affiche (une ligne regroupée compte une fois). */
export const notificationsAOuvrir = (liste = []) => regrouperNotifications(liste).filter((n) => !n.lu).length
