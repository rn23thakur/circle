let audioMessageId = null
let audioUrl = null

async function loadAudio() {
  const id = audioMessageId
  if (!id) return
  const url = await Circle.getAudio(id).catch(() => null)
  if (!url || id !== audioMessageId) return // a newer round started meanwhile
  audioUrl = url
  show('listen', true)
}

function showLine(text) {
  if ($('line').textContent === text) return
  $('line').textContent = text
  $('line').classList.remove('changed')
  void $('line').offsetWidth // restarts the animation
  $('line').classList.add('changed')
}

const game = {
  id: 'tongue-twister',
  tries: 5,
  perLanguage: true,
  unit: '%',
  onRound(round) {
    audioMessageId = null
    show('listen', false)
    showLine(round.text)
  },
  onMessage(data, message) {
    if (data.type !== 'audio') return
    audioMessageId = message.id
    loadAudio()
  },
  onResult({ heard }) {
    $('details').textContent = Circle.t('heard', { text: heard })
  },
  onRender({ triesLeft }) {
    $('tries').textContent = Circle.t(triesLeft ? 'tries-left' : 'no-tries-left', { count: triesLeft })
    show('record', triesLeft > 0)
  },
  preview(me) {
    const code = 'K7M2QX'
    Circle.simulateBot({ type: 'started', text: 'कच्चा पापड़, पक्का पापड़', language: 'hindi', ends_at: Date.now() + 3_600_000, code, battle: true })
    Circle.simulateBot({ type: 'score', code, user: me.id, name: 'You', points: 77, comment: { say: 'good-try' }, heard: '…', tries: 1 })
    Circle.simulateBot({
      type: 'score', code, user: '@priya:preview', name: 'Priya', points: 84, comment: { say: 'great' }, heard: '…',
      week: [{ name: 'Rohan', points: 212, games: 3 }, { name: 'Priya', points: 84, games: 1 }],
    })
    Circle.simulateBot({ type: 'standings', code, counted: 3, final: false, groups: [
      { place: 1, name: 'Hostel Gang', points: 88, players: 3, mine: false },
      { place: 2, name: 'Preview group', points: 28, players: 1, mine: true },
    ] })
  },
}

startGame(game)
makeRecorder({
  seconds: 25,
  onStart() { game.hideResult(); status(Circle.t('say-fast')) },
  onStop: (recording) => game.attempt({}, recording),
})
onClick('listen', () => new Audio(audioUrl).play())
