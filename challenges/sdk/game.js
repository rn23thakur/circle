// What all of Circle's own games share: rounds, recording, result, sharing, leaderboards and
// group battles. A game only adds its #play card and passes what is special about it:
//
//   startGame({
//     id: 'name-it',           // its folder
//     tries: 3,                // as in circle-backend/challenges
//     perLanguage: false,      // whether a round is in one language that the starter chooses
//     unit: '',                // after the points of a round, for example '%'
//     onRound(round) {},       // a new round, or null
//     onResult(data, isLive) {}, // the player's own score message
//     onMessage(data, message, isLive) {}, // the bot's other messages for this round
//     onRender(state) {},      // after every change. state: { running, played, triesLeft, began }
//     preview() {},            // plays the bot when the page is opened on its own
//   })
//
// See circle-backend/challenges/game.py for the bot's side.
const LANGUAGE_NAMES = {
  hi: 'hindi', en: 'english', mr: 'marathi', bn: 'bengali', ta: 'tamil', te: 'telugu',
  kn: 'kannada', ml: 'malayalam', gu: 'gujarati', pa: 'punjabi',
}
const OWN_NAMES = {
  hi: 'हिन्दी', en: 'English', mr: 'मराठी', bn: 'বাংলা', ta: 'தமிழ்', te: 'తెలుగు',
  kn: 'ಕನ್ನಡ', ml: 'മലയാളം', gu: 'ગુજરાતી', pa: 'ਪੰਜਾਬੀ',
}

const $ = (id) => document.getElementById(id)
const show = (id, visible) => { $(id).hidden = !visible }
const reducesMotion = () => matchMedia('(prefers-reduced-motion: reduce)').matches

/** Creates an element: el('p', { className: 'muted' }, 'Hello'). */
function el(tag, properties = {}, ...children) {
  const element = Object.assign(document.createElement(tag), properties)
  element.append(...children)
  return element
}

const BEFORE = `
  <section class="card" id="needs-bot" hidden>
    <h2 class="row"><i class="icon icon-bot" aria-hidden="true"></i><span data-t="add-bot-title"></span></h2>
    <p data-t="add-bot-text"></p>
    <button class="primary" id="invite"><i class="icon icon-add" aria-hidden="true"></i><span data-t="add-bot"></span></button>
  </section>`

const AFTER = `
  <section class="card" id="result" hidden aria-live="polite">
    <div class="score">
      <svg viewBox="0 0 100 100" aria-hidden="true"><circle cx="50" cy="50" r="44"/><circle id="ring" cx="50" cy="50" r="44" pathLength="100"/></svg>
      <p id="points"></p>
    </div>
    <p id="comment"></p>
    <div class="muted" id="details"></div>
  </section>
  <button id="share" hidden><i class="icon icon-share" aria-hidden="true"></i><span data-t="share-score"></span></button>
  <p id="status" role="status" class="muted"></p>`

const SIDE = `
  <section class="card" id="new" hidden>
    <h2 data-t="new-round"></h2>
    <div class="row"><select id="language" hidden></select><button id="start" data-t="start-everyone"></button></div>
  </section>
  <section class="card" id="in-battle" hidden>
    <h2 class="row"><i class="icon icon-battle" aria-hidden="true"></i><span data-t="battle-code"></span></h2>
    <p id="code"></p>
    <button id="copy" data-t="copy-code"></button>
    <p class="muted" data-t="battle-code-text"></p>
  </section>
  <section class="card" id="battle" hidden>
    <h2 class="row"><i class="icon icon-battle" aria-hidden="true"></i><span data-t="battle"></span></h2>
    <p class="muted" data-t="battle-text"></p>
    <button id="start-battle" data-t="start-battle"></button>
    <form class="row" id="join">
      <input id="join-code" maxlength="6" autocomplete="off" spellcheck="false">
      <button id="join-battle" data-t="join"></button>
    </form>
  </section>
  <div class="boards">
    <section class="card" id="board" hidden>
      <h2 class="row"><i class="icon icon-challenge" aria-hidden="true"></i><span data-t="this-group"></span></h2>
      <div class="row tabs">
        <button id="tab-now" aria-pressed="true" data-t="this-challenge"></button>
        <button id="tab-week" aria-pressed="false" data-t="this-week"></button>
      </div>
      <ol id="scores"></ol>
      <p class="muted" id="week-note" data-t="week-text"></p>
    </section>
    <section class="card" id="battle-board" hidden>
      <h2 class="row"><i class="icon icon-battle" aria-hidden="true"></i><span data-t="between-groups"></span></h2>
      <ol id="battle-scores"></ol>
      <p class="muted" id="battle-note"></p>
    </section>
  </div>`

