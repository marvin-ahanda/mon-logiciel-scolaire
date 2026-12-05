// Serveur MCP : une clé « nxd_… » (délégation) ouvre les outils de consultation (api_institution) et les actions (api_institution_actions),
// jamais les outils d'un établissement.
import { afterEach, describe, expect, it } from "vitest"
import { ACTIONS_INSTITUTION, OUTILS_INSTITUTION, remplacerFetch, traiter } from "../../supabase/functions/mcp/index.ts"
import { compterAnomalies, lireValeur, normaliserBrouillon, sourceValeur, tauxLigne } from "./institution.js"

const CLE = "nxd_" + "c".repeat(48)
const appels = []
let reponse = { perimetre: "Délégation départementale — Mfoundi", periode: "T1 2026-2027", nb_fiches_utilisees: 2, lecture_seule: true, donnees: {} }
afterEach(() => { appels.length = 0 })
remplacerFetch(async (url, init) => {
  appels.push({ nom: url.split("/rpc/")[1], corps: JSON.parse(init.body) })
  return new Response(JSON.stringify(reponse), { status: 200 })
})
const requete = (corps, cle = CLE) => new Request("https://exemple.test/mcp", {
  method: "POST", headers: { Authorization: `Bearer ${cle}`, "Content-Type": "application/json" }, body: JSON.stringify(corps) })

describe("MCP des délégations", () => {
  it("propose consultation et actions de délégation, sans outil d'établissement", async () => {
    const r = await (await traiter(requete({ jsonrpc: "2.0", id: 1, method: "tools/list" }))).json()
    const noms = r.result.tools.map((o) => o.name)
    expect(noms).toEqual(OUTILS_INSTITUTION.map((o) => o.name))
    for (const interdit of ["saisir_notes", "enregistrer_paiement", "ajouter_eleve", "importer_donnees"]) expect(noms).not.toContain(interdit)
    const ecriture = r.result.tools.filter((o) => !o.annotations?.readOnlyHint).map((o) => o.name)
    expect(ecriture.sort()).toEqual(["accorder_acces_exceptionnel", "archiver_courrier", "commenter_fiche", "demander_correction", "enregistrer_campagne", "envoyer_courrier",
      "marquer_courrier_lu", "marquer_fiche_examinee", "marquer_notifications_lues", "publier_synthese", "rediger_synthese", "relancer", "repondre_courrier", "retirer_acces_exceptionnel"])
    for (const n of ["envoyer_courrier", "repondre_courrier", "archiver_courrier", "relancer", "commenter_fiche", "demander_correction", "marquer_fiche_examinee",
      "rediger_synthese", "publier_synthese", "enregistrer_campagne", "accorder_acces_exceptionnel", "retirer_acces_exceptionnel"])
      expect(OUTILS_INSTITUTION.find((o) => o.name === n).inputSchema.properties.confirmer.default).toBe(false)
  })
  it("envoie les actions à api_institution_actions, telles quelles", async () => {
    for (const n of ACTIONS_INSTITUTION) expect(OUTILS_INSTITUTION.some((o) => o.name === n)).toBe(true)
    const args = { objet: "Réunion", texte: "Le 10.", destinataires: ["Lycée de Biyem-Assi"] }
    await traiter(requete({ jsonrpc: "2.0", id: 10, method: "tools/call", params: { name: "envoyer_courrier", arguments: args } }))
    expect(appels).toEqual([{ nom: "api_institution_actions", corps: { p_cle: CLE, p_outil: "envoyer_courrier", p_args: args } }])
    appels.length = 0
    await traiter(requete({ jsonrpc: "2.0", id: 12, method: "tools/call", params: { name: "publier_synthese", arguments: { periode: "t1" } } }))
    expect(appels).toEqual([{ nom: "api_institution_actions", corps: { p_cle: CLE, p_outil: "publier_synthese", p_args: { periode: "t1" } } }])
  })
  it("indique dans le contexte si l'accès autorise les actions", async () => {
    reponse = { perimetre: "DDES", lecture_seule: true, donnees: { delegation: "DDES", actions_autorisees: true, role: "titulaire" } }
    const r = await (await traiter(requete({ jsonrpc: "2.0", id: 11, method: "tools/call", params: { name: "contexte", arguments: {} } }))).json()
    expect(appels.map((a) => a.nom)).toEqual(["api_institution", "api_institution_actions"])
    expect(appels[1].corps.p_outil).toBe("droits")
    expect(JSON.parse(r.result.content[0].text)).toMatchObject({ lecture_seule: false, droits: { actions_autorisees: true } })
    reponse = { perimetre: "Délégation départementale — Mfoundi", periode: "T1 2026-2027", nb_fiches_utilisees: 2, lecture_seule: true, donnees: {} }
  })
  it("refuse un outil d'écriture sans rien appeler", async () => {
    const r = await (await traiter(requete({ jsonrpc: "2.0", id: 2, method: "tools/call", params: { name: "saisir_notes", arguments: {} } }))).json()
    expect(r.error.code).toBe(-32602)
    expect(appels).toEqual([])
  })
  it("transmet la clé à api_institution et renvoie période, périmètre et nombre de fiches", async () => {
    const r = await (await traiter(requete({ jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "consolidation", arguments: { periode: "t1" } } }))).json()
    expect(appels).toEqual([{ nom: "api_institution", corps: { p_cle: CLE, p_outil: "consolidation", p_args: { periode: "t1" } } }])
    const texte = JSON.parse(r.result.content[0].text)
    expect(texte).toMatchObject({ periode: "T1 2026-2027", nb_fiches_utilisees: 2, lecture_seule: true })
  })
  it("propose le type de fiches (pédagogiques ou évaluations régionales) et le transmet tel quel", async () => {
    for (const nom of ["tableau_de_bord", "consolidation", "detail_fiche"]) {
      const o = OUTILS_INSTITUTION.find((x) => x.name === nom)
      expect(o.inputSchema.properties.type.enum).toEqual(["pedagogique", "regionale"])
      expect(o.inputSchema.properties.periode).toBeDefined()
    }
    await traiter(requete({ jsonrpc: "2.0", id: 6, method: "tools/call", params: { name: "consolidation", arguments: { periode: "t2", type: "regionale" } } }))
    expect(appels[0].corps.p_args).toEqual({ periode: "t2", type: "regionale" })
    const init = await (await traiter(requete({ jsonrpc: "2.0", id: 7, method: "initialize", params: { protocolVersion: "2025-06-18" } }))).json()
    expect(init.result.instructions).toMatch(/regionale/)
  })
  it("propose resultats_scolaires (trimestriel ou régional) en lecture seule et transmet ses filtres à api_institution", async () => {
    const o = OUTILS_INSTITUTION.find((x) => x.name === "resultats_scolaires")
    expect(o.annotations.readOnlyHint).toBe(true)
    expect(o.inputSchema.properties.type.enum).toEqual(["trimestriel", "regional"])
    for (const p of ["periode", "annee_scolaire", "departement", "etablissement", "niveau", "classes_examen", "matiere", "inclure_provisoires"]) expect(o.inputSchema.properties[p]).toBeDefined()
    const args = { type: "regional", periode: "2", etablissement: "Lycée", inclure_provisoires: true }
    await traiter(requete({ jsonrpc: "2.0", id: 8, method: "tools/call", params: { name: "resultats_scolaires", arguments: args } }))
    expect(appels).toEqual([{ nom: "api_institution", corps: { p_cle: CLE, p_outil: "resultats_scolaires", p_args: args } }])
    const init = await (await traiter(requete({ jsonrpc: "2.0", id: 9, method: "initialize", params: { protocolVersion: "2025-06-18" } }))).json()
    expect(init.result.instructions).toMatch(/resultats_scolaires/)
  })
  it("annonce l'aperçu avant toute action et l'absence de mandat officiel dès l'initialisation", async () => {
    const r = await (await traiter(requete({ jsonrpc: "2.0", id: 4, method: "initialize", params: { protocolVersion: "2025-06-18" } }))).json()
    expect(r.result.instructions).toMatch(/confirmer=true qu'après son accord explicite/)
    expect(r.result.instructions).toMatch(/actions_autorisees/)
    expect(r.result.instructions).toMatch(/non mandaté par le MINESEC/)
    expect(appels[0].nom).toBe("api_institution")
  })
  it("refuse une clé mal formée", async () => {
    const r = await traiter(requete({ jsonrpc: "2.0", id: 5, method: "tools/list" }, "nxd_123"))
    expect(r.status).toBe(401)
  })
})

