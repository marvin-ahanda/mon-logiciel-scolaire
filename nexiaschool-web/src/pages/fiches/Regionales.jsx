// Historique des fiches statistiques des évaluations régionales (classes d'examen), en lecture seule :
//   enseignant (une fiche par matière) → animateur pédagogique du département → administration (par niveau et matière).
// La saisie manuelle est retirée (migration 0069) : les résultats sont désormais calculés automatiquement à partir des notes
// (Statistiques → Résultats automatiques). Seul le réglage des classes d'examen reste modifiable : il sert à ce calcul.
import { Fragment, useEffect, useState } from "react"
import { Link, Route, Routes, useNavigate, useParams } from "react-router-dom"
import { Alerte, Chargement, useDonnees } from "../../composants/Communs.jsx"
import { alertesER, calculLigne, totaliserER } from "../../lib/fichesRegionales.js"
import { grouper } from "../../lib/fichesStat.js"
import { date, dateHeure } from "../../lib/format.js"
import { useSession } from "../../Session.jsx"
import { rpc } from "../../supabase.js"
import { t } from "../../i18n.jsx"
import BandeauRetraitRegionales from "../../composants/BandeauRetraitRegionales.jsx"
import { EnteteFiche, Statut, logoImage } from "../FichesInternes.jsx"

const STATUTS_H = { brouillon: "Brouillon", terminee: "Terminée (aperçu)", publiee: "Publiée", a_corriger: "À corriger" }
const pc = (v) => (v === null || v === undefined ? "—" : `${String(v).replace(".", ",")} %`)
const nb = (v) => (v === null || v === undefined ? "" : String(v))
const BASE = "/fiches/regionales"

export default function Regionales() {
  return (
    <Routes>
      <Route index element={<Accueil />} />
      <Route path=":campagne/matiere/:matiere" element={<FicheEnseignant />} />
      <Route path=":campagne/departement/:departement" element={<FicheDepartement />} />
      <Route path=":campagne/etablissement" element={<FicheEtablissement />} />
      <Route path="voir/:id" element={<VoirFiche />} />
    </Routes>
  )
}

/** Les deux sous-rubriques des fiches statistiques. */
export function OngletsFiches({ actif }) {
  return (
    <ul className="nav nav-tabs mb-3 onglets-fiches no-print">
      <li className="nav-item"><Link className={`nav-link ${actif === "couverture" ? "active" : ""}`} to="/fiches" data-onglet="couverture">
        {t("Couverture des programmes et assiduité")}</Link></li>
      <li className="nav-item"><Link className={`nav-link ${actif === "regionales" ? "active" : ""}`} to={BASE} data-onglet="regionales">
        {t("Évaluations régionales (historique)")}</Link></li>
    </ul>
  )
}

// ------------------------------------------------------------------------------------------------------
// Tableau au format de la fiche : classe | présents F G T | absents F G T | moyennes ≥ 10 F G T | taux de réussite F G T
// ------------------------------------------------------------------------------------------------------
function EnteteTableau({ colonne }) {
  const th = (x, { key, ...o } = {}) => <th key={key} className="text-center align-middle" {...o}>{x}</th>
  return (
    <thead className="table-light small">
      <tr>{th(colonne, { rowSpan: 2, style: { minWidth: 150 } })}{th(t("Présents"), { colSpan: 3 })}{th(t("Absents"), { colSpan: 3 })}
        {th(t("Moyennes ≥ 10"), { colSpan: 3 })}{th(t("Taux de réussite (%)"), { colSpan: 3 })}</tr>
      <tr>{Array.from({ length: 4 }, (_, k) => [th(t("F"), { key: `f${k}` }), th(t("G"), { key: `g${k}` }), th(t("T"), { key: `t${k}` })])}</tr>
    </thead>
  )
}

