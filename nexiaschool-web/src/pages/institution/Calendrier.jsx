// Espace des délégations : « Campagnes et formules » (calendrier fixé par la délégation elle-même) et
// « Accès exceptionnels » (accordés et révoqués par la délégation régionale). Le serveur vérifie tous les droits.
import { useState } from "react"
import { Link, useSearchParams } from "react-router-dom"
import { Alerte, Chargement, useDonnees } from "../../composants/Communs.jsx"
import { date, dateHeure } from "../../lib/format.js"
import { PERIODES, TYPES_CAMPAGNE, accord, periode, typeCampagne } from "../../lib/institution.js"
import { anneeScolaire, anneeSuivante, dateDuJour, periodeSuivante } from "../../lib/periodeDelegation.js"
import { usePeriode } from "./Periode.jsx"
import { rpc } from "../../supabase.js"
import { t } from "../../i18n.jsx"

export const ETATS_CAMPAGNE = { a_venir: "À venir", ouverte: "Ouverte", echue: "Échue", fermee: "Fermée" }
const COULEURS_ETAT = { a_venir: "info", ouverte: "success", echue: "warning", fermee: "secondary" }
const ALERTES_DEFAUT = "7, 3, 1, 0, -1"

/** Contrôle de la saisie, avec les mêmes règles que le serveur : message à afficher, ou "" si tout est valable. */
export function controlerCampagne(f) {
  const annee = (f.exercice || "").trim()
  const m = annee.match(/^(\d{4})-(\d{4})$/)
  if (!f.id && (!m || Number(m[2]) !== Number(m[1]) + 1)) return t("Année scolaire : écrivez deux années qui se suivent, séparées par un tiret, par exemple 2026-2027.")
  if (!f.ouverture) return t("Indiquez la date d'ouverture de la campagne.")
  if (!f.echeance) return t("Indiquez la date d'échéance de la campagne.")
  if (f.echeance < f.ouverture) return t("L'échéance doit être le jour de l'ouverture ou après.")
  if (f.prolongation && f.prolongation < f.echeance) return t("La prolongation doit être le jour de l'échéance ou après.")
  return ""
}

/** Année scolaire proposée par défaut : celle qui a commencé en septembre (règle commune : lib/periodeDelegation.js). */
export const anneeCourante = anneeScolaire

/** Nouvelle campagne : année en cours, trimestre qui suit la dernière campagne de ce niveau, ouverture aujourd'hui. */
export const vide = (niveau, campagnes = [], aujourdhui = new Date()) => {
  const p = periodeSuivante(campagnes.filter((c) => (c.niveau || niveau) === niveau && !c.nationale), aujourdhui)
  return { niveau, exercice: p.exercice, periode: p.periode, type: "pedagogique", ouverture: dateDuJour(aujourdhui), echeance: "", prolongation: "", ouvert: true, alertes: ALERTES_DEFAUT }
}
const versServeur = (f) => ({ ...f, exercice: (f.exercice || "").trim(), alertes_jours: f.alertes.split(",").map((x) => x.trim()).filter(Boolean) })

