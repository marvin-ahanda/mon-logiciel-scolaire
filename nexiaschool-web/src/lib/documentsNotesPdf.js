// Documents de classe au format A4 (jsPDF, chargé à la demande) : publication des notes à afficher en classe, et relevés de
// notes de l'enseignant (une page par matière, cases vides à remplir à la main). En-tête officiel identique à celui du bulletin.
import { enteteOfficielPdf, textePdf as pdf } from "./bulletinPdf.js"
import { date, note } from "./format.js"
import { t } from "../i18n.jsx"

const MARGE = 12, UTILE = 210 - 2 * MARGE
// dimensions de la page courante (portrait ou paysage)
const dims = (doc) => { const L = doc.internal.pageSize.getWidth(), H = doc.internal.pageSize.getHeight(); return { L, H, U: L - 2 * MARGE } }
const NOIR = [33, 37, 41], GRIS = [108, 117, 125], BORDURE = [120, 126, 133], ENTETE = [233, 236, 239]
const TAILLE_MAX = 9, TAILLE_MIN = 5.5           // police du tableau : réduite jusqu'à ce que toutes les matières tiennent
const MOTS_VIDES = new Set(["de", "des", "du", "la", "le", "les", "et", "a", "au", "aux", "en", "d", "l"])
const sansAccents = (s) => String(s || "").normalize("NFD").replace(/[̀-ͯ]/g, "")

/**
 * Symbole d'une matière pour une colonne étroite : son code s'il contient des lettres (« MATHS », « ANG »), sinon une
 * abréviation du libellé : initiales pour plusieurs mots (« Éducation physique et sportive » → « EPS »), 5 lettres sinon.
 */
export function symboleMatiere(code, libelle) {
  const c = String(code || "").trim()
  if (/[a-zà-ÿ]/i.test(c)) return c.toUpperCase()
  const mots = sansAccents(libelle).toUpperCase().split(/[^A-Z0-9]+/).filter((m) => m && !MOTS_VIDES.has(m.toLowerCase()))
  if (!mots.length) return c || "?"
  return mots.length > 1 ? mots.map((m) => m[0]).join("").slice(0, 6) : mots[0].slice(0, 5)
}

async function nouveauDocument(titre, sujet, auteur, orientation = "portrait") {
  const [{ jsPDF }, module] = await Promise.all([import("jspdf"), import("jspdf-autotable")])
  const doc = new jsPDF({ unit: "mm", format: "a4", orientation, compress: true })
  doc.setProperties({ title: titre, subject: sujet, author: auteur || "", creator: "NexIA School" })
  return { doc, autoTable: module.autoTable || module.default }
}

/** Titre centré encadré, puis lignes « Libellé : valeur » sur deux colonnes ; renvoie l'ordonnée suivante. */
function titreEtInfos(doc, y, titre, infos) {
  const { L: LARGEUR, U: UTILE } = dims(doc)
  doc.setTextColor(...NOIR); doc.setFont("helvetica", "bold"); doc.setFontSize(12)
  doc.text(pdf(titre), LARGEUR / 2, y + 4, { align: "center" })
  const l = doc.getTextWidth(pdf(titre))
  doc.setLineWidth(0.3); doc.line(LARGEUR / 2 - l / 2, y + 5.2, LARGEUR / 2 + l / 2, y + 5.2)
  y += 10
  doc.setFontSize(8.5)
  const colonnes = [MARGE, MARGE + UTILE / 2 + 4]
  for (let i = 0; i < infos.length; i += 2) {
    for (let j = 0; j < 2 && i + j < infos.length; j++) {
      const [lib, val] = infos[i + j], x = colonnes[j]
      doc.setFont("helvetica", "normal"); doc.text(pdf(`${lib} : `), x, y)
      const dx = doc.getTextWidth(pdf(`${lib} : `))
      if (val) { doc.setFont("helvetica", "bold"); doc.text(doc.splitTextToSize(pdf(val), UTILE / 2 - 6 - dx)[0], x + dx, y) }
      else { doc.setDrawColor(...GRIS); doc.setLineDashPattern([0.4, 0.8], 0); doc.line(x + dx, y + 0.6, x + UTILE / 2 - 8, y + 0.6); doc.setLineDashPattern([], 0) }
    }
    y += 5
  }
  doc.setDrawColor(0)
  return y
}

