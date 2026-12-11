// Statistiques de réussite par sexe, par tranche d'âge et croisées sexe × âge (migration 0083), pour l'établissement
// (rubrique Statistiques) et pour les délégations (rubrique Résultats scolaires). Les chiffres, les taux et le masquage
// des petits groupes viennent du serveur ; cet écran ne fait que présenter, comparer et exporter.
// Établissement : filtres dans l'adresse (?exercice=&periode=&classe=&niveau=&matiere=), communs aux trois vues.
import { useState } from "react"
import { useSearchParams } from "react-router-dom"
import { Alerte, Chargement, useDonnees } from "../composants/Communs.jsx"
import { date, note } from "../lib/format.js"
import { couleurTaux, evolutionGroupe, libelleSexe, libelleTranche, lignesQualite, lireBornes, nombre2, nombreOuMasque, pourcent, seriesProgression,
  texteEcart, tranchesDeBornes } from "../lib/statistiquesSexeAge.js"
import { rapportExcel, rapportPdf, enteteRapport } from "../lib/statistiquesSexeAgePdf.js"
import { rpc } from "../supabase.js"
import { t } from "../i18n.jsx"
import { Barres, Courbes, Tuiles } from "./pv/Graphiques.jsx"
import { libelleCourt, libellePeriode, Statut } from "./ResultatsAutomatiques.jsx"

export const VUES_DEMO = [["sexe", "Taux de réussite par sexe"], ["age", "Taux de réussite par tranche d'âge"], ["croise", "Analyse croisée par sexe et âge"]]
const PERIODES = ["t1", "t2", "t3", "a"]
const delta = (v) => (v === null || v === undefined ? "—" : `${v > 0 ? "+" : ""}${nombre2(v)} pt`)

/** Filtres de l'établissement, conservés dans l'adresse pour passer d'une vue à l'autre sans les perdre. */
function useFiltresAdresse() {
  const [params, setParams] = useSearchParams()
  const lire = (k) => params.get(k) || ""
  const changer = (k, v) => setParams((p) => { const n = new URLSearchParams(p); if (v) n.set(k, v); else n.delete(k); return n }, { replace: true })
  return { lire, changer }
}

