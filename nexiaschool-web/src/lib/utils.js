/** Assemble des noms de classes CSS en ignorant les valeurs vides (équivalent minimal de `cn` des composants « ui »). */
export const cn = (...classes) => classes.flat().filter(Boolean).join(" ")
