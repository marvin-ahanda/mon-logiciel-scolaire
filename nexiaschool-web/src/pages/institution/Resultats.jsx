// Résultats scolaires des délégations : calculés automatiquement à partir des notes des établissements (aucune fiche).
// DDES : établissements rattachés et vérifiés du département ; DRES : toute la région, par département.
// Seules les versions officielles entrent dans les agrégats, sauf si « inclure les provisoires » est coché.
// Le périmètre et les filtres sont revérifiés par le serveur (res_delegation) ; aucune donnée d'élève n'est reçue.
import { useState } from "react"
import { Alerte, Chargement, useDonnees } from "../../composants/Communs.jsx"
import { date, note, pourcentage } from "../../lib/format.js"
import { evolution, fusionnerNiveaux, lignesClasses, lignesRegionales, seriesCourbe } from "../../lib/resultatsAuto.js"
import { rpc } from "../../supabase.js"
import { usePeriode } from "./Periode.jsx"
import { t } from "../../i18n.jsx"
import { Barres, Courbes, Tuiles } from "../pv/Graphiques.jsx"
import { libelleCourt, libellePeriode } from "../ResultatsAutomatiques.jsx"
import StatistiquesSexeAge from "../StatistiquesSexeAge.jsx"

const n2 = (v) => (v === null || v === undefined ? "—" : note(v))

/** Résultats scolaires : résultats par classe et niveau (ci-dessous) ou statistiques de réussite par sexe et âge (0083). */
export default function ResultatsDelegation(props) {
  const [analyse, setAnalyse] = useState("resultats")
  const onglet = (k, l) => <li className="nav-item"><button type="button" className={`nav-link ${analyse === k ? "active" : ""}`} aria-current={analyse === k} onClick={() => setAnalyse(k)}>{t(l)}</button></li>
  return (
    <>
      <ul className="nav nav-tabs mb-3 no-print">{onglet("resultats", "Résultats par établissement et niveau")}{onglet("demo", "Par sexe et âge")}</ul>
      {analyse === "demo" ? <>
        <h1 className="h4">{t("Résultats scolaires par sexe et par âge")}</h1>
        <p className="small text-muted">{t("Calculés automatiquement à partir des résultats des établissements de votre périmètre (aucune saisie). Agrégats pondérés par les effectifs, petits groupes masqués.")}</p>
        <StatistiquesSexeAge mode="delegation" />
      </> : <ResultatsClassiques {...props} />}
    </>)
}

