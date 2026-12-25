import { useEffect, useReducer, useState, type FormEvent } from 'react'
import { ClientEvent, Preset, RoomEvent, type MatrixClient } from 'matrix-js-sdk'
import { session, signIn, signOut } from './matrix.ts'

export default function App() {
  const [client, setClient] = useState<MatrixClient | null>()
  const [error, setError] = useState('')

  useEffect(() => {
    session.then(setClient, (e) => setError(String(e)))
  }, [])

  if (error) return <p>{error}</p>
  if (client === undefined) return <p>Loading...</p>
  if (client === null) return <button onClick={signIn}>Sign in</button>
  return <Chat client={client} />
}

function Chat({ client }: { client: MatrixClient }) {
  const [roomId, setRoomId] = useState('')
  const [, refresh] = useReducer((n: number) => n + 1, 0)

  // re-render whenever the SDK receives something new
  useEffect(() => {
    const events = [ClientEvent.Sync, RoomEvent.Timeline, RoomEvent.MyMembership, RoomEvent.Name] as const
    events.forEach((e) => client.on(e, refresh))
    refresh()
    return () => events.forEach((e) => void client.off(e, refresh))
  }, [client])

  const room = client.getRoom(roomId)
  const messages = room?.getLiveTimeline().getEvents().filter((e) => e.getType() === 'm.room.message') ?? []

  function submit(action: (value: string) => Promise<unknown>) {
    return (e: FormEvent<HTMLFormElement>) => {
      e.preventDefault()
      const form = e.currentTarget
      const value = String(new FormData(form).get('value')).trim()
      if (!value) return
      action(value).then(() => form.reset(), (err) => alert(String(err)))
    }
  }

  return (
    <>
      <p>
        Signed in as {client.getUserId()} <button onClick={() => signOut(client)}>Sign out</button>
      </p>

      <h2>Circles</h2>
      <ul>
        {client.getRooms().map((r) => (
          <li key={r.roomId}>
            {r.name}{' '}
            {r.getMyMembership() === 'invite' ? (
              <button onClick={() => client.joinRoom(r.roomId)}>Accept invite</button>
            ) : (
              <button onClick={() => setRoomId(r.roomId)}>Open</button>
            )}
          </li>
        ))}
      </ul>
      <form onSubmit={submit((name) => client.createRoom({ name, preset: Preset.PrivateChat }))}>
        <input name="value" placeholder="New circle name" />
        <button>Create</button>
      </form>

      {room && (
        <>
          <h2>{room.name}</h2>
          <ul>
            {messages.map((m) => (
              <li key={m.getId()}>
                <b>{m.getSender()}</b>: {m.getContent().body}
              </li>
            ))}
          </ul>
          <form onSubmit={submit((text) => client.sendTextMessage(room.roomId, text))}>
            <input name="value" placeholder="Message" />
            <button>Send</button>
          </form>
          <form onSubmit={submit((userId) => client.invite(room.roomId, userId))}>
            <input name="value" placeholder="@name:circle.local" />
            <button>Invite</button>
          </form>
        </>
      )}
    </>
  )
}