export default function StatistiquesSexeAge({ mode = "etablissement", vue: vueFixe = null }) {
  const delegation = mode === "delegation"
  const adresse = useFiltresAdresse()
  const [local, setLocal] = useState({})
  const lire = (k) => (delegation ? local[k] || "" : adresse.lire(k))
  const changer = (k, v) => (delegation ? setLocal((x) => ({ ...x, [k]: v })) : adresse.changer(k, v))
  const [vueLocale, setVueLocale] = useState("sexe")
  const vue = vueFixe || vueLocale
  const [provisoires, setProvisoires] = useState(false)
  const [niveauxConnus, setNiveauxConnus] = useState([])
  const filtres = delegation
    ? { ...(lire("departement") ? { departement_id: lire("departement") } : {}), ...(lire("etablissement") ? { etablissement_id: lire("etablissement") } : {}), ...(lire("niveau") ? { niveau: lire("niveau") } : {}) }
    : { ...(lire("classe") ? { classe_id: lire("classe") } : {}), ...(lire("niveau") ? { niveau: lire("niveau") } : {}), ...(lire("matiere") ? { matiere_id: lire("matiere") } : {}) }
  const [d, erreur, recharger] = useDonnees(async () => {
    const r = delegation
      ? await rpc("res_demo_delegation", { p_exercice: lire("exercice") || null, p_periode: lire("periode") || null, p_filtres: filtres, p_provisoires: provisoires })
      : await rpc("res_demo_etablissement", { p_exercice: lire("exercice") || null, p_periode: lire("periode") || null, p_filtres: filtres })
    if (delegation) setNiveauxConnus((n) => [...new Set([...n, ...(r.vue?.niveaux || [])])])
    return r
  }, [delegation, lire("exercice"), lire("periode"), lire("classe"), lire("niveau"), lire("matiere"), lire("departement"), lire("etablissement"), provisoires])

  if (erreur) return <Alerte>{erreur}</Alerte>
  if (!d) return <Chargement texte={t("Calcul des statistiques…")} />
  if (!delegation && !d.exercice) return <p className="text-muted">{t("Aucune année scolaire.")}</p>
  const v = d.vue || {}
  const seuil = d.reglages?.seuil_confidentialite
  const exerciceLibelle = delegation ? d.exercice : d.exercice?.libelle
  const dateRef = delegation ? (v.dates_reference || []).map((x) => date(x)).join(", ") || "—" : date(d.reglages?.date_reference)
  const niveaux = delegation ? niveauxConnus : d.options?.niveaux || []

  const descriptionFiltres = [
    lire("classe") && d.options?.classes?.find((c) => c.id === lire("classe"))?.libelle,
    lire("niveau") && t("niveau {v0}", { v0: lire("niveau") }),
    lire("matiere") && t("discipline : {v0}", { v0: d.options?.matieres?.find((m) => m.id === lire("matiere"))?.libelle || "" }),
    lire("departement") && d.departements_perimetre?.find((x) => x.id === lire("departement"))?.nom,
    lire("etablissement") && d.etablissements_perimetre?.find((x) => x.id === lire("etablissement"))?.nom,
  ].filter(Boolean).join(" · ")
  const entete = enteteRapport({
    portee: delegation ? d.perimetre?.nom : d.etablissement, exercice: exerciceLibelle, periode: libellePeriode(d.periode), filtres: descriptionFiltres || null,
    dateReference: dateRef, seuil,
    etablissements: delegation ? t("{v0} sur {v1} avec des données par sexe et âge", { v0: v.etablissements?.avec_donnees ?? 0, v1: v.etablissements?.perimetre ?? 0 }) : null,
  })
  const titreVue = t(VUES_DEMO.find(([k]) => k === vue)[1])
  const rapport = { titre: `${titreVue} — ${exerciceLibelle} — ${libellePeriode(d.periode)}`, entete, vue: v, qualite: v.qualite, ecart: texteEcart(v.ecart_sexes) }

  return (
    <>
      {delegation && <div className="btn-group mb-3 no-print flex-wrap" role="group" aria-label={t("Analyse")}>
        {VUES_DEMO.map(([k, l]) => <button key={k} type="button" className={`btn btn-sm ${vue === k ? "btn-primary" : "btn-outline-primary"}`} onClick={() => setVueLocale(k)}>{t(l)}</button>)}
      </div>}
      <div className="d-flex flex-wrap gap-2 align-items-end mb-3 no-print">
        <div><label className="form-label small mb-1" htmlFor="sa-exercice">{t("Année scolaire")}</label>
          <select id="sa-exercice" className="form-select form-select-sm" value={delegation ? exerciceLibelle || "" : d.exercice.id} onChange={(e) => changer("exercice", e.target.value)}>
            {(d.exercices || []).map((x) => typeof x === "string" ? <option key={x} value={x}>{x}</option> : <option key={x.id} value={x.id}>{x.libelle}</option>)}</select></div>
        <div><label className="form-label small mb-1" htmlFor="sa-periode">{t("Période")}</label>
          <select id="sa-periode" className="form-select form-select-sm" value={d.periode} onChange={(e) => changer("periode", e.target.value)}>
            {PERIODES.map((p) => <option key={p} value={p}>{libellePeriode(p)}</option>)}</select></div>
        {delegation && d.departements_perimetre && <div><label className="form-label small mb-1" htmlFor="sa-dep">{t("Département")}</label>
          <select id="sa-dep" className="form-select form-select-sm" value={lire("departement")} onChange={(e) => { changer("departement", e.target.value); changer("etablissement", "") }}>
            <option value="">{t("Toute la région")}</option>{d.departements_perimetre.map((x) => <option key={x.id} value={x.id}>{x.nom}</option>)}</select></div>}
        {delegation && <div><label className="form-label small mb-1" htmlFor="sa-etab">{t("Établissement")}</label>
          <select id="sa-etab" className="form-select form-select-sm" value={lire("etablissement")} onChange={(e) => changer("etablissement", e.target.value)}>
            <option value="">{t("Tous")}</option>{(d.etablissements_perimetre || []).filter((x) => !lire("departement") || x.departement_id === lire("departement"))
              .sort((a, b) => a.nom.localeCompare(b.nom)).map((x) => <option key={x.id} value={x.id}>{x.nom}</option>)}</select></div>}
        {!delegation && <div><label className="form-label small mb-1" htmlFor="sa-classe">{t("Classe")}</label>
          <select id="sa-classe" className="form-select form-select-sm" value={lire("classe")} onChange={(e) => changer("classe", e.target.value)}>
            <option value="">{t("Toutes")}</option>{(d.options?.classes || []).map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}</select></div>}
        <div><label className="form-label small mb-1" htmlFor="sa-niveau">{t("Niveau")}</label>
          <select id="sa-niveau" className="form-select form-select-sm" value={lire("niveau")} onChange={(e) => changer("niveau", e.target.value)}>
            <option value="">{t("Tous")}</option>{niveaux.map((n) => <option key={n} value={n}>{n}</option>)}</select></div>
        {!delegation && <div><label className="form-label small mb-1" htmlFor="sa-matiere">{t("Discipline")}</label>
          <select id="sa-matiere" className="form-select form-select-sm" value={lire("matiere")} onChange={(e) => changer("matiere", e.target.value)}>
            <option value="">{t("Moyenne générale")}</option>{(d.options?.matieres || []).map((m) => <option key={m.id} value={m.id}>{m.libelle}</option>)}</select></div>}
        {delegation && <div className="form-check mb-1"><input className="form-check-input" type="checkbox" id="sa-prov" checked={provisoires} onChange={(e) => setProvisoires(e.target.checked)} />
          <label className="form-check-label small" htmlFor="sa-prov">{t("Inclure les résultats provisoires")}</label></div>}
        <div className="ms-auto d-flex gap-2">
          <button type="button" className="btn btn-sm btn-outline-secondary" onClick={() => rapportPdf(rapport)}>{t("PDF")}</button>
          <button type="button" className="btn btn-sm btn-outline-secondary" onClick={() => rapportExcel(rapport)}>{t("Excel")}</button>
          <button type="button" className="btn btn-sm btn-outline-secondary" onClick={() => window.print()}>{t("Imprimer")}</button>
        </div>
      </div>

      <div className="d-flex flex-wrap gap-2 align-items-center mb-2 small">
        <h2 className="h5 m-0 me-2">{titreVue} — {libellePeriode(d.periode)} ({exerciceLibelle})</h2>
        {!delegation && <Statut statut={v.statut} />}
        <span className="text-muted">{t("Âge au {v0}", { v0: dateRef })}{lire("matiere") ? ` · ${t("réussite dans la discipline : note de la période ≥ {v0}/20", { v0: note(d.seuil_reussite) })}` : ""}</span>
      </div>
      {delegation && <p className="small text-muted mb-2">{t("Établissements pris en compte : {v0} sur {v1}.", { v0: v.etablissements?.avec_donnees ?? 0, v1: v.etablissements?.perimetre ?? 0 })}
        {(v.etablissements?.perimetre ?? 0) > (v.etablissements?.avec_resultats ?? 0) && ` ${provisoires
          ? t("{v0} sans résultats pour cette période.", { v0: v.etablissements.perimetre - v.etablissements.avec_resultats })
          : t("{v0} sans résultats officiels pour cette période (cochez « Inclure les résultats provisoires » pour les voir).", { v0: v.etablissements.perimetre - v.etablissements.avec_resultats })}`}
        {v.etablissements?.sans_donnees > 0 && ` ${t("{v0} établissement(s) ont des résultats officiels figés avant l'arrivée de ces statistiques : ils ne sont pas comptés ici.", { v0: v.etablissements.sans_donnees })}`}</p>}

      <Tuiles elements={[
        { libelle: t("Élèves inscrits"), valeur: v.total?.inscrits ?? 0 },
        { libelle: t("Évalués (résultat valide)"), valeur: nombreOuMasque(v.total, "valides") },
        { libelle: t("Admis"), valeur: nombreOuMasque(v.total, "admis") },
        { libelle: t("Taux de réussite"), valeur: pourcent(v.total?.taux), ton: "succes" },
        vue === "sexe" && v.ecart_sexes !== null && v.ecart_sexes !== undefined && { libelle: t("Écart filles − garçons"), valeur: delta(v.ecart_sexes), aide: t("différence descriptive") },
      ]} />
      {vue === "sexe" && <VueSexe d={d} v={v} />}
      {vue === "age" && <VueAge d={d} v={v} />}
      {vue === "croise" && <VueCroisee d={d} v={v} />}
      {delegation && d.departements && vue !== "croise" && <Departements d={d} vue={vue} />}
      <Annees d={d} vue={vue} />
      <Qualite q={v.qualite} />
      <Reglages d={d} delegation={delegation} recharger={recharger} />
      <ul className="small text-muted mt-3">
        <li>{t("Taux de réussite = élèves admis du groupe / élèves du groupe ayant un résultat valide × 100, avec les règles des résultats automatiques (élève classé, seuil de l'établissement). Un élève sans résultat valide n'est jamais compté comme un échec.")}</li>
        <li>{t("Les écarts entre groupes sont descriptifs : ils ne prouvent pas une différence causée par le sexe ou l'âge.")}</li>
        <li>{t("Confidentialité : les détails d'un groupe de moins de {v0} élève(s) évalué(s) sont masqués, ainsi qu'un second groupe lorsque le premier pourrait se déduire d'un total.", { v0: seuil })}</li>
      </ul>
    </>
  )
}

