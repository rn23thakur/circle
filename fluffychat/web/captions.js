// Live captions in calls: sends the user's own microphone to the caption service
// (circle-backend/captions.py) and passes on the text that comes back.
// Used by lib/circle/captions/caption_engine_web.dart.
(function () {
  const RATE = 16000
  const RETRY_MS = 5000

  // Turns the microphone into 16 kHz, 16 bit frames of 100 ms
  const WORKLET = `
    registerProcessor('circle-captions', class extends AudioWorkletProcessor {
      constructor() {
        super()
        this.frame = new Int16Array(${RATE / 10})
        this.length = this.sum = this.count = this.position = 0
      }
      process([input]) {
        for (const sample of input[0] || []) {
          // Average the samples that fall into one output sample
          this.sum += sample
          this.count++
          this.position += ${RATE}
          if (this.position < sampleRate) continue
          this.position -= sampleRate
          const value = Math.max(-1, Math.min(1, this.sum / this.count))
          this.sum = this.count = 0
          this.frame[this.length++] = value * 32767
          if (this.length === this.frame.length) {
            this.port.postMessage(this.frame.slice().buffer)
            this.length = 0
          }
        }
        return true
      }
    })`

  class Captions {
    constructor(token, onMessage) {
      this.token = token
      this.onMessage = onMessage
      this.languages = '[]'
      this.track = null
      this.socket = null
      this.audio = null
      this.closed = false
    }

    // languages: a JSON list of the languages the others want to read
    setLanguages(languages) {
      if (languages === this.languages) return
      this.languages = languages
      if (this.isOpen) this.socket.send(`{"languages":${languages}}`)
    }

    get isOpen() {
      return this.socket !== null && this.socket.readyState === WebSocket.OPEN
    }

    // Null while the microphone is off or nobody wants captions
    async setTrack(track) {
      if (track === this.track) return
      this.track = track
      const old = this.audio
      this.audio = null
      if (old) {
        old.close()
        // Silence, so that the last sentence is finished
        if (this.isOpen) for (let i = 0; i < 12; i++) this.socket.send(new Int16Array(RATE / 10))
      }
      if (!track || this.closed) return

      this.connect()
      const audio = (this.audio = new AudioContext())
      const url = URL.createObjectURL(new Blob([WORKLET], { type: 'text/javascript' }))
      try {
        await audio.audioWorklet.addModule(url)
        if (this.audio !== audio) return // changed again meanwhile
        const worklet = new AudioWorkletNode(audio, 'circle-captions', { numberOfOutputs: 0, channelCount: 1, channelCountMode: 'explicit' })
        worklet.port.onmessage = ({ data }) => {
          if (this.audio === audio && this.isOpen) this.socket.send(data)
        }
        audio.createMediaStreamSource(new MediaStream([track])).connect(worklet)
        await audio.resume()
      } catch (error) {
        console.warn('Captions: no microphone', error)
      } finally {
        URL.revokeObjectURL(url)
      }
    }

    connect() {
      if (this.closed || this.socket) return
      const socket = new WebSocket(`${location.origin.replace(/^http/, 'ws')}/captions`)
      this.socket = socket
      socket.onopen = () => socket.send(`{"token":${JSON.stringify(this.token)},"languages":${this.languages}}`)
      socket.onmessage = ({ data }) => this.onMessage(data)
      socket.onclose = ({ code }) => {
        this.socket = null
        if (this.closed) return
        this.onMessage('{"error":"unavailable"}')
        // 4001 means the token was refused, so trying again can't help
        if (code !== 4001) setTimeout(() => this.track && this.connect(), RETRY_MS)
      }
    }

    close() {
      this.closed = true
      this.track = null
      if (this.audio) this.audio.close()
      this.audio = null
      if (this.socket) this.socket.close()
    }
  }

  window.circleCaptions = (token, onMessage) => new Captions(token, onMessage)
})()
