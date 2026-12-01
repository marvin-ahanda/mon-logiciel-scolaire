// Fiches statistiques internes (taux de couverture des programmes et des heures, assiduité), trimestre par trimestre :
//   enseignant (une fiche par matière) → animateur pédagogique du département → administration (une ligne par niveau)
//   → fiche pour la délégation (préremplie). Paramètres : campagnes, départements et animateurs, sous-disciplines.
import { Fragment, useEffect, useMemo, useState } from "react"
import { Link, Route, Routes, useNavigate, useParams } from "react-router-dom"
import { Alerte, Chargement, useDonnees } from "../composants/Communs.jsx"
import { lignesEntete } from "../lib/enteteBulletin.js"
import { alertesLigne, grouper, tauxLigne, tauxTotal, totaliser } from "../lib/fichesStat.js"
import { date, dateHeure } from "../lib/format.js"
import { useSession } from "../Session.jsx"
import { rpc } from "../supabase.js"
import { t } from "../i18n.jsx"
import Regionales, { OngletsFiches, ParametresRegionales } from "./fiches/Regionales.jsx"

const STATUTS = { brouillon: ["Brouillon", "secondary"], terminee: ["Terminée (aperçu)", "info"], publiee: ["Publiée", "success"], a_corriger: ["À corriger", "warning"],
                  non_commencee: ["Non commencée", "light"] }
const ETATS_CAMPAGNE = { programmee: ["Programmée", "secondary"], ouverte: ["Ouverte", "success"], close: ["Close", "dark"] }
export const Statut = ({ s }) => { const [l, c] = STATUTS[s] || STATUTS.non_commencee; return <span className={`badge text-bg-${c} ${c === "light" ? "border" : ""}`} data-statut={s}>{t(l)}</span> }
export const EtatCampagne = ({ e }) => { const [l, c] = ETATS_CAMPAGNE[e] || ETATS_CAMPAGNE.close; return <span className={`badge text-bg-${c}`}>{t(l)}</span> }
const pc = (v) => (v === null || v === undefined ? "—" : `${String(v).replace(".", ",")} %`)
const nb = (v) => (v === null || v === undefined ? "" : String(Math.round(Number(v) * 100) / 100).replace(".", ","))
const libelleLigne = (l) => `${l.classe}${l.sous_discipline ? ` — ${l.sous_discipline}` : ""}`

export default function FichesInternes() {
  return (
    <Routes>
      <Route index element={<Accueil />} />
      <Route path="regionales/*" element={<Regionales />} />
      <Route path=":campagne/matiere/:matiere/classe/:classe" element={<FicheEnseignant />} />
      <Route path=":campagne/departement/:departement" element={<FicheDepartement />} />
      <Route path=":campagne/etablissement" element={<FicheEtablissement />} />
      <Route path="voir/:id" element={<VoirFiche />} />
    </Routes>
  )
}

// ------------------------------------------------------------------------------------------------------
// En-tête (comme le bulletin) et tableau au format de la fiche officielle
// ------------------------------------------------------------------------------------------------------
export function EnteteFiche({ titre, campagne }) {
  const { etablissement, logoUrl } = useSession()
  const { gauche, droite, centre } = lignesEntete(etablissement || {})
  const col = (l) => l.map((x, k) => <div key={k} className={x.devise ? "fst-italic" : "fw-semibold"}>{x.texte}</div>)
  return (
    <div className="fiche-entete mb-2">
      <div className="row align-items-start small text-center g-2">
        <div className="col-4">{col(gauche)}</div>
        <div className="col-4">{logoUrl && <img src={logoUrl} alt="" style={{ maxHeight: 70, maxWidth: "100%" }} />}
          <div className="fw-bold mt-1">{centre.nom?.toUpperCase()}</div>
          {centre.devise && <div className="fst-italic">{centre.devise}</div>}
          <div className="text-muted">{[etablissement?.adresse, etablissement?.ville, etablissement?.telephone && `${t("Tél.")} ${etablissement.telephone}`].filter(Boolean).join(" · ")}</div></div>
        <div className="col-4">{col(droite)}</div>
      </div>
      <h1 className="h5 text-center mt-2 mb-1 text-uppercase fiche-titre">{titre}</h1>
      {campagne && <div className="d-flex justify-content-between small fw-semibold"><span>{t("ANNÉE SCOLAIRE : ")}{campagne.exercice}</span><span>{t("TRIMESTRE N° : ")}{campagne.trimestre}</span></div>}
    </div>
  )
}

const PAIRES = [["prevues_t", "prevues_p"], ["faites_t", "faites_p"], ["digit_t", "digit_p"], "lecons", ["heures_dues_t", "heures_dues_p"], ["heures_faites_t", "heures_faites_p"], "heures"]

function EnteteTableau({ colonne }) {
  const th = (x, o = {}) => <th className="text-center align-middle" {...o}>{x}</th>
  return (
    <thead className="table-light small">
      <tr>{th(colonne, { rowSpan: 3, style: { minWidth: 150 } })}{th(t("Taux de couverture des programmes par rapport à l'année — nombre de leçons"), { colSpan: 8 })}
        {th(t("Taux de couverture des heures d'enseignement par rapport à l'année — nombre d'heures"), { colSpan: 6 })}{th(t("Taux d'assiduité"), { colSpan: 2 })}</tr>
      <tr>{[t("Prévues"), t("Faites en présentiel"), t("Digitalisées faites"), "%", t("Dues"), t("Faites"), "%"].map((x, k) => th(x, { colSpan: 2, key: k }))}
        {th(t("Enseignants"), { rowSpan: 2 })}{th(t("Élèves"), { rowSpan: 2 })}</tr>
      <tr>{Array.from({ length: 7 }, (_, k) => [th(t("Théo"), { key: `t${k}` }), th(t("Prat"), { key: `p${k}` })])}</tr>
    </thead>
  )
}

