// Conservation des données des anciens élèves : liste des élèves partis depuis N années et anonymisation sur décision de l'administration.
import { useMemo, useState } from "react"
import { Link } from "react-router-dom"
import { Alerte, Chargement, useDonnees } from "../composants/Communs.jsx"
import { nomComplet } from "../lib/format.js"
import { rpc, supabase } from "../supabase.js"
import { t } from "../i18n.jsx"

export default function Conservation() {
  const [annees, setAnnees] = useState(5), [saisie, setSaisie] = useState("5")
  const [liste, erreurListe, recharger] = useDonnees(() => rpc("conservation_anciens_eleves", { p_annees: annees }), [annees])
  const [choisis, setChoisis] = useState(new Set())
  const [message, setMessage] = useState({}), [envoi, setEnvoi] = useState(false)
  const tous = useMemo(() => liste && liste.length > 0 && liste.every((e) => choisis.has(e.id)), [liste, choisis])

  const appliquer = (e) => {
    e.preventDefault()
    const n = Math.round(Number(saisie))
    if (!(n >= 1 && n <= 50)) return setMessage({ erreur: t("Indiquez une durée de 1 à 50 ans.") })
    setMessage({}); setChoisis(new Set()); setAnnees(n)
  }
  const basculer = (id) => setChoisis((s) => { const c = new Set(s); c.has(id) ? c.delete(id) : c.add(id); return c })

  async function anonymiser() {
    const ids = [...choisis]
    if (!ids.length) return
    if (!confirm(t("Anonymiser {v0} ancien(s) élève(s) ? Leur nom, prénom, matricule, date et lieu de naissance, téléphone du parent et photo seront effacés définitivement. Les notes et paiements restent pour les statistiques, sans nom. Cette action est irréversible.", { v0: ids.length }))) return
    setEnvoi(true); setMessage({})
    try {
      let total = 0
      for (let i = 0; i < ids.length; i += 200) {
        const r = await rpc("conservation_anonymiser", { p_ids: ids.slice(i, i + 200), p_annees: annees })
        total += r.anonymises
        const photos = r.photos || []
        for (let k = 0; k < photos.length; k += 100) await supabase.storage.from("photos").remove(photos.slice(k, k + 100)).catch(() => {})
      }
      setChoisis(new Set()); recharger()
      setMessage({ ok: t("{v0} ancien(s) élève(s) anonymisé(s).", { v0: total }) })
    } catch (err) { setMessage({ erreur: err.message }) } finally { setEnvoi(false) }
  }

  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-3">
        <h1 className="h3 m-0">{t("Conservation des données des anciens élèves")}</h1>
        <Link className="btn btn-outline-secondary" to="/eleves">{t("← Élèves")}</Link>
      </div>
      <p className="text-muted" style={{ maxWidth: 860 }}>{t(
        "Les données d'un élève mineur ne doivent pas être gardées plus longtemps que nécessaire. Cette page liste les élèves qui ne sont plus inscrits depuis la durée choisie. L'anonymisation efface leurs données personnelles et ferme l'accès de leur famille ; les notes et paiements restent, sans nom, pour les statistiques et la comptabilité."
      )}</p>
      <form className="d-flex flex-wrap align-items-end gap-2 mb-3" onSubmit={appliquer}>
        <div><label className="form-label small mb-1" htmlFor="cons-annees">{t("Plus inscrits depuis (années)")}</label>
          <input id="cons-annees" type="number" min={1} max={50} className="form-control" style={{ width: 120 }} value={saisie} onChange={(e) => setSaisie(e.target.value)} /></div>
        <button className="btn btn-outline-primary">{t("Afficher")}</button>
      </form>
      <Alerte>{message.erreur || erreurListe}</Alerte><Alerte type="success">{message.ok}</Alerte>
      {!liste ? !erreurListe && <Chargement /> : !liste.length
        ? <div className="alert alert-light border">{t("Aucun ancien élève à traiter pour cette durée.")}</div>
        : <>
          <div className="d-flex flex-wrap align-items-center gap-2 mb-2">
            <span className="small text-muted me-auto">{t("{v0} ancien(s) élève(s) · {v1} sélectionné(s)", { v0: liste.length, v1: choisis.size })}</span>
            <button type="button" className="btn btn-danger" disabled={envoi || !choisis.size} onClick={anonymiser}>
              {envoi ? t("Anonymisation…") : t("Anonymiser la sélection ({v0})", { v0: choisis.size })}</button>
          </div>
          <div className="card"><div className="table-responsive"><table className="table table-sm align-middle mb-0">
            <thead className="table-light"><tr>
              <th style={{ width: 40 }}><input type="checkbox" className="form-check-input" aria-label={t("Tout sélectionner")} checked={tous}
                onChange={() => setChoisis(tous ? new Set() : new Set(liste.map((e) => e.id)))} /></th>
              <th>{t("Matricule")}</th><th>{t("Nom")}</th><th>{t("Dernière année d'inscription")}</th></tr></thead>
            <tbody>{liste.map((e) => (
              <tr key={e.id}><td><input type="checkbox" className="form-check-input" aria-label={nomComplet(e)} checked={choisis.has(e.id)} onChange={() => basculer(e.id)} /></td>
                <td>{e.matricule}</td><td>{nomComplet(e)}</td><td>{e.derniere_annee || <span className="text-muted">{t("jamais inscrit")}</span>}</td></tr>))}</tbody>
          </table></div></div>
        </>}
      <p className="small text-muted mt-3" style={{ maxWidth: 860 }}>{t(
        "Pour répondre à une demande d'une famille, ouvrez la fiche de l'élève dans Élèves → Modifier, puis « Exporter ses données »."
      )}</p>
    </>
  )
}
