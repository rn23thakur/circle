const $ = (id) => document.getElementById(id)
const MAX_RECORDING_MS = 25_000

let me
let current = null // the running challenge, from the bot's "started" message
let best = new Map() // user ID -> { name, points }
let battle = null // the group battle's latest "standings" message
let week = [] // this week's best scores in this group
let showsWeek = false
let wantedCode = null // set when opened from a message in the group
let audioMessageId = null
let audioUrl = null
let recording = null
let botReady = false
let stopTimer
let countTimer

const isRunning = () => current !== null && current.ends_at > Date.now()
const show = (id, visible) => { $(id).hidden = !visible }

function status(text, isError = false) {
  $('status').textContent = text
  $('status').className = isError ? 'error' : 'muted'
}

async function loadAudio() {
  const id = audioMessageId
  if (!id) return
  const url = await Circle.getAudio(id).catch(() => null)
  if (!url || id !== audioMessageId) return // a newer challenge started meanwhile
  audioUrl = url
  show('listen', true)
}

function setRecording(on) {
  $('record').classList.toggle('recording', on)
  $('record').querySelector('i').className = `icon icon-${on ? 'stop' : 'record'}`
  $('record').querySelector('span').textContent = on ? 'Stop and send' : 'Start recording'
}

/** Runs a button's action, disabling it meanwhile and showing any error. */
function onClick(id, action) {
  $(id).onclick = async () => {
    $(id).disabled = true
    try { await action() } catch (e) { status(e.message, true) } finally { $(id).disabled = false }
  }
}

/** Counts the score up while the ring fills. */
function countUp(points) {
  const duration = matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 600
  const begin = performance.now()
  clearInterval(countTimer)
  const step = () => {
    const progress = duration ? Math.min(1, (performance.now() - begin) / duration) : 1
    $('points').textContent = `${Math.round(points * progress)}%`
    if (progress === 1) clearInterval(countTimer)
  }
  countTimer = setInterval(step, 30)
  step()
}

/** One line of a leaderboard. */
function boardRow({ place, name, detail, points, mine }) {
  const row = document.createElement('li')
  const rank = document.createElement(place <= 3 ? 'i' : 'span')
  const who = document.createElement('span')
  const score = document.createElement('strong')
  if (place <= 3) {
    rank.className = `icon icon-rank-${place}`
    rank.role = 'img'
    rank.ariaLabel = `Place ${place}`
  } else {
    rank.className = 'place'
    rank.textContent = place
  }
  who.textContent = name
  if (detail) {
    const small = document.createElement('small')
    small.textContent = detail
    who.append(small)
  }
  row.classList.toggle('mine', mine === true)
  score.textContent = `${points}%`
  row.append(rank, who, score)
  return row
}

function renderBattle(running) {
  const active = running && current.battle === true
  show('in-battle', active)
  show('battle', botReady && !active)
  if (active) $('code').textContent = current.code
  show('battle-board', battle !== null)
  if (!battle) return
  const { groups, counted, final } = battle
  $('battle-scores').replaceChildren(...groups.map((group) => boardRow({
    ...group,
    name: group.mine ? `${group.name} (your group)` : group.name,
    detail: `${group.players} of ${counted} played`,
  })))
  const winners = groups.filter((group) => group.place === 1 && group.points > 0)
  $('battle-note').textContent =
    groups.length === 1 ? (final ? 'No other group joined.' : 'Waiting for another group to join.')
    : !final ? `Score: average of each group's best ${counted === 1 ? 'player' : `${counted} players`}.`
    : winners.length === 0 ? 'The battle is over. Nobody scored.'
    : winners.length === 1 ? `${winners[0].name} wins!`
    : `A tie: ${winners.map((group) => group.name).join(', ')}!`
}

function render() {
  const running = isRunning()
  renderBattle(running)
  show('play', running)
  show('board', (running && best.size > 0) || week.length > 0)
  show('share', running && best.has(me.id))
  $('tab-now').ariaPressed = !showsWeek
  $('tab-week').ariaPressed = showsWeek
  if (running && $('line').textContent !== current.text) {
    $('line').textContent = current.text
    $('line').classList.remove('changed')
    void $('line').offsetWidth // restarts the animation
    $('line').classList.add('changed')
  }
  const rows = showsWeek ? week : [...best.values()].sort((a, b) => b.points - a.points)
  $('scores').replaceChildren(...rows.map(({ name, points }, i) => boardRow({ place: i + 1, name, points })))
}