/** Formulaire de campagne (création ou modification), commun à la Console et aux délégations. */
export function FormulaireCampagne({ valeur, setValeur, onEnregistrer, onAnnuler, occupe, niveauChoix }) {
  const f = valeur
  const maj = (k) => (e) => setValeur({ ...f, [k]: e.target.type === "checkbox" ? e.target.checked : e.target.value })
  const courante = anneeScolaire(), annees = [courante, anneeSuivante(courante)]
  return (
    <div className="row g-2">
      {niveauChoix}
      <div className="col-sm-4 col-lg-2"><label className="form-label small" htmlFor="camp-annee">{t("Année scolaire")}</label>
        {f.id ? <input id="camp-annee" className="form-control form-control-sm" disabled value={f.exercice} />
          : <select id="camp-annee" className="form-select form-select-sm" value={f.exercice} onChange={maj("exercice")}>
              {[...new Set([...annees, f.exercice].filter(Boolean))].map((a) => <option key={a} value={a}>{a === courante ? t("{v0} (en cours)", { v0: a }) : a}</option>)}</select>}</div>
      <div className="col-sm-4 col-lg-2"><label className="form-label small" htmlFor="camp-periode">{t("Période")}</label>
        <select id="camp-periode" className="form-select form-select-sm" disabled={!!f.id} value={f.periode} onChange={maj("periode")}>
          {Object.keys(PERIODES).map((k) => <option key={k} value={k}>{periode(k)}</option>)}</select></div>
      <div className="col-sm-8 col-lg-4"><label className="form-label small" htmlFor="camp-type">{t("Type de fiche")}</label>
        <select id="camp-type" className="form-select form-select-sm" disabled={!!f.id} value={f.type || "pedagogique"} onChange={maj("type")}>
          {Object.keys(TYPES_CAMPAGNE).filter((k) => k !== "regionale" || f.type === "regionale").map((k) => <option key={k} value={k}>{t(TYPES_CAMPAGNE[k])}</option>)}</select>
        <div className="form-text">{t("Les résultats des évaluations régionales sont calculés automatiquement à partir des notes : plus de campagne de saisie.")}</div></div>
      <div className="col-sm-4 col-lg-2"><label className="form-label small" htmlFor="camp-ouverture">{t("Ouverture")} *</label>
        <input id="camp-ouverture" type="date" className="form-control form-control-sm" value={f.ouverture} onChange={maj("ouverture")} /></div>
      <div className="col-sm-4 col-lg-2"><label className="form-label small" htmlFor="camp-echeance">{t("Échéance")} *</label>
        <input id="camp-echeance" type="date" className="form-control form-control-sm" min={f.ouverture || undefined} value={f.echeance} onChange={maj("echeance")} /></div>
      <div className="col-sm-4 col-lg-2"><label className="form-label small" htmlFor="camp-prolongation">{t("Prolongation (facultative)")}</label>
        <input id="camp-prolongation" type="date" className="form-control form-control-sm" min={f.echeance || undefined} value={f.prolongation || ""} onChange={maj("prolongation")} /></div>
      <div className="col-sm-4 col-lg-2"><label className="form-label small" htmlFor="camp-alertes">{t("Rappels (jours avant l'échéance)")}</label>
        <input id="camp-alertes" className="form-control form-control-sm" value={f.alertes} onChange={maj("alertes")} />
        <div className="form-text">{t("0 = le jour même, −1 = le lendemain")}</div></div>
      <div className="col-12 d-flex flex-wrap align-items-center gap-3">
        <div className="form-check mb-0"><input id="camp-ouvert" type="checkbox" className="form-check-input" checked={f.ouvert} onChange={maj("ouvert")} />
          <label className="form-check-label small" htmlFor="camp-ouvert">{t("Campagne ouverte (décochez pour la fermer)")}</label></div>
        <button type="button" className="btn btn-sm btn-primary" disabled={occupe} onClick={onEnregistrer}>{f.id ? t("Enregistrer les modifications") : t("Créer la campagne")}</button>
        {f.id && <button type="button" className="btn btn-sm btn-outline-secondary" onClick={onAnnuler}>{t("Annuler")}</button>}
      </div>
    </div>
  )
}

