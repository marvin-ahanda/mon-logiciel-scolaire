// Espace des délégations (départementale ou régionale) : tableau de bord, circonscription, fiches reçues, retards,
// consolidation, synthèse, courriers, IA, notifications, paramètres. Toutes les autorisations sont vérifiées
// par le serveur ; les menus ne font que refléter le niveau et les permissions du compte.
import { useEffect, useRef, useState } from "react"
import { Link, Navigate, NavLink, Route, Routes, useNavigate, useParams, useSearchParams } from "react-router-dom"
import { Actualisation, Alerte, Chargement, FicheCode, Squelette, useDonnees, useDonneesMemorisees } from "../../composants/Communs.jsx"
import { Copier } from "../../composants/Copier.jsx"
import { date, dateHeure } from "../../lib/format.js"
import { URL_MCP } from "../../lib/retour.js"
import { AIDES_COURRIER, CATEGORIES_IA, typesPour, PERMISSIONS, STATUTS_A_EXAMINER, aFaireDepartement, accord, campagneBloquante, libelleJournal, normaliserBrouillon, periode, statutCourrier, suiviLecture, typeCourrier } from "../../lib/institution.js"
import { courrierPdf, fichePdf, synthesePdf } from "../../lib/institutionPdf.js"
import { useSession } from "../../Session.jsx"
import { rpc, supabase } from "../../supabase.js"
import { ChoixLangue, t } from "../../i18n.jsx"
import { DemandeDelegue } from "./Acces.jsx"
import { BadgeStatut, BlocSignature, HistoriqueFiche, ListeAnomalies, Notifications, Piece, SelecteurCampagne, SignatureAffichee, TableIndicateurs, VueFiche, deposerPiece, nombre, taux, useCampagnes } from "./Composants.jsx"
import { LectureCourrier } from "./Etablissement.jsx"
import { AccesExceptionnels, CampagnesDelegation } from "./Calendrier.jsx"
import ResultatsDelegation from "./Resultats.jsx"
import { dateDuJour } from "../../lib/periodeDelegation.js"
import { PeriodeDelegation, usePeriode } from "./Periode.jsx"
import BandeauRetraitRegionales from "../../composants/BandeauRetraitRegionales.jsx"
import { peutRediger, redigerRubrique } from "../../lib/redactionSynthese.js"
import RedactionAssistee from "../../composants/RedactionAssistee.jsx"

const peut = (membre, p) => membre?.permissions?.includes(p)
const ADRESSE_CONNEXION = typeof window === "undefined" ? "" : `${window.location.origin}${import.meta.env.BASE_URL.replace(/\/$/, "")}/institution/connexion`

export default function EspaceInstitution() {
  const { pret, session, profil, institution, recharger } = useSession()
  if (!pret) return <Chargement />
  if (!session) return <Navigate to="/institution/connexion" replace />
  if (profil) return <div className="container py-5"><div className="alert alert-warning">{t("Ce compte appartient à un établissement : utilisez une autre adresse e-mail pour l'espace d'une délégation.")}</div></div>
  if (!institution?.membre) return <DemandeDelegue />
  return <Cadre espace={institution} recharger={recharger} />
}

function Cadre({ espace, recharger }) {
  const { membre, delegation } = espace
  const regional = delegation.niveau === "region"
  const naviguer = useNavigate()
  const [menu, setMenu] = useState(false)
  const lien = ({ isActive }) => "nav-link px-2 py-1" + (isActive ? " active fw-semibold" : "")
  const liens = regional ? [
    ["", "Tableau de bord régional"], ["resultats", "Résultats scolaires"], ["delegations", "Délégations départementales"], ["fiches", "Synthèses départementales reçues"],
    ["retards", "Départements en retard"], ["consolidation", "Analyse et consolidation régionale"], ["synthese", "Ma synthèse régionale"],
    ["courriers", "Courriers"], ["campagnes", "Campagnes et formules"], ["fiches-brutes", "Accès exceptionnels"], ["ia", "IA"], ["notifications", "Notifications"], ["parametres", "Paramètres de mon espace"],
  ] : [
    ["", "Tableau de bord départemental"], ["resultats", "Résultats scolaires"], ["etablissements", "Établissements de mon département"], ["fiches", "Fiches statistiques reçues"],
    ["retards", "Établissements en retard"], ["consolidation", "Analyse et consolidation"], ["synthese", "Ma synthèse départementale"],
    ["courriers", "Courriers"], ["campagnes", "Campagnes et formules"], ["ia", "IA"], ["notifications", "Notifications"], ["parametres", "Paramètres de mon espace"],
  ]
  return (
    <>
      <nav className="navbar navbar-dark bg-dark no-print">
        <div className="container-fluid">
          <span className="navbar-brand small text-wrap" style={{ maxWidth: "70vw" }}>NexIA School · {delegation.nom}</span>
          <div className="d-flex align-items-center gap-2">
            <ChoixLangue variante="sombre" />
            <button className="btn btn-sm btn-outline-light d-lg-none" aria-expanded={menu} onClick={() => setMenu(!menu)}>{t("Menu")}</button>
            <button className="btn btn-sm btn-outline-light" onClick={async () => { await supabase.auth.signOut(); naviguer("/institution/connexion") }}>{t("Se déconnecter")}</button>
          </div>
        </div>
      </nav>
      <div className="container-fluid"><div className="row">
        <aside className={`col-lg-3 col-xl-2 border-end py-3 no-print ${menu ? "" : "d-none d-lg-block"}`}>
          <div className="small text-muted mb-2">{membre.prenom} {membre.nom} · {membre.role === "titulaire" ? t("Titulaire") : t("Collaborateur")}</div>
          <ul className="nav flex-column">{liens.map(([to, l]) => (
            <li className="nav-item" key={to}><NavLink className={lien} end={to === ""} to={`/institution/${to}`} onClick={() => setMenu(false)}>
              {t(l)}{to === "notifications" && espace.non_lues > 0 && <span className="badge text-bg-danger ms-1">{espace.non_lues}</span>}</NavLink></li>))}</ul>
          <p className="small text-muted mt-4">{t("NexIA School est un service indépendant, non mandaté par le MINESEC.")}</p>
        </aside>
        <main className="col py-3"><PeriodeDelegation delegation={delegation}>
          <Routes>
            <Route index element={regional ? <TableauRegion /> : <TableauDepartement membre={membre} />} />
            <Route path="resultats" element={<ResultatsDelegation membre={membre} regional={regional} />} />
            <Route path="etablissements" element={<Etablissements membre={membre} />} />
            <Route path="delegations" element={<TableauRegion liste />} />
            <Route path="fiches" element={regional ? <TableauRegion recues /> : <TableauDepartement recues membre={membre} />} />
            <Route path="fiches/:id" element={<ExamenFiche membre={membre} />} />
            <Route path="retards" element={regional ? <TableauRegion retards membre={membre} /> : <TableauDepartement retards membre={membre} />} />
            <Route path="consolidation" element={<Consolidation niveau={regional ? "departement" : "etablissement"} />} />
            <Route path="synthese" element={<Syntheses membre={membre} regional={regional} />} />
            <Route path="synthese/:id" element={<EditeurSynthese membre={membre} regional={regional} />} />
            <Route path="courriers" element={<Courriers membre={membre} delegation={delegation} />} />
            <Route path="campagnes" element={<CampagnesDelegation />} />
            <Route path="fiches-brutes" element={regional ? <AccesExceptionnels /> : <Navigate to="/institution" replace />} />
            <Route path="ia" element={<IaApi regional={regional} />} />
            <Route path="notifications" element={<Notifications onLu={recharger} />} />
            <Route path="parametres" element={<ParametresEspace espace={espace} recharger={recharger} />} />
            <Route path="*" element={<Navigate to="/institution" replace />} />
          </Routes>
        </PeriodeDelegation></main>
      </div></div>
    </>
  )
}

function Compteurs({ items }) {
  return <div className="row g-2 mb-3">{items.map(([l, v, c, aide]) => (
    <div className="col-6 col-md-4 col-xl-3" key={l}><div className={`border rounded p-2 h-100 ${c ? `border-${c}` : ""}`}>
      <div className="h4 mb-0">{v}</div><div className="small fw-semibold">{t(l)}</div>{aide && <div className="small text-muted">{t(aide)}</div>}</div></div>))}</div>
}

/** Encadré « À faire maintenant » de la DDES : les actions qui l'attendent, dans l'ordre où les faire. */
function AFaireMaintenant({ taches }) {
  const texte = {
    confirmer: (n) => accord(n, "{v0} établissement à confirmer", "{v0} établissements à confirmer"),
    examiner: (n) => accord(n, "{v0} fiche à examiner", "{v0} fiches à examiner"),
    retards: (n) => accord(n, "{v0} établissement en retard à relancer", "{v0} établissements en retard à relancer"),
    synthese: () => t("Votre synthèse départementale n'est pas encore envoyée"),
  }
  return (
    <div className={`card mb-3 ${taches.length ? "border-primary" : "border-success"}`}><div className="card-body py-2">
      <h2 className="h6 mb-2">{t("À faire maintenant")}</h2>
      {taches.length ? <ol className="mb-0 ps-3">{taches.map((x) => <li key={x.cle} className="mb-1"><Link to={x.lien}>{texte[x.cle](x.n)}</Link></li>)}</ol>
        : <p className="mb-0 text-success">✅ {t("Tout est à jour pour ce trimestre.")}</p>}
    </div></div>
  )
}

