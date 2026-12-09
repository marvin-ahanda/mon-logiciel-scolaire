// Publication des notes et relevés de l'enseignant : symboles des matières, colonnes, police ajustée à la largeur A4.
import { describe, expect, it, vi } from "vitest"
vi.stubGlobal("navigator", { languages: ["fr-FR"] })
vi.mock("../supabase.js", () => ({ supabase: {}, rpc: vi.fn(), toutCharger: vi.fn(), verifier: (x) => x }))
const { ajusterColonnes, colonnesReleve, creerPublicationNotesPdf, creerRelevesPdf, symboleMatiere } = await import("./documentsNotesPdf.js")

describe("symboleMatiere", () => {
  it("garde le code alphabétique de la matière, en majuscules", () => {
    expect(symboleMatiere("Maths", "Mathématiques")).toBe("MATHS")
    expect(symboleMatiere("ANG", "Anglais")).toBe("ANG")
  })
  it("abrège le libellé quand le code est absent ou numérique", () => {
    expect(symboleMatiere("", "Éducation physique et sportive")).toBe("EPS")
    expect(symboleMatiere("12", "Histoire-Géographie")).toBe("HG")
    expect(symboleMatiere(null, "Français")).toBe("FRANC")
  })
})

describe("colonnesReleve", () => {
  it("intercale une colonne de trimestre après ses séquences", () => {
    expect(colonnesReleve([]).map((c) => c.titre)).toEqual(["ES1", "ES2", "TRI1", "ES3", "ES4", "TRI2", "ES5", "ES6", "TRI3"])
    const seq = [{ numero: 3, trimestre: 2 }, { numero: 1, trimestre: 1 }, { numero: 2, trimestre: 1 }]
    expect(colonnesReleve(seq).map((c) => c.titre)).toEqual(["ES1", "ES2", "TRI1", "ES3", "TRI2"])
  })
})

describe("ajusterColonnes", () => {
  const mesurer = (texte, taille) => String(texte).length * taille * 0.2   // mesure approchée : proportionnelle à la police
  it("garde la police maximale quand tout tient", () => {
    expect(ajusterColonnes(mesurer, ["DUPONT Jean"], ["MATHS", "ANG"], 186).taille).toBe(9)
  })
  it("réduit la police pour faire tenir de nombreuses matières, sans descendre sous 5,5 pt", () => {
    const symboles = Array.from({ length: 18 }, (_, i) => `MAT${i}X`)
    const r = ajusterColonnes(mesurer, ["NGUEMA MBALLA Marie-Claire"], symboles, 186)
    expect(r.taille).toBeLessThan(9)
    expect(r.taille).toBeGreaterThanOrEqual(5.5)
    expect(r.largeurNom + symboles.length * r.largeurNote).toBeLessThanOrEqual(186 + 1e-9)
  })
})

const etablissement = { nom: "Collège Exemple", ville: "Yaoundé", entete_pays: "RÉPUBLIQUE DU CAMEROUN", entete_pays_en: "REPUBLIC OF CAMEROON" }
const base = { etablissement, logo: null, exercice: { libelle: "2026-2027" }, classe: { libelle: "4e A" }, professeurPrincipal: "ESSOMBA Paul" }
const eleves = Array.from({ length: 70 }, (_, i) => ({ nom: `ELEVE${i} Prénom`, matricule: `X${i}`, sexe: i % 2 ? "F" : "M" }))

describe("documents PDF", () => {
  it("publication : toutes les matières tiennent dans la largeur de la page", async () => {
    const matieres = Array.from({ length: 16 }, (_, i) => ({ symbole: `MAT${i}`, libelle: `Matière ${i}` }))
    const doc = await creerPublicationNotesPdf({ ...base, periode: { libelle: "Séquence 1" }, matieres,
      eleves: eleves.map((e) => ({ nom: e.nom, notes: matieres.map((_, j) => (j % 5 ? 12.5 : null)) })) })
    const table = doc.lastAutoTable
    const largeur = table.columns.reduce((s, c) => s + c.width, 0)
    const utile = doc.internal.pageSize.getWidth() - 24
    expect(largeur).toBeLessThanOrEqual(utile + 0.01)
  })
  it("publication : reste en portrait avec une douzaine de matières", async () => {
    const matieres = Array.from({ length: 12 }, (_, i) => ({ symbole: ["MATHS", "FRANC", "ANG", "HG", "SVT", "PCT", "EPS", "ECM", "INFO", "ESP", "ALL", "LCN"][i], libelle: `Matière ${i}` }))
    const doc = await creerPublicationNotesPdf({ ...base, periode: { libelle: "Séquence 1" }, matieres,
      eleves: eleves.map((e) => ({ nom: e.nom, notes: matieres.map(() => 14.25) })) })
    expect(doc.internal.pageSize.getWidth()).toBeCloseTo(210, 0)
  })
  it("relevé : une page au moins par matière, cases vides", async () => {
    const doc = await creerRelevesPdf({ ...base, sequences: [], eleves,
      releves: [{ matiere: "Mathématiques", coefficient: 4, enseignant: "MBARGA Luc" }, { matiere: "Anglais", coefficient: 3, enseignant: "" }] })
    expect(doc.getNumberOfPages()).toBeGreaterThanOrEqual(2)
    expect(doc.lastAutoTable.columns).toHaveLength(13)
  })
})
