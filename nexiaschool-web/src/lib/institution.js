// Pilotage institutionnel : libellés, structure des fiches de synthèse et petites aides d'affichage.
// Les indicateurs officiels du document (taux pondérés, anomalies, consolidation) sont calculés par le serveur
// (fonction _inst_indicateurs) : ce fichier ne sert qu'à l'affichage et à la saisie.
import { langueCourante, t } from "../i18n.jsx"

export const PERIODES = { t1: "1er trimestre", t2: "2e trimestre", t3: "3e trimestre", annuel: "Bilan annuel" }
export const periode = (p) => t(PERIODES[p] || p)

export const STATUTS_FICHE = {
  non_commencee: "Non commencée", non_publiee: "Non publiée", brouillon: "Brouillon", prete: "Prête à publier", publiee: "Publiée",
  en_examen: "En cours d'examen", correction_demandee: "Correction demandée", corrigee: "Corrigée", republiee: "Republiée",
  examinee: "Reçue et examinée", archivee: "Archivée",
}
export const statutFiche = (s) => t(STATUTS_FICHE[s] || s)
export const COULEURS_STATUT = {
  non_publiee: "secondary", brouillon: "secondary", prete: "info", publiee: "primary", en_examen: "primary", correction_demandee: "warning",
  corrigee: "warning", republiee: "primary", examinee: "success", archivee: "dark",
}

export const STATUTS_DEMANDE = { brouillon: "Brouillon", soumise: "Soumise", en_verification: "En vérification", approuvee: "Approuvée", rejetee: "Rejetée", suspendue: "Suspendue" }
export const statutDemande = (s) => t(STATUTS_DEMANDE[s] || s)

export const STATUTS_COURRIER = { brouillon: "Non envoyé", envoye: "Envoyé", distribue: "Distribué", lu: "Lu", repondu: "Réponse reçue", archive: "Archivé" }
export const statutCourrier = (s) => t(STATUTS_COURRIER[s] || s)

/** Types de courriers (codes de la table inst_courrier_types) : libellé affiché et aide pour choisir. */
export const TYPES_COURRIER = { rappel: "Rappel", correction: "Demande de correction", information: "Demande d'informations", convocation: "Convocation", note: "Note administrative", note_circulaire: "Note circulaire", rapport: "Demande de rapport", libre: "Courrier libre", demande: "Demande", compte_rendu: "Compte rendu", transmission: "Transmission de documents" }
/** Types d'un courrier adressé à la hiérarchie (DDES → DRES, établissement → DDES/DRES) ; les autres sont réservés aux courriers descendants. */
export const TYPES_MONTANTS = ["demande", "compte_rendu", "transmission", "information", "libre"]
export const typesPour = (types, montant) => (types || []).filter((x) => (montant ? TYPES_MONTANTS.includes(x.code) : !["demande", "compte_rendu", "transmission"].includes(x.code)))
export const AIDES_COURRIER = {
  rappel: "Rappelle une échéance ou une obligation déjà connue.",
  correction: "Demande de corriger un document déjà transmis.",
  information: "Demande des renseignements précis, avec une date limite si besoin.",
  convocation: "Convoque à une réunion ou à une séance : précisez la date, l'heure et le lieu.",
  note: "Message administratif ponctuel adressé aux destinataires que vous choisissez.",
  note_circulaire: "Instruction ou information générale destinée à l'ensemble de vos destinataires ; la date limite est facultative.",
  rapport: "Demande un rapport écrit, avec une date limite.",
  libre: "Tout autre courrier.",
  demande: "Sollicite une décision, un appui ou un moyen auprès de votre hiérarchie.",
  compte_rendu: "Rend compte d'une activité, d'une situation ou d'un évènement.",
  transmission: "Accompagne des documents transmis (joignez-les en pièce jointe).",
}
/** « 1 lu sur 3 · 0 réponse » : suivi d'un courrier envoyé. */
export function suiviLecture(destinataires = []) {
  const lus = destinataires.filter((d) => d.lu_le).length, rep = destinataires.filter((d) => d.statut === "repondu").length
  return `${accord(lus, "{v0} lu sur {v1}", "{v0} lus sur {v1}", { v1: destinataires.length })} · ${accord(rep, "{v0} réponse", "{v0} réponses")}`
}