/** Tableau de bord départemental (filtres : période, statut) ; vues « fiches reçues » et « en retard » (avec relance). */
function TableauDepartement({ recues = false, retards = false, membre }) {
  const camp = useCampagnes("etablissement")
  const accueil = !recues && !retards
  // même donnée pour le tableau de bord, les fiches reçues et les retards : passer d'un écran à l'autre est immédiat
  const [d, erreur, , actualisation] = useDonneesMemorisees(camp.id ? `tableau:${camp.id}` : null, () => rpc("inst_tableau_departement", { p_campagne: camp.id }))
  const [syntheses] = useDonneesMemorisees(accueil ? "syntheses" : null, () => rpc("inst_syntheses"))
  const [params] = useSearchParams()
  const [filtre, setFiltre] = useState(params.get("statut") || ""), [choix, setChoix] = useState([]), [info, setInfo] = useState(""), [err, setErr] = useState("")
  if (camp.erreur || erreur) return <Alerte>{camp.erreur || erreur}</Alerte>
  const c = d?.compteurs
  let lignes = (d?.etablissements || []).filter((e) => e.rattachement === "verifie")
  if (recues) lignes = lignes.filter((e) => e.statut !== "non_publiee")
  if (retards) lignes = lignes.filter((e) => e.statut === "non_publiee" && e.en_retard)
  if (filtre === "a_examiner") lignes = lignes.filter((e) => STATUTS_A_EXAMINER.includes(e.statut))
  else if (filtre) lignes = lignes.filter((e) => e.statut === filtre)
  async function relancer(ids) {
    setErr(""); setInfo("")
    try { setInfo(t("{v0} relance(s) envoyée(s) (notification dans l'espace de l'établissement).", { v0: await rpc("inst_relancer", { p_campagne: camp.id, p_cibles: ids }) })); setChoix([]) } catch (x) { setErr(x.message) }
  }
  return (
    <>
      <h1 className="h4">{retards ? t("Établissements en retard") : recues ? t("Fiches statistiques reçues") : t("Tableau de bord départemental")}</h1>
      <SelecteurCampagne {...camp} vide={<EcranVide texte={t("Aucune campagne n'est encore fixée : sans elle, les établissements ne peuvent pas vous envoyer leur fiche.")}
        action={peut(membre, "examen") || membre?.role === "titulaire" ? <Link className="btn btn-primary btn-sm" to="/institution/campagnes">{t("Fixer une campagne")}</Link> : null} />} />
      <Actualisation actif={actualisation} />
      {!d ? (camp.id || !camp.charge ? <Squelette compteurs={accueil ? 9 : 0} lignes={6} /> : null) : <>
        {accueil && <AFaireMaintenant taches={aFaireDepartement(d, syntheses, camp.periode)} />}
        {accueil && <Compteurs items={[
          ["Établissements", c.etablissements, "", "Établissements confirmés de votre département."],
          ["Fiches attendues", c.attendues, "", "Une fiche par établissement confirmé pour cette période."],
          ["Publiées", c.publiees, "primary", "Fiches envoyées par les établissements."],
          ["Non publiées", c.non_publiees, "", "Fiches pas encore envoyées."],
          ["En retard", c.en_retard, c.en_retard ? "danger" : "", "Fiches non envoyées alors que l'échéance est passée."],
          ["En correction", c.correction, c.correction ? "warning" : "", "Fiches renvoyées à l'établissement pour correction."],
          ["Examinées", c.examinees, "success", "Fiches que votre délégation a examinées."],
          ["Taux de transmission", c.attendues ? `${Math.round((c.publiees / c.attendues) * 1000) / 10} %` : "—", "", "Part des fiches attendues déjà envoyées."],
          ["Établissements à confirmer", c.a_verifier, c.a_verifier ? "warning" : "", "Établissements qui disent appartenir à votre département. Confirmez-les pour recevoir leurs fiches."]]} />}
        <Alerte>{err}</Alerte><Alerte type="success">{info}</Alerte>
        <div className="d-flex flex-wrap gap-2 mb-2">
          {!retards && <select className="form-select form-select-sm w-auto" aria-label={t("Statut")} value={filtre} onChange={(e) => setFiltre(e.target.value)}>
            <option value="">{t("Tous les statuts")}</option>
            <option value="a_examiner">{t("À examiner")}</option>
            {["non_publiee", "publiee", "en_examen", "correction_demandee", "corrigee", "republiee", "examinee"].map((s) => <option key={s} value={s}>{t({ non_publiee: "Non publiée", publiee: "Publiée", en_examen: "En cours d'examen", correction_demandee: "Correction demandée", corrigee: "Corrigée", republiee: "Republiée", examinee: "Reçue et examinée" }[s])}</option>)}
          </select>}
          {retards && peut(membre, "examen") && lignes.length > 0 && <>
            <button className="btn btn-sm btn-warning" disabled={!choix.length} onClick={() => relancer(choix)}>{t("Relancer la sélection")}</button>
            <button className="btn btn-sm btn-outline-warning" onClick={() => relancer(lignes.map((e) => e.id))}>{t("Relancer tous les établissements en retard")}</button></>}
        </div>
        <div className="table-responsive"><table className="table table-sm align-middle">
          <thead><tr>{retards && <th />}<th>{t("Établissement")}</th><th>{t("Code de l'établissement")}</th><th>{t("Statut")}</th><th>{t("Échéance")}</th><th>{t("Publication")}</th>
            <th>{t("Retard")}</th><th>{t("Dernière action")}</th><th><abbr title={t("Oui si un membre de votre délégation a déjà ouvert la fiche.")}>{t("Vue par la délégation")}</abbr></th><th /></tr></thead>
          <tbody>{lignes.map((e) => (
            <tr key={e.id}>
              {retards && <td><input type="checkbox" className="form-check-input" aria-label={e.nom} checked={choix.includes(e.id)} onChange={(x) => setChoix(x.target.checked ? [...choix, e.id] : choix.filter((i) => i !== e.id))} /></td>}
              <td>{e.nom}<div className="small text-muted">{e.ville}</div></td><td className="small font-monospace">{e.code}</td>
              <td><BadgeStatut statut={e.statut} /></td><td>{date(d.campagne?.echeance_effective)}</td>
              <td>{e.derniere_publication ? dateHeure(e.derniere_publication) : "—"}{e.version > 1 ? ` (v${e.version})` : ""}</td>
              <td>{e.jours_retard ? t("{v0} j", { v0: e.jours_retard }) : e.en_retard ? t("publiée en retard") : "—"}</td>
              <td>{e.derniere_action ? dateHeure(e.derniere_action) : "—"}</td><td>{e.consultee ? t("oui") : t("non")}</td>
              <td>{e.fiche_id && e.statut !== "non_publiee" && <Link className="btn btn-sm btn-outline-primary" to={`/institution/fiches/${e.fiche_id}`}>{t("Examiner")}</Link>}</td>
            </tr>))}</tbody></table></div>
        {!lignes.length && <EcranVide icone={retards || recues ? "✅" : "ℹ️"} texte={filtre ? t("Aucun établissement n'a ce statut. Choisissez « Tous les statuts » pour tout revoir.")
          : retards ? (d.campagne && d.campagne.echeance_effective >= dateDuJour() ? t("Aucun établissement n'est en retard : l'échéance du {v0} n'est pas encore passée.", { v0: date(d.campagne.echeance_effective) })
              : t("Aucun établissement n'est en retard : tous les établissements confirmés ont envoyé leur fiche."))
          : recues ? t("Aucune fiche reçue pour cette période. Les établissements peuvent l'envoyer jusqu'au {v0} ; vous serez prévenu à chaque réception.", { v0: date(d.campagne?.echeance_effective) })
          : t("Aucun établissement confirmé pour le moment. Les établissements de votre département demandent leur rattachement ; confirmez-les dans « Établissements de mon département ».")}
          action={!retards && !recues && !filtre ? <Link className="btn btn-sm btn-outline-primary" to="/institution/etablissements">{t("Établissements de mon département")}</Link> : null} />}
      </>}
    </>
  )
}

/** Établissements du département : rattachements déclarés à vérifier. */
function Etablissements({ membre }) {
  const [liste, erreur, recharger] = useDonnees(() => rpc("inst_perimetre"), [])
  const [err, setErr] = useState("")
  async function verifier(id, ok) {
    setErr("")
    const motif = ok ? "" : prompt(t("Motif du refus de rattachement :"))
    if (!ok && !motif) return
    try { await rpc("inst_verifier_rattachement", { p_etablissement: id, p_confirmer: ok, p_motif: motif || "" }); recharger() } catch (x) { setErr(x.message) }
  }
  if (erreur) return <Alerte>{erreur}</Alerte>
  if (!liste) return <Chargement />
  return (
    <>
      <h1 className="h4">{t("Établissements de mon département")}</h1>
      <p className="small text-muted">{t("Les établissements qui disent appartenir à votre département apparaissent ici. Confirmez-les pour recevoir leurs fiches ; refusez ceux qui ne relèvent pas de vous.")}</p>
      <Alerte>{err}</Alerte>
      <div className="table-responsive"><table className="table table-sm align-middle"><thead><tr><th>{t("Établissement")}</th><th>{t("Ville")}</th><th>{t("Appartenance")}</th><th /></tr></thead>
        <tbody>{liste.map((e) => (
          <tr key={e.id}><td>{e.nom}</td><td>{e.ville}</td><td>{e.rattachement === "verifie" ? <span className="text-success">{t("confirmé")}</span> : <span className="text-warning">{t("à confirmer")}</span>}</td>
            <td className="text-end">{e.rattachement === "declare" && peut(membre, "examen") && <>
              <button className="btn btn-sm btn-success me-1" onClick={() => verifier(e.id, true)}>{t("Confirmer")}</button>
              <button className="btn btn-sm btn-outline-danger" onClick={() => verifier(e.id, false)}>{t("Refuser")}</button></>}</td></tr>))}</tbody></table></div>
      {!liste.length && <p className="text-muted">{t("Aucun établissement ne s'est encore déclaré dans votre département. Rien à faire : vous serez prévenu dans « Notifications » à chaque nouvelle demande.")}</p>}
    </>
  )
}