/** Tableau des campagnes (état, échéance effective, périmètre). */
export function TableauCampagnes({ campagnes, onModifier, peutModifier = () => true, avecPortee = false }) {
  if (!campagnes.length) return <p className="text-muted small">{t("Aucune campagne pour le moment.")}</p>
  return (
    <div className="table-responsive"><table className="table table-sm align-middle small">
      <thead><tr><th>{t("Année scolaire")}</th><th>{t("Période")}</th><th>{t("Type de fiche")}</th><th>{t("Ouverture")}</th><th>{t("Échéance")}</th><th>{t("Prolongation")}</th>
        <th>{t("État")}</th>{avecPortee && <th>{t("Fixée par")}</th>}<th /></tr></thead>
      <tbody>{campagnes.map((c) => <tr key={c.id}>
        <td>{c.exercice}</td><td>{periode(c.periode)}</td><td data-type={c.type}>{typeCampagne(c)}</td><td>{date(c.ouverture)}</td><td>{date(c.echeance)}</td><td>{c.prolongation ? date(c.prolongation) : "—"}</td>
        <td><span className={`badge text-bg-${COULEURS_ETAT[c.etat] || "secondary"}`}>{t(ETATS_CAMPAGNE[c.etat] || c.etat)}</span></td>
        {avecPortee && <td>{c.nationale ? t("NexIA School (national)") : c.auteur || c.departement || c.region}</td>}
        <td className="text-end">{peutModifier(c) && c.type !== "regionale" && <button type="button" className="btn btn-sm btn-link" onClick={() => onModifier(c)}>{t("Modifier")}</button>}</td>
      </tr>)}</tbody>
    </table></div>
  )
}

const NIVEAUX_CAMPAGNE = { etablissement: "Fiches des établissements", departement: "Synthèses départementales", region: "Ma synthèse régionale" }
const AIDES_NIVEAU = {
  departement: "Définissez la période et l'échéance auxquelles les DDES doivent vous remettre leur synthèse.",
  region: "Définissez le calendrier de votre propre synthèse, que vous remettez au niveau national.",
}

/** « Campagnes et formules » de la délégation : la DDES fixe les campagnes de ses établissements, la DRES celles des synthèses départementales
 *  et celle de sa propre synthèse régionale. */
