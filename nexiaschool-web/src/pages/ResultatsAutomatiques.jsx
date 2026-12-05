// Résultats calculés automatiquement à partir des notes (aucune saisie) : résultats trimestriels par classe, niveau et
// classes d'examen, et résultats des évaluations régionales (séquences fixées par la DRES) des classes d'examen.
// Les chiffres viennent du serveur (res_etablissement) ; ils sont provisoires tant que les séquences ne sont pas verrouillées.
import { useState } from "react"
import { Alerte, Chargement, useDonnees } from "../composants/Communs.jsx"
import { date, dateHeure, note, pourcentage } from "../lib/format.js"
import { evolution, fusionnerNiveaux, lignesClasses, lignesRegionales, seriesCourbe } from "../lib/resultatsAuto.js"
import { rpc } from "../supabase.js"
import { t } from "../i18n.jsx"
import { Barres, Courbes, Tuiles } from "./pv/Graphiques.jsx"

const n2 = (v) => (v === null || v === undefined ? "—" : note(v))

export function libellePeriode(p) {
  if (p === "t1") return t("1er trimestre")
  if (p === "t2") return t("2e trimestre")
  if (p === "t3") return t("3e trimestre")
  if (p === "a") return t("Année")
  return t("Séquence {v0}", { v0: String(p).slice(1) })
}
export const libelleCourt = (p) => (p === "a" ? t("Année") : String(p).toUpperCase())

export function Statut({ statut }) {
  const [classe, libelle] = {
    officiel: ["text-bg-success", t("Officiel")], reouvert: ["text-bg-warning", t("Réouvert pour correction")],
    provisoire: ["text-bg-info", t("Provisoire")], indisponible: ["text-bg-light border", t("Indisponible")],
  }[statut] || ["text-bg-light border", statut || "—"]
  return <span className={`badge ${classe}`}>{libelle}</span>
}