function Cellules({ l, onChange, total = false }) {
  const c = calculLigne(l), alertes = total ? [] : alertesER(l)
  const champ = (k, titre) => onChange
    ? <td className={`p-0 ${alertes.includes(k) || (alertes.includes("effectif") && k.startsWith("p")) ? "table-danger" : ""}`}>
        <input type="number" min={0} step={1} inputMode="numeric" className="form-control form-control-sm border-0 text-center champ-fiche bg-transparent" aria-label={titre}
          data-champ={k} value={l[k] ?? ""} onChange={(e) => onChange(k, e.target.value === "" ? null : Math.max(0, Math.floor(Number(e.target.value))))} /></td>
    : <td className="text-center">{nb(l[k])}</td>
  const calc = (v, cl = "") => <td className={`text-center fw-semibold bg-light ${cl}`}>{nb(v)}</td>
  return (<>
    {champ("pres_f", t("Filles présentes"))}{champ("pres_g", t("Garçons présents"))}{calc(c.pres_t)}
    {champ("abs_f", t("Filles absentes"))}{champ("abs_g", t("Garçons absents"))}{calc(c.abs_t)}
    {champ("moy_f", t("Filles ayant une moyenne ≥ 10"))}{champ("moy_g", t("Garçons ayant une moyenne ≥ 10"))}{calc(c.moy_t)}
    <td className="text-center fw-semibold taux text-nowrap">{pc(c.taux_f)}</td><td className="text-center fw-semibold taux text-nowrap">{pc(c.taux_g)}</td>
    <td className="text-center fw-bold taux taux-total text-nowrap">{pc(c.taux_t)}</td>
  </>)
}

function TableauER({ sections, colonne, onChange }) {
  const toutes = sections.flatMap((s) => s.lignes)
  return (
    <div className="table-responsive mb-2"><table className="table table-bordered table-sm align-middle mb-0 tableau-fiche tableau-regionale">
      <EnteteTableau colonne={colonne} />
      <tbody>
        {sections.map((s, i) => <Fragment key={i}>{[
          s.titre && <tr key={`s${i}`} className="table-secondary"><td colSpan={13} className="fw-semibold">{s.titre}</td></tr>,
          ...s.lignes.map((l, k) => <tr key={`${i}-${k}`} data-ligne={l.libelle}><td className="small">{l.libelle}{l.detail && <div className="text-muted small">{l.detail}</div>}</td>
            <Cellules l={l} onChange={onChange && ((champ, v) => onChange(l, champ, v))} /></tr>),
          sections.length > 1 && s.lignes.length > 1 && <tr key={`st${i}`} className="fw-semibold"><td>{t("Sous-total")}</td><Cellules l={totaliserER(s.lignes)} total /></tr>,
        ]}</Fragment>)}
        <tr className="table-light fw-bold ligne-total"><td>{t("TOTAL GÉN.")}</td><Cellules l={totaliserER(toutes)} total /></tr>
      </tbody>
    </table></div>
  )
}

function Exports({ preparer }) {
  const [occupe, setOccupe] = useState(""), [erreur, setErreur] = useState("")
  const lancer = async (type) => {
    setErreur(""); setOccupe(type)
    try { const m = await import("../../lib/fichesRegionales.js"); const f = await preparer(); if (type === "pdf") await m.ficheRegionalePdf(f); else await m.ficheRegionaleExcel(f) }
    catch (e) { setErreur(e.message) } finally { setOccupe("") }
  }
  return (<>
    <button className="btn btn-outline-primary btn-sm" disabled={!!occupe} onClick={() => lancer("pdf")}>{occupe === "pdf" ? t("Préparation…") : t("Télécharger (PDF)")}</button>
    <button className="btn btn-outline-success btn-sm" disabled={!!occupe} onClick={() => lancer("excel")}>{occupe === "excel" ? t("Préparation…") : t("Télécharger (Excel)")}</button>
    {erreur && <span className="text-danger small">{erreur}</span>}</>)
}

const ligneClasse = (l) => ({ ...l, libelle: l.classe, detail: t("{v0} élève(s) : {v1} F, {v2} G", { v0: l.effectif ?? 0, v1: l.effectif_f ?? 0, v2: l.effectif_g ?? 0 }) })

