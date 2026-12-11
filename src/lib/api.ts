import { supabase } from './supabase'
import type { AdminMystery, AdminTrivia, ClueShop, HostState, HostTriviaState, PublicState, TriviaMe, WhoAmI } from './types'

const MESSAGES: Record<string, string> = {
  not_found: 'No game found with that code. Check the code and try again.',
  not_authorized: 'This browser does not hold the host key for this game.',
  session_ended: 'This game has already finished.',
  name_taken: 'Someone in this game already uses that name. Try another one.',
  invalid_name: 'Names need 1–24 characters and cannot contain < > { } or \\.',
  rate_limited: 'Too many attempts. Wait a few minutes and try again.',
  invalid_code: 'That code is not valid or has expired. Ask the host for a new one.',
  no_active_mystery: 'Start a mystery first.',
  clue_already_awarded: 'That clue has already been awarded.',
  clue_not_awarded: 'That clue was not awarded.',
  player_required: 'Choose which player gets the points.',
  invalid_player: 'That player can’t receive points (removed or spectator).',
  already_solved: 'This mystery has already been marked as solved.',
  already_reversed: 'That score has already been undone.',
  link_rejected: 'The host didn’t confirm the request. Ask them for a new 6-digit code and try again.',
  not_configured: 'This copy of the game isn’t connected to its server yet.',
  not_admin: 'That admin key is not correct.',
  invalid_title: 'The title needs 1–80 characters.',
  invalid_category: 'The category needs 1–40 characters.',
  invalid_difficulty: 'Choose Easy, Medium or Hard.',
  invalid_prompt: 'The story for players needs 20–1200 characters.',
  invalid_solution: 'The solution needs 20–2000 characters.',
  invalid_clue_count: 'A mystery needs between 3 and 8 clues (4–6 works best).',
  invalid_clue_text: 'Each clue needs 3–240 characters.',
  invalid_clue_points: 'Clue points must be between 1 and 10.',
  mystery_in_play: 'This mystery is being played right now. Edit it after the round closes.',
  mystery_used: 'This mystery has already been played, so it can’t be deleted. Archive it instead.',
  invalid_image: 'That file isn’t a supported image (use JPG, PNG or WebP).',
  question_open: 'Reveal the current answer before opening the next question.',
  no_questions_left: 'Every question in that category has been played in this game. Pick another category.',
  no_open_question: 'There’s no open question to reveal.',
  question_closed: 'That question has closed. Wait for the next one.',
  too_late: 'Time ran out before your answer arrived. Be quicker on the next one!',
  already_answered: 'You’ve already answered this question.',
  spectators_cannot_answer: 'Spectators watch along but can’t answer.',
  invalid_choice: 'Pick one of the four answers.',
  invalid_seconds: 'Choose between 8 and 30 seconds per question.',
  same_game: 'You’re already playing that game.',
  wrong_game: 'That action belongs to a different game type.',
  invalid_game: 'That game type isn’t available.',
  four_options_required: 'Fill in all four answers.',
  question_required: 'Write the question first.',
  category_required: 'Choose a category.',
  duplicate_question: 'That question is already in the list.',
  not_joined: 'This browser isn’t joined to the game. Join with your name first.',
  not_enough_points: 'You don’t have enough points for the next clue yet.',
  no_clues_left: 'There are no clues left to buy for this mystery.',
  buying_competitive_only: 'Buying clues is only available in competitive games.',
  spectators_cannot_buy: 'Spectators can’t buy clues.',
  mystery_already_solved: 'This mystery is already solved, so there’s nothing to buy.',
  image_too_large: 'That image is too large even after compression. Try a smaller one.',
}

export class GameError extends Error {
  code: string
  known: boolean
  constructor(code: string) {
    super(
      MESSAGES[code] ??
        'The game server couldn’t complete that, so nothing was changed. Check your connection and try again.',
    )
    this.code = code
    this.known = code in MESSAGES
  }
}

async function call<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  if (!supabase) throw new GameError('not_configured')
  const { data, error } = await supabase.rpc(fn, args)
  if (error) throw new GameError(error.message || 'unknown')
  if (data && typeof data === 'object' && 'error' in data) throw new GameError(String((data as { error: string }).error))
  return data as T
}

// ---- public
export const createSession = (mode: string, coopTarget: number, game = 'mystery_stories') =>
  call<{ code: string; host_credential: string }>('create_session', { p_mode: mode, p_coop_target: coopTarget, p_game: game })

export const getPublicState = (code: string) => call<PublicState>('get_public_state', { p_code: code })

