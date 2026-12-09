// Éléments partagés du pilotage institutionnel : sélecteurs, statuts, indicateurs, lecture d'une fiche, notifications.
import { useEffect, useState } from "react"
import { Link, useNavigate } from "react-router-dom"
import { Alerte, Chargement, useDonnees } from "../../composants/Communs.jsx"
import { dateHeure, date } from "../../lib/format.js"
import { CHAMPS_HEURES, CHAMPS_LECONS, COULEURS_STATUT, INDICATEURS, INDICATEURS_ER, MENTION_FORMULES, periode, regrouperNotifications, statutFiche, tauxLigne } from "../../lib/institution.js"
import { calculLigne, totaliserER } from "../../lib/fichesRegionales.js"
import { rpc, supabase, verifier } from "../../supabase.js"
import { campagneDeLaPeriode, periodeParDefaut } from "../../lib/periodeDelegation.js"
import { usePeriode } from "./Periode.jsx"
import { locale, t } from "../../i18n.jsx"

export const nombre = (v) => (v === null || v === undefined ? "—" : v === "na" ? "NA" : new Intl.NumberFormat(locale(), { maximumFractionDigits: 2 }).format(v))
export const taux = (v) => (v === null || v === undefined ? "—" : `${nombre(v)} %`)

export function BadgeStatut({ statut }) {
  return <span className={`badge text-bg-${COULEURS_STATUT[statut] || "secondary"}`}>{statutFiche(statut)}</span>
}

/** Région puis département filtré par région (référentiel actif, lu depuis le serveur). */
export function ChoixLocalisation({ valeur, onChange, departementRequis = true, idPrefixe = "loc", requis = true }) {
  const [regions, setRegions] = useState([]), [departements, setDepartements] = useState([])
  useEffect(() => {
    supabase.from("inst_regions").select("id, nom").order("nom").then((r) => setRegions(r.data || []))
  }, [])
  useEffect(() => {
    if (!valeur?.region_id) return setDepartements([])
    supabase.from("inst_departements").select("id, nom").eq("region_id", valeur.region_id).order("nom").then((r) => setDepartements(r.data || []))
  }, [valeur?.region_id])
  return (
    <div className="row g-2">
      <div className="col-sm-6"><label className="form-label" htmlFor={`${idPrefixe}-region`}>{t("Région")}</label>
        <select className="form-select" id={`${idPrefixe}-region`} value={valeur?.region_id || ""} required={requis}
                onChange={(e) => onChange({ region_id: e.target.value, departement_id: "" })}>
          <option value="">{t("— Choisir —")}</option>
          {regions.map((r) => <option key={r.id} value={r.id}>{r.nom}</option>)}
        </select></div>
      {departementRequis && <div className="col-sm-6"><label className="form-label" htmlFor={`${idPrefixe}-dep`}>{t("Département")}</label>
        <select className="form-select" id={`${idPrefixe}-dep`} value={valeur?.departement_id || ""} required={requis} disabled={!valeur?.region_id}
                onChange={(e) => onChange({ ...valeur, departement_id: e.target.value })}>
          <option value="">{t("— Choisir —")}</option>
          {departements.map((d) => <option key={d.id} value={d.id}>{d.nom}</option>)}
        </select></div>}
    </div>
  )
}

/**
 * Campagnes d'un niveau et campagne de la période de travail commune (Periode.jsx). Les niveaux suivis par la délégation
 * sont lus dans la liste partagée (aucun nouvel appel) ; changer de campagne change la période de toutes les rubriques.
 */
export function useCampagnes(niveau) {
  const ctx = usePeriode()
  const partagees = ctx.campagnesParNiveau?.[niveau]
  const [propres, erreur] = useDonnees(() => (ctx.niveaux.includes(niveau) ? Promise.resolve(null) : rpc("inst_campagnes_lire", { p_niveau: niveau })), [niveau])
  const campagnes = partagees || propres
  const periodeTravail = ctx.periode || (campagnes ? periodeParDefaut([campagnes]) : null)
  const campagne = campagneDeLaPeriode(campagnes || [], periodeTravail)
  const setId = (id) => { const c = (campagnes || []).find((x) => x.id === id); if (c) ctx.setPeriode({ exercice: c.exercice, periode: c.periode }) }
  return { campagnes: campagnes || [], charge: !!campagnes, erreur: erreur || ctx.erreur, id: campagne?.id || "", setId, campagne, periode: periodeTravail }
}

