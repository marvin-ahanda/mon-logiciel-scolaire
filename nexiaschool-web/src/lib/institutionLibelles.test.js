import { readFileSync } from "node:fs"
import { join } from "node:path"
import { describe, expect, it } from "vitest"
import { EN } from "../i18n-en.js"
import { JOURNAL_ACTIONS, libelleJournal } from "./institution.js"

const source = (f) => readFileSync(join(__dirname, "..", f), "utf8")

describe("journal de la délégation", () => {
  it("décrit les codes en français courant, sans jamais montrer le code brut", () => {
    expect(libelleJournal("consultation", "resultats")).toBe("Consultation de la page Résultats scolaires")
    expect(libelleJournal("consultation", "inst_fiche", true)).toBe("Consultation d'une synthèse départementale")
    expect(libelleJournal("consultation", "inst_fiche", false)).toBe("Consultation d'une fiche d'établissement")
    expect(libelleJournal("campagne créée", "inst_campagne")).toBe("Création d'une campagne")
    expect(libelleJournal("appel MCP", "mcp")).toBe("Demande faite par votre assistant d'IA")
    expect(libelleJournal("consultation", "nouvelle_page")).toBe("Consultation d'une page")
    expect(libelleJournal("code_inconnu", "x")).not.toMatch(/code_inconnu|\bx\b/)
  })

  it("connaît chaque opération journalisée par le serveur", () => {
    const sql = readFileSync(join(__dirname, "../../supabase/migrations/0055_pilotage_institutionnel.sql"), "utf8")
      + ["0057_campagnes_delegations.sql", "0065_evaluations_regionales.sql", "0070_oauth_delegations.sql", "0073_collaborateurs_par_code.sql"]
        .map((f) => { try { return readFileSync(join(__dirname, "../../supabase/migrations", f), "utf8") } catch { return "" } }).join("\n")
    const actions = new Set([...sql.matchAll(/_inst_journaliser\('([^']+)'/g)].map((m) => m[1]).filter((a) => !["publication", "consultation"].includes(a)))
    for (const a of actions) expect(JOURNAL_ACTIONS[a], a).toBeTruthy()
  })

  it("chaque libellé du journal est traduit", () => {
    expect(Object.values(JOURNAL_ACTIONS).filter((v) => EN[v] === undefined)).toEqual([])
  })
})

describe("statut unique des résultats (délégations)", () => {
  it("quatre statuts, libellés et aides traduits", () => {
    const s = source("pages/institution/Resultats.jsx")
    const statuts = [...s.matchAll(/\["text-bg-[^"]+", "([^"]+)", "([^"]+)"\]/g)]
    expect(statuts.map((m) => m[1])).toEqual(["Officiel", "En correction", "Provisoire", "Indisponible"])
    expect(statuts.flatMap((m) => [m[1], m[2]]).filter((v) => EN[v] === undefined)).toEqual([])
    expect(s).not.toContain('t("Corrigé")')
  })
})