function ResultatsClassiques({ membre, regional }) {
  // Résultats trimestriels : même période de travail que les autres rubriques (Periode.jsx) ; la changer ici la change partout.
  const travail = usePeriode()
  const commune = travail.periode && ["t1", "t2", "t3"].includes(travail.periode.periode) ? travail.periode : null
  const [type, setType] = useState("trimestriel")
  const [exerciceLocal, setExerciceLocal] = useState("")
  const [periodeLocale, setPeriodeLocale] = useState(null)
  const trim = type === "trimestriel"
  const exercice = trim && commune && !exerciceLocal ? commune.exercice : exerciceLocal
  const periode = trim && commune && !periodeLocale ? commune.periode : periodeLocale
  const setExercice = (x) => { if (trim && commune && x) { setExerciceLocal(""); travail.setPeriode({ exercice: x, periode: commune.periode }) } else setExerciceLocal(x) }
  const setPeriode = (p) => {
    if (trim && ["t1", "t2", "t3"].includes(p)) { setPeriodeLocale(null); setExerciceLocal(""); travail.setPeriode({ exercice: exercice || commune?.exercice, periode: p }) }
    else setPeriodeLocale(p)
  }
  const [departement, setDepartement] = useState("")
  const [etablissement, setEtablissement] = useState("")
  const [niveau, setNiveau] = useState("")
  const [matiere, setMatiere] = useState("")
  const [examen, setExamen] = useState(false)
  const [provisoires, setProvisoires] = useState(false)
  const [niveaux, setNiveaux] = useState([])
  const [matieres, setMatieres] = useState([])
  const reg = type === "regional"
  const filtres = { ...(departement ? { departement_id: departement } : {}), ...(etablissement ? { etablissement_id: etablissement } : {}),
    ...(niveau ? { niveau } : {}), ...(matiere && reg ? { matiere } : {}), ...(examen && !reg ? { examen: true } : {}) }
  const [d, erreur, recharger] = useDonnees(async () => {
    const r = await rpc("res_delegation", { p_exercice: exercice || null, p_type: type, p_periode: periode, p_filtres: filtres, p_provisoires: provisoires })
    setNiveaux((n) => fusionnerNiveaux(n, r.niveaux))
    if (r.matieres) setMatieres((m) => fusionnerNiveaux(m, r.matieres.map((x) => ({ niveau: x.matiere }))))
    return r
  }, [type, exercice, periode, departement, etablissement, niveau, matiere, examen, provisoires])
  const changerType = (v) => { setType(v); setPeriode(null); setMatiere(""); setExamen(false) }
  const etabs = (d?.etablissements_perimetre || []).filter((e) => !departement || e.departement_id === departement)
  const peutRegler = regional && (membre?.role === "titulaire" || membre?.permissions?.includes("examen"))

  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2">
        <h1 className="h4 m-0">{t("Résultats scolaires")}</h1>
        <button className="btn btn-outline-secondary btn-sm no-print" onClick={() => window.print()}>{t("Imprimer")}</button>
      </div>
      <p className="small text-muted">{t("Calculés automatiquement à partir des notes saisies dans les établissements : aucune fiche à remplir. Les taux sont pondérés par les effectifs.")}</p>
      <div className="d-flex flex-wrap gap-2 align-items-center mb-2 no-print">
        <div className="btn-group" role="group" aria-label={t("Type de résultats")}>
          <button type="button" className={`btn btn-sm ${!reg ? "btn-primary" : "btn-outline-primary"}`} onClick={() => changerType("trimestriel")}>{t("Résultats trimestriels")}</button>
          <button type="button" className={`btn btn-sm ${reg ? "btn-primary" : "btn-outline-primary"}`} onClick={() => changerType("regional")}>{t("Évaluations régionales")}</button>
        </div>
        {(d?.exercices?.length > 0 || d?.exercice) && (
          <select className="form-select form-select-sm w-auto" aria-label={t("Année scolaire")} value={d.exercice || ""} onChange={(e) => { setExercice(e.target.value); setPeriode(null) }}>
            {[...new Set([...d.exercices, d.exercice].filter(Boolean))].sort().reverse().map((x) => <option key={x} value={x}>{x}</option>)}
          </select>)}
      </div>
      <Alerte>{erreur}</Alerte>
      {!d ? <Chargement /> : (
        <>
          <nav className="d-flex flex-wrap gap-2 mb-2 no-print" aria-label={t("Périodes")}>
            {(d.periodes || []).map((p) => (
              <button key={p} type="button" onClick={() => setPeriode(p)} aria-pressed={p === d.periode}
                      className={`btn btn-sm ${p === d.periode ? "btn-dark" : "btn-outline-secondary"}`}>{libellePeriode(p)}</button>))}
          </nav>
          <div className="d-flex flex-wrap gap-2 align-items-center mb-3 no-print">
            {regional && (
              <select className="form-select form-select-sm w-auto" aria-label={t("Département")} value={departement} onChange={(e) => { setDepartement(e.target.value); setEtablissement("") }}>
                <option value="">{t("Tous les départements")}</option>
                {(d.departements_perimetre || []).map((x) => <option key={x.id} value={x.id}>{x.nom}</option>)}
              </select>)}
            <select className="form-select form-select-sm w-auto" aria-label={t("Établissement")} value={etablissement} onChange={(e) => setEtablissement(e.target.value)}>
              <option value="">{t("Tous les établissements")}</option>
              {etabs.map((x) => <option key={x.id} value={x.id}>{x.nom}</option>)}
            </select>
            {niveaux.length > 1 && (
              <select className="form-select form-select-sm w-auto" aria-label={t("Niveau")} value={niveau} onChange={(e) => setNiveau(e.target.value)}>
                <option value="">{t("Tous les niveaux")}</option>
                {niveaux.map((n) => <option key={n} value={n}>{n}</option>)}
              </select>)}
            {reg && matieres.length > 1 && (
              <select className="form-select form-select-sm w-auto" aria-label={t("Matière")} value={matiere} onChange={(e) => setMatiere(e.target.value)}>
                <option value="">{t("Toutes les matières")}</option>
                {matieres.map((n) => <option key={n} value={n}>{n}</option>)}
              </select>)}
            {!reg && (
              <div className="form-check form-switch m-0">
                <input className="form-check-input" type="checkbox" id="del-examen" checked={examen} onChange={(e) => setExamen(e.target.checked)} />
                <label className="form-check-label small" htmlFor="del-examen">{t("Classes d'examen seulement")}</label>
              </div>)}
            <div className="form-check form-switch m-0">
              <input className="form-check-input" type="checkbox" id="del-provisoires" checked={provisoires} onChange={(e) => setProvisoires(e.target.checked)} />
              <label className="form-check-label small" htmlFor="del-provisoires">{t("Inclure les résultats provisoires")}</label>
            </div>
          </div>
          <h2 className="h5">{d.type === "regional" ? t("Évaluation régionale — {v0}", { v0: libellePeriode(d.periode) }) : libellePeriode(d.periode)} ({d.exercice || "—"})</h2>
          <Couverture d={d} />
          {d.type === "regional" ? <SyntheseRegionale d={d} regional={regional} /> : <SyntheseTrimestrielle d={d} regional={regional} />}
          <TableEtablissements d={d} reg={d.type === "regional"} regional={regional} onDetail={setEtablissement} />
          {etablissement && Array.isArray(d.etablissements?.[0]?.lignes) && <DetailClasses e={d.etablissements[0]} reg={d.type === "regional"} />}
          {peutRegler && <ReglageSequences sequences={d.sequences_regionales} onEnregistre={recharger} />}
        </>)}
    </>
  )
}