export const typeCourrier = (code, libelle) => t(TYPES_COURRIER[code] || libelle || code || "")

/** Accord en nombre : « 0 réponse », « 1 réponse », « 2 réponses » ; en anglais « 0 replies », « 1 reply ». */
export function accord(n, singulier, pluriel, autres = {}) {
  const un = langueCourante() === "en" ? n === 1 : Math.abs(n) < 2
  return t(un ? singulier : pluriel, { ...autres, v0: n })
}

export const PERMISSIONS = { examen: "Examen des fiches et relances", courriers: "Courriers", synthese: "Synthèse" }
export const CATEGORIES_IA = { statuts: "Statuts de transmission", indicateurs: "Indicateurs consolidés", detail_lignes: "Détail des lignes des fiches", noms_enseignants: "Noms des enseignants", courriers: "Suivi des courriers" }

/** Indicateurs, dans l'ordre du document, avec leurs libellés. */
export const INDICATEURS = [
  ["couverture_theorie", "Couverture des programmes — théorie"],
  ["couverture_pratique", "Couverture des programmes — pratique"],
  ["heures_theorie", "Heures faites / dues — théorie"],
  ["heures_pratique", "Heures faites / dues — pratique"],
  ["assiduite_enseignants", "Assiduité des enseignants"],
  ["assiduite_eleves", "Assiduité des élèves"],
]

/** Indicateurs des fiches des évaluations régionales (taux de réussite calculé sur les présents). */
export const INDICATEURS_ER = [
  ["reussite_filles", "Taux de réussite des filles"],
  ["reussite_garcons", "Taux de réussite des garçons"],
  ["reussite_total", "Taux de réussite (ensemble)"],
  ["presence", "Taux de présence"],
]
export const estRegionale = (x) => x?.type === "regionale"
export const TYPES_CAMPAGNE = { pedagogique: "Couverture des programmes et assiduité", regionale: "Résultats des évaluations régionales" }
export const typeCampagne = (c) => t(TYPES_CAMPAGNE[c?.type || "pedagogique"])

/** Colonnes numériques d'une ligne de la fiche (page 2 : leçons ; page 3 : heures). */
export const CHAMPS_LECONS = [
  ["prevues_t", "Prévues théorie"], ["prevues_p", "Prévues pratique"],
  ["faites_t", "Faites en présentiel théorie"], ["faites_p", "Faites en présentiel pratique"],
  ["digit_t", "Digitalisées faites théorie"], ["digit_p", "Digitalisées faites pratique"],
]
export const CHAMPS_HEURES = [
  ["heures_dues_t", "Heures dues théorie"], ["heures_dues_p", "Heures dues pratique"],
  ["heures_faites_t", "Heures faites théorie"], ["heures_faites_p", "Heures faites pratique"],
]
export const CHAMPS = [...CHAMPS_LECONS, ...CHAMPS_HEURES].map(([k]) => k)

/** Valeur saisie : nombre, « na » (non applicable) ou null (manquante). */
export function lireValeur(brut) {
  const s = String(brut ?? "").trim().replace(",", ".")
  if (!s) return null
  if (/^(na|n\/a|nc|-)$/i.test(s)) return "na"
  const n = Number(s)
  return Number.isFinite(n) ? n : null
}
export const afficherValeur = (v) => (v === null || v === undefined ? "" : v === "na" ? "NA" : String(v))

/** Taux d'une ligne pour l'aperçu de saisie (même règle que le serveur : null si incomplet, non applicable ou dénominateur nul). */
export function tauxLigne(ligne, numerateurs, denominateur) {
  const d = ligne?.[denominateur]
  const ns = numerateurs.map((k) => ligne?.[k])
  if (typeof d !== "number" || d <= 0 || ns.some((n) => typeof n !== "number")) return null
  return Math.round((ns.reduce((a, b) => a + b, 0) / d) * 10000) / 100
}

/** Ligne vide (saisie manuelle). */
export const ligneVide = () => ({ classe: "", discipline: "", enseignant: "", source: "manuel", ...Object.fromEntries(CHAMPS.map((k) => [k, null])) })

