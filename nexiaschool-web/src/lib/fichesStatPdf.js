// Fiches statistiques : PDF (A4 paysage, même structure que la fiche de synthèse officielle) et classeur Excel.
// En-tête comme le bulletin : langue principale à gauche, traduction à droite, logo au centre (rien d'écrit en dur).
import { lignesEntete } from "./enteteBulletin.js"
import { tauxLigne, tauxTotal, totaliser } from "./fichesStat.js"
import { nomDeFichier } from "./bulletinPdf.js"
import { telechargerClasseur } from "./excel.js"
import { siteAffiche } from "./logo.js"
import { t } from "../i18n.jsx"

const L = 297, H = 210, M = 10
const NOIR = [33, 37, 41], GRIS = [108, 117, 125], FOND = [233, 236, 239], BORDURE = [120, 120, 120]
const pdf = (v) => String(v ?? "").replace(/[  ]/g, " ")
const n = (v) => (v === null || v === undefined ? "" : String(Math.round(Number(v) * 100) / 100).replace(".", ","))
const pc = (v) => (v === null || v === undefined ? "—" : `${String(v).replace(".", ",")} %`)

/** Valeurs d'une ligne (ou d'un total) dans l'ordre des colonnes de la fiche. */
export function valeursLigne(l, total = false) {
  const r = total ? tauxTotal(l) : tauxLigne(l)
  return [n(l.prevues_t), n(l.prevues_p), n(l.faites_t), n(l.faites_p), n(l.digit_t), n(l.digit_p), pc(r.lecons_t), pc(r.lecons_p),
          n(l.heures_dues_t), n(l.heures_dues_p), n(l.heures_faites_t), n(l.heures_faites_p), pc(r.heures_t), pc(r.heures_p),
          pc(r.assiduite_enseignant), pc(r.assiduite_eleves)]
}

export function entete(doc, etablissement, logo) {
  const { gauche, droite, centre } = lignesEntete(etablissement)
  const col = 95, cx = [M + col / 2, L - M - col / 2]
  const colonne = (lignes, x) => {
    let y = M + 3
    for (const l of lignes) {
      doc.setFont("helvetica", l.devise ? "italic" : "bold"); doc.setFontSize(l.devise ? 7 : 7.5)
      const z = doc.splitTextToSize(pdf(l.texte), col); doc.text(z, x, y, { align: "center" }); y += z.length * 3.3
    }
    // nom et téléphone de l'établissement sous l'en-tête de chaque côté, comme sur la fiche officielle
    return y
  }
  doc.setTextColor(...NOIR)
  let bas = Math.max(colonne(gauche, cx[0]), colonne(droite, cx[1]))
  if (logo) {
    const max = 22, f = Math.min(max / logo.largeur, max / logo.hauteur), l = logo.largeur * f, h = logo.hauteur * f
    doc.addImage(logo.donnees, logo.format, L / 2 - l / 2, M, l, h, "logo-fiche", "FAST"); bas = Math.max(bas, M + h)
  }
  let y = bas + 4
  doc.setFont("helvetica", "bold"); doc.setFontSize(10.5); doc.text(pdf(centre.nom.toUpperCase()), L / 2, y, { align: "center" }); y += 4
  const info = [centre.devise, [etablissement.adresse, etablissement.ville, etablissement.telephone && `${t("Tél.")} ${etablissement.telephone}`,
    siteAffiche(etablissement.site_web)].filter(Boolean).join(" · ")].filter(Boolean)
  doc.setFont("helvetica", "italic"); doc.setFontSize(7.5); doc.setTextColor(...GRIS)
  for (const x of info) { doc.text(pdf(x), L / 2, y, { align: "center" }); y += 3.4 }
  doc.setTextColor(...NOIR)
  return y
}

/**
 * doc = { etablissement, logo, titre, campagne: { trimestre, exercice }, sections: [{ titre?, lignes: [{ libelle, ...valeurs }] }],
 *         colonne: libellé de la première colonne, pied: { gauche: [texte], chef, signature, cachet }, observations, nom }
 */