/** Examen d'une fiche reçue (établissement → délégation départementale, ou synthèse départementale → régionale). */
function ExamenFiche({ membre }) {
  const { id } = useParams()
  const [version, setVersion] = useState(null)
  const [f, erreur, recharger] = useDonnees(() => rpc("inst_fiche_lire", { p_fiche: id, p_version: version }), [id, version])
  const [appreciations] = useDonnees(() => rpc("inst_appreciations_lire"), [])
  const [texte, setTexte] = useState(""), [elements, setElements] = useState(""), [appr, setAppr] = useState(""), [err, setErr] = useState(""), [comparer, setComparer] = useState(null)
  if (erreur) return <Alerte>{erreur}</Alerte>
  if (!f) return <Chargement />
  const pub = f.publiee
  const action = async (nom, params) => { setErr(""); try { await rpc(nom, { p_fiche: id, ...params }); setTexte(""); setElements(""); recharger() } catch (x) { setErr(x.message) } }
  const titre = f.etablissement?.nom || f.delegation?.nom
  const ouvrirPdf = () => (f.niveau === "etablissement" ? fichePdf : synthesePdf)({ fiche: f, donnees: normaliserBrouillon(pub.donnees), indicateurs: pub.indicateurs, version: pub.version, publieLe: pub.publie_le, publiePar: pub.publie_par })
  return (
    <>
      <Link className="small" to="/institution/fiches">← {t("Fiches reçues")}</Link>
      <div className="d-flex flex-wrap justify-content-between gap-2 mt-1 mb-2">
        <div><h1 className="h4 mb-1">{titre} — {periode(f.periode)} {f.exercice}</h1>
          <div className="small text-muted"><BadgeStatut statut={f.statut} /> · {t("Version {v0} publiée le {v1}", { v0: pub?.version, v1: dateHeure(pub?.publie_le) })}{pub?.en_retard ? ` · ${t("après l'échéance")}` : ""}
            {f.acces === "derogation" && ` · ${t("consultation par accès exceptionnel (journalisée)")}`}</div></div>
        <div className="d-flex gap-2">
          {f.versions.length > 1 && <select className="form-select form-select-sm w-auto" aria-label={t("Version")} value={version ?? ""} onChange={(e) => setVersion(e.target.value ? Number(e.target.value) : null)}>
            <option value="">{t("Dernière version")}</option>{f.versions.map((v) => <option key={v.version} value={v.version}>{t("Version {v0}", { v0: v.version })}</option>)}</select>}
          {f.versions.length > 1 && pub?.version > 1 && <button className="btn btn-sm btn-outline-secondary" onClick={async () => setComparer((await rpc("inst_fiche_lire", { p_fiche: id, p_version: pub.version - 1 })).publiee)}>{t("Comparer avec la version précédente")}</button>}
          {pub && <button className="btn btn-sm btn-outline-secondary" onClick={ouvrirPdf}>{t("PDF")}</button>}
        </div>
      </div>
      <Alerte>{err}</Alerte>
      {comparer && <ComparaisonVersions avant={comparer} apres={pub} onFermer={() => setComparer(null)} />}
      <div className="card mb-3"><div className="card-body">
        {f.niveau === "etablissement" ? <VueFiche donnees={pub?.donnees} indicateurs={pub?.indicateurs} /> : <VueSynthese pub={pub} />}
        {(pub?.anomalies || []).length > 0 && <><h3 className="h6 mt-3">{t("Anomalies signalées à la publication")}</h3><ListeAnomalies anomalies={pub.anomalies} /></>}
      </div></div>
      {f.acces === "destinataire" && peut(membre, "examen") && <div className="card mb-3"><div className="card-body">
        <h2 className="h6">{t("Examen")}</h2>
        <textarea className="form-control mb-2" rows={3} maxLength={3000} aria-label={t("Commentaire")} placeholder={t("Commentaire ou correction demandée…")} value={texte} onChange={(e) => setTexte(e.target.value)} />
        <input className="form-control form-control-sm mb-2" maxLength={300} aria-label={t("Éléments concernés")} placeholder={t("Éléments concernés (ex. : ligne 2, assiduité), séparés par des virgules")} value={elements} onChange={(e) => setElements(e.target.value)} />
        <div className="d-flex flex-wrap gap-2 align-items-center">
          <button className="btn btn-sm btn-outline-primary" disabled={!texte.trim()} onClick={() => action("inst_fiche_commenter", { p_texte: texte })}>{t("Commenter")}</button>
          <button className="btn btn-sm btn-warning" disabled={!texte.trim() || !["publiee", "republiee", "en_examen", "examinee"].includes(f.statut)}
                  onClick={() => action("inst_fiche_demander_correction", { p_texte: texte, p_elements: elements.split(",").map((x) => x.trim()).filter(Boolean) })}>{t("Demander une correction")}</button>
          <select className="form-select form-select-sm w-auto" aria-label={t("Appréciation")} value={appr} onChange={(e) => setAppr(e.target.value)}>
            <option value="">{t("Appréciation (facultative)")}</option>{(appreciations || []).map((a) => <option key={a.code} value={a.code}>{a.libelle}</option>)}</select>
          <button className="btn btn-sm btn-success" disabled={!["publiee", "republiee", "en_examen"].includes(f.statut)} onClick={() => action("inst_fiche_examinee", { p_appreciation: appr || null })}>{t("Marquer reçue et examinée")}</button>
        </div>
        <p className="small text-muted mt-2 mb-0">{t("Les appréciations sont des repères internes configurables : elles ne constituent pas une notation réglementaire.")}</p>
      </div></div>}
      <div className="card"><div className="card-body"><HistoriqueFiche fiche={f} /></div></div>
    </>
  )
}

function ComparaisonVersions({ avant, apres, onFermer }) {
  const ia = avant.indicateurs?.indicateurs || {}, ib = apres.indicateurs?.indicateurs || {}
  return (
    <div className="card border-info mb-3"><div className="card-body">
      <div className="d-flex justify-content-between"><h2 className="h6">{t("Comparaison : version {v0} → version {v1}", { v0: avant.version, v1: apres.version })}</h2>
        <button className="btn-close" aria-label={t("Fermer")} onClick={onFermer} /></div>
      <table className="table table-sm mb-0"><thead><tr><th>{t("Indicateur")}</th><th className="text-end">{t("Avant")}</th><th className="text-end">{t("Après")}</th></tr></thead>
        <tbody>{Object.keys({ ...ia, ...ib }).map((k) => <tr key={k} className={ia[k]?.taux !== ib[k]?.taux ? "table-warning" : ""}><td>{k}</td>
          <td className="text-end">{taux(ia[k]?.taux)}</td><td className="text-end">{taux(ib[k]?.taux)}</td></tr>)}</tbody></table>
    </div></div>
  )
}

const pct = (x) => (x?.den > 0 ? Math.round((10000 * x.num) / x.den) / 100 : null)

function VueSynthese({ pub }) {
  if (!pub) return null
  const i = pub.indicateurs || {}
  return (
    <>
      <p className="small">{t("Documents comptés : {v0} sur {v1} attendus · observations : {v2}", { v0: nombre(i.nb_fiches), v1: nombre(i.attendus), v2: nombre(i.nb_observations) })}</p>
      <TableIndicateurs indicateurs={i.indicateurs} consolide />
      <VueFiche donnees={{ ...pub.donnees, lignes: [] }} indicateurs={{ synthese: {} }} />
    </>
  )
}

/** Consolidation (départementale ou régionale) : reçues, manquantes, en correction ; calcul pondéré, jamais zéro pour un manquant. */
function Consolidation({ niveau }) {
  const camp = useCampagnes(niveau)
  const [c, erreur, , actualisation] = useDonneesMemorisees(camp.id ? `consolidation:${camp.id}` : null, () => rpc("inst_consolidation", { p_campagne: camp.id }))
  if (camp.erreur || erreur) return <Alerte>{camp.erreur || erreur}</Alerte>
  return (
    <>
      <h1 className="h4">{niveau === "departement" ? t("Analyse et consolidation régionale") : t("Analyse et consolidation")}</h1>
      <SelecteurCampagne {...camp} />
      <Actualisation actif={actualisation} />
      {c && !c.recus && <EcranVide texte={niveau === "departement"
        ? t("Aucune synthèse départementale reçue pour cette période : la consolidation se remplira automatiquement à chaque synthèse reçue. Rien à faire pour l'instant.")
        : t("Aucune fiche reçue pour cette période : la consolidation se remplira automatiquement à chaque fiche reçue. Rien à faire pour l'instant.")} />}
      {!c ? (camp.id || !camp.charge ? <Squelette compteurs={6} lignes={8} /> : null) : !c.recus ? null : <>
        <Compteurs items={[["Attendues", c.attendus], ["Reçues", c.recus, "primary"], ["Manquantes", c.manquants, c.manquants ? "danger" : ""],
          ["En attente de correction", c.en_correction, c.en_correction ? "warning" : ""], ["Fiches consolidées", c.nb_fiches], ["Observations", c.nb_observations]]} />
        {c.campagne?.type === "regionale" && <BandeauRetraitRegionales delegation />}
        {c.manquants > 0 && <div className="alert alert-warning small">{t("Consolidation partielle : {v0} document(s) attendu(s) non reçu(s). Les données manquantes ne sont jamais comptées comme des zéros.", { v0: c.manquants })}</div>}
        <div className="card mb-3"><div className="card-body"><h2 className="h6">{t("Indicateurs consolidés (pondérés)")} — {c.perimetre}</h2>
          <TableIndicateurs indicateurs={c.indicateurs} consolide /></div></div>
        {c.campagne?.type === "regionale" && Object.keys(c.par_discipline || {}).length > 0 && <div className="card mb-3"><div className="card-body"><h2 className="h6">{t("Réussite par niveau d'examen et par matière")}</h2>
          <div className="table-responsive"><table className="table table-sm reussite-par-matiere"><thead><tr><th>{t("Niveau — matière")}</th><th className="text-end">{t("Présents")}</th>
            <th className="text-end">{t("Filles")}</th><th className="text-end">{t("Garçons")}</th><th className="text-end">{t("Ensemble")}</th></tr></thead>
            <tbody>{Object.entries(c.par_discipline).sort().map(([d, x]) => <tr key={d}><td>{d}</td><td className="text-end">{nombre(x.reussite_total?.den)}</td>
              <td className="text-end">{taux(pct(x.reussite_filles))}</td><td className="text-end">{taux(pct(x.reussite_garcons))}</td>
              <td className="text-end fw-semibold">{taux(pct(x.reussite_total))}</td></tr>)}</tbody></table></div></div></div>}
        {c.campagne?.type !== "regionale" && Object.keys(c.par_discipline || {}).length > 0 && <div className="card mb-3"><div className="card-body"><h2 className="h6">{t("Couverture par discipline")}</h2>
          <table className="table table-sm"><thead><tr><th>{t("Discipline")}</th><th className="text-end">{t("Théorie")}</th><th className="text-end">{t("Pratique")}</th><th className="text-end">{t("Heures théorie")}</th></tr></thead>
            <tbody>{Object.entries(c.par_discipline).sort().map(([d, x]) => <tr key={d}><td>{d}</td><td className="text-end">{taux(x.couverture_theorie?.taux)}</td>
              <td className="text-end">{taux(x.couverture_pratique?.taux)}</td><td className="text-end">{taux(x.heures_theorie?.taux)}</td></tr>)}</tbody></table></div></div>}
        <div className="card"><div className="card-body"><h2 className="h6">{t("Détail des documents comptés")}</h2>
          {(() => { const reg = c.campagne?.type === "regionale", k1 = reg ? "reussite_total" : "couverture_theorie", k2 = reg ? "presence" : "heures_theorie"; return (
          <table className="table table-sm"><thead><tr><th>{t("Source")}</th><th>{t("Statut")}</th><th className="text-end">{reg ? t("Taux de réussite") : t("Couverture théorie")}</th>
            <th className="text-end">{reg ? t("Taux de présence") : t("Heures théorie")}</th><th /></tr></thead>
            <tbody>{c.detail.map((x) => <tr key={x.fiche_id}><td>{x.nom}{x.nb_fiches ? ` (${t("{v0} fiches", { v0: x.nb_fiches })})` : ""}</td><td><BadgeStatut statut={x.statut} /></td>
              <td className="text-end">{taux(x.indicateurs?.[k1]?.taux)}</td><td className="text-end">{taux(x.indicateurs?.[k2]?.taux)}</td>
              <td><Link className="small" to={`/institution/fiches/${x.fiche_id}`}>{t("Voir")}</Link></td></tr>)}</tbody></table>) })()}</div></div>
      </>}
    </>
  )
}