function TableGroupes({ groupes, libelle, total, series, periode, choisir }) {
  return (
    <div className="table-responsive"><table className="table table-sm mb-0 align-middle">
      <thead className="table-light"><tr><th />{["Inscrits", "Évalués", "Admis", "Non admis", "Incomplets", "Sans résultat valide", "Réussite", "Non-réussite", "Part des évalués"].map((e) => <th key={e} className="text-end">{t(e)}</th>)}
        {series && <th className="text-end">{t("Évolution")}</th>}</tr></thead>
      <tbody>{groupes.map((g) => (
        <tr key={g.cle}><td>{libelle(g)}</td><td className="text-end">{g.inscrits}</td>
          {g.masque ? <td colSpan={8} className="text-center text-muted small" title={t("Moins d'élèves évalués que le seuil de confidentialité")}>{t("masqué (petit effectif)")}</td> : <>
            <td className="text-end">{g.valides}</td><td className="text-end">{g.admis}</td><td className="text-end">{g.non_admis}</td><td className="text-end">{g.incomplets}</td>
            <td className="text-end">{g.sans_resultat}</td><td className="text-end fw-semibold">{pourcent(g.taux)}</td><td className="text-end">{pourcent(g.taux_echec)}</td><td className="text-end">{pourcent(g.part)}</td></>}
          {series && <td className="text-end small">{delta(evolutionGroupe(series, periode, (s) => choisir(s, g)))}</td>}</tr>))}
        {total && <tr className="fw-semibold table-group-divider"><td>{t("Ensemble")}</td><td className="text-end">{total.inscrits}</td>
          {total.masque ? <td colSpan={8} className="text-center text-muted small">{t("masqué (petit effectif)")}</td> : <>
            <td className="text-end">{total.valides}</td><td className="text-end">{total.admis}</td><td className="text-end">{total.non_admis}</td><td className="text-end">{total.incomplets}</td>
            <td className="text-end">{total.sans_resultat}</td><td className="text-end">{pourcent(total.taux)}</td><td className="text-end">{pourcent(total.taux_echec)}</td><td className="text-end">100 %</td></>}
          {series && <td className="text-end small">{delta(evolutionGroupe(series, periode, (s) => s.total))}</td>}</tr>}</tbody>
    </table></div>)
}

