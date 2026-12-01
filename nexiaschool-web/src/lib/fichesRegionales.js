// Fiches statistiques des évaluations régionales (classes d'examen) : totaux, taux, PDF et classeur Excel.
// Taux de réussite = moyennes ≥ 10 ÷ présents × 100, par sexe et au total ; calculé à partir des sommes (jamais une
// moyenne de pourcentages) ; une valeur absente reste absente.
import { nomDeFichier } from "./bulletinPdf.js"
import { telechargerClasseur } from "./excel.js"
import { t } from "../i18n.jsx"

export const CHAMPS_ER = ["pres_f", "pres_g", "abs_f", "abs_g", "moy_f", "moy_g"]

const num = (v) => (v === null || v === undefined || v === "" || Number.isNaN(Number(v)) ? null : Number(v))
const somme = (a, b) => (num(a) === null && num(b) === null ? null : (num(a) || 0) + (num(b) || 0))

/** Taux en % (deux décimales) ; null si le dénominateur est absent ou nul, ou le numérateur absent. */
export function tauxReussite(n, d) {
  n = num(n); d = num(d)
  return n === null || d === null || d <= 0 ? null : Math.round((10000 * n) / d) / 100
}

/** Valeurs calculées d'une ligne : totaux (présents, absents, moyennes ≥ 10) et taux de réussite filles, garçons, total. */
export function calculLigne(l) {
  const pres_t = somme(l.pres_f, l.pres_g), abs_t = somme(l.abs_f, l.abs_g), moy_t = somme(l.moy_f, l.moy_g)
  return { pres_t, abs_t, moy_t, taux_f: tauxReussite(l.moy_f, l.pres_f), taux_g: tauxReussite(l.moy_g, l.pres_g), taux_t: tauxReussite(moy_t, pres_t) }
}

/** Somme des lignes (champ par champ ; absent si toutes les valeurs sont absentes). */
export function totaliserER(lignes) {
  const r = {}
  for (const k of CHAMPS_ER) r[k] = lignes.every((l) => num(l[k]) === null) ? null : lignes.reduce((a, l) => a + (num(l[k]) || 0), 0)
  return r
}

/** Alertes d'une ligne (avant envoi) : moyennes ≥ 10 supérieures aux présents ; présents + absents au-delà de l'effectif. */
export function alertesER(l) {
  const a = []
  if (num(l.moy_f) !== null && num(l.pres_f) !== null && num(l.moy_f) > num(l.pres_f)) a.push("moy_f")
  if (num(l.moy_g) !== null && num(l.pres_g) !== null && num(l.moy_g) > num(l.pres_g)) a.push("moy_g")
  const tot = [l.pres_f, l.pres_g, l.abs_f, l.abs_g].reduce((x, v) => x + (num(v) || 0), 0)
  if (num(l.effectif) > 0 && tot > num(l.effectif)) a.push("effectif")
  return a
}

const n = (v) => (v === null || v === undefined ? "" : String(v))
const pc = (v) => (v === null || v === undefined ? "—" : String(v).replace(".", ","))

/** Valeurs d'une ligne dans l'ordre des colonnes de la fiche (13 colonnes après le libellé). */
export function valeursER(l) {
  const c = calculLigne(l)
  return [n(l.pres_f), n(l.pres_g), n(c.pres_t), n(l.abs_f), n(l.abs_g), n(c.abs_t), n(l.moy_f), n(l.moy_g), n(c.moy_t), pc(c.taux_f), pc(c.taux_g), pc(c.taux_t)]
}

const L = 297, H = 210, M = 10
const NOIR = [33, 37, 41], FOND = [233, 236, 239], BORDURE = [120, 120, 120]
const pdf = (v) => String(v ?? "").replace(/[  ]/g, " ")

/**
 * f = { etablissement, logo, titre, campagne: { trimestre, exercice }, colonne, sections: [{ titre?, lignes: [{ libelle, ...champs }] }],
 *       entete: [texte], pied: { gauche: [texte], chef, signature, cachet }, observations, nom }
 */