function handle(message, isLive) {
  if (!message.fromBot) return // only the bot decides scores
  const { data } = message
  if (data.type === 'score' && data.week) week = data.week
  // A group can have several challenges. Everything except these two belongs to one of them.
  if (!['started', 'notice'].includes(data.type) && data.code !== current?.code) return
  switch (data.type) {
    case 'started':
      if (wantedCode ? data.code !== wantedCode : data.shared && isRunning()) return
      current = data
      best = new Map()
      battle = null
      audioMessageId = null
      show('listen', false)
      if (isLive) { show('result', false); status('') }
      break
    case 'audio':
      audioMessageId = message.id
      if (isLive) loadAudio()
      break
    case 'score':
      if (data.points > (best.get(data.user)?.points ?? -1)) best.set(data.user, data)
      if (isLive && data.user === me.id) {
        countUp(data.points)
        $('ring').style.strokeDasharray = '0 100'
        $('comment').textContent = data.comment
        $('heard').textContent = `I heard: ${data.heard}`
        show('result', true)
        requestAnimationFrame(() => requestAnimationFrame(() => {
          $('ring').style.strokeDasharray = `${data.points} 100`
        }))
        status('')
      }
      break
    case 'standings':
      battle = data
      break
    case 'notice':
      if (isLive && (!data.user || data.user === me.id)) status(data.text)
      break
  }
}

async function toggleRecording() {
  if (!recording) {
    show('result', false)
    try {
      recording = await Circle.record()
    } catch {
      throw new Error('Could not start recording. Please allow the microphone in your browser, then try again.')
    }
    stopTimer = setTimeout(() => $('record').click(), MAX_RECORDING_MS)
    setRecording(true)
    status('Recording… say it once, fast!')
    return
  }
  clearTimeout(stopTimer)
  const active = recording
  recording = null
  setRecording(false)
  status('Checking your voice note…')
  await Circle.sendVoice(await active.stop(), { type: 'attempt', code: current.code })
}

onClick('record', toggleRecording)
onClick('listen', () => new Audio(audioUrl).play())
onClick('start', async () => {
  const language = $('language').value
  status('Writing a new tongue twister…')
  wantedCode = null
  await Circle.send({ type: 'start', language })
})
onClick('start-battle', async () => {
  const language = $('language').value
  status('Writing a tongue twister for the battle…')
  wantedCode = null
  await Circle.send({ type: 'battle', language })
})
onClick('join-battle', async () => {
  const code = $('join-code').value.trim().toUpperCase()
  if (!/^[A-Z0-9]{6}$/.test(code)) throw new Error('A battle code has 6 letters and numbers.')
  status('Joining the battle…')
  wantedCode = null
  await Circle.send({ type: 'join', code })
  $('join-code').value = ''
})
onClick('share', async () => {
  const { points } = best.get(me.id)
  const text = `I scored ${points}% in the Tongue Twister Challenge. Can you beat that?`
  const shared = await Circle.share(text, { code: current.code })
  if (shared) status(`Shared with ${shared.group}.`)
})
$('tab-now').onclick = () => { showsWeek = false; render() }
$('tab-week').onclick = () => { showsWeek = true; render() }
$('join').onsubmit = (e) => e.preventDefault()
onClick('copy', () => {
  // The clipboard API is blocked in isolated pages, so copy the selected text
  getSelection().selectAllChildren($('code'))
  const copied = document.execCommand('copy')
  status(copied ? 'Code copied.' : 'Press Ctrl+C to copy the code.')
})
onClick('invite', async () => {
  await Circle.inviteBot()
  show('needs-bot', false)
  show('new', true)
  botReady = true
  render()
  status('Bot added. Give it a few seconds, then start a tongue twister.')
  await openWanted()
})

/** Asks the bot for the challenge behind a shared message, if this group doesn't have it yet. */
async function openWanted() {
  if (!wantedCode || current || !botReady) return
  status('Opening the challenge…')
  await Circle.send({ type: 'open', code: wantedCode })
}

async function start() {
  const context = await Circle.ready()
  me = context.me
  wantedCode = context.code
  $('group').textContent = `Playing with ${context.group.name}`
  Circle.onMessage((message) => { handle(message, true); render() })
  for (const message of await Circle.getHistory()) handle(message, false)
  loadAudio()
  botReady = context.bot.inGroup
  render()
  show('new', context.bot.inGroup)
  show('needs-bot', !context.bot.inGroup)
  if (!context.bot.inGroup && !context.bot.canInvite) {
    show('needs-bot', false)
    status('Ask a group admin to add the Circle bot.')
  }
  if (current && !isRunning()) status('This challenge is over. You can start a new one.')
  if (Circle.isPreview) {
    Circle.simulateBot({ type: 'started', text: 'कच्चा पापड़, पक्का पापड़', language: 'hindi', ends_at: Date.now() + 3_600_000, code: 'K7M2QX', battle: true })
    Circle.simulateBot({ type: 'score', code: 'K7M2QX', user: me.id, name: 'You', points: 77, comment: 'Good try!', heard: '…' })
    Circle.simulateBot({
      type: 'score', code: 'K7M2QX', user: '@priya:preview', name: 'Priya', points: 84, comment: 'Great!', heard: '…',
      week: [{ name: 'Rohan', points: 97 }, { name: 'Priya', points: 84 }],
    })
    Circle.simulateBot({ type: 'standings', code: 'K7M2QX', counted: 3, final: false, groups: [
      { place: 1, name: 'Hostel Gang', points: 88, players: 3, mine: false },
      { place: 2, name: 'Preview group', points: 28, players: 1, mine: true },
    ] })
    return
  }
  await openWanted()
}

start().catch((e) => status(e.message, true))