/** Tableau de bord régional (et vues délégations, synthèses reçues, départements en retard). */
function TableauRegion({ liste = false, recues = false, retards = false, membre }) {
  const camp = useCampagnes("departement")
  const [d, erreur] = useDonnees(() => (camp.id ? rpc("inst_tableau_region", { p_campagne: camp.id }) : Promise.resolve(null)), [camp.id])
  const [info, setInfo] = useState(""), [err, setErr] = useState("")
  if (camp.erreur || erreur) return <Alerte>{camp.erreur || erreur}</Alerte>
  let lignes = d?.departements || []
  if (recues) lignes = lignes.filter((x) => x.statut !== "non_publiee")
  if (retards) lignes = lignes.filter((x) => x.statut === "non_publiee" && x.en_retard)
  const c = d?.compteurs
  const echue = !!camp.campagne && camp.campagne.etat !== "a_venir" && camp.campagne.etat !== "ouverte"
  const sansDelegation = (d?.departements || []).filter((x) => !x.delegation_id || !x.active).length
  async function relancer(ids) {
    setErr(""); try { setInfo(t("{v0} relance(s) envoyée(s).", { v0: await rpc("inst_relancer", { p_campagne: camp.id, p_cibles: ids }) })) } catch (x) { setErr(x.message) }
  }
  return (
    <>
      <h1 className="h4">{liste ? t("Délégations départementales") : recues ? t("Synthèses départementales reçues") : retards ? t("Départements en retard") : t("Tableau de bord régional")}</h1>
      <SelecteurCampagne {...camp} vide={<EcranVide texte={t("Vous n'avez pas encore fixé la campagne des synthèses départementales : sans elle, les DDES ne peuvent pas vous remettre leur synthèse.")}
        action={<Link className="btn btn-primary btn-sm" to="/institution/campagnes">{t("Fixer la campagne des synthèses")}</Link>} />} />
      {!d ? (camp.id ? <Chargement /> : null) : <>
        {!liste && !recues && !retards && <Compteurs items={[["Départements", c.departements], ["Délégations actives", c.delegations_actives], ["Synthèses reçues", c.recues, "primary"],
          ["En retard", c.en_retard, c.en_retard ? "danger" : ""], ["En correction", c.correction, c.correction ? "warning" : ""], ["Examinées", c.examinees, "success"]]} />}
        <Alerte>{err}</Alerte><Alerte type="success">{info}</Alerte>
        {retards && peut(membre, "examen") && lignes.some((x) => x.delegation_id) && <button className="btn btn-sm btn-warning mb-2" onClick={() => relancer(lignes.filter((x) => x.delegation_id).map((x) => x.delegation_id))}>{t("Relancer les délégations en retard")}</button>}
        {!lignes.length && <EcranVide icone={retards || recues ? "✅" : "ℹ️"} texte={retards
            ? (echue ? t("Aucun département n'est en retard : toutes les délégations inscrites ont remis leur synthèse.") : t("Aucun département n'est en retard : l'échéance du {v0} n'est pas encore passée.", { v0: date(camp.campagne?.echeance_effective) }))
            : recues ? t("Aucune synthèse reçue pour cette période. Les DDES peuvent la remettre jusqu'au {v0} ; vous serez prévenu à chaque réception. Rien à faire pour l'instant.", { v0: date(camp.campagne?.echeance_effective) })
            : t("Aucun département n'est encore enregistré pour votre région.")} />}
        {(retards || liste) && sansDelegation > 0 && <p className="small text-muted">{accord(sansDelegation, "{v0} département n'a pas encore de délégation inscrite : il ne peut ni remettre de synthèse ni être relancé. C'est à la DDES de ce département de s'inscrire sur la page d'inscription des délégués.",
          "{v0} départements n'ont pas encore de délégation inscrite : ils ne peuvent ni remettre de synthèse ni être relancés. C'est à la DDES de chaque département de s'inscrire sur la page d'inscription des délégués.")}</p>}
        {lignes.length > 0 && <div className="table-responsive"><table className="table table-sm align-middle"><thead><tr><th>{t("Département")}</th><th>{t("Délégation")}</th><th>{t("Établissements rattachés")}</th><th>{t("Synthèse")}</th><th>{t("Publication")}</th><th>{t("Fiches comptées")}</th><th /></tr></thead>
          <tbody>{lignes.map((x) => (
            <tr key={x.departement_id}><td>{x.departement}</td><td>{x.delegation ? (x.active ? t("active") : t("inactive")) : <span className="text-muted">{t("non enregistrée")}</span>}</td>
              <td>{x.etablissements}</td><td><BadgeStatut statut={x.statut} /></td><td>{x.publie_le ? dateHeure(x.publie_le) : "—"}</td><td>{nombre(x.nb_fiches)}</td>
              <td>{x.fiche_id && x.statut !== "non_publiee" && <Link className="btn btn-sm btn-outline-primary" to={`/institution/fiches/${x.fiche_id}`}>{t("Examiner")}</Link>}</td></tr>))}</tbody></table></div>}
        <p className="small text-muted">{t("Les fiches détaillées des établissements ne sont pas accessibles au niveau régional, sauf accès exceptionnel que vous accordez dans « Accès exceptionnels ».")}</p>
      </>}
    </>
  )
}

function Syntheses({ membre, regional }) {
  const naviguer = useNavigate()
  const { periode: travail } = usePeriode()
  const [liste, erreur] = useDonnees(() => rpc("inst_syntheses"), [])
  const [err, setErr] = useState("")
  if (erreur) return <Alerte>{erreur}</Alerte>
  if (!liste) return <Chargement texte={t("Chargement de vos synthèses…")} />
  async function preparer(c) { setErr(""); try { naviguer(`/institution/synthese/${await rpc("inst_synthese_preparer", { p_campagne: c.id })}`) } catch (x) { setErr(x.message) } }
  const enCours = (c) => travail && c.exercice === travail.exercice && c.periode === travail.periode
  return (
    <>
      <h1 className="h4">{regional ? t("Ma synthèse régionale") : t("Ma synthèse départementale")}</h1><Alerte>{err}</Alerte>
      {!liste.length && (regional
        ? <EcranVide texte={t("Vous n'avez pas encore fixé le calendrier de votre synthèse régionale. Allez dans « Campagnes et formules », choisissez « Campagne pour : Ma synthèse régionale », puis revenez ici.")}
            action={membre.role === "titulaire" ? <Link className="btn btn-primary" to="/institution/campagnes?pour=region">{t("Fixer le calendrier de ma synthèse")}</Link>
              : <span className="small text-muted">{t("Seul le titulaire de la délégation fixe ce calendrier.")}</span>} />
        : <EcranVide texte={t("La délégation régionale n'a pas encore fixé le calendrier des synthèses départementales. Rien à faire pour l'instant : vous serez prévenu dans « Notifications » dès qu'elle l'aura fixé.")} />)}
      {liste.length > 0 && <div className="table-responsive"><table className="table align-middle"><tbody>{liste.map((c) => (
        <tr key={c.id} className={enCours(c) ? "table-light" : ""}><td>{c.exercice} — {periode(c.periode)}{enCours(c) && <span className="badge text-bg-primary ms-2">{t("période en cours")}</span>}</td><td>{t("Échéance : ")}{date(c.echeance_effective)}</td>
          <td>{c.fiche ? <BadgeStatut statut={c.fiche.statut} /> : <span className="small text-muted">{t("Non commencée")}</span>}</td>
          <td className="text-end">{c.fiche ? <Link className="btn btn-sm btn-outline-primary" to={`/institution/synthese/${c.fiche.id}`}>{t("Ouvrir")}</Link>
            : c.ouvert && c.type !== "regionale" && peut(membre, "synthese") ? <button className="btn btn-sm btn-primary" onClick={() => preparer(c)}>{t("Préparer")}</button> : null}</td></tr>))}</tbody></table></div>}
    </>
  )
}

/** Écran sans données : ce que cela signifie, et l'action à faire s'il y en a une. */
function EcranVide({ texte, action, icone = "ℹ️" }) {
  return <div className="alert alert-light border d-flex flex-column flex-sm-row gap-2 align-items-sm-center justify-content-between" role="status">
    <span><span aria-hidden="true" className="me-1">{icone}</span>{texte}</span>{action && <span className="flex-shrink-0">{action}</span>}</div>
}

/**
 * Publication impossible d'avance (campagne fermée), affichée en haut de page pour être vue sans défilement :
 * 1. ce qui bloque (période, auteur, échéance) ; 2. le travail est conservé ; 3. la démarche, avec le lien utile.
 */
function BlocagePublication({ campagne: c, niveau }) {
  return (
    <div className="alert alert-warning small" id="blocage-publication" role="status">
      <div className="fw-semibold">{t("Publication impossible pour le moment")}</div>
      <p className="mb-1">{t("La campagne du {v0} {v1}, fixée par {v2} (échéance : {v3}), est fermée.", { v0: periode(c.periode), v1: c.exercice, v2: c.auteur || "NexIA School", v3: date(c.echeance_effective) })}</p>
      <p className="mb-1">{t("Votre travail est conservé : vous pouvez continuer à modifier et enregistrer vos textes.")}</p>
      {niveau === "region"
        ? <p className="mb-0">{t("Pour publier, fixez une campagne ouverte pour cette période.")} <Link to="/institution/campagnes?pour=region">{t("Fixer le calendrier de ma synthèse")}</Link></p>
        : <p className="mb-0">{t("Pour publier, demandez à votre délégation régionale de fixer une campagne ouverte pour cette période.")} <Link to="/institution/courriers?onglet=dres">{t("Écrire à la délégation régionale")}</Link></p>}
    </div>
  )
}

