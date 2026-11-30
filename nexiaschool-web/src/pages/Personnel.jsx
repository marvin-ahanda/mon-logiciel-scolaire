import { useState } from "react"
import { Alerte, Chargement, FicheCode, useDonnees } from "../composants/Communs.jsx"
import { comparerNoms, dateHeure, nomComplet } from "../lib/format.js"
import { useSession } from "../Session.jsx"
import { COLONNES_PERSONNEL } from "../lib/colonnes.js"
import { rpc, supabase, verifier } from "../supabase.js"
import { t } from "../i18n.jsx"

const VIDE = { nom: "", prenom: "", role: "enseignant", matricule: "", telephone: "", poste: "", actif: true }
const ROLES = { admin: "Administration", enseignant: "Enseignant", surveillant: "Surveillant général", comptable: "Comptable / caissier" }

export default function Personnel() {
  const { profil, etablissement, recharger } = useSession()
  const [edition, setEdition] = useState(null), [erreur, setErreur] = useState(""), [fiche, setFiche] = useState(null)
  const [liste, erreurChargement, rafraichir] = useDonnees(async () =>
    verifier(await supabase.from("personnels").select(COLONNES_PERSONNEL)).sort((a, b) => b.actif - a.actif || comparerNoms(nomComplet(a), nomComplet(b))), [])
  // départements pédagogiques : un animateur pédagogique est rattaché à un (ou plusieurs) département(s) précis
  const [departements, , rechargerDepartements] = useDonnees(() => rpc("fs_departements_liste").catch(() => []), [])
  const animes = (id) => (departements || []).filter((d) => d.animateur_id === id)
  const ouvrir = (p) => { const d = p.id ? animes(p.id).map((x) => x.id) : []; setEdition({ ...p, animateur: d.length > 0, departements: d }) }
  const champ = (k) => ({ value: edition[k], onChange: (e) => setEdition({ ...edition, [k]: e.target.value }) })

  async function enregistrer(e) {
    e.preventDefault(); setErreur("")
    if (edition.animateur && !(edition.departements || []).length) { setErreur(t("Précisez le département dont ce membre du personnel est l'animateur pédagogique (ex. Français).")); return }
    try {
      if (edition.id) {
        await rpc("modifier_personnel", { p_id: edition.id, p_nom: edition.nom, p_prenom: edition.prenom, p_role: edition.role,
                                          p_actif: edition.actif, p_matricule: edition.matricule, p_telephone: edition.telephone, p_poste: edition.poste || "" })
        await definirAnimateur(edition.id)
        if (edition.id === profil.id) await recharger()
      } else {
        const r = await rpc("creer_personnel", { p_nom: edition.nom, p_prenom: edition.prenom, p_role: edition.role,
                                                 p_matricule: edition.matricule, p_telephone: edition.telephone, p_poste: edition.poste || "" })
        await definirAnimateur(r.id)
        setFiche({ nom: r.nom, role: t(ROLES[edition.role]), code: r.code })
      }
      setEdition(null); rafraichir(); rechargerDepartements()
    } catch (err) { setErreur(err.message) }
  }
  async function definirAnimateur(id) {
    const voulus = edition.animateur ? edition.departements || [] : []
    const actuels = animes(id).map((d) => d.id)
    if (voulus.length === actuels.length && voulus.every((d) => actuels.includes(d))) return
    await rpc("fs_animateur_definir", { p_personnel: id, p_departements: voulus })
  }
  const basculerDepartement = (id) => setEdition({ ...edition, departements: edition.departements.includes(id) ? edition.departements.filter((x) => x !== id) : [...edition.departements, id] })

  async function nouveauCode(p) {
    if (!confirm(t("Générer un nouveau code pour {v0} ? L'ancien ne fonctionnera plus.", {
      v0: nomComplet(p)
    }))) return
    try { const r = await rpc("nouveau_code_personnel", { p_id: p.id }); setFiche({ nom: nomComplet(p), role: t(ROLES[p.role]), code: r.code }) }
    catch (err) { setErreur(err.message) }
  }

  if (!liste) return <><Alerte>{erreurChargement}</Alerte><Chargement /></>
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-2 no-print">
        <h1 className="h3 m-0">{t("Personnel et codes d'accès")}</h1>
        {!edition && <button className="btn btn-primary" onClick={() => ouvrir({ ...VIDE })}>{t("+ Nouveau membre du personnel")}</button>}
      </div>
      <p className="text-muted small no-print">{t(
        "Chacun se connecte en choisissant son nom dans la liste, puis en saisissant son code personnel (6 caractères, généré automatiquement). Les codes sont enregistrés chiffrés : en cas de perte, générez-en un nouveau."
      )}</p>
      <Alerte>{erreur}</Alerte>
      {fiche && <FicheCode titre={fiche.nom} sousTitre={`${fiche.role} — ${etablissement.nom}`} code={fiche.code} onTerminer={() => setFiche(null)}
                           consignes={[t("Sur la page de connexion, choisissez votre nom dans la liste."), t("Saisissez ce code dans le champ « Code d'accès ».")]} />}
      {edition && (
        <form className="card card-body mb-3 no-print" onSubmit={enregistrer} style={{ maxWidth: 820 }}>
          <h2 className="h6">{edition.id ? `Modifier ${nomComplet(edition)}` : t("Nouveau membre du personnel")}</h2>
          <div className="row g-2">
            <div className="col-md-6"><label className="form-label" htmlFor="pn">{t("Nom")}</label><input className="form-control" id="pn" required maxLength={150} {...champ("nom")} /></div>
            <div className="col-md-6"><label className="form-label" htmlFor="pp">{t("Prénom")}</label><input className="form-control" id="pp" maxLength={150} {...champ("prenom")} /></div>
            <div className="col-md-4"><label className="form-label" htmlFor="pr">{t("Rôle")}</label>
              <select className="form-select" id="pr" {...champ("role")}><option value="enseignant">{t("Enseignant (ses notes)")}</option><option value="surveillant">{t("Surveillant général (discipline)")}</option><option value="comptable">{t("Comptable / caissier (finances)")}</option>
                <option value="admin">{t("Administration (tous les droits)")}</option></select></div>
            <div className="col-md-4"><label className="form-label" htmlFor="pm">{t("Matricule")}</label><input className="form-control" id="pm" maxLength={30} {...champ("matricule")} /></div>
            <div className="col-md-4"><label className="form-label" htmlFor="pt">{t("Téléphone")}</label><input className="form-control" id="pt" maxLength={30} {...champ("telephone")} /></div>
            <div className="col-12"><label className="form-label" htmlFor="po">{t("Poste / spécialité")}</label><input className="form-control" id="po" maxLength={100}
              placeholder={t("ex. Censeur, Professeur de mathématiques, Intendant…")} value={edition.poste || ""} onChange={(e) => setEdition({ ...edition, poste: e.target.value })} /></div>
            <div className="col-12 border rounded p-2 bloc-animateur">
              <div className="form-check"><input className="form-check-input" type="checkbox" id="panim" checked={!!edition.animateur}
                onChange={(e) => setEdition({ ...edition, animateur: e.target.checked })} />
                <label className="form-check-label fw-semibold" htmlFor="panim">{t("Animateur pédagogique (chef de département)")}</label></div>
              <div className="small text-muted">{t("Quel que soit son rôle (enseignant, administration, comptable, surveillant général), il reçoit et compile les fiches statistiques des enseignants de son département.")}</div>
              {edition.animateur && <div className="mt-2 choix-departements">
                <div className="small fw-semibold mb-1">{t("Département(s) dont il est l'animateur pédagogique :")}</div>
                {(departements || []).map((d) => (
                  <div className="form-check form-check-inline" key={d.id}>
                    <input className="form-check-input" type="checkbox" id={`dep-${d.id}`} checked={(edition.departements || []).includes(d.id)} onChange={() => basculerDepartement(d.id)} />
                    <label className="form-check-label" htmlFor={`dep-${d.id}`}>{d.nom}{d.animateur_id && d.animateur_id !== edition.id &&
                      <span className="text-muted small"> {t("(actuellement : {v0})", { v0: d.animateur })}</span>}</label></div>))}
                {!(departements || []).length && <div className="small text-muted">{t("Aucun département : créez d'abord les matières (Paramètres → Matières).")}</div>}
                <div className="small text-muted mt-1">{t("Les départements (une ou plusieurs matières) se règlent dans Paramètres → Fiches statistiques.")}</div>
              </div>}
            </div>
            {edition.id && <div className="col-12 form-check ms-2"><input className="form-check-input" type="checkbox" id="pa" checked={edition.actif}
              onChange={(e) => setEdition({ ...edition, actif: e.target.checked })} /><label className="form-check-label" htmlFor="pa">{t("Compte actif (un compte inactif ne peut plus se connecter)")}</label></div>}
          </div>
          {!edition.id && <p className="small text-muted mt-2 mb-0">{t("Le code d'accès est généré automatiquement et s'affiche une seule fois.")}</p>}
          <div className="d-flex gap-2 mt-3"><button className="btn btn-primary">{t("Enregistrer")}</button>
            <button type="button" className="btn btn-outline-secondary" onClick={() => setEdition(null)}>{t("Annuler")}</button></div>
        </form>
      )}
      <div className="card no-print"><div className="table-responsive"><table className="table table-hover align-middle mb-0">
        <thead className="table-light"><tr><th>{t("Nom")}</th><th>{t("Rôle")}</th><th>{t("État")}</th><th>{t("Code généré le")}</th><th>{t("Dernière connexion")}</th><th /></tr></thead>
        <tbody>{liste.map((p) => (
          <tr key={p.id} className={p.actif ? "" : "text-muted"}><td>{nomComplet(p)}{(p.matricule || p.poste) && <div className="small text-muted">{[p.matricule, p.poste].filter(Boolean).join(" · ")}</div>}</td>
            <td><span className={`badge ${p.role === "admin" ? "text-bg-primary" : p.role === "surveillant" ? "text-bg-warning" : p.role === "comptable" ? "text-bg-success" : "text-bg-info"}`}>{t(ROLES[p.role])}</span>
              {p.compte_google && <span className="badge text-bg-light border ms-1" title={t("Se connecte avec son compte Google, sans code")}>{t("Google")}</span>}
              {animes(p.id).length > 0 && <div className="small mt-1 badge-animateur"><span className="badge text-bg-secondary">{t("Animateur pédagogique")}</span> {animes(p.id).map((d) => d.nom).join(", ")}</div>}</td>
            <td>{p.actif ? "actif" : t("désactivé")}</td><td>{p.compte_google ? "—" : dateHeure(p.code_genere_le)}</td><td>{dateHeure(p.derniere_connexion)}</td>
            <td className="text-end text-nowrap">{p.actif && !p.compte_google && <button className="btn btn-sm btn-outline-warning me-1" onClick={() => nouveauCode(p)}>{t("Nouveau code")}</button>}
              <button className="btn btn-sm btn-outline-secondary" onClick={() => ouvrir(p)}>{t("Modifier")}</button></td></tr>))}</tbody>
      </table></div></div>
    </>
  );
}