export default function ResultatsAutomatiques() {
  const [type, setType] = useState("trimestriel")
  const [exercice, setExercice] = useState(null)
  const [periode, setPeriode] = useState(null)
  const [niveau, setNiveau] = useState("")
  const [examen, setExamen] = useState(false)
  const [niveaux, setNiveaux] = useState([])
  const [enCours, setEnCours] = useState(false)
  const [message, setMessage] = useState("")
  const filtres = { ...(niveau ? { niveau } : {}), ...(examen && type === "trimestriel" ? { examen: true } : {}) }
  const [d, erreur, recharger] = useDonnees(async () => {
    const r = await rpc("res_etablissement", { p_exercice: exercice, p_type: type, p_periode: periode, p_filtres: filtres })
    setNiveaux((n) => fusionnerNiveaux(n, r.niveaux))
    return r
  }, [type, exercice, periode, niveau, examen])

  const changerType = (v) => { setType(v); setPeriode(null); setNiveau(""); setExamen(false) }
  async function reglerIncomplets(v) {
    setEnCours(true); setMessage("")
    try { await rpc("res_reglages_enregistrer", { p_exclure_incomplets: v }); recharger() } catch (e) { setMessage(e.message) } finally { setEnCours(false) }
  }

  const regional = type === "regional"
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <div className="btn-group" role="group" aria-label={t("Type de résultats")}>
          <button type="button" className={`btn btn-sm ${!regional ? "btn-primary" : "btn-outline-primary"}`} onClick={() => changerType("trimestriel")}>{t("Résultats trimestriels")}</button>
          <button type="button" className={`btn btn-sm ${regional ? "btn-primary" : "btn-outline-primary"}`} onClick={() => changerType("regional")}>{t("Évaluations régionales")}</button>
        </div>
        <div className="d-flex gap-2 align-items-center">
          {d?.exercices?.length > 1 && (
            <select className="form-select form-select-sm w-auto" aria-label={t("Année scolaire")} value={d.exercice?.id || ""}
                    onChange={(e) => { setExercice(e.target.value); setPeriode(null) }}>
              {d.exercices.map((x) => <option key={x.id} value={x.id}>{x.libelle}</option>)}
            </select>)}
          <button className="btn btn-outline-secondary btn-sm" onClick={() => window.print()}>{t("Imprimer")}</button>
        </div>
      </div>
      <Alerte>{erreur || message}</Alerte>
      {!d ? <Chargement /> : !d.exercice ? <p className="text-muted">{t("Aucune année scolaire n'est encore créée.")}</p> : (
        <>
          <nav className="d-flex flex-wrap gap-2 mb-3 no-print" aria-label={t("Périodes")}>
            {d.periodes.map((p) => (
              <button key={p.periode} type="button" onClick={() => setPeriode(p.periode)}
                      className={`btn btn-sm ${p.periode === d.periode ? "btn-dark" : "btn-outline-secondary"}`} aria-pressed={p.periode === d.periode}>
                {libellePeriode(p.periode)} <Statut statut={p.statut} />
              </button>))}
          </nav>
          <div className="d-flex flex-wrap gap-3 align-items-center mb-3 no-print">
            {niveaux.length > 1 && (
              <select className="form-select form-select-sm w-auto" aria-label={t("Niveau")} value={niveau} onChange={(e) => setNiveau(e.target.value)}>
                <option value="">{t("Tous les niveaux")}</option>
                {niveaux.map((n) => <option key={n} value={n}>{n}</option>)}
              </select>)}
            {!regional && (
              <div className="form-check form-switch m-0">
                <input className="form-check-input" type="checkbox" id="res-examen" checked={examen} onChange={(e) => setExamen(e.target.checked)} />
                <label className="form-check-label small" htmlFor="res-examen">{t("Classes d'examen seulement")}</label>
              </div>)}
            {!regional && (
              <div className="form-check form-switch m-0">
                <input className="form-check-input" type="checkbox" id="res-incomplets" disabled={enCours} checked={!!d.reglages?.exclure_incomplets}
                       onChange={(e) => reglerIncomplets(e.target.checked)} />
                <label className="form-check-label small" htmlFor="res-incomplets">{t("Exclure des taux les élèves sans note dans une matière évaluée")}</label>
              </div>)}
          </div>
          <h2 className="h5">{regional ? t("Évaluation régionale — {v0}", { v0: libellePeriode(d.periode) }) : libellePeriode(d.periode)} ({d.exercice.libelle})</h2>
          <BandeauStatut d={d} regional={regional} />
          {d.type === "regional" ? <VueRegionale d={d} /> : <VueTrimestrielle d={d} />}
          <Versions versions={d.versions} regional={regional} />
          <p className="small text-muted mt-2">{regional
            ? t("Calcul automatique à partir des notes de la séquence, pour les classes d'examen. Présents : élèves ayant une note ; absents : élèves suivis au trimestre sans note (« non saisis » tant que la séquence n'est pas verrouillée). Taux : notes ≥ {v0}/20 parmi les présents.", { v0: note(d.reglages?.seuil) })
            : t("Calcul automatique à partir des notes des séquences, avec les règles des bulletins. Taux de réussite : élèves classés ayant une moyenne ≥ {v0}/20, sur l'ensemble des élèves classés (taux pondérés par les effectifs). Les élèves sans aucune note sur la période restent dans l'effectif mais pas dans les taux.", { v0: note(d.reglages?.seuil) })}
            {" "}{t("Séquences des évaluations régionales : {v0}.", { v0: (d.reglages?.sequences_regionales || []).join(", ") })}</p>
        </>)}
    </>
  )
}

function BandeauStatut({ d, regional }) {
  const derniere = d.versions?.find((v) => v.periode === d.periode)
  if (d.statut === "officiel") return <div className="alert alert-success small py-2">{regional
    ? t("Résultats officiels (version {v0}, figée le {v1}) : la séquence est verrouillée.", { v0: derniere?.version, v1: dateHeure(derniere?.finalise_le) })
    : t("Résultats officiels (version {v0}, figée le {v1}) : toutes les séquences de la période sont verrouillées.", { v0: derniere?.version, v1: dateHeure(derniere?.finalise_le) })}</div>
  if (d.statut === "reouvert") return <div className="alert alert-warning small py-2">{t("Période déverrouillée pour correction : les chiffres ci-dessous sont provisoires. La version officielle {v0} reste celle transmise ; une nouvelle version sera figée au reverrouillage.", { v0: derniere?.version })}</div>
  if (d.statut === "provisoire") return <div className="alert alert-info small py-2">{regional
    ? t("Résultats provisoires : ils deviendront officiels au verrouillage de la séquence.")
    : t("Résultats provisoires : ils deviendront officiels quand toutes les séquences de la période seront verrouillées.")}</div>
  return <div className="alert alert-light border small py-2">{t("Aucune note n'est encore saisie pour cette période.")}</div>
}