/** Brouillon complet à partir de ce que renvoie le serveur (champs absents → valeurs manquantes). */
export function normaliserBrouillon(b = {}) {
  if (b.type === "regionale") return { type: "regionale", lignes: b.lignes || [], sources: b.sources || {}, responsable: b.responsable || "",
    observations: b.observations || "", difficultes: b.difficultes || "", recommandations: b.recommandations || "" }
  return {
    lignes: (b.lignes || []).map((l) => ({ ...ligneVide(), ...l })),
    synthese: { eleves: null, enseignants: null, classes: null, disciplines: null, ...(b.synthese || {}) },
    assiduite: {
      enseignants: { heures_dues: null, heures_absence: null, ...(b.assiduite?.enseignants || {}) },
      eleves: { heures_dues: null, heures_absence: null, ...(b.assiduite?.eleves || {}) },
    },
    sources: b.sources || {},
    responsable: b.responsable || "",
    observations: b.observations || "",
    difficultes: b.difficultes || "",
    recommandations: b.recommandations || "",
    periodes_manquantes: b.periodes_manquantes || [],
  }
}

/** Source d'une valeur de la synthèse : calculée, saisie, manquante, non applicable. */
export function sourceValeur(valeur, source) {
  if (valeur === "na") return "non_applicable"
  if (valeur === null || valeur === undefined) return "manquante"
  return source === "auto" ? "calculee" : "saisie"
}
export const SOURCES = { calculee: "Calculée automatiquement", saisie: "Saisie manuellement", manquante: "Manquante", non_applicable: "Non applicable" }

/** Nombre d'anomalies par niveau. */
export function compterAnomalies(anomalies = []) {
  return anomalies.reduce((acc, a) => ({ ...acc, [a.niveau]: (acc[a.niveau] || 0) + 1 }), { bloquant: 0, alerte: 0, info: 0 })
}

export const MENTION_NON_OFFICIELLE = "Document généré avec NexIA School, service indépendant : il n'émane pas du MINESEC et ne vaut pas document officiel sans validation par l'autorité compétente."
export const MENTION_FORMULES = "Formules de calcul en attente de validation : les taux sont indicatifs."

/** Journal de la délégation : description en français courant de chaque opération (jamais le code brut). */
export const JOURNAL_ACTIONS = {
  "consultation|resultats": "Consultation de la page Résultats scolaires",
  "consultation par dérogation|inst_fiche": "Consultation d'une fiche détaillée d'établissement (accès exceptionnel)",
  "ajout de collaborateur": "Ajout d'un collaborateur", "retrait de collaborateur": "Retrait d'un collaborateur",
  "droits de collaborateur modifiés": "Modification des droits d'un collaborateur", "nouveau code de collaborateur": "Nouveau code d'accès d'un collaborateur",
  "application IA autorisée": "Connexion d'un assistant d'IA", "application IA déconnectée": "Déconnexion d'un assistant d'IA",
  "clé IA créée": "Création d'un accès pour un assistant d'IA", "clé IA révoquée": "Retrait d'un accès d'assistant d'IA", "appel MCP": "Demande faite par votre assistant d'IA",
  "campagne": "Enregistrement d'une campagne", "campagne créée": "Création d'une campagne", "campagne modifiée": "Modification d'une campagne", "relance": "Relance des retardataires",
  "changement de titulaire": "Changement de titulaire", "création de délégation": "Création de la délégation", "paramètres de délégation": "Modification des réglages de la délégation",
  "demande soumise": "Demande d'inscription envoyée", "décision sur demande": "Décision sur une demande d'inscription",
  "commentaire": "Commentaire sur une fiche ou une synthèse", "demande de correction": "Demande de correction", "fiche examinée": "Fiche ou synthèse marquée comme examinée",
  "courrier envoyé": "Envoi d'un courrier", "courrier lu": "Lecture d'un courrier reçu", "réponse à un courrier": "Réponse à un courrier",
  "dérogation accordée": "Accès exceptionnel accordé", "dérogation révoquée": "Accès exceptionnel retiré",
  "rattachement déclaré": "Demande de rattachement d'un établissement", "rattachement vérifié": "Rattachement d'un établissement confirmé", "rattachement refusé": "Rattachement d'un établissement refusé",
  "reglage": "Réglage des séquences des évaluations régionales", "paramètres des formules": "Modification des formules de calcul", "référentiel": "Modification de la liste des régions et départements",
}
export function libelleJournal(action, objet, regional = false) {
  if (action === "consultation" && objet === "inst_fiche") return t(regional ? "Consultation d'une synthèse départementale" : "Consultation d'une fiche d'établissement")
  if (action === "publication") return t(regional ? "Publication de votre synthèse régionale" : "Publication de votre synthèse départementale")
  const l = JOURNAL_ACTIONS[`${action}|${objet}`] || JOURNAL_ACTIONS[action]
  if (l) return t(l)
  return t(/^consultation/i.test(action || "") ? "Consultation d'une page" : "Autre opération dans votre espace")
}

