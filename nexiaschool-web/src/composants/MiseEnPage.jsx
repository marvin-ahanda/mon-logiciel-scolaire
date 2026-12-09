import { Suspense, useEffect, useLayoutEffect, useRef, useState } from "react"
import { Link, NavLink, Outlet, useLocation, useNavigate } from "react-router-dom"
import { useSession } from "../Session.jsx"
import { supabase } from "../supabase.js"
import { nomComplet } from "../lib/format.js"
import { BulleLogo } from "./Logo.jsx"
import AlerteFinance from "./AlerteFinance.jsx"
import AlerteDiscipline from "./AlerteDiscipline.jsx"
import AlerteNotes from "./AlerteNotes.jsx"
import AlerteSmartEval from "./AlerteSmartEval.jsx"
import AlerteFiches from "./AlerteFiches.jsx"
import AlerteCourrier from "./AlerteCourrier.jsx"
import AlerteInstitution from "./AlerteInstitution.jsx"
import { Chargement, LimiteChargement } from "./Communs.jsx"
import EtatConnexion, { PastilleConnexion, useEtatConnexion } from "./EtatConnexion.jsx"
import { enAttente } from "../lib/horsLigne.js"
import { ChoixLangue, t } from "../i18n.jsx"
import { Cadenas, demanderOffre, FenetreOffre, FonctionsOffertes, Verrou } from "./Offre.jsx"
import { fonctionDuChemin } from "../lib/offres.js"
import RappelAbonnement from "./RappelAbonnement.jsx"

export const LIBELLES_ROLES = { admin: "Administration", enseignant: "Enseignant", surveillant: "Surveillant général", comptable: "Comptable / caissier" }

function Menu({ titre, liens }) {
  const { aOffre } = useSession()
  const [ouvert, setOuvert] = useState(false)
  const ref = useRef(null)
  const { pathname } = useLocation()
  useEffect(() => setOuvert(false), [pathname])
  useEffect(() => {
    const fermer = (e) => ref.current && !ref.current.contains(e.target) && setOuvert(false)
    document.addEventListener("click", fermer)
    return () => document.removeEventListener("click", fermer)
  }, [])
  const actif = liens.some(([chemin]) => pathname.startsWith(chemin))
  return (
    <li className="nav-item dropdown" ref={ref}>
      <button className={"nav-link dropdown-toggle btn btn-link" + (actif ? " active fw-semibold" : "")} aria-expanded={ouvert}
              onClick={() => setOuvert(!ouvert)}>{titre}</button>
      <ul className={"dropdown-menu" + (ouvert ? " show" : "")}>
        {liens.map(([chemin, libelle]) => { const f = fonctionDuChemin(chemin); return (
          <li key={chemin}>{f && !aOffre(f)
            ? <button type="button" className="dropdown-item hors-offre" onClick={() => { setOuvert(false); demanderOffre(f) }}><span className="flou-offre">{libelle}</span> <Cadenas /></button>
            : <Link className="dropdown-item" to={chemin}>{libelle}</Link>}</li>) })}
      </ul>
    </li>
  )
}

