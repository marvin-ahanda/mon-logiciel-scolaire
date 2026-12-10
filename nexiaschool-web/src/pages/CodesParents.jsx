import { useState } from "react"
import { Link, useSearchParams } from "react-router-dom"
import { Alerte, Chargement, useDonnees } from "../composants/Communs.jsx"
import { creerFichesCodesParentsPdf } from "../lib/codesParentsPdf.js"
import { enregistrerPdf, imprimerPdf } from "../lib/documentsNotesPdf.js"
import { nomDeFichier } from "../lib/bulletinPdf.js"
import { comparerNoms, date, nomComplet } from "../lib/format.js"
import { useSession } from "../Session.jsx"
import { rpc, supabase, toutCharger, verifier } from "../supabase.js"
import { t } from "../i18n.jsx"

const LOT = 100   // codes générés par appel (chaque code est haché côté serveur)

/** Codes d'accès famille de l'espace parents : génération par classe et impression des fiches à remettre aux familles. */
export default function CodesParents() {
  const { exercice, etablissement } = useSession()
  const [params, setParams] = useSearchParams()
  const [version, setVersion] = useState(0)
  const [enCours, setEnCours] = useState(false), [erreur, setErreur] = useState(""), [info, setInfo] = useState("")
  const [fiches, setFiches] = useState(null)       // dernières fiches générées (codes en clair, jamais conservés ailleurs)
  const [ref, erreurChargement] = useDonnees(async () => {
    const [classes, inscriptions, etat] = await Promise.all([
      supabase.from("classes").select("id, libelle, ordre").order("ordre").order("libelle").then(verifier),
      toutCharger(() => supabase.from("inscriptions").select("classe_id, eleves(id, nom, prenom, matricule)").eq("exercice_id", exercice.id)),
      rpc("codes_parents_etat"),
    ])
    return { classes, inscriptions, codes: new Map((etat || []).map((x) => [x.eleve_id, x.cree_le])) }
  }, [exercice?.id, version])
  if (!exercice) return <div className="alert alert-warning">{t("Aucun exercice actif.")}</div>
  if (!ref) return <><Alerte>{erreurChargement}</Alerte><Chargement /></>

  const classe = ref.classes.find((c) => c.id === params.get("classe"))
  const eleves = classe ? ref.inscriptions.filter((i) => i.classe_id === classe.id && i.eleves).map((i) => i.eleves)
    .sort((a, b) => comparerNoms(nomComplet(a), nomComplet(b))) : []
  const sansCode = eleves.filter((e) => !ref.codes.get(e.id))

  async function generer(liste, remplacer) {
    setEnCours(true); setErreur(""); setInfo(""); setFiches(null)
    try {
      const codes = new Map()
      for (let i = 0; i < liste.length; i += LOT) {
        const r = await rpc("codes_parents_generer", { p_eleves: liste.slice(i, i + LOT).map((e) => e.id), p_remplacer: remplacer })
        for (const x of r || []) codes.set(x.eleve_id, x.code)
      }
      const nouvelles = liste.filter((e) => codes.has(e.id))
        .map((e) => ({ eleve: nomComplet(e), classe: classe.libelle, matricule: e.matricule, code: codes.get(e.id) }))
      setFiches(nouvelles); setVersion((v) => v + 1)
      setInfo(t("{v0} code(s) créé(s). Imprimez les fiches maintenant : les codes ne pourront plus être affichés.", { v0: nouvelles.length }))
    } catch (e) { setErreur(e.message) } finally { setEnCours(false) }
  }
  function nouveauCode(e) {
    if (!window.confirm(t("Créer un nouveau code pour {v0} ? L'ancien code ne fonctionnera plus et les parents connectés avec lui seront déconnectés.", { v0: nomComplet(e) }))) return
    generer([e], true)
  }
  async function documenter(action) {
    setErreur("")
    try {
      const doc = await creerFichesCodesParentsPdf({ etablissement, fiches })
      if (action === "pdf") enregistrerPdf(doc, nomDeFichier(t("codes-parents"), classe?.libelle || ""))
      else imprimerPdf(doc)
    } catch (e) { setErreur(e.message || String(e)) }
  }

  return (
    <>
      <Link className="btn btn-link btn-sm px-0" to="/eleves">{t("← Élèves")}</Link>
      <h1 className="h3 mb-1">{t("Codes d'accès des parents")}</h1>
      <p className="text-muted small mb-3" style={{ maxWidth: 820 }}>{t(
        "Pour ouvrir l'espace parents, une famille saisit le nom de l'élève, son matricule et un code d'accès personnel. Générez les codes d'une classe, puis imprimez les fiches et remettez-en une à chaque famille. Les codes ne sont affichés qu'au moment de leur création ; en cas de perte, créez un nouveau code pour l'élève."
      )}</p>
      <Alerte onFermer={() => setErreur("")}>{erreur}</Alerte><Alerte type="info" onFermer={() => setInfo("")}>{info}</Alerte>
      <div className="row g-2 mb-3" style={{ maxWidth: 420 }}>
        <div className="col"><select className="form-select" value={classe?.id || ""} aria-label={t("Classe")}
          onChange={(e) => { setFiches(null); setInfo(""); setParams(e.target.value ? { classe: e.target.value } : {}) }}>
          <option value="">{t("Classe…")}</option>{ref.classes.map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}</select></div>
      </div>
      {fiches?.length > 0 && (
        <div className="card card-body border-success mb-3">
          <p className="mb-2 fw-semibold">{t("{v0} fiche(s) prête(s) à imprimer", { v0: fiches.length })}</p>
          <div className="d-flex flex-wrap gap-2">
            <button className="btn btn-success btn-sm" onClick={() => documenter("pdf")}>{t("Télécharger les fiches (PDF)")}</button>
            <button className="btn btn-outline-success btn-sm" onClick={() => documenter("imprimer")}>{t("Imprimer les fiches")}</button>
          </div>
        </div>
      )}
      {classe && (
        <>
          <div className="d-flex flex-wrap align-items-center gap-2 mb-2">
            <span className="small text-muted me-auto">{t("{v0} élève(s) · {v1} sans code", { v0: eleves.length, v1: sansCode.length })}</span>
            <button className="btn btn-primary btn-sm" disabled={enCours || !sansCode.length} onClick={() => generer(sansCode, false)}>
              {enCours ? t("Création…") : t("Créer les codes manquants ({v0})", { v0: sansCode.length })}</button>
          </div>
          <div className="card"><div className="table-responsive"><table className="table table-sm align-middle mb-0">
            <thead className="table-light"><tr><th>{t("Élève")}</th><th>{t("Matricule")}</th><th>{t("Code d'accès")}</th><th></th></tr></thead>
            <tbody>{eleves.map((e) => { const cree = ref.codes.get(e.id); return (
              <tr key={e.id}><td>{nomComplet(e)}</td><td className="small">{e.matricule}</td>
                <td className="small">{cree ? <span className="text-success">{t("Créé le {v0}", { v0: date(cree) })}</span> : <span className="text-muted">{t("Aucun code")}</span>}</td>
                <td className="text-end">{cree && <button className="btn btn-link btn-sm p-0" disabled={enCours} onClick={() => nouveauCode(e)}>{t("Nouveau code")}</button>}</td></tr>) })}
              {!eleves.length && <tr><td colSpan={4} className="text-center text-muted py-4">{t("Aucun élève inscrit.")}</td></tr>}</tbody>
          </table></div></div>
        </>
      )}
    </>
  )
}