/** Sélecteur de période (campagnes du niveau). Sans campagne pour la période de travail : le dit, sans en choisir une autre en silence. */
export function SelecteurCampagne({ campagnes, id, setId, periode: p, charge = true, vide }) {
  if (!charge) return null
  if (!campagnes.length) return vide || <div className="alert alert-light border small mb-3">{t("Aucune campagne n'est encore configurée. Le titulaire de la délégation la crée dans « Campagnes et formules ».")} <Link to="/institution/campagnes">{t("Ouvrir « Campagnes et formules »")}</Link></div>
  const c = campagnes.find((x) => x.id === id)
  return (
    <>
      <div className="d-flex flex-wrap align-items-center gap-2 mb-2">
        <label className="small text-muted" htmlFor="sel-campagne">{t("Période")}</label>
        <select className="form-select form-select-sm w-auto" id="sel-campagne" value={id} onChange={(e) => setId(e.target.value)}>
          {!c && p && <option value="">{`${p.exercice} — ${periode(p.periode)} (${t("aucune campagne")})`}</option>}
          {campagnes.map((x) => <option key={x.id} value={x.id}>{`${x.exercice} — ${periode(x.periode)}${x.type === "regionale" ? ` — ${t("Évaluations régionales")}` : ""}`}</option>)}
        </select>
        {c && <span className="small text-muted">{t("Échéance : ")}{date(c.echeance_effective)}{c.prolongation ? ` (${t("prolongée")})` : ""}</span>}
      </div>
      {!c && p && <div className="alert alert-light border small mb-3">{t("Aucune campagne n'est fixée pour le {v0} {v1} dans cette rubrique. Choisissez une autre période ci-dessus, ou fixez-la dans « Campagnes et formules ».", { v0: periode(p.periode), v1: p.exercice })} <Link to="/institution/campagnes">{t("Ouvrir « Campagnes et formules »")}</Link></div>}
    </>
  )
}

/** Tableau des indicateurs (taux pondérés, nombre de lignes ou de fiches comptées, manquants). */
export function TableIndicateurs({ indicateurs, consolide = false, formulesValidees = true }) {
  const regionale = !!indicateurs && "reussite_total" in indicateurs
  return (
    <div className="table-responsive">
      <table className="table table-sm align-middle mb-2">
        <thead><tr><th>{t("Indicateur")}</th><th className="text-end">{regionale ? t("Moyennes ≥ 10 (présence : présents)") : t("Réalisé")}</th>
          <th className="text-end">{regionale ? t("Présents (présence : inscrits à l'épreuve)") : t("Prévu / dû")}</th>
          <th className="text-end">{t("Taux")}</th><th className="text-end">{consolide ? t("Fiches comptées") : t("Lignes comptées")}</th>
          <th className="text-end">{t("Manquantes")}</th></tr></thead>
        <tbody>{(regionale ? INDICATEURS_ER : INDICATEURS).map(([k, l]) => {
          const x = indicateurs?.[k] || {}
          return <tr key={k}><td>{t(l)}</td><td className="text-end">{nombre(x.num)}</td><td className="text-end">{nombre(x.den)}</td>
            <td className="text-end fw-semibold">{taux(x.taux)}</td><td className="text-end">{nombre(consolide ? x.fiches : x.lignes)}</td>
            <td className="text-end">{nombre(consolide ? x.fiches_sans_donnee : x.manquantes)}</td></tr>
        })}</tbody>
      </table>
      {!formulesValidees && <p className="small text-muted mb-0">{t(MENTION_FORMULES)}</p>}
    </div>
  )
}

export function ListeAnomalies({ anomalies = [] }) {
  if (!anomalies.length) return <p className="small text-success mb-0">{t("Aucune anomalie détectée.")}</p>
  const classe = { bloquant: "danger", alerte: "warning", info: "secondary" }
  return (
    <ul className="list-unstyled small mb-0">{anomalies.map((a, i) => (
      <li key={i} className="mb-1"><span className={`badge text-bg-${classe[a.niveau]} me-2`}>{a.niveau === "bloquant" ? t("Bloquant") : a.niveau === "alerte" ? t("À vérifier") : t("Information")}</span>{a.message}</li>))}
    </ul>
  )
}