/** Cellules d'une ligne : saisie (champs numériques) ou lecture ; taux calculés. */
function CellulesLigne({ l, total = false, onChange }) {
  const r = total ? tauxTotal(l) : tauxLigne(l)
  const alertes = total ? [] : alertesLigne(l)
  const champ = (k, titre) => onChange
    ? <td className="p-0"><input type="number" min={0} step="any" inputMode="decimal" className="form-control form-control-sm border-0 text-center champ-fiche" aria-label={titre}
        data-champ={k} value={l[k] ?? ""} onChange={(e) => onChange(k, e.target.value === "" ? null : Math.max(0, Number(e.target.value)))} /></td>
    : <td className="text-center">{nb(l[k])}</td>
  const taux = (v, cle) => <td className={`text-center fw-semibold ${alertes.includes(cle) ? "text-danger" : ""}`} title={alertes.includes(cle) ? t("Réalisé supérieur au prévu : vérifiez") : undefined}>{pc(v)}</td>
  const cellules = []
  for (const p of PAIRES) {
    if (p === "lecons") cellules.push(taux(r.lecons_t, "lecons_t"), taux(r.lecons_p, "lecons_p"))
    else if (p === "heures") cellules.push(taux(r.heures_t, "heures_t"), taux(r.heures_p, "heures_p"))
    else cellules.push(champ(p[0], `${p[0]}`), champ(p[1], `${p[1]}`))
  }
  const assiduite = (cle, v, titre) => onChange
    ? <td className="p-0 text-center"><input type="number" min={0} step="any" className="form-control form-control-sm border-0 text-center champ-fiche" aria-label={titre} title={titre}
        placeholder={t("h abs.")} data-champ={cle} value={l[cle] ?? ""} onChange={(e) => onChange(cle, e.target.value === "" ? null : Math.max(0, Number(e.target.value)))} />
        <div className="small fw-semibold">{pc(v)}</div></td>
    : <td className="text-center fw-semibold">{pc(v)}</td>
  cellules.push(assiduite("abs_enseignant", r.assiduite_enseignant, t("Heures d'absence de l'enseignant")),
                assiduite("abs_eleves", r.assiduite_eleves, t("Heures d'absence des élèves pendant ces cours (cumul de la classe)")))
  return <>{cellules.map((c, i) => <Fragment key={i}>{c}</Fragment>)}</>
}

/** Tableau complet : sections (ex. par matière), lignes, sous-totaux, total général. */
function TableauFiche({ sections, colonne, onChange }) {
  const toutes = sections.flatMap((s) => s.lignes)
  return (
    <div className="table-responsive mb-2"><table className="table table-bordered table-sm align-middle mb-0 tableau-fiche">
      <EnteteTableau colonne={colonne} />
      <tbody>
        {sections.map((s, i) => <Fragment key={i}>{[
          s.titre && <tr key={`s${i}`} className="table-secondary"><td colSpan={17} className="fw-semibold">{s.titre}</td></tr>,
          ...s.lignes.map((l, k) => <tr key={`${i}-${k}`} data-ligne={l.libelle}><td className="small">{l.libelle}{l.detail && <div className="text-muted small">{l.detail}</div>}</td>
            <CellulesLigne l={l} onChange={onChange && ((champ, v) => onChange(l, champ, v))} /></tr>),
          sections.length > 1 && s.lignes.length > 1 && <tr key={`st${i}`} className="fw-semibold"><td>{t("Sous-total")}</td><CellulesLigne l={totaliser(s.lignes)} total /></tr>,
        ]}</Fragment>)}
        <tr className="table-light fw-bold ligne-total"><td>{t("TOTAL GÉN.")}</td><CellulesLigne l={totaliser(toutes)} total /></tr>
      </tbody>
    </table></div>
  )
}

async function exporter(type, f) {
  const m = await import("../lib/fichesStatPdf.js")
  if (type === "pdf") await m.ficheStatistiquePdf(f); else await m.ficheStatistiqueExcel(f)
}
function Exports({ preparer }) {
  const [occupe, setOccupe] = useState(""), [erreur, setErreur] = useState("")
  const lancer = async (type) => { setErreur(""); setOccupe(type); try { await exporter(type, await preparer()) } catch (e) { setErreur(e.message) } finally { setOccupe("") } }
  return (<>
    <button className="btn btn-outline-primary btn-sm" disabled={!!occupe} onClick={() => lancer("pdf")}>{occupe === "pdf" ? t("Préparation…") : t("Télécharger (PDF)")}</button>
    <button className="btn btn-outline-success btn-sm" disabled={!!occupe} onClick={() => lancer("excel")}>{occupe === "excel" ? t("Préparation…") : t("Télécharger (Excel)")}</button>
    {erreur && <span className="text-danger small">{erreur}</span>}</>)
}
export const logoImage = async (url) => (await import("../lib/bulletinPdf.js")).image(url)

// ------------------------------------------------------------------------------------------------------
// Accueil : campagnes, mes fiches, départements animés, fiche de l'établissement
// ------------------------------------------------------------------------------------------------------
function Accueil() {
  const [a, erreur] = useDonnees(() => rpc("fs_accueil"), [])
  useEffect(() => { if (a) rpc("fs_alertes_lues").then(() => window.dispatchEvent(new Event("fiches:maj"))).catch(() => {}) }, [a])
  if (!a) return <><h1 className="h3 mb-1">{t("Fiches statistiques")}</h1><OngletsFiches actif="couverture" /><Alerte>{erreur}</Alerte>{!erreur && <Chargement />}</>
  return (
    <>
      <h1 className="h3 mb-1">{t("Fiches statistiques")}</h1>
      <OngletsFiches actif="couverture" />
      <p className="text-muted small">{t("Taux de couverture des programmes et des heures d'enseignement, assiduité : chaque enseignant remplit une fiche par matière ; l'animateur pédagogique compile celles de son département ; l'administration établit la fiche de l'établissement.")}</p>
      {a.departements_animes.length > 0 && <div className="alert alert-info small py-2">{t("Vous êtes animateur pédagogique : ")}<strong>{a.departements_animes.map((d) => d.nom).join(", ")}</strong></div>}
      {!a.campagnes.length && <div className="alert alert-light border">{t("Aucune campagne de fiches statistiques n'est ouverte pour le moment.")}
        {a.admin && <> <Link to="/parametres/fiches-statistiques">{t("Ouvrir une campagne (Paramètres → Fiches statistiques)")}</Link></>}</div>}
      {a.campagnes.map((c) => (
        <div className="card mb-3 campagne-fiches" key={c.id} data-trimestre={c.trimestre}><div className="card-body">
          <div className="d-flex flex-wrap justify-content-between gap-2 mb-2">
            <h2 className="h5 mb-0">{t("Trimestre {v0}", { v0: c.trimestre })} <EtatCampagne e={c.etat} /></h2>
            <div className="small">{t("Du {v0} au {v1}", { v0: date(c.ouverture), v1: date(c.cloture) })}</div>
          </div>
          {c.fiches.length > 0 && <><h3 className="h6">{t("Mes fiches")}</h3>
            <div className="table-responsive"><table className="table table-sm align-middle mb-2 mes-fiches">
              <thead className="table-light"><tr><th>{t("Classe")}</th><th>{t("Matière")}</th><th>{t("Élèves")}</th><th>{t("État")}</th><th /></tr></thead>
              <tbody>{c.fiches.map((f) => (
                <tr key={`${f.matiere_id}-${f.classe_id}`} data-matiere={f.matiere} data-classe={f.classe}><td className="fw-semibold">{f.classe}</td><td>{f.matiere}</td><td>{f.effectif}</td>
                  <td><Statut s={f.fiche?.statut || "non_commencee"} />{f.fiche?.statut === "a_corriger" && <div className="small text-warning">{f.fiche.motif_retour}</div>}</td>
                  <td className="text-end"><Link className={`btn btn-sm ${f.fiche?.statut === "publiee" ? "btn-outline-secondary" : "btn-primary"}`} to={`/fiches/${c.id}/matiere/${f.matiere_id}/classe/${f.classe_id}`}>
                    {f.fiche?.statut === "publiee" ? t("Voir") : f.fiche ? t("Continuer") : t("Remplir")}</Link></td></tr>))}</tbody>
            </table></div></>}
          {a.departements_animes.length > 0 && <div className="d-flex flex-wrap gap-2 mb-2">{a.departements_animes.map((d) => (
            <Link key={d.id} className="btn btn-sm btn-outline-primary lien-departement" to={`/fiches/${c.id}/departement/${d.id}`}>{t("Fiche du département : {v0}", { v0: d.nom })}</Link>))}</div>}
          {a.admin && <Link className="btn btn-sm btn-outline-dark lien-etablissement" to={`/fiches/${c.id}/etablissement`}>{t("Suivi et fiche de l'établissement")}</Link>}
        </div></div>))}
    </>
  )
}

