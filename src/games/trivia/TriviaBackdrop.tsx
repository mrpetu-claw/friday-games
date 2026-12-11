import {
  BookOpen,
  Cpu,
  FlaskConical,
  Gift,
  Globe2,
  Landmark,
  Leaf,
  type LucideIcon,
  Palette,
  Rocket,
  Trophy,
  Utensils,
  Sparkles,
} from 'lucide-react'
import { useEffect, useState } from 'react'

// Each trivia category has its own atmosphere behind the question: a drawn
// motif in CSS (see "Trivia backdrops" in index.css). If a painted picture is
// added at public/trivia/<slug>.webp it replaces the drawn motif automatically.

export interface TriviaTheme {
  slug: string
  icon: LucideIcon
}

const THEMES: Record<string, TriviaTheme> = {
  Christmas: { slug: 'christmas', icon: Gift },
  Space: { slug: 'space', icon: Rocket },
  Geography: { slug: 'geography', icon: Globe2 },
  Science: { slug: 'science', icon: FlaskConical },
  'Nature & animals': { slug: 'nature', icon: Leaf },
  History: { slug: 'history', icon: Landmark },
  'Food & drink': { slug: 'food', icon: Utensils },
  Sport: { slug: 'sport', icon: Trophy },
  'Words & language': { slug: 'words', icon: BookOpen },
  Technology: { slug: 'technology', icon: Cpu },
  'Arts & culture': { slug: 'arts', icon: Palette },
}
const GENERAL: TriviaTheme = { slug: 'general', icon: Sparkles }

export const themeFor = (category: string | undefined): TriviaTheme => (category && THEMES[category]) || GENERAL

// Painted pictures that exist (or not), checked once per slug
const painted = new Map<string, boolean>()

export function TriviaBackdrop({ category }: { category: string }) {
  const theme = themeFor(category)
  const url = `${import.meta.env.BASE_URL}trivia/${theme.slug}.webp`
  const [hasPicture, setHasPicture] = useState(() => painted.get(theme.slug) === true)

  useEffect(() => {
    const known = painted.get(theme.slug)
    if (known !== undefined) return setHasPicture(known)
    const img = new Image()
    img.onload = () => {
      painted.set(theme.slug, true)
      setHasPicture(true)
    }
    img.onerror = () => {
      painted.set(theme.slug, false)
      setHasPicture(false)
    }
    img.src = url
  }, [theme.slug, url])

  // The page background must be see-through while a backdrop is shown
  useEffect(() => {
    document.body.classList.add('has-trivia-backdrop')
    return () => document.body.classList.remove('has-trivia-backdrop')
  }, [])

  return (
    <div className={`trivia-backdrop theme-${theme.slug} ${hasPicture ? 'has-picture' : ''}`} aria-hidden="true">
      {hasPicture && <img className="trivia-backdrop-art" src={url} alt="" />}
      <div className="trivia-backdrop-motif" />
      <div className="trivia-backdrop-scrim" />
    </div>
  )
}