/** Pied de page sur toutes les pages : établissement, date d'édition, « Page n sur N ». */
function piedDePage(doc, etablissement) {
  const { L: LARGEUR, H: HAUTEUR } = dims(doc)
  const n = doc.getNumberOfPages()
  for (let i = 1; i <= n; i++) {
    doc.setPage(i); doc.setFont("helvetica", "normal"); doc.setFontSize(7); doc.setTextColor(...GRIS)
    doc.text(pdf(`${etablissement?.nom || ""} · ${t("Édité le {v0}", { v0: date(new Date().toISOString().slice(0, 10)) })}`), MARGE, HAUTEUR - 7)
    doc.text(pdf(t("Page {v0} sur {v1}", { v0: i, v1: n })), LARGEUR - MARGE, HAUTEUR - 7, { align: "right" })
  }
  doc.setTextColor(...NOIR)
}

/**
 * Plus grande taille de police (de 9 à 5,5 pt) à laquelle la colonne des noms et toutes les colonnes de notes tiennent
 * sur la largeur utile de la page. Renvoie { taille, largeurNom, largeurNote, padding, tient } (tient = faux : la page est trop étroite).
 */
export function ajusterColonnes(mesurer, noms, symboles, largeurUtile = UTILE, exemple = "20,00") {
  for (let taille = TAILLE_MAX; taille >= TAILLE_MIN; taille -= 0.25) {
    const padding = taille >= 7 ? 1.2 : 0.8
    const largeurNote = Math.max(mesurer(exemple, taille, false), ...symboles.map((s) => mesurer(s, taille, true))) + 2 * padding
    const nom = Math.min(Math.max(0, ...noms.map((n) => mesurer(n, taille, false))) + 2 * padding, 75)
    const tient = Math.max(28, nom) + symboles.length * largeurNote <= largeurUtile
    if (tient || taille - 0.25 < TAILLE_MIN)
      return { taille, largeurNote, largeurNom: Math.max(28, Math.min(nom, largeurUtile - symboles.length * largeurNote)), padding, tient }
  }
}

const mesureur = (doc) => (texte, taille, gras) => { doc.setFont("helvetica", gras ? "bold" : "normal"); doc.setFontSize(taille); return doc.getTextWidth(pdf(texte)) }

/**
 * Publication des notes d'une classe pour une période (affichage en classe, réclamations avant les bulletins).
 * c : { etablissement, logo, exercice, classe, professeurPrincipal, periode, matieres: [{ symbole, libelle }], eleves: [{ nom, notes: [n|null] }] }
 */
