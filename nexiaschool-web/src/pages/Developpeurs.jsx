import { useEffect } from "react"
import { Link } from "react-router-dom"
import { EDITEUR } from "../lib/editeur.js"
import { URL_MCP } from "../lib/retour.js"
import "../landing.css"
import { EnteteSimple } from "../composants/Site.jsx"
import { t } from "../i18n.jsx"

const OUTILS = [
  ["contexte_etablissement", "Établissement, année scolaire, séquences, votre rôle et vos droits."],
  ["lister_classes / lister_eleves", "Classes, effectifs et élèves inscrits."],
  ["resultats_classe", "Classement, moyennes, appréciations et statistiques d'une classe."],
  ["bulletin_eleve", "Bulletin complet d'un élève : notes, rangs, conduite."],
  ["eleves_en_difficulte", "Élèves sous un seuil de moyenne et leurs matières faibles."],
  ["statistiques_classe", "Répartition des moyennes, résultats par sexe et par matière."],
  ["discipline_classe", "Absences, retards, sanctions et note de discipline."],
  ["saisir_notes ✎", "Enregistre des notes (aperçu puis confirmation)."],
  ["enregistrer_appel ✎", "Absences et retards du jour (aperçu puis confirmation)."],
  ["ajouter_eleve ✎", "Crée et inscrit un élève (administration)."],
]

const OUTILS_DELEGATIONS = [
  ["contexte / tableau_de_bord", "Votre délégation, vos droits et la transmission des fiches par établissement ou par département."],
  ["consolidation / detail_fiche / resultats_scolaires", "Chiffres consolidés, détail d'une fiche et résultats scolaires de la circonscription."],
  ["courriers_recus / envoyer_courrier / repondre_courrier / relancer ✎", "Courriers, notes circulaires, réponses et relances des retardataires."],
  ["commenter_fiche / demander_correction / marquer_fiche_examinee ✎", "Examen des fiches reçues."],
  ["ma_synthese / rediger_synthese / publier_synthese ✎", "Préparation et publication de la synthèse vers le niveau supérieur."],
  ["campagnes / enregistrer_campagne ✎", "Calendrier des campagnes pédagogiques, y compris celle de la synthèse régionale de la DRES (titulaire)."],
  ["accorder_acces_exceptionnel / retirer_acces_exceptionnel ✎", "Accès exceptionnels accordés par la DRES (titulaire)."],
]