function EditeurSynthese({ membre, regional }) {
  const { id } = useParams()
  const [f, erreur, recharger] = useDonnees(() => rpc("inst_fiche_lire", { p_fiche: id }), [id])
  const [b, setB] = useState(null), [err, setErr] = useState(""), [info, setInfo] = useState(""), [conso, setConso] = useState(null)
  // remplissage automatique, rubrique par rubrique ; le texte écrit à la main est gardé pour être rendu si l'on revient au manuel
  const [auto, setAuto] = useState({ observations: false, difficultes: false, recommandations: false }), manuel = useRef({})
  useEffect(() => { if (f) setB(normaliserBrouillon(f.brouillon)) }, [f])
  useEffect(() => {   // données reçues entre-temps : les rubriques automatiques suivent la consolidation
    if (!conso || !f) return
    setB((x) => (x ? { ...x, ...Object.fromEntries(Object.keys(auto).filter((k) => auto[k]).map((k) => [k, redigerRubrique(k, conso, f.niveau)])) } : x))
  }, [conso])  // eslint-disable-line react-hooks/exhaustive-deps
  const [campEtab] = useDonnees(() => (f ? rpc("inst_campagnes_lire", { p_niveau: f.niveau === "region" ? "departement" : "etablissement" }) : Promise.resolve([])), [f?.id])
  const [campMemeNiveau] = useDonnees(() => (f ? rpc("inst_campagnes_lire", { p_niveau: f.niveau }) : Promise.resolve(null)), [f?.id])
  useEffect(() => {
    const c = (campEtab || []).find((x) => x.exercice === f?.exercice && x.periode === f?.periode && (x.type || "pedagogique") === (f?.campagne?.type || "pedagogique"))
    if (c) rpc("inst_consolidation", { p_campagne: c.id }).then(setConso).catch(() => setConso(null))
  }, [campEtab, f?.exercice, f?.periode, f?.campagne?.type])
  if (erreur) return <Alerte>{erreur}</Alerte>
  if (!f || !b) return <Chargement />
  const modifiable = ["brouillon", "prete", "correction_demandee", "corrigee"].includes(f.statut) && peut(membre, "synthese") && f.campagne?.type !== "regionale"
  const bloquante = modifiable && campMemeNiveau ? campagneBloquante(f, campMemeNiveau) : null
  const enregistrer = async () => { setErr(""); try { await rpc("inst_fiche_enregistrer", { p_fiche: id, p_donnees: b }); setInfo(t("Enregistré.")) } catch (x) { setErr(x.message) } }
  async function publier() {
    setErr(""); setInfo("")
    try {
      await rpc("inst_fiche_enregistrer", { p_fiche: id, p_donnees: b })
      let r
      try { r = await rpc("inst_fiche_publier", { p_fiche: id, p_confirmer: false }) } catch (x) {
        if (!/confirmez/i.test(x.message) || !confirm(t("La consolidation est partielle (documents manquants). Publier quand même ?"))) throw x
        r = await rpc("inst_fiche_publier", { p_fiche: id, p_confirmer: true })
      }
      setInfo(r.destinataire ? t("Synthèse publiée (version {v0}) et transmise à : {v1}.", { v0: r.version, v1: r.destinataire }) : t("Synthèse publiée (version {v0}).", { v0: r.version }))
      recharger()
    } catch (x) { setErr(x.message) }
  }
  const pub = f.publiee
  return (
    <>
      <Link className="small" to="/institution/synthese">← {regional ? t("Ma synthèse régionale") : t("Ma synthèse départementale")}</Link>
      <div className="d-flex justify-content-between flex-wrap gap-2 mt-1"><h1 className="h4">{f.niveau === "region" ? t("Synthèse régionale") : t("Synthèse départementale")} — {periode(f.periode)} {f.exercice}</h1>
        <div className="d-flex flex-wrap gap-2 align-items-start"><BadgeStatut statut={f.statut} />
          {modifiable && <button className="btn btn-sm btn-primary" onClick={publier} disabled={!!bloquante} aria-describedby={bloquante ? "blocage-publication" : undefined}
            title={bloquante ? t("Publication impossible : la campagne est fermée.") : undefined}>{t("Publier")}</button>}
          {(modifiable || pub) && <button className="btn btn-sm btn-outline-secondary" onClick={() => synthesePdf({ fiche: f, donnees: modifiable ? b : pub.donnees, indicateurs: modifiable ? { ...conso, attendus: conso?.attendus } : pub.indicateurs, version: modifiable ? null : pub.version, publieLe: pub?.publie_le, publiePar: pub?.publie_par })}>{modifiable ? t("Aperçu PDF") : t("PDF")}</button>}</div></div>
      {bloquante && <BlocagePublication campagne={bloquante} niveau={f.niveau} />}
      <Alerte>{err}</Alerte><Alerte type="success">{info}</Alerte>
      {f.campagne?.type === "regionale" && <BandeauRetraitRegionales delegation />}
      <div className="card mb-3"><div className="card-body"><h2 className="h6">{modifiable ? t("Consolidation en direct (figée au moment de la publication)") : t("Consolidation publiée")}</h2>
        {modifiable ? (conso ? <><p className="small">{t("Documents reçus : {v0} sur {v1} attendus.", { v0: conso.recus, v1: conso.attendus })}</p><TableIndicateurs indicateurs={conso.indicateurs} consolide /></> : <p className="small text-muted">{t("Aucune donnée reçue pour cette période.")}</p>)
          : pub ? <VueSynthese pub={pub} /> : <p className="small text-muted">{t("Aucune version publiée.")}</p>}</div></div>
      {modifiable && <div className="card mb-3"><div className="card-body">
        <p className="small text-muted mb-2 synthese-aide-auto">{peutRediger(conso)
          ? t("Pour chaque rubrique, écrivez vous-même ou activez « Remplir automatiquement » : le texte est alors rédigé à partir des {v0} document(s) reçu(s) et suit les données reçues. Désactivez pour revenir à votre propre texte.", { v0: conso.recus })
          : t("Le remplissage automatique sera disponible dès qu'au moins un document aura été reçu pour cette période.")}</p>
        {[["observations", "Observations"], ["difficultes", "Difficultés"], ["recommandations", "Recommandations"]].map(([k, l]) => (
          <div className="mb-3" key={k} data-rubrique={k}>
            <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-1">
              <label className="form-label small mb-0" htmlFor={`syn-${k}`}>{t(l)}</label>
              <div className="form-check form-switch mb-0 small">
                <input className="form-check-input" type="checkbox" role="switch" id={`syn-auto-${k}`} checked={auto[k]} disabled={!peutRediger(conso)}
                  onChange={(e) => {
                    const on = e.target.checked
                    if (on) { manuel.current[k] = b[k]; setB({ ...b, [k]: redigerRubrique(k, conso, f.niveau) }) }
                    else if ((manuel.current[k] || "").trim()) setB({ ...b, [k]: manuel.current[k] })
                    setAuto({ ...auto, [k]: on })
                  }} />
                <label className="form-check-label" htmlFor={`syn-auto-${k}`}>{t("Remplir automatiquement")}</label>
              </div>
            </div>
            <textarea className={`form-control${auto[k] ? " bg-body-tertiary" : ""}`} id={`syn-${k}`} rows={auto[k] ? 7 : 3} maxLength={4000} value={b[k]} readOnly={auto[k]}
              onChange={(e) => setB({ ...b, [k]: e.target.value })} />
            {auto[k] && <div className="form-text">{t("Texte rédigé automatiquement à partir des données reçues. Désactivez l'interrupteur pour le modifier.")}</div>}
          </div>))}
        <div className="d-flex gap-2"><button className="btn btn-outline-primary btn-sm" onClick={enregistrer}>{t("Enregistrer")}</button>
          <button className="btn btn-primary btn-sm" onClick={publier} disabled={!!bloquante} aria-describedby={bloquante ? "blocage-publication" : undefined}
            title={bloquante ? t("Publication impossible : la campagne est fermée.") : undefined}>{t("Publier")}</button></div>
      </div></div>}
      <div className="card"><div className="card-body"><HistoriqueFiche fiche={f} /></div></div>
    </>
  )
}