export async function ficheRegionalePdf(f) {
  const [{ jsPDF }, module, { entete }] = await Promise.all([import("jspdf"), import("jspdf-autotable"), import("./fichesStatPdf.js")])
  const autoTable = module.default || module.autoTable
  const doc = new jsPDF({ orientation: "landscape", unit: "mm", format: "a4" })
  let y = entete(doc, f.etablissement, f.logo) + 1
  doc.setDrawColor(...NOIR); doc.setLineWidth(0.4); doc.line(M, y, L - M, y)
  doc.setFont("helvetica", "bold"); doc.setFontSize(12); doc.text(pdf(f.titre), L / 2, y + 5.5, { align: "center" })
  doc.setFontSize(9)
  doc.text(pdf(`${t("ANNÉE SCOLAIRE : ")}${f.campagne.exercice}`), M, y + 11)
  doc.text(pdf(`${t("TRIMESTRE N° : ")}${f.campagne.trimestre}`), L - M, y + 11, { align: "right" })
  y += 14
  if (f.entete?.length) { doc.setFont("helvetica", "normal"); doc.setFontSize(8.5); doc.text(pdf(f.entete.join("    ")), M, y); y += 4 }
  const th = (texte, o = {}) => ({ content: pdf(texte), styles: { halign: "center", valign: "middle", fontStyle: "bold", ...o } })
  const head = [
    [th(f.colonne), th(t("Présents")), th(t("Absents")), th(t("Moyennes ≥ 10")), th(t("Taux de réussite (%)"))],
    Array.from({ length: 4 }, () => [th(t("F")), th(t("G")), th(t("T"))]).flat(),
  ]
  head[0][0].rowSpan = 2; for (let k = 1; k <= 4; k++) head[0][k].colSpan = 3
  const body = [], toutes = []
  const gras = (v) => ({ content: pdf(v), styles: { fontStyle: "bold" } })
  for (const s of f.sections) {
    if (s.titre) body.push([{ content: pdf(s.titre), colSpan: 13, styles: { fontStyle: "bold", fillColor: [248, 249, 250] } }])
    for (const l of s.lignes) { body.push([pdf(l.libelle), ...valeursER(l).map(pdf)]); toutes.push(l) }
    if (f.sections.length > 1 && s.lignes.length > 1) body.push([gras(t("Sous-total")), ...valeursER(totaliserER(s.lignes)).map(gras)])
  }
  body.push([gras(t("TOTAL GÉN.")), ...valeursER(totaliserER(toutes)).map(gras)])
  autoTable(doc, { startY: y, head, body, theme: "grid", margin: { left: M, right: M, bottom: 30 },
    styles: { font: "helvetica", fontSize: 8, cellPadding: 1.2, lineColor: BORDURE, lineWidth: 0.2, textColor: NOIR, halign: "center", valign: "middle" },
    headStyles: { fillColor: FOND, textColor: NOIR, fontSize: 7.5 }, columnStyles: { 0: { halign: "left", cellWidth: 52 } } })
  y = doc.lastAutoTable.finalY + 5
  if (f.observations) {
    doc.setFont("helvetica", "normal"); doc.setFontSize(8)
    const z = doc.splitTextToSize(pdf(`${t("Observations : ")}${f.observations}`), L - 2 * M); doc.text(z, M, y); y += z.length * 3.6 + 2
  }
  if (y > H - 40) { doc.addPage(); y = M + 5 }
  doc.setFont("helvetica", "bold"); doc.setFontSize(9)
  ;(f.pied?.gauche || []).forEach((x, k) => doc.text(pdf(x), M, y + 4 + k * 5.5))
  if (f.pied?.chef !== undefined) {
    const x = L - M - 60
    doc.text(pdf(t("Le Chef d'établissement")), x + 30, y + 4, { align: "center" })
    const img = (i, dx, w) => { if (!i) return; const r = Math.min(w / i.largeur, 24 / i.hauteur); doc.addImage(i.donnees, i.format, x + dx, y + 6, i.largeur * r, i.hauteur * r, undefined, "FAST") }
    img(f.pied.cachet, 2, 30); img(f.pied.signature, 26, 32)
    if (f.pied.chef) { doc.setFont("helvetica", "normal"); doc.text(pdf(f.pied.chef), x + 30, y + 34, { align: "center" }) }
  }
  doc.save(`${nomDeFichier(f.nom)}.pdf`)
}

export async function ficheRegionaleExcel(f) {
  const entetes = [f.colonne, t("Groupe"), t("Présents F"), t("Présents G"), t("Présents T"), t("Absents F"), t("Absents G"), t("Absents T"),
    t("Moyennes ≥ 10 F"), t("Moyennes ≥ 10 G"), t("Moyennes ≥ 10 T"), t("Taux de réussite F (%)"), t("Taux de réussite G (%)"), t("Taux de réussite T (%)")]
  const lignes = [], toutes = []
  for (const s of f.sections) for (const l of s.lignes) { lignes.push([l.libelle, s.titre || "", ...valeursER(l)]); toutes.push(l) }
  lignes.push([t("TOTAL GÉN."), "", ...valeursER(totaliserER(toutes))])
  await telechargerClasseur([{ titre: t("Évaluations régionales"), intitule: `${f.titre} — ${t("Trimestre {v0}", { v0: f.campagne.trimestre })} · ${f.campagne.exercice}`, entetes, lignes }],
    nomDeFichier(f.nom))
}