/** Lecture d'une fiche publiée (version) : synthèse, indicateurs, lignes, assiduité, observations. */
export function VueFiche({ donnees, indicateurs }) {
  if (!donnees) return null
  if (donnees.type === "regionale") return <VueRegionale donnees={donnees} indicateurs={indicateurs} />
  const ind = indicateurs?.indicateurs || {}, s = indicateurs?.synthese || {}
  const dig = indicateurs?.inclure_digitalise !== false
  return (
    <>
      <div className="row g-2 mb-3">{[["eleves", "Élèves"], ["enseignants", "Enseignants"], ["classes", "Classes"], ["disciplines", "Disciplines"]].map(([k, l]) => (
        <div className="col-6 col-md-3" key={k}><div className="border rounded p-2 text-center"><div className="h5 mb-0">{nombre(s[k])}</div><div className="small text-muted">{t(l)}</div></div></div>))}
      </div>
      <TableIndicateurs indicateurs={ind} formulesValidees={indicateurs?.formules_validees} />
      {(donnees.periodes_manquantes || []).length > 0 && <div className="alert alert-warning small">{t("Bilan annuel : trimestres non publiés, non cumulés : {v0}", { v0: donnees.periodes_manquantes.map(periode).join(", ") })}</div>}
      <h3 className="h6 mt-3">{t("Couverture des programmes et heures")}</h3>
      <div className="table-responsive"><table className="table table-sm table-bordered small align-middle">
        <thead className="table-light"><tr><th>{t("Classe")}</th><th>{t("Discipline")}</th><th>{t("Enseignant")}</th>
          {[...CHAMPS_LECONS, ...CHAMPS_HEURES].map(([k, l]) => <th key={k} className="text-end">{t(l)}</th>)}
          <th className="text-end">{t("% théorie")}</th><th className="text-end">{t("% pratique")}</th></tr></thead>
        <tbody>{(donnees.lignes || []).map((l, i) => (
          <tr key={i}><td>{l.classe}</td><td>{l.discipline}</td><td>{l.enseignant}</td>
            {[...CHAMPS_LECONS, ...CHAMPS_HEURES].map(([k]) => <td key={k} className="text-end">{nombre(l[k])}</td>)}
            <td className="text-end">{taux(tauxLigne(l, dig ? ["faites_t", "digit_t"] : ["faites_t"], "prevues_t"))}</td>
            <td className="text-end">{taux(tauxLigne(l, dig ? ["faites_p", "digit_p"] : ["faites_p"], "prevues_p"))}</td></tr>))}
        </tbody></table></div>
      {donnees.observations && <><h3 className="h6">{t("Observations")}</h3><p className="small" style={{ whiteSpace: "pre-wrap" }}>{donnees.observations}</p></>}
      {donnees.difficultes && <><h3 className="h6">{t("Difficultés")}</h3><p className="small" style={{ whiteSpace: "pre-wrap" }}>{donnees.difficultes}</p></>}
      {donnees.recommandations && <><h3 className="h6">{t("Recommandations")}</h3><p className="small" style={{ whiteSpace: "pre-wrap" }}>{donnees.recommandations}</p></>}
    </>
  )
}

/** Historique des statuts et commentaires horodatés d'une fiche. */
export function HistoriqueFiche({ fiche }) {
  return (
    <div className="row g-3">
      <div className="col-lg-6"><h3 className="h6">{t("Historique des statuts")}</h3>
        <ul className="list-unstyled small mb-0">{(fiche.historique || []).map((h, i) => (
          <li key={i} className="mb-1"><span className="text-muted">{dateHeure(h.le)}</span> — {statutFiche(h.a)}{h.motif ? ` · ${h.motif}` : ""}</li>))}</ul></div>
      <div className="col-lg-6"><h3 className="h6">{t("Commentaires")}</h3>
        {!(fiche.commentaires || []).length && <p className="small text-muted">{t("Aucun commentaire.")}</p>}
        <ul className="list-unstyled small mb-0">{(fiche.commentaires || []).map((c, i) => (
          <li key={i} className={`mb-2 p-2 rounded border ${c.type === "correction" ? "border-warning" : ""}`}>
            <div className="text-muted">{dateHeure(c.le)} · {c.auteur} · {t("version")} {c.version}{c.type === "correction" ? ` · ${t("Demande de correction")}` : ""}</div>
            <div style={{ whiteSpace: "pre-wrap" }}>{c.texte}</div>
            {(c.elements || []).length > 0 && <div className="text-muted">{t("Éléments concernés : ")}{c.elements.join(", ")}</div>}
          </li>))}</ul></div>
    </div>
  )
}

