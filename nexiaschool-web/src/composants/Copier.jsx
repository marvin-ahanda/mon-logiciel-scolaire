// Bouton « Copier » : copie un texte dans le presse-papiers (repli sur execCommand pour les navigateurs anciens) et l'indique 2 s.
import { useState } from "react"
import { t } from "../i18n.jsx"

export function Copier({ texte, libelle = t("Copier"), libelleFait = t("Copié ✓"), className = "btn btn-outline-primary" }) {
  const [fait, setFait] = useState(false)
  async function copier() {
    try { await navigator.clipboard.writeText(texte) } catch {
      const z = document.createElement("textarea"); z.value = texte; document.body.appendChild(z); z.select(); document.execCommand("copy"); z.remove()
    }
    setFait(true); setTimeout(() => setFait(false), 2000)
  }
  return <button type="button" className={className} onClick={copier} aria-live="polite">{fait ? libelleFait : libelle}</button>
}