const trouver = (liste, cle) => (liste || []).find((x) => String(x.cle) === String(cle))

function VueSexe({ d, v }) {
  const sexes = v.sexes || []
  return (
    <>
      <div className="row g-3 mb-3">
        <div className="col-lg-6"><div className="card h-100"><div className="card-body">
          <Barres titre={t("Taux de réussite par sexe")} elements={sexes.map((g) => ({ libelle: libelleSexe(g.cle), valeur: g.taux }))} seuil={50} />
          {texteEcart(v.ecart_sexes) && <p className="small mb-0">{texteEcart(v.ecart_sexes)} <span className="text-muted">{t("Différence statistique descriptive.")}</span></p>}
        </div></div></div>
        <div className="col-lg-6"><div className="card h-100"><div className="card-body">
          <Barres titre={t("Répartition des élèves évalués")} elements={sexes.map((g) => ({ libelle: libelleSexe(g.cle), valeur: g.part }))} />
        </div></div></div>
      </div>
      <div className="card mb-3"><div className="card-header fw-semibold">{t("Effectifs et résultats par sexe")}</div>
        <TableGroupes groupes={sexes} libelle={(g) => libelleSexe(g.cle)} total={v.total} series={d.series} periode={d.periode} choisir={(s, g) => trouver(s.sexes, g.cle)} /></div>
      <div className="card mb-3"><div className="card-body" style={{ maxWidth: 820 }}>
        <Courbes titre={t("Progression du taux de réussite (T1 → T3, année)")} max={100} libelles={d.series.map((s) => libelleCourt(s.periode))}
          series={seriesProgression(d.series, [...sexes.map((g) => ({ nom: libelleSexe(g.cle), choisir: (s) => trouver(s.sexes, g.cle) })), { nom: t("Ensemble"), choisir: (s) => s.total }])} />
        <div className="table-responsive"><table className="table table-sm small mb-0"><thead><tr><th />{d.series.map((s) => <th key={s.periode} className="text-end">{libelleCourt(s.periode)}</th>)}</tr></thead>
          <tbody><tr><td>{t("Écart filles − garçons")}</td>{d.series.map((s) => <td key={s.periode} className="text-end">{delta(s.ecart_sexes)}</td>)}</tr></tbody></table></div>
      </div></div>
    </>)
}