/** Notifications internes de l'espace (établissement ou délégation). Ouvrir la liste vaut lecture : les notifications sont
 *  marquées lues aussitôt (la bulle et les compteurs disparaissent) ; les nouvelles restent en gras jusqu'au prochain affichage. */
/**
 * Liste des notifications.
 * Délégations : la liste ouverte, tout est marqué lu.
 * Établissements (lectureParOuverture) : chaque notification reste « à ouvrir » tant que l'administrateur n'a pas ouvert
 * son titre ; l'ouvrir la marque lue (avec ses doublons regroupés) et la bulle « Délégation » perd une unité.
 */
export function Notifications({ onLu, lectureParOuverture = false }) {
  const naviguer = useNavigate()
  const [liste, erreur, recharger] = useDonnees(() => rpc("inst_notifications_lire"), [])
  const [ouverte, setOuverte] = useState(null)
  const prevenir = () => { onLu?.(); window.dispatchEvent(new Event("institution:maj")) }
  async function toutLire() { await rpc("inst_notification_lue", { p_id: null }); recharger(); prevenir() }
  const aLire = !!liste?.some((n) => !n.lu)
  useEffect(() => {
    if (!aLire || lectureParOuverture) return
    rpc("inst_notification_lue", { p_id: null }).then(prevenir).catch(() => {})
  }, [aLire]) // eslint-disable-line react-hooks/exhaustive-deps
  // ouverture d'une notification : marquée lue d'abord (la bulle est à jour en arrivant), puis l'objet est ouvert
  async function ouvrir(n) {
    if (n.nonLus?.length) await Promise.all(n.nonLus.map((id) => rpc("inst_notification_lue", { p_id: id }))).then(prevenir).catch(() => {})
    if (n.lien) naviguer(n.lien)
    else { setOuverte(n.id); recharger() }
  }
  if (erreur) return <Alerte>{erreur}</Alerte>
  if (!liste) return <Chargement />
  const lignes = regrouperNotifications(liste), restantes = lignes.filter((n) => !n.lu).length
  return (
    <>
      <div className="d-flex justify-content-between align-items-center mb-3">
        <h1 className="h4 mb-0">{t("Notifications")}</h1>
        {aLire && <button className="btn btn-sm btn-outline-secondary" onClick={toutLire}>{t("Tout marquer comme lu")}</button>}
      </div>
      {lectureParOuverture && restantes > 0 && (
        <p className="small text-muted" role="status">{t("{v0} notification(s) à ouvrir. Ouvrez chacune d'elles pour la lire : la bulle « Délégation » disparaît quand toutes ont été ouvertes.", { v0: restantes })}</p>)}
      {!liste.length && <div className="alert alert-light border small" role="status">{t("Aucune notification pour le moment. Vous serez prévenu ici à chaque nouveau document, courrier ou échéance : rien à faire.")}</div>}
      <ul className="list-group">{lignes.map((n) => {
        const aOuvrir = lectureParOuverture && !n.lu
        const titre = !lectureParOuverture ? (n.lien ? <Link to={n.lien}>{n.titre}</Link> : n.titre)
          : <button type="button" className={`btn btn-link p-0 text-start align-baseline ${aOuvrir ? "fw-semibold" : "fw-normal"}`} onClick={() => ouvrir(n)}
                    aria-label={aOuvrir ? t("{v0} (non lue, ouvrir)", { v0: n.titre }) : undefined}>{n.titre}</button>
        return (
          <li key={n.id} className={`list-group-item ${n.lu ? "" : "list-group-item-light fw-semibold"}`}>
            <div className="d-flex justify-content-between gap-2">
              <span>{aOuvrir && <span className="badge text-bg-primary me-2">{t("Nouveau")}</span>}{titre}</span>
              <span className="small text-muted text-nowrap">{dateHeure(n.cree_le)}{n.fois > 1 && <> · {t("{v0} fois", { v0: n.fois })}</>}</span></div>
            {n.corps && (!lectureParOuverture || n.lien || !aOuvrir || ouverte === n.id) && <div className="small text-muted fw-normal">{n.corps}</div>}
          </li>)
      })}</ul>
      <p className="small text-muted mt-3">{t("Les notifications sont affichées dans l'application ; aucun e-mail n'est envoyé par ce module.")}</p>
    </>
  )
}