function Couverture({ d }) {
  const c = d.compteurs || {}
  const seuils = d.seuils || []
  return (
    <>
      <div className={`alert small py-2 ${c.comptes < c.etablissements ? "alert-warning" : "alert-success"}`}>
        {t("Établissements comptés : {v0} sur {v1}. Officiels : {v2}. En correction : {v3}. Provisoires : {v4}. Sans résultat : {v5}.", {
          v0: c.comptes ?? 0, v1: c.etablissements ?? 0, v2: Math.max(0, (c.officiels ?? 0) - (c.reouverts ?? 0)), v3: c.reouverts ?? 0, v4: c.provisoires ?? 0, v5: c.indisponibles ?? 0 })}
        {(c.reouverts ?? 0) > 0 && <>{" "}{t("« En correction » : l'établissement corrige des notes ; ses derniers chiffres officiels restent comptés.")}</>}
        {" "}{d.provisoires_inclus ? t("Les résultats provisoires sont inclus et peuvent encore changer.") : t("Seuls les résultats officiels (séquences verrouillées) sont comptés.")}
      </div>
      {seuils.length > 1 && <div className="alert alert-info small py-2">{t("Les établissements n'utilisent pas tous le même seuil de réussite ({v0}) : chaque taux applique le seuil de son établissement.", { v0: seuils.map((s) => `${note(s)}/20`).join(", ") })}</div>}
    </>
  )
}

