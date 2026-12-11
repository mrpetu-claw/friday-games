import { useEffect, useMemo, useState } from 'react'
import { clockOffset } from '../../lib/game'
import type { SessionInfo } from '../../lib/types'

/** Milliseconds left until `until` (server time), ticking 4 times a second; null without a deadline. */
export function useCountdown(session: SessionInfo, until: string | null): number | null {
  const offset = useMemo(() => clockOffset(session), [session.server_now]) // eslint-disable-line react-hooks/exhaustive-deps
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    if (!until) return
    const t = window.setInterval(() => setNow(Date.now()), 250)
    return () => window.clearInterval(t)
  }, [until])
  if (!until) return null
  return Math.max(0, new Date(until).getTime() - (now + offset))
}