/**
 * Campagne qui empêche d'avance la publication d'une fiche ou d'une synthèse (null si la publication reste possible).
 * Une campagne fermée bloque, sauf pour une synthèse jamais publiée quand une campagne locale ouverte de la même période
 * et du même type existe : le serveur l'y rattache au moment de publier (migration 0078).
 */
export function campagneBloquante(fiche, campagnes = []) {
  const c = fiche?.campagne
  if (!c || c.ouvert || c.type === "regionale") return null
  if (fiche.niveau !== "etablissement" && !fiche.version) {
    const type = c.type || "pedagogique"
    if ((campagnes || []).some((x) => x.id !== c.id && x.ouvert && !x.nationale && x.exercice === fiche.exercice && x.periode === fiche.periode && (x.type || "pedagogique") === type)) return null
  }
  return c
}

/** Statuts d'une fiche reçue qui attend l'examen de la délégation (filtre « À examiner »). */
export const STATUTS_A_EXAMINER = ["publiee", "republiee", "corrigee", "en_examen"]

/**
 * Encadré « À faire maintenant » du tableau de bord d'une DDES, dans l'ordre : établissements à confirmer, fiches
 * à examiner, établissements en retard, synthèse départementale non envoyée. Liste vide : tout est à jour.
 * d : résultat de inst_tableau_departement ; syntheses : résultat de inst_syntheses ; p : période de travail.
 */
export function aFaireDepartement(d, syntheses, p) {
  const lignes = d?.etablissements || [], verifies = lignes.filter((e) => e.rattachement === "verifie")
  const taches = [
    { cle: "confirmer", n: lignes.filter((e) => e.rattachement === "declare").length, lien: "/institution/etablissements" },
    { cle: "examiner", n: verifies.filter((e) => STATUTS_A_EXAMINER.includes(e.statut)).length, lien: "/institution/fiches?statut=a_examiner" },
    { cle: "retards", n: verifies.filter((e) => e.statut === "non_publiee" && e.en_retard).length, lien: "/institution/retards" },
  ].filter((x) => x.n > 0)
  const s = p && (syntheses || []).find((c) => c.exercice === p.exercice && c.periode === p.periode && c.type !== "regionale" && c.ouvert)
  if (s && !["publiee", "en_examen", "republiee", "examinee", "archivee"].includes(s.fiche?.statut))
    taches.push({ cle: "synthese", n: 1, lien: s.fiche ? `/institution/synthese/${s.fiche.id}` : "/institution/synthese" })
  return taches
}

/**
 * Notifications identiques (même type, même objet, même titre et même texte) regroupées en une seule ligne : la plus
 * récente, avec le nombre de fois. Rien n'est supprimé ; l'ordre de la liste est gardé.
 */
export function regrouperNotifications(liste = []) {
  const groupes = new Map(), sortie = []
  for (const n of liste) {
    const cle = [n.type, n.objet_id || "", n.titre, n.corps || ""].join("\u0001")
    const g = groupes.get(cle)
    if (g) { g.fois += 1; if (!n.lu) g.lu = false; if (String(n.cree_le) > String(g.cree_le)) g.cree_le = n.cree_le; continue }
    const nouveau = { ...n, fois: 1 }
    groupes.set(cle, nouveau); sortie.push(nouveau)
  }
  return sortie
}
