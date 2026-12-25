import { createClient, type MatrixClient } from 'matrix-js-sdk'

const baseUrl = 'http://localhost:8008'
const key = 'circle-session'

export function signIn() {
  const client = createClient({ baseUrl })
  window.location.href = client.getSsoLoginUrl(`${window.location.origin}/`, 'sso', 'oidc-auth0')
}

async function start(): Promise<MatrixClient | null> {
  const url = new URL(window.location.href)
  const loginToken = url.searchParams.get('loginToken')
  if (loginToken) {
    url.searchParams.delete('loginToken')
    window.history.replaceState(null, '', url)
    const res = await createClient({ baseUrl }).loginRequest({ type: 'm.login.token', token: loginToken })
    localStorage.setItem(
      key,
      JSON.stringify({ accessToken: res.access_token, userId: res.user_id, deviceId: res.device_id }),
    )
  }

  const saved = localStorage.getItem(key)
  if (!saved) return null
  const client = createClient({ baseUrl, ...JSON.parse(saved) })
  await client.startClient({ initialSyncLimit: 20 })
  return client
}

// started once, outside React, so the one-time login token is only used once
export const session = start()

export async function signOut(client: MatrixClient) {
  await client.logout(true)
  localStorage.removeItem(key)
  window.location.reload()
}