// ------------------------------------------------------------------------------------------------------
// Accueil
// ------------------------------------------------------------------------------------------------------
function Accueil() {
  const [a, erreur] = useDonnees(() => rpc("er_accueil"), [])
  useEffect(() => { if (a) rpc("er_alertes_lues").then(() => window.dispatchEvent(new Event("fiches:maj"))).catch(() => {}) }, [a])
  return (
    <>
      <h1 className="h3 mb-1">{t("Fiches statistiques")}</h1>
      <OngletsFiches actif="regionales" />
      {!a ? <><Alerte>{erreur}</Alerte>{!erreur && <Chargement />}</> : <>
        <BandeauRetraitRegionales />
        {a.departements_animes.length > 0 && <div className="alert alert-info small py-2">{t("Vous êtes animateur pédagogique : ")}<strong>{a.departements_animes.map((d) => d.nom).join(", ")}</strong></div>}
        {!a.campagnes.length && <div className="alert alert-light border">{t("Aucune fiche d'évaluation régionale n'a été établie.")}</div>}
        {a.campagnes.map((c) => (
          <div className="card mb-3 campagne-regionale" key={c.id} data-trimestre={c.trimestre}><div className="card-body">
            <div className="d-flex flex-wrap justify-content-between gap-2 mb-2">
              <h2 className="h5 mb-0">{t("Évaluations régionales — trimestre {v0}", { v0: c.trimestre })}</h2>
              <div className="small">{t("Du {v0} au {v1}", { v0: date(c.ouverture), v1: date(c.cloture) })}</div>
            </div>
            {c.fiches.length > 0 ? <><h3 className="h6">{t("Mes fiches")}</h3>
              <div className="table-responsive"><table className="table table-sm align-middle mb-2 mes-fiches-regionales">
                <thead className="table-light"><tr><th>{t("Matière")}</th><th>{t("Classes d'examen")}</th><th>{t("État")}</th><th /></tr></thead>
                <tbody>{c.fiches.map((f) => (
                  <tr key={f.matiere_id} data-matiere={f.matiere}><td className="fw-semibold">{f.matiere}</td><td>{f.classes.join(", ")}</td>
                    <td><Statut s={f.fiche?.statut || "non_commencee"} />{f.fiche?.statut === "a_corriger" && <div className="small text-warning">{f.fiche.motif_retour}</div>}</td>
                    <td className="text-end">{f.fiche ? <Link className="btn btn-sm btn-outline-secondary" to={`${BASE}/${c.id}/matiere/${f.matiere_id}`}>{t("Voir")}</Link>
                      : <span className="small text-muted">—</span>}</td></tr>))}</tbody>
              </table></div></> : <p className="small text-muted">{t("Vous n'enseignez dans aucune classe d'examen cette année.")}</p>}
            {a.departements_animes.length > 0 && <div className="d-flex flex-wrap gap-2 mb-2">{a.departements_animes.map((d) => (
              <Link key={d.id} className="btn btn-sm btn-outline-primary lien-departement" to={`${BASE}/${c.id}/departement/${d.id}`}>{t("Fiche du département : {v0}", { v0: d.nom })}</Link>))}</div>}
            {a.admin && <Link className="btn btn-sm btn-outline-dark lien-etablissement" to={`${BASE}/${c.id}/etablissement`}>{t("Suivi et fiche de l'établissement")}</Link>}
          </div></div>))}
      </>}
    </>
  )
}

