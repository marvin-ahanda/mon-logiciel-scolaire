import { useState } from "react"
import { useSearchParams } from "react-router-dom"
import { Alerte, Chargement, useDonnees } from "../composants/Communs.jsx"
import { chargerClasse, professeurPrincipal } from "../lib/donneesClasse.js"
import { image, nomDeFichier } from "../lib/bulletinPdf.js"
import { colonnesReleve, creerRelevesPdf, enregistrerPdf, imprimerPdf } from "../lib/documentsNotesPdf.js"
import { nomComplet, note } from "../lib/format.js"
import { useSession } from "../Session.jsx"
import { supabase, verifier } from "../supabase.js"
import { t } from "../i18n.jsx"

const TOUTES = "toutes"

function Releve({ classe, matiere }) {
  const { exercice, etablissement, logoUrl, estAdmin, profil } = useSession()
  const [donnees, erreur] = useDonnees(async () => {
    const [d, pp] = await Promise.all([chargerClasse(classe, exercice), professeurPrincipal(classe)])
    return { ...d, pp }
  }, [classe.id])
  const [enCours, setEnCours] = useState(""), [erreurDoc, setErreurDoc] = useState("")
  if (!donnees) return <><Alerte>{erreur}</Alerte><Chargement /></>
  // un enseignant ne voit que les matières qu'il dispense dans la classe ; l'administration, toutes
  const attributions = donnees.attributions.filter((a) => estAdmin || a.enseignantId === profil?.id)
  const choisies = matiere === TOUTES ? attributions : attributions.filter((a) => a.id === matiere)
  const colonnes = colonnesReleve(donnees.sequences)
  const eleves = donnees.eleves.map((e) => ({ matricule: e.eleve.matricule || "", sexe: e.eleve.sexe || "", nom: nomComplet(e.eleve) }))
  if (!choisies.length) return <p className="text-muted">{t("Choisissez une matière.")}</p>

  const produire = async (action) => {
    setEnCours(action); setErreurDoc("")
    try {
      const doc = await creerRelevesPdf({
        etablissement, logo: await image(logoUrl), exercice, classe, professeurPrincipal: donnees.pp, sequences: donnees.sequences, eleves,
        releves: choisies.map((a) => ({ matiere: a.matiere, coefficient: a.coefficient, enseignant: a.enseignant })),
      })
      if (action === "pdf") enregistrerPdf(doc, nomDeFichier(t("releve-notes"), classe.libelle, choisies.length === 1 ? choisies[0].matiere : t("toutes-matieres")))
      else imprimerPdf(doc)
    } catch (e) { setErreurDoc(e.message || String(e)) } finally { setEnCours("") }
  }
  const premiere = choisies[0]
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-start gap-2 mb-2">
        <div>
          <h2 className="h5 m-0">{t("Relevé de notes de l'enseignant")} — {classe.libelle}</h2>
          <p className="small text-muted m-0">{choisies.length > 1
            ? t("{v0} relevés (un par matière) · {v1} élèves", { v0: choisies.length, v1: eleves.length })
            : t("{v0} · coef. {v1} · {v2} · {v3} élèves", { v0: premiere.matiere, v1: note(premiere.coefficient), v2: premiere.enseignant || t("enseignant non désigné"), v3: eleves.length })}</p>
          <p className="small text-muted m-0">{t("Professeur principal : {v0}", { v0: donnees.pp || t("non désigné") })}</p>
        </div>
        <div className="d-flex flex-column gap-1" style={{ minWidth: 110 }}>
          <button className="btn btn-primary btn-sm" disabled={!!enCours || !eleves.length} onClick={() => produire("pdf")}
            title={t("Télécharger le relevé de notes (PDF)")}>{enCours === "pdf" ? t("Préparation…") : t("PDF")}</button>
          <button className="btn btn-outline-secondary btn-sm" disabled={!!enCours || !eleves.length} onClick={() => produire("imprimer")}
            title={t("Imprimer le relevé de notes")}>{enCours === "imprimer" ? t("Préparation…") : t("Imprimer")}</button>
        </div>
      </div>
      <Alerte>{erreurDoc}</Alerte>
      <div className="card"><div className="table-responsive"><table className="table table-sm table-bordered align-middle mb-0 text-nowrap releve-notes">
        <thead className="table-light"><tr><th className="text-center">{t("N°")}</th><th>{t("Matricule")}</th><th className="text-center">{t("Sexe")}</th><th>{t("Noms et prénoms")}</th>
          {colonnes.map((c) => <th key={c.titre} className={`text-center ${c.trimestre ? "table-secondary" : ""}`} style={{ width: 52 }}>{c.titre}</th>)}</tr></thead>
        <tbody>{eleves.map((e, i) => (
          <tr key={i}><td className="text-center">{i + 1}</td><td className="small">{e.matricule}</td><td className="text-center">{e.sexe}</td><td>{e.nom}</td>
            {colonnes.map((c) => <td key={c.titre} className={c.trimestre ? "bg-body-tertiary" : ""}></td>)}</tr>))}
          {!eleves.length && <tr><td colSpan={99} className="text-center text-muted py-4">{t("Aucun élève inscrit.")}</td></tr>}</tbody>
      </table></div></div>
      <p className="small text-muted mt-2">{t("Document à remplir à la main par l'enseignant : une colonne par séquence (ES) et une colonne par trimestre (TRI). Le PDF reprend l'en-tête officiel de l'établissement et des lignes pour les compétences évaluées.")}</p>
    </>
  )
}

