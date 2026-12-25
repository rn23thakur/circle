import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

export default defineConfig({
  plugins: [react()],
  // Synapse only redirects back to this port without asking first
  server: { port: 5180, strictPort: true },
})
