import { ArrowLeftRight, Coffee, Search, Zap } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'

export const GAME_NAMES: Record<string, string> = {
  mystery_stories: 'Mystery Stories',
  trivia_battle: 'Trivia Battle',
  waiting_room: 'Waiting room',
}

/** Host header button: change to another game or back to the waiting room. Scores reset. */
export function ChangeGameButton({
  current,
  code,
  disabled,
  onPick,
}: {
  current: string
  code: string
  disabled?: boolean
  onPick: (game: string) => void
}) {
  const [open, setOpen] = useState(false)
  const dialogRef = useRef<HTMLDialogElement>(null)
  const triggerRef = useRef<HTMLButtonElement>(null)
  const cancelRef = useRef<HTMLButtonElement>(null)

  useEffect(() => {
    const d = dialogRef.current
    if (!d) return
    if (open && !d.open) {
      d.showModal()
      cancelRef.current?.focus()
    }
    if (!open && d.open) d.close()
  }, [open])

  const close = () => {
    setOpen(false)
    triggerRef.current?.focus()
  }
  const options = (['mystery_stories', 'trivia_battle', 'waiting_room'] as const).filter((g) => g !== current)

  return (
    <>
      <button ref={triggerRef} type="button" className="btn" disabled={disabled} onClick={() => setOpen(true)}>
        <ArrowLeftRight size={18} aria-hidden="true" /> Change game
      </button>
      <dialog
        ref={dialogRef}
        className="confirm-dialog"
        aria-labelledby="change-game-title"
        onCancel={(e) => {
          e.preventDefault()
          close()
        }}
        onClick={(e) => {
          if (e.target === dialogRef.current) close()
        }}
      >
        <h2 id="change-game-title">Change game</h2>
        <p>
          Everyone stays in game {code} with the same names, and the clock keeps running. Scores go back to 0 and the current{' '}
          {current === 'trivia_battle' ? 'question' : 'mystery'} closes.
        </p>
        <div className="change-game-options">
          {options.map((g) => (
            <button
              key={g}
              type="button"
              className={g === 'waiting_room' ? 'btn' : 'btn btn-primary'}
              onClick={() => {
                close()
                onPick(g)
              }}
            >
              {g === 'waiting_room' ? 'Back to the waiting room' : `Switch to ${GAME_NAMES[g]}`}
            </button>
          ))}
        </div>
        <div className="confirm-actions">
          <button ref={cancelRef} type="button" className="btn" onClick={close}>
            Cancel
          </button>
        </div>
      </dialog>
    </>
  )
}

/** Host panel in the waiting room: start one of the games. */
export function GamePicker({ onPick, busy, players }: { onPick: (game: string) => void; busy: boolean; players: number }) {
  return (
    <section className="sheet game-picker" aria-labelledby="picker-title">
      <h2 id="picker-title">
        <Coffee size={22} aria-hidden="true" /> Everyone is in the waiting room
      </h2>
      <p className="muted">
        {players === 0
          ? 'Nobody has joined yet. Share the code, then pick a game when everyone’s in.'
          : `${players} ${players === 1 ? 'player has' : 'players have'} joined. Pick tonight’s game; everyone’s screen changes straight away.`}
      </p>
      <div className="picker-tiles">
        <button type="button" className="picker-tile" disabled={busy} onClick={() => onPick('mystery_stories')}>
          <img src={`${import.meta.env.BASE_URL}mysteries/ms-004.webp`} alt="" />
          <span className="picker-tile-body">
            <strong>
              <Search size={18} aria-hidden="true" /> Play Mystery Stories
            </strong>
            <span>Ask yes/no questions, uncover the clues, crack the story.</span>
          </span>
        </button>
        <button type="button" className="picker-tile" disabled={busy} onClick={() => onPick('trivia_battle')}>
          <span className="trivia-tile-art" aria-hidden="true">
            {['A', 'B', 'C', 'D'].map((l) => (
              <span key={l} className={l === 'C' ? 'is-lit' : ''}>
                {l}
              </span>
            ))}
          </span>
          <span className="picker-tile-body">
            <strong>
              <Zap size={18} aria-hidden="true" /> Play Trivia Battle
            </strong>
            <span>Quick-fire questions on phones. Faster right answers score more.</span>
          </span>
        </button>
      </div>
      <p className="muted small">The 60-minute clock starts with the first mystery or question, not now.</p>
    </section>
  )
}