/** Menu du compte : nom, rôle et déconnexion regroupés pour garder la barre sur une ligne. */
function Compte({ nom, role, onDeconnecter, estAdmin }) {
  const [ouvert, setOuvert] = useState(false)
  const ref = useRef(null)
  useEffect(() => {
    const fermer = (e) => ref.current && !ref.current.contains(e.target) && setOuvert(false)
    const echap = (e) => e.key === "Escape" && setOuvert(false)
    document.addEventListener("click", fermer); document.addEventListener("keydown", echap)
    return () => { document.removeEventListener("click", fermer); document.removeEventListener("keydown", echap) }
  }, [])
  // à l'ouverture : si le menu dépasse un bord de l'écran (téléphone, barre repliée), on le décale pour qu'il se voie en entier
  const menu = useRef(null), [decalage, setDecalage] = useState(0)
  useLayoutEffect(() => {
    if (!ouvert || !menu.current) { setDecalage(0); return }
    menu.current.scrollIntoView({ block: "nearest" })                                     // barre repliée (téléphone) : on fait défiler jusqu'au menu
    const r = menu.current.getBoundingClientRect(), marge = 8, l = document.documentElement.clientWidth
    setDecalage((d) => r.left - d < marge ? marge - (r.left - d) : r.right - d > l - marge ? l - marge - (r.right - d) : 0)
  }, [ouvert])
  const initiales = nom.split(/\s+/).filter(Boolean).slice(0, 2).map((m) => m[0]).join("").toUpperCase()
  return (
    <div className="dropdown compte" ref={ref}>
      <button type="button" className="btn btn-sm btn-outline-light d-flex align-items-center gap-2 dropdown-toggle" aria-expanded={ouvert}
              aria-label={t("Mon compte : {v0}", { v0: nom })} onClick={() => setOuvert(!ouvert)}>
        <span className="compte-initiales" aria-hidden="true">{initiales || "?"}</span><span className="compte-nom">{nom}</span>
      </button>
      <div ref={menu} className={"dropdown-menu dropdown-menu-end shadow compte-menu" + (ouvert ? " show" : "")} style={decalage ? { transform: `translateX(${decalage}px)` } : undefined}>
        <div className="px-3 py-2"><div className="fw-semibold">{nom}</div><span className="badge text-bg-primary">{role}</span></div>
        <div className="dropdown-divider" />
        {estAdmin && <Link className="dropdown-item" to="/abonnement" onClick={() => setOuvert(false)}>{t("Abonnement et paiement")}</Link>}
        <Link className="dropdown-item" to="/mes-bulletins-paie" onClick={() => setOuvert(false)}>{t("Mes bulletins de paie")}</Link>
        <button type="button" className="dropdown-item" onClick={onDeconnecter}>{t("Se déconnecter")}</button>
      </div>
    </div>
  )
}