export async function ficheStatistiquePdf(f) {
  const [{ jsPDF }, module] = await Promise.all([import("jspdf"), import("jspdf-autotable")])
  const autoTable = module.default || module.autoTable
  const doc = new jsPDF({ orientation: "landscape", unit: "mm", format: "a4" })
  let y = entete(doc, f.etablissement, f.logo) + 1
  doc.setDrawColor(...NOIR); doc.setLineWidth(0.4); doc.line(M, y, L - M, y)
  doc.setFont("helvetica", "bold"); doc.setFontSize(12); doc.text(pdf(f.titre), L / 2, y + 5.5, { align: "center" })
  doc.setFontSize(9)
  doc.text(pdf(`${t("ANNÉE SCOLAIRE : ")}${f.campagne.exercice}`), M, y + 11)
  doc.text(pdf(`${t("TRIMESTRE N° : ")}${f.campagne.trimestre}`), L - M, y + 11, { align: "right" })
  y += 14
  const th = (texte, o = {}) => ({ content: pdf(texte), styles: { halign: "center", valign: "middle", fontStyle: "bold", ...o } })
  const head = [
    [th(f.colonne, { minCellWidth: 36 }, ), th(t("TAUX DE COUVERTURE DES PROGRAMMES PAR RAPPORT À L'ANNÉE — NOMBRE DE LEÇONS")), th(t("TAUX DE COUVERTURE DES HEURES D'ENSEIGNEMENT PAR RAPPORT À L'ANNÉE — NOMBRE D'HEURES")), th(t("TAUX D'ASSIDUITÉ"))],
    [th(t("Prévues")), th(t("Faites en présentiel")), th(t("Digitalisées faites")), th("%"), th(t("Dues")), th(t("Faites")), th("%"), th(t("Enseignants")), th(t("Élèves"))],
    Array.from({ length: 7 }, () => [th(t("Théo")), th(t("Prat"))]).flat(),
  ]
  head[0][0].rowSpan = 3; head[0][1].colSpan = 8; head[0][2].colSpan = 6; head[0][3].colSpan = 2
  for (let k = 0; k < 7; k++) head[1][k].colSpan = 2
  head[1][7].rowSpan = 2; head[1][8].rowSpan = 2
  const body = []
  const toutes = []
  for (const s of f.sections) {
    if (s.titre) body.push([{ content: pdf(s.titre), colSpan: 17, styles: { fontStyle: "bold", fillColor: [248, 249, 250] } }])
    for (const l of s.lignes) { body.push([pdf(l.libelle), ...valeursLigne(l).map(pdf)]); toutes.push(l) }
    if (f.sections.length > 1 && s.lignes.length > 1)
      body.push([{ content: pdf(t("Sous-total")), styles: { fontStyle: "bold" } }, ...valeursLigne(totaliser(s.lignes), true).map((v) => ({ content: pdf(v), styles: { fontStyle: "bold" } }))])
  }
  body.push([{ content: pdf(t("TOTAL GÉN.")), styles: { fontStyle: "bold" } }, ...valeursLigne(totaliser(toutes), true).map((v) => ({ content: pdf(v), styles: { fontStyle: "bold" } }))])
  autoTable(doc, { startY: y, head, body, theme: "grid", margin: { left: M, right: M, bottom: 30 },
    styles: { font: "helvetica", fontSize: 7, cellPadding: 1, lineColor: BORDURE, lineWidth: 0.2, textColor: NOIR, halign: "center", valign: "middle" },
    headStyles: { fillColor: FOND, textColor: NOIR, fontSize: 6.5 }, columnStyles: { 0: { halign: "left", cellWidth: 44 } } })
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

/** Classeur Excel : une ligne par ligne de la fiche, avec les taux calculés. */
export async function ficheStatistiqueExcel(f) {
  const entetes = [f.colonne, t("Section"), t("Leçons prévues (théo)"), t("Leçons prévues (prat)"), t("Faites en présentiel (théo)"), t("Faites en présentiel (prat)"),
    t("Digitalisées faites (théo)"), t("Digitalisées faites (prat)"), t("% leçons (théo)"), t("% leçons (prat)"), t("Heures dues (théo)"), t("Heures dues (prat)"),
    t("Heures faites (théo)"), t("Heures faites (prat)"), t("% heures (théo)"), t("% heures (prat)"), t("Assiduité enseignants"), t("Assiduité élèves")]
  const lignes = []
  const toutes = []
  for (const s of f.sections) for (const l of s.lignes) { lignes.push([l.libelle, s.titre || "", ...valeursLigne(l)]); toutes.push(l) }
  lignes.push([t("TOTAL GÉN."), "", ...valeursLigne(totaliser(toutes), true)])
  await telechargerClasseur([{ titre: t("Fiche statistique"), intitule: `${f.titre} — ${t("Trimestre {v0}", { v0: f.campagne.trimestre })} · ${f.campagne.exercice}`, entetes, lignes }],
    nomDeFichier(f.nom))
}