export function CampagnesDelegation() {
  const [d, erreur, recharger] = useDonnees(() => rpc("inst_campagnes_gerer"), [])
  const travail = usePeriode()
  const [params] = useSearchParams()
  const [f, setF] = useState(null), [msg, setMsg] = useState({ type: "", texte: "" }), [occupe, setOccupe] = useState(false)
  if (erreur) return <Alerte>{erreur}</Alerte>
  if (!d) return <Chargement />
  const etab = d.niveau === "etablissement"
  const niveaux = d.niveaux || [d.niveau]
  const demande = params.get("pour") === "region" && niveaux.includes("region") ? "region" : d.niveau
  const form = f || vide(demande, d.campagnes)
  const choisirNiveau = (n) => setF(vide(n, d.campagnes))
  async function enregistrer() {
    const e = controlerCampagne(form)
    if (e) { setMsg({ type: "danger", texte: e }); return }
    setOccupe(true); setMsg({ type: "", texte: "" })
    try {
      const r = await rpc("inst_campagne_enregistrer_detail", { p: versServeur(form) })
      const n = r?.prevenus ?? 0
      setMsg({ type: "success", texte: form.niveau === "region"
          ? (form.id ? t("Calendrier de votre synthèse régionale mis à jour.") : t("Campagne de votre synthèse régionale créée. Vous la retrouvez dans « Ma synthèse régionale » pour préparer votre synthèse."))
        : !n ? (form.id ? t("Calendrier mis à jour. Personne n'a été prévenu : les dates n'ont pas changé, ou aucun destinataire n'est encore inscrit.")
            : form.niveau === "departement" ? t("Campagne créée. Aucune délégation départementale n'est encore inscrite dans votre région : personne n'a été prévenu.")
            : t("Campagne créée. Aucun établissement n'est encore rattaché à votre département : personne n'a été prévenu."))
        : form.niveau === "departement"
          ? accord(n, form.id ? "Calendrier mis à jour. {v0} délégation départementale (DDES) a été prévenue." : "Campagne créée. {v0} délégation départementale (DDES) a été prévenue.",
                      form.id ? "Calendrier mis à jour. Les {v0} délégations départementales (DDES) ont été prévenues." : "Campagne créée. Les {v0} délégations départementales (DDES) ont été prévenues.")
          : accord(n, form.id ? "Calendrier mis à jour. {v0} établissement a été prévenu." : "Campagne créée. {v0} établissement a été prévenu.",
                      form.id ? "Calendrier mis à jour. Les {v0} établissements ont été prévenus." : "Campagne créée. Les {v0} établissements ont été prévenus.") })
      if (!form.id) travail.setPeriode({ exercice: form.exercice, periode: form.periode })
      setF(null); recharger(); travail.recharger()
    } catch (x) { setMsg({ type: "danger", texte: x.message }) } finally { setOccupe(false) }
  }
  const modifier = (c) => { setMsg({ type: "", texte: "" }); setF({ id: c.id, niveau: c.niveau, exercice: c.exercice, periode: c.periode, type: c.type, ouverture: c.ouverture, echeance: c.echeance,
    prolongation: c.prolongation || "", ouvert: c.ouvert, alertes: c.alertes_jours.join(", ") }); window.scrollTo({ top: 0, behavior: "smooth" }) }
  return (
    <>
      <h1 className="h4">{t("Campagnes et formules")}</h1>
      <p className="small text-muted">{etab
        ? t("Vous fixez ici la période et l'échéance de réception des fiches statistiques des établissements de votre département, selon le calendrier administratif de votre délégation. À la création, les administrateurs des établissements rattachés sont prévenus.")
        : t("Vous fixez ici la période et l'échéance de réception des synthèses des délégations départementales de votre région (elles sont prévenues à la création), ainsi que le calendrier de votre propre synthèse régionale.")}</p>
      <Alerte type={msg.type || "danger"} onFermer={() => setMsg({ type: "", texte: "" })}>{msg.texte}</Alerte>
      {d.peut_modifier
        ? <div className="card mb-3"><div className="card-body">
            <h2 className="h6">{form.id ? t("Modifier la campagne {v0} — {v1}", { v0: form.exercice, v1: periode(form.periode) }) : t("Nouvelle campagne")}</h2>
            <FormulaireCampagne valeur={form} setValeur={setF} onEnregistrer={enregistrer} onAnnuler={() => setF(null)} occupe={occupe}
              niveauChoix={niveaux.length > 1 && <div className="col-12"><label className="form-label small" htmlFor="camp-niveau">{t("Campagne pour")}</label>
                <select id="camp-niveau" className="form-select form-select-sm" style={{ maxWidth: 360 }} aria-describedby="camp-niveau-aide" disabled={!!form.id} value={form.niveau} onChange={(e) => choisirNiveau(e.target.value)}>
                  {niveaux.map((k) => <option key={k} value={k}>{t(NIVEAUX_CAMPAGNE[k])}</option>)}</select>
                <div className="form-text" id="camp-niveau-aide">{AIDES_NIVEAU[form.niveau] && t(AIDES_NIVEAU[form.niveau])} {t("Les DDES fixent elles-mêmes les campagnes de leurs établissements.")}</div></div>} />
          </div></div>
        : <div className="alert alert-light border small">{t("Seul le titulaire de la délégation crée ou modifie les campagnes.")}</div>}
      {niveaux.map((k) => <div key={k}>
        <h2 className="h6">{k === "etablissement" ? t("Campagnes des fiches des établissements") : k === "departement" ? t("Campagnes des synthèses départementales") : t("Campagnes de ma synthèse régionale")}</h2>
        <TableauCampagnes campagnes={d.campagnes.filter((c) => (c.niveau || d.niveau) === k)} avecPortee onModifier={modifier} peutModifier={(c) => d.peut_modifier && c.modifiable} />
      </div>)}
      {d.campagnes.some((c) => c.nationale) && <p className="small text-muted">{t("Les anciennes campagnes nationales sont conservées en lecture seule pour les fiches qui y sont rattachées : elles ne remplacent ni ne bloquent les campagnes de votre délégation.")}</p>}
      <div className="card mt-3"><div className="card-body small">
        <h2 className="h6">{t("Formules de calcul (communes à toutes les délégations)")}</h2>
        <p className="mb-1">{t("Couverture des programmes = leçons faites / leçons prévues ; heures = heures faites / heures dues ; assiduité = (heures dues − absences) / heures dues. Consolidation : somme des numérateurs / somme des dénominateurs (jamais la moyenne des taux).")}</p>
        <p className="mb-1">{d.parametres.inclure_digitalise ? t("Les leçons digitalisées sont comptées dans la couverture.") : t("Les leçons digitalisées ne sont pas comptées dans la couverture.")}</p>
        <p className="mb-0 text-muted">{d.parametres.formules_validees ? t("Formules validées.") : t("Formules à valider par l'autorité compétente.")}
          {" "}{t("Elles sont identiques pour toutes les délégations afin que les résultats restent comparables.")}</p>
      </div></div>
    </>
  )
}