export const joinSession = (code: string, name: string, spectator: boolean) =>
  call<{ player_id: string; player_token: string; name: string }>('join_session', {
    p_code: code,
    p_name: name,
    p_spectator: spectator,
  })

export const whoami = (code: string, token: string) => call<WhoAmI>('whoami', { p_code: code, p_token: token })

export const getClueShop = (code: string, token: string) =>
  call<ClueShop>('player_get_shop', { p_code: code, p_token: token })

export const buyClue = (code: string, token: string) =>
  call<ClueShop>('player_buy_clue', { p_code: code, p_token: token })

export const triviaMe = (code: string, token: string) =>
  call<TriviaMe>('player_trivia_state', { p_code: code, p_token: token })

export const triviaAnswer = (code: string, token: string, roundId: string, choice: number) =>
  call<TriviaMe>('player_trivia_answer', { p_code: code, p_token: token, p_round_id: roundId, p_choice: choice })

export const requestLink = (code: string, linkCode: string) =>
  call<{ claim_token: string; name: string }>('request_link', { p_code: code, p_link_code: linkCode })

// ---- host (credential is sent in the request body, never in a URL)
export function hostApi(code: string, credential: string) {
  const h = (fn: string, args: Record<string, unknown> = {}) =>
    call<unknown>(fn, { p_code: code, p_credential: credential, ...args })
  return {
    getState: () => h('host_get_state') as Promise<HostState>,
    addPlayer: (name: string, spectator: boolean) => h('host_add_player', { p_name: name, p_spectator: spectator }),
    renamePlayer: (id: string, name: string) => h('host_rename_player', { p_player_id: id, p_name: name }),
    setRole: (id: string, role: 'player' | 'spectator') => h('host_set_role', { p_player_id: id, p_role: role }),
    removePlayer: (id: string) => h('host_remove_player', { p_player_id: id }),
    createLinkCode: (id: string) =>
      h('host_create_link_code', { p_player_id: id }) as Promise<{ link_code: string; expires_at: string }>,
    resolveLink: (requestId: string, approve: boolean) =>
      h('host_resolve_link', { p_request_id: requestId, p_approve: approve }),
    startMystery: (mysteryId: string) => h('host_start_mystery', { p_mystery_id: mysteryId }),
    awardClue: (clueId: string, playerId: string | null) =>
      h('host_award_clue', { p_clue_id: clueId, p_player_id: playerId }),
    revokeClue: (clueId: string) => h('host_revoke_clue', { p_clue_id: clueId }),
    awardBonus: (kind: 'partial' | 'solve' | 'wrong_guess', playerId: string | null) =>
      h('host_award_bonus', { p_kind: kind, p_player_id: playerId }),
    reverseEvent: (eventId: string) => h('host_reverse_event', { p_event_id: eventId }),
    revealSolution: () => h('host_reveal_solution'),
    closeMystery: () => h('host_close_mystery'),
    endSession: () => h('host_end_session'),
    switchGame: (game: string) => h('host_switch_game', { p_game: game }),
    triviaNext: (category: string | null, seconds: number) =>
      h('host_trivia_next', { p_category: category, p_seconds: seconds }),
    triviaReveal: () => h('host_trivia_reveal'),
    triviaState: () => h('host_trivia_state') as Promise<HostTriviaState>,
  }
}
export type HostApi = ReturnType<typeof hostApi>

// ---- Story Editor (admin key is kept in this browser only)
export function adminApi(key: string) {
  const a = (fn: string, args: Record<string, unknown> = {}) => call<unknown>(fn, { p_key: key, ...args })
  return {
    list: () => a('admin_list_mysteries') as Promise<AdminMystery[]>,
    save: (m: AdminMystery) => a('admin_save_mystery', { p_mystery: m }) as Promise<AdminMystery>,
    uploadImage: (id: string, mime: string, base64: string) =>
      a('admin_upload_image', { p_mystery_id: id, p_mime: mime, p_base64: base64 }) as Promise<{ image: string }>,
    remove: (id: string) => a('admin_delete_mystery', { p_mystery_id: id }),
    listTrivia: () => a('admin_list_trivia') as Promise<AdminTrivia[]>,
    saveTrivia: (q: AdminTrivia) => a('admin_save_trivia', { p_question: q }) as Promise<AdminTrivia>,
    removeTrivia: (id: string) => a('admin_delete_trivia', { p_id: id }),
  }
}

export const getMysteryImage = (id: string) =>
  call<{ mime: string; data: string } | null>('get_mystery_image', { p_mystery_id: id })
