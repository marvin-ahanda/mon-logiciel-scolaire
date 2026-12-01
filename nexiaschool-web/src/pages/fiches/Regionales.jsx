// Fiches statistiques des résultats des évaluations régionales (classes d'examen), trimestre par trimestre :
//   enseignant (une fiche par matière, toutes ses classes d'examen) → animateur pédagogique du département
//   → administration (une ligne par niveau d'examen et par matière, ensemble ou par section) → fiche pour la délégation.
import { Fragment, useEffect, useState } from "react"
import { Link, Route, Routes, useNavigate, useParams } from "react-router-dom"
import { Alerte, Chargement, useDonnees } from "../../composants/Communs.jsx"
import { alertesER, calculLigne, totaliserER } from "../../lib/fichesRegionales.js"
import { grouper } from "../../lib/fichesStat.js"
import { date, dateHeure } from "../../lib/format.js"
import { useSession } from "../../Session.jsx"
import { rpc } from "../../supabase.js"
import { t } from "../../i18n.jsx"
import { EnteteFiche, EtatCampagne, Statut, logoImage } from "../FichesInternes.jsx"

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
        {t("Résultats des évaluations régionales")}</Link></li>
    </ul>
  )
}

// ------------------------------------------------------------------------------------------------------
// Tableau au format de la fiche : classe | présents F G T | absents F G T | moyennes ≥ 10 F G T | taux de réussite F G T
// ------------------------------------------------------------------------------------------------------
function EnteteTableau({ colonne }) {
  const th = (x, o = {}) => <th className="text-center align-middle" {...o}>{x}</th>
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
        <p className="text-muted small">{t("Chaque trimestre, les élèves des classes d'examen composent dans toutes les matières sur les sujets communs de la région. Après correction, chaque enseignant remplit la fiche de sa matière (présents, absents, moyennes ≥ 10, filles et garçons) ; l'animateur pédagogique compile celles de son département ; l'administration établit la fiche de l'établissement.")}</p>
        {a.departements_animes.length > 0 && <div className="alert alert-info small py-2">{t("Vous êtes animateur pédagogique : ")}<strong>{a.departements_animes.map((d) => d.nom).join(", ")}</strong></div>}
        {!a.campagnes.length && <div className="alert alert-light border">{t("Aucune campagne des évaluations régionales n'est ouverte pour le moment.")}
          {a.admin && <> <Link to="/parametres/fiches-statistiques">{t("Ouvrir une campagne (Paramètres → Fiches statistiques)")}</Link></>}</div>}
        {a.campagnes.map((c) => (
          <div className="card mb-3 campagne-regionale" key={c.id} data-trimestre={c.trimestre}><div className="card-body">
            <div className="d-flex flex-wrap justify-content-between gap-2 mb-2">
              <h2 className="h5 mb-0">{t("Évaluations régionales — trimestre {v0}", { v0: c.trimestre })} <EtatCampagne e={c.etat} /></h2>
              <div className="small">{t("Du {v0} au {v1}", { v0: date(c.ouverture), v1: date(c.cloture) })}</div>
            </div>
            {c.fiches.length > 0 ? <><h3 className="h6">{t("Mes fiches")}</h3>
              <div className="table-responsive"><table className="table table-sm align-middle mb-2 mes-fiches-regionales">
                <thead className="table-light"><tr><th>{t("Matière")}</th><th>{t("Classes d'examen")}</th><th>{t("État")}</th><th /></tr></thead>
                <tbody>{c.fiches.map((f) => (
                  <tr key={f.matiere_id} data-matiere={f.matiere}><td className="fw-semibold">{f.matiere}</td><td>{f.classes.join(", ")}</td>
                    <td><Statut s={f.fiche?.statut || "non_commencee"} />{f.fiche?.statut === "a_corriger" && <div className="small text-warning">{f.fiche.motif_retour}</div>}</td>
                    <td className="text-end"><Link className={`btn btn-sm ${f.fiche?.statut === "publiee" ? "btn-outline-secondary" : "btn-primary"}`} to={`${BASE}/${c.id}/matiere/${f.matiere_id}`}>
                      {f.fiche?.statut === "publiee" ? t("Voir") : f.fiche ? t("Continuer") : t("Remplir")}</Link></td></tr>))}</tbody>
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
  const [f, erreurChargement, recharger] = useDonnees(() => rpc("er_fiche_ouvrir", { p_campagne: campagne, p_matiere: matiere }), [campagne, matiere])
  const [d, setD] = useState(null), [erreur, setErreur] = useState(""), [info, setInfo] = useState(""), [occupe, setOccupe] = useState(false)
  useEffect(() => { if (f) setD(f.donnees) }, [f])
  if (!f || !d) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const edition = f.statut === "brouillon" || f.statut === "a_corriger"
  const lignes = d.lignes.map(ligneClasse)
  const majLigne = (l, champ, v) => setD({ ...d, lignes: d.lignes.map((x) => (x.classe_id === l.classe_id ? { ...x, [champ]: v } : x)) })
  async function enregistrer(terminer) {
    setErreur(""); setInfo(""); setOccupe(true)
    try {
      await rpc("er_fiche_enregistrer", { p_fiche: f.id, p_donnees: d, p_terminer: terminer })
      if (!terminer) setInfo(t("Brouillon enregistré."))
      await recharger(); window.scrollTo({ top: 0 })
    } catch (e) { setErreur(e.message); window.scrollTo({ top: 0 }) } finally { setOccupe(false) }
  }
  async function action(nom, ok) {
    setErreur(""); setOccupe(true)
    try { await rpc(nom, { p_fiche: f.id }); if (ok) setInfo(ok); await recharger(); window.dispatchEvent(new Event("fiches:maj")) }
    catch (e) { setErreur(e.message) } finally { setOccupe(false) }
  }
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
        <div className="d-flex align-items-center gap-2"><Statut s={f.statut} />{!edition && <Exports preparer={preparer} />}</div>
      </div>
      <Alerte onFermer={() => setErreur("")}>{erreur}</Alerte>
      {info && <div className="alert alert-success py-2 small">{info}</div>}
      {f.statut === "a_corriger" && <div className="alert alert-warning small"><strong>{t("Fiche renvoyée pour correction : ")}</strong>{f.motif_retour}</div>}
      <div className="card"><div className="card-body fiche-statistique fiche-regionale" data-fiche={f.id}>
        <EnteteFiche titre={titre} campagne={f.campagne} />
        <div className="d-flex flex-wrap gap-3 small mb-2"><span>{t("Enseignant : ")}<strong>{f.enseignant}</strong></span>
          <span>{t("Matière : ")}<strong>{f.matiere}</strong></span>
          {f.departement && <span>{t("Département : ")}<strong>{f.departement.nom}</strong>{f.departement.animateur && ` (${t("animateur : {v0}", { v0: f.departement.animateur })})`}</span>}</div>
        {edition && <p className="small text-muted no-print mb-2">{t("Pour chaque classe d'examen : nombre d'élèves présents et absents à l'épreuve, puis nombre de moyennes supérieures ou égales à 10, filles (F) et garçons (G). Les totaux (T) et les taux de réussite (moyennes ≥ 10 ÷ présents) se calculent automatiquement. Écrivez 0 s'il n'y en a aucun.")}</p>}
        <TableauER colonne={t("Classe")} sections={[{ lignes }]} onChange={edition ? majLigne : null} />
        {edition ? <><label className="form-label small" htmlFor="er-obs">{t("Observations (facultatif)")}</label>
          <textarea id="er-obs" className="form-control form-control-sm mb-3" rows={2} maxLength={2000} value={d.observations || ""} onChange={(e) => setD({ ...d, observations: e.target.value })} /></>
          : d.observations && <p className="small"><strong>{t("Observations : ")}</strong>{d.observations}</p>}
      </div></div>
      <div className="d-flex flex-wrap gap-2 mt-3 no-print actions-fiche">
        {edition && <><button className="btn btn-outline-secondary" disabled={occupe} onClick={() => enregistrer(false)}>{t("Enregistrer le brouillon")}</button>
          <button className="btn btn-primary" disabled={occupe} onClick={() => enregistrer(true)}>{t("Terminer")}</button></>}
        {f.statut === "terminee" && <><div className="alert alert-info small w-100 mb-1">{t("Aperçu : vérifiez la fiche. Une fois publiée, elle sera envoyée {v0} et ne pourra plus être modifiée (sauf renvoi pour correction).", { v0: destination })}</div>
          <button className="btn btn-outline-secondary" disabled={occupe} onClick={() => action("er_fiche_rouvrir")}>{t("Modifier")}</button>
          <button className="btn btn-success" disabled={occupe} onClick={() => confirm(t("Publier la fiche et l'envoyer {v0} ?", { v0: destination })) && action("er_fiche_publier", t("Fiche publiée et envoyée {v0}.", { v0: destination }))}>{t("Publier")}</button></>}
        {f.statut === "publiee" && <div className="small text-muted">{t("Publiée le {v0}, envoyée {v1}.", { v0: dateHeure(f.publiee_le), v1: f.destinataire === "animateur" ? destination : t("à l'administration") })}</div>}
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
  const [s, erreurChargement, recharger] = useDonnees(() => rpc("er_departement_suivi", { p_campagne: campagne, p_departement: departement }), [campagne, departement])
  const [obs, setObs] = useState(null), [apercu, setApercu] = useState(false), [erreur, setErreur] = useState(""), [info, setInfo] = useState(""), [occupe, setOccupe] = useState(false)
  useEffect(() => { if (s && obs === null) setObs(s.fiche?.donnees?.observations || "") }, [s, obs])
  if (!s) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const sections = grouper(s.lignes, (l) => l.matiere).map(([m, ls]) => ({ titre: m, lignes: ls.map((l) => ({ ...ligneClasse(l), detail: l.enseignant })) }))
  const recues = s.attendues.filter((x) => x.fiche?.statut === "publiee").length
  async function renvoyer(x) {
    const motif = prompt(t("Ce qu'il faut corriger (sera transmis à {v0}) :", { v0: x.enseignant }))
    if (!motif) return
    setErreur("")
    try { await rpc("er_fiche_renvoyer", { p_fiche: x.fiche.id, p_motif: motif }); setInfo(t("Fiche renvoyée à {v0} pour correction.", { v0: x.enseignant })); recharger() } catch (e) { setErreur(e.message) }
  }
  async function publier() {
    if (!confirm(t("Publier la fiche du département vers l'administration ?"))) return
    setErreur(""); setOccupe(true)
    try { await rpc("er_departement_publier", { p_campagne: campagne, p_departement: departement, p_observations: obs || "" }); setInfo(t("Fiche du département publiée vers l'administration.")); setApercu(false); recharger() }
    catch (e) { setErreur(e.message) } finally { setOccupe(false) }
  }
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
      <Alerte onFermer={() => setErreur("")}>{erreur}</Alerte>
      {info && <div className="alert alert-success py-2 small">{info}</div>}
      <div className="card mb-3"><div className="card-header fw-semibold">{t("Fiches des enseignants ({v0} reçue(s) sur {v1})", { v0: recues, v1: s.attendues.length })}</div>
        <div className="table-responsive"><table className="table table-sm align-middle mb-0 suivi-departement">
          <thead className="table-light"><tr><th>{t("Enseignant")}</th><th>{t("Matière")}</th><th>{t("Classes d'examen")}</th><th>{t("État")}</th><th /></tr></thead>
          <tbody>{s.attendues.map((x) => (
            <tr key={`${x.enseignant_id}-${x.matiere_id}`} data-enseignant={x.enseignant}><td>{x.enseignant}</td><td>{x.matiere}</td><td className="small">{(x.classes || []).join(", ")}</td>
              <td><Statut s={x.fiche?.statut || "non_commencee"} />{x.fiche?.statut === "a_corriger" && <div className="small text-muted">{x.fiche.motif_retour}</div>}</td>
              <td className="text-end text-nowrap">{x.fiche?.statut === "publiee" && <>
                <Link className="btn btn-sm btn-outline-secondary me-1" to={`${BASE}/voir/${x.fiche.id}`}>{t("Voir")}</Link>
                <button className="btn btn-sm btn-outline-warning btn-renvoyer" onClick={() => renvoyer(x)}>{t("Renvoyer pour correction")}</button></>}</td></tr>))}
            {!s.attendues.length && <tr><td colSpan={5} className="text-muted text-center py-3">{t("Aucun enseignant de ce département n'a de classe d'examen.")}</td></tr>}</tbody>
        </table></div></div>
      <div className="card"><div className="card-body fiche-statistique">
        <EnteteFiche titre={t("Fiche des résultats de l'évaluation régionale — département")} campagne={s.campagne} />
        <div className="small mb-2">{t("Département : ")}<strong>{s.departement.nom}</strong> · {t("Animateur pédagogique : ")}<strong>{s.departement.animateur || "—"}</strong></div>
        {s.lignes.length ? <TableauER colonne={t("Classe (enseignant)")} sections={sections} /> : <p className="text-muted">{t("Aucune fiche publiée pour le moment.")}</p>}
        {apercu ? obs && <p className="small"><strong>{t("Observations : ")}</strong>{obs}</p>
          : <><label className="form-label small no-print" htmlFor="erd-obs">{t("Observations de l'animateur (facultatif)")}</label>
            <textarea id="erd-obs" className="form-control form-control-sm no-print" rows={2} maxLength={2000} value={obs || ""} onChange={(e) => setObs(e.target.value)} /></>}
      </div></div>
      <div className="d-flex flex-wrap gap-2 mt-3 no-print">
        {!apercu ? <button className="btn btn-primary" disabled={!s.lignes.length} onClick={() => setApercu(true)}>{t("Aperçu avant publication")}</button>
          : <><button className="btn btn-outline-secondary" onClick={() => setApercu(false)}>{t("Modifier")}</button>
            <button className="btn btn-success" disabled={occupe} onClick={publier}>{t("Publier vers l'administration")}</button></>}
        {recues < s.attendues.length && <span className="small text-warning align-self-center">{t("{v0} fiche(s) encore attendue(s) : elles seront signalées comme manquantes.", { v0: s.attendues.length - recues })}</span>}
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
  const [s, erreurChargement, recharger] = useDonnees(() => rpc("er_etablissement_suivi", { p_campagne: campagne, p_section: section || null }), [campagne, section])
  const [signatures] = useDonnees(() => import("../../lib/signatures.js").then((m) => m.signaturesEnService()).catch(() => ({})), [])
  const [opts, setOpts] = useState({ signature: true, cachet: true }), [obs, setObs] = useState(null), [filtre, setFiltre] = useState("")
  const [erreur, setErreur] = useState(""), [info, setInfo] = useState(""), [occupe, setOccupe] = useState(false)
  useEffect(() => { setObs(null) }, [section])
  useEffect(() => { if (s && obs === null) setObs(s.fiche?.donnees?.observations || "") }, [s, obs])
  if (!s) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const nomSection = s.section?.libelle
  const titreFiche = nomSection ? t("Résultats des évaluations régionales — section {v0}", { v0: nomSection }) : t("Fiche de synthèse des résultats des évaluations régionales")
  const sections = grouper(s.lignes_par_niveau, (l) => l.niveau).map(([n, ls]) => ({ titre: n,
    lignes: ls.map((l) => ({ ...l, libelle: l.matiere, detail: t("{v0} classe(s) · {v1} élève(s)", { v0: l.classes, v1: l.effectif ?? 0 }) })) }))
  const enseignants = s.enseignants.filter((e) => !filtre || (filtre === "attente" ? e.fiche?.statut !== "publiee" : (e.fiche?.statut || "non_commencee") === filtre))
  const publiees = s.enseignants.filter((e) => e.fiche?.statut === "publiee").length
  const avecSignature = opts.signature && signatures?.signature, avecCachet = opts.cachet && signatures?.cachet
  async function publier() {
    if (!confirm(nomSection ? t("Publier la fiche de la section {v0} ?", { v0: nomSection }) : t("Publier la fiche de l'établissement ?"))) return
    setErreur(""); setOccupe(true)
    try { await rpc("er_etablissement_publier", { p_campagne: campagne, p_options: { signature: !!avecSignature, cachet: !!avecCachet, observations: obs || "", section_id: section || null } })
      setInfo(nomSection ? t("Fiche de la section {v0} publiée.", { v0: nomSection }) : t("Fiche de l'établissement publiée. Elle préremplit la fiche des évaluations régionales à transmettre à la délégation (Délégation → Mes fiches statistiques).")); recharger() }
    catch (e) { setErreur(e.message) } finally { setOccupe(false) }
  }
  const preparer = async () => ({ etablissement, logo: await logoImage(logoUrl), titre: titreFiche.toUpperCase(), campagne: s.campagne,
    colonne: t("Matière"), sections, observations: obs, nom: `${t("evaluations-regionales-etablissement")} ${nomSection || ""} T${s.campagne.trimestre}`,
    pied: { gauche: [], chef: s.chef || "", signature: avecSignature ? signatures.signature : null, cachet: avecCachet ? signatures.cachet : null } })
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <Link to={BASE} className="small">{t("← Évaluations régionales")}</Link>
        <div className="d-flex align-items-center gap-2">{s.fiche && <Statut s={s.fiche.statut} />}<Exports preparer={preparer} /></div>
      </div>
      <h1 className="h4">{t("Évaluations régionales : fiche de l'établissement — trimestre {v0}", { v0: s.campagne.trimestre })} <EtatCampagne e={s.campagne.etat} /></h1>
      {s.sections.length > 0 && <div className="d-flex flex-wrap align-items-center gap-2 mb-3 no-print choix-section">
        <span className="small fw-semibold">{t("Fiche :")}</span>
        <div className="btn-group btn-group-sm" role="group" aria-label={t("Section")}>
          <button type="button" className={`btn ${!section ? "btn-primary" : "btn-outline-primary"}`} onClick={() => setSection("")}>{t("Ensemble de l'établissement")}</button>
          {s.sections.map((x) => <button key={x.id} type="button" data-section={x.libelle} className={`btn ${section === x.id ? "btn-primary" : "btn-outline-primary"}`} onClick={() => setSection(x.id)}>
            {t("Section {v0}", { v0: x.libelle })}{x.fiche?.statut === "publiee" && " ✓"}</button>)}
        </div>
      </div>}
      <Alerte onFermer={() => setErreur("")}>{erreur}</Alerte>
      {info && <div className="alert alert-success py-2 small">{info}</div>}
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
        <label className="form-label small no-print" htmlFor="ere-obs">{t("Observations (facultatif)")}</label>
        <textarea id="ere-obs" className="form-control form-control-sm no-print mb-2" rows={2} maxLength={2000} value={obs || ""} onChange={(e) => setObs(e.target.value)} />
        <div className="d-flex justify-content-end"><div className="text-center small" style={{ minWidth: 240 }}>
          <div className="fw-semibold">{t("Le Chef d'établissement")}</div>
          <div className="d-flex justify-content-center gap-2 my-1" style={{ minHeight: 60 }}>
            {avecCachet && <img src={signatures.cachet.donnees} alt={t("Cachet")} style={{ maxHeight: 70 }} />}
            {avecSignature && <img src={signatures.signature.donnees} alt={t("Signature")} style={{ maxHeight: 60 }} />}</div>
          <div>{s.chef || <Link className="small text-warning no-print avertir-chef" to="/parametres">{t("Nom du chef d'établissement non renseigné : Paramètres → Établissement")}</Link>}</div></div></div>
      </div></div>
      <div className="card mt-3 no-print"><div className="card-body">
        <div className="d-flex flex-wrap gap-3 mb-2">
          <div className="form-check"><input className="form-check-input" type="checkbox" id="ere-sig" checked={opts.signature} onChange={(e) => setOpts({ ...opts, signature: e.target.checked })} />
            <label className="form-check-label" htmlFor="ere-sig">{t("Apposer la signature du chef d'établissement")}</label></div>
          <div className="form-check"><input className="form-check-input" type="checkbox" id="ere-cachet" checked={opts.cachet} onChange={(e) => setOpts({ ...opts, cachet: e.target.checked })} />
            <label className="form-check-label" htmlFor="ere-cachet">{t("Apposer le cachet de l'établissement")}</label></div>
        </div>
        <button className="btn btn-success" disabled={occupe || !sections.length} onClick={publier}>{nomSection ? t("Publier la fiche de la section {v0}", { v0: nomSection }) : t("Publier la fiche de l'établissement")}</button>
        {s.fiche?.publiee_le && <span className="small text-muted ms-2">{t("Dernière publication : {v0}", { v0: dateHeure(s.fiche.publiee_le) })}</span>}
        <div className="small text-muted mt-2">{t("Une fois publiée, elle préremplit la fiche des évaluations régionales à transmettre à la délégation départementale (menu Délégation → Mes fiches statistiques).")}</div>
      </div></div>
    </>
  )
}

function VoirFiche() {
  const { id } = useParams()
  const naviguer = useNavigate()
  const { etablissement, logoUrl } = useSession()
  const [f, erreur, recharger] = useDonnees(() => rpc("er_fiche_lire", { p_fiche: id }), [id])
  const [msg, setMsg] = useState("")
  if (!f) return <><Alerte>{erreur}</Alerte>{!erreur && <Chargement />}</>
  const lignes = (f.donnees.lignes || []).map(ligneClasse)
  const titre = t("Fiche statistique des résultats de l'évaluation régionale")
  async function renvoyer() {
    const motif = prompt(t("Ce qu'il faut corriger (sera transmis à {v0}) :", { v0: f.enseignant }))
    if (!motif) return
    try { await rpc("er_fiche_renvoyer", { p_fiche: f.id, p_motif: motif }); setMsg(t("Fiche renvoyée à {v0} pour correction.", { v0: f.enseignant })); recharger() } catch (e) { setMsg(e.message) }
  }
  const preparer = async () => ({ etablissement, logo: await logoImage(logoUrl), titre: titre.toUpperCase(), campagne: f.campagne, colonne: t("Classe"),
    sections: [{ lignes }], observations: f.donnees.observations, entete: [`${t("Enseignant : ")}${f.enseignant}`, `${t("Matière : ")}${f.matiere}`],
    pied: { gauche: [`${t("Enseignant : ")}${f.enseignant}`, `${t("Matière : ")}${f.matiere}`], chef: "" },
    nom: `${t("evaluation-regionale")} ${f.matiere} T${f.campagne.trimestre} ${f.enseignant}` })
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <button className="btn btn-link btn-sm px-0" onClick={() => naviguer(-1)}>{t("← Retour")}</button>
        <div className="d-flex align-items-center gap-2"><Statut s={f.statut} /><Exports preparer={preparer} />
          {f.niveau === "enseignant" && f.statut === "publiee" && <button className="btn btn-sm btn-outline-warning" onClick={renvoyer}>{t("Renvoyer pour correction")}</button>}</div>
      </div>
      {msg && <div className="alert alert-info py-2 small">{msg}</div>}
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
  const [camp, setCamp] = useState({ trimestre: 1, ouverture: "", cloture: "" }), [niveaux, setNiveaux] = useState(null)
  useEffect(() => { if (p && niveaux === null) setNiveaux(p.niveaux.filter((n) => n.examen).map((n) => n.niveau)) }, [p, niveaux])
  if (!p) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const action = async (f, ok) => { setErreur(""); setInfo(""); try { await f(); setInfo(ok); setNiveaux(null); recharger() } catch (e) { setErreur(e.message) } }
  return (
    <div className="parametres-regionales">
      <h2 className="h5 mt-4">{t("Évaluations régionales")}</h2>
      <p className="small text-muted">{t("Une campagne par trimestre : les enseignants des classes d'examen sont notifiés et remplissent la fiche des résultats de l'évaluation régionale de leur matière ; elle suit le même circuit que les autres fiches (animateur pédagogique, puis administration).")}</p>
      <Alerte onFermer={() => setErreur("")}>{erreur}</Alerte>
      {info && <div className="alert alert-success py-2 small">{info}</div>}
      <div className="card mb-3"><div className="card-body">
        <h3 className="h6">{t("Campagnes des évaluations régionales — année {v0}", { v0: p.exercice || "—" })}</h3>
        <div className="table-responsive"><table className="table table-sm align-middle campagnes-regionales">
          <thead className="table-light"><tr><th>{t("Trimestre")}</th><th>{t("Ouverture")}</th><th>{t("Clôture")}</th><th>{t("État")}</th><th /></tr></thead>
          <tbody>{p.campagnes.map((c) => (
            <tr key={c.id}><td>{c.trimestre}</td><td>{date(c.ouverture)}</td><td>{date(c.cloture)}</td><td><EtatCampagne e={c.etat} /></td>
              <td className="text-end text-nowrap"><button className="btn btn-sm btn-outline-secondary me-1" onClick={() => setCamp({ trimestre: c.trimestre, ouverture: c.ouverture, cloture: c.cloture })}>{t("Modifier")}</button>
                <button className="btn btn-sm btn-outline-danger" onClick={() => confirm(t("Supprimer cette campagne ?")) && action(() => rpc("er_campagne_supprimer", { p_id: c.id }), t("Campagne supprimée."))}>{t("Supprimer")}</button></td></tr>))}
            {!p.campagnes.length && <tr><td colSpan={5} className="text-muted text-center">{t("Aucune campagne.")}</td></tr>}</tbody>
        </table></div>
        <form className="row g-2 align-items-end form-campagne-regionale" onSubmit={(e) => { e.preventDefault(); action(() => rpc("er_campagne_enregistrer", { p_trimestre: Number(camp.trimestre), p_ouverture: camp.ouverture, p_cloture: camp.cloture }),
          t("Campagne des évaluations régionales du trimestre {v0} enregistrée : les enseignants des classes d'examen sont notifiés dès l'ouverture.", { v0: camp.trimestre })) }}>
          <div className="col-sm-3"><label className="form-label small" htmlFor="er-tri">{t("Trimestre")}</label>
            <select id="er-tri" className="form-select form-select-sm" value={camp.trimestre} onChange={(e) => setCamp({ ...camp, trimestre: e.target.value })}>{[1, 2, 3].map((x) => <option key={x}>{x}</option>)}</select></div>
          <div className="col-sm-3"><label className="form-label small" htmlFor="er-ouv">{t("Ouverture")}</label>
            <input id="er-ouv" type="date" required className="form-control form-control-sm" value={camp.ouverture} onChange={(e) => setCamp({ ...camp, ouverture: e.target.value })} /></div>
          <div className="col-sm-3"><label className="form-label small" htmlFor="er-clo">{t("Clôture (fiches attendues jusqu'au)")}</label>
            <input id="er-clo" type="date" required className="form-control form-control-sm" value={camp.cloture} onChange={(e) => setCamp({ ...camp, cloture: e.target.value })} /></div>
          <div className="col-sm-3"><button className="btn btn-primary btn-sm w-100">{t("Enregistrer la campagne")}</button></div>
        </form>
      </div></div>
      <div className="card mb-3"><div className="card-body niveaux-examen">
        <h3 className="h6">{t("Classes d'examen")}</h3>
        <p className="small text-muted">{t("Détectées automatiquement : 3e, 1re et Terminale de toutes séries ; Form 5, Lower Sixth et Upper Sixth ; enseignement technique (commercial et industriel), dont la 4e année. Cochez ou décochez les niveaux concernés dans votre établissement.")}</p>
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
    </div>
  )
}