function status(text, isError = false) {
  $('status').textContent = text
  $('status').className = isError ? 'error' : 'muted'
}

/** Runs a button's action, disabling it meanwhile and showing any error. */
function onClick(id, action) {
  $(id).onclick = async () => {
    $(id).disabled = true
    try { await action() } catch (e) { status(e.message, true) } finally { $(id).disabled = false }
  }
}

/** The bot's texts are translated here. Those from older versions are plain text. */
function botText(say) {
  if (typeof say === 'string') return say
  const values = { ...say.values }
  const titles = { 'Tongue Twister': 'tongue-twister', 'Name It': 'name-it', 'Quick Quiz': 'quick-quiz' }
  if (values.game in titles) values.game = Circle.t(`${titles[values.game]}.title`)
  return strings(`bot.${say.say}`, values) ?? say.text
}

function strings(key, values) {
  const text = Circle.t(key, values)
  return text === key ? null : text
}

/** One line of a leaderboard. */
function boardRow({ place, name, detail, points, mine }) {
  const rank = place <= 3
    ? el('i', { className: `icon icon-rank-${place}`, role: 'img', ariaLabel: Circle.t('place', { place }) })
    : el('span', { className: 'place' }, String(place))
  const who = el('span', {}, name, ...(detail ? [el('small', {}, detail)] : []))
  return el('li', { className: mine ? 'mine' : '' }, rank, who, el('strong', {}, points))
}

/** Adds places to rows that are sorted by points. Equal points share a place. */
const withPlaces = (rows) => rows.map((row) => ({
  ...row, place: 1 + rows.findIndex(({ points }) => points === row.points),
}))

