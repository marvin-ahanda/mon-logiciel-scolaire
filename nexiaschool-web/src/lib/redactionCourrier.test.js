import { describe, expect, it } from "vitest"
import { essentielSuffisant, paragraphes, phrase, rediger, redigerLettre, sensCourrier } from "./redactionCourrier.js"

describe("rédaction assistée d'un courrier", () => {
  it("met en forme l'essentiel sans rien inventer", () => {
    expect(phrase("  transmettre les fiches  ")).toBe("Transmettre les fiches.")
    expect(phrase("Est-ce possible ?")).toBe("Est-ce possible ?")
    expect(paragraphes("réunion des chefs d'établissement\nsalle des actes\n\n- apporter les fiches\n- être à l'heure"))
      .toEqual(["Réunion des chefs d'établissement. Salle des actes.", "– Apporter les fiches.\n– Être à l'heure."])
    expect(paragraphes("rentrée effective\n- 2 postes vacants")).toEqual(["Rentrée effective.", "– 2 postes vacants."])
    expect(essentielSuffisant("ok")).toBe(false)
    expect(essentielSuffisant("fiches en retard")).toBe(true)
  })

  it("sens hiérarchique", () => {
    expect(sensCourrier("ddes", "dres")).toBe("ascendant")
    expect(sensCourrier("etablissement", "ddes")).toBe("ascendant")
    expect(sensCourrier("etablissement", "dres")).toBe("ascendant")
    expect(sensCourrier("dres", "ddes")).toBe("descendant")
    expect(sensCourrier("ddes", "etablissement")).toBe("descendant")
  })

  it("DDES → établissements : convocation complète avec échéance et formule", () => {
    const x = rediger({ expediteur: "ddes", destinataire: "etablissement", type: "convocation", objet: "Réunion de rentrée.",
      essentiel: "lundi 10h salle des actes", date_limite: "2026-12-20", signature: ["Délégation départementale du Mfoundi"] })
    expect(x.startsWith("Madame, Monsieur le Chef d'établissement,\n\nJ'ai l'honneur de vous convoquer, au sujet de : Réunion de rentrée.")).toBe(true)
    expect(x).toContain("Lundi 10h salle des actes.")
    expect(x).toContain("au plus tard le 20 décembre 2026")
    expect(x).toContain("Je compte sur votre présence effective")
    expect(x).toContain("l'assurance de ma considération distinguée")
    expect(x.endsWith("Délégation départementale du Mfoundi")).toBe(true)
  })

  it("DDES → DRES : formule ascendante", () => {
    const l = redigerLettre({ expediteur: "ddes", destinataire: "dres", type: "compte_rendu", objet: "Rentrée scolaire", essentiel: "rentrée effective dans 42 établissements" })
    expect(l.appel).toBe("Madame, Monsieur le Délégué régional,")
    expect(l.introduction).toContain("J'ai l'honneur de vous rendre compte")
    expect(l.formule).toContain("ma très haute considération")
    expect(l.echeance).toBe("")
  })

  it("école → parents : variables conservées pour le remplacement à l'envoi", () => {
    const x = rediger({ expediteur: "ecole", destinataire: "parents", type: "discipline", objet: "exclusion de 3 jours", essentiel: "retards répétés" })
    expect(x).toContain("Chers parents,")
    expect(x).toContain("votre enfant {eleve}, élève en classe de {classe} : exclusion de 3 jours.")
    expect(x).toContain("nos salutations distinguées")
  })
})
