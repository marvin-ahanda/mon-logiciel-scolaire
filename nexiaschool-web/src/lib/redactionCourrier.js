// Rédaction assistée d'un courrier : l'utilisateur choisit le type, saisit l'objet et l'essentiel en quelques mots ;
// « Terminer » produit la lettre complète, sur le modèle des lettres des parents (lib/courrier.js) :
// appel, introduction selon le type, corps tiré de l'essentiel, échéance, formule de politesse, signature.
// Rien n'est inventé : le corps reprend les mots de l'utilisateur, mis en forme (majuscule, ponctuation, puces).
import { dateLongue } from "./courrier.js"
import { t } from "../i18n.jsx"

/** Titre de l'appel selon le destinataire. */
const APPELS = {
  etablissement: "Madame, Monsieur le Chef d'établissement",
  ddes: "Madame, Monsieur le Délégué départemental",
  dres: "Madame, Monsieur le Délégué régional",
  parents: "Chers parents",
  delegations: "Mesdames, Messieurs les Délégués",
}
export const appel = (destinataire) => t(APPELS[destinataire] || "Madame, Monsieur")

/** Sens hiérarchique : un établissement écrit à sa DDES ou à sa DRES, une DDES à sa DRES (ascendant) ; l'inverse est descendant. */
export const sensCourrier = (expediteur, destinataire) => {
  const rang = { parents: 0, etablissement: 1, ddes: 2, dres: 3, delegations: 3 }
  return (rang[destinataire] ?? 0) > (rang[expediteur] ?? 0) ? "ascendant" : "descendant"
}

/** Introductions : courriers d'une délégation (descendants), courriers vers la hiérarchie (ascendants), courriers de l'école aux parents. */
const INTRO_DESCENDANT = {
  rappel: "J'ai l'honneur de vous rappeler ce qui suit, au sujet de : {v0}.",
  correction: "J'ai l'honneur de vous demander de bien vouloir procéder à la correction suivante, au sujet de : {v0}.",
  information: "J'ai l'honneur de vous demander de bien vouloir me communiquer les informations suivantes, au sujet de : {v0}.",
  convocation: "J'ai l'honneur de vous convoquer, au sujet de : {v0}.",
  note: "J'ai l'honneur de porter à votre connaissance ce qui suit, au sujet de : {v0}.",
  note_circulaire: "J'ai l'honneur de porter à la connaissance de l'ensemble des destinataires de la présente note circulaire ce qui suit, au sujet de : {v0}.",
  rapport: "J'ai l'honneur de vous demander de bien vouloir me faire parvenir un rapport écrit, au sujet de : {v0}.",
  libre: "J'ai l'honneur de vous écrire au sujet de : {v0}.",
}
const INTRO_ASCENDANT = {
  demande: "J'ai l'honneur de solliciter de votre haute bienveillance votre appui, au sujet de : {v0}.",
  compte_rendu: "J'ai l'honneur de vous rendre compte de ce qui suit, au sujet de : {v0}.",
  information: "J'ai l'honneur de solliciter de votre haute bienveillance les informations suivantes, au sujet de : {v0}.",
  transmission: "J'ai l'honneur de vous transmettre, au sujet de : {v0}, les éléments suivants.",
  rapport: "J'ai l'honneur de vous adresser le rapport suivant, au sujet de : {v0}.",
  reclamation: "J'ai l'honneur de porter à votre haute attention la réclamation suivante, au sujet de : {v0}.",
  libre: "J'ai l'honneur de vous écrire au sujet de : {v0}.",
}
const INTRO_PARENTS = {
  reunion: "Nous avons l'honneur de vous informer de la tenue d'une réunion : {v0}.",
  fermeture: "Nous avons l'honneur de vous informer de la fermeture suivante de l'établissement : {v0}.",
  evenement: "Nous avons le plaisir de vous informer de l'évènement suivant : {v0}.",
  discipline: "Nous avons le regret de porter à votre connaissance une mesure disciplinaire concernant votre enfant {eleve}, élève en classe de {classe} : {v0}.",
  convocation: "Nous avons l'honneur de vous convoquer à l'établissement, au sujet de votre enfant {eleve}, élève en classe de {classe} : {v0}.",
  pedagogie: "Nous avons l'honneur de porter à votre connaissance l'information pédagogique suivante : {v0}.",
  rappel: "Nous nous permettons de vous rappeler ce qui suit : {v0}.",
  decision: "Nous avons l'honneur de vous faire part de la décision suivante : {v0}.",
  general: "Nous avons l'honneur de porter à votre connaissance ce qui suit : {v0}.",
}