export default function RelevesNotes() {
  const { exercice, estAdmin, estEnseignant, profil } = useSession()
  const [params, setParams] = useSearchParams()
  const [ref] = useDonnees(async () => {
    let classes = verifier(await supabase.from("classes").select("*").order("ordre").order("libelle"))
    let attributions = verifier(await supabase.from("attributions").select("id, classe_id, enseignant_id, matieres(libelle)").eq("exercice_id", exercice.id))
    if (!estAdmin && estEnseignant) {
      attributions = attributions.filter((a) => a.enseignant_id === profil.id)
      const siennes = new Set(attributions.map((a) => a.classe_id))
      classes = classes.filter((c) => siennes.has(c.id))
    }
    return { classes, attributions }
  }, [exercice?.id])
  if (!exercice) return <div className="alert alert-warning">{t("Aucun exercice actif.")}</div>
  if (!ref) return <Chargement />
  const classe = ref.classes.find((c) => c.id === params.get("classe"))
  const matieres = classe ? ref.attributions.filter((a) => a.classe_id === classe.id)
    .sort((a, b) => (a.matieres?.libelle || "").localeCompare(b.matieres?.libelle || "", "fr")) : []
  const matiere = params.get("matiere") === TOUTES ? TOUTES : matieres.find((m) => m.id === params.get("matiere"))?.id || ""
  const choisir = (o) => { const p = new URLSearchParams(params); for (const [k, v] of Object.entries(o)) v ? p.set(k, v) : p.delete(k); setParams(p) }
  return (
    <>
      <h1 className="h3 mb-1">{t("Relevé de notes")}</h1>
      <p className="text-muted small mb-3">{t("Fiche de notes à remettre à l'enseignant : liste de la classe avec des cases vides pour les six séquences et les trois trimestres.")}</p>
      <div className="row g-2 mb-3" style={{ maxWidth: 700 }}>
        <div className="col-sm-6"><select className="form-select" value={classe?.id || ""} onChange={(e) => choisir({ classe: e.target.value, matiere: "" })} aria-label={t("Classe")}>
          <option value="">{t("Classe…")}</option>{ref.classes.map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}</select></div>
        <div className="col-sm-6"><select className="form-select" value={matiere} disabled={!classe} onChange={(e) => choisir({ matiere: e.target.value })} aria-label={t("Matière")}>
          <option value="">{t("Matière…")}</option>
          {matieres.length > 1 && <option value={TOUTES}>{t("Toutes les matières (un relevé par matière)")}</option>}
          {matieres.map((m) => <option key={m.id} value={m.id}>{m.matieres?.libelle}</option>)}</select></div>
      </div>
      {!ref.classes.length && <p className="text-muted">{t("Aucune classe disponible.")}</p>}
      {classe && !matieres.length && <p className="text-muted">{t("Aucune matière n'est attribuée dans cette classe.")}</p>}
      {classe && matiere && <Releve key={classe.id + matiere} classe={classe} matiere={matiere} />}
    </>
  )
}