function VueAge({ d, v }) {
  const tranches = v.tranches || []
  const avecEleves = tranches.filter((g) => g.inscrits > 0)
  return (
    <>
      <div className="row g-3 mb-3">
        <div className="col-lg-6"><div className="card h-100"><div className="card-body">
          <Barres titre={t("Taux de réussite par tranche d'âge")} elements={tranches.map((g) => ({ libelle: libelleTranche(g), valeur: g.taux }))} seuil={50} />
        </div></div></div>
        <div className="col-lg-6"><div className="card h-100"><div className="card-body">
          <Barres titre={t("Répartition des élèves évalués")} elements={tranches.map((g) => ({ libelle: libelleTranche(g), valeur: g.part }))} />
        </div></div></div>
      </div>
      <div className="card mb-3"><div className="card-header fw-semibold">{t("Effectifs et résultats par tranche d'âge")}</div>
        <TableGroupes groupes={tranches} libelle={libelleTranche} total={v.total} series={d.series} periode={d.periode} choisir={(s, g) => trouver(s.tranches, g.cle)} /></div>
      <div className="card mb-3"><div className="card-body" style={{ maxWidth: 820 }}>
        <Courbes titre={t("Progression du taux de réussite par tranche d'âge")} max={100} libelles={d.series.map((s) => libelleCourt(s.periode))}
          series={seriesProgression(d.series, avecEleves.map((g) => ({ nom: libelleTranche(g), choisir: (s) => trouver(s.tranches, g.cle) })))} />
      </div></div>
    </>)
}

