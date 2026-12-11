// Game modules. The session engine (codes, players, realtime, scoring events,
// lifecycle) is shared; each game brings its own content and host/player UI.
// Mystery Stories and Trivia Battle are implemented; Word Mystery is next.

export interface GameModule {
  id: string
  name: string
  tagline: string
  available: boolean
}

export const GAMES: GameModule[] = [
  {
    id: 'mystery_stories',
    name: 'Mystery Stories',
    tagline: 'Ask yes/no questions, uncover the clues, crack the story.',
    available: true,
  },
  { id: 'word_mystery', name: 'Word Mystery', tagline: 'Coming soon', available: false },
  {
    id: 'trivia_battle',
    name: 'Trivia Battle',
    tagline: 'Quick-fire questions, answered on phones. Faster right answers score more.',
    available: true,
  },
]