export async function creerPublicationNotesPdf(c) {
  const titre = t("Publication des notes — {v0} — {v1}", { v0: c.classe.libelle, v1: c.periode.libelle })
  const symboles = c.matieres.map((m) => m.symbole), noms = c.eleves.map((e) => e.nom)
  // portrait, police réduite jusqu'à 5,5 pt ; si les matières ne tiennent toujours pas, la page passe en paysage
  let { doc, autoTable } = await nouveauDocument(titre, titre, c.etablissement?.nom)
  let mise = ajusterColonnes(mesureur(doc), noms, symboles)
  if (!mise.tient) {
    ({ doc, autoTable } = await nouveauDocument(titre, titre, c.etablissement?.nom, "landscape"))
    mise = ajusterColonnes(mesureur(doc), noms, symboles, dims(doc).U)
  }
  const { taille, largeurNom, largeurNote, padding } = mise
  const { H: HAUTEUR, U: UTILE } = dims(doc)
  let y = enteteOfficielPdf(doc, { etablissement: c.etablissement, logo: c.logo }, MARGE - 2, 1) + 3
  y = titreEtInfos(doc, y, t("PUBLICATION DES NOTES"), [
    [t("Classe"), c.classe.libelle], [t("Année scolaire"), c.exercice?.libelle],
    [t("Période"), c.periode.libelle], [t("Professeur principal"), c.professeurPrincipal],
  ])
  autoTable(doc, {
    startY: y + 1, margin: { left: MARGE, right: MARGE, bottom: 14 }, theme: "grid",
    styles: { font: "helvetica", fontSize: taille, cellPadding: { top: padding * 0.8, bottom: padding * 0.8, left: padding, right: padding }, textColor: NOIR, lineColor: BORDURE, lineWidth: 0.15, valign: "middle", overflow: "linebreak" },
    headStyles: { fillColor: ENTETE, textColor: NOIR, fontStyle: "bold", halign: "center" },
    head: [[t("Noms et prénoms"), ...symboles]],
    body: c.eleves.map((e) => [pdf(e.nom), ...e.notes.map((n) => (n === null || n === undefined ? "" : pdf(note(n))))]),
    columnStyles: { 0: { cellWidth: largeurNom, halign: "left" }, ...Object.fromEntries(symboles.map((_, i) => [i + 1, { cellWidth: largeurNote, halign: "center" }])) },
    alternateRowStyles: { fillColor: [248, 249, 250] },
    didParseCell: (x) => { if (x.section === "head" && x.column.index === 0) x.cell.styles.halign = "left" },
  })
  y = doc.lastAutoTable.finalY + 4
  const legende = c.matieres.map((m) => `${m.symbole} : ${m.libelle}`).join(" · ")
  const remarque = t("Cases vides : matière non évaluée. Toute erreur constatée doit être signalée à l'administration pour correction avant l'édition des bulletins.")
  doc.setFont("helvetica", "normal"); doc.setFontSize(7); doc.setTextColor(...GRIS)
  const lignes = [...doc.splitTextToSize(pdf(legende), UTILE), ...doc.splitTextToSize(pdf(remarque), UTILE)]
  if (y + lignes.length * 3 > HAUTEUR - 14) { doc.addPage(); y = MARGE }
  doc.text(lignes, MARGE, y)
  piedDePage(doc, c.etablissement)
  return doc
}

const sequencesReleve = (sequences) => (sequences?.length ? sequences : [1, 2, 3, 4, 5, 6].map((n) => ({ numero: n, trimestre: Math.ceil(n / 2) })))
  .slice().sort((a, b) => a.numero - b.numero)

/** Colonnes du relevé : ES1 ES2 TRI1 ES3 ES4 TRI2 ES5 ES6 TRI3, d'après les séquences de l'exercice (6 par défaut). */
export function colonnesReleve(sequences) {
  const seq = sequencesReleve(sequences), colonnes = []
  for (const tri of [1, 2, 3]) {
    const s = seq.filter((x) => x.trimestre === tri)
    colonnes.push(...s.map((x) => ({ titre: `ES${x.numero}` })))
    if (s.length) colonnes.push({ titre: `TRI${tri}`, trimestre: true })
  }
  return colonnes
}

/**
 * Relevés de notes de l'enseignant : une page (ou plus) par matière, cases ES1…ES6 et TRI1…TRI3 vides.
 * c : { etablissement, logo, exercice, classe, professeurPrincipal, sequences: [{ numero, trimestre }],
 *       releves: [{ matiere, coefficient, enseignant }], eleves: [{ matricule, sexe, nom }] }
 */
