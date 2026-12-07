// Corps d'un courrier en rédaction assistée : l'utilisateur saisit l'essentiel en quelques mots, clique « Terminer »,
// et la lettre complète s'affiche (lib/redactionCourrier.js). Il peut revenir à l'essentiel ou retoucher le texte avant l'envoi.
// Le parent garde le texte complet (corps) et n'active « Envoyer » que lorsque la lettre est rédigée (onPret).
import { useEffect, useRef, useState } from "react"
import { essentielSuffisant, rediger } from "../lib/redactionCourrier.js"
import { t } from "../i18n.jsx"

export default function RedactionAssistee({ id, contexte, corps, onCorps, onPret, maxLength = 10000, apercuVariables }) {
  const [etape, setEtape] = useState(corps?.trim() ? "lettre" : "essentiel")
  const [essentiel, setEssentiel] = useState(""), [retouche, setRetouche] = useState(false), [erreur, setErreur] = useState("")
  const genere = useRef(false)
  useEffect(() => { onPret?.(etape === "lettre" && !!corps?.trim()) }, [etape, corps])        // eslint-disable-line react-hooks/exhaustive-deps
  // type, objet ou date modifiés après « Terminer » : la lettre suit, tant qu'elle n'a pas été retouchée à la main
  const cle = JSON.stringify(contexte)
  useEffect(() => { if (etape === "lettre" && genere.current && !retouche && essentielSuffisant(essentiel)) onCorps(rediger({ ...contexte, essentiel })) }, [cle])  // eslint-disable-line react-hooks/exhaustive-deps

  function terminer() {
    let m = ""
    if (!contexte.type) m = t("Choisissez le type du courrier.")
    else if (!String(contexte.objet || "").trim()) m = t("Indiquez l'objet du courrier.")
    else if (!essentielSuffisant(essentiel)) m = t("Saisissez l'essentiel de votre courrier, en quelques mots.")
    setErreur(m)
    if (m) return
    onCorps(rediger({ ...contexte, essentiel }).slice(0, maxLength)); genere.current = true; setRetouche(false); setEtape("lettre")
  }

  if (etape === "essentiel") return (
    <div className="redaction-assistee" data-etape="essentiel">
      <label className="form-label small" htmlFor={id}>{t("L'essentiel de votre courrier")}</label>
      <textarea className="form-control" id={id} rows={4} maxLength={4000} value={essentiel} onChange={(e) => setEssentiel(e.target.value)}
                aria-describedby={`${id}-aide`} placeholder={t("En quelques mots, par ex. : fiches du 1er trimestre attendues ; relancer les retardataires ; réunion lundi 10 h")} />
      <div className="form-text" id={`${id}-aide`}>{t("Saisissez seulement l'essentiel, puis cliquez sur « Terminer » : l'appel, l'introduction, la formule de politesse et la signature sont rédigés pour vous. Une ligne vide sépare deux paragraphes ; une ligne commençant par « - » devient une puce.")}</div>
      {erreur && <div className="text-danger small mt-1" role="alert">{erreur}</div>}
      <button type="button" className="btn btn-sm btn-primary mt-2" onClick={terminer}>{t("Terminer")}</button>
    </div>)

  const texte = apercuVariables ? apercuVariables(corps) : corps
  const paras = String(texte || "").split(/\n{2,}/), sig = (contexte.signature || []).filter(Boolean).join("\n")
  const signe = !!sig && paras[paras.length - 1] === sig
  return (
    <div className="redaction-assistee" data-etape="lettre">
      <div className="d-flex flex-wrap justify-content-between align-items-center gap-2 mb-1">
        <span className="form-label small mb-0">{t("Votre courrier, rédigé")}</span>
        <div className="d-flex gap-2">
          <button type="button" className="btn btn-sm btn-outline-secondary" onClick={() => { setEtape("essentiel"); onPret?.(false) }}>{t("Modifier l'essentiel")}</button>
          <button type="button" className="btn btn-sm btn-outline-secondary" aria-pressed={retouche} onClick={() => setRetouche(!retouche)}>{retouche ? t("Voir la lettre") : t("Retoucher le texte")}</button>
        </div>
      </div>
      {retouche
        ? <textarea className="form-control" id={id} rows={12} maxLength={maxLength} value={corps} aria-label={t("Texte du courrier")} onChange={(e) => onCorps(e.target.value)} />
        : <article className="lettre lettre-redigee" id={id} aria-label={t("Courrier rédigé")}>
            {paras.map((p, k) => <p key={k} className={p.startsWith("– ") ? "lettre-puces" : signe && k === paras.length - 1 ? "lettre-signee" : "lettre-paragraphe"}>{p}</p>)}
          </article>}
      <div className="form-text">{t("Relisez la lettre. Vous pouvez la retoucher, ou revenir à l'essentiel pour la rédiger à nouveau. Quand tout est bon, cliquez sur « Envoyer ».")}</div>
    </div>)
}