/** Lien de téléchargement d'une pièce du compartiment privé « institution » (lien signé de courte durée). */
export function Piece({ chemin }) {
  async function ouvrir() {
    const { signedUrl } = verifier(await supabase.storage.from("institution").createSignedUrl(chemin, 120))
    window.open(signedUrl, "_blank", "noopener")
  }
  return <button type="button" className="btn btn-link btn-sm p-0 me-2" onClick={ouvrir}>{chemin.split("/").pop()}</button>
}

/** Dépôt d'une pièce (PDF ou image, 5 Mo) dans le dossier autorisé ; renvoie son chemin. */
export async function deposerPiece(dossier, fichier) {
  if (!fichier) return null
  if (fichier.size > 5 * 1024 * 1024) throw new Error(t("Fichier trop volumineux (5 Mo au maximum)."))
  if (!/^(application\/pdf|image\/(jpeg|png|webp))$/.test(fichier.type)) throw new Error(t("Formats acceptés : PDF, JPEG, PNG, WebP."))
  const nom = `${Date.now()}-${fichier.name.normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[^a-zA-Z0-9.]+/g, "-").slice(-80)}`
  const chemin = `${dossier}/${nom}`
  verifier(await supabase.storage.from("institution").upload(chemin, fichier, { contentType: fichier.type, upsert: false }))
  return chemin
}

/** Fiche « résultats des évaluations régionales » : indicateurs et tableau par niveau d'examen et par matière. */
export function VueRegionale({ donnees, indicateurs }) {
  const s = indicateurs?.synthese || {}
  const lignes = donnees.lignes || []
  const groupes = [...new Set(lignes.map((l) => l.niveau || "—"))]
  const ligne = (l, k, cle, total = false) => { const c = calculLigne(l); return (
    <tr key={k} className={total ? "fw-bold table-light" : ""}><td>{cle}</td>
      {["pres_f", "pres_g"].map((x) => <td key={x} className="text-end">{nombre(l[x])}</td>)}<td className="text-end fw-semibold">{nombre(c.pres_t)}</td>
      {["abs_f", "abs_g"].map((x) => <td key={x} className="text-end">{nombre(l[x])}</td>)}<td className="text-end fw-semibold">{nombre(c.abs_t)}</td>
      {["moy_f", "moy_g"].map((x) => <td key={x} className="text-end">{nombre(l[x])}</td>)}<td className="text-end fw-semibold">{nombre(c.moy_t)}</td>
      <td className="text-end">{taux(c.taux_f)}</td><td className="text-end">{taux(c.taux_g)}</td><td className="text-end fw-bold">{taux(c.taux_t)}</td></tr>) }
  return (
    <>
      <div className="row g-2 mb-3">{[["presents", "Présents"], ["absents", "Absents"], ["moyennes", "Moyennes ≥ 10"], ["classes", "Classes"]].map(([k, l]) => (
        <div className="col-6 col-md-3" key={k}><div className="border rounded p-2 text-center"><div className="h5 mb-0">{nombre(typeof s[k] === "object" ? s[k]?.total : s[k])}</div><div className="small text-muted">{t(l)}</div></div></div>))}
      </div>
      <TableIndicateurs indicateurs={indicateurs?.indicateurs} formulesValidees={indicateurs?.formules_validees !== false} />
      {lignes.length > 0 && <><h3 className="h6 mt-3">{t("Résultats par niveau d'examen et par matière")}</h3>
        <div className="table-responsive"><table className="table table-sm table-bordered small align-middle vue-regionale">
          <thead className="table-light"><tr><th rowSpan={2}>{t("Matière")}</th><th colSpan={3} className="text-center">{t("Présents")}</th><th colSpan={3} className="text-center">{t("Absents")}</th>
            <th colSpan={3} className="text-center">{t("Moyennes ≥ 10")}</th><th colSpan={3} className="text-center">{t("Taux de réussite (%)")}</th></tr>
            <tr>{Array.from({ length: 4 }, (_, k) => ["F", "G", "T"].map((x) => <th key={`${k}${x}`} className="text-end">{t(x)}</th>))}</tr></thead>
          <tbody>{groupes.map((g) => { const ls = lignes.filter((l) => (l.niveau || "—") === g); return [
            <tr key={`g${g}`} className="table-secondary"><td colSpan={13} className="fw-semibold">{g}</td></tr>,
            ...ls.map((l, i) => ligne(l, `${g}${i}`, l.discipline)),
            ls.length > 1 && ligne(totaliserER(ls), `st${g}`, t("Sous-total"), true)] })}
            {ligne(totaliserER(lignes), "total", t("TOTAL GÉN."), true)}</tbody></table></div></>}
      {donnees.observations && <><h3 className="h6">{t("Observations")}</h3><p className="small" style={{ whiteSpace: "pre-wrap" }}>{donnees.observations}</p></>}
    </>
  )
}