// ------------------------------------------------------------------------------------------------------
// Fiche de l'enseignant (une matière, une ligne par classe, sous-disciplines facultatives)
// ------------------------------------------------------------------------------------------------------
function FicheEnseignant() {
  const { campagne, matiere, classe } = useParams()
  const { profil, etablissement, logoUrl } = useSession()
  const [f, erreurChargement, recharger] = useDonnees(() => rpc("fs_fiche_ouvrir", { p_campagne: campagne, p_matiere: matiere, p_classe: classe }), [campagne, matiere, classe])
  const [d, setD] = useState(null), [erreur, setErreur] = useState(""), [info, setInfo] = useState(""), [occupe, setOccupe] = useState(false)
  useEffect(() => { if (f) setD(f.donnees) }, [f])
  const classes = useMemo(() => Object.fromEntries((f?.classes || []).map((c) => [c.classe_id, c])), [f])
  if (!f || !d) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const sd = f.sous_disciplines_matiere || []
  const edition = f.statut === "brouillon" || f.statut === "a_corriger"
  const lignes = d.lignes.map((l) => ({ ...l, effectif: classes[l.classe_id]?.effectif ?? l.effectif, classe: classes[l.classe_id]?.classe ?? l.classe,
                                        libelle: libelleLigne({ ...l, classe: classes[l.classe_id]?.classe ?? l.classe }), detail: t("{v0} élève(s)", { v0: classes[l.classe_id]?.effectif ?? l.effectif ?? 0 }) }))
  const majLigne = (l, champ, v) => setD({ ...d, lignes: d.lignes.map((x) => (x.classe_id === l.classe_id && (x.sous_discipline || "") === (l.sous_discipline || "") ? { ...x, [champ]: v } : x)) })
  const vide = (classe_id, sous_discipline = "") => ({ classe_id, sous_discipline, prevues_t: null, prevues_p: null, faites_t: null, faites_p: null, digit_t: null, digit_p: null,
    heures_dues_t: null, heures_dues_p: null, heures_faites_t: null, heures_faites_p: null, abs_enseignant: null, abs_eleves: null })
  function basculerSousDisciplines(actif) {
    if (actif) {
      const nouvelles = f.classes.flatMap((c) => {
        const existantes = d.lignes.filter((x) => x.classe_id === c.classe_id)
        if (existantes.some((x) => x.sous_discipline)) return existantes
        const base = existantes[0] || vide(c.classe_id)
        return sd.map((s, k) => (k === 0 ? { ...base, sous_discipline: s } : vide(c.classe_id, s)))
      })
      setD({ ...d, sous_disciplines: true, lignes: nouvelles })
    } else {
      if (d.lignes.some((x) => x.sous_discipline) && !confirm(t("Regrouper les sous-disciplines en une seule ligne par classe ? Les valeurs seront additionnées."))) return
      setD({ ...d, sous_disciplines: false, lignes: f.classes.map((c) => {
        const ls = d.lignes.filter((x) => x.classe_id === c.classe_id), r = vide(c.classe_id)
        for (const k of Object.keys(r)) if (k !== "classe_id" && k !== "sous_discipline") r[k] = ls.every((x) => x[k] === null || x[k] === undefined) ? null : ls.reduce((a, x) => a + (Number(x[k]) || 0), 0)
        return r
      }) })
    }
  }
  async function enregistrer(terminer) {
    setErreur(""); setInfo(""); setOccupe(true)
    try {
      await rpc("fs_fiche_enregistrer", { p_fiche: f.id, p_donnees: d, p_terminer: terminer })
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
  const preparer = async () => ({ etablissement, logo: await logoImage(logoUrl), titre: t("FICHE DE SYNTHÈSE STATISTIQUE DE L'ENSEIGNANT"), campagne: f.campagne,
    colonne: t("Classes"), sections: [{ lignes }], observations: d.observations,
    pied: { gauche: [`${t("Enseignant : ")}${f.enseignant}`, `${t("Matière : ")}${f.matiere}`, `${t("Classe : ")}${f.classe}`], chef: "" }, nom: `${t("fiche-statistique")} ${f.classe} ${f.matiere} T${f.campagne.trimestre} ${f.enseignant}` })
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <Link to="/fiches" className="small">{t("← Fiches statistiques")}</Link>
        <div className="d-flex align-items-center gap-2"><Statut s={f.statut} />{!edition && <Exports preparer={preparer} />}</div>
      </div>
      <Alerte onFermer={() => setErreur("")}>{erreur}</Alerte>
      {info && <div className="alert alert-success py-2 small">{info}</div>}
      {f.statut === "a_corriger" && <div className="alert alert-warning small"><strong>{t("Fiche renvoyée pour correction : ")}</strong>{f.motif_retour}</div>}
      <div className="card"><div className="card-body fiche-statistique" data-fiche={f.id}>
        <EnteteFiche titre={t("Fiche de synthèse statistique de l'enseignant")} campagne={f.campagne} />
        <div className="d-flex flex-wrap gap-3 small mb-2"><span>{t("Enseignant : ")}<strong>{f.enseignant || `${profil?.nom} ${profil?.prenom}`}</strong></span>
          <span>{t("Classe : ")}<strong>{f.classe}</strong> ({t("{v0} élève(s)", { v0: f.classes?.[0]?.effectif ?? 0 })})</span>
          <span>{t("Matière : ")}<strong>{f.matiere}</strong></span>
          {f.departement && <span>{t("Département : ")}<strong>{f.departement.nom}</strong>{f.departement.animateur && ` (${t("animateur : {v0}", { v0: f.departement.animateur })})`}</span>}</div>
        {edition && sd.length > 0 && <div className="form-check form-switch mb-2 no-print">
          <input className="form-check-input" type="checkbox" role="switch" id="fs-sd" checked={!!d.sous_disciplines} onChange={(e) => basculerSousDisciplines(e.target.checked)} />
          <label className="form-check-label" htmlFor="fs-sd">{t("Détailler par sous-discipline ({v0})", { v0: sd.join(" ; ") })}</label></div>}
        {edition && <p className="small text-muted no-print mb-2">{t("Valeurs cumulées depuis la rentrée : leçons prévues et heures dues pour l'année, leçons et heures faites jusqu'à ce jour. Les taux et les totaux se calculent automatiquement. Assiduité : indiquez les heures d'absence (enseignant ; élèves pendant vos cours).")}</p>}
        <TableauFiche colonne={t("Classes")} sections={[{ lignes }]} onChange={edition ? majLigne : null} />
        {edition && <div className="small text-muted mb-2 no-print aide-appel">{t("Appel de ce trimestre (toutes matières) : ")}
          {f.classes.map((c) => t("{v0} : {v1} h d'absence ({v2} élève(s))", { v0: c.classe, v1: c.appel?.heures ?? 0, v2: c.appel?.eleves ?? 0 })).join(" · ")}</div>}
        {edition ? <><label className="form-label small" htmlFor="fs-obs">{t("Observations (facultatif)")}</label>
          <textarea id="fs-obs" className="form-control form-control-sm mb-3" rows={2} maxLength={2000} value={d.observations || ""} onChange={(e) => setD({ ...d, observations: e.target.value })} /></>
          : d.observations && <p className="small"><strong>{t("Observations : ")}</strong>{d.observations}</p>}
        <div className="d-flex justify-content-between small mt-3"><div><div>{t("Enseignant : ")}{f.enseignant}</div><div>{t("Matière : ")}{f.matiere}</div></div>
          <div className="text-center fw-semibold">{t("Le Chef d'établissement")}</div></div>
      </div></div>
      <div className="d-flex flex-wrap gap-2 mt-3 no-print actions-fiche">
        {edition && <><button className="btn btn-outline-secondary" disabled={occupe} onClick={() => enregistrer(false)}>{t("Enregistrer le brouillon")}</button>
          <button className="btn btn-primary" disabled={occupe} onClick={() => enregistrer(true)}>{t("Terminer")}</button></>}
        {f.statut === "terminee" && <><div className="alert alert-info small w-100 mb-1">{t("Aperçu : vérifiez la fiche. Une fois publiée, elle sera envoyée {v0} et ne pourra plus être modifiée (sauf renvoi pour correction).", { v0: destination })}</div>
          <button className="btn btn-outline-secondary" disabled={occupe} onClick={() => action("fs_fiche_rouvrir")}>{t("Modifier")}</button>
          <button className="btn btn-success" disabled={occupe} onClick={() => confirm(t("Publier la fiche et l'envoyer {v0} ?", { v0: destination })) && action("fs_fiche_publier", t("Fiche publiée et envoyée {v0}.", { v0: destination }))}>{t("Publier")}</button></>}
        {f.statut === "publiee" && <div className="small text-muted">{t("Publiée le {v0}, envoyée {v1}.", { v0: dateHeure(f.publiee_le), v1: f.destinataire === "animateur" ? destination : t("à l'administration") })}</div>}
      </div>
    </>
  )
}

// ------------------------------------------------------------------------------------------------------
// Animateur pédagogique : fiches reçues, renvoi pour correction, compilation du département, publication
// ------------------------------------------------------------------------------------------------------
function FicheDepartement() {
  const { campagne, departement } = useParams()
  const { etablissement, logoUrl } = useSession()
  const [s, erreurChargement, recharger] = useDonnees(() => rpc("fs_departement_suivi", { p_campagne: campagne, p_departement: departement }), [campagne, departement])
  const [obs, setObs] = useState(null), [apercu, setApercu] = useState(false), [erreur, setErreur] = useState(""), [info, setInfo] = useState(""), [occupe, setOccupe] = useState(false)
  useEffect(() => { if (s && obs === null) setObs(s.fiche?.donnees?.observations || "") }, [s, obs])
  if (!s) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const sections = grouper(s.lignes, (l) => l.matiere).map(([m, ls]) => ({ titre: m, lignes: ls.map((l) => ({ ...l, libelle: libelleLigne(l), detail: l.enseignant })) }))
  const recues = s.attendues.filter((x) => x.fiche?.statut === "publiee").length
  async function renvoyer(x) {
    const motif = prompt(t("Ce qu'il faut corriger (sera transmis à {v0}) :", { v0: x.enseignant }))
    if (!motif) return
    setErreur("")
    try { await rpc("fs_fiche_renvoyer", { p_fiche: x.fiche.id, p_motif: motif }); setInfo(t("Fiche renvoyée à {v0} pour correction.", { v0: x.enseignant })); recharger() } catch (e) { setErreur(e.message) }
  }
  async function publier() {
    if (!confirm(t("Publier la fiche du département vers l'administration ?"))) return
    setErreur(""); setOccupe(true)
    try { await rpc("fs_departement_publier", { p_campagne: campagne, p_departement: departement, p_observations: obs || "" }); setInfo(t("Fiche du département publiée vers l'administration.")); setApercu(false); recharger() }
    catch (e) { setErreur(e.message) } finally { setOccupe(false) }
  }
  const preparer = async () => ({ etablissement, logo: await logoImage(logoUrl), titre: t("FICHE DE SYNTHÈSE STATISTIQUE DU DÉPARTEMENT"), campagne: s.campagne, colonne: t("Classes (enseignant)"),
    sections: sections.map((x) => ({ ...x, lignes: x.lignes.map((l) => ({ ...l, libelle: `${l.libelle} (${l.enseignant})` })) })), observations: obs,
    pied: { gauche: [`${t("Département : ")}${s.departement.nom}`, `${t("Animateur pédagogique : ")}${s.departement.animateur || ""}`], chef: "" },
    nom: `${t("fiche-statistique")} ${s.departement.nom} T${s.campagne.trimestre}` })
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <Link to="/fiches" className="small">{t("← Fiches statistiques")}</Link>
        <div className="d-flex align-items-center gap-2">{s.fiche && <Statut s={s.fiche.statut} />}<Exports preparer={preparer} /></div>
      </div>
      <h1 className="h4">{t("Département : {v0}", { v0: s.departement.nom })} <span className="small text-muted">{t("Trimestre {v0}", { v0: s.campagne.trimestre })}</span></h1>
      <Alerte onFermer={() => setErreur("")}>{erreur}</Alerte>
      {info && <div className="alert alert-success py-2 small">{info}</div>}
      <div className="card mb-3"><div className="card-header fw-semibold">{t("Fiches des enseignants ({v0} reçue(s) sur {v1})", { v0: recues, v1: s.attendues.length })}</div>
        <div className="table-responsive"><table className="table table-sm align-middle mb-0 suivi-departement">
          <thead className="table-light"><tr><th>{t("Enseignant")}</th><th>{t("Matière")}</th><th>{t("Classe")}</th><th>{t("État")}</th><th /></tr></thead>
          <tbody>{s.attendues.map((x) => (
            <tr key={`${x.enseignant_id}-${x.matiere_id}-${x.classe_id}`} data-enseignant={x.enseignant} data-classe={x.classe}><td>{x.enseignant}</td><td>{x.matiere}</td><td>{x.classe}</td>
              <td><Statut s={x.fiche?.statut || "non_commencee"} />{x.fiche?.statut === "a_corriger" && <div className="small text-muted">{x.fiche.motif_retour}</div>}</td>
              <td className="text-end text-nowrap">{x.fiche?.statut === "publiee" && <>
                <Link className="btn btn-sm btn-outline-secondary me-1" to={`/fiches/voir/${x.fiche.id}`}>{t("Voir")}</Link>
                <button className="btn btn-sm btn-outline-warning btn-renvoyer" onClick={() => renvoyer(x)}>{t("Renvoyer pour correction")}</button></>}</td></tr>))}
            {!s.attendues.length && <tr><td colSpan={5} className="text-muted text-center py-3">{t("Aucun enseignant n'est affecté aux matières de ce département.")}</td></tr>}</tbody>
        </table></div></div>
      <div className="card"><div className="card-body fiche-statistique">
        <EnteteFiche titre={t("Fiche de synthèse statistique du département")} campagne={s.campagne} />
        <div className="small mb-2">{t("Département : ")}<strong>{s.departement.nom}</strong> · {t("Animateur pédagogique : ")}<strong>{s.departement.animateur || "—"}</strong></div>
        {s.lignes.length ? <TableauFiche colonne={t("Classes (enseignant)")} sections={sections} /> : <p className="text-muted">{t("Aucune fiche publiée pour le moment.")}</p>}
        {apercu ? obs && <p className="small"><strong>{t("Observations : ")}</strong>{obs}</p>
          : <><label className="form-label small no-print" htmlFor="fd-obs">{t("Observations de l'animateur (facultatif)")}</label>
            <textarea id="fd-obs" className="form-control form-control-sm no-print" rows={2} maxLength={2000} value={obs || ""} onChange={(e) => setObs(e.target.value)} /></>}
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
// Administration : suivi général et fiche de l'établissement (une ligne par niveau et par discipline)
// ------------------------------------------------------------------------------------------------------
function FicheEtablissement() {
  const { campagne } = useParams()
  const { etablissement, logoUrl } = useSession()
  const [section, setSection] = useState("")
  const [s, erreurChargement, recharger] = useDonnees(() => rpc("fs_etablissement_suivi", { p_campagne: campagne, p_section: section || null }), [campagne, section])
  const [signatures] = useDonnees(() => import("../lib/signatures.js").then((m) => m.signaturesEnService()).catch(() => ({})), [])
  const [opts, setOpts] = useState({ signature: true, cachet: true }), [obs, setObs] = useState(null), [filtre, setFiltre] = useState("")
  const [erreur, setErreur] = useState(""), [info, setInfo] = useState(""), [occupe, setOccupe] = useState(false)
  useEffect(() => { setObs(null) }, [section])
  useEffect(() => { if (s && obs === null) setObs(s.fiche?.donnees?.observations || "") }, [s, obs])
  if (!s) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const nomSection = s.section?.libelle
  const titreFiche = nomSection ? t("Fiche de synthèse statistique — section {v0}", { v0: nomSection }) : t("Fiche de synthèse statistique de l'établissement")
  const sections = grouper(s.lignes_par_niveau, (l) => l.matiere).map(([m, ls]) => ({ titre: m,
    lignes: ls.map((l) => ({ ...l, libelle: l.niveau, detail: t("{v0} classe(s) · {v1} élève(s)", { v0: l.classes, v1: l.effectif ?? 0 }) })) }))
  const enseignants = s.enseignants.filter((e) => !filtre || (filtre === "attente" ? e.statut !== "publiee" : e.statut === filtre))
  const publiees = s.enseignants.filter((e) => e.statut === "publiee").length
  const avecSignature = opts.signature && signatures?.signature, avecCachet = opts.cachet && signatures?.cachet
  async function publier() {
    if (!confirm(nomSection ? t("Publier la fiche de la section {v0} ?", { v0: nomSection }) : t("Publier la fiche de l'établissement ?"))) return
    setErreur(""); setOccupe(true)
    try { await rpc("fs_etablissement_publier", { p_campagne: campagne, p_options: { signature: !!avecSignature, cachet: !!avecCachet, observations: obs || "", section_id: section || null } })
      setInfo(nomSection ? t("Fiche de la section {v0} publiée.", { v0: nomSection }) : t("Fiche de l'établissement publiée. Elle préremplit désormais la fiche à transmettre à la délégation (Délégation → Mes fiches statistiques).")); recharger() }
    catch (e) { setErreur(e.message) } finally { setOccupe(false) }
  }
  const preparer = async () => ({ etablissement, logo: await logoImage(logoUrl), titre: titreFiche.toUpperCase(), campagne: s.campagne,
    colonne: t("Niveaux"), sections, observations: obs, nom: `${t("fiche-statistique-etablissement")} ${nomSection || ""} T${s.campagne.trimestre}`,
    pied: { gauche: [], chef: s.chef || "", signature: avecSignature ? signatures.signature : null, cachet: avecCachet ? signatures.cachet : null } })
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <Link to="/fiches" className="small">{t("← Fiches statistiques")}</Link>
        <div className="d-flex align-items-center gap-2">{s.fiche && <Statut s={s.fiche.statut} />}<Exports preparer={preparer} /></div>
      </div>
      <h1 className="h4">{t("Fiche de l'établissement — trimestre {v0}", { v0: s.campagne.trimestre })} <EtatCampagne e={s.campagne.etat} /></h1>
      {s.sections.length > 0 && <div className="d-flex flex-wrap align-items-center gap-2 mb-3 no-print choix-section">
        <span className="small fw-semibold">{t("Fiche :")}</span>
        <div className="btn-group btn-group-sm" role="group" aria-label={t("Section")}>
          <button type="button" className={`btn ${!section ? "btn-primary" : "btn-outline-primary"}`} onClick={() => setSection("")}>{t("Ensemble de l'établissement")}</button>
          {s.sections.map((x) => <button key={x.id} type="button" data-section={x.libelle} className={`btn ${section === x.id ? "btn-primary" : "btn-outline-primary"}`} onClick={() => setSection(x.id)}>
            {t("Section {v0}", { v0: x.libelle })}{x.fiche?.statut === "publiee" && " ✓"}</button>)}
        </div>
        <span className="small text-muted">{t("Chaque section (francophone, anglophone, technique…) a sa propre fiche ; les sections se règlent dans Paramètres → Sections.")}</span>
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
                <td className="text-end"><Link className="btn btn-sm btn-outline-secondary" to={`/fiches/${campagne}/departement/${d.id}`}>{t("Ouvrir")}</Link></td></tr>))}</tbody>
          </table></div></div></div>
        <div className="col-lg-7"><div className="card h-100"><div className="card-header d-flex justify-content-between align-items-center gap-2">
          <span className="fw-semibold">{t("Enseignants ({v0} fiche(s) publiée(s) sur {v1})", { v0: publiees, v1: s.enseignants.length })}</span>
          <select className="form-select form-select-sm w-auto" aria-label={t("Filtrer")} value={filtre} onChange={(e) => setFiltre(e.target.value)}>
            <option value="">{t("Toutes")}</option><option value="attente">{t("Pas encore publiées")}</option><option value="publiee">{t("Publiées")}</option><option value="a_corriger">{t("À corriger")}</option></select></div>
          <div className="table-responsive" style={{ maxHeight: 320 }}><table className="table table-sm align-middle mb-0 suivi-enseignants">
            <tbody>{enseignants.map((e, k) => (
              <tr key={k}><td>{e.enseignant}</td><td className="small">{e.matiere} · {e.classe}</td><td><Statut s={e.statut} />
                {e.statut !== "publiee" && s.campagne.etat === "close" && <span className="badge text-bg-danger ms-1">{t("En retard")}</span>}</td>
                <td className="text-end">{e.fiche_id && e.statut === "publiee" && <Link className="btn btn-sm btn-link" to={`/fiches/voir/${e.fiche_id}`}>{t("Voir")}</Link>}</td></tr>))}</tbody>
          </table></div></div></div>
      </div>
      <div className="card"><div className="card-body fiche-statistique fiche-etablissement">
        <EnteteFiche titre={titreFiche} campagne={s.campagne} />
        {sections.length ? <TableauFiche colonne={t("Niveaux")} sections={sections} /> : <p className="text-muted">{t("Aucune fiche reçue pour le moment (fiches de départements publiées, ou fiches des matières sans animateur).")}</p>}
        <label className="form-label small no-print" htmlFor="fe-obs">{t("Observations (facultatif)")}</label>
        <textarea id="fe-obs" className="form-control form-control-sm no-print mb-2" rows={2} maxLength={2000} value={obs || ""} onChange={(e) => setObs(e.target.value)} />
        <div className="d-flex justify-content-end"><div className="text-center small" style={{ minWidth: 240 }}>
          <div className="fw-semibold">{t("Le Chef d'établissement")}</div>
          <div className="d-flex justify-content-center gap-2 my-1" style={{ minHeight: 60 }}>
            {avecCachet && <img src={signatures.cachet.donnees} alt={t("Cachet")} style={{ maxHeight: 70 }} />}
            {avecSignature && <img src={signatures.signature.donnees} alt={t("Signature")} style={{ maxHeight: 60 }} />}</div>
          <div>{s.chef || <Link className="small text-warning no-print avertir-chef" to="/parametres">{t("Nom du chef d'établissement non renseigné : Paramètres → Établissement")}</Link>}</div></div></div>
      </div></div>
      <div className="card mt-3 no-print"><div className="card-body">
        <div className="d-flex flex-wrap gap-3 mb-2">
          <div className="form-check"><input className="form-check-input" type="checkbox" id="fe-sig" checked={opts.signature} onChange={(e) => setOpts({ ...opts, signature: e.target.checked })} />
            <label className="form-check-label" htmlFor="fe-sig">{t("Apposer la signature du chef d'établissement")}</label></div>
          <div className="form-check"><input className="form-check-input" type="checkbox" id="fe-cachet" checked={opts.cachet} onChange={(e) => setOpts({ ...opts, cachet: e.target.checked })} />
            <label className="form-check-label" htmlFor="fe-cachet">{t("Apposer le cachet de l'établissement")}</label></div>
        </div>
        {signatures && (!signatures.signature || !signatures.cachet) && <div className="small text-muted mb-2">{t("Signature ou cachet non importé : ")}
          <Link to="/parametres/signatures">{t("Paramètres → Signature et cachet")}</Link></div>}
        <button className="btn btn-success" disabled={occupe || !sections.length} onClick={publier}>{nomSection ? t("Publier la fiche de la section {v0}", { v0: nomSection }) : t("Publier la fiche de l'établissement")}</button>
        {s.fiche?.publiee_le && <span className="small text-muted ms-2">{t("Dernière publication : {v0}", { v0: dateHeure(s.fiche.publiee_le) })}</span>}
        <div className="small text-muted mt-2">{t("Une fois publiée, elle préremplit la fiche à transmettre à la délégation départementale (menu Délégation → Mes fiches statistiques).")}</div>
      </div></div>
    </>
  )
}

