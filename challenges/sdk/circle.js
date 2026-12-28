// Circle challenge SDK. Lets a challenge screen talk to the Circle app.
// See challenges/README.md. Load it with: <script src="../sdk/circle.js"></script>
(() => {
  const token = location.hash.slice(1)
  const embedded = window.parent !== window && token !== ''
  const pending = new Map()
  const listeners = new Set()
  const stringsUrl = new URL('strings/', document.currentScript.src)
  let strings = {}
  let nextId = 1

  window.addEventListener('message', (e) => {
    if (e.source !== window.parent || typeof e.data !== 'string') return
    let message
    try { message = JSON.parse(e.data) } catch { return }
    if (message?.circle !== token) return
    if (message.event === 'message') return emit(message.data)
    const call = pending.get(message.id)
    if (!call) return
    pending.delete(message.id)
    message.error ? call.reject(new Error(message.error)) : call.resolve(message.result)
  })

  const emit = (message) => listeners.forEach((listener) => listener(message))

  function call(method, params = {}) {
    if (!embedded) return preview(method, params)
    return new Promise((resolve, reject) => {
      const id = nextId++
      pending.set(id, { resolve, reject })
      window.parent.postMessage(JSON.stringify({ circle: token, id, method, params }), '*')
    })
  }

  // Preview mode: the page was opened on its own, so there is no app to talk to.
  // Messages you send come straight back, and Circle.simulateBot() fakes the bot.
  const previewUser = { id: '@you:preview', name: 'You' }
  const previewBot = { id: '@circle-bot:preview', inGroup: true, canInvite: true }
  async function preview(method, params) {
    const receive = () => setTimeout(() => emit({
      id: String(nextId++), sender: previewUser.id, fromBot: false, time: Date.now(),
      data: params.data ?? {},
    }))
    switch (method) {
      case 'getContext': return {
        challenge: { id: 'preview', title: document.title }, group: { id: '!preview', name: 'Preview group' },
        me: previewUser, bot: previewBot, darkMode: matchMedia('(prefers-color-scheme: dark)').matches,
        code: new URLSearchParams(location.search).get('code'),
        language: new URLSearchParams(location.search).get('language') ?? 'en',
      }
      case 'getHistory': return []
      case 'send': case 'sendVoice': return receive()
      case 'share': return { group: 'Preview group' }
      case 'inviteBot': case 'startRecording': return null
      case 'stopRecording': return { base64: '', mimeType: 'audio/webm' }
      default: throw new Error('Not available in preview')
    }
  }

  /** Texts in the user's language. What isn't translated yet stays English. */
  async function loadStrings(language) {
    const load = (code) => fetch(new URL(`${code}.json`, stringsUrl)).then((r) => (r.ok ? r.json() : {}), () => ({}))
    const [english, own] = await Promise.all([load('en'), language === 'en' ? {} : load(language)])
    strings = { ...english, ...own }
  }

  const toBase64 = (blob) => new Promise((resolve, reject) => {
    const reader = new FileReader()
    reader.onload = () => resolve(reader.result.split(',')[1])
    reader.onerror = () => reject(reader.error)
    reader.readAsDataURL(blob)
  })

  window.Circle = {
    isPreview: !embedded,

    /** Who is playing, in which group, and whether the bot is there. Also applies dark mode. */
    async ready() {
      const context = await call('getContext')
      document.documentElement.dataset.theme = context.darkMode ? 'dark' : 'light'
      context.language ??= 'en'
      document.documentElement.lang = context.language
      await loadStrings(context.language)
      for (const element of document.querySelectorAll('[data-t]')) element.textContent = Circle.t(element.dataset.t)
      return context
    },

    /** The text for `key` in sdk/strings/, for example t('shared', { group: 'Family' }). */
    t: (key, values = {}) =>
      (strings[key] ?? key).replace(/\{(\w+)\}/g, (code, name) => values[name] ?? code),

    /** Earlier messages of this challenge in this group, oldest first. */
    getHistory: () => call('getHistory'),

    /** Runs `listener` for each new message of this challenge. Returns a function that stops it. */
    onMessage(listener) {
      listeners.add(listener)
      return () => listeners.delete(listener)
    },

    /** Sends `data` to everyone's screens in this group. It doesn't show in the chat. */
    send: (data = {}) => call('send', { data }),

    /**
     * Lets the user pick one of their groups and posts `text` there, with a button that opens
     * this challenge. If `data` has a `code`, `ready()` gives it to whoever uses the button.
     * Returns `{ group }` with the group's name, or null if the user cancelled.
     */
    share: (text, data = {}) => call('share', { text, data }),

    /** Sends a recording to the screens and the bot, for example the result of `record()`. */
    async sendVoice({ blob, durationMs }, data = {}) {
      return call('sendVoice', { base64: await toBase64(blob), mimeType: blob.type, durationMs, data })
    },

    /** Returns a URL for the audio of a message, for use in `new Audio(url)`. */
    async getAudio(eventId) {
      const { base64, mimeType } = await call('getAudio', { eventId })
      return `data:${mimeType};base64,${base64}`
    },

    inviteBot: () => call('inviteBot'),

    /**
     * Starts the microphone. Call `stop()` for `{ blob, durationMs }`, or `cancel()`.
     * The app does the recording, because browsers block the microphone in isolated pages.
     */
    async record() {
      const startedAt = Date.now()
      await call('startRecording')
      return {
        async stop() {
          const { base64, mimeType } = await call('stopRecording')
          const bytes = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0))
          return { blob: new Blob([bytes], { type: mimeType }), durationMs: Date.now() - startedAt }
        },
        async cancel() { await call('stopRecording') },
      }
    },

    /** Preview only: pretend the bot sent this, to test your screen without a server. */
    simulateBot(data) {
      if (embedded) return
      emit({ id: String(nextId++), sender: previewBot.id, fromBot: true, time: Date.now(), data })
    },
  }
})()
