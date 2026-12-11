// Rubrique « IA » de l'établissement (même logique que la rubrique « IA » des délégations) : chaque personnel active la
// connexion pour son compte, puis connecte son assistant (Claude, ChatGPT, Grok…) par l'adresse de connexion (OAuth),
// avec ses seuls droits. Exemples de demandes, assistants connectés (déconnexion) et dernières actions.
// Les anciennes clés personnelles restent valables côté serveur mais ne sont plus proposées ni affichées ici ;
// désactiver la connexion IA du compte les révoque toutes, avec les applications.
import { useState } from "react"
import { Alerte, Chargement, useDonnees } from "../composants/Communs.jsx"
import { Copier } from "../composants/Copier.jsx"
import { date, dateHeure, nomComplet } from "../lib/format.js"
import { URL_MCP } from "../lib/retour.js"
import { useSession } from "../Session.jsx"
import { rpc, supabase, verifier } from "../supabase.js"
import { t } from "../i18n.jsx"

const EXEMPLES_IA = [
  ["Consulter", ["« Quels élèves de 4e A sont en difficulté ce trimestre ? »", "« Résume les résultats de la 3e B en mathématiques et compare-les à la séquence précédente. »", "« Montre-moi le bulletin de BELLA Christelle. »"]],
  ["Saisir à votre place", ["« Saisis ces notes de la séquence 2 en 4e A (je te les dicte ou je t'envoie la photo du relevé). »", "« Fais l'appel de la 5e C : ABENA et NKODO sont absents. »"]],
  ["Discipline et courrier", ["« Quels élèves ont dépassé le seuil d'absences ce mois-ci ? »", "« Lis les derniers courriers des parents et propose une réponse. »"]],
  ["SmartEval et finances (selon vos droits)", ["« Quelles notions ma classe n'a pas acquises dans la dernière évaluation SmartEval ? »", "« Où en sont les paiements de la scolarité ce mois-ci ? »"]],
]
const DEMANDES_IA = {
  saisir_notes: "Saisie de notes", enregistrer_appel: "Appel du jour", ajouter_eleve: "Ajout d'un élève", enregistrer_paiement: "Enregistrement d'un paiement",
  enregistrer_frais: "Enregistrement de frais", ajouter_personnel: "Ajout d'un membre du personnel", definir_seuils_discipline: "Seuils de discipline",
  definir_criteres_decision: "Critères de décision", repondre_courrier: "Réponse à un courrier", importer_donnees: "Import de données",
}
const demandeIa = (outil) => t(DEMANDES_IA[outil] || "Demande de votre assistant")