// ------------------------------------------------------------------------------------------------------
// Fiche de l'enseignant (une matière, une ligne par classe d'examen)
// ------------------------------------------------------------------------------------------------------
function FicheEnseignant() {
  const { campagne, matiere } = useParams()
  const { etablissement, logoUrl } = useSession()
  const [f, erreurChargement] = useDonnees(() => rpc("er_fiche_ouvrir", { p_campagne: campagne, p_matiere: matiere }), [campagne, matiere])
  if (!f) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const d = f.donnees
  const lignes = d.lignes.map(ligneClasse)
  const destination = f.departement?.animateur ? t("à {v0}, animateur pédagogique ({v1})", { v0: f.departement.animateur, v1: f.departement.nom }) : t("à l'administration")
  const titre = t("Fiche statistique des résultats de l'évaluation régionale")
  const preparer = async () => ({ etablissement, logo: await logoImage(logoUrl), titre: titre.toUpperCase(), campagne: f.campagne, colonne: t("Classe"),
    sections: [{ lignes }], observations: d.observations, entete: [`${t("Enseignant : ")}${f.enseignant}`, `${t("Matière : ")}${f.matiere}`],
    pied: { gauche: [`${t("Enseignant : ")}${f.enseignant}`, `${t("Matière : ")}${f.matiere}`], chef: "" },
    nom: `${t("evaluation-regionale")} ${f.matiere} T${f.campagne.trimestre} ${f.enseignant}` })
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <Link to={BASE} className="small">{t("← Évaluations régionales")}</Link>
        <div className="d-flex align-items-center gap-2"><Statut s={f.statut} /><Exports preparer={preparer} /></div>
      </div>
      <BandeauRetraitRegionales />
      <div className="card"><div className="card-body fiche-statistique fiche-regionale" data-fiche={f.id}>
        <EnteteFiche titre={titre} campagne={f.campagne} />
        <div className="d-flex flex-wrap gap-3 small mb-2"><span>{t("Enseignant : ")}<strong>{f.enseignant}</strong></span>
          <span>{t("Matière : ")}<strong>{f.matiere}</strong></span>
          {f.departement && <span>{t("Département : ")}<strong>{f.departement.nom}</strong>{f.departement.animateur && ` (${t("animateur : {v0}", { v0: f.departement.animateur })})`}</span>}</div>
        <TableauER colonne={t("Classe")} sections={[{ lignes }]} />
        {d.observations && <p className="small"><strong>{t("Observations : ")}</strong>{d.observations}</p>}
      </div></div>
      <div className="d-flex flex-wrap gap-2 mt-3 no-print actions-fiche">
        {f.statut === "publiee" && <div className="small text-muted">{t("Publiée le {v0}, envoyée {v1}.", { v0: dateHeure(f.publiee_le), v1: f.destinataire === "animateur" ? destination : t("à l'administration") })}</div>}
        {f.statut !== "publiee" && <div className="small text-muted">{t("Fiche non publiée avant le retrait de la saisie manuelle.")}</div>}
      </div>
    </>
  )
}