function Graphique({ d, barres, titreBarres }) {
  const courbe = seriesCourbe(d.courbe)
  return (
    <div className="row g-3 mb-3">
      <div className="col-lg-7"><div className="card h-100"><div className="card-body">
        <Courbes titre={t("Évolution du taux de réussite (%)")} max={100} libelles={courbe.periodes.map(libelleCourt)}
                 series={[{ nom: t("Ensemble"), valeurs: courbe.ensemble }, { nom: t("Filles"), valeurs: courbe.filles }, { nom: t("Garçons"), valeurs: courbe.garcons }]} />
        {courbe.ensemble.filter((v) => v !== null).length < 2 && <p className="small text-muted m-0">{t("La courbe apparaîtra dès que deux périodes auront des résultats.")}</p>}
      </div></div></div>
      <div className="col-lg-5"><div className="card h-100"><div className="card-body">
        {barres.map(([titre, elements]) => <Barres key={titre} titre={titre} seuil={50} elements={elements} />)}
        {!barres.some(([, e]) => e.length) && <p className="small text-muted m-0">{titreBarres}</p>}
      </div></div></div>
    </div>
  )
}

function SyntheseTrimestrielle({ d, regional }) {
  const tot = d.total || {}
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
        { libelle: t("Classes d'examen"), valeur: pourcentage(d.examens?.taux), aide: `${d.examens?.admis ?? 0} / ${d.examens?.valides ?? 0}` },
      ]} />
      <Graphique d={d} titreBarres={t("Aucun résultat pour cette période.")} barres={[
        ...(regional ? [[t("Taux de réussite par département"), (d.departements || []).filter((x) => x.valides > 0).map((x) => ({ libelle: x.nom, valeur: x.taux }))]] : []),
        [t("Taux de réussite par niveau"), (d.niveaux || []).map((n) => ({ libelle: n.niveau, valeur: n.taux }))],
        [t("Classes d'examen"), (d.niveaux_examen || []).map((n) => ({ libelle: n.niveau, valeur: n.taux }))],
      ]} />
      <div className="card mb-3"><div className="card-header fw-semibold">{t("Par niveau")}</div><div className="table-responsive"><table className="table table-sm mb-0">
        <thead className="table-light"><tr><th>{t("Niveau")}</th><th className="text-end">{t("Classes")}</th><th className="text-end">{t("Classés")}</th><th className="text-end">{t("Admis")}</th>
          <th className="text-end">{t("Taux")}</th><th className="text-end">{t("Filles")}</th><th className="text-end">{t("Garçons")}</th><th className="text-end">{t("Moyenne")}</th></tr></thead>
        <tbody>{(d.niveaux || []).map((n) => <tr key={n.niveau}><td>{n.niveau}</td><td className="text-end">{n.classes}</td><td className="text-end">{n.valides}</td><td className="text-end">{n.admis}</td>
          <td className="text-end fw-semibold">{pourcentage(n.taux)}</td><td className="text-end">{pourcentage(n.taux_f)}</td><td className="text-end">{pourcentage(n.taux_g)}</td><td className="text-end">{n2(n.moyenne)}</td></tr>)}
          {!(d.niveaux || []).length && <tr><td colSpan={8} className="text-center text-muted py-3">{t("Aucun résultat pour cette période.")}</td></tr>}</tbody>
      </table></div></div>
    </>
  )
}

