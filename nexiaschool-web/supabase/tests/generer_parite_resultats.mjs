// Génère scenario_resultats_parite.sql : des classes aléatoires (graine fixe) dont les moyennes attendues sont calculées par
// src/lib/calculs.js (les règles des bulletins), puis comparées à celles du moteur SQL (_res_moyennes, res_classes).
// Usage : node supabase/tests/generer_parite_resultats.mjs   (régénérer après toute modification des règles de calcul)
import { writeFileSync } from "node:fs"
import { calculerResultats, notePeriode } from "../../src/lib/calculs.js"

let graine = 20260605
const alea = () => { graine = (graine + 0x6d2b79f5) | 0; let t = graine; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296 }
const entier = (a, b) => a + Math.floor(alea() * (b - a + 1))

const sequences = [1, 2, 3, 4, 5, 6].map((n) => ({ id: `s${n}`, numero: n, trimestre: Math.ceil(n / 2) }))
const PERIODES = { t1: { type: "trimestre", trimestre: 1 }, t2: { type: "trimestre", trimestre: 2 }, t3: { type: "trimestre", trimestre: 3 }, a: { type: "annee" } }
const MATIERES = ["M01", "M02", "M03", "M04", "M05", "M06", "M07", "M08"]

const classes = [], notes = [], attendus = [], stats = []
for (let c = 1; c <= 6; c++) {
  const libelle = `PAR ${c}`
  const atts = MATIERES.slice(0, entier(3, MATIERES.length)).map((m) => ({ id: m, matiere: m, coefficient: entier(1, 6), groupe: 1 }))
  const coefMin = entier(0, 12)
  const eleves = Array.from({ length: entier(5, 14) }, (_, k) => ({ inscriptionId: `P${c}E${String(k + 1).padStart(2, "0")}`, sexe: alea() < 0.5 ? "F" : "M" }))
  const presence = alea() * 0.6 + 0.35                       // part de notes saisies dans la classe
  const brutes = new Map()                                    // `${eleve}|${matiere}` -> Map(séquence -> note)
  for (const e of eleves) for (const a of atts) {
    const m = new Map()
    for (const s of sequences) if (alea() < presence) {
      const v = alea() < 0.3 ? entier(0, 80) / 4 : entier(0, 2000) / 100   // quarts de point et centièmes quelconques
      m.set(s.id, v); notes.push([e.inscriptionId, a.matiere, s.numero, v])
    }
    brutes.set(`${e.inscriptionId}|${a.id}`, m)
  }
  classes.push({ libelle, coefMin, atts, eleves })
  for (const [code, periode] of Object.entries(PERIODES)) {
    const np = new Map()
    for (const [cle, m] of brutes) { const v = notePeriode(periode, m, sequences); if (v !== null) np.set(cle, v) }
    const { resultats, stats: st } = calculerResultats(eleves.map((e) => ({ inscriptionId: e.inscriptionId, eleve: e })), atts, np, coefMin)
    for (const r of resultats) {
      const moy = r.moyenne ?? r.moyenneNonClassee
      attendus.push([r.inscriptionId, code, moy === null ? "null" : moy.toFixed(2), r.totalCoef, r.moyenne !== null])
    }
    stats.push([libelle, code, st.classes, st.reussis])
  }
}