/** « Accès exceptionnels » de la délégation régionale : accorder, révoquer, consulter les fiches concernées. */
export function AccesExceptionnels() {
  const [d, erreur, recharger] = useDonnees(() => rpc("inst_derogations"), [])
  const [fiches, erreurFiches, rechargerFiches] = useDonnees(() => rpc("inst_fiches_derogation"), [])
  const [couverture] = useDonnees(() => rpc("inst_courrier_couverture"), [])
  const [f, setF] = useState({ departement: "", etablissement: "", jours: 7, motif: "" })
  const [msg, setMsg] = useState({ type: "", texte: "" }), [occupe, setOccupe] = useState(false)
  if (erreur || erreurFiches) return <Alerte>{erreur || erreurFiches}</Alerte>
  if (!d || !fiches) return <Chargement />
  const etabs = d.etablissements.filter((e) => !f.departement || e.departement_id === f.departement)
  async function agir(appel, succes) {
    setOccupe(true); setMsg({ type: "", texte: "" })
    try { await appel(); setMsg({ type: "success", texte: succes }); recharger(); rechargerFiches() }
    catch (x) { setMsg({ type: "danger", texte: x.message }) } finally { setOccupe(false) }
  }
  function accorder() {
    if (!f.departement && !f.etablissement) { setMsg({ type: "danger", texte: t("Choisissez un département ou un établissement de votre région.") }); return }
    if (f.motif.trim().length < 5) { setMsg({ type: "danger", texte: t("Indiquez le motif de l'accès (5 à 500 caractères).") }); return }
    const depId = f.departement || d.etablissements.find((e) => e.id === f.etablissement)?.departement_id
    const depNom = d.departements.find((x) => x.id === depId)?.nom
    const sansDdes = !!depNom && (couverture?.sans_delegation || []).includes(depNom)
    agir(() => rpc("inst_derogation_accorder", { p_departement: f.departement || null, p_etablissement: f.etablissement || null, p_jours: Number(f.jours), p_motif: f.motif.trim() })
      .then(() => setF({ departement: "", etablissement: "", jours: 7, motif: "" })),
      sansDdes ? t("Accès accordé. Ce département n'a pas encore de délégation inscrite : personne n'a été prévenu.") : t("Accès accordé. La délégation départementale concernée a été prévenue dans ses notifications."))
  }
  return (
    <>
      <h1 className="h4">{t("Accès exceptionnels")}</h1>
      <p className="small text-muted">{t("En temps normal, votre délégation ne reçoit que les synthèses départementales. Un accès exceptionnel vous ouvre, pour une durée limitée (90 jours au plus) et pour un motif précis, les fiches détaillées des établissements d'un département ou d'un seul établissement de votre région. La délégation départementale concernée est prévenue ; chaque consultation est notée dans le journal de votre délégation.")}</p>
      <Alerte type={msg.type || "danger"} onFermer={() => setMsg({ type: "", texte: "" })}>{msg.texte}</Alerte>
      {d.peut_modifier
        ? <div className="card mb-3"><div className="card-body"><h2 className="h6">{t("Accorder un accès")}</h2>
            <div className="row g-2">
              <div className="col-md-3"><label className="form-label small" htmlFor="der-dep">{t("Département")}</label>
                <select id="der-dep" className="form-select form-select-sm" value={f.departement} onChange={(e) => setF({ ...f, departement: e.target.value, etablissement: "" })}>
                  <option value="">{t("Choisir")}</option>{d.departements.map((x) => <option key={x.id} value={x.id}>{x.nom}</option>)}</select></div>
              <div className="col-md-3"><label className="form-label small" htmlFor="der-etab">{t("Établissement (facultatif)")}</label>
                <select id="der-etab" className="form-select form-select-sm" value={f.etablissement} onChange={(e) => setF({ ...f, etablissement: e.target.value })}>
                  <option value="">{t("Tout le département")}</option>{etabs.map((x) => <option key={x.id} value={x.id}>{x.nom}</option>)}</select></div>
              <div className="col-md-2"><label className="form-label small" htmlFor="der-jours">{t("Durée (jours)")}</label>
                <input id="der-jours" type="number" min={1} max={90} className="form-control form-control-sm" value={f.jours} onChange={(e) => setF({ ...f, jours: e.target.value })} /></div>
              <div className="col-md-4"><label className="form-label small" htmlFor="der-motif">{t("Motif")}</label>
                <input id="der-motif" className="form-control form-control-sm" maxLength={500} value={f.motif} onChange={(e) => setF({ ...f, motif: e.target.value })} /></div>
            </div>
            <button type="button" className="btn btn-sm btn-primary mt-2" disabled={occupe} onClick={accorder}>{t("Accorder l'accès")}</button>
          </div></div>
        : <div className="alert alert-light border small">{t("Seul le titulaire de la délégation accorde ou révoque un accès exceptionnel.")}</div>}

      <h2 className="h6">{t("Fiches accessibles en ce moment")}</h2>
      {!fiches.length && <div className="alert alert-light border small" role="status">{t("Aucun accès exceptionnel en cours. Vous n'en avez besoin que pour consulter, à titre exceptionnel, les fiches détaillées d'un établissement : utilisez alors le formulaire « Accorder un accès ».")}</div>}
      {fiches.map((g) => <div className="card mb-2" key={g.derogation}><div className="card-body py-2">
        <div className="small text-muted">{t("Jusqu'au {v0} · motif : {v1}", { v0: dateHeure(g.fin), v1: g.motif })}</div>
        {!g.fiches.length && <div className="small text-muted">{t("Aucune fiche n'a encore été envoyée par ces établissements : elles apparaîtront ici dès leur envoi, jusqu'à la fin de l'accès.")}</div>}
        <ul className="mb-0">{g.fiches.map((x) => <li key={x.id}><Link to={`/institution/fiches/${x.id}`}>{x.etablissement} — {periode(x.periode)} {x.exercice}</Link></li>)}</ul>
      </div></div>)}

      <h2 className="h6 mt-3">{t("Historique des accès")}</h2>
      {!d.derogations.length ? <p className="text-muted small">{t("Vous n'avez encore accordé aucun accès exceptionnel.")}</p>
        : <div className="table-responsive"><table className="table table-sm align-middle small">
            <thead><tr><th>{t("Périmètre")}</th><th>{t("Motif")}</th><th>{t("Début")}</th><th>{t("Fin")}</th><th>{t("État")}</th><th /></tr></thead>
            <tbody>{d.derogations.map((g) => <tr key={g.id}>
              <td>{g.etablissement || g.departement}{g.etablissement && <span className="text-muted"> · {g.departement}</span>}</td><td>{g.motif}</td>
              <td>{dateHeure(g.debut)}</td><td>{dateHeure(g.fin)}</td>
              <td>{g.revoquee_le ? t("Révoqué le {v0}", { v0: dateHeure(g.revoquee_le) }) : g.active ? <span className="badge text-bg-success">{t("Actif")}</span> : t("Expiré")}</td>
              <td className="text-end">{g.active && d.peut_modifier && <button type="button" className="btn btn-sm btn-outline-danger" disabled={occupe}
                onClick={() => agir(() => rpc("inst_derogation_revoquer", { p_id: g.id }), t("Accès retiré : les fiches détaillées ne vous sont plus accessibles."))}>{t("Révoquer")}</button>}</td>
            </tr>)}</tbody></table></div>}
    </>
  )
}