// ------------------------------------------------------------------------------------------------------
// Lecture d'une fiche d'enseignant (animateur, administration)
// ------------------------------------------------------------------------------------------------------
function VoirFiche() {
  const { id } = useParams()
  const naviguer = useNavigate()
  const { etablissement, logoUrl } = useSession()
  const [f, erreur, recharger] = useDonnees(() => rpc("fs_fiche_lire", { p_fiche: id }), [id])
  const [msg, setMsg] = useState("")
  if (!f) return <><Alerte>{erreur}</Alerte>{!erreur && <Chargement />}</>
  const lignes = (f.donnees.lignes || []).map((l) => ({ ...l, libelle: libelleLigne(l), detail: t("{v0} élève(s)", { v0: l.effectif ?? 0 }) }))
  async function renvoyer() {
    const motif = prompt(t("Ce qu'il faut corriger (sera transmis à {v0}) :", { v0: f.enseignant }))
    if (!motif) return
    try { await rpc("fs_fiche_renvoyer", { p_fiche: f.id, p_motif: motif }); setMsg(t("Fiche renvoyée à {v0} pour correction.", { v0: f.enseignant })); recharger() } catch (e) { setMsg(e.message) }
  }
  const preparer = async () => ({ etablissement, logo: await logoImage(logoUrl), titre: t("FICHE DE SYNTHÈSE STATISTIQUE DE L'ENSEIGNANT"), campagne: f.campagne, colonne: t("Classes"),
    sections: [{ lignes }], observations: f.donnees.observations, pied: { gauche: [`${t("Enseignant : ")}${f.enseignant}`, `${t("Matière : ")}${f.matiere}`], chef: "" },
    nom: `${t("fiche-statistique")} ${f.matiere} T${f.campagne.trimestre} ${f.enseignant}` })
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <button className="btn btn-link btn-sm px-0" onClick={() => naviguer(-1)}>{t("← Retour")}</button>
        <div className="d-flex align-items-center gap-2"><Statut s={f.statut} /><Exports preparer={preparer} />
          {f.niveau === "enseignant" && f.statut === "publiee" && <button className="btn btn-sm btn-outline-warning" onClick={renvoyer}>{t("Renvoyer pour correction")}</button>}</div>
      </div>
      {msg && <div className="alert alert-info py-2 small">{msg}</div>}
      <div className="card"><div className="card-body fiche-statistique">
        <EnteteFiche titre={t("Fiche de synthèse statistique de l'enseignant")} campagne={f.campagne} />
        <div className="small mb-2">{t("Enseignant : ")}<strong>{f.enseignant}</strong> · {t("Matière : ")}<strong>{f.matiere}</strong></div>
        <TableauFiche colonne={t("Classes")} sections={[{ lignes }]} />
        {f.donnees.observations && <p className="small"><strong>{t("Observations : ")}</strong>{f.donnees.observations}</p>}
      </div></div>
      <div className="small text-muted mt-2">{f.historique.map((h, k) => <div key={k}>{dateHeure(h.le)} — {t(STATUTS[h.a]?.[0] || h.a)}{h.par && ` (${h.par})`}{h.motif && ` : ${h.motif}`}</div>)}</div>
    </>
  )
}