// ------------------------------------------------------------------------------------------------------
// Animateur pédagogique
// ------------------------------------------------------------------------------------------------------
function FicheDepartement() {
  const { campagne, departement } = useParams()
  const { etablissement, logoUrl } = useSession()
  const [s, erreurChargement] = useDonnees(() => rpc("er_departement_suivi", { p_campagne: campagne, p_departement: departement }), [campagne, departement])
  if (!s) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const obs = s.fiche?.donnees?.observations || ""
  const sections = grouper(s.lignes, (l) => l.matiere).map(([m, ls]) => ({ titre: m, lignes: ls.map((l) => ({ ...ligneClasse(l), detail: l.enseignant })) }))
  const recues = s.attendues.filter((x) => x.fiche?.statut === "publiee").length
  const preparer = async () => ({ etablissement, logo: await logoImage(logoUrl), titre: t("FICHE DES RÉSULTATS DE L'ÉVALUATION RÉGIONALE — DÉPARTEMENT"), campagne: s.campagne,
    colonne: t("Classe (enseignant)"), sections: sections.map((x) => ({ ...x, lignes: x.lignes.map((l) => ({ ...l, libelle: `${l.libelle} (${l.enseignant})` })) })), observations: obs,
    entete: [`${t("Département : ")}${s.departement.nom}`, `${t("Animateur pédagogique : ")}${s.departement.animateur || ""}`],
    pied: { gauche: [`${t("Département : ")}${s.departement.nom}`, `${t("Animateur pédagogique : ")}${s.departement.animateur || ""}`], chef: "" },
    nom: `${t("evaluation-regionale")} ${s.departement.nom} T${s.campagne.trimestre}` })
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <Link to={BASE} className="small">{t("← Évaluations régionales")}</Link>
        <div className="d-flex align-items-center gap-2">{s.fiche && <Statut s={s.fiche.statut} />}<Exports preparer={preparer} /></div>
      </div>
      <h1 className="h4">{t("Évaluations régionales — département : {v0}", { v0: s.departement.nom })} <span className="small text-muted">{t("Trimestre {v0}", { v0: s.campagne.trimestre })}</span></h1>
      <BandeauRetraitRegionales />
      <div className="card mb-3"><div className="card-header fw-semibold">{t("Fiches des enseignants ({v0} reçue(s) sur {v1})", { v0: recues, v1: s.attendues.length })}</div>
        <div className="table-responsive"><table className="table table-sm align-middle mb-0 suivi-departement">
          <thead className="table-light"><tr><th>{t("Enseignant")}</th><th>{t("Matière")}</th><th>{t("Classes d'examen")}</th><th>{t("État")}</th><th /></tr></thead>
          <tbody>{s.attendues.map((x) => (
            <tr key={`${x.enseignant_id}-${x.matiere_id}`} data-enseignant={x.enseignant}><td>{x.enseignant}</td><td>{x.matiere}</td><td className="small">{(x.classes || []).join(", ")}</td>
              <td><Statut s={x.fiche?.statut || "non_commencee"} />{x.fiche?.statut === "a_corriger" && <div className="small text-muted">{x.fiche.motif_retour}</div>}</td>
              <td className="text-end text-nowrap">{x.fiche?.statut === "publiee" &&
                <Link className="btn btn-sm btn-outline-secondary" to={`${BASE}/voir/${x.fiche.id}`}>{t("Voir")}</Link>}</td></tr>))}
            {!s.attendues.length && <tr><td colSpan={5} className="text-muted text-center py-3">{t("Aucun enseignant de ce département n'a de classe d'examen.")}</td></tr>}</tbody>
        </table></div></div>
      <div className="card"><div className="card-body fiche-statistique">
        <EnteteFiche titre={t("Fiche des résultats de l'évaluation régionale — département")} campagne={s.campagne} />
        <div className="small mb-2">{t("Département : ")}<strong>{s.departement.nom}</strong> · {t("Animateur pédagogique : ")}<strong>{s.departement.animateur || "—"}</strong></div>
        {s.lignes.length ? <TableauER colonne={t("Classe (enseignant)")} sections={sections} /> : <p className="text-muted">{t("Aucune fiche publiée pour le moment.")}</p>}
        {obs && <p className="small"><strong>{t("Observations : ")}</strong>{obs}</p>}
      </div></div>
      <div className="d-flex flex-wrap gap-2 mt-3 no-print">
        {s.fiche?.publiee_le && <span className="small text-muted align-self-center">{t("Dernière publication : {v0}", { v0: dateHeure(s.fiche.publiee_le) })}</span>}
      </div>
    </>
  )
}