/** Image de signature ou de cachet (PNG ou JPEG, 500 Ko au plus) lue en data URL, comme la signature des courriers aux parents. */
export function lireImageSignature(fichier) {
  return new Promise((ok, ko) => {
    if (!fichier) return ok(null)
    if (!/^image\/(png|jpeg)$/.test(fichier.type)) return ko(new Error(t("La signature doit être une image PNG ou JPEG.")))
    if (fichier.size > 500 * 1024) return ko(new Error(t("Image trop volumineuse (500 Ko au plus).")))
    const l = new FileReader(); l.onload = () => ok(String(l.result)); l.onerror = () => ko(new Error(t("Lecture de l'image impossible."))); l.readAsDataURL(fichier)
  })
}

/** Bloc de signature d'un courrier : nom et qualité du signataire, image de signature et cachet facultatifs. */
export function BlocSignature({ id, valeur, onChange, obligatoire = false, titre }) {
  const [err, setErr] = useState("")
  const maj = (k, v) => onChange({ ...valeur, [k]: v })
  async function image(k, f) { setErr(""); try { maj(k, await lireImageSignature(f)) } catch (x) { setErr(x.message) } }
  return (
    <fieldset className="border rounded p-2 mt-3 bloc-signature" data-obligatoire={obligatoire ? "oui" : "non"}>
      <legend className="float-none w-auto px-1 fs-6 mb-0">{titre || t("Signature du courrier")}{obligatoire && <span className="text-danger"> *</span>}</legend>
      <div className="row g-2">
        <div className="col-md-6"><label className="form-label small" htmlFor={`${id}-nom`}>{t("Nom du signataire")}</label>
          <input className="form-control form-control-sm" id={`${id}-nom`} maxLength={150} value={valeur.nom || ""} onChange={(e) => maj("nom", e.target.value)} /></div>
        <div className="col-md-6"><label className="form-label small" htmlFor={`${id}-qualite`}>{t("Qualité")}</label>
          <input className="form-control form-control-sm" id={`${id}-qualite`} maxLength={100} value={valeur.qualite || ""} onChange={(e) => maj("qualite", e.target.value)} /></div>
        <div className="col-md-6"><label className="form-label small" htmlFor={`${id}-image`}>{t("Image de la signature (facultative, PNG ou JPEG)")}</label>
          <input className="form-control form-control-sm" id={`${id}-image`} type="file" accept="image/png,image/jpeg" onChange={(e) => image("signature", e.target.files?.[0])} /></div>
        <div className="col-md-6"><label className="form-label small" htmlFor={`${id}-cachet`}>{t("Cachet (facultatif, PNG ou JPEG)")}</label>
          <input className="form-control form-control-sm" id={`${id}-cachet`} type="file" accept="image/png,image/jpeg" onChange={(e) => image("cachet", e.target.files?.[0])} /></div>
      </div>
      {err && <div className="text-danger small mt-1" role="alert">{err}</div>}
      <SignatureAffichee signature={valeur} apercu />
    </fieldset>)
}

/** Signature apposée au bas d'un courrier (lecture) ; « apercu » : avant l'envoi. */
export function SignatureAffichee({ signature: s, apercu = false }) {
  if (!s || !(s.nom || s.qualite || s.signature || s.cachet)) return null
  return (
    <div className="signature-courrier text-end small mt-2" aria-label={t("Signature")}>
      {s.qualite && <div className="fw-semibold">{s.qualite}</div>}
      {(s.signature || s.cachet) && <div className="d-flex justify-content-end align-items-center gap-2 my-1">
        {s.cachet && <img src={s.cachet} alt={t("Cachet")} style={{ maxHeight: 56 }} />}
        {s.signature && <img src={s.signature} alt={t("Signature")} style={{ maxHeight: 44 }} />}</div>}
      {s.nom && <div>{s.nom}</div>}
      <div className="text-muted">{apercu ? t("Signé électroniquement à l'envoi") : s.le ? t("Signé électroniquement le {v0}", { v0: dateHeure(s.le) }) : t("Signé électroniquement")}</div>
    </div>)
}
