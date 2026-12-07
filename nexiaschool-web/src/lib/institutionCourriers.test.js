import { readFileSync } from "node:fs"
import { join } from "node:path"
import { describe, expect, it, vi } from "vitest"
import { AIDES_COURRIER, TYPES_COURRIER, accord, suiviLecture, typeCourrier } from "./institution.js"

const migrations = join(__dirname, "../../supabase/migrations")

describe("types de courriers", () => {
  it("« Note circulaire » et « Note administrative » restent deux types distincts", () => {
    expect(TYPES_COURRIER.note).toBe("Note administrative")
    expect(TYPES_COURRIER.note_circulaire).toBe("Note circulaire")
    expect(AIDES_COURRIER.note).not.toBe(AIDES_COURRIER.note_circulaire)
  })

  it("chaque type du serveur a un libellé et une aide", () => {
    const sql = readFileSync(join(migrations, "0055_pilotage_institutionnel.sql"), "utf8") + readFileSync(join(migrations, "0076_courriers_note_circulaire.sql"), "utf8")
    const inserts = [...sql.matchAll(/insert into public\.inst_courrier_types[^;]*;/g)].map((m) => m[0]).join(" ")
    const codes = [...inserts.matchAll(/\('([a-z_]+)', '(?:[^']|'')+', \d+\)/g)].map((m) => m[1])
    expect(codes.length).toBe(8)
    expect(codes).toContain("note_circulaire")
    for (const c of codes) { expect(TYPES_COURRIER[c]).toBeTruthy(); expect(AIDES_COURRIER[c]).toBeTruthy() }
  })

  it("la migration n'altère aucun courrier existant", () => {
    const sql = readFileSync(join(migrations, "0076_courriers_note_circulaire.sql"), "utf8").replace(/^--.*$/gm, "")
    expect(sql).not.toMatch(/update\s+public\.inst_courriers\b/i)
    expect(sql).not.toMatch(/delete\s+from/i)
    expect(sql).toMatch(/on conflict \(code\) do nothing/)
  })

  it("un type inconnu garde son libellé du serveur", () => {
    expect(typeCourrier("autre", "Libellé serveur")).toBe("Libellé serveur")
    expect(typeCourrier("note_circulaire")).toBe("Note circulaire")
  })
})

describe("accord en nombre", () => {
  const dest = (lus, rep, total) => Array.from({ length: total }, (_, i) => ({ lu_le: i < lus ? "2026-12-01" : null, statut: i < rep ? "repondu" : "lu" }))
  it("en français : 0 et 1 au singulier", () => {
    expect(suiviLecture(dest(1, 0, 1))).toBe("1 lu sur 1 · 0 réponse")
    expect(suiviLecture(dest(0, 0, 3))).toBe("0 lu sur 3 · 0 réponse")
    expect(suiviLecture(dest(2, 2, 3))).toBe("2 lus sur 3 · 2 réponses")
    expect(accord(1, "{v0} réponse", "{v0} réponses")).toBe("1 réponse")
  })
  it("en anglais : 0 au pluriel, 1 au singulier", async () => {
    globalThis.location = { pathname: "/institution/courriers" }
    globalThis.localStorage = { getItem: () => "en", setItem() {}, removeItem() {} }
    try {
      vi.resetModules()
      const i18n = await import("../i18n.jsx")
      await i18n.preparerLangue()
      const lib = await import("./institution.js")
      expect(i18n.langueCourante()).toBe("en")
      expect(lib.suiviLecture(dest(1, 0, 1))).toBe("1 read out of 1 · 0 replies")
      expect(lib.suiviLecture(dest(1, 1, 2))).toBe("1 read out of 2 · 1 reply")
      expect(lib.typeCourrier("note_circulaire")).toBe("Circular")
    } finally { delete globalThis.location; delete globalThis.localStorage; vi.resetModules() }
  })
})

describe("types des courriers montants", () => {
  it("sépare les types adressés à la hiérarchie des types descendants", async () => {
    const { typesPour } = await import("./institution.js")
    const types = ["rappel", "information", "note_circulaire", "libre", "demande", "compte_rendu", "transmission"].map((code) => ({ code }))
    expect(typesPour(types, true).map((x) => x.code)).toEqual(["information", "libre", "demande", "compte_rendu", "transmission"])
    expect(typesPour(types, false).map((x) => x.code)).toEqual(["rappel", "information", "note_circulaire", "libre"])
  })
})