// ------------------------------------------------------------------------------------------------------
// Administration : fiche de l'établissement (une ligne par niveau d'examen et par matière), ensemble ou par section
// ------------------------------------------------------------------------------------------------------
function FicheEtablissement() {
  const { campagne } = useParams()
  const { etablissement, logoUrl } = useSession()
  const [section, setSection] = useState("")
  const [s, erreurChargement] = useDonnees(() => rpc("er_etablissement_suivi", { p_campagne: campagne, p_section: section || null }), [campagne, section])
  const [filtre, setFiltre] = useState("")
  if (!s) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const obs = s.fiche?.donnees?.observations || ""
  const nomSection = s.section?.libelle
  const titreFiche = nomSection ? t("Résultats des évaluations régionales — section {v0}", { v0: nomSection }) : t("Fiche de synthèse des résultats des évaluations régionales")
  const sections = grouper(s.lignes_par_niveau, (l) => l.niveau).map(([n, ls]) => ({ titre: n,
    lignes: ls.map((l) => ({ ...l, libelle: l.matiere, detail: t("{v0} classe(s) · {v1} élève(s)", { v0: l.classes, v1: l.effectif ?? 0 }) })) }))
  const enseignants = s.enseignants.filter((e) => !filtre || (filtre === "attente" ? e.fiche?.statut !== "publiee" : (e.fiche?.statut || "non_commencee") === filtre))
  const publiees = s.enseignants.filter((e) => e.fiche?.statut === "publiee").length
  const preparer = async () => ({ etablissement, logo: await logoImage(logoUrl), titre: titreFiche.toUpperCase(), campagne: s.campagne,
    colonne: t("Matière"), sections, observations: obs, nom: `${t("evaluations-regionales-etablissement")} ${nomSection || ""} T${s.campagne.trimestre}`,
    pied: { gauche: [], chef: s.chef || "" } })
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <Link to={BASE} className="small">{t("← Évaluations régionales")}</Link>
        <div className="d-flex align-items-center gap-2">{s.fiche && <Statut s={s.fiche.statut} />}<Exports preparer={preparer} /></div>
      </div>
      <h1 className="h4">{t("Évaluations régionales : fiche de l'établissement — trimestre {v0}", { v0: s.campagne.trimestre })}</h1>
      {s.sections.length > 0 && <div className="d-flex flex-wrap align-items-center gap-2 mb-3 no-print choix-section">
        <span className="small fw-semibold">{t("Fiche :")}</span>
        <div className="btn-group btn-group-sm" role="group" aria-label={t("Section")}>
          <button type="button" className={`btn ${!section ? "btn-primary" : "btn-outline-primary"}`} onClick={() => setSection("")}>{t("Ensemble de l'établissement")}</button>
          {s.sections.map((x) => <button key={x.id} type="button" data-section={x.libelle} className={`btn ${section === x.id ? "btn-primary" : "btn-outline-primary"}`} onClick={() => setSection(x.id)}>
            {t("Section {v0}", { v0: x.libelle })}{x.fiche?.statut === "publiee" && " ✓"}</button>)}
        </div>
      </div>}
      <BandeauRetraitRegionales />
      <div className="row g-3 mb-3 no-print">
        <div className="col-lg-5"><div className="card h-100"><div className="card-header fw-semibold">{t("Départements")}</div>
          <div className="table-responsive"><table className="table table-sm align-middle mb-0 suivi-departements">
            <tbody>{s.departements.map((d) => (
              <tr key={d.id} data-departement={d.nom}><td>{d.nom}<div className="small text-muted">{d.animateur ? t("Animateur : {v0}", { v0: d.animateur }) : t("Sans animateur : fiches reçues directement")}</div></td>
                <td>{d.animateur ? <Statut s={d.fiche?.statut || "non_commencee"} /> : <span className="small text-muted">—</span>}
                  {d.fiche?.manquantes?.length > 0 && <div className="small text-warning">{t("{v0} fiche(s) manquante(s)", { v0: d.fiche.manquantes.length })}</div>}</td>
                <td className="text-end"><Link className="btn btn-sm btn-outline-secondary" to={`${BASE}/${campagne}/departement/${d.id}`}>{t("Ouvrir")}</Link></td></tr>))}</tbody>
          </table></div></div></div>
        <div className="col-lg-7"><div className="card h-100"><div className="card-header d-flex justify-content-between align-items-center gap-2">
          <span className="fw-semibold">{t("Enseignants des classes d'examen ({v0} fiche(s) publiée(s) sur {v1})", { v0: publiees, v1: s.enseignants.length })}</span>
          <select className="form-select form-select-sm w-auto" aria-label={t("Filtrer")} value={filtre} onChange={(e) => setFiltre(e.target.value)}>
            <option value="">{t("Toutes")}</option><option value="attente">{t("Pas encore publiées")}</option><option value="publiee">{t("Publiées")}</option><option value="a_corriger">{t("À corriger")}</option></select></div>
          <div className="table-responsive" style={{ maxHeight: 320 }}><table className="table table-sm align-middle mb-0 suivi-enseignants">
            <tbody>{enseignants.map((e, k) => (
              <tr key={k}><td>{e.enseignant}</td><td className="small">{e.matiere} · {(e.classes || []).join(", ")}</td><td><Statut s={e.fiche?.statut || "non_commencee"} />
                {e.fiche?.statut !== "publiee" && s.campagne.etat === "close" && <span className="badge text-bg-danger ms-1">{t("En retard")}</span>}</td>
                <td className="text-end">{e.fiche?.statut === "publiee" && <Link className="btn btn-sm btn-link" to={`${BASE}/voir/${e.fiche.id}`}>{t("Voir")}</Link>}</td></tr>))}</tbody>
          </table></div></div></div>
      </div>
      <div className="card"><div className="card-body fiche-statistique fiche-etablissement-regionale">
        <EnteteFiche titre={titreFiche} campagne={s.campagne} />
        {sections.length ? <TableauER colonne={t("Matière")} sections={sections} /> : <p className="text-muted">{t("Aucune fiche reçue pour le moment (fiches de départements publiées, ou fiches des matières sans animateur).")}</p>}
        {obs && <p className="small"><strong>{t("Observations : ")}</strong>{obs}</p>}
        <div className="d-flex justify-content-end"><div className="text-center small" style={{ minWidth: 240 }}>
          <div className="fw-semibold">{t("Le Chef d'établissement")}</div>
          <div>{s.chef || "—"}</div></div></div>
      </div></div>
      {s.fiche?.publiee_le && <div className="small text-muted mt-2 no-print">{t("Dernière publication : {v0}", { v0: dateHeure(s.fiche.publiee_le) })}</div>}
    </>
  )
}

