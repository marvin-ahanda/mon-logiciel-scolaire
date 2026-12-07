// Carrousel « coverflow » : cartes carrées inclinées en 3D autour de la carte centrale, glisser, flèches du clavier, boutons.
// Adapté du composant coverflow-carousel (React + Tailwind + TypeScript) au projet (React + JavaScript + CSS) : mêmes réglages,
// styles dans coverflow-carousel.css (classes cf-*), libellés traduits, pagination par groupe facultative (slide.group),
// mouvement réduit respecté. Le rendu est peint directement dans le DOM pendant l'animation, sans re-rendu React.
import * as React from "react"
import { ChevronLeft, ChevronRight } from "lucide-react"
import { cn } from "@/lib/utils.js"
import { t } from "@/i18n.jsx"
import "./coverflow-carousel.css"

const useIsoLayoutEffect = typeof window !== "undefined" ? React.useLayoutEffect : React.useEffect
const mouvementReduit = () => typeof window !== "undefined" && window.matchMedia?.("(prefers-reduced-motion: reduce)").matches

/**
 * slides : [{ src, alt, title?, subtitle?, meta?: [{ label, value }], group? }]
 * Si des slides portent `group`, la pagination affiche un bouton par groupe (libellé = group) au lieu d'un point par slide.
 */
