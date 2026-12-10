import { useEffect, useMemo, useState } from "react"
import { Link, useSearchParams } from "react-router-dom"
import { Alerte, Chargement, useDonnees } from "../composants/Communs.jsx"
import { ErreurCapacite, estErreurCapacite } from "../composants/Capacite.jsx"
import { comparerNoms, date, nomComplet } from "../lib/format.js"
import { adressesPhotos, envoyerPhoto } from "../lib/photos.js"
import { differee, imageOptimisee } from "../lib/images.js"
import { useSession } from "../Session.jsx"
import { rpc, supabase, toutCharger, verifier } from "../supabase.js"
import { enAttente, envoyer, EVENEMENT_HORS_LIGNE, nouvelIdentifiant } from "../lib/horsLigne.js"
import { t } from "../i18n.jsx"

/** Élève dont une information est à compléter (souvent après un import incomplet). */
const aCompleter = (e, exercice) => !e.sexe || e.matricule.startsWith("PROV-") || e.nom === "À COMPLÉTER" || (exercice && !e.inscription)
/** Recherche sans tenir compte des accents ni de la casse (« noelle » trouve « Noëlle »). */
const sansAccents = (s) => String(s ?? "").normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase()
const PAR_PAGE = 100

// sexe vide par défaut : choix obligatoire (aucune présélection « Fille »)
const VIDE = { matricule: "", nom: "", prenom: "", sexe: "", date_naissance: "", lieu_naissance: "", telephone_parent: "", classe_id: "", redoublant: false, nouveau: true }

/** Télécharge toutes les données d'un élève (fichier JSON lisible), pour répondre à une demande d'accès de la famille. */
async function exporterDonnees(e) {
  try {
    const donnees = await rpc("eleve_donnees", { p_eleve: e.id })
    const url = URL.createObjectURL(new Blob([JSON.stringify(donnees, null, 2)], { type: "application/json" }))
    const a = document.createElement("a"); a.href = url
    a.download = `donnees-${String(e.matricule || "eleve").replace(/[^\w-]+/g, "_")}.json`
    document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(url), 30000)
  } catch (err) { alert(err.message) }
}