/** Phrase d'échéance, selon le type. */
function echeance(type, sens, date) {
  if (!date) return ""
  const v = { v0: dateLongue(date) }
  if (sens === "ascendant") return t("Je vous saurais gré de bien vouloir me faire connaître votre suite avant le {v0}.", v)
  if (type === "information" || type === "rapport") return t("Les éléments demandés devront me parvenir au plus tard le {v0}.", v)
  if (type === "correction") return t("La version corrigée devra être republiée au plus tard le {v0}.", v)
  return t("Je vous saurais gré de bien vouloir y donner suite au plus tard le {v0}.", v)
}

/** Phrase d'insistance avant la formule de politesse (courriers descendants). */
const INSISTANCES = {
  rappel: "Je compte sur votre diligence habituelle.",
  correction: "Je compte sur votre diligence habituelle.",
  convocation: "Je compte sur votre présence effective et sur votre ponctualité.",
  note_circulaire: "J'attache du prix au strict respect de la présente note.",
  rapport: "J'attache du prix au respect de ce délai.",
}

/** Une phrase : majuscule initiale et point final si la ponctuation manque. */
export function phrase(s) {
  const x = String(s || "").trim().replace(/\s+/g, " ")
  if (!x) return ""
  const p = x.charAt(0).toLocaleUpperCase() + x.slice(1)
  return /[.!?…:;»)]$/.test(p) ? p : `${p}.`
}
const PUCE = /^\s*(?:[-–—•*]|\d+[.)])\s+/

/**
 * L'essentiel saisi → paragraphes : un bloc séparé par une ligne vide est un paragraphe ; dans un bloc,
 * les lignes commençant par « - », « • » ou « 1. » deviennent une liste à puces, les autres sont jointes en phrases.
 */
export function paragraphes(essentiel) {
  const out = []
  for (const bloc of String(essentiel || "").replace(/\r\n/g, "\n").split(/\n\s*\n/)) {
    let prose = [], puces = []
    const viderProse = () => { if (prose.length) { out.push(prose.map(phrase).join(" ")); prose = [] } }
    const viderPuces = () => { if (puces.length) { out.push(puces.join("\n")); puces = [] } }
    for (const l of bloc.split("\n").map((x) => x.trim()).filter(Boolean)) {
      if (PUCE.test(l)) { viderProse(); puces.push(`– ${phrase(l.replace(PUCE, ""))}`) } else { viderPuces(); prose.push(l) }
    }
    viderProse(); viderPuces()
  }
  return out
}

/** Vrai si l'essentiel est assez long pour rédiger (quelques mots). */
export const essentielSuffisant = (essentiel) => String(essentiel || "").trim().length >= 5

/**
 * Lettre rédigée. c = { expediteur: "ddes" | "dres" | "etablissement" | "ecole", destinataire: "etablissement" | "ddes" | "dres" | "parents",
 * type, objet, essentiel, date_limite?, signature?: [lignes] }.
 * Renvoie { appel, introduction, corps: [paragraphes], echeance, formule, signature: [lignes] }.
 */
export function redigerLettre(c) {
  const parents = c.destinataire === "parents"
  const sens = parents ? "descendant" : sensCourrier(c.expediteur, c.destinataire)
  const titre = appel(c.destinataire), objet = String(c.objet || "").trim().replace(/[.\s]+$/, "")
  const modeles = parents ? INTRO_PARENTS : sens === "ascendant" ? INTRO_ASCENDANT : INTRO_DESCENDANT
  const introduction = objet ? t(modeles[c.type] || modeles.libre || modeles.general, { v0: objet }) : ""
  const corps = paragraphes(c.essentiel)
  const fin = parents ? ""
    : [echeance(c.type, sens, c.date_limite), sens === "descendant" && INSISTANCES[c.type] ? t(INSISTANCES[c.type]) : ""].filter(Boolean).join(" ")
  const formule = parents
    ? (c.date_limite ? t("Nous vous remercions de bien vouloir en tenir compte avant le {v0}.", { v0: dateLongue(c.date_limite) }) + " " : "")
      + t("Nous vous prions d'agréer, chers parents, l'expression de nos salutations distinguées.")
    : sens === "ascendant"
      ? t("Dans l'attente d'une suite favorable, je vous prie d'agréer, {v0}, l'expression de ma très haute considération.", { v0: titre })
      : t("Je vous prie d'agréer, {v0}, l'assurance de ma considération distinguée.", { v0: titre })
  return { appel: `${titre},`, introduction, corps, echeance: fin, formule, signature: (c.signature || []).filter(Boolean) }
}

/** Texte complet de la lettre, tel qu'il est enregistré et lu par le destinataire. */
export function texteLettre(l) {
  return [l.appel, l.introduction, ...l.corps, l.echeance, l.formule, l.signature.join("\n")].filter(Boolean).join("\n\n")
}

/** Raccourci : la lettre complète, en texte. */
export const rediger = (c) => texteLettre(redigerLettre(c))
