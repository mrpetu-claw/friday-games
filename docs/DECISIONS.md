# Decisions and assumptions (v1)

The specification (section 16) left these open. Decisions marked **Confirmed** were made by Martin on 24 Nov 2026. Items marked **Assumption** are defaults that are easy to change.

| Topic | Decision | Status |
|---|---|---|
| Wrong-solution penalty | **The host decides each time.** The *Wrong guess −2* button is optional and asks for confirmation. It is never applied automatically. | Confirmed |
| Ties (competitive) | **Shared victory.** Every player tied on the top score is listed as a winner. If nobody scored, there is no winner. | Confirmed |
| When the 60 minutes start | **When the first mystery starts.** Time in the lobby doesn't count. | Confirmed |
| Personal code for manually added players | **Included in v1.** The host creates a one-time 6-digit code that lasts 15 minutes and sends it privately. The player enters it, and the host must then confirm it's really them. The player keeps their points. | Confirmed |
| Cooperative success | The team has a points goal (default **60**, set when creating the game). The team succeeds if it reaches the goal before the session ends. In cooperative mode, points can go to *the team* or to a named player, and everything adds up to one shared score. | Assumption |
| Scoring values | Clue points come from each clue (important clues +3, supporting clues +2). Partial deduction +5, full solve +15, wrong guess −2. These are stored in the session's `settings` so they can change later. | Spec default |
| Solve bonus | Can be given once per mystery. Undoing it re-opens the mystery. | Assumption |
| Removing a player | They disappear from the scoreboard and their link stops working. Their score history stays in the audit log. Their name becomes free again. | Assumption |
| Spectators | They can join by checking *Just watching*, or the host can switch a player to spectator. Spectators can't receive points, and they only ever see the public view. | Assumption |
| Starting a new mystery while one is running | The running mystery closes automatically. | Assumption |
| Replaying a mystery | Allowed. The catalogue marks it as *already played*. | Assumption |
| `sessions.current_mystery_id` (spec) | Implemented as `current_round_id`, because a round points to its mystery and also carries round status. | Design |
| Buying clues | **Competitive games only.** A player can spend their own points on the next clue, in story order, that nobody has found and they haven't bought. It costs the same as the clue's points (+3 clue = 3 points) and they need enough points. Only the buyer sees it, on their own device; for everyone else it stays *not found*. There's no host approval: the host sees *Bought by …* on the clue and a *Bought clue* line in the score history, with *Refund* to undo it. If someone later uncovers a bought clue by asking, the host awards it as normal. Not available once the mystery is solved or revealed. | Confirmed (27 Nov 2026) |
| Trivia Battle | **Second game (11 Dec 2026).** The host opens one multiple-choice question at a time (four answers), optionally from a chosen category; a question never repeats within a game. Players answer once on their own device; spectators and the shared screen can't answer. **Updated 11 Dec:** the host picks 8, 12 or 20 seconds per question (default 12), and a correct answer earns **10 points at the start, falling to 2 at the buzzer**, so looking answers up doesn't pay. The question and answers can't be selected or copied on players' screens; wrong or no answer earns 0. Points are added only when the host presses *Reveal answer*, so the scoreboard never gives the answer away. The reveal shows the answer, the votes per answer and the fastest correct player. Cooperative mode adds everyone's points to the team score. Starter pack: 100 questions across 10 categories, editable at `#/admin/trivia` with the same admin key. | Confirmed (11 Dec 2026) |
| Clean-up | `game_private.cleanup()` deletes sessions older than 7 days. You can schedule it with pg_cron (see README). | Assumption |