export function CoverflowCarousel({
  slides, rotate = 44, depth = 0.6, perspective = 3, falloff = 0.56, fade = 0.1,
  cardWidth = "clamp(148px, 22vw, 260px)", gap = 0.05, loop = true,
  showCaption = false, showPagination = false, showNavigation = false,
  label = "Carrousel", className, cardClassName,
}) {
  const count = slides.length
  const frameRef = React.useRef(null)
  const cardRefs = React.useRef([])
  const posRef = React.useRef(0)          // indice fractionnaire de la carte au centre : seule source de vérité
  const targetRef = React.useRef(0)       // destination de l'animation en cours
  const widthRef = React.useRef(0)
  const rafRef = React.useRef(null)
  const dragRef = React.useRef(null)
  const [selected, setSelected] = React.useState(0)

  const indexAt = React.useCallback((pos) => ((Math.round(pos) % count) + count) % count, [count])

  const paint = React.useCallback(() => {
    const width = widthRef.current
    if (!width) return
    const pitch = width * (1 + gap), pos = posRef.current
    cardRefs.current.forEach((card, index) => {
      if (!card) return
      // distance repliée sur le plus court chemin autour de l'anneau : c'est toute la boucle, sans cloner de cartes
      let offset = index - pos
      if (loop) { offset = ((offset % count) + count) % count; if (offset > count / 2) offset -= count }
      const distance = Math.abs(offset)
      const ramp = Math.pow(distance, falloff)
      const tilt = Math.min(rotate * ramp, 82) * Math.sign(offset)
      card.style.transform = `translateX(calc(-50% + ${offset * pitch}px)) translateZ(${-depth * width * ramp}px) rotateY(${-tilt}deg)`
      const edge = loop ? Math.min(1, Math.max(0, count / 2 - distance)) : 1
      card.style.opacity = String(Math.max(0, 1 - fade * distance) * edge)
      card.style.zIndex = String(100 - Math.round(distance))
      card.setAttribute("aria-hidden", String(Math.round(distance) !== 0))
    })
  }, [count, depth, fade, falloff, gap, loop, rotate])

  const settle = React.useCallback((target) => {
    if (rafRef.current !== null) cancelAnimationFrame(rafRef.current)
    targetRef.current = target
    setSelected(indexAt(target))
    if (mouvementReduit()) { posRef.current = target; paint(); rafRef.current = null; return }
    const step = () => {
      const remaining = target - posRef.current
      if (Math.abs(remaining) < 0.0004) { posRef.current = target; paint(); rafRef.current = null; return }
      posRef.current += remaining * 0.16        // amorti exponentiel, sans rebond
      paint()
      rafRef.current = requestAnimationFrame(step)
    }
    rafRef.current = requestAnimationFrame(step)
  }, [indexAt, paint])

  const clamp = React.useCallback((pos) => (loop ? pos : Math.max(0, Math.min(count - 1, pos))), [count, loop])
  const goTo = React.useCallback((index) => {
    const target = loop ? index + Math.round((targetRef.current - index) / count) * count : index
    settle(clamp(target))
  }, [clamp, count, loop, settle])
  const nudge = React.useCallback((by) => settle(clamp(Math.round(targetRef.current) + by)), [clamp, settle])

  const onPointerDown = (event) => {
    if (rafRef.current !== null) { cancelAnimationFrame(rafRef.current); rafRef.current = null }
    event.currentTarget.setPointerCapture(event.pointerId)
    targetRef.current = posRef.current
    dragRef.current = { id: event.pointerId, x: event.clientX, pos: posRef.current, v: 0, t: performance.now() }
  }
  const onPointerMove = (event) => {
    const drag = dragRef.current
    if (!drag || drag.id !== event.pointerId) return
    const pitch = widthRef.current * (1 + gap)
    if (!pitch) return
    const now = performance.now(), previous = posRef.current
    posRef.current = clamp(drag.pos - (event.clientX - drag.x) / pitch)
    drag.v = ((posRef.current - previous) / Math.max(now - drag.t, 1)) * 1000
    drag.t = now
    const index = indexAt(posRef.current)
    if (index !== selected) setSelected(index)
    paint()
  }
  const endDrag = (event) => {
    const drag = dragRef.current
    if (!drag || drag.id !== event.pointerId) return
    dragRef.current = null
    const carried = Math.max(-2, Math.min(2, drag.v * 0.18))   // un lancer porte, jamais plus de deux cartes
    settle(clamp(Math.round(posRef.current + carried)))
  }

  useIsoLayoutEffect(() => {
    const frame = frameRef.current
    if (!frame) return
    const measure = () => { const card = cardRefs.current[0]; if (!card) return; widthRef.current = card.offsetWidth; paint() }
    measure()
    const observer = new ResizeObserver(measure)
    observer.observe(frame)
    return () => observer.disconnect()
  }, [paint])
  React.useEffect(() => () => { if (rafRef.current !== null) cancelAnimationFrame(rafRef.current) }, [])

  const active = slides[selected]
  const groupes = [...new Set(slides.map((s) => s.group).filter(Boolean))]

  return (
    <div className={cn("cf", className)} style={{ "--cf-card": cardWidth }} role="region" aria-roledescription={t("carrousel")} aria-label={label}>
      <div className="cf-scene">
        <div ref={frameRef} tabIndex={0} className="cf-cadre"
             onPointerDown={onPointerDown} onPointerMove={onPointerMove} onPointerUp={endDrag} onPointerCancel={endDrag}
             onKeyDown={(event) => {
               if (event.key === "ArrowLeft") { event.preventDefault(); nudge(-1) }
               else if (event.key === "ArrowRight") { event.preventDefault(); nudge(1) }
             }}
             style={{ perspective: `calc(var(--cf-card) * ${perspective})`, touchAction: "pan-y" }}>
          <div className="cf-piste" style={{ height: "var(--cf-card)", transformStyle: "preserve-3d" }}>
            {slides.map((slide, index) => (
              <div key={index} ref={(node) => { cardRefs.current[index] = node }} role="group" aria-roledescription={t("diapositive")}
                   aria-label={t("{v0} sur {v1}", { v0: index + 1, v1: count })} className={cn("cf-carte", cardClassName)}
                   style={{ width: "var(--cf-card)", opacity: index === 0 ? 1 : 0 /* avant la première mesure (pré-rendu) */ }}>
                <img src={slide.src} alt={slide.alt} draggable={false} loading="lazy" decoding="async" width="640" height="640" />
              </div>))}
          </div>
        </div>
        {showNavigation && (<>
          <button type="button" aria-label={t("Diapositive précédente")} onClick={() => nudge(-1)} className="cf-fleche cf-fleche-g"><ChevronLeft aria-hidden="true" /></button>
          <button type="button" aria-label={t("Diapositive suivante")} onClick={() => nudge(1)} className="cf-fleche cf-fleche-d"><ChevronRight aria-hidden="true" /></button>
        </>)}
      </div>

      {showCaption && active?.title && (
        <div key={active.title} className="cf-legende" aria-live="polite">
          <p className="cf-legende-titre">{active.title}</p>
          {active.subtitle && <p className="cf-legende-sous">{active.subtitle}</p>}
          {active.meta?.length > 0 && (
            <dl className="cf-meta">{active.meta.map((row) => <div key={row.label}><dt>{row.label}</dt><dd>{row.value}</dd></div>)}</dl>)}
        </div>)}

      {showPagination && (groupes.length ? (
        <div className="cf-groupes">
          {groupes.map((g, i) => (
            <button key={g} type="button" aria-current={active?.group === g} onClick={() => goTo(slides.findIndex((s) => s.group === g))}
                    aria-label={g} className={cn("cf-groupe", active?.group === g && "actif")}><span className="cf-groupe-num" aria-hidden="true">{i + 1}</span><span aria-hidden="true">{g}</span></button>))}
        </div>
      ) : (
        <div className="cf-points">
          {slides.map((_, index) => (
            <button key={index} type="button" aria-label={t("Aller à la diapositive {v0}", { v0: index + 1 })} aria-current={index === selected}
                    onClick={() => goTo(index)} className={cn("cf-point", index === selected && "actif")} />))}
        </div>))}
    </div>
  )
}
