// Rapport PDF et classeur Excel des statistiques de réussite par sexe, âge et sexe × âge (données déjà agrégées et
// masquées par le serveur : aucun nom, aucune date de naissance, aucune note individuelle).
import { charger, pdf, sortir, NOIR, GRIS, BORDURE } from "./financePdf.js"
import { telechargerClasseur } from "./excel.js"
import { lignesQualite, tableauxExport } from "./statistiquesSexeAge.js"
import { locale, t } from "../i18n.jsx"

/** En-tête commun aux deux formats : [libellé, valeur]. */
export function enteteRapport({ portee, exercice, periode, filtres, dateReference, seuil, etablissements }) {
  return [
    [t("Établissement ou circonscription"), portee],
    [t("Année scolaire"), exercice],
    [t("Période"), periode],
    ...(filtres ? [[t("Filtres"), filtres]] : []),
    [t("Âge calculé au"), dateReference],
    [t("Seuil de confidentialité"), t("détails masqués pour moins de {v0} élève(s) évalué(s)", { v0: seuil })],
    ...(etablissements ? [[t("Établissements"), etablissements]] : []),
    [t("Généré le"), new Date().toLocaleString(locale(), { dateStyle: "long", timeStyle: "short" })],
  ]
}

const LIMITES = () => [
  t("Taux de réussite = élèves admis du groupe / élèves du groupe ayant un résultat valide × 100. Un élève sans résultat valide n'est jamais compté comme un échec."),
  t("Les écarts entre groupes sont descriptifs : ils ne prouvent pas une différence causée par le sexe ou l'âge."),
  t("Les agrégats additionnent les élèves (admis et évalués) ; ils ne font jamais la moyenne de taux."),
]

export async function rapportPdf({ titre, entete, vue, qualite, ecart }, { imprimer = false } = {}) {
  const { jsPDF, autoTable } = await charger()
  const doc = new jsPDF({ orientation: "landscape", unit: "mm", format: "a4" })
  const M = 12
  doc.setFont("helvetica", "bold"); doc.setFontSize(13); doc.setTextColor(...NOIR)
  doc.text(pdf(titre), M, M + 4)
  autoTable(doc, {
    startY: M + 8, margin: { left: M, right: M }, theme: "plain",
    body: entete.map(([a, b]) => [pdf(a), pdf(b)]),
    styles: { font: "helvetica", fontSize: 8.5, cellPadding: 0.9, textColor: NOIR }, columnStyles: { 0: { cellWidth: 55, textColor: GRIS } },
  })
  let y = doc.lastAutoTable.finalY + 3
  if (ecart) { doc.setFont("helvetica", "normal"); doc.setFontSize(9); doc.text(pdf(ecart), M, y + 2); y += 6 }
  for (const tab of tableauxExport(vue)) {
    if (!tab.lignes.length) continue
    autoTable(doc, {
      startY: y, margin: { left: M, right: M }, theme: "grid",
      head: [[{ content: pdf(tab.titre), colSpan: tab.entetes.length, styles: { halign: "left", fillColor: [248, 249, 250] } }], tab.entetes.map(pdf)],
      body: tab.lignes.map((l) => l.map((v) => pdf(v))),
      styles: { font: "helvetica", fontSize: 7.5, cellPadding: 1.1, textColor: NOIR, lineColor: BORDURE, lineWidth: 0.2 },
      headStyles: { fillColor: [233, 236, 239], textColor: NOIR, fontStyle: "bold" },
      columnStyles: Object.fromEntries(tab.entetes.map((_, k) => [k, { halign: k === 0 ? "left" : "right" }])),
    })
    y = doc.lastAutoTable.finalY + 4
  }
  autoTable(doc, {
    startY: y, margin: { left: M, right: M }, theme: "grid", head: [[pdf(t("Qualité des données")), pdf(t("Élèves"))]],
    body: lignesQualite(qualite).map(([a, b]) => [pdf(a), pdf(b)]),
    styles: { font: "helvetica", fontSize: 7.5, cellPadding: 1.1, textColor: NOIR, lineColor: BORDURE, lineWidth: 0.2 },
    headStyles: { fillColor: [233, 236, 239], textColor: NOIR, fontStyle: "bold" }, tableWidth: 110, columnStyles: { 1: { halign: "right" } },
  })
  y = doc.lastAutoTable.finalY + 4
  doc.setFontSize(7.5); doc.setTextColor(...GRIS)
  for (const l of LIMITES()) { const lignes = doc.splitTextToSize(pdf(l), doc.internal.pageSize.getWidth() - 2 * M); if (y > 195) { doc.addPage(); y = M } doc.text(lignes, M, y); y += lignes.length * 3.4 + 1 }
  sortir(doc, `statistiques-sexe-age-${new Date().toISOString().slice(0, 10)}`, imprimer, null)
}

export async function rapportExcel({ titre, entete, vue, qualite }) {
  const feuilles = [
    { titre: t("Rapport"), intitule: titre, entetes: [t("Élément"), t("Valeur")], lignes: [...entete, ...LIMITES().map((l) => [t("Note"), l])] },
    ...tableauxExport(vue).map((tab) => ({ titre: tab.titre, intitule: `${titre} — ${tab.titre}`, entetes: tab.entetes, lignes: tab.lignes })),
    { titre: t("Qualité des données"), intitule: t("Qualité des données"), entetes: [t("Indicateur"), t("Élèves")], lignes: lignesQualite(qualite) },
  ]
  await telechargerClasseur(feuilles, "statistiques-sexe-age")
}