export default function MiseEnPage() {
  const { profil, etablissement, exercice, logoUrl, estAdmin, estEnseignant, peutNoter, peutExcel, peutBulletins, peutDiscipline, peutFinance, peutCourrier, proprietaire, aOffre } = useSession()
  const etatConnexion = useEtatConnexion()
  const [ouvert, setOuvert] = useState(false)
  const { pathname } = useLocation()
  const naviguer = useNavigate()
  useEffect(() => setOuvert(false), [pathname])
  const lien = ({ isActive }) => "nav-link" + (isActive ? " active fw-semibold" : "")
  // rubrique de premier niveau : hors offre, elle reste visible (floutée, cadenas) et ouvre l'invitation à changer d'offre
  const rubrique = (to, children) => {
    const f = fonctionDuChemin(to)
    if (f && !aOffre(f)) return (
      <li className="nav-item"><button type="button" className="nav-link btn btn-link hors-offre" onClick={() => demanderOffre(f)}>
        <span className="flou-offre">{children}</span><Cadenas /></button></li>)
    return <li className="nav-item"><NavLink className={lien} to={to}>{children}</NavLink></li>
  }
  const fonctionPage = fonctionDuChemin(pathname)

  async function deconnecter() {
    const n = enAttente(profil?.id, (x) => !x.erreur).length
    if (n && !confirm(t("{v0} saisie(s) faite(s) hors ligne n'ont pas encore été envoyées. Elles restent sur cet appareil et partiront à votre prochaine connexion. Se déconnecter ?", { v0: n }))) return
    navigator.serviceWorker?.controller?.postMessage("vider-donnees")       // données d'élèves gardées pour le hors-ligne
    await supabase.auth.signOut()
    naviguer(profil?.compte_google ? "/" : "/connexion")
  }

  return (
    <>
      <nav className="navbar navbar-expand-xl navbar-dark bg-primary no-print">
        <div className="container-fluid">
          <Link className="navbar-brand fw-semibold d-flex align-items-center gap-2" to="/"><img src={`${import.meta.env.BASE_URL}logo-nexia-192.png`} alt="" width="30" height="30" className="rounded-2 bg-white" /><span className="marque-texte">NexIA School</span></Link>
          <PastilleConnexion etatConnexion={etatConnexion} />
          <button className="navbar-toggler" type="button" aria-label={t("Menu")} aria-expanded={ouvert} onClick={() => setOuvert(!ouvert)}>
            <span className="navbar-toggler-icon" />
          </button>
          <div className={"collapse navbar-collapse" + (ouvert ? " show" : "")}>
            <ul className="navbar-nav me-auto">
              <li className="nav-item"><NavLink className={lien} to="/" end>{t("Accueil")}</NavLink></li>
              {estAdmin && <li className="nav-item"><NavLink className={lien} to="/eleves">{t("Élèves")}</NavLink></li>}
              {peutNoter && <Menu titre={t("Notes")} liens={[["/notes/saisie", t("Saisie des notes")], ["/notes/resultats", t("Résultats et classements")], ...(estAdmin || estEnseignant ? [["/notes/releves", t("Relevé de notes")]] : []), ...(peutBulletins ? [["/notes/bulletins", t("Bulletins")]] : []), ...(estAdmin || estEnseignant ? [["/notes/pv", t("PV et rapports")]] : []), ...(estAdmin ? [["/notes/retards", t("Retards de saisie")]] : [])]} />}
              {peutDiscipline && <Menu titre={t("Discipline")} liens={[["/discipline/appel", t("Appel du jour (absences, retards)")], ["/discipline/infractions", t("Infractions")], ["/discipline/suivi", t("Suivi disciplinaire")], ["/discipline/alertes", t("Alertes et seuils")]]} />}
              {peutFinance && rubrique("/finance", t("Finances"))}
              {peutCourrier && rubrique("/courrier", t("Courrier"))}
              {peutExcel && <li className="nav-item"><NavLink className={lien} to="/excel">{t("Excel")}</NavLink></li>}
              {!estAdmin && rubrique("/emploi-du-temps", t("Emploi du temps"))}
              {!estAdmin && rubrique("/automatisations", t("Automatisations"))}
              {rubrique("/smarteval", <>SmartEval <span className="badge se-badge-ia">IA</span></>)}
              {rubrique("/fiches", t("Fiches statistiques"))}
              {estAdmin && rubrique("/statistiques", t("Statistiques"))}
              {estAdmin && <Menu titre={t("Délégation")} liens={[["/fiches-statistiques", t("Mes fiches statistiques")], ["/fiches-statistiques/historique", t("Historique des publications")], ["/courriers-institutionnels", t("Courriers institutionnels")], ["/fiches-statistiques/notifications", t("Notifications")]]} />}
              {estAdmin && <li className="nav-item"><NavLink className={lien} to="/parametres">{t("Paramètres")}</NavLink></li>}
              {estAdmin && <li className="nav-item"><NavLink className={lien} to="/personnel">{t("Personnel")}</NavLink></li>}
              {rubrique("/developpeur", t("IA et API"))}
            </ul>
            <div className="navbar-text identite-etab text-white small me-3 py-2 py-xl-0" title={`${etablissement?.nom || ""} · ${exercice?.libelle || ""}`}>
              <BulleLogo url={logoUrl} nom={etablissement?.nom} taille={34} />
              <span className="texte"><span className="fw-semibold">{etablissement?.nom}</span>{t(" · Exercice ")}{exercice?.libelle || t("non défini")}</span>
            </div>
            <div className="d-flex align-items-center gap-2">
              {proprietaire && <Link className="btn btn-sm btn-warning text-dark" to="/console" title={t("Console du propriétaire de la plateforme")}>{t("Console")}</Link>}
              <ChoixLangue variante="sombre" />
              <Compte nom={nomComplet(profil)} role={t(LIBELLES_ROLES[profil?.role])} onDeconnecter={deconnecter} estAdmin={estAdmin} />
            </div>
          </div>
        </div>
      </nav>
      <EtatConnexion etatConnexion={etatConnexion} />
      <main className="container-fluid py-3 px-3 px-lg-4">
        <RappelAbonnement />
        <LimiteChargement key={pathname}><Suspense fallback={<Chargement />}>{fonctionPage && !aOffre(fonctionPage) ? <Verrou fonction={fonctionPage}><Outlet /></Verrou> : <Outlet />}</Suspense></LimiteChargement>
      </main>
      <FenetreOffre />
      <FonctionsOffertes />
      {exercice && (
        <div className="bulles-alertes no-print">
          <AlerteSmartEval />
          <AlerteFiches />
          {peutCourrier && <AlerteCourrier />}
          {estAdmin && <AlerteNotes />}
          {estAdmin && <AlerteInstitution />}
          {peutDiscipline && <AlerteDiscipline />}
          {peutFinance && <AlerteFinance />}
        </div>)}
    </>
  );
}
