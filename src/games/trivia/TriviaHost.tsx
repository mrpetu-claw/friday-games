import { CheckCircle2, Clock, Eye, Play } from 'lucide-react'
import { useEffect, useState } from 'react'
import { getPublicState, type HostApi } from '../../lib/api'
import type { HostState, HostTriviaState, TriviaPublic } from '../../lib/types'
import { LETTERS } from './TriviaPlay'
import { useCountdown } from './useCountdown'

type Act = (fn: () => Promise<unknown>) => Promise<void>

const TIMES = [8, 12, 20]
const SECONDS_KEY = 'friday-games:trivia-seconds'

// Host console for Trivia Battle (page pattern: Detail, inside the host page).
// The host sees the answer and who has answered; players never do until Reveal.
export function TriviaHost({
  code,
  state,
  api,
  act,
  busy,
}: {
  code: string
  state: HostState
  api: HostApi
  act: Act
  busy: boolean
}) {
  const [trivia, setTrivia] = useState<TriviaPublic | null>(null)
  const [hostView, setHostView] = useState<HostTriviaState | null>(null)
  const [category, setCategory] = useState<string | null>(null)
  const [seconds, setSeconds] = useState<number>(() => {
    try {
      const v = Number(localStorage.getItem(SECONDS_KEY))
      return TIMES.includes(v) ? v : 12
    } catch {
      return 12
    }
  })
  const pickSeconds = (v: number) => {
    setSeconds(v)
    try {
      localStorage.setItem(SECONDS_KEY, String(v))
    } catch {
      /* storage unavailable: keep it for this page only */
    }
  }
  const version = state.session.version

  useEffect(() => {
    let cancelled = false
    Promise.all([getPublicState(code), api.triviaState()])
      .then(([pub, hs]) => {
        if (cancelled) return
        setTrivia(pub.trivia ?? null)
        setHostView(hs)
      })
      .catch(() => undefined)
    return () => {
      cancelled = true
    }
  }, [code, version]) // eslint-disable-line react-hooks/exhaustive-deps

  const open = trivia?.status === 'open'
  const left = useCountdown(state.session, open ? trivia!.closes_at : null)
  const timeUp = open && left !== null && left <= 0
  const everyone = open && trivia!.eligible > 0 && trivia!.answered >= trivia!.eligible
  const players = state.board.players.filter((p) => p.role === 'player').length
  const remaining = (hostView?.categories ?? []).reduce((a, c) => a + c.left, 0)
  const picked = hostView?.categories.find((c) => c.name === category)

  return (
    <section className="sheet trivia-host" aria-labelledby="trivia-host-title">
      {open && trivia ? (
        <>
          <div className="quiz-head">
            <p className="meta">
              <span>Question {trivia.seq}</span>
              <span>{trivia.category}</span>
              <span className={`diff diff-${trivia.difficulty.toLowerCase()}`}>{trivia.difficulty}</span>
            </p>
            {left !== null && (
              <span className={`quiz-clock ${left <= 5000 ? 'is-low' : ''}`} role="timer">
                <Clock size={18} aria-hidden="true" /> {timeUp ? 'Time’s up' : `${Math.ceil(left / 1000)} s`}
              </span>
            )}
          </div>
          <h2 id="trivia-host-title" className="trivia-host-q">
            {trivia.question}
          </h2>
          <ol className="host-options">
            {trivia.options.map((o, i) => (
              <li key={i} className={hostView?.correct === i ? 'is-answer' : ''}>
                <span className="quiz-letter" aria-hidden="true">
                  {LETTERS[i]}
                </span>
                <span>{o}</span>
                {hostView?.correct === i && (
                  <span className="quiz-tag">
                    <CheckCircle2 size={16} aria-hidden="true" /> Answer
                  </span>
                )}
              </li>
            ))}
          </ol>
          <p className="muted">
            <strong>
              {trivia.answered} of {trivia.eligible}
            </strong>{' '}
            answered
            {hostView && hostView.answered.length > 0 && `: ${hostView.answered.map((a) => a.name).join(', ')}`}
          </p>
          <div className="trivia-actions">
            <button
              className={`btn ${timeUp || everyone ? 'btn-primary' : ''}`}
              disabled={busy}
              onClick={() => act(api.triviaReveal)}
            >
              <Eye size={18} aria-hidden="true" /> Reveal answer
            </button>
            <span className="muted small">
              {everyone ? 'Everyone has answered.' : timeUp ? 'Time’s up. Reveal to score the round.' : 'You can reveal early at any time.'}
            </span>
          </div>
        </>
      ) : (
        <>
          <h2 id="trivia-host-title">{trivia ? 'Next question' : 'Start the quiz'}</h2>
          {trivia && trivia.correct !== null && (
            <p className="trivia-last">
              Last answer: <strong>{LETTERS[trivia.correct]}: {trivia.options[trivia.correct]}</strong>.{' '}
              {trivia.fastest ? `Fastest: ${trivia.fastest.name} in ${trivia.fastest.seconds} s.` : 'Nobody got it.'}
            </p>
          )}
          {!trivia && (
            <p className="muted">
              Correct answers score 10 points straight away, falling to 2 at the buzzer, so looking answers up doesn’t pay. Scores update
              when you reveal the answer.
            </p>
          )}
          <fieldset className="category-pick">
            <legend>Category</legend>
            <div className="chip-row">
              <label className={`chip ${category === null ? "chip-on" : ""}`}>
                <input type="radio" name="cat" checked={category === null} onChange={() => setCategory(null)} />
                Any category <span className="muted small">{remaining} left</span>
              </label>
              {(hostView?.categories ?? []).map((c) => (
                <label key={c.name} className={`chip ${category === c.name ? 'chip-on' : ''} ${c.left === 0 ? 'is-empty' : ''}`}>
                  <input
                    type="radio"
                    name="cat"
                    checked={category === c.name}
                    disabled={c.left === 0}
                    onChange={() => setCategory(c.name)}
                  />
                  {c.name} <span className="muted small">{c.left} left</span>
                </label>
              ))}
            </div>
          </fieldset>
          <fieldset className="category-pick">
            <legend>Time per question</legend>
            <div className="chip-row">
              {TIMES.map((t) => (
                <label key={t} className={`chip ${seconds === t ? 'chip-on' : ''}`}>
                  <input type="radio" name="secs" checked={seconds === t} onChange={() => pickSeconds(t)} />
                  {t} seconds{t === 12 && <span className="muted small">recommended</span>}
                </label>
              ))}
            </div>
          </fieldset>
          <div className="trivia-actions">
            <button
              className="btn btn-primary"
              disabled={busy || remaining === 0 || (picked !== undefined && picked.left === 0)}
              onClick={() => act(() => api.triviaNext(category, seconds))}
            >
              <Play size={18} aria-hidden="true" /> {trivia ? 'Next question' : 'Open the first question'}
            </button>
            {players === 0 && <span className="muted small">Nobody has joined yet. Share the code first.</span>}
            {remaining === 0 && <span className="muted small">You’ve played every question. End the game to see the results.</span>}
          </div>
          {!trivia && <p className="muted small">The 60-minute clock starts with the first question.</p>}
        </>
      )}
    </section>
  )
}
