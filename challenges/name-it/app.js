const SECONDS = 20 // as in circle-backend/challenges/name_it.py
const POINTS_EACH = 5

const game = {
  id: 'name-it',
  tries: 3,
  onRound({ names }) {
    $('line').textContent = names[game.language] ?? names.english
    $('line').classList.remove('changed')
    void $('line').offsetWidth // restarts the animation
    $('line').classList.add('changed')
    $('rules').textContent = Circle.t('name-rules', { seconds: SECONDS, points: POINTS_EACH })
  },
  onResult({ items }) {
    $('details').textContent = items.length
      ? `${Circle.t('counted', { count: items.length })}. ${items.join(', ')}`
      : Circle.t('nothing-counted')
  },
  onRender({ triesLeft }) {
    $('tries').textContent = Circle.t(triesLeft ? 'tries-left' : 'no-tries-left', { count: triesLeft })
    show('record', triesLeft > 0)
  },
  preview(me) {
    const code = 'K7M2QX'
    const names = { english: 'Things in a kitchen', hindi: 'रसोई की चीज़ें' }
    Circle.simulateBot({ type: 'started', names, ends_at: Date.now() + 3_600_000, code })
    Circle.simulateBot({ type: 'score', code, user: '@priya:preview', name: 'Priya', points: 60, comment: { say: 'perfect' }, items: [], week: [{ name: 'Priya', points: 144, games: 2 }] })
    game.attempt = async () => Circle.simulateBot({
      type: 'score', code, user: me.id, name: 'You', points: 40, comment: { say: 'great' }, tries: 1,
      items: ['spoon', 'plate', 'cup', 'knife', 'stove', 'pan', 'fridge', 'kettle'],
    })
  },
}

startGame(game)
makeRecorder({
  seconds: SECONDS,
  onStart: () => game.hideResult(),
  onSecond: (seconds) => status(Circle.t('go', { seconds })),
  onStop: (recording) => game.attempt({}, recording),
})
