import { CheckCircle2, Clock, Lock, XCircle, Zap } from "lucide-react";
import { useEffect, useState } from "react";
import { GameError, triviaAnswer, triviaMe } from "../../lib/api";
import { playerToken } from "../../lib/storage";
import type { SessionInfo, TriviaMe, TriviaPublic } from "../../lib/types";
import { themeFor, TriviaBackdrop } from "./TriviaBackdrop";
import { useCountdown } from "./useCountdown";

// Page pattern: Detail. One question at a time; answers only from a joined
// player's own device. The shared screen (no player token) shows the same
// question read-only, with how many people have answered.

export const LETTERS = ["A", "B", "C", "D"];

export function TriviaPlay({
  code,
  session,
  trivia,
  me,
}: {
  code: string;
  session: SessionInfo;
  trivia: TriviaPublic | null | undefined;
  me: { id: string; name: string; role: "player" | "spectator" } | null;
}) {
  const token = playerToken.get(code);
  const canAnswer = Boolean(token && me && me.role === "player");
  const [mine, setMine] = useState<TriviaMe | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [sending, setSending] = useState<number | null>(null);

  // Refresh my own answer whenever the question or its status changes
  useEffect(() => {
    setError(null);
    if (!token || !me || !trivia) return setMine(null);
    triviaMe(code, token)
      .then(setMine)
      .catch(() => setMine(null));
  }, [code, token, me?.id, trivia?.id, trivia?.status]);

  const left = useCountdown(
    session,
    trivia?.status === "open" ? trivia.closes_at : null,
  );

  if (!trivia) {
    return (
      <section className="quiz quiz-waiting" aria-live="polite">
        <Zap size={32} aria-hidden="true" className="quiz-waiting-icon" />
        <h1>Get ready</h1>
        <p className="muted">
          The first question appears here as soon as the host opens it.
        </p>
      </section>
    );
  }

  const open = trivia.status === "open";
  const revealed = trivia.status === "revealed";
  const myChoice = mine && mine.round_id === trivia.id ? mine.choice : null;
  const timeUp = open && left !== null && left <= 0;
  const answerable = open && canAnswer && myChoice === null && !timeUp;
  const total = Math.max(
    1,
    (trivia.counts ?? []).reduce((a, b) => a + b, 0),
  );
  const seconds = Math.max(
    1,
    (new Date(trivia.closes_at).getTime() -
      new Date(trivia.opened_at).getTime()) /
      1000,
  );

  async function answer(i: number) {
    if (!token || !answerable || sending !== null) return;
    setSending(i);
    setError(null);
    try {
      setMine(await triviaAnswer(code, token, trivia!.id, i));
    } catch (e) {
      setError((e instanceof GameError ? e : new GameError("unknown")).message);
    } finally {
      setSending(null);
    }
  }

  const CategoryIcon = themeFor(trivia.category).icon;
  return (
    <>
      <TriviaBackdrop category={trivia.category} />
      <section
        className={`quiz no-copy quiz-theme-${themeFor(trivia.category).slug}`}
        aria-live="polite"
        onCopy={(e) => e.preventDefault()}
        onCut={(e) => e.preventDefault()}
        onContextMenu={(e) => e.preventDefault()}
        onDragStart={(e) => e.preventDefault()}
      >
        <div className="quiz-head">
          <p className="meta">
            <span>Question {trivia.seq}</span>
            <span className="quiz-category">
              <CategoryIcon size={16} aria-hidden="true" /> {trivia.category}
            </span>
            <span className={`diff diff-${trivia.difficulty.toLowerCase()}`}>
              {trivia.difficulty}
            </span>
          </p>
          {open && left !== null && (
            <span
              className={`quiz-clock ${left <= 5000 ? "is-low" : ""}`}
              role="timer"
              aria-label={`${Math.ceil(left / 1000)} seconds left`}
            >
              <Clock size={18} aria-hidden="true" />{" "}
              {timeUp ? "Time’s up" : `${Math.ceil(left / 1000)} s`}
            </span>
          )}
        </div>
        {open && left !== null && (
          <div className="quiz-bar" aria-hidden="true">
            <span
              style={{
                transform: `scaleX(${Math.max(0, Math.min(1, left / 1000 / seconds))})`,
              }}
            />
          </div>
        )}

        <h1 className="quiz-question">{trivia.question}</h1>

        <ol className="quiz-options">
          {trivia.options.map((opt, i) => {
            const isCorrect = revealed && trivia.correct === i;
            const isMine = myChoice === i;
            const cls = [
              "quiz-option",
              isMine ? "is-mine" : "",
              isCorrect ? "is-correct" : "",
              revealed && !isCorrect ? "is-dim" : "",
              open && myChoice !== null && !isMine ? "is-dim" : "",
            ].join(" ");
            const count = trivia.counts?.[i] ?? 0;
            return (
              <li key={i}>
                <button
                  type="button"
                  className={cls}
                  disabled={!answerable}
                  aria-pressed={isMine}
                  onClick={() => void answer(i)}
                >
                  <span className="quiz-letter" aria-hidden="true">
                    {LETTERS[i]}
                  </span>
                  <span className="quiz-text">
                    <span className="sr-only">{LETTERS[i]}: </span>
                    {opt}
                  </span>
                  {isCorrect && (
                    <span className="quiz-tag">
                      <CheckCircle2 size={18} aria-hidden="true" /> Answer
                    </span>
                  )}
                  {isMine && !isCorrect && (
                    <span className="quiz-tag quiz-tag-mine">
                      {revealed
                        ? "Your pick"
                        : sending === i
                          ? "Sending…"
                          : "Your pick"}
                    </span>
                  )}
                  {revealed && (
                    <span className="quiz-count">
                      <span className="quiz-count-bar" aria-hidden="true">
                        <span
                          style={{ transform: `scaleX(${count / total})` }}
                        />
                      </span>
                      {count} {count === 1 ? "vote" : "votes"}
                    </span>
                  )}
                </button>
              </li>
            );
          })}
        </ol>

        <div className="quiz-foot" role="status">
          {error && <p className="field-error">{error}</p>}
          {revealed ? (
            <RevealLine trivia={trivia} mine={canAnswer ? mine : null} />
          ) : canAnswer ? (
            <p>
              {myChoice !== null ? (
                <>
                  <Lock size={16} aria-hidden="true" /> Locked in:{" "}
                  {LETTERS[myChoice]}. Waiting for the reveal.
                </>
              ) : timeUp ? (
                "Time’s up. The host will reveal the answer."
              ) : (
                "Tap your answer. The faster you’re right, the more you score."
              )}
            </p>
          ) : (
            <p>
              {trivia.answered} of {trivia.eligible} answered
              {timeUp ? ". Time’s up." : "."}
            </p>
          )}
        </div>
      </section>
    </>
  );
}

function RevealLine({
  trivia,
  mine,
}: {
  trivia: TriviaPublic;
  mine: TriviaMe | null;
}) {
  const answer =
    trivia.correct !== null
      ? `${LETTERS[trivia.correct]}: ${trivia.options[trivia.correct]}`
      : "";
  const fastest = trivia.fastest
    ? ` Fastest: ${trivia.fastest.name} in ${trivia.fastest.seconds} s.`
    : " Nobody got it this time.";
  if (mine && mine.round_id === trivia.id) {
    if (mine.points && mine.points > 0) {
      return (
        <p className="quiz-result is-good">
          <CheckCircle2 size={20} aria-hidden="true" /> Correct! +{mine.points}{" "}
          points.{fastest}
        </p>
      );
    }
    return (
      <p className="quiz-result">
        <XCircle size={20} aria-hidden="true" />{" "}
        {mine.choice === null ? "No answer this time." : "Not this time."} The
        answer was {answer}.{fastest}
      </p>
    );
  }
  return (
    <p className="quiz-result">
      The answer was {answer}.{fastest}
    </p>
  );
}