/** Courriers : rédaction, envoi (périmètre vérifié par le serveur), suivi ; courriers reçus de la délégation régionale. */
function Courriers({ membre, delegation }) {
  const [params] = useSearchParams()
  const versDres = params.get("onglet") === "dres" && delegation.niveau === "departement" && peut(membre, "courriers")
  const [onglet, setOnglet] = useState(params.get("onglet") === "recus" ? "recus" : versDres ? "nouveau" : "envoyes")
  const [envoyes, e1, rechargerEnvoyes] = useDonnees(() => rpc("inst_courriers_envoyes"), [])
  const [recus, e2, rechargerRecus] = useDonnees(() => rpc("inst_courriers_recus"), [])
  const [ouvert, setOuvert] = useState(null), [info, setInfo] = useState("")
  if (e1 || e2) return <Alerte>{e1 || e2}</Alerte>
  return (
    <>
      <h1 className="h4">{t("Courriers")}</h1>
      <ul className="nav nav-tabs mb-3">
        <li className="nav-item"><button className={`nav-link ${onglet === "envoyes" ? "active" : ""}`} onClick={() => setOnglet("envoyes")}>{t("Courriers envoyés")}</button></li>
        {peut(membre, "courriers") && <li className="nav-item"><button className={`nav-link ${onglet === "nouveau" ? "active" : ""}`} onClick={() => setOnglet("nouveau")}>{t("Nouveau courrier")}</button></li>}
        <li className="nav-item"><button className={`nav-link ${onglet === "recus" ? "active" : ""}`} onClick={() => setOnglet("recus")}>{t("Courriers reçus")}
          {recus?.some((c) => !c.lu_le) && <span className="badge text-bg-primary ms-1">{recus.filter((c) => !c.lu_le).length}</span>}</button></li>
      </ul>
      <Alerte type="success" onFermer={() => setInfo("")}>{info}</Alerte>
      {onglet === "nouveau" && <RedactionCourrier delegation={delegation} membre={membre} versDres={versDres} onEnvoye={(m) => { setInfo(m); rechargerEnvoyes(); setOnglet("envoyes") }} />}
      {onglet === "envoyes" && (!envoyes ? <Chargement /> : <>
        {!envoyes.length && <EcranVide texte={delegation.niveau === "departement" ? t("Vous n'avez encore envoyé aucun courrier. Pour écrire aux établissements de votre département, ouvrez « Nouveau courrier ».")
          : t("Vous n'avez encore envoyé aucun courrier. Pour écrire aux délégations départementales de votre région, ouvrez « Nouveau courrier ».")}
          action={peut(membre, "courriers") ? <button className="btn btn-sm btn-primary" onClick={() => setOnglet("nouveau")}>{t("Nouveau courrier")}</button> : null} />}
        {envoyes.map((c) => <div className="card mb-2" key={c.id}><div className="card-body py-2">
          <div className="d-flex justify-content-between flex-wrap gap-2"><button className="btn btn-link p-0 text-start" onClick={() => setOuvert(ouvert === c.id ? null : c.id)}>
            {c.reference || t("Non envoyé")} — {c.objet}</button>
            <span className="small text-muted">{typeCourrier(c.type, c.type_libelle)} · {statutCourrier(c.statut)} · {c.envoye_le ? dateHeure(c.envoye_le) : dateHeure(c.cree_le)}
              {c.statut !== "brouillon" && ` · ${suiviLecture(c.destinataires)}`}</span></div>
          {ouvert === c.id && <div className="mt-2 small">
            <div style={{ whiteSpace: "pre-wrap" }} className="mb-2">{c.corps}</div>
            <SignatureAffichee signature={c.signature} />
            {c.pieces.map((p) => <Piece key={p} chemin={p} />)}
            <table className="table table-sm mt-2"><tbody>{c.destinataires.map((d) => <tr key={d.id}><td>{d.nom}</td><td>{statutCourrier(d.statut)}</td><td>{d.lu_le ? dateHeure(d.lu_le) : "—"}</td>
              <td>{d.reponses.map((r, i) => <div key={i}><span className="text-muted">{dateHeure(r.le)} · {r.auteur} :</span> {r.texte} {r.pieces.map((p) => <Piece key={p} chemin={p} />)}</div>)}</td></tr>)}</tbody></table>
            <div className="d-flex gap-2"><button className="btn btn-sm btn-outline-secondary" onClick={() => courrierPdf(c, c.destinataires.map((d) => d.nom))}>{t("PDF")}</button>
              {c.statut === "brouillon" && peut(membre, "courriers") && <RedactionCourrier delegation={delegation} membre={membre} brouillon={c} onEnvoye={(m) => { setInfo(m); rechargerEnvoyes() }} compact />}
              {c.statut === "envoye" && <button className="btn btn-sm btn-outline-secondary" onClick={async () => { await rpc("inst_courrier_archiver", { p_courrier: c.id }); rechargerEnvoyes() }}>{t("Archiver")}</button>}</div>
          </div>}
        </div></div>)}
      </>)}
      {onglet === "recus" && (!recus ? <Chargement /> : <>
        <p className="small text-muted">{delegation.niveau === "departement"
          ? t("Courriers reçus de votre délégation régionale et des établissements de votre département. Pour écrire à votre délégation régionale, ouvrez « Nouveau courrier » et choisissez « Ma délégation régionale (DRES) ».")
          : t("Courriers reçus des délégations départementales et des établissements de votre région.")}</p>
        {!recus.length && <EcranVide texte={delegation.niveau === "departement"
          ? t("Aucun courrier reçu pour le moment. Rien à faire : vous serez prévenu dans « Notifications » à chaque nouveau courrier.")
          : t("Aucun courrier reçu des délégations départementales ou des établissements pour le moment. Vous serez prévenu dans « Notifications » à chaque nouveau courrier.")} />}
        <div className="list-group mb-3">{recus.map((c) => <button key={c.destinataire_id} className={`list-group-item list-group-item-action ${ouvert === c.destinataire_id ? "active" : ""}`}
          onClick={async () => { setOuvert(c.destinataire_id); if (!c.lu_le) { await rpc("inst_courrier_lu", { p_destinataire: c.destinataire_id }); rechargerRecus() } }}><span className={c.lu_le ? "" : "fw-semibold"}>{c.reference} — {c.objet}</span> <span className="small">· {c.expediteur?.nom}{c.signature ? ` · ${t("signé")}` : ""}</span></button>)}</div>
        {(() => { const c = recus.find((x) => x.destinataire_id === ouvert); return c && <LectureCourrier c={c} dossier={`reponses/${delegation.id}`} recharger={rechargerRecus} peutRepondre={peut(membre, "courriers")} /> })()}
      </>)}
    </>
  )
}

function RedactionCourrier({ delegation, membre, brouillon, versDres = false, onEnvoye, compact = false }) {
  const [types] = useDonnees(() => rpc("inst_courrier_types_lire"), [])
  const [perimetre] = useDonnees(() => rpc("inst_perimetre"), [])
  const [couverture] = useDonnees(() => rpc("inst_courrier_couverture"), [])
  const regional = delegation.niveau !== "departement"
  // DDES : écrire aux établissements (descendant) ou à sa DRES (montant, courrier signé)
  const [montant, setMontant] = useState(brouillon ? !!brouillon.montant : versDres)
  const [f, setF] = useState({ id: brouillon?.id || null, type: brouillon?.type || "rappel", objet: brouillon?.objet || "", corps: brouillon?.corps || "", date_limite: brouillon?.date_limite || "", pieces: brouillon?.pieces || [] })
  const [dest, setDest] = useState([]), [tous, setTous] = useState(false), [fichier, setFichier] = useState(null), [err, setErr] = useState(""), [envoi, setEnvoi] = useState(false)
  const [pret, setPret] = useState(!!brouillon?.corps?.trim())
  const [signature, setSignature] = useState({ nom: [membre?.prenom, membre?.nom].filter(Boolean).join(" "), qualite: membre?.fonction || t("Le Délégué départemental") })
  const possibles = (perimetre || []).filter((x) => (delegation.niveau === "departement" ? x.rattachement === "verifie" : x.actif))
  const proposes = typesPour(types, montant)
  useEffect(() => { if (types && !proposes.some((x) => x.code === f.type)) setF((x) => ({ ...x, type: proposes[0]?.code || x.type })) }, [types, montant])  // eslint-disable-line react-hooks/exhaustive-deps
  const signe = montant && signature.nom?.trim() && signature.qualite?.trim()
  async function sauver() {
    const piece = await deposerPiece(`courriers/${delegation.id}`, fichier)
    const p = { ...f, pieces: piece ? [...f.pieces, piece] : f.pieces }
    const id = await rpc("inst_courrier_enregistrer", { p: { ...p, date_limite: p.date_limite || null, montant } }); setF({ ...p, id }); setFichier(null); return id
  }
  async function action(envoyer) {
    setErr(""); setEnvoi(true)
    let enregistre = false
    try {
      const id = await sauver()
      enregistre = true
      if (!envoyer) { onEnvoye?.(t("Courrier enregistré sans être envoyé : personne n'a été prévenu. Vous le retrouverez dans « Courriers envoyés » pour l'envoyer plus tard.")); return }
      if (!confirm(t("Un courrier envoyé ne peut plus être modifié. Envoyer maintenant ?"))) return
      if (montant) {
        const r = await rpc("inst_courrier_envoyer_dres", { p_courrier: id, p_signature: signature })
        onEnvoye?.(t("Courrier signé envoyé à {v0} (réf. {v1}).", { v0: r?.destinataire || t("votre délégation régionale"), v1: r?.reference || "" }))
        return
      }
      const r = await rpc("inst_courrier_envoyer", { p_courrier: id, p_destinataires: tous ? null : dest, p_tous: tous })
      onEnvoye?.(accord(r?.destinataires ?? 0, "Courrier envoyé (réf. {v1}) : {v0} destinataire prévenu dans son espace NexIA School.", "Courrier envoyé (réf. {v1}) : {v0} destinataires prévenus dans leur espace NexIA School.", { v1: r?.reference || "" }))
    } catch (x) {
      setErr(enregistre && envoyer ? t("Le courrier est enregistré, mais il n'a pas été envoyé : {v0}", { v0: x.message }) : x.message)
    } finally { setEnvoi(false) }
  }
  return (
    <div className={compact ? "w-100 mt-2" : "card"}><div className={compact ? "" : "card-body"}>
      <Alerte>{err}</Alerte>
      {!regional && <div className="mb-3" role="radiogroup" aria-label={t("Écrire à")}>
        <span className="form-label small d-block">{t("Écrire à")}</span>
        <div className="btn-group btn-group-sm" role="group">
          <input type="radio" className="btn-check" name={`cible-${f.id || "n"}`} id={`cible-bas-${f.id || "n"}`} checked={!montant} disabled={!!f.id} onChange={() => setMontant(false)} />
          <label className="btn btn-outline-primary" htmlFor={`cible-bas-${f.id || "n"}`}>{t("Établissements de mon département")}</label>
          <input type="radio" className="btn-check" name={`cible-${f.id || "n"}`} id={`cible-dres-${f.id || "n"}`} checked={montant} disabled={!!f.id} onChange={() => setMontant(true)} />
          <label className="btn btn-outline-primary" htmlFor={`cible-dres-${f.id || "n"}`}>{t("Ma délégation régionale (DRES)")}</label>
        </div>
        {montant && <div className="form-text">{t("Le courrier est adressé à la DRES de votre région ({v0}) et part signé : indiquez le nom et la qualité du signataire.", { v0: delegation.region || "" })}</div>}
      </div>}
      <div className="row g-2">
        <div className="col-md-4"><label className="form-label small" htmlFor="c-type">{t("Type")}</label>
          <select className="form-select form-select-sm" id="c-type" aria-describedby="c-type-aide" value={f.type} onChange={(e) => setF({ ...f, type: e.target.value })}>{proposes.map((x) => <option key={x.code} value={x.code}>{typeCourrier(x.code, x.libelle)}</option>)}</select>
          {AIDES_COURRIER[f.type] && <div className="form-text" id="c-type-aide">{t(AIDES_COURRIER[f.type])}</div>}</div>
        <div className="col-md-8"><label className="form-label small" htmlFor="c-objet">{t("Objet")}</label>
          <input className="form-control form-control-sm" id="c-objet" maxLength={200} value={f.objet} onChange={(e) => setF({ ...f, objet: e.target.value })} /></div>
        <div className="col-12"><RedactionAssistee id="c-corps" corps={f.corps} onCorps={(corps) => setF((x) => ({ ...x, corps }))} onPret={setPret}
          contexte={{ expediteur: regional ? "dres" : "ddes", destinataire: montant ? "dres" : regional ? "ddes" : "etablissement", type: f.type, objet: f.objet, date_limite: f.date_limite || null,
            signature: montant ? [] : [delegation.nom] }} /></div>
        <div className="col-md-4"><label className="form-label small" htmlFor="c-limite">{montant ? t("Réponse souhaitée avant le (facultatif)") : t("Date limite de réponse (facultative)")}</label>
          <input className="form-control form-control-sm" id="c-limite" type="date" value={f.date_limite || ""} onChange={(e) => setF({ ...f, date_limite: e.target.value })} /></div>
        <div className="col-md-8"><label className="form-label small" htmlFor="c-piece">{t("Pièce jointe (PDF ou image, 5 Mo)")}</label>
          <input className="form-control form-control-sm" id="c-piece" type="file" accept="application/pdf,image/jpeg,image/png,image/webp" onChange={(e) => setFichier(e.target.files?.[0] || null)} />
          {f.pieces.length > 0 && <div className="small">{f.pieces.map((p) => <Piece key={p} chemin={p} />)}</div>}</div>
      </div>
      {montant ? <>
        <div className="mt-3 small"><span className="form-label small d-block">{t("Destinataire")}</span>{t("La délégation régionale de votre région ({v0}).", { v0: delegation.region || "" })}</div>
        <BlocSignature id="c-sig" valeur={signature} onChange={setSignature} obligatoire titre={t("Signature du courrier (obligatoire)")} />
      </> : <div className="mt-3"><span className="form-label small d-block">{t("Destinataires")}</span>
        <div className="form-check"><input className="form-check-input" type="checkbox" id="c-tous" checked={tous} onChange={(e) => setTous(e.target.checked)} />
          <label className="form-check-label small" htmlFor="c-tous">{!regional ? (couverture ? accord(couverture.destinataires, "Tous les établissements de mon département ({v0} confirmé)", "Tous les établissements de mon département ({v0} confirmés)") : t("Tous les établissements de mon département"))
            : couverture ? t("Toutes les délégations de ma région ({v0} inscrites sur {v1} départements)", { v0: couverture.destinataires, v1: couverture.departements }) : t("Toutes les délégations départementales de ma région")}</label></div>
        {regional && couverture?.sans_delegation?.length > 0 && <div className="form-text">{t("Ces départements n'ont pas encore de délégation inscrite et ne recevront pas ce courrier : {v0}.", { v0: couverture.sans_delegation.join(", ") })}</div>}
        {!regional && couverture?.a_confirmer > 0 && <div className="form-text">{accord(couverture.a_confirmer, "{v0} établissement attend votre confirmation dans « Établissements de mon département » : il ne recevra pas ce courrier avant.", "{v0} établissements attendent votre confirmation dans « Établissements de mon département » : ils ne recevront pas ce courrier avant.")}</div>}
        {!tous && <div className="border rounded p-2" style={{ maxHeight: 200, overflow: "auto" }}>{possibles.map((x) => (
          <div className="form-check" key={x.id}><input className="form-check-input" type="checkbox" id={`d-${x.id}`} checked={dest.includes(x.id)} onChange={(e) => setDest(e.target.checked ? [...dest, x.id] : dest.filter((i) => i !== x.id))} />
            <label className="form-check-label small" htmlFor={`d-${x.id}`}>{x.nom}{x.departement ? ` (${x.departement})` : ""}</label></div>))}
          {!possibles.length && <span className="small text-muted">{t("Aucun destinataire possible pour le moment.")}</span>}</div>}
      </div>}
      <div className="d-flex gap-2 mt-3"><button className="btn btn-sm btn-outline-primary" disabled={envoi} onClick={() => action(false)}>{t("Enregistrer sans envoyer")}</button>
        <button className="btn btn-sm btn-outline-secondary" onClick={() => courrierPdf({ ...f, type_libelle: typeCourrier(f.type, (types || []).find((x) => x.code === f.type)?.libelle), expediteur: { nom: delegation.nom }, signature: montant ? signature : null }, montant ? [t("Délégation régionale")] : [])}>{t("Aperçu PDF")}</button>
        <button className="btn btn-sm btn-primary" disabled={envoi || !pret || !f.objet.trim() || (montant ? !signe : (!tous && !dest.length))} onClick={() => action(true)}>{montant ? t("Signer et envoyer à la DRES") : t("Envoyer")}</button></div>
      {!pret && <div className="form-text">{t("« Envoyer » devient disponible quand la lettre est rédigée (bouton « Terminer »).")}</div>}
      {pret && montant && !signe && <div className="form-text">{t("Indiquez le nom et la qualité du signataire pour envoyer le courrier.")}</div>}
    </div></div>
  )
}