function VueCroisee({ d, v }) {
  const tranches = (v.tranches || []).filter((g) => g.inscrits > 0)
  const sexes = v.sexes || []
  const cellule = (tr, s, source = v) => (source.croise || []).find((c) => String(c.tranche) === String(tr) && c.sexe === s)
  return (
    <>
      <div className="card mb-3"><div className="card-header fw-semibold">{t("Tableau croisé : taux de réussite (admis / évalués)")}</div>
        <div className="table-responsive"><table className="table table-sm table-bordered mb-0 align-middle text-center">
          <thead className="table-light"><tr><th className="text-start">{t("Tranche d'âge")}</th>{sexes.map((s) => <th key={s.cle}>{libelleSexe(s.cle)}</th>)}<th>{t("Ensemble")}</th>
            {sexes.some((s) => s.cle === "F") && sexes.some((s) => s.cle === "M") && <th>{t("Écart F − G")}</th>}</tr></thead>
          <tbody>{tranches.map((tr) => {
            const f = cellule(tr.cle, "F"), m = cellule(tr.cle, "M")
            return <tr key={tr.cle}><td className="text-start">{libelleTranche(tr)}</td>
              {sexes.map((s) => { const c = cellule(tr.cle, s.cle); return <td key={s.cle}>{!c || !c.inscrits ? "—" : c.masque ? <span className="text-muted small">{t("masqué")}</span>
                : <><strong>{pourcent(c.taux)}</strong><div className="small text-muted">{c.admis} / {c.valides}{c.non_admis ? ` · ${t("{v0} non admis", { v0: c.non_admis })}` : ""}</div></>}</td> })}
              <td>{tr.masque ? <span className="text-muted small">{t("masqué")}</span> : <><strong>{pourcent(tr.taux)}</strong><div className="small text-muted">{tr.admis} / {tr.valides}</div></>}</td>
              {sexes.some((s) => s.cle === "F") && sexes.some((s) => s.cle === "M") && <td className="small">{f?.taux != null && m?.taux != null ? delta(Math.round((f.taux - m.taux) * 100) / 100) : "—"}</td>}</tr>
          })}</tbody>
        </table></div></div>
      <div className="card mb-3"><div className="card-header fw-semibold">{t("Carte thermique des taux de réussite")}</div><div className="card-body">
        <table className="table table-sm table-bordered mb-2 text-center carte-thermique" style={{ maxWidth: 560 }}>
          <thead><tr><th className="text-start">{t("Tranche d'âge")}</th>{sexes.map((s) => <th key={s.cle}>{libelleSexe(s.cle)}</th>)}</tr></thead>
          <tbody>{tranches.map((tr) => <tr key={tr.cle}><th className="text-start fw-normal">{libelleTranche(tr)}</th>
            {sexes.map((s) => { const c = cellule(tr.cle, s.cle); const st = couleurTaux(c && !c.masque ? c.taux : null)
              return <td key={s.cle} style={st} title={c?.masque ? t("Masqué (petit effectif)") : c ? `${c.admis ?? "—"} / ${c.valides ?? "—"}` : ""}>{!c || !c.inscrits ? "—" : c.masque ? t("masqué") : pourcent(c.taux)}</td> })}</tr>)}</tbody>
        </table>
        <div className="d-flex align-items-center gap-2 small" aria-hidden="true">0 %{[0, 25, 50, 75, 100].map((p) => <span key={p} style={{ ...couleurTaux(p), width: 28, height: 12, display: "inline-block", borderRadius: 2 }} />)}100 %</div>
      </div></div>
      <div className="card mb-3"><div className="card-header fw-semibold">{t("Progression selon le croisement sexe × âge")}</div>
        <div className="table-responsive"><table className="table table-sm small mb-0"><thead className="table-light"><tr><th>{t("Groupe")}</th>{d.series.map((s) => <th key={s.periode} className="text-end">{libelleCourt(s.periode)}</th>)}</tr></thead>
          <tbody>{tranches.flatMap((tr) => sexes.map((s) => <tr key={`${tr.cle}-${s.cle}`}><td>{libelleTranche(tr)} · {libelleSexe(s.cle)}</td>
            {d.series.map((se) => { const c = cellule(tr.cle, s.cle, se); return <td key={se.periode} className="text-end">{!c || !c.inscrits ? "—" : c.masque ? t("masqué") : pourcent(c.taux)}</td> })}</tr>))}</tbody></table></div></div>
    </>)
}