async function startGame(game) {
  const main = document.querySelector('main')
  const column = main.querySelector('.column')
  column.insertAdjacentHTML('afterbegin', BEFORE)
  column.insertAdjacentHTML('beforeend', AFTER)
  main.append(el('div', { className: 'column', innerHTML: SIDE }))

  const context = await Circle.ready().catch((e) => status(e.message, true))
  if (!context) return
  const { me } = context
  const language = LANGUAGE_NAMES[context.language] ?? 'english'

  let wantedCode = context.code // set when opened from a message in the group
  let current = null // the running round, from the bot's "started" message
  let best = new Map() // user ID -> { name, points }
  let used = 0 // tries
  let began = false
  let battle = null // the group battle's latest "standings" message
  let week = [] // this week's best scores of all games in this group
  let showsWeek = false
  let botReady = context.bot.inGroup
  let countTimer

  const isRunning = () => current !== null && current.ends_at > Date.now()

  /** Counts the score up while the ring fills. */
  function showScore({ points, comment }) {
    const duration = reducesMotion() ? 0 : 600
    const begin = performance.now()
    clearInterval(countTimer)
    const step = () => {
      const progress = duration ? Math.min(1, (performance.now() - begin) / duration) : 1
      $('points').textContent = `${Math.round(points * progress)}${game.unit ?? ''}`
      if (progress === 1) clearInterval(countTimer)
    }
    countTimer = setInterval(step, 30)
    step()
    $('ring').style.strokeDasharray = '0 100'
    $('comment').textContent = botText(comment)
    show('result', true)
    requestAnimationFrame(() => requestAnimationFrame(() => {
      $('ring').style.strokeDasharray = `${points} 100`
    }))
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
      points: `${group.points}${game.unit ?? ''}`,
      name: group.mine ? Circle.t('your-group', { group: group.name }) : group.name,
      detail: Circle.t('played', { count: group.players, all: counted }),
    })))
    const winners = groups.filter((group) => group.place === 1 && group.points > 0)
    $('battle-note').textContent =
      groups.length === 1 ? Circle.t(final ? 'no-other-group' : 'waiting-group')
      : !final ? Circle.t('average', { count: counted })
      : winners.length === 0 ? Circle.t('nobody-scored')
      : winners.length === 1 ? Circle.t('wins', { group: winners[0].name })
      : Circle.t('tie', { groups: winners.map((group) => group.name).join(', ') })
  }

  function render() {
    const running = isRunning()
    renderBattle(running)
    show('play', running)
    show('board', (running && best.size > 0) || week.length > 0)
    show('share', running && best.has(me.id))
    show('week-note', showsWeek)
    $('tab-now').ariaPressed = !showsWeek
    $('tab-week').ariaPressed = showsWeek
    const rows = showsWeek
      ? week.map((row) => ({ ...row, detail: row.games ? Circle.t('games-played', { count: row.games }) : '' }))
      : [...best.values()].sort((a, b) => b.points - a.points)
    $('scores').replaceChildren(...withPlaces(rows).map((row) => boardRow({
      place: row.place, name: row.name, detail: row.detail,
      points: `${row.points}${showsWeek ? '' : game.unit ?? ''}`,
    })))
    game.onRender?.({ running, played: used > 0, triesLeft: Math.max(0, game.tries - used), began })
  }

  function setRound(round, isLive) {
    current = round
    best = new Map()
    battle = null
    used = 0
    began = false
    if (isLive) { show('result', false); status('') }
    game.onRound(round)
  }

  function handle(message, isLive) {
    if (!message.fromBot) return // only the bot decides scores
    const { data } = message
    if (data.type === 'score' && data.week) week = data.week
    if (data.type === 'state') return handleState(data)
    // A group can have several rounds. Everything except these two belongs to one of them.
    if (!['started', 'notice'].includes(data.type) && data.code !== current?.code) return
    switch (data.type) {
      case 'started':
        if (wantedCode ? data.code !== wantedCode : data.shared && isRunning()) return
        setRound(data, isLive)
        break
      case 'score':
        if (data.points > (best.get(data.user)?.points ?? -1)) best.set(data.user, data)
        if (data.user !== me.id) break
        used = data.tries ?? used + 1
        game.onResult?.(data, isLive)
        if (isLive || game.tries === 1) showScore(data)
        if (isLive) status('')
        break
      case 'standings':
        battle = data
        break
      case 'notice':
        if (isLive && (!data.user || data.user === me.id)) {
          status(data.say ? botText(data) : data.text)
          game.onNotice?.()
        }
        break
      default:
        game.onMessage?.(data, message, isLive)
    }
  }

  /** The bot's answer to "hello", in case the history was too short. */
  function handleState(data) {
    if (data.user !== me.id) return
    week = data.week
    if (!data.round || (current && isRunning() && current.code !== data.round.code)) return
    if (current?.code !== data.round.code) setRound(data.round, false)
    for (const row of data.best) {
      if (row.points > (best.get(row.user)?.points ?? -1)) best.set(row.user, row)
    }
    used = Math.max(used, data.tries)
    began ||= data.began
  }

  /** Asks the bot for the round behind a shared message, if this group doesn't have it yet. */
  async function openWanted() {
    if (!wantedCode || current || !botReady) return
    status(Circle.t('opening'))
    await Circle.send({ type: 'open', code: wantedCode })
  }

  // Buttons

  const chosen = () => (game.perLanguage ? $('language').value : language)
  onClick('start', async () => {
    status(Circle.t('starting'))
    wantedCode = null
    await Circle.send({ type: 'start', language: chosen() })
  })
  onClick('start-battle', async () => {
    status(Circle.t('starting'))
    wantedCode = null
    await Circle.send({ type: 'battle', language: chosen() })
  })
  onClick('join-battle', async () => {
    const code = $('join-code').value.trim().toUpperCase()
    if (!/^[A-Z0-9]{6}$/.test(code)) throw new Error(Circle.t('bad-code'))
    status(Circle.t('joining'))
    wantedCode = null
    await Circle.send({ type: 'join', code })
    $('join-code').value = ''
  })
  $('join').onsubmit = (e) => e.preventDefault()
  onClick('share', async () => {
    const { points } = best.get(me.id)
    const shared = await Circle.share(Circle.t(`share-${game.id}`, { points }), { code: current.code })
    if (shared) status(Circle.t('shared', shared))
  })
  $('tab-now').onclick = () => { showsWeek = false; render() }
  $('tab-week').onclick = () => { showsWeek = true; render() }
  onClick('copy', () => {
    // The clipboard API is blocked in isolated pages, so copy the selected text
    getSelection().selectAllChildren($('code'))
    status(Circle.t(document.execCommand('copy') ? 'copied' : 'copy-by-key'))
  })
  onClick('invite', async () => {
    await Circle.inviteBot()
    show('needs-bot', false)
    show('new', true)
    botReady = true
    render()
    status(Circle.t('bot-added'))
    await openWanted()
  })

  // Start

  $('join-code').placeholder = $('join-code').ariaLabel = Circle.t('enter-code')
  $('language').ariaLabel = Circle.t('language')
  $('language').append(...Object.entries(LANGUAGE_NAMES).map(([code, value]) => (
    el('option', { value, selected: value === language, lang: code }, OWN_NAMES[code]))))
  show('language', game.perLanguage === true)

  Object.assign(game, {
    language,
    me: me.id,
    /** Sends a try. `recording` is optional. */
    async attempt(data, recording) {
      const attempt = { ...data, type: 'attempt', code: current.code, language }
      await (recording ? Circle.sendVoice(recording, attempt) : Circle.send(attempt))
    },
    send: (data) => Circle.send({ ...data, code: current.code, language }),
    hideResult: () => show('result', false),
  })

  Circle.onMessage((message) => { handle(message, true); render() })
  for (const message of await Circle.getHistory()) handle(message, false)
  if (current && !isRunning()) status(Circle.t('round-over'))
  render()
  show('new', botReady)
  show('needs-bot', !botReady && context.bot.canInvite)
  if (!botReady && !context.bot.canInvite) status(Circle.t('ask-admin'))
  if (Circle.isPreview) return game.preview?.(me)
  if (botReady) await Circle.send({ type: 'hello', ...(wantedCode ? { code: wantedCode } : {}) })
  await openWanted()
}

/**
 * A record button. `onStart` runs when the microphone is on, `onStop` gets the recording.
 * Stops by itself after `seconds`; `onSecond` gets how many are left.
 */
function makeRecorder({ seconds, onStart, onSecond, onStop }) {
  let recording = null
  let timer

  function set(on) {
    $('record').classList.toggle('recording', on)
    $('record').querySelector('i').className = `icon icon-${on ? 'stop' : 'record'}`
    $('record').querySelector('span').textContent = Circle.t(on ? 'stop' : 'record')
  }

  onClick('record', async () => {
    if (recording) {
      clearInterval(timer)
      const active = recording
      recording = null
      set(false)
      status(Circle.t('checking'))
      await onStop(await active.stop())
      return
    }
    try {
      recording = await Circle.record()
    } catch {
      throw new Error(Circle.t('allow-mic'))
    }
    set(true)
    onStart?.()
    const endsAt = Date.now() + seconds * 1000
    onSecond?.(seconds)
    timer = setInterval(() => {
      const left = Math.ceil((endsAt - Date.now()) / 1000)
      if (left <= 0) $('record').click()
      else onSecond?.(left)
    }, 250)
  })
}