describe("saisie des fiches statistiques", () => {
  it("distingue nombre, non applicable et donnée manquante", () => {
    expect(lireValeur("12,5")).toBe(12.5)
    expect(lireValeur("NA")).toBe("na")
    expect(lireValeur("")).toBeNull()
    expect(lireValeur("abc")).toBeNull()
  })
  it("calcule le taux d'une ligne comme le serveur (incomplet, non applicable ou dénominateur nul → pas de taux)", () => {
    expect(tauxLigne({ prevues_t: 10, faites_t: 6, digit_t: 2 }, ["faites_t", "digit_t"], "prevues_t")).toBe(80)
    expect(tauxLigne({ prevues_t: 10, faites_t: null, digit_t: 2 }, ["faites_t", "digit_t"], "prevues_t")).toBeNull()
    expect(tauxLigne({ prevues_t: "na", faites_t: 3 }, ["faites_t"], "prevues_t")).toBeNull()
    expect(tauxLigne({ prevues_t: 0, faites_t: 3 }, ["faites_t"], "prevues_t")).toBeNull()
  })
  it("normalise un brouillon incomplet sans inventer de valeur", () => {
    const b = normaliserBrouillon({ lignes: [{ classe: "6e", prevues_t: 4 }] })
    expect(b.lignes[0]).toMatchObject({ classe: "6e", prevues_t: 4, faites_t: null, source: "manuel" })
    expect(b.synthese.eleves).toBeNull()
    expect(b.assiduite.eleves).toEqual({ heures_dues: null, heures_absence: null })
  })
  it("qualifie la source d'une valeur et compte les anomalies", () => {
    expect(sourceValeur(12, "auto")).toBe("calculee")
    expect(sourceValeur(12, "manuel")).toBe("saisie")
    expect(sourceValeur(null, "auto")).toBe("manquante")
    expect(sourceValeur("na")).toBe("non_applicable")
    expect(compterAnomalies([{ niveau: "alerte" }, { niveau: "alerte" }, { niveau: "bloquant" }])).toEqual({ bloquant: 1, alerte: 2, info: 0 })
  })
})