/** IA : connexion de l'assistant de la délégation par l'adresse de connexion (OAuth, droits du compte, actions confirmées),
 *  exemples de demandes, données autorisées, assistants connectés et dernières demandes. Les anciennes clés personnelles
 *  restent valables côté serveur mais ne sont plus proposées ni affichées ici. */
const EXEMPLES_IA = {
  region: [
    ["Consulter", ["« Quels départements n'ont pas encore remis leur synthèse du 1er trimestre ? »", "« Résume les résultats scolaires de la région et compare-les par département. »"]],
    ["Courriers et relances", ["« Relance les départements en retard. »", "« Envoie une note à toutes les DDES de la région avec une date limite. »"]],
    ["Examen des synthèses", ["« Demande une correction à la DDES du Mfoundi : le nombre d'établissements est incohérent. »", "« Marque la synthèse du Mfoundi comme examinée. »"]],
    ["Campagnes et synthèse régionale", ["« Crée la campagne de ma synthèse régionale du 3e trimestre. »", "« Où en est ma synthèse régionale ? Rédige les observations à partir des synthèses reçues. »", "« Publie ma synthèse régionale. »"]],
    ["Accès exceptionnels", ["« Accorde un accès exceptionnel de 7 jours à l'établissement X du département Y. »"]],
  ],
  departement: [
    ["Consulter", ["« Quels établissements n'ont pas encore transmis leur fiche du 1er trimestre ? »", "« Résume les résultats scolaires de mon département et compare-les à l'an dernier. »", "« Montre-moi la fiche du Collège X et ses anomalies. »"]],
    ["Courriers et relances", ["« Lis mes courriers non lus et propose une réponse au dernier. »", "« Envoie une note circulaire à tous les établissements sur la rentrée. »", "« Relance les établissements en retard. »"]],
    ["Examen des fiches", ["« Demande une correction au Lycée Y : l'effectif des filles est incohérent. »", "« Marque la fiche du Collège X comme examinée, appréciation satisfaisante. »"]],
    ["Synthèse et campagnes", ["« Où en est ma synthèse ? Rédige les observations à partir des fiches reçues. »", "« Publie ma synthèse. »", "« Prolonge l'échéance de la campagne du 2e trimestre au 15 mars. »"]],
  ],
}
const DONNEES_IA = { statuts: "Qui a transmis sa fiche ou sa synthèse, et quand", indicateurs: "Les chiffres d'ensemble (taux et totaux)", detail_lignes: "Le contenu détaillé des fiches", noms_enseignants: "Les noms des enseignants", courriers: "Le suivi de vos courriers" }
const DEMANDES_IA = {
  contexte: "Présentation de votre délégation", tableau_de_bord: "Suivi des transmissions", consolidation: "Chiffres consolidés", detail_fiche: "Lecture d'une fiche ou d'une synthèse reçue",
  courriers: "Suivi des courriers", resultats_scolaires: "Résultats scolaires", notifications: "Lecture des notifications", marquer_notifications_lues: "Notifications marquées comme lues",
  courriers_recus: "Lecture des courriers reçus", destinataires: "Liste des destinataires possibles", envoyer_courrier: "Envoi d'un courrier", repondre_courrier: "Réponse à un courrier",
  marquer_courrier_lu: "Courrier marqué comme lu", archiver_courrier: "Courrier archivé", relancer: "Relance des retardataires", commenter_fiche: "Commentaire sur une fiche ou une synthèse",
  demander_correction: "Demande de correction", marquer_fiche_examinee: "Fiche ou synthèse marquée comme examinée", ma_synthese: "Consultation de votre synthèse",
  rediger_synthese: "Rédaction de votre synthèse", publier_synthese: "Publication de votre synthèse", campagnes: "Consultation des campagnes",
  enregistrer_campagne: "Création ou modification d'une campagne", acces_exceptionnels: "Consultation des accès exceptionnels",
  accorder_acces_exceptionnel: "Accès exceptionnel accordé", retirer_acces_exceptionnel: "Accès exceptionnel retiré",
}
const demandeIa = (outil) => t(DEMANDES_IA[outil] || "Demande de votre assistant")

function IaApi({ regional }) {
  const [d, erreur, recharger] = useDonnees(() => rpc("inst_ia_cles"), [])
  const [err, setErr] = useState(""), [info, setInfo] = useState("")
  if (erreur) return <Alerte>{erreur}</Alerte>
  if (!d) return <Chargement />
  const connectes = (d.applications || []).filter((a) => !a.revoque_le)
  async function deconnecter(a) {
    if (!confirm(t("Déconnecter cet assistant ? Il ne pourra plus accéder à votre espace."))) return
    setErr(""); setInfo("")
    try { await rpc("inst_ia_revoquer", { p_id: a.id }); setInfo(t("Assistant déconnecté : il n'a plus accès à votre espace.")); recharger() } catch (x) { setErr(x.message) }
  }
  return (
    <>
      <h1 className="h4">{t("IA")}</h1>
      <p className="small">{t("Posez vos questions à votre assistant d'IA (Claude, ChatGPT, Grok…) en langage courant : il consulte votre espace et peut agir pour vous.")}</p>
      <Alerte>{err}</Alerte><Alerte type="success">{info}</Alerte>
      <div className="card mb-3"><div className="card-body">
        <h2 className="h6">{t("Connecter mon assistant (Claude, ChatGPT, Grok…)")}</h2>
        <label className="small mb-1" htmlFor="adresse-connexion">{t("Adresse de connexion")}</label>
        <div className="input-group mb-3" style={{ maxWidth: 520 }}><input id="adresse-connexion" className="form-control font-monospace" readOnly value={URL_MCP} onFocus={(e) => e.target.select()} />
          <Copier texte={URL_MCP} libelle={t("Copier")} libelleFait={t("Adresse copiée")} className="btn btn-outline-primary" /></div>
        <ol className="small mb-3">
          <li>{t("Dans votre assistant (Claude ou Grok : Paramètres → Connecteurs → « Ajouter un connecteur personnalisé »), nommez le connecteur « NexIA School » et collez l'adresse de connexion.")}</li>
          <li>{t("Cliquez sur « Se connecter ». La page NexIA School s'ouvre : connectez-vous avec le compte de votre délégation.")}</li>
          <li>{t("Cochez « Autoriser aussi les actions » si vous souhaitez que votre assistant puisse agir pour vous, puis cliquez sur « Autoriser ».")}</li>
        </ol>
        <ul className="small text-muted mb-0">
          <li>{t("Votre assistant agit avec les droits du compte de votre délégation : il ne voit que ce que ce compte peut voir.")}</li>
          <li>{t("Toute action faite en votre nom vous est d'abord présentée : rien n'est fait sans votre accord.")}</li>
          <li>{t("Vos demandes passent par l'entreprise qui fournit votre assistant, qui peut les traiter hors du Cameroun ; aucun nom d'élève ne lui est transmis.")}</li>
        </ul>
      </div></div>
      <div className="card mb-3"><div className="card-body">
        <h2 className="h6">{t("Ce que vous pouvez demander à votre assistant")}</h2>
        <p className="small">{t("Parlez-lui comme à un collaborateur, en français ou en anglais. Exemples :")}</p>
        <div className="row g-3">{EXEMPLES_IA[regional ? "region" : "departement"].map(([titre, exemples]) => <div className="col-md-6" key={titre}>
          <div className="small fw-semibold">{t(titre)}</div>
          <ul className="small mb-0">{exemples.map((e) => <li key={e}>{t(e)}</li>)}</ul></div>)}</div>
        <p className="small text-muted mt-3 mb-0">{t("Pour les actions, cochez « Autoriser aussi les actions » lors de la connexion. Un collaborateur n'agit que dans ses propres droits, et certaines opérations sont réservées au titulaire. Restent dans l'application : la gestion des collaborateurs et les exports PDF ou Excel.")}</p>
      </div></div>
      <div className="card mb-3"><div className="card-body small">
        <h2 className="h6">{t("Ce que votre assistant peut consulter")}</h2>
        {d.categories.length ? <ul className="mb-0">{d.categories.map((c) => <li key={c}>{t(DONNEES_IA[c] || CATEGORIES_IA[c] || c)}</li>)}</ul>
          : <p className="mb-0 text-muted">{t("Aucune donnée n'est ouverte aux assistants pour le moment.")}</p>}
      </div></div>
      <div className="card mb-3"><div className="card-body small">
        <h2 className="h6">{t("Assistants connectés")}</h2>
        {!connectes.length ? <p className="mb-0 text-muted">{t("Aucun assistant n'est connecté pour le moment. Suivez les trois étapes ci-dessus pour en connecter un.")}</p>
          : <ul className="list-unstyled mb-0">{connectes.map((a) => <li key={a.id} className="d-flex flex-wrap justify-content-between align-items-center gap-2 border-bottom py-2">
              <span><strong>{a.libelle || t("Assistant")}</strong> · {a.actions ? t("peut consulter et agir") : t("peut seulement consulter")}
                <span className="text-muted"> · {t("connecté le {v0}", { v0: date(a.cree_le) })}{a.dernier_usage ? ` · ${t("dernière demande le {v0}", { v0: dateHeure(a.dernier_usage) })}` : ""}</span></span>
              <button className="btn btn-sm btn-outline-danger" onClick={() => deconnecter(a)}>{t("Déconnecter")}</button></li>)}</ul>}
      </div></div>
      {d.appels.length > 0 && <div className="card"><div className="card-body small">
        <h2 className="h6">{t("Dernières demandes faites par votre assistant")}</h2>
        <ul className="mb-0">{d.appels.slice(0, 15).map((a, i) => <li key={i}>{dateHeure(a.le)} · {demandeIa(a.outil)}</li>)}</ul>
      </div></div>}
    </>
  )
}