export default function Eleves() {
  const { exercice, etablissement } = useSession()
  const [parametres] = useSearchParams()
  const [filtre, setFiltre] = useState(() => parametres.get("filtre") || ""), [recherche, setRecherche] = useState("")
  const [edition, setEdition] = useState(null), [photo, setPhoto] = useState(null)
  const [erreur, setErreur] = useState(""), [envoi, setEnvoi] = useState(false), [info, setInfo] = useState("")
  const [, setVersionFile] = useState(0), [limite, setLimite] = useState(PAR_PAGE), [photos, setPhotos] = useState({})
  useEffect(() => { const f = () => setVersionFile((v) => v + 1); window.addEventListener(EVENEMENT_HORS_LIGNE, f); return () => window.removeEventListener(EVENEMENT_HORS_LIGNE, f) }, [])

  const [donnees, erreurChargement, rafraichir] = useDonnees(async () => {
    const classes = verifier(await supabase.from("classes").select("id, libelle").order("ordre").order("libelle"))
    const eleves = await toutCharger(() => supabase.from("eleves").select("*").order("nom"))
    const inscriptions = exercice ? await toutCharger(() => supabase.from("inscriptions").select("*").eq("exercice_id", exercice.id)) : []
    return { classes, eleves, inscriptions }
  }, [exercice?.id])

  const lignes = useMemo(() => {
    if (!donnees) return []
    const parEleve = new Map(donnees.inscriptions.map((i) => [i.eleve_id, i]))
    const classe = new Map(donnees.classes.map((c) => [c.id, c.libelle]))
    const r = sansAccents(recherche.trim())
    return donnees.eleves.map((e) => ({ ...e, inscription: parEleve.get(e.id), classe: classe.get(parEleve.get(e.id)?.classe_id) || "" }))
      .filter((e) => (filtre === "" || (filtre === "-" ? !e.inscription : filtre === "a-completer" ? aCompleter(e, exercice) : e.inscription?.classe_id === filtre))
        && (!r || sansAccents(`${e.nom} ${e.prenom} ${e.matricule}`).includes(r)))
      .sort((a, b) => comparerNoms(a.classe, b.classe) || comparerNoms(nomComplet(a), nomComplet(b)))
  }, [donnees, filtre, recherche, exercice])
  // liste longue affichée par pages ; adresses des photos demandées seulement pour les lignes affichées
  useEffect(() => { setLimite(PAR_PAGE) }, [filtre, recherche])
  const affichees = useMemo(() => lignes.slice(0, limite), [lignes, limite])
  useEffect(() => {
    const manquantes = [...new Set(affichees.map((e) => e.photo).filter((p) => p && !(p in photos)))]
    if (!manquantes.length) return
    let actif = true
    adressesPhotos(manquantes).then((r) => { if (actif) setPhotos((x) => ({ ...x, ...Object.fromEntries(manquantes.map((p) => [p, r[p] || null])) })) })
    return () => { actif = false }
  }, [affichees, photos])

  function ouvrir(e) {
    setErreur(""); setInfo(""); setPhoto(null)
    setEdition(e ? { ...VIDE, ...e, date_naissance: e.date_naissance || "", classe_id: e.inscription?.classe_id || "", redoublant: !!e.inscription?.redoublant, nouveau: e.inscription ? e.inscription.nouveau !== false : true }
                 : { ...VIDE, classe_id: filtre && filtre !== "-" && filtre !== "a-completer" ? filtre : "" })
  }
  const champ = (k) => ({ value: edition[k] ?? "", onChange: (ev) => setEdition({ ...edition, [k]: ev.target.value }) })

  async function enregistrer(ev) {
    ev.preventDefault(); setErreur(""); setInfo(""); setEnvoi(true)
    try {
      const valeurs = { matricule: edition.matricule.trim(), nom: edition.nom.trim().toUpperCase(), prenom: edition.prenom.trim(), sexe: edition.sexe || null,
        date_naissance: edition.date_naissance || null, lieu_naissance: edition.lieu_naissance.trim(), telephone_parent: edition.telephone_parent.trim() }
      if (!valeurs.sexe) throw new Error(t("Précisez le sexe de l'élève."))
      const doublon = donnees.eleves.find((x) => x.id !== edition.id && sansAccents(x.matricule) === sansAccents(valeurs.matricule))
      if (doublon) throw new Error(t("Le matricule {v0} est déjà attribué à {v1}.", { v0: valeurs.matricule, v1: nomComplet(doublon) }))
      const nouveau = !edition.id, id = edition.id || nouvelIdentifiant()
      // modification : seuls les champs changés partent, avec leur valeur de départ (conflits détectés à l'envoi différé)
      const avant = donnees.eleves.find((x) => x.id === id)
      const changes = nouveau ? valeurs : Object.fromEntries(Object.entries(valeurs).filter(([k, v]) => (avant?.[k] ?? null) !== (v === "" && avant?.[k] === null ? null : v)))
      const base = nouveau ? null : Object.fromEntries(Object.keys(changes).map((k) => [k, avant?.[k] ?? null]))
      const actuelle = edition.inscription
      const inscription = !exercice || !edition.classe_id ? null
        : { id: actuelle?.id, exercice_id: exercice.id, classe_id: edition.classe_id, redoublant: edition.redoublant, nouveau: edition.nouveau }
      const r = await envoyer("eleve", { id, nouveau, valeurs: changes, base, inscription, retirerInscription: exercice && !edition.classe_id && actuelle ? actuelle.id : null },
        nouveau ? t("Ajout de l'élève {v0}", { v0: nomComplet(valeurs) }) : t("Modification de l'élève {v0}", { v0: nomComplet(valeurs) }))
      if (photo) {
        if (r.enAttente) setInfo(t("La photo n'a pas pu être envoyée sans connexion : ajoutez-la de nouveau une fois en ligne."))
        else {
          const chemin = await envoyerPhoto(etablissement.id, id, photo)
          verifier(await supabase.from("eleves").update({ photo: chemin }).eq("id", id))
        }
      }
      if (r.enAttente && !photo) setInfo(t("Pas de connexion : {v0} est gardé sur cet appareil et sera envoyé automatiquement au retour de la connexion.", { v0: nomComplet(valeurs) }))
      if (!r.enAttente) setInfo(nouveau ? t("Élève {v0} ajouté(e).", { v0: nomComplet(valeurs) }) : t("Fiche de {v0} enregistrée.", { v0: nomComplet(valeurs) }))
      setEdition(null); rafraichir()
    } catch (err) {
      // le serveur refuse un doublon de matricule (élève créé entre-temps ailleurs) : message clair plutôt que l'erreur technique
      setErreur(/valeur existe déjà|duplicate key|unique constraint/i.test(err.message) ? t("Ce matricule est déjà attribué à un autre élève.") : err.message)
    } finally { setEnvoi(false) }
  }

  async function supprimer(e) {
    if (!confirm(t("Supprimer définitivement {v0} et toutes ses notes ?", {
      v0: nomComplet(e)
    }))) return
    setErreur(""); setInfo("")
    try {
      if (e.photo) await supabase.storage.from("photos").remove([e.photo])
      verifier(await supabase.from("eleves").delete().eq("id", e.id)); rafraichir()
      setInfo(t("Élève {v0} supprimé(e).", { v0: nomComplet(e) }))
    } catch (err) { setErreur(err.message) }
  }

  if (!donnees) return <><Alerte>{erreurChargement}</Alerte><Chargement /></>
  return (
    <>
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-3">
        <h1 className="h3 m-0">{t("Élèves")}</h1>
        {!edition && <div className="d-flex flex-wrap gap-2"><Link className="btn btn-outline-success" to="/eleves/codes-parents">{t("Codes d'accès des parents")}</Link>
          <Link className="btn btn-outline-secondary" to="/eleves/conservation">{t("Anciens élèves")}</Link>
          <button className="btn btn-primary" onClick={() => ouvrir(null)}>{t("+ Nouvel élève")}</button></div>}
      </div>
      {estErreurCapacite(erreur) ? <ErreurCapacite message={erreur} onFermer={() => setErreur("")} /> : <Alerte onFermer={() => setErreur("")}>{erreur}</Alerte>}<Alerte type="info" onFermer={() => setInfo("")}>{info}</Alerte>
      {(() => { const att = enAttente(null, (x) => x.type === "eleve" && !x.erreur && !x.conflits); return att.length > 0 && (
        <div className="alert alert-warning small">{t("En attente d'envoi (saisi hors ligne) :")} {att.map((x) => x.description).join(" ; ")}</div>) })()}
      {!exercice && <div className="alert alert-warning">{t(
        "Aucun exercice actif : les élèves ne peuvent pas être inscrits dans une classe."
      )}</div>}
      {edition && (
        <form className="card card-body mb-3" onSubmit={enregistrer} style={{ maxWidth: 900 }}>
          <h2 className="h6">{edition.id ? `Modifier ${nomComplet(edition)}` : t("Nouvel élève")}</h2>
          <div className="row g-2">
            <div className="col-md-3"><label className="form-label" htmlFor="em">{t("Matricule")}</label><input className="form-control" id="em" required maxLength={30} {...champ("matricule")} /></div>
            <div className="col-md-5"><label className="form-label" htmlFor="en">{t("Nom")}</label><input className="form-control" id="en" required maxLength={100} {...champ("nom")} /></div>
            <div className="col-md-4"><label className="form-label" htmlFor="ep">{t("Prénom")}</label><input className="form-control" id="ep" maxLength={100} {...champ("prenom")} /></div>
            <div className="col-md-2"><label className="form-label" htmlFor="es">{t("Sexe")}</label>
              <select className={`form-select ${edition.sexe ? "" : "is-invalid"}`} id="es" required {...champ("sexe")}>
                {!edition.sexe && <option value="">{t("À préciser")}</option>}<option value="F">{t("Fille")}</option><option value="M">{t("Garçon")}</option></select></div>
            <div className="col-md-3"><label className="form-label" htmlFor="ed">{t("Date de naissance")}</label><input className="form-control" id="ed" type="date" {...champ("date_naissance")} /></div>
            <div className="col-md-3"><label className="form-label" htmlFor="el">{t("Lieu de naissance")}</label><input className="form-control" id="el" maxLength={100} {...champ("lieu_naissance")} /></div>
            <div className="col-md-4"><label className="form-label" htmlFor="et">{t("Téléphone du parent")}</label><input className="form-control" id="et" maxLength={30} {...champ("telephone_parent")} /></div>
            <div className="col-md-4"><label className="form-label" htmlFor="ec">{t("Classe (")}{exercice?.libelle || t("aucun exercice")})</label>
              <select className="form-select" id="ec" disabled={!exercice} {...champ("classe_id")}><option value="">{t("Non inscrit")}</option>
                {donnees.classes.map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}</select></div>
            <div className="col-md-3 d-flex align-items-end"><div className="form-check"><input className="form-check-input" type="checkbox" id="er"
              checked={edition.redoublant} onChange={(e) => setEdition({ ...edition, redoublant: e.target.checked })} /><label className="form-check-label" htmlFor="er">{t("Redoublant")}</label></div>
              <div className="form-check ms-3"><input className="form-check-input" type="checkbox" id="enouv" checked={edition.nouveau}
                onChange={(e) => setEdition({ ...edition, nouveau: e.target.checked })} /><label className="form-check-label" htmlFor="enouv"
                title={t("Détermine la pension applicable (nouveaux ou anciens élèves)")}>{t("Nouvel élève")}</label></div></div>
            <div className="col-md-5"><label className="form-label" htmlFor="eph">{t("Photo ")}{edition.photo && "(remplace l'actuelle)"}</label>
              <input className="form-control" id="eph" type="file" accept="image/jpeg,image/png,image/webp" onChange={(e) => setPhoto(e.target.files[0] || null)} />
              <div className="form-text">{t(
                "Réduite automatiquement à 400 px. Données personnelles d'un mineur : accès réservé au personnel."
              )}</div></div>
          </div>
          <div className="d-flex gap-2 mt-3"><button className="btn btn-primary" disabled={envoi}>{envoi ? t("Enregistrement…") : t("Enregistrer")}</button>
            <button type="button" className="btn btn-outline-secondary" onClick={() => setEdition(null)}>{t("Annuler")}</button>
            {edition.id && <button type="button" className="btn btn-outline-dark ms-auto" onClick={() => exporterDonnees(edition)}
              title={t("Toutes les données de l'élève (identité, scolarité, notes, absences, paiements, courriers), pour répondre à une demande de la famille")}>{t("Exporter ses données")}</button>}</div>
        </form>
      )}
      <div className="d-flex flex-wrap gap-2 mb-2">
        <select className="form-select" style={{ maxWidth: 260 }} value={filtre} onChange={(e) => setFiltre(e.target.value)} aria-label={t("Filtrer par classe")}>
          <option value="">{t("Toutes les classes")}</option>{donnees.classes.map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}
          <option value="-">{t("Non inscrits")}</option><option value="a-completer">{t("À compléter")}</option></select>
        <input className="form-control" style={{ maxWidth: 260 }} placeholder={t("Rechercher (nom, matricule)")} value={recherche} onChange={(e) => setRecherche(e.target.value)} aria-label={t("Rechercher")} />
        <span className="align-self-center small text-muted">{lignes.length}{t(" élève(s)")}</span>
      </div>
      <div className="card"><div className="table-responsive"><table className="table table-hover align-middle mb-0">
        <thead className="table-light"><tr><th /><th>{t("Matricule")}</th><th>{t("Nom")}</th><th>{t("Sexe")}</th><th>{t("Naissance")}</th><th>{t("Classe")}</th><th /></tr></thead>
        <tbody>{affichees.map((e) => (
          <tr key={e.id}><td style={{ width: 48 }}>{photos[e.photo] ? <img src={imageOptimisee(photos[e.photo], 36)} alt="" className="vignette" width="36" height="36" {...differee} /> : <span className="vignette vide" />}</td>
            <td>{e.matricule}{aCompleter(e, exercice) && <span className="badge text-bg-warning ms-1">{t("À compléter")}</span>}</td>
            <td>{nomComplet(e)}</td><td>{e.sexe || <span className="text-danger">?</span>}</td><td>{date(e.date_naissance)}</td>
            <td>{e.classe || <span className="text-muted">—</span>}{e.inscription?.redoublant && <span className="badge text-bg-light ms-1">{t("R")}</span>}</td>
            <td className="text-end text-nowrap"><button className="btn btn-sm btn-outline-secondary me-1" onClick={() => ouvrir(e)}>{t("Modifier")}</button>
              <button className="btn btn-sm btn-outline-danger" onClick={() => supprimer(e)}>{t("Supprimer")}</button></td></tr>))}
          {!lignes.length && <tr><td colSpan={7} className="text-center text-muted py-4">{t("Aucun élève.")}</td></tr>}</tbody>
      </table></div></div>
      {lignes.length > limite && <div className="text-center my-3"><button type="button" className="btn btn-outline-primary btn-sm" onClick={() => setLimite((l) => l + PAR_PAGE * 2)}>
        {t("Afficher plus ({v0} sur {v1})", { v0: limite, v1: lignes.length })}</button></div>}
    </>
  );
}