function Departements({ d, vue }) {
  const cles = vue === "sexe" ? (d.vue?.sexes || []).map((g) => g.cle) : (d.vue?.tranches || []).filter((g) => g.inscrits > 0).map((g) => g.cle)
  const libelle = (k) => (vue === "sexe" ? libelleSexe(k) : libelleTranche(trouver(d.vue.tranches, k)))
  return (
    <div className="card mb-3"><div className="card-header fw-semibold">{t("Par département")}</div>
      <div className="table-responsive"><table className="table table-sm mb-0"><thead className="table-light"><tr><th>{t("Département")}</th>{cles.map((k) => <th key={k} className="text-end">{libelle(k)}</th>)}<th className="text-end">{t("Ensemble")}</th></tr></thead>
        <tbody>{d.departements.map((dep) => <tr key={dep.id}><td>{dep.nom}</td>
          {cles.map((k) => { const g = trouver(vue === "sexe" ? dep.sexes : dep.tranches, k); return <td key={k} className="text-end">{!g ? "—" : g.masque ? t("masqué") : pourcent(g.taux)}</td> })}
          <td className="text-end fw-semibold">{dep.total?.masque ? t("masqué") : pourcent(dep.total?.taux)}</td></tr>)}</tbody></table></div></div>)
}

function Annees({ d, vue }) {
  if (!d.annees || d.annees.length < 2) return null
  const groupes = vue === "age" ? (d.vue?.tranches || []).filter((g) => g.inscrits > 0).map((g) => [g.cle, libelleTranche(g), "tranches"])
    : (d.vue?.sexes || []).map((g) => [g.cle, libelleSexe(g.cle), "sexes"])
  return (
    <div className="card mb-3"><div className="card-header fw-semibold">{t("Comparaison des années scolaires ({v0})", { v0: libellePeriode(d.periode) })}</div>
      <div className="table-responsive"><table className="table table-sm small mb-0"><thead className="table-light"><tr><th>{t("Année")}</th>{groupes.map(([k, l]) => <th key={k} className="text-end">{l}</th>)}<th className="text-end">{t("Ensemble")}</th><th className="text-end">{t("Évalués")}</th></tr></thead>
        <tbody>{d.annees.map((a) => <tr key={a.exercice}><td>{a.exercice} <span className="text-muted">({t("âge au {v0}", { v0: (a.dates_reference || [a.date_reference]).filter(Boolean).map(date).join(", ") || "—" })})</span></td>
          {groupes.map(([k, , champ]) => { const g = trouver(a[champ], k); return <td key={k} className="text-end">{!g || !g.inscrits ? "—" : g.masque ? t("masqué") : pourcent(g.taux)}</td> })}
          <td className="text-end">{a.total?.masque ? t("masqué") : pourcent(a.total?.taux)}</td><td className="text-end">{nombreOuMasque(a.total, "valides")}</td></tr>)}</tbody></table></div>
      <p className="small text-muted m-2">{t("Comparaison possible seulement si les tranches d'âge et les règles de l'établissement sont restées les mêmes ; aucune donnée n'est reconstituée pour les années sans résultats.")}</p>
    </div>)
}

function Qualite({ q }) {
  if (!q) return null
  const alerte = q.donnees_incompletes > 0
  return (
    <div className={`card mb-3 ${alerte ? "border-warning" : ""}`}><div className="card-header fw-semibold">{t("Qualité des données")}</div><div className="card-body small">
      <div className="row g-2">{lignesQualite(q).map(([l, n]) => <div className="col-6 col-md-4 col-xl" key={l}><div className="text-muted">{l}</div><strong>{n}</strong></div>)}</div>
      {alerte && <p className="mb-0 mt-2">{t("Les élèves sans sexe ou sans date de naissance valable sont comptés à part (jamais classés au hasard). Complétez leur fiche dans la rubrique Élèves pour des statistiques exactes.")}</p>}
    </div></div>)
}