function VueTrimestrielle({ d }) {
  const tot = d.total || {}
  const lignes = lignesClasses(d.lignes || [])
  const courbe = seriesCourbe(d.courbe)
  const ecart = evolution(d.courbe, d.periode)
  return (
    <>
      <Tuiles elements={[
        { libelle: t("Taux de réussite"), valeur: pourcentage(tot.taux), ton: tot.taux === null || tot.taux === undefined ? null : tot.taux >= 50 ? "succes" : "danger",
          aide: ecart === null ? null : t("{v0} point(s) par rapport à la période précédente", { v0: (ecart > 0 ? "+" : "") + note(ecart) }) },
        { libelle: t("Admis / classés"), valeur: `${tot.admis ?? 0} / ${tot.valides ?? 0}`, aide: t("{v0} élève(s) inscrit(s)", { v0: tot.inscrits ?? 0 }) },
        { libelle: t("Filles"), valeur: pourcentage(tot.taux_f), aide: `${tot.admis_f ?? 0} / ${tot.valides_f ?? 0}` },
        { libelle: t("Garçons"), valeur: pourcentage(tot.taux_g), aide: `${tot.admis_g ?? 0} / ${tot.valides_g ?? 0}` },
        { libelle: t("Moyenne générale"), valeur: n2(tot.moyenne) },
        { libelle: t("À vérifier"), valeur: (tot.incomplets ?? 0) + (tot.non_classes ?? 0), ton: (tot.incomplets || tot.non_classes) ? "alerte" : null,
          aide: t("{v0} incomplet(s), {v1} non classé(s)", { v0: tot.incomplets ?? 0, v1: tot.non_classes ?? 0 }) },
      ]} />
      <div className="row g-3 mb-3">
        <div className="col-lg-7"><div className="card h-100"><div className="card-body">
          <Courbes titre={t("Évolution du taux de réussite (%)")} max={100} libelles={courbe.periodes.map(libelleCourt)}
                   series={[{ nom: t("Ensemble"), valeurs: courbe.ensemble }, { nom: t("Filles"), valeurs: courbe.filles }, { nom: t("Garçons"), valeurs: courbe.garcons }]} />
          {courbe.ensemble.filter((v) => v !== null).length < 2 && <p className="small text-muted m-0">{t("La courbe apparaîtra dès que deux périodes auront des résultats.")}</p>}
        </div></div></div>
        <div className="col-lg-5"><div className="card h-100"><div className="card-body">
          <Barres titre={t("Taux de réussite par niveau")} seuil={50} elements={(d.niveaux || []).map((n) => ({ libelle: n.niveau, valeur: n.taux }))} />
          {d.examens?.valides > 0 && <Barres titre={t("Classes d'examen")} seuil={50} elements={(d.niveaux_examen || []).map((n) => ({ libelle: n.niveau, valeur: n.taux }))} />}
        </div></div></div>
      </div>
      <div className="card mb-3"><div className="card-header fw-semibold">{t("Par niveau")}</div><div className="table-responsive"><table className="table table-sm mb-0">
        <thead className="table-light"><tr><th>{t("Niveau")}</th><th className="text-end">{t("Classes")}</th><th className="text-end">{t("Inscrits")}</th>
          <th className="text-end">{t("Classés")}</th><th className="text-end">{t("Admis")}</th><th className="text-end">{t("Taux")}</th>
          <th className="text-end">{t("Filles")}</th><th className="text-end">{t("Garçons")}</th><th className="text-end">{t("Moyenne")}</th></tr></thead>
        <tbody>{(d.niveaux || []).map((n) => <tr key={n.niveau}><td>{n.niveau}</td><td className="text-end">{n.classes}</td><td className="text-end">{n.inscrits}</td>
          <td className="text-end">{n.valides}</td><td className="text-end">{n.admis}</td><td className="text-end fw-semibold">{pourcentage(n.taux)}</td>
          <td className="text-end">{pourcentage(n.taux_f)}</td><td className="text-end">{pourcentage(n.taux_g)}</td><td className="text-end">{n2(n.moyenne)}</td></tr>)}
          {d.examens?.valides > 0 && <tr className="table-light"><td>{t("Classes d'examen")}</td><td className="text-end">{d.examens.classes}</td><td className="text-end">{d.examens.inscrits}</td>
            <td className="text-end">{d.examens.valides}</td><td className="text-end">{d.examens.admis}</td><td className="text-end fw-semibold">{pourcentage(d.examens.taux)}</td>
            <td className="text-end">{pourcentage(d.examens.taux_f)}</td><td className="text-end">{pourcentage(d.examens.taux_g)}</td><td className="text-end">{n2(d.examens.moyenne)}</td></tr>}
          <tr className="fw-semibold"><td>{t("Établissement")}</td><td className="text-end">{tot.classes}</td><td className="text-end">{tot.inscrits}</td><td className="text-end">{tot.valides}</td>
            <td className="text-end">{tot.admis}</td><td className="text-end">{pourcentage(tot.taux)}</td><td className="text-end">{pourcentage(tot.taux_f)}</td>
            <td className="text-end">{pourcentage(tot.taux_g)}</td><td className="text-end">{n2(tot.moyenne)}</td></tr></tbody>
      </table></div></div>
      <div className="card"><div className="card-header fw-semibold">{t("Par classe")}</div><div className="table-responsive"><table className="table table-sm table-hover mb-0">
        <thead className="table-light"><tr><th>{t("Classe")}</th><th>{t("Niveau")}</th><th className="text-end">{t("Inscrits")}</th><th className="text-end">{t("Notés")}</th>
          <th className="text-end">{t("Classés")}</th><th className="text-end">{t("Admis")}</th><th className="text-end">{t("Taux")}</th><th className="text-end">{t("Filles")}</th>
          <th className="text-end">{t("Garçons")}</th><th className="text-end">{t("Moyenne")}</th><th className="text-end">{t("Incomplets")}</th><th className="text-end">{t("Non classés")}</th></tr></thead>
        <tbody>{lignes.map((l) => <tr key={l.classe_id}><td>{l.classe}{l.examen && <span className="badge text-bg-light border ms-1">{t("Examen")}</span>}</td><td>{l.niveau}</td>
          <td className="text-end">{l.inscrits}</td><td className="text-end">{l.concernes}</td><td className="text-end">{l.valides}</td><td className="text-end">{l.admis}</td>
          <td className={`text-end fw-semibold ${l.taux !== null && l.taux < 50 ? "text-danger" : ""}`}>{pourcentage(l.taux)}</td>
          <td className="text-end">{pourcentage(l.taux_f)}</td><td className="text-end">{pourcentage(l.taux_g)}</td><td className="text-end">{n2(l.moyenne)}</td>
          <td className="text-end">{l.incomplets || ""}</td><td className="text-end">{l.non_classes || ""}</td></tr>)}
          {!lignes.length && <tr><td colSpan={12} className="text-center text-muted py-3">{t("Aucun résultat pour cette période.")}</td></tr>}</tbody>
      </table></div></div>
    </>
  )
}