function VoirFiche() {
  const { id } = useParams()
  const naviguer = useNavigate()
  const { etablissement, logoUrl } = useSession()
  const [f, erreur] = useDonnees(() => rpc("er_fiche_lire", { p_fiche: id }), [id])
  if (!f) return <><Alerte>{erreur}</Alerte>{!erreur && <Chargement />}</>
  const lignes = (f.donnees.lignes || []).map(ligneClasse)
  const titre = t("Fiche statistique des résultats de l'évaluation régionale")
  const preparer = async () => ({ etablissement, logo: await logoImage(logoUrl), titre: titre.toUpperCase(), campagne: f.campagne, colonne: t("Classe"),
    sections: [{ lignes }], observations: f.donnees.observations, entete: [`${t("Enseignant : ")}${f.enseignant}`, `${t("Matière : ")}${f.matiere}`],
    pied: { gauche: [`${t("Enseignant : ")}${f.enseignant}`, `${t("Matière : ")}${f.matiere}`], chef: "" },
    nom: `${t("evaluation-regionale")} ${f.matiere} T${f.campagne.trimestre} ${f.enseignant}` })
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <button className="btn btn-link btn-sm px-0" onClick={() => naviguer(-1)}>{t("← Retour")}</button>
        <div className="d-flex align-items-center gap-2"><Statut s={f.statut} /><Exports preparer={preparer} /></div>
      </div>
      <div className="card"><div className="card-body fiche-statistique fiche-regionale">
        <EnteteFiche titre={titre} campagne={f.campagne} />
        <div className="small mb-2">{t("Enseignant : ")}<strong>{f.enseignant}</strong> · {t("Matière : ")}<strong>{f.matiere}</strong></div>
        <TableauER colonne={t("Classe")} sections={[{ lignes }]} />
        {f.donnees.observations && <p className="small"><strong>{t("Observations : ")}</strong>{f.donnees.observations}</p>}
      </div></div>
      <div className="small text-muted mt-2">{f.historique.map((h, k) => <div key={k}>{dateHeure(h.le)} — {t(STATUTS_H[h.a] || h.a)}{h.par && ` (${h.par})`}{h.motif && ` : ${h.motif}`}</div>)}</div>
    </>
  )
}

