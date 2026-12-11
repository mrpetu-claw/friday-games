import { ArrowLeft, CheckCircle2, Plus, Search } from 'lucide-react'
import { useCallback, useEffect, useState } from 'react'
import { ErrorNote, Loading, Shell } from '../components/common'
import { ConfirmButton } from '../components/ConfirmButton'
import { type adminApi, GameError } from '../lib/api'
import type { AdminTrivia } from '../lib/types'

// Page pattern: List (questions) → Form (one question), like the Story Editor.

type Api = ReturnType<typeof adminApi>
const LETTERS = ['A', 'B', 'C', 'D']
const EMPTY: AdminTrivia = { category: '', difficulty: 'Medium', question: '', options: ['', '', '', ''], correct: 0, active: true }

export function TriviaEditor({ api, onLogout }: { api: Api; onLogout: () => void }) {
  const [list, setList] = useState<AdminTrivia[] | null>(null)
  const [error, setError] = useState<GameError | null>(null)
  const [editing, setEditing] = useState<AdminTrivia | null>(null)
  const [query, setQuery] = useState('')
  const [category, setCategory] = useState('all')

  const load = useCallback(async () => {
    setError(null)
    try {
      setList(await api.listTrivia())
    } catch (e) {
      setError(e instanceof GameError ? e : new GameError('unknown'))
    }
  }, [api])
  useEffect(() => {
    void load()
  }, [load])

  const categories = [...new Set((list ?? []).map((q) => q.category))].sort()

  if (editing) {
    return (
      <QuestionForm
        api={api}
        initial={editing}
        categories={categories}
        onClose={() => {
          setEditing(null)
          void load()
        }}
      />
    )
  }

  const q = query.trim().toLowerCase()
  const shown = (list ?? [])
    .filter((x) => category === 'all' || x.category === category)
    .filter((x) => !q || `${x.question} ${x.options.join(' ')} ${x.category}`.toLowerCase().includes(q))
  const active = (list ?? []).filter((x) => x.active).length

  return (
    <Shell wide home="#/host">
      <div className="list-head">
        <div>
          <a className="btn btn-small" href="#/admin">
            <ArrowLeft size={16} aria-hidden="true" /> Stories
          </a>
          <h1>Trivia questions</h1>
          {list && (
            <p className="muted">
              {active} questions in the game, across {categories.length} categories.
            </p>
          )}
        </div>
        <div className="row wrap">
          <button className="btn btn-primary" onClick={() => setEditing(structuredClone(EMPTY))}>
            <Plus size={18} aria-hidden="true" /> New question
          </button>
          <button className="btn" onClick={onLogout}>
            Lock editor
          </button>
        </div>
      </div>
      <ErrorNote error={error} />

      <div className="list-tools">
        <label className="field search-field">
          Search questions
          <span className="search-input">
            <Search size={18} aria-hidden="true" />
            <input type="search" value={query} placeholder="e.g. planet" onChange={(e) => setQuery(e.target.value)} />
          </span>
        </label>
        <label className="field">
          Category
          <select value={category} onChange={(e) => setCategory(e.target.value)}>
            <option value="all">All categories</option>
            {categories.map((c) => (
              <option key={c}>{c}</option>
            ))}
          </select>
        </label>
      </div>

      {!list ? (
        <Loading />
      ) : (
        <div className="table-frame">
          {shown.length === 0 ? (
            <div className="empty">
              <h2>{list.length === 0 ? 'No questions yet' : 'No questions match'}</h2>
              <p className="muted">
                {list.length === 0
                  ? 'Each question you add can come up in a Trivia Battle game.'
                  : 'Nothing matches that search. Clear it to see every question.'}
              </p>
              {list.length === 0 ? (
                <button className="btn btn-primary" onClick={() => setEditing(structuredClone(EMPTY))}>
                  New question
                </button>
              ) : (
                <button
                  className="btn"
                  onClick={() => {
                    setQuery('')
                    setCategory('all')
                  }}
                >
                  Clear search and filter
                </button>
              )}
            </div>
          ) : (
            <table className="story-table">
              <thead>
                <tr>
                  <th scope="col">Question</th>
                  <th scope="col" className="hide-narrow">
                    Answer
                  </th>
                  <th scope="col" className="hide-narrow">
                    Category
                  </th>
                  <th scope="col">Difficulty</th>
                  <th scope="col" className="hide-narrow">
                    Status
                  </th>
                </tr>
              </thead>
              <tbody>
                {shown.map((x) => (
                  <tr key={x.id} className="row-link" onClick={() => setEditing(structuredClone(x))}>
                    <td>
                      <button
                        className="link-button"
                        onClick={(e) => {
                          e.stopPropagation()
                          setEditing(structuredClone(x))
                        }}
                      >
                        {x.question}
                      </button>
                    </td>
                    <td className="hide-narrow">{x.options[x.correct]}</td>
                    <td className="hide-narrow">{x.category}</td>
                    <td>
                      <span className={`diff diff-${x.difficulty.toLowerCase()}`}>{x.difficulty}</span>
                    </td>
                    <td className="hide-narrow">{x.active ? 'In the game' : 'Switched off'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      )}
    </Shell>
  )
}

function QuestionForm({
  api,
  initial,
  categories,
  onClose,
}: {
  api: Api
  initial: AdminTrivia
  categories: string[]
  onClose: () => void
}) {
  const [q, setQ] = useState<AdminTrivia>(initial)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<GameError | null>(null)
  const [saved, setSaved] = useState(false)
  const [touched, setTouched] = useState<Record<string, boolean>>({})
  const isNew = !q.id

  const set = <K extends keyof AdminTrivia>(k: K, v: AdminTrivia[K]) => {
    setSaved(false)
    setQ((cur) => ({ ...cur, [k]: v }))
  }
  const errors = {
    question: q.question.trim().length < 5 ? 'Write the question (at least 5 characters).' : null,
    category: q.category.trim() ? null : 'Choose or type a category.',
    options: q.options.some((o) => !o.trim()) ? 'Fill in all four answers.' : null,
  }
  const blur = (k: string) => setTouched((t) => ({ ...t, [k]: true }))

  async function save() {
    setTouched({ question: true, category: true, options: true })
    if (errors.question || errors.category || errors.options) return
    setBusy(true)
    setError(null)
    try {
      setQ(await api.saveTrivia(q))
      setSaved(true)
    } catch (e) {
      setError(e instanceof GameError ? e : new GameError('unknown'))
    } finally {
      setBusy(false)
    }
  }

  return (
    <Shell home="#/host">
      <div className="list-head">
        <div>
          <button className="btn btn-small" onClick={onClose}>
            <ArrowLeft size={16} aria-hidden="true" /> Back to questions
          </button>
          <h1>{isNew ? 'New question' : 'Edit question'}</h1>
        </div>
        <div className="row wrap">
          {saved && (
            <span className="badge badge-live" role="status">
              Saved
            </span>
          )}
          <button className="btn btn-primary" disabled={busy} onClick={save}>
            {busy ? 'Saving…' : isNew ? 'Add question' : 'Save changes'}
          </button>
        </div>
      </div>
      <ErrorNote error={error} />

      <form
        className="sheet question-form"
        noValidate
        onSubmit={(e) => {
          e.preventDefault()
          void save()
        }}
      >
        <div className="field">
          <label htmlFor="trivia-question">Question</label>
          <textarea
            id="trivia-question"
            rows={3}
            maxLength={300}
            value={q.question}
            aria-invalid={Boolean(touched.question && errors.question)}
            aria-describedby={touched.question && errors.question ? 'q-err' : undefined}
            onChange={(e) => {
              set('question', e.target.value)
              setTouched((t) => ({ ...t, question: false }))
            }}
            onBlur={() => blur('question')}
          />
          {touched.question && errors.question && (
            <span className="field-error" id="q-err">
              {errors.question}
            </span>
          )}
        </div>

        <fieldset className="answers">
          <legend>Answers</legend>
          <p className="helper">Write four answers and pick the correct one. Players see them in this order.</p>
          {q.options.map((o, i) => (
            <div key={i} className={`answer-row ${q.correct === i ? 'is-correct' : ''}`}>
              <label className="answer-pick">
                <input type="radio" name="correct" checked={q.correct === i} onChange={() => set('correct', i)} />
                <span className="sr-only">Answer {LETTERS[i]} is correct</span>
                {q.correct === i ? <CheckCircle2 size={22} aria-hidden="true" /> : <span className="answer-dot" aria-hidden="true" />}
              </label>
              <label className="field answer-field">
                <span className="sr-only">Answer {LETTERS[i]}</span>
                <span className="quiz-letter" aria-hidden="true">
                  {LETTERS[i]}
                </span>
                <input
                  value={o}
                  maxLength={120}
                  onChange={(e) => {
                    set('options', q.options.map((x, j) => (j === i ? e.target.value : x)))
                    setTouched((t) => ({ ...t, options: false }))
                  }}
                  onBlur={() => blur('options')}
                />
              </label>
            </div>
          ))}
          {touched.options && errors.options && <span className="field-error">{errors.options}</span>}
          <p className="muted small">Correct answer: {LETTERS[q.correct]}</p>
        </fieldset>

        <div className="grid-2 tight">
          <div className="field">
            <label htmlFor="trivia-category">Category</label>
            <input
              id="trivia-category"
              value={q.category}
              maxLength={40}
              list="trivia-categories"
              aria-invalid={Boolean(touched.category && errors.category)}
              aria-describedby={touched.category && errors.category ? 'c-err' : undefined}
              onChange={(e) => {
                set('category', e.target.value)
                setTouched((t) => ({ ...t, category: false }))
              }}
              onBlur={() => blur('category')}
            />
            <datalist id="trivia-categories">
              {categories.map((c) => (
                <option key={c} value={c} />
              ))}
            </datalist>
            {touched.category && errors.category && (
              <span className="field-error" id="c-err">
                {errors.category}
              </span>
            )}
          </div>
          <label className="field">
            Difficulty
            <select value={q.difficulty} onChange={(e) => set('difficulty', e.target.value as AdminTrivia['difficulty'])}>
              <option>Easy</option>
              <option>Medium</option>
              <option>Hard</option>
            </select>
          </label>
        </div>

        <label className="check">
          <input type="checkbox" checked={q.active} onChange={(e) => set('active', e.target.checked)} />
          In the game (switch off to keep the question without it coming up)
        </label>

        {!isNew && (
          <div className="danger-zone">
            <ConfirmButton
              className="btn btn-danger"
              danger
              title="Delete this question?"
              body={`“${q.question}” will be removed. If it has already been played, it’s switched off instead so past games keep their history.`}
              confirmLabel="Delete question"
              onConfirm={async () => {
                try {
                  await api.removeTrivia(q.id!)
                  onClose()
                } catch (e) {
                  setError(e instanceof GameError ? e : new GameError('unknown'))
                }
              }}
            >
              Delete question
            </ConfirmButton>
          </div>
        )}
      </form>
    </Shell>
  )
}