export async function creerRelevesPdf(c) {
  const titre = t("Relevés de notes — {v0}", { v0: c.classe.libelle })
  const { doc, autoTable } = await nouveauDocument(titre, titre, c.etablissement?.nom)
  const seq = sequencesReleve(c.sequences), colonnes = colonnesReleve(c.sequences)
  const { U: UTILE } = dims(doc)
  c.releves.forEach((r, k) => {
    if (k) doc.addPage()
    let y = enteteOfficielPdf(doc, { etablissement: c.etablissement, logo: c.logo }, MARGE - 2, 0.92) + 2
    y = titreEtInfos(doc, y, t("RELEVÉ DE NOTES DE L'ENSEIGNANT"), [
      [t("Classe"), c.classe.libelle], [t("Année scolaire"), c.exercice?.libelle],
      [t("Matière"), r.matiere], [t("Coefficient"), r.coefficient ? String(r.coefficient).replace(".", ",") : ""],
      [t("Nom de l'enseignant"), r.enseignant], [t("Professeur principal"), c.professeurPrincipal],
    ])
    // compétences visées par séquence : lignes pointillées à remplir par l'enseignant
    doc.setFontSize(7.5)
    const comp = seq.map((x) => `${t("Compétences")} ES${x.numero}`)
    for (let i = 0; i < comp.length; i += 2) {
      for (let j = 0; j < 2 && i + j < comp.length; j++) {
        const x = MARGE + j * (UTILE / 2 + 4)
        doc.setFont("helvetica", "normal"); doc.text(pdf(`${comp[i + j]} :`), x, y)
        const dx = doc.getTextWidth(pdf(`${comp[i + j]} :`)) + 1
        doc.setDrawColor(...GRIS); doc.setLineDashPattern([0.4, 0.8], 0); doc.line(x + dx, y + 0.6, x + UTILE / 2 - 8, y + 0.6); doc.setLineDashPattern([], 0)
      }
      y += 4.6
    }
    doc.setDrawColor(0)
    const largeurCase = 9.2
    autoTable(doc, {
      startY: y + 1, margin: { left: MARGE, right: MARGE, bottom: 14, top: MARGE }, theme: "grid",
      styles: { font: "helvetica", fontSize: 7.6, cellPadding: { top: 1.35, bottom: 1.35, left: 1, right: 1 }, textColor: NOIR, lineColor: BORDURE, lineWidth: 0.15, valign: "middle", overflow: "ellipsize" },
      headStyles: { fillColor: ENTETE, textColor: NOIR, fontStyle: "bold", halign: "center", fontSize: 7.2 },
      head: [[t("N°"), t("Matricule"), t("Sexe"), t("Noms et prénoms"), ...colonnes.map((x) => x.titre)]],
      body: c.eleves.map((e, i) => [String(i + 1), pdf(e.matricule), e.sexe || "", pdf(e.nom), ...colonnes.map(() => "")]),
      columnStyles: { 0: { cellWidth: 7, halign: "center" }, 1: { cellWidth: 20 }, 2: { cellWidth: 8, halign: "center" }, 3: { cellWidth: "auto" },
        ...Object.fromEntries(colonnes.map((x, i) => [i + 4, { cellWidth: largeurCase, fillColor: x.trimestre ? [246, 247, 248] : false }])) },
      showHead: "everyPage",
    })
  })
  piedDePage(doc, c.etablissement)
  return doc
}

/** Téléchargement du PDF. */
export const enregistrerPdf = (doc, nomFichier) => doc.save(`${nomFichier}.pdf`)

/**
 * Impression du PDF lui-même (même mise en page que le fichier, sans en-têtes ni pieds ajoutés par le navigateur) :
 * cadre caché puis boîte d'impression ; si le navigateur ne sait pas imprimer un PDF intégré (téléphones), il l'ouvre.
 */
export function imprimerPdf(doc) {
  const url = URL.createObjectURL(doc.output("blob"))
  const cadre = document.createElement("iframe")
  cadre.style.cssText = "position:fixed;right:0;bottom:0;width:0;height:0;border:0"
  cadre.src = url
  cadre.onload = () => {
    try { cadre.contentWindow.focus(); cadre.contentWindow.print() } catch { window.open(url, "_blank", "noopener") }
    setTimeout(() => { cadre.remove(); URL.revokeObjectURL(url) }, 60000)
  }
  document.body.appendChild(cadre)
}