export default function Developpeurs() {
  useEffect(() => { window.scrollTo(0, 0) }, [])
  return (
    <div className="lp">
      <EnteteSimple action="connexion" />
      <main>
        <section className="lp-section lp-section-teinte">
          <div className="lp-conteneur" style={{ maxWidth: 900 }}>
            <p className="lp-surtitre">{t("Développeurs et agents IA")}</p>
            <h1 style={{ fontSize: "clamp(2rem, 4vw, 3rem)", fontWeight: 500, letterSpacing: "-.02em", lineHeight: 1.1, margin: "0 0 16px" }}>{t("Pilotez votre établissement depuis votre assistant IA")}</h1>
            <p className="lp-intro">{t("NexIA School expose un serveur ")}<strong>{t("MCP")}</strong>{t(
              " (Model Context Protocol). Demandez par exemple : « Quels élèves de 6e A sont en difficulté ce trimestre ? », « Prépare le commentaire du conseil de classe », ou « Enregistre ces notes de la séquence 2 »."
            )}</p>
            <p className="mt-3 mb-1 fw-semibold">{t("Adresse du serveur MCP")}</p>
            <pre className="lp-code">{URL_MCP}</pre>
          </div>
        </section>
        <section className="lp-section">
          <div className="lp-conteneur" style={{ maxWidth: 900 }}>
            <h2>{t("Se connecter")}</h2>
            <div className="lp-cartes" style={{ gridTemplateColumns: "repeat(auto-fit, minmax(260px, 1fr))" }}>
              <article className="lp-carte"><h3>{t("Claude.ai (connecteur personnalisé)")}</h3>
                <p>{t("Paramètres → Connecteurs → ")}<em>{t("Ajouter un connecteur personnalisé")}</em>{t(", collez l'adresse ci-dessus, puis ")}<em>{t("Se connecter")}</em>{t(" : NexIA School vous demande votre accord. Aucune clé à copier.")}</p></article>
              <article className="lp-carte"><h3>{t("Claude Code et autres agents")}</h3>
                <p>{t("Ajoutez le serveur, puis connectez-vous avec la commande ")}<code>/mcp</code>{t(" : la même page d'accord s'ouvre. Aucune clé à copier.")}</p>
                <pre className="lp-code small">{`claude mcp add --transport http nexiaschool ${URL_MCP}`}</pre></article>
            </div>
            <p className="mt-3 text-muted">{t(
              "L'accès est désactivé par défaut : chaque membre du personnel l'active pour son compte dans la rubrique "
            )}<em>{t("IA")}</em>{t(" de l'application.")}</p>
          </div>
        </section>
        <section className="lp-section lp-section-teinte">
          <div className="lp-conteneur" style={{ maxWidth: 900 }}>
            <h2>{t("Outils disponibles")}</h2>
            <div className="lp-liste" style={{ listStyle: "none" }}>
              {OUTILS.map(([nom, texte]) => <div key={nom} className="lp-role"><h3 className="font-monospace" style={{ fontSize: "1rem" }}>{nom}</h3><p>{t(texte)}</p></div>)}
            </div>
            <p className="mt-3 text-muted">{t(
              "✎ : écriture, avec une autorisation qui l'inclut (« Autoriser aussi l'écriture »). L'agent présente toujours un récapitulatif avant d'enregistrer."
            )}</p>
          </div>
        </section>
        <section className="lp-section">
          <div className="lp-conteneur" style={{ maxWidth: 900 }}>
            <h2>{t("Délégations départementales et régionales (DDES, DRES)")}</h2>
            <p>{t("Le même serveur sert les délégations. Dans l'espace délégation, rubrique ")}<em>{t("IA")}</em>{t(" : copiez l'adresse et connectez votre assistant (Claude, ChatGPT, Grok…) en un clic. Cochez « Autoriser aussi les actions » pour que l'assistant puisse agir à votre place.")}</p>
            <div className="lp-liste" style={{ listStyle: "none" }}>
              {OUTILS_DELEGATIONS.map(([nom, texte]) => <div key={nom} className="lp-role"><h3 className="font-monospace" style={{ fontSize: "1rem" }}>{nom}</h3><p>{t(texte)}</p></div>)}
            </div>
            <p className="mt-3 text-muted">{t("Aucun nom d'élève n'est transmis. Chaque action est présentée en aperçu, n'est exécutée qu'après votre accord et est inscrite au journal de la délégation.")}</p>
          </div>
        </section>
        <section className="lp-section lp-section-teinte">
          <div className="lp-conteneur lp-securite">
            <div><p className="lp-surtitre">{t("Sécurité")}</p><h2>{t("Vos droits, rien de plus")}</h2></div>
            <ul className="lp-liste">
              <li><b>{t("Mêmes droits que votre compte")}</b>{t(" : un enseignant ne voit et ne note que ses classes et matières.")}</li>
              <li><b>{t("Lecture seule par défaut")}</b>{t(" ; écriture accordée explicitement, avec aperçu à confirmer.")}</li>
              <li><b>{t("Autorisations chiffrées et révocables")}</b>{t(" : chaque assistant connecté se déconnecte en un clic dans la rubrique « IA » ; 60 appels par minute au plus.")}</li>
              <li><b>{t("Journal")}</b>{t(" de toutes les actions d'écriture, consultable par l'administration.")}</li>
              <li><b>{t("Un interrupteur par compte")}</b>{t(" : chacun active la connexion IA pour son seul compte ; la désactiver déconnecte tous ses assistants.")}</li>
            </ul>
          </div>
        </section>
      </main>
      <footer className="lp-pied"><div className="lp-conteneur lp-pied-interieur">
        <nav aria-label={t("Liens")} style={{ marginLeft: 0 }}><Link to="/">{t("Accueil")}</Link><Link to="/confidentialite">{t("Confidentialité")}</Link><Link to="/conditions">{t("Conditions d'utilisation")}</Link></nav>
        <p>© {new Date().getFullYear()} {EDITEUR.nom} — {EDITEUR.service}</p>
      </div></footer>
    </div>
  );
}
