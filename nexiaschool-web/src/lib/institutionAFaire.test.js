import { describe, expect, it } from "vitest"
import { aFaireDepartement, campagneBloquante, notificationsAOuvrir, regrouperNotifications } from "./institution.js"

const etab = (statut, autres = {}) => ({ rattachement: "verifie", statut, en_retard: false, ...autres })
const p = { exercice: "2026-2027", periode: "t1" }
const synth = (fiche, autres = {}) => ({ exercice: "2026-2027", periode: "t1", type: "pedagogique", ouvert: true, fiche, ...autres })

describe("encadré « À faire maintenant » (DDES)", () => {
  it("tout est à jour : aucune tâche", () => {
    expect(aFaireDepartement({ etablissements: [etab("examinee")] }, [synth({ id: "s", statut: "publiee" })], p)).toEqual([])
  })
  it("respecte l'ordre : confirmer, examiner, retards, synthèse", () => {
    const d = { etablissements: [etab("non_publiee", { en_retard: true }), etab("publiee"), etab("corrigee"), etab("non_publiee", { rattachement: "declare" })] }
    const r = aFaireDepartement(d, [synth(null)], p)
    expect(r.map((x) => [x.cle, x.n])).toEqual([["confirmer", 1], ["examiner", 2], ["retards", 1], ["synthese", 1]])
    expect(r[1].lien).toBe("/institution/fiches?statut=a_examiner")
  })
  it("un établissement non confirmé n'est compté ni à examiner ni en retard", () => {
    const r = aFaireDepartement({ etablissements: [etab("publiee", { rattachement: "declare" }), etab("non_publiee", { rattachement: "declare", en_retard: true })] }, [], p)
    expect(r.map((x) => x.cle)).toEqual(["confirmer"])
  })
  it("synthèse : seulement si la campagne de la période est ouverte et la synthèse pas encore envoyée", () => {
    expect(aFaireDepartement({ etablissements: [] }, [synth({ id: "s1", statut: "brouillon" })], p)[0]).toEqual({ cle: "synthese", n: 1, lien: "/institution/synthese/s1" })
    expect(aFaireDepartement({ etablissements: [] }, [synth({ id: "s1", statut: "correction_demandee" })], p)).toHaveLength(1)
    expect(aFaireDepartement({ etablissements: [] }, [synth(null, { ouvert: false })], p)).toEqual([])
    expect(aFaireDepartement({ etablissements: [] }, [synth(null, { periode: "t2" })], p)).toEqual([])
    expect(aFaireDepartement({ etablissements: [] }, [synth(null, { type: "regionale" })], p)).toEqual([])
  })
})

describe("publication bloquée d'avance", () => {
  const fermee = { id: "n", ouvert: false, type: "pedagogique", nationale: true }
  const locale = { id: "l", ouvert: true, nationale: false, exercice: "2026-2027", periode: "t1", type: "pedagogique" }
  const synthese = (version, campagne = fermee) => ({ niveau: "departement", exercice: "2026-2027", periode: "t1", version, campagne })
  it("campagne ouverte : rien ne bloque", () => {
    expect(campagneBloquante(synthese(0, { ...fermee, ouvert: true }), [])).toBeNull()
  })
  it("campagne fermée sans campagne locale : bloque", () => {
    expect(campagneBloquante(synthese(0), [fermee])).toBe(fermee)
  })
  it("synthèse jamais publiée et campagne locale ouverte : sera rattachée, ne bloque pas", () => {
    expect(campagneBloquante(synthese(0), [fermee, locale])).toBeNull()
  })
  it("synthèse déjà publiée : garde sa campagne, bloque", () => {
    expect(campagneBloquante(synthese(1), [fermee, locale])).toBe(fermee)
  })
  it("autre période ou autre type : ne remplace pas", () => {
    expect(campagneBloquante(synthese(0), [{ ...locale, periode: "t2" }])).toBe(fermee)
    expect(campagneBloquante(synthese(0), [{ ...locale, type: "regionale" }])).toBe(fermee)
  })
})

describe("notifications en double", () => {
  const n = (id, autres = {}) => ({ id, type: "examen", objet_id: "f1", titre: "Fiche examinée", corps: "", cree_le: `2026-12-0${id}T10:00:00Z`, lu: true, ...autres })
  it("regroupe les notifications identiques et garde la plus récente", () => {
    const r = regrouperNotifications([n(3), n(1, { lu: false }), n(2, { objet_id: "f2" })])
    expect(r.map((x) => [x.id, x.fois, x.lu])).toEqual([[3, 2, false], [2, 1, true]])
    expect(r[0].cree_le).toBe("2026-12-03T10:00:00Z")
  })
  it("ne regroupe pas des textes différents", () => {
    expect(regrouperNotifications([n(1), n(2, { corps: "Transmise après l'échéance du 04/12/2026." })])).toHaveLength(2)
  })
  it("compte les notifications à ouvrir comme la liste les affiche", () => {
    const liste = [n(4, { lu: false }), n(3, { lu: false }), n(2, { lu: false, type: "commentaire" }), n(1, { lu: false, type: "correction" }), n(5, { type: "relance" })]
    expect(notificationsAOuvrir(liste)).toBe(3)
    expect(regrouperNotifications(liste)[0].nonLus).toEqual([4, 3])
    // la ligne « examen » ouverte : ses deux notifications sont lues, il en reste 2 à ouvrir
    expect(notificationsAOuvrir(liste.map((x) => (x.type === "examen" ? { ...x, lu: true } : x)))).toBe(2)
    expect(notificationsAOuvrir(liste.map((x) => ({ ...x, lu: true })))).toBe(0)
  })
})