// ------------------------------------------------------------------------------------------------------
// Paramètres : campagnes des évaluations régionales, niveaux des classes d'examen
// ------------------------------------------------------------------------------------------------------
export function ParametresRegionales() {
  const [p, erreurChargement, recharger] = useDonnees(() => rpc("er_parametres"), [])
  const [erreur, setErreur] = useState(""), [info, setInfo] = useState("")
  const [niveaux, setNiveaux] = useState(null)
  useEffect(() => { if (p && niveaux === null) setNiveaux(p.niveaux.filter((n) => n.examen).map((n) => n.niveau)) }, [p, niveaux])
  if (!p) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const action = async (f, ok) => { setErreur(""); setInfo(""); try { await f(); setInfo(ok); setNiveaux(null); recharger() } catch (e) { setErreur(e.message) } }
  return (
    <div className="parametres-regionales">
      <h2 className="h5 mt-4">{t("Évaluations régionales")}</h2>
      <BandeauRetraitRegionales />
      <Alerte onFermer={() => setErreur("")}>{erreur}</Alerte>
      {info && <div className="alert alert-success py-2 small">{info}</div>}
      <div className="card mb-3"><div className="card-body niveaux-examen">
        <h3 className="h6">{t("Classes d'examen")}</h3>
        <p className="small text-muted">{t("Les résultats automatiques des évaluations régionales portent sur ces niveaux. Détectés automatiquement : 3e, 1re et Terminale de toutes séries ; Form 5, Lower Sixth et Upper Sixth ; enseignement technique (commercial et industriel), dont la 4e année. Cochez ou décochez les niveaux concernés dans votre établissement.")}</p>
        {!p.niveaux.length && <p className="small text-muted">{t("Aucune classe enregistrée.")}</p>}
        <div className="d-flex flex-wrap gap-3">{p.niveaux.map((n) => <div className="form-check" key={n.niveau} data-niveau={n.niveau}>
          <input className="form-check-input" type="checkbox" id={`ern-${n.niveau}`} checked={(niveaux || []).includes(n.niveau)}
            onChange={() => setNiveaux((niveaux || []).includes(n.niveau) ? niveaux.filter((x) => x !== n.niveau) : [...(niveaux || []), n.niveau])} />
          <label className="form-check-label small" htmlFor={`ern-${n.niveau}`}><strong>{n.niveau}</strong> <span className="text-muted">({n.classes.join(", ")})</span></label></div>)}</div>
        <div className="d-flex gap-2 mt-2">
          <button className="btn btn-sm btn-primary" onClick={() => action(() => rpc("er_niveaux_definir", { p_niveaux: niveaux || [] }), t("Classes d'examen enregistrées."))}>{t("Enregistrer")}</button>
          {p.personnalise && <button className="btn btn-sm btn-outline-secondary" onClick={() => action(() => rpc("er_niveaux_definir", { p_niveaux: null }), t("Détection automatique rétablie."))}>{t("Rétablir la détection automatique")}</button>}
        </div>
      </div></div>
      {p.campagnes.length > 0 && <div className="card mb-3"><div className="card-body">
        <h3 className="h6">{t("Anciennes campagnes de saisie — année {v0}", { v0: p.exercice || "—" })}</h3>
        <div className="table-responsive"><table className="table table-sm align-middle campagnes-regionales">
          <thead className="table-light"><tr><th>{t("Trimestre")}</th><th>{t("Ouverture")}</th><th>{t("Clôture")}</th><th /></tr></thead>
          <tbody>{p.campagnes.map((c) => (
            <tr key={c.id}><td>{c.trimestre}</td><td>{date(c.ouverture)}</td><td>{date(c.cloture)}</td>
              <td className="text-end"><Link className="btn btn-sm btn-outline-secondary" to={BASE}>{t("Consulter les fiches")}</Link></td></tr>))}</tbody>
        </table></div>
      </div></div>}
    </div>
  )
}
