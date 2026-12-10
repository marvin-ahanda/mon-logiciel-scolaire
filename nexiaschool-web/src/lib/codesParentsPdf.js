// Fiches « code d'accès famille » de l'espace parents : 8 fiches par page A4 (2 colonnes × 4 lignes), à découper et à remettre
// à chaque famille. Le code n'est jamais conservé en clair : il n'existe que sur ces fiches.
import { textePdf as pdf } from "./bulletinPdf.js"
import { sitePlateforme } from "./bulletinVerif.js"
import { t } from "../i18n.jsx"

const MARGE = 10, COLONNES = 2, LIGNES = 4
const NOIR = [33, 37, 41], GRIS = [108, 117, 125], TRAIT = [173, 181, 189], FOND = [240, 247, 242], VERT = [25, 135, 84]

/** Code affiché en deux groupes de 4, en majuscules (la saisie ignore la casse, les espaces et les tirets). */
export const codeAffiche = (code) => {
  const c = String(code || "").toUpperCase().replace(/[^A-Z0-9]/g, "")
  return c.length === 8 ? `${c.slice(0, 4)}-${c.slice(4)}` : c
}

/** Position (mm) de la fiche n sur sa page. */
export function positionFiche(n) {
  const L = (210 - 2 * MARGE) / COLONNES, H = (297 - 2 * MARGE) / LIGNES
  const i = n % (COLONNES * LIGNES)
  return { page: Math.floor(n / (COLONNES * LIGNES)), x: MARGE + (i % COLONNES) * L, y: MARGE + Math.floor(i / COLONNES) * H, L, H }
}

function fiche(doc, f, { x, y, L, H }, etablissement) {
  const p = 5, larg = L - 2 * p
  doc.setDrawColor(...TRAIT); doc.setLineDashPattern([1.5, 1.5], 0); doc.setLineWidth(0.2); doc.rect(x, y, L, H)
  doc.setLineDashPattern([], 0)
  let yy = y + p + 3
  doc.setTextColor(...GRIS); doc.setFont("helvetica", "normal"); doc.setFontSize(7.5)
  doc.text(doc.splitTextToSize(pdf(etablissement?.nom || ""), larg)[0] || "", x + p, yy)
  yy += 5
  doc.setTextColor(...VERT); doc.setFont("helvetica", "bold"); doc.setFontSize(10.5)
  doc.text(pdf(t("Espace parents : code d'accès famille")), x + p, yy)
  yy += 5.5
  doc.setTextColor(...NOIR); doc.setFontSize(9.5)
  doc.text(doc.splitTextToSize(pdf(f.eleve), larg)[0] || "", x + p, yy)
  yy += 4.5
  doc.setFont("helvetica", "normal"); doc.setFontSize(8.5)
  doc.text(pdf(`${t("Classe : {v0}", { v0: f.classe || "" })}   ·   ${t("Matricule : {v0}", { v0: f.matricule || "" })}`), x + p, yy)
  yy += 3.5
  doc.setFillColor(...FOND); doc.roundedRect(x + p, yy, larg, 11, 1.5, 1.5, "F")
  doc.setFont("courier", "bold"); doc.setFontSize(17); doc.setTextColor(...NOIR)
  doc.text(codeAffiche(f.code), x + L / 2, yy + 7.8, { align: "center" })
  yy += 15.5
  doc.setFont("helvetica", "normal"); doc.setFontSize(7.2); doc.setTextColor(...NOIR)
  const etapes = [
    t("1. Sur {v0}, ouvrez votre établissement (nom et code de l'établissement), puis choisissez « Parent d'élève ».", { v0: sitePlateforme() }),
    t("2. Saisissez le nom et le prénom de l'élève, son matricule et ce code."),
  ]
  for (const e of etapes) { const l = doc.splitTextToSize(pdf(e), larg); doc.text(l, x + p, yy); yy += l.length * 3.1 }
  doc.setTextColor(...GRIS); doc.setFontSize(6.8)
  doc.text(doc.splitTextToSize(pdf(t("Code personnel et confidentiel : ne le communiquez à personne. En cas de perte, demandez un nouveau code à l'établissement.")), larg), x + p, yy + 0.8)
}

/**
 * PDF des fiches. c = { etablissement, fiches: [{ eleve, classe, matricule, code }] }.
 */
export async function creerFichesCodesParentsPdf(c) {
  const { jsPDF } = await import("jspdf")
  const doc = new jsPDF({ unit: "mm", format: "a4", orientation: "portrait", compress: true })
  c.fiches.forEach((f, n) => {
    const pos = positionFiche(n)
    if (n > 0 && pos.page > positionFiche(n - 1).page) doc.addPage()
    fiche(doc, f, pos, c.etablissement)
  })
  return doc
}
