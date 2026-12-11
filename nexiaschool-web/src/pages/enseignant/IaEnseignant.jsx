// Rubrique « IA » de l'enseignant indépendant (même logique que la rubrique « IA » des délégations) : connexion de SON
// assistant (Claude, ChatGPT, Grok…) par l'adresse de connexion (OAuth), en lecture seule, limitée à ses évaluations SmartEval.
// Exemples de demandes, assistants connectés (déconnexion) et dernières demandes. Les anciennes clés personnelles « nxe_ »
// restent valables côté serveur jusqu'à leur expiration mais ne sont plus proposées ni affichées ici.
// Aucune IA n'est payée par NexIA : l'analyse se fait avec le compte IA de l'enseignant.
import { useState } from "react"
import { Alerte, Chargement, useDonnees } from "../../composants/Communs.jsx"
import { Copier } from "../../composants/Copier.jsx"
import { dateHeure, date } from "../../lib/format.js"
import { URL_MCP } from "../../lib/retour.js"
import { rpc } from "../../supabase.js"
import { t } from "../../i18n.jsx"

const EXEMPLES_IA = [
  ["Analyser une évaluation", ["« Quelles notions ma classe n'a-t-elle pas acquises dans l'évaluation sur les fractions ? »", "« Quelles questions ont le plus mal réussi, et pourquoi ? »"]],
  ["Préparer la remédiation", ["« Quels élèves dois-je accompagner avant le devoir sur table, et sur quoi ? »", "« Propose-moi trois exercices de remédiation sur les équations. »"]],
  ["Suivre mes évaluations", ["« Liste mes évaluations de ce mois et leur moyenne. »", "« Combien de crédits me reste-t-il ? »"]],
]
const DEMANDES_IA = { contexte: "Présentation de votre espace", smarteval_lister: "Liste de vos évaluations", smarteval_resultats: "Lecture des résultats d'une évaluation" }
const demandeIa = (outil) => t(DEMANDES_IA[outil] || "Demande de votre assistant")

export default function IaEnseignant() {
  const [d, erreur, recharger] = useDonnees(() => rpc("enseignant_ia"), [])
  const [msg, setMsg] = useState({})
  if (!d) return <><Alerte>{erreur}</Alerte>{!erreur && <Chargement />}</>
  const connectes = d.acces.filter((a) => a.type === "oauth")
  async function deconnecter(a) {
    if (!confirm(t("Déconnecter cet assistant ? Il ne pourra plus lire vos évaluations."))) return
    setMsg({})
    try { await rpc("enseignant_ia_revoquer", { p_id: a.id }); setMsg({ ok: t("Assistant déconnecté : il n'a plus accès à vos évaluations.") }); recharger() } catch (x) { setMsg({ erreur: x.message }) }
  }
  return (
    <div style={{ maxWidth: 900 }}>
      <h1 className="h4">{t("IA")}</h1>
      <p className="small">{t("Posez vos questions à votre assistant d'IA (Claude, ChatGPT, Grok…) en langage courant : il lit vos évaluations SmartEval et les réponses de vos élèves pour vous aider à remédier.")}</p>
      <Alerte onFermer={() => setMsg({})}>{msg.erreur}</Alerte><Alerte type="success" onFermer={() => setMsg({})}>{msg.ok}</Alerte>
      <div className="card mb-3"><div className="card-body">
        <h2 className="h6">{t("Connecter mon assistant (Claude, ChatGPT, Grok…)")}</h2>
        <label className="small mb-1" htmlFor="adresse-connexion">{t("Adresse de connexion")}</label>
        <div className="input-group mb-3" style={{ maxWidth: 520 }}><input id="adresse-connexion" className="form-control font-monospace" readOnly value={URL_MCP} onFocus={(e) => e.target.select()} />
          <Copier texte={URL_MCP} libelle={t("Copier")} libelleFait={t("Adresse copiée")} className="btn btn-outline-primary" /></div>
        <ol className="small mb-3">
          <li>{t("Dans votre assistant (Claude ou Grok : Paramètres → Connecteurs → « Ajouter un connecteur personnalisé »), nommez le connecteur « NexIA School » et collez l'adresse de connexion.")}</li>
          <li>{t("Cliquez sur « Se connecter ». La page NexIA School s'ouvre : connectez-vous avec votre compte SmartEval.")}</li>
          <li>{t("Cliquez sur « Autoriser ».")}</li>
        </ol>
        <ul className="small text-muted mb-0">
          <li>{t("Votre assistant ne fait que lire : il voit vos évaluations et les réponses de vos élèves (anonymisées si vous l'avez demandé), et rien d'autre.")}</li>
          <li>{t("NexIA School n'appelle aucune IA payante pour vous : l'analyse est faite par l'assistant de votre choix, avec votre propre compte (gratuit ou payant selon votre fournisseur).")}</li>
          <li>{t("Vos demandes passent par l'entreprise qui fournit votre assistant, qui peut les traiter hors du Cameroun.")}</li>
        </ul>
      </div></div>
      <div className="card mb-3"><div className="card-body">
        <h2 className="h6">{t("Ce que vous pouvez demander à votre assistant")}</h2>
        <p className="small">{t("Parlez-lui comme à un collègue, en français ou en anglais. Exemples :")}</p>
        <div className="row g-3">{EXEMPLES_IA.map(([titre, exemples]) => <div className="col-md-6" key={titre}>
          <div className="small fw-semibold">{t(titre)}</div>
          <ul className="small mb-0">{exemples.map((e) => <li key={e}>{t(e)}</li>)}</ul></div>)}</div>
        <p className="small text-muted mt-3 mb-0">{t("Restent dans l'application : la création et le partage des évaluations, la correction et votre abonnement.")}</p>
      </div></div>
      <div className="card mb-3"><div className="card-body small">
        <h2 className="h6">{t("Assistants connectés")}</h2>
        {!connectes.length ? <p className="mb-0 text-muted">{t("Aucun assistant n'est connecté pour le moment. Suivez les trois étapes ci-dessus pour en connecter un.")}</p>
          : <ul className="list-unstyled mb-0">{connectes.map((a) => <li key={a.id} className="d-flex flex-wrap justify-content-between align-items-center gap-2 border-bottom py-2">
              <span><strong>{a.libelle || t("Assistant")}</strong> · {t("peut seulement consulter")}
                <span className="text-muted"> · {t("connecté le {v0}", { v0: date(a.cree_le) })}{a.derniere_utilisation ? ` · ${t("dernière demande le {v0}", { v0: dateHeure(a.derniere_utilisation) })}` : ""}</span></span>
              <button className="btn btn-sm btn-outline-danger" onClick={() => deconnecter(a)}>{t("Déconnecter")}</button></li>)}</ul>}
      </div></div>
      {d.journal.length > 0 && <div className="card"><div className="card-body small">
        <h2 className="h6">{t("Dernières demandes faites par votre assistant")}</h2>
        <ul className="mb-0">{d.journal.slice(0, 15).map((j, k) => <li key={k}>{dateHeure(j.le)} · {demandeIa(j.outil)}{j.erreur ? <span className="text-danger"> · {t("non abouti")}</span> : null}</li>)}</ul>
      </div></div>}
    </div>
  )
}