function ParametresEspace({ espace, recharger }) {
  const { membre, delegation, collaborateurs } = espace
  const [nom, setNom] = useState(""), [prenom, setPrenom] = useState(""), [fonction, setFonction] = useState(""), [perms, setPerms] = useState(["courriers"]), [err, setErr] = useState("")
  const [fiche, setFiche] = useState(null)
  async function agir(f) { setErr(""); try { await f() } catch (x) { setErr(x.message) } }
  const ajouter = () => agir(async () => {
    const r = await rpc("inst_collaborateur_creer", { p_nom: nom, p_prenom: prenom, p_permissions: perms, p_fonction: fonction })
    setFiche({ nom: r.nom, code: r.code }); setNom(""); setPrenom(""); setFonction(""); setPerms(["courriers"]); recharger()
  })
  const nouveauCode = (c) => agir(async () => {
    if (!confirm(t("Générer un nouveau code pour {v0} ? L'ancien ne fonctionnera plus.", { v0: `${c.nom} ${c.prenom}`.trim() }))) return
    const r = await rpc("inst_collaborateur_nouveau_code", { p_membre: c.id }); setFiche({ nom: r.nom, code: r.code })
  })
  const retirer = (c) => agir(async () => {
    if (!confirm(t("Retirer ce collaborateur ? Il ne pourra plus accéder à l'espace de la délégation."))) return
    await rpc("inst_collaborateur_retirer", { p_membre: c.id }); recharger()
  })
  const changerDroits = (c, p, oui) => agir(async () => {
    await rpc("inst_collaborateur_droits", { p_membre: c.id, p_permissions: oui ? [...c.permissions, p] : c.permissions.filter((x) => x !== p) }); recharger()
  })
  const [journal] = useDonnees(() => (membre.role === "titulaire" ? rpc("inst_journal_delegation") : Promise.resolve([])), [])
  return (
    <>
      <h1 className="h4">{t("Paramètres de mon espace")}</h1>
      <div className="card mb-3"><div className="card-body small">
        <div><strong>{delegation.nom}</strong></div>
        <div>{delegation.region}{delegation.departement ? ` › ${delegation.departement}` : ""}</div>
        <div>{membre.prenom} {membre.nom} · {membre.fonction} · {membre.email}</div>
        <div className="text-muted mt-2">{t("Pour un changement de titulaire, contactez l'administrateur de NexIA School : la délégation, ses documents et son historique sont conservés.")}</div>
      </div></div>
      {membre.role === "titulaire" && <div className="card mb-3"><div className="card-body">
        <h2 className="h6">{t("Collaborateurs")}</h2>
        {!delegation.collaborateurs_autorises ? <p className="small text-muted mb-0">{t("Les collaborateurs ne sont pas activés pour votre délégation (réglage de l'administrateur de NexIA School).")}</p> : <>
          <p className="small">{t("Créez vous-même le compte de chaque collaborateur : un code d'accès personnel est généré. Remettez-le à la personne ; elle se connecte avec ce code sur la page de connexion des délégations, sans adresse e-mail ni mot de passe.")}</p>
          <Alerte>{err}</Alerte>
          {fiche && <FicheCode titre={fiche.nom} sousTitre={`${t("Collaborateur")} — ${delegation.nom}`} code={fiche.code} onTerminer={() => setFiche(null)}
            consignes={[t("Ouvrez la page de connexion des délégations : {v0}", { v0: ADRESSE_CONNEXION }), t("Dans « Collaborateur d'une délégation ? », saisissez ce code puis « Se connecter avec mon code »."),
              t("Pour piloter votre espace depuis votre assistant d'IA (Claude, Grok…), ouvrez la rubrique « IA » : vous y trouverez l'adresse de connexion.")]} />}
          {fiche && <div className="mb-3 no-print"><Copier texte={fiche.code} libelle={t("Copier le code")} className="btn btn-sm btn-outline-primary" /></div>}
          <div className="row g-2 align-items-end mb-2">
            <div className="col-sm-6 col-lg-3"><label className="form-label small mb-1" htmlFor="co-nom">{t("Nom")}</label>
              <input id="co-nom" className="form-control form-control-sm" maxLength={100} value={nom} onChange={(e) => setNom(e.target.value)} /></div>
            <div className="col-sm-6 col-lg-3"><label className="form-label small mb-1" htmlFor="co-prenom">{t("Prénom(s)")}</label>
              <input id="co-prenom" className="form-control form-control-sm" maxLength={100} value={prenom} onChange={(e) => setPrenom(e.target.value)} /></div>
            <div className="col-sm-12 col-lg-3"><label className="form-label small mb-1" htmlFor="co-fonction">{t("Fonction (facultatif)")}</label>
              <input id="co-fonction" className="form-control form-control-sm" maxLength={100} value={fonction} onChange={(e) => setFonction(e.target.value)} placeholder={t("ex. Inspecteur pédagogique")} /></div>
          </div>
          <div className="d-flex flex-wrap gap-2 align-items-center mb-3">
            <span className="small">{t("Droits :")}</span>
            {Object.entries(PERMISSIONS).map(([k, l]) => <div className="form-check form-check-inline small mb-0" key={k}><input className="form-check-input" type="checkbox" id={`p-${k}`} checked={perms.includes(k)}
              onChange={(e) => setPerms(e.target.checked ? [...perms, k] : perms.filter((x) => x !== k))} /><label className="form-check-label" htmlFor={`p-${k}`}>{t(l)}</label></div>)}
            <button className="btn btn-sm btn-primary" disabled={!nom.trim()} onClick={ajouter}>{t("Ajouter")}</button>
          </div>
          {(collaborateurs || []).length > 0 && <div className="table-responsive"><table className="table table-sm small align-middle mb-0">
            <thead><tr><th>{t("Collaborateur")}</th><th>{t("Droits")}</th><th>{t("Connexion")}</th><th>{t("Dernière connexion")}</th><th /></tr></thead>
            <tbody>{collaborateurs.map((c) => <tr key={c.id}>
              <td>{`${c.nom || ""} ${c.prenom || ""}`.trim() || c.email}{c.fonction && <div className="text-muted">{c.fonction}</div>}</td>
              <td>{Object.entries(PERMISSIONS).map(([k, l]) => <div className="form-check form-check-inline mb-0" key={k}><input className="form-check-input" type="checkbox" id={`d-${c.id}-${k}`}
                checked={c.permissions.includes(k)} onChange={(e) => changerDroits(c, k, e.target.checked)} /><label className="form-check-label" htmlFor={`d-${c.id}-${k}`}>{t(l)}</label></div>)}
                {c.permissions.length === 0 && <span className="text-muted">{t("lecture seule")}</span>}</td>
              <td>{c.mode === "code" ? t("Code d'accès") : c.email}</td>
              <td>{c.derniere_connexion ? dateHeure(c.derniere_connexion) : "—"}</td>
              <td className="text-end text-nowrap">{c.mode === "code" && <button className="btn btn-sm btn-outline-warning me-1" onClick={() => nouveauCode(c)}>{t("Nouveau code")}</button>}
                <button className="btn btn-sm btn-outline-danger" onClick={() => retirer(c)}>{t("Retirer")}</button></td></tr>)}</tbody></table></div>}
          </>}
      </div></div>}
      {membre.role === "titulaire" && <div className="card"><div className="card-body"><h2 className="h6">{t("Journal de la délégation")}</h2>
        <p className="small text-muted">{t("Ce que les membres de votre délégation ont fait dans l'application, du plus récent au plus ancien.")}</p>
        {!(journal || []).length ? <p className="small text-muted mb-0">{t("Rien n'est encore enregistré.")}</p>
          : <ul className="small mb-0" style={{ maxHeight: 300, overflow: "auto" }}>{journal.map((j, i) => <li key={i}>{dateHeure(j.le)} · {libelleJournal(j.action, j.objet, delegation.niveau === "region")}{j.resultat && j.resultat !== "ok" ? ` (${t("échec")})` : ""}</li>)}</ul>}</div></div>}
    </>
  )
}