function Reglages({ d, delegation, recharger }) {
  const r = d.reglages || {}
  const modifiable = delegation ? r.modifiable : true
  const [bornes, setBornes] = useState((r.tranches_age || []).join(", "))
  const [seuil, setSeuil] = useState(r.seuil_confidentialite ?? 5)
  const [dateRef, setDateRef] = useState(r.date_reference_reglee ? r.date_reference : "")
  const [msg, setMsg] = useState({})
  const lues = lireBornes(bornes)
  async function enregistrer() {
    setMsg({})
    try {
      if (!lues) throw new Error(t("Tranches d'âge invalides : de 1 à 12 bornes différentes, chacune entre 4 et 30 ans."))
      await rpc(delegation ? "res_demo_regler_delegation" : "res_demo_regler", { p_tranches_age: lues, p_seuil_confidentialite: Number(seuil) })
      if (!delegation && r.date_reference_modifiable) await rpc("res_demo_date_reference", { p_exercice: d.exercice.id, p_date: dateRef || null })
      setMsg({ ok: t("Réglages enregistrés.") }); recharger()
    } catch (e) { setMsg({ erreur: e.message }) }
  }
  return (
    <details className="card mb-3 no-print"><summary className="card-header fw-semibold" style={{ cursor: "pointer" }}>{t("Réglages : tranches d'âge, confidentialité, date de référence")}</summary>
      <div className="card-body small">
        <Alerte>{msg.erreur}</Alerte><Alerte type="success">{msg.ok}</Alerte>
        <div className="row g-3">
          <div className="col-md-5"><label className="form-label" htmlFor="sa-bornes">{t("Âges de début de tranche (séparés par des virgules)")}</label>
            <input id="sa-bornes" className="form-control form-control-sm" value={bornes} disabled={!modifiable} onChange={(e) => setBornes(e.target.value)} />
            <div className="form-text">{lues ? t("Tranches : {v0}.", { v0: tranchesDeBornes(lues).map(libelleTranche).join(" ; ") }) : t("Saisie invalide.")}
              {" "}{t("Choix de présentation, sans valeur réglementaire.")}</div></div>
          <div className="col-md-3"><label className="form-label" htmlFor="sa-seuil">{t("Seuil de confidentialité (élèves évalués)")}</label>
            <input id="sa-seuil" type="number" min={3} max={30} className="form-control form-control-sm" value={seuil} disabled={!modifiable} onChange={(e) => setSeuil(e.target.value)} /></div>
          {!delegation && <div className="col-md-4"><label className="form-label" htmlFor="sa-date">{t("Date de référence de l'âge ({v0})", { v0: d.exercice.libelle })}</label>
            <input id="sa-date" type="date" className="form-control form-control-sm" value={dateRef} disabled={!r.date_reference_modifiable} onChange={(e) => setDateRef(e.target.value)} />
            <div className="form-text">{r.date_reference_modifiable
              ? t("Vide : 1er janvier de la seconde année ({v0}). Même date pour T1, T2, T3 et l'année ; réglez de préférence la date officielle de début de l'année scolaire.", { v0: date(`${d.exercice.libelle.split("-")[1]}-01-01`) })
              : t("Figée : des résultats officiels de cette année existent déjà (âge actuellement calculé au {v0}).", { v0: date(r.date_reference) })}</div></div>}
        </div>
        {modifiable ? <button type="button" className="btn btn-sm btn-primary mt-3" onClick={enregistrer}>{t("Enregistrer")}</button>
          : <p className="text-muted mt-2 mb-0">{t("Réglages modifiables par le titulaire de la délégation.")}</p>}
      </div>
    </details>)
}