export default function Developpeur() {
  const { estAdmin, profil, recharger } = useSession()
  const [msg, setMsg] = useState({})
  const [d, erreur, rafraichir] = useDonnees(async () => ({
    applis: verifier(await supabase.from("jetons_oauth").select("id, personnel_id, ecriture, cree_le, derniere_utilisation, client_id, oauth_clients(nom)")
      .is("revoque_le", null).gt("rafraichissement_expire_le", new Date().toISOString()).order("cree_le", { ascending: false })),
    journal: verifier(await supabase.from("journal_api").select("id, personnel_id, outil, cree_le").order("cree_le", { ascending: false }).limit(15)),
    noms: new Map(verifier(await supabase.from("personnels").select("id, nom, prenom")).map((p) => [p.id, nomComplet(p)])),
  }), [profil?.ia_active])

  async function action(f, ok) {
    setMsg({})
    try { await f(); rafraichir(); if (ok) setMsg({ ok }) } catch (e) { setMsg({ erreur: e.message }) }
  }
  const activer = (v) => {
    if (!v && !confirm(t("Désactiver la connexion IA de votre compte ? Tous les assistants connectés à votre compte seront déconnectés."))) return
    action(async () => { await rpc("definir_ia_personnelle", { p_active: v }); await recharger() },
      v ? t("Connexion IA activée pour votre compte : suivez les trois étapes pour connecter votre assistant.") : t("Connexion IA désactivée : vos assistants sont déconnectés."))
  }
  const deconnecter = (a) => confirm(t("Déconnecter cet assistant ? Il ne pourra plus accéder à l'espace de l'établissement."))
    && action(async () => { for (const id of a.ids) await rpc("revoquer_jeton_oauth", { p_id: id }) }, t("Assistant déconnecté : il n'a plus accès à l'espace."))

  if (!d) return <><Alerte>{erreur}</Alerte>{!erreur && <Chargement />}</>
  const actif = !!profil?.ia_active
  // une ligne par assistant et par personne (les jetons successifs d'une même application sont regroupés)
  const connectes = Object.values(d.applis.reduce((acc, j) => {
    const k = `${j.personnel_id}|${j.client_id}`
    const a = acc[k] ||= { cle: k, ids: [], nom: j.oauth_clients?.nom || t("Assistant"), personnel_id: j.personnel_id, ecriture: false, cree_le: j.cree_le, dernier: null }
    a.ids.push(j.id); a.ecriture ||= j.ecriture
    if (j.cree_le < a.cree_le) a.cree_le = j.cree_le
    if (j.derniere_utilisation && (!a.dernier || j.derniere_utilisation > a.dernier)) a.dernier = j.derniere_utilisation
    return acc
  }, {}))
  return (
    <>
      <h1 className="h4">{t("IA")}</h1>
      <p className="small">{t("Posez vos questions à votre assistant d'IA (Claude, ChatGPT, Grok…) en langage courant : il consulte l'espace de l'établissement avec vos droits et peut agir pour vous.")}</p>
      <Alerte>{msg.erreur}</Alerte><Alerte type="success">{msg.ok}</Alerte>
      <div className={`card mb-3 connexion-ia ${actif ? "border-success" : "border-warning"}`}><div className="card-body">
        <div className="d-flex flex-wrap justify-content-between align-items-center gap-2">
          <div><h2 className="h6 mb-1">{t("Connexion IA de mon compte : ")}{actif ? <span className="text-success">{t("activée")}</span> : <span className="text-warning">{t("désactivée")}</span>}</h2>
            <p className="small text-muted mb-0">{t("Cette activation ne vaut que pour votre compte : votre assistant agira avec vos seuls droits. Activez-la avant de connecter votre assistant.")}</p></div>
          <button className={`btn ${actif ? "btn-outline-danger" : "btn-success"}`} onClick={() => activer(!actif)}>{actif ? t("Désactiver") : t("Activer pour mon compte")}</button>
        </div>
      </div></div>
      {actif && <div className="card mb-3"><div className="card-body">
        <h2 className="h6">{t("Connecter mon assistant (Claude, ChatGPT, Grok…)")}</h2>
        <label className="small mb-1" htmlFor="adresse-connexion">{t("Adresse de connexion")}</label>
        <div className="input-group mb-3" style={{ maxWidth: 520 }}><input id="adresse-connexion" className="form-control font-monospace" readOnly value={URL_MCP} onFocus={(e) => e.target.select()} />
          <Copier texte={URL_MCP} libelle={t("Copier")} libelleFait={t("Adresse copiée")} className="btn btn-outline-primary" /></div>
        <ol className="small mb-3">
          <li>{t("Dans votre assistant (Claude ou Grok : Paramètres → Connecteurs → « Ajouter un connecteur personnalisé »), nommez le connecteur « NexIA School » et collez l'adresse de connexion.")}</li>
          <li>{t("Cliquez sur « Se connecter ». La page NexIA School s'ouvre : connectez-vous avec votre compte de l'établissement (code de l'établissement, ou Google pour le fondateur).")}</li>
          <li>{t("Cochez « Autoriser aussi l'écriture » si vous souhaitez que votre assistant puisse saisir des notes, faire l'appel ou ajouter des élèves, puis cliquez sur « Autoriser ».")}</li>
        </ol>
        <ul className="small text-muted mb-0">
          <li>{t("Votre assistant agit avec les droits de votre compte : un enseignant ne voit et ne note que ses classes et ses matières.")}</li>
          <li>{t("Toute saisie faite en votre nom vous est d'abord présentée : rien n'est enregistré sans votre accord.")}</li>
          <li>{t("Vos demandes passent par l'entreprise qui fournit votre assistant, qui peut les traiter hors du Cameroun : les données consultées (notes, noms d'élèves mineurs) lui sont transmises. N'en demandez que le nécessaire.")}</li>
        </ul>
      </div></div>}
      <div className="card mb-3"><div className="card-body">
        <h2 className="h6">{t("Ce que vous pouvez demander à votre assistant")}</h2>
        <p className="small">{t("Parlez-lui comme à un collaborateur, en français ou en anglais. Exemples :")}</p>
        <div className="row g-3">{EXEMPLES_IA.map(([titre, exemples]) => <div className="col-md-6" key={titre}>
          <div className="small fw-semibold">{t(titre)}</div>
          <ul className="small mb-0">{exemples.map((e) => <li key={e}>{t(e)}</li>)}</ul></div>)}</div>
        <p className="small text-muted mt-3 mb-0">{t("Pour les saisies, cochez « Autoriser aussi l'écriture » lors de la connexion. Votre assistant ne fait que ce que votre rôle permet. Restent dans l'application : les paramètres, la gestion des codes d'accès, l'encaissement et les exports PDF ou Excel.")}</p>
      </div></div>
      <div className="card mb-3"><div className="card-body small">
        <h2 className="h6">{estAdmin ? t("Assistants connectés à l'établissement") : t("Assistants connectés")}</h2>
        {!connectes.length ? <p className="mb-0 text-muted">{actif || estAdmin ? t("Aucun assistant n'est connecté pour le moment. Suivez les trois étapes ci-dessus pour en connecter un.") : t("Aucun assistant n'est connecté. Activez la connexion IA de votre compte pour en connecter un.")}</p>
          : <ul className="list-unstyled mb-0">{connectes.map((a) => <li key={a.cle} className="d-flex flex-wrap justify-content-between align-items-center gap-2 border-bottom py-2">
              <span><strong>{a.nom}</strong>{estAdmin && <> · {d.noms.get(a.personnel_id) || t("Personnel")}</>} · {a.ecriture ? t("peut consulter et saisir") : t("peut seulement consulter")}
                <span className="text-muted"> · {t("connecté le {v0}", { v0: date(a.cree_le) })}{a.dernier ? ` · ${t("dernière demande le {v0}", { v0: dateHeure(a.dernier) })}` : ""}</span></span>
              {(estAdmin || a.personnel_id === profil?.id) && <button className="btn btn-sm btn-outline-danger" onClick={() => deconnecter(a)}>{t("Déconnecter")}</button>}</li>)}</ul>}
      </div></div>
      {d.journal.length > 0 && <div className="card"><div className="card-body small">
        <h2 className="h6">{t("Dernières actions faites par un assistant")}</h2>
        <ul className="mb-0">{d.journal.map((l) => <li key={l.id}>{dateHeure(l.cree_le)} · {demandeIa(l.outil)}{estAdmin && d.noms.get(l.personnel_id) ? ` · ${d.noms.get(l.personnel_id)}` : ""}</li>)}</ul>
      </div></div>}
    </>
  )
}