const q = (s) => `'${s}'`
const sql = `-- GÉNÉRÉ par generer_parite_resultats.mjs — ne pas modifier à la main.
-- Parité moteur SQL (0066) ↔ règles de l'application (src/lib/calculs.js) sur ${classes.length} classes aléatoires, ${notes.length} notes.
reset role;
insert into public.etablissements (nom, nom_normalise, code_hash) values ('Collège Parité Résultats', 'collegepariteresultats', 'x') returning id as pe \\gset
insert into public.fonctions_etablissement (etablissement_id, fonction, active) values (:'pe', 'plafonds', true);
update public.etablissements set offre = 'premium', offre_expire_le = null where id = :'pe';
insert into public.exercices (etablissement_id, libelle, actif) values (:'pe', '2031-2032', true) returning id as px \\gset
insert into public.matieres (etablissement_id, code, libelle) select :'pe', m, m from unnest(array[${MATIERES.map(q).join(", ")}]) m;
insert into public.classes (etablissement_id, libelle, niveau, coef_min) values
${classes.map((c) => `  (:'pe', ${q(c.libelle)}, '5e', ${c.coefMin})`).join(",\n")};
insert into public.attributions (etablissement_id, exercice_id, classe_id, matiere_id, coefficient)
select :'pe', :'px', c.id, m.id, v.coef from (values
${classes.flatMap((c) => c.atts.map((a) => `  (${q(c.libelle)}, ${q(a.matiere)}, ${a.coefficient})`)).join(",\n")}
) v(classe, matiere, coef) join public.classes c on c.etablissement_id = :'pe' and c.libelle = v.classe join public.matieres m on m.etablissement_id = :'pe' and m.code = v.matiere;
insert into public.eleves (etablissement_id, matricule, nom, sexe) values
${classes.flatMap((c) => c.eleves.map((e) => `  (:'pe', ${q(e.inscriptionId)}, 'Parité', ${q(e.sexe)})`)).join(",\n")};
insert into public.inscriptions (etablissement_id, exercice_id, classe_id, eleve_id)
select :'pe', :'px', c.id, e.id from public.eleves e join public.classes c on c.etablissement_id = :'pe' and c.libelle = 'PAR ' || substr(e.matricule, 2, 1)
 where e.etablissement_id = :'pe';
insert into public.notes (etablissement_id, inscription_id, attribution_id, sequence_id, valeur)
select :'pe', i.id, a.id, s.id, v.valeur from (values
${notes.map(([e, m, s, v]) => `  (${q(e)}, ${q(m)}, ${s}, ${v})`).join(",\n")}
) v(matricule, matiere, seq, valeur)
  join public.eleves e on e.etablissement_id = :'pe' and e.matricule = v.matricule join public.inscriptions i on i.eleve_id = e.id
  join public.matieres m on m.etablissement_id = :'pe' and m.code = v.matiere join public.attributions a on a.classe_id = i.classe_id and a.matiere_id = m.id
  join public.sequences s on s.exercice_id = :'px' and s.numero = v.seq;
create temp table parite_attendus (matricule text, periode text, moyenne numeric, coef int, classe boolean);
insert into parite_attendus values
${attendus.map(([e, p, m, c, cl]) => `  (${q(e)}, ${q(p)}, ${m}, ${c}, ${cl})`).join(",\n")};
create temp table parite_stats (classe text, periode text, valides int, admis int);
insert into parite_stats values
${stats.map(([c, p, v, r]) => `  (${q(c)}, ${q(p)}, ${v}, ${r})`).join(",\n")};
select public._res_rafraichir(:'pe') \\gset
create temp table parite_ecarts as
select a.matricule, a.periode, a.moyenne attendu, m.moyenne obtenu, a.coef, m.coef coef_sql, a.classe, m.classe classe_sql
  from parite_attendus a join public.eleves e on e.etablissement_id = :'pe' and e.matricule = a.matricule join public.inscriptions i on i.eleve_id = e.id
  left join lateral (select * from public._res_moyennes(i.classe_id, :'px') x where x.inscription_id = i.id and x.periode = a.periode) m on true
 where a.moyenne is distinct from m.moyenne or a.coef <> m.coef or a.classe is distinct from coalesce(m.classe, false);
select pg_temp.verifier((select count(*) from parite_ecarts) = 0 and (select count(*) from parite_attendus) = ${attendus.length},
  'parité : ${attendus.length} moyennes (élève × période) identiques à celles de l''application (pondération, arrondis, non classés)');
select pg_temp.verifier(not exists (select 1 from parite_stats s join public.classes c on c.etablissement_id = :'pe' and c.libelle = s.classe
    left join public.res_classes r on r.classe_id = c.id and r.periode = s.periode
   where (s.valides, s.admis) is distinct from (coalesce(r.valides, 0), coalesce(r.admis, 0))),
  'parité : élèves classés et admis par classe et par période identiques aux statistiques de l''application');
drop table parite_attendus, parite_stats, parite_ecarts;
`
writeFileSync(new URL("./scenario_resultats_parite.sql", import.meta.url), sql)
console.log(`${classes.length} classes, ${notes.length} notes, ${attendus.length} moyennes attendues`)
