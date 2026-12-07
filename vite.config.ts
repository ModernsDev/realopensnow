import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

export default defineConfig({
  server: { proxy: { '^/api/(forecast|location|regions|observations/(alta|snowbird|niseko|stowe))(/|\\?|$)': { target: 'https://snow.moderns.dev', changeOrigin: true } } },
  plugins: [react()],
})
