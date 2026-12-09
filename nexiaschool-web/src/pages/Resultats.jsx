import { Alerte, Chargement, useDonnees } from "../composants/Communs.jsx"
import ChoixClassePeriode from "../composants/ChoixClassePeriode.jsx"
import { useState } from "react"
import { chargerClasse, professeurPrincipal, resultatsPeriode } from "../lib/donneesClasse.js"
import { image, nomDeFichier } from "../lib/bulletinPdf.js"
import { creerPublicationNotesPdf, enregistrerPdf, imprimerPdf, symboleMatiere } from "../lib/documentsNotesPdf.js"
import { comparerNoms, nomComplet, note } from "../lib/format.js"
import { useSession } from "../Session.jsx"
import { t } from "../i18n.jsx"

const rang = (r, ex) => (r ? `${r}${ex ? t(" ex") : ""}` : "—")

function Tableau({ classe, periode }) {
  const { exercice, etablissement, logoUrl } = useSession()
  const [donnees, erreur] = useDonnees(() => chargerClasse(classe, exercice), [classe.id])
  const [enCours, setEnCours] = useState(""), [erreurDoc, setErreurDoc] = useState("")
  if (!donnees) return <><Alerte>{erreur}</Alerte><Chargement /></>
  const { resultats, stats } = resultatsPeriode(donnees, periode)
  const classement = [...resultats].sort((a, b) => (a.rang ?? 1e9) - (b.rang ?? 1e9))
  // Document de publication : en-tête officiel, élèves par ordre alphabétique, une colonne par matière (symbole)
  const produire = async (action) => {
    setEnCours(action); setErreurDoc("")
    try {
      const [logo, pp] = await Promise.all([image(logoUrl), professeurPrincipal(classe)])
      const doc = await creerPublicationNotesPdf({
        etablissement, logo, exercice, classe, periode, professeurPrincipal: pp,
        matieres: donnees.attributions.map((a) => ({ symbole: symboleMatiere(a.code, a.matiere), libelle: a.matiere })),
        eleves: [...resultats].sort((a, b) => comparerNoms(nomComplet(a.eleve), nomComplet(b.eleve)))
          .map((r) => ({ nom: nomComplet(r.eleve), notes: r.lignes.map((l) => l.note) })),
      })
      if (action === "pdf") enregistrerPdf(doc, nomDeFichier(t("publication-notes"), classe.libelle, periode.libelle))
      else imprimerPdf(doc)
    } catch (e) { setErreurDoc(e.message || String(e)) } finally { setEnCours("") }
  }
  const tuile = (lib, v) => <div className="col-6 col-md-2"><div className="card"><div className="card-body py-2"><div className="small text-muted">{t(lib)}</div><strong>{v}</strong></div></div></div>
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center mb-2">
        <h2 className="h5 m-0">{classe.libelle} — {periode.libelle} ({exercice.libelle})</h2>
        <div className="d-flex flex-column gap-1 no-print" style={{ minWidth: 110 }}>
          <button className="btn btn-primary btn-sm" disabled={!!enCours || !resultats.length} onClick={() => produire("pdf")}
            title={t("Télécharger la publication des notes de la classe (PDF)")}>{enCours === "pdf" ? t("Préparation…") : t("PDF")}</button>
          <button className="btn btn-outline-secondary btn-sm" disabled={!!enCours || !resultats.length} onClick={() => produire("imprimer")}
            title={t("Imprimer la publication des notes de la classe")}>{enCours === "imprimer" ? t("Préparation…") : t("Imprimer")}</button>
        </div>
      </div>
      <Alerte>{erreurDoc}</Alerte>
      <div className="row g-2 mb-3">
        {tuile("Effectif", t("{v0} ({v1} classés)", {
          v0: stats.effectif,
          v1: stats.classes
        }))}{tuile(t("Moyenne de classe"), note(stats.moyenneClasse) || "—")}
        {tuile(t("Plus forte"), note(stats.max) || "—")}{tuile(t("Plus faible"), note(stats.min) || "—")}
        {tuile("Moyennes ≥ 10", stats.reussis)}{tuile(t("Taux de réussite"), stats.tauxReussite === null ? "—" : `${note(stats.tauxReussite)} %`)}
      </div>
      <div className="card"><div className="table-responsive"><table className="table table-sm table-hover align-middle mb-0">
        <thead className="table-light"><tr><th>{t("Rang")}</th><th>{t("Élève")}</th>
          {donnees.attributions.map((a) => <th key={a.id} className="text-end small" title={`${a.matiere} (coef. ${a.coefficient})`}>{/[a-zà-ÿ]/i.test(a.code || "") ? a.code : a.matiere}</th>)}
          <th className="text-end">{t("Moyenne")}</th><th>{t("Appréciation")}</th></tr></thead>
        <tbody>{classement.map((r) => (
          <tr key={r.inscriptionId}><td>{rang(r.rang, r.exAequo)}</td><td>{nomComplet(r.eleve)}</td>
            {r.lignes.map((l) => <td key={l.attributionId} className={`text-end ${l.note !== null && l.note < 10 ? "note-faible" : ""}`}>{note(l.note)}</td>)}
            <td className={`text-end fw-semibold ${r.moyenne !== null && r.moyenne < 10 ? "note-faible" : ""}`}>
              {r.moyenne !== null ? note(r.moyenne) : r.moyenneNonClassee !== null ? <span className="text-muted fw-normal" title={t("Total des coefficients évalués inférieur au seuil de la classe")}>{note(r.moyenneNonClassee)}{t(" NC")}</span> : "NC"}</td>
            <td>{t(r.appreciation)}</td></tr>))}
          {!classement.length && <tr><td colSpan={99} className="text-center text-muted py-4">{t("Aucun élève inscrit.")}</td></tr>}</tbody>
      </table></div></div>
      <p className="small text-muted mt-2">{t(
        "NC : non classé. Cases vides : matière non évaluée, exclue de la moyenne."
      )}{periode.type === "trimestre" && t(" Note du trimestre = moyenne des notes séquentielles du trimestre.")}
        {periode.type === "annee" && t(" Note annuelle = moyenne des notes trimestrielles.")}</p>
    </>
  );
}

export default function Resultats() {
  return (
    <><h1 className="h3 mb-3 no-print">{t("Résultats")}</h1>
      <ChoixClassePeriode>{(classe, periode) => <Tableau key={classe.id + periode.code} classe={classe} periode={periode} />}</ChoixClassePeriode></>
  );
}