function SyntheseRegionale({ d, regional }) {
  const tot = d.total || {}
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
      <Graphique d={d} titreBarres={t("Aucune classe d'examen évaluée à cette séquence.")} barres={[
        ...(regional ? [[t("Taux de réussite par département"), (d.departements || []).filter((x) => x.pres > 0).map((x) => ({ libelle: x.nom, valeur: x.taux }))]] : []),
        [t("Taux de réussite par matière"), (d.matieres || []).map((m) => ({ libelle: m.matiere, valeur: m.taux }))],
      ]} />
      <div className="card mb-3"><div className="card-header fw-semibold">{t("Par matière")}</div><div className="table-responsive"><table className="table table-sm mb-0">
        <thead className="table-light"><tr><th>{t("Matière")}</th><th className="text-end">{t("Effectif")}</th><th className="text-end">{t("Présents")}</th><th className="text-end">{t("Absents")}</th>
          <th className="text-end">{t("Notes ≥ seuil")}</th><th className="text-end">{t("Taux")}</th><th className="text-end">{t("Filles")}</th><th className="text-end">{t("Garçons")}</th><th className="text-end">{t("Moyenne")}</th></tr></thead>
        <tbody>{(d.matieres || []).map((m) => <tr key={m.matiere}><td>{m.matiere}</td><td className="text-end">{m.effectif}</td><td className="text-end">{m.pres}</td><td className="text-end">{m.abs}</td>
          <td className="text-end">{m.moy}</td><td className="text-end fw-semibold">{pourcentage(m.taux)}</td><td className="text-end">{pourcentage(m.taux_f)}</td><td className="text-end">{pourcentage(m.taux_g)}</td><td className="text-end">{n2(m.moyenne)}</td></tr>)}
          {!(d.matieres || []).length && <tr><td colSpan={9} className="text-center text-muted py-3">{t("Aucune classe d'examen évaluée à cette séquence.")}</td></tr>}</tbody>
      </table></div></div>
    </>
  )
}

/** Un seul statut par établissement : Officiel, En correction, Provisoire ou Indisponible. */
const STATUTS_RESULTATS = {
  officiel: ["text-bg-success", "Officiel", "Résultats arrêtés par l'établissement."],
  reouvert: ["text-bg-warning", "En correction", "L'établissement corrige des notes : ses derniers chiffres officiels restent comptés."],
  provisoire: ["text-bg-info", "Provisoire", "Notes encore modifiables : comptées seulement si vous incluez les résultats provisoires."],
  indisponible: ["text-bg-light border", "Indisponible", "Aucune note pour cette période."],
}
function StatutDelegation({ statut }) {
  const [classe, libelle, aide] = STATUTS_RESULTATS[statut] || ["text-bg-light border", statut || "—", ""]
  return <span className={`badge ${classe}`} title={aide ? t(aide) : undefined}>{t(libelle)}</span>
}

function TableEtablissements({ d, reg, regional, onDetail }) {
  const liste = d.etablissements || []
  return (
    <div className="card mb-3"><div className="card-header fw-semibold">{t("Par établissement")}</div><div className="table-responsive"><table className="table table-sm table-hover mb-0">
      <thead className="table-light"><tr><th>{t("Établissement")}</th>{regional && <th>{t("Département")}</th>}<th>{t("Statut")}</th>
        <th className="text-end">{reg ? t("Présents") : t("Classés")}</th><th className="text-end">{reg ? t("Notes ≥ seuil") : t("Admis")}</th><th className="text-end">{t("Taux")}</th>
        <th className="text-end">{t("Filles")}</th><th className="text-end">{t("Garçons")}</th><th className="text-end">{t("Moyenne")}</th></tr></thead>
      <tbody>{liste.map((e) => (
        <tr key={e.id} className={e.compte ? "" : "text-muted"}>
          <td><button type="button" className="btn btn-link btn-sm p-0 text-start" onClick={() => onDetail(e.id)}>{e.nom}</button></td>
          {regional && <td>{e.departement}</td>}
          <td><StatutDelegation statut={e.statut} />
            {e.finalise_le && <div className="small text-muted">{e.corrige ? t("version corrigée du {v0}", { v0: date(e.finalise_le) }) : t("officiel le {v0}", { v0: date(e.finalise_le) })}</div>}
            {!e.compte && e.statut === "provisoire" && <div className="small text-muted">{t("non compté")}</div>}</td>
          <td className="text-end">{reg ? e.pres : e.valides}</td><td className="text-end">{reg ? e.moy : e.admis}</td>
          <td className={`text-end fw-semibold ${e.taux !== null && e.taux < 50 ? "text-danger" : ""}`}>{pourcentage(e.taux)}</td>
          <td className="text-end">{pourcentage(e.taux_f)}</td><td className="text-end">{pourcentage(e.taux_g)}</td><td className="text-end">{n2(e.moyenne)}</td>
        </tr>))}
        {!liste.length && <tr><td colSpan={9} className="text-muted py-3">{regional
          ? t("Aucun établissement confirmé dans votre région pour le moment : chaque DDES confirme les établissements de son département. Rien à faire de votre part.")
          : t("Aucun établissement confirmé dans votre département. Confirmez les demandes de rattachement dans « Établissements de mon département » : leurs résultats apparaîtront ici automatiquement.")}</td></tr>}</tbody>
    </table></div></div>
  )
}

