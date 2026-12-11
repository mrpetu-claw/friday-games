import { useEffect, useState } from 'react'
import { getMysteryImage } from '../lib/api'
import { assetUrl } from '../lib/router'

// Pictures uploaded in the Story Editor live in the database ("db:<id>:<version>");
// the original ones ship with the site. Loaded images are cached per version.
// A bundled drawn placeholder (mysteries/ms-XXX.svg) is upgraded to its painted
// version (ms-XXX.webp) when one has been added to the site, without a DB change.
const cache = new Map<string, string>()

export function MysteryImage({ path, className }: { path: string; className?: string }) {
  const [src, setSrc] = useState<string | null>(() => resolveSync(path))

  useEffect(() => {
    const sync = resolveSync(path)
    if (sync !== null) {
      setSrc(sync)
      return
    }
    let cancelled = false
    const id = path.split(':')[1]
    getMysteryImage(id)
      .then((img) => {
        if (!img || cancelled) return
        const url = `data:${img.mime};base64,${img.data.replace(/\s/g, '')}`
        cache.set(path, url)
        setSrc(url)
      })
      .catch(() => undefined)
    return () => {
      cancelled = true
    }
  }, [path])

  const [painted, setPainted] = useState(true)
  useEffect(() => setPainted(true), [path])

  if (!src) return <div className={`${className ?? ''} img-placeholder`} aria-hidden="true" />
  const upgrade = painted && PLACEHOLDER.test(src) ? src.replace(PLACEHOLDER, '.webp') : null
  return upgrade ? (
    <img src={upgrade} alt="" className={className} onError={() => setPainted(false)} />
  ) : (
    <img src={src} alt="" className={className} />
  )
}

const PLACEHOLDER = /(?<=mysteries\/ms-\d+)\.svg$/

function resolveSync(path: string): string | null {
  if (!path) return ''
  if (!path.startsWith('db:')) return assetUrl(path)
  return cache.get(path) ?? null
}