function VueRegionale({ d }) {
  const tot = d.total || {}
  const lignes = lignesRegionales(d.lignes || [])
  const courbe = seriesCourbe(d.courbe)
  return (
    <>
      <Tuiles elements={[
        { libelle: t("Taux de réussite"), valeur: pourcentage(tot.taux), ton: tot.taux === null || tot.taux === undefined ? null : tot.taux >= 50 ? "succes" : "danger",
          aide: t("{v0} note(s) ≥ seuil sur {v1} présent(s)", { v0: tot.moy ?? 0, v1: tot.pres ?? 0 }) },
        { libelle: t("Filles"), valeur: pourcentage(tot.taux_f), aide: `${tot.moy_f ?? 0} / ${tot.pres_f ?? 0}` },
        { libelle: t("Garçons"), valeur: pourcentage(tot.taux_g), aide: `${tot.moy_g ?? 0} / ${tot.pres_g ?? 0}` },
        { libelle: t("Taux de présence"), valeur: pourcentage(tot.taux_presence), aide: t("{v0} absent(s) ou non saisi(s)", { v0: tot.abs ?? 0 }) },
        { libelle: t("Moyenne des notes"), valeur: n2(tot.moyenne) },
      ]} />
      <div className="row g-3 mb-3">
        <div className="col-lg-7"><div className="card h-100"><div className="card-body">
          <Courbes titre={t("Évolution du taux de réussite (%)")} max={100} libelles={courbe.periodes.map(libelleCourt)}
                   series={[{ nom: t("Ensemble"), valeurs: courbe.ensemble }, { nom: t("Filles"), valeurs: courbe.filles }, { nom: t("Garçons"), valeurs: courbe.garcons }]} />
          {courbe.ensemble.filter((v) => v !== null).length < 2 && <p className="small text-muted m-0">{t("La courbe apparaîtra dès que deux périodes auront des résultats.")}</p>}
        </div></div></div>
        <div className="col-lg-5"><div className="card h-100"><div className="card-body">
          <Barres titre={t("Taux de réussite par matière")} seuil={50} elements={(d.matieres || []).map((m) => ({ libelle: m.matiere, valeur: m.taux }))} />
        </div></div></div>
      </div>
      <div className="card"><div className="card-header fw-semibold">{t("Par classe et par matière")}</div><div className="table-responsive"><table className="table table-sm table-hover mb-0">
        <thead className="table-light"><tr><th>{t("Classe")}</th><th>{t("Matière")}</th><th className="text-end">{t("Effectif")}</th><th className="text-end">{t("Présents")}</th>
          <th className="text-end">{t("Absents")}</th><th className="text-end">{t("Notes ≥ seuil")}</th><th className="text-end">{t("Taux")}</th>
          <th className="text-end">{t("Filles")}</th><th className="text-end">{t("Garçons")}</th><th className="text-end">{t("Moyenne")}</th></tr></thead>
        <tbody>{lignes.map((l) => <tr key={`${l.classe_id}-${l.matiere_id}`}><td>{l.classe}</td><td>{l.matiere}</td><td className="text-end">{l.effectif}</td>
          <td className="text-end">{l.pres}</td><td className="text-end">{l.abs}</td><td className="text-end">{l.moy}</td>
          <td className={`text-end fw-semibold ${l.taux !== null && l.taux < 50 ? "text-danger" : ""}`}>{pourcentage(l.taux)}</td>
          <td className="text-end">{l.moy_f} / {l.pres_f}</td><td className="text-end">{l.moy_g} / {l.pres_g}</td><td className="text-end">{n2(l.moyenne)}</td></tr>)}
          {!lignes.length && <tr><td colSpan={10} className="text-center text-muted py-3">{t("Aucune classe d'examen évaluée à cette séquence.")}</td></tr>}</tbody>
      </table></div></div>
    </>
  )
}

function Versions({ versions = [], regional }) {
  if (!versions.length) return null
  return (
    <details className="card mt-3"><summary className="card-header fw-semibold">{t("Versions officielles ({v0})", { v0: versions.length })}</summary>
      <div className="table-responsive"><table className="table table-sm mb-0">
        <thead className="table-light"><tr><th>{t("Période")}</th><th className="text-end">{t("Version")}</th><th>{t("Figée le")}</th>
          <th className="text-end">{regional ? t("Présents") : t("Classés")}</th><th className="text-end">{regional ? t("Notes ≥ seuil") : t("Admis")}</th></tr></thead>
        <tbody>{versions.map((v) => <tr key={`${v.periode}-${v.version}`}><td>{libellePeriode(v.periode)}</td><td className="text-end">{v.version}</td><td>{date(v.finalise_le)}</td>
          <td className="text-end">{regional ? v.totaux?.pres : v.totaux?.valides}</td><td className="text-end">{regional ? v.totaux?.moy : v.totaux?.admis}</td></tr>)}</tbody>
      </table></div>
    </details>
  )
}