// ------------------------------------------------------------------------------------------------------
// Paramètres → Fiches statistiques : campagnes, départements et animateurs, sous-disciplines
// ------------------------------------------------------------------------------------------------------
export function ParametresFiches() {
  const [p, erreurChargement, recharger] = useDonnees(() => rpc("fs_parametres"), [])
  const [erreur, setErreur] = useState(""), [info, setInfo] = useState("")
  const [camp, setCamp] = useState({ trimestre: 1, ouverture: "", cloture: "" }), [dep, setDep] = useState(null)
  if (!p) return <><Alerte>{erreurChargement}</Alerte>{!erreurChargement && <Chargement />}</>
  const matiere = (id) => p.matieres.find((m) => m.id === id)?.libelle || "?"
  const action = async (f, ok) => { setErreur(""); setInfo(""); try { await f(); setInfo(ok); recharger() } catch (e) { setErreur(e.message) } }
  const sansDepartement = p.matieres.filter((m) => !m.departement_id)
  return (
    <>
      <h2 className="h5">{t("Fiches statistiques")} — {t("Couverture des programmes et assiduité")}</h2>
      <p className="small text-muted">{t("Ouvrez une campagne par trimestre : chaque enseignant ayant une classe est notifié. Les fiches des enseignants vont à l'animateur pédagogique de leur département, puis à l'administration.")}</p>
      <Alerte onFermer={() => setErreur("")}>{erreur}</Alerte>
      {info && <div className="alert alert-success py-2 small">{info}</div>}
      <div className="card mb-3"><div className="card-body">
        <h3 className="h6">{t("Campagnes de l'année {v0}", { v0: p.exercice || "—" })}</h3>
        <div className="table-responsive"><table className="table table-sm align-middle campagnes-fiches">
          <thead className="table-light"><tr><th>{t("Trimestre")}</th><th>{t("Ouverture")}</th><th>{t("Clôture")}</th><th>{t("État")}</th><th /></tr></thead>
          <tbody>{p.campagnes.map((c) => (
            <tr key={c.id}><td>{c.trimestre}</td><td>{date(c.ouverture)}</td><td>{date(c.cloture)}</td><td><EtatCampagne e={c.etat} /></td>
              <td className="text-end text-nowrap"><button className="btn btn-sm btn-outline-secondary me-1" onClick={() => setCamp({ trimestre: c.trimestre, ouverture: c.ouverture, cloture: c.cloture })}>{t("Modifier")}</button>
                <button className="btn btn-sm btn-outline-danger" onClick={() => confirm(t("Supprimer cette campagne ?")) && action(() => rpc("fs_campagne_supprimer", { p_id: c.id }), t("Campagne supprimée."))}>{t("Supprimer")}</button></td></tr>))}
            {!p.campagnes.length && <tr><td colSpan={5} className="text-muted text-center">{t("Aucune campagne.")}</td></tr>}</tbody>
        </table></div>
        <form className="row g-2 align-items-end" onSubmit={(e) => { e.preventDefault(); action(() => rpc("fs_campagne_enregistrer", { p_trimestre: Number(camp.trimestre), p_ouverture: camp.ouverture, p_cloture: camp.cloture }),
          t("Campagne du trimestre {v0} enregistrée : les enseignants concernés sont notifiés dès l'ouverture.", { v0: camp.trimestre })) }}>
          <div className="col-sm-3"><label className="form-label small" htmlFor="fc-tri">{t("Trimestre")}</label>
            <select id="fc-tri" className="form-select form-select-sm" value={camp.trimestre} onChange={(e) => setCamp({ ...camp, trimestre: e.target.value })}>{[1, 2, 3].map((x) => <option key={x}>{x}</option>)}</select></div>
          <div className="col-sm-3"><label className="form-label small" htmlFor="fc-ouv">{t("Ouverture")}</label>
            <input id="fc-ouv" type="date" required className="form-control form-control-sm" value={camp.ouverture} onChange={(e) => setCamp({ ...camp, ouverture: e.target.value })} /></div>
          <div className="col-sm-3"><label className="form-label small" htmlFor="fc-clo">{t("Clôture (fiches attendues jusqu'au)")}</label>
            <input id="fc-clo" type="date" required className="form-control form-control-sm" value={camp.cloture} onChange={(e) => setCamp({ ...camp, cloture: e.target.value })} /></div>
          <div className="col-sm-3"><button className="btn btn-primary btn-sm w-100">{t("Enregistrer la campagne")}</button></div>
        </form>
      </div></div>

      <div className="card mb-3"><div className="card-body">
        <h3 className="h6">{t("Départements et animateurs pédagogiques")}</h3>
        <p className="small text-muted">{t("Un département regroupe une ou plusieurs matières (ex. « Sciences » : SVT et PCT). Son animateur pédagogique, quel que soit son rôle, reçoit et compile les fiches de ses enseignants. Sans animateur, les fiches vont directement à l'administration.")}</p>
        <div className="table-responsive"><table className="table table-sm align-middle departements-fiches">
          <thead className="table-light"><tr><th>{t("Département")}</th><th>{t("Matières")}</th><th>{t("Animateur pédagogique")}</th><th /></tr></thead>
          <tbody>{p.departements.map((d) => (
            <tr key={d.id} data-departement={d.nom}><td>{d.nom}</td><td className="small">{d.matieres.map(matiere).join(", ")}</td><td>{d.animateur || <span className="text-muted">—</span>}</td>
              <td className="text-end text-nowrap"><button className="btn btn-sm btn-outline-secondary me-1" onClick={() => setDep({ ...d })}>{t("Modifier")}</button>
                <button className="btn btn-sm btn-outline-danger" onClick={() => confirm(t("Supprimer le département « {v0} » ?", { v0: d.nom })) && action(() => rpc("fs_departement_supprimer", { p_id: d.id }), t("Département supprimé."))}>{t("Supprimer")}</button></td></tr>))}</tbody>
        </table></div>
        {sansDepartement.length > 0 && <div className="small text-warning mb-2">{t("Matières sans département (fiches envoyées à l'administration) : {v0}", { v0: sansDepartement.map((m) => m.libelle).join(", ") })}</div>}
        {!dep && <button className="btn btn-sm btn-outline-primary" onClick={() => setDep({ nom: "", matieres: [], animateur_id: "" })}>{t("+ Nouveau département")}</button>}
        {dep && <form className="border rounded p-2 mt-2 edition-departement" onSubmit={(e) => { e.preventDefault()
            action(async () => { await rpc("fs_departement_enregistrer", { p: { ...dep, animateur_id: dep.animateur_id || null } }); setDep(null) }, t("Département enregistré.")) }}>
          <div className="row g-2">
            <div className="col-md-4"><label className="form-label small" htmlFor="fd-nom">{t("Nom du département")}</label>
              <input id="fd-nom" className="form-control form-control-sm" required maxLength={100} value={dep.nom} onChange={(e) => setDep({ ...dep, nom: e.target.value })} /></div>
            <div className="col-md-4"><label className="form-label small" htmlFor="fd-anim">{t("Animateur pédagogique")}</label>
              <select id="fd-anim" className="form-select form-select-sm" value={dep.animateur_id || ""} onChange={(e) => setDep({ ...dep, animateur_id: e.target.value })}>
                <option value="">{t("— Aucun —")}</option>{p.personnels.map((x) => <option key={x.id} value={x.id}>{x.nom}</option>)}</select></div>
            <div className="col-12"><div className="small fw-semibold">{t("Matières")}</div>
              {p.matieres.map((m) => <div className="form-check form-check-inline" key={m.id}>
                <input className="form-check-input" type="checkbox" id={`fdm-${m.id}`} checked={dep.matieres.includes(m.id)}
                  onChange={() => setDep({ ...dep, matieres: dep.matieres.includes(m.id) ? dep.matieres.filter((x) => x !== m.id) : [...dep.matieres, m.id] })} />
                <label className="form-check-label small" htmlFor={`fdm-${m.id}`}>{m.libelle}</label></div>)}</div>
          </div>
          <div className="d-flex gap-2 mt-2"><button className="btn btn-sm btn-primary">{t("Enregistrer")}</button><button type="button" className="btn btn-sm btn-outline-secondary" onClick={() => setDep(null)}>{t("Annuler")}</button></div>
        </form>}
      </div></div>

      <div className="card mb-3"><div className="card-body">
        <h3 className="h6">{t("Sous-disciplines par matière")}</h3>
        <p className="small text-muted">{t("Facultatives : l'enseignant peut détailler sa fiche par sous-discipline (ex. Français : Orthographe / Vocabulaire / Conjugaison / Grammaire ; Expression écrite / Expression orale ; Lecture méthodique / Lecture suivie). Une par ligne.")}</p>
        <div className="row g-3">{p.matieres.map((m) => <SousDisciplines key={m.id} m={m} onEnregistre={(l) => action(() => rpc("fs_sous_disciplines_definir", { p_matiere: m.id, p_liste: l }), t("Sous-disciplines de {v0} enregistrées.", { v0: m.libelle }))} />)}</div>
      </div></div>
      <ParametresRegionales />
    </>
  )
}

function SousDisciplines({ m, onEnregistre }) {
  const [texte, setTexte] = useState((m.sous_disciplines || []).join("\n"))
  return (
    <div className="col-md-6 col-xl-4" data-matiere={m.libelle}><label className="form-label small fw-semibold" htmlFor={`sd-${m.id}`}>{m.libelle}</label>
      <textarea id={`sd-${m.id}`} className="form-control form-control-sm" rows={3} value={texte} onChange={(e) => setTexte(e.target.value)} placeholder={t("Aucune")} />
      <button className="btn btn-sm btn-outline-primary mt-1" onClick={() => onEnregistre(texte.split("\n").map((x) => x.trim()).filter(Boolean))}>{t("Enregistrer")}</button></div>
  )
}