function DetailClasses({ e, reg }) {
  const lignes = reg ? lignesRegionales(e.lignes) : lignesClasses(e.lignes)
  return (
    <div className="card mb-3"><div className="card-header fw-semibold">{t("Détail par classe — {v0}", { v0: e.nom })}</div><div className="table-responsive"><table className="table table-sm mb-0">
      <thead className="table-light"><tr><th>{t("Classe")}</th>{reg ? <th>{t("Matière")}</th> : <th>{t("Niveau")}</th>}
        <th className="text-end">{reg ? t("Présents") : t("Classés")}</th><th className="text-end">{reg ? t("Notes ≥ seuil") : t("Admis")}</th><th className="text-end">{t("Taux")}</th><th className="text-end">{t("Moyenne")}</th></tr></thead>
      <tbody>{lignes.map((l, k) => <tr key={k}><td>{l.classe}</td><td>{reg ? l.matiere : l.niveau}</td><td className="text-end">{reg ? l.pres : l.valides}</td>
        <td className="text-end">{reg ? l.moy : l.admis}</td><td className="text-end fw-semibold">{pourcentage(l.taux)}</td><td className="text-end">{n2(l.moyenne)}</td></tr>)}</tbody>
    </table></div></div>
  )
}

function ReglageSequences({ sequences = [], onEnregistre }) {
  const [choix, setChoix] = useState(null)
  const [etat, setEtat] = useState({ enCours: false, message: "", erreur: "" })
  const actuel = choix ?? sequences
  async function enregistrer() {
    setEtat({ enCours: true, message: "", erreur: "" })
    try {
      await rpc("res_sequences_regionales_regler", { p_sequences: actuel })
      setEtat({ enCours: false, message: t("Séquences enregistrées pour toute la région."), erreur: "" }); setChoix(null); onEnregistre()
    } catch (e) { setEtat({ enCours: false, message: "", erreur: e.message }) }
  }
  return (
    <div className="card no-print"><div className="card-body">
      <h3 className="h6">{t("Séquences des évaluations régionales de la région")}</h3>
      <p className="small text-muted">{t("Les résultats de ces séquences sont calculés pour les classes d'examen de tous les établissements de la région. Une séquence déjà verrouillée dans un établissement reçoit aussitôt sa version officielle.")}</p>
      <div className="d-flex flex-wrap gap-3 mb-2">{[1, 2, 3, 4, 5, 6].map((n) => (
        <div className="form-check" key={n}>
          <input className="form-check-input" type="checkbox" id={`seq-${n}`} checked={actuel.includes(n)}
                 onChange={(e) => setChoix(e.target.checked ? [...actuel, n].sort() : actuel.filter((x) => x !== n))} />
          <label className="form-check-label" htmlFor={`seq-${n}`}>{t("Séquence {v0}", { v0: n })}</label>
        </div>))}</div>
      <Alerte>{etat.erreur}</Alerte>
      {etat.message && <div className="alert alert-success small py-2">{etat.message}</div>}
      <button className="btn btn-primary btn-sm" disabled={etat.enCours || !actuel.length || choix === null} onClick={enregistrer}>{t("Enregistrer")}</button>
    </div></div>
  )
}
