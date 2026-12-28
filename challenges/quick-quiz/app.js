let questions = null // in the player's language, from the bot after Start
let picks = []
let result = null
let waiting = false

const game = {
  id: 'quick-quiz',
  tries: 1,
  onRound() {
    questions = result = null
    picks = []
    waiting = false
  },
  onMessage(data, message, isLive) {
    if (data.type !== 'questions' || data.user !== game.me) return
    questions = data.list
    if (!isLive) return // after a reload, the player presses Continue
    picks = []
    waiting = false
    status('')
    askNext()
  },
  onNotice() { waiting = false },
  onResult(data) {
    result = data
    waiting = false
    $('details').textContent = Circle.t('right-of', { count: data.right, all: data.answers.length })
  },
  onRender({ played, began }) {
    const asking = questions !== null && picks.length < questions.length && !$('ask').dataset.idle
    show('ask', !played && asking)
    show('intro', !played && !asking && !waiting)
    $('begin').textContent = Circle.t(began ? 'quiz-continue' : 'quiz-start')
    renderReview(played)
  },
  preview(me) {
    const code = 'K7M2QX'
    const list = [
      { question: 'Which planet is known as the red planet?', options: ['Venus', 'Mars', 'Jupiter', 'Saturn'] },
      { question: 'How many legs does a spider have?', options: ['6', '8', '10', '12'] },
      { question: 'Which spice makes food yellow?', options: ['Turmeric', 'Clove', 'Pepper', 'Cumin'] },
      { question: 'What do bees make?', options: ['Milk', 'Silk', 'Honey', 'Salt'] },
      { question: 'Which river flows through Varanasi?', options: ['Godavari', 'Kaveri', 'Ganga', 'Narmada'] },
    ]
    const answers = [1, 1, 0, 2, 2]
    Circle.simulateBot({ type: 'started', questions: 5, ends_at: Date.now() + 3_600_000, code })
    Circle.simulateBot({ type: 'score', code, user: '@priya:preview', name: 'Priya', points: 81, comment: { say: 'great' }, week: [{ name: 'Priya', points: 165, games: 2 }] })
    game.send = async () => Circle.simulateBot({ type: 'questions', code, user: me.id, list })
    game.attempt = async () => {
      const right = picks.filter((pick, i) => pick === answers[i]).length
      Circle.simulateBot({ type: 'score', code, user: me.id, name: 'You', points: right * 20, comment: { say: 'good-try' }, right, answers, picks, tries: 1 })
    }
  },
}

function askNext() {
  const number = picks.length
  delete $('ask').dataset.idle
  if (number === questions.length) return send()
  const { question, options } = questions[number]
  $('dots').replaceChildren(...questions.map((_, i) => (
    el('i', { className: i < number ? 'done' : i === number ? 'now' : '' }))))
  $('number').textContent = Circle.t('question-number', { number: number + 1, all: questions.length })
  $('question').textContent = question
  $('options').replaceChildren(...options.map((option, i) => el('button', {
    onclick() { picks.push(i); askNext() },
  }, option)))
  $('question').focus({ preventScroll: true }) // so that screen readers read the next one
}

async function send() {
  waiting = true
  show('ask', false)
  status(Circle.t('quiz-sending'))
  try {
    await game.attempt({ picks })
  } catch (e) { // offline, for example. Ask the last question again
    waiting = false
    picks.pop()
    status(e.message, true)
    askNext()
    show('ask', true)
  }
}

/** After the game: every question with the player's and the right answer. */
function renderReview(played) {
  const mine = result?.picks ?? picks
  const ready = played && questions !== null && result !== null && mine.length === questions.length
  show('review', ready)
  if (!ready) return
  $('review').replaceChildren(...questions.map(({ question, options }, i) => {
    const answer = result.answers[i]
    const isRight = mine[i] === answer
    return el('li', {}, el('span', {}, question,
      ...(isRight ? [] : [el('small', { className: 'bad' }, Circle.t('your-answer', { answer: options[mine[i]] }))]),
      el('small', { className: 'good' }, Circle.t('right-answer', { answer: options[answer] }))))
  }))
}

startGame(game)
onClick('begin', async () => {
  waiting = true
  show('intro', false)
  status(Circle.t('quiz-loading'))
  try { await game.send({ type: 'begin' }) } catch (e) { waiting = false; show('intro', true); throw e }
})
