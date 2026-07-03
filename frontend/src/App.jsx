import { useCallback, useEffect, useState } from 'react'
import axios from 'axios'
import {
  FiCheck,
  FiCopy,
  FiExternalLink,
  FiMonitor,
  FiPlay,
  FiPower,
  FiRefreshCw,
  FiShield
} from 'react-icons/fi'

const api = axios.create({ baseURL: '/api', timeout: 10000 })

async function writeClipboard(text) {
  if (navigator.clipboard?.writeText) {
    try {
      await navigator.clipboard.writeText(text)
      return true
    } catch {
      // Plain HTTP LAN origins can deny the modern Clipboard API.
    }
  }

  const textarea = document.createElement('textarea')
  textarea.value = text
  textarea.setAttribute('readonly', '')
  textarea.style.position = 'fixed'
  textarea.style.opacity = '0'
  document.body.appendChild(textarea)
  textarea.select()

  const copied = document.execCommand('copy')
  textarea.remove()
  return copied
}

function ActionButton({ children, icon: Icon, onClick, emphasis = false }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className={`flex min-h-11 flex-1 items-center justify-center gap-2 rounded-lg border px-3 text-sm font-medium transition active:scale-[0.98] ${
        emphasis
          ? 'border-accent/35 bg-accent/15 text-teal-100 hover:bg-accent/25'
          : 'border-white/[0.07] bg-white/[0.035] text-slate-200 hover:bg-white/[0.07]'
      }`}
    >
      <Icon className="h-4 w-4" aria-hidden="true" />
      {children}
    </button>
  )
}

function DeviceCard({ device, onWake, onRefresh }) {
  const [copied, setCopied] = useState('')

  const copy = async (label, text) => {
    const copiedToClipboard = await writeClipboard(text)
    if (copiedToClipboard) {
      setCopied(label)
    } else {
      window.prompt('Copy this value:', text)
      setCopied('Copy manually')
    }
    window.setTimeout(() => setCopied(''), 1500)
  }

  const sunshineUrl = `https://${device.ip}:47990`

  return (
    <article className="rounded-2xl border border-white/[0.07] bg-card/90 p-4 shadow-card backdrop-blur">
      <div className="flex items-start justify-between gap-4">
        <div className="flex min-w-0 items-center gap-3">
          <div className="grid h-11 w-11 shrink-0 place-items-center rounded-xl border border-accent/20 bg-accent/10 text-accent">
            <FiMonitor className="h-5 w-5" aria-hidden="true" />
          </div>
          <div className="min-w-0">
            <h2 className="truncate text-lg font-semibold tracking-tight text-white">{device.name}</h2>
            <div className="mt-0.5 flex items-center gap-2 text-sm">
              <span className={`h-2 w-2 rounded-full ${device.online ? 'bg-emerald-400 shadow-[0_0_12px_rgba(52,211,153,.65)]' : 'bg-rose-400/70'}`} />
              <span className={device.online ? 'text-emerald-300' : 'text-slate-400'}>
                {device.online ? 'Online' : 'Offline'}
              </span>
            </div>
          </div>
        </div>
        <button
          type="button"
          onClick={onRefresh}
          aria-label={`Refresh ${device.name}`}
          className="grid h-10 w-10 shrink-0 place-items-center rounded-xl border border-white/[0.07] bg-white/[0.035] text-slate-400 transition hover:text-white active:rotate-45"
        >
          <FiRefreshCw className="h-4 w-4" />
        </button>
      </div>

      <dl className="mt-4 divide-y divide-white/[0.055] border-y border-white/[0.055] text-sm">
        <div className="flex items-center justify-between gap-4 py-3">
          <dt className="text-slate-500">IP Address</dt>
          <dd className="font-mono text-slate-200">{device.ip}</dd>
        </div>
        {device.mac && (
          <div className="flex items-center justify-between gap-4 py-3">
            <dt className="text-slate-500">MAC Address</dt>
            <dd className="truncate font-mono text-xs text-slate-300">{device.mac}</dd>
          </div>
        )}
        <div className="flex items-center justify-between gap-4 py-3">
          <dt className="text-slate-500">Services</dt>
          <dd className="flex flex-wrap justify-end gap-2">
            {device.services.map((service) => (
              <span key={service} className="rounded-md border border-accent/20 bg-accent/10 px-2 py-1 text-xs font-medium text-teal-200">
                {service}
              </span>
            ))}
          </dd>
        </div>
      </dl>

      <div className="mt-4 flex flex-wrap gap-2">
        {device.services.includes('SSH') && (
          <ActionButton icon={FiCopy} onClick={() => copy('SSH copied', `ssh user@${device.ip}`)}>Copy SSH</ActionButton>
        )}
        {device.services.includes('RDP') && (
          <ActionButton icon={FiCopy} onClick={() => copy('RDP IP copied', device.ip)}>Copy RDP IP</ActionButton>
        )}
        {device.services.includes('Sunshine') && (
          <ActionButton icon={FiPlay} emphasis onClick={() => window.open(sunshineUrl, '_blank', 'noopener,noreferrer')}>Sunshine</ActionButton>
        )}
        {device.mac && <ActionButton icon={FiPower} emphasis onClick={onWake}>Wake</ActionButton>}
      </div>
      <div aria-live="polite" className="h-5 pt-2 text-center text-xs text-emerald-300">
        {copied && <span className="inline-flex items-center gap-1"><FiCheck /> {copied}</span>}
      </div>
    </article>
  )
}

export default function App() {
  const [devices, setDevices] = useState([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [notice, setNotice] = useState('')

  const fetchDevices = useCallback(async () => {
    setError('')
    try {
      const response = await api.get('/devices')
      setDevices(response.data)
    } catch {
      setError('The dashboard API is unavailable.')
    } finally {
      setLoading(false)
    }
  }, [])

  const handleWake = async (id) => {
    setNotice('')
    try {
      await api.post(`/devices/${id}/wake`)
      setNotice('Wake-on-LAN packet sent.')
    } catch (requestError) {
      setNotice(requestError.response?.data?.detail || 'Unable to send the Wake-on-LAN packet.')
    }
  }

  useEffect(() => {
    fetchDevices()
    const interval = window.setInterval(fetchDevices, 30000)
    return () => window.clearInterval(interval)
  }, [fetchDevices])

  const wgEasyUrl = `http://${window.location.hostname}:51821`

  return (
    <main className="mx-auto flex min-h-screen w-full max-w-md flex-col px-4 py-6 sm:py-8">
      <header className="mb-6 flex items-start justify-between gap-4">
        <div>
          <h1 className="flex items-center gap-2 text-2xl font-semibold tracking-tight text-white">
            <span className="grid h-8 w-8 place-items-center rounded-full border border-accent/30 bg-accent/10 text-accent">
              <span className="h-3 w-3 rounded-full bg-accent shadow-[0_0_14px_rgba(42,157,157,.7)]" />
            </span>
            Control Room
          </h1>
          <p className="mt-1 text-xs text-slate-500">Home Network · VPN Secured</p>
        </div>
        <a href={wgEasyUrl} target="_blank" rel="noreferrer" className="inline-flex min-h-9 items-center gap-1.5 rounded-full border border-accent/25 bg-accent/10 px-3 text-xs font-medium text-teal-200 transition hover:bg-accent/20">
          <span className="h-1.5 w-1.5 rounded-full bg-emerald-400" />
          VPN
        </a>
      </header>

      <a href={wgEasyUrl} target="_blank" rel="noreferrer" className="mb-6 flex items-center justify-between rounded-xl border border-white/[0.07] bg-card/80 p-3.5 text-sm shadow-card transition hover:border-accent/25">
        <span className="flex items-center gap-2.5 text-slate-300"><FiShield className="text-accent" /> WireGuard Setup</span>
        <span className="flex items-center gap-1.5 text-teal-300">Scan QR / Config <FiExternalLink /></span>
      </a>

      <div className="mb-3 flex items-center justify-between">
        <h2 className="text-sm font-medium text-slate-400">Devices</h2>
        <span className="text-xs text-slate-600">Auto-refresh · 30s</span>
      </div>

      {notice && <div role="status" className="mb-4 rounded-xl border border-accent/20 bg-accent/10 px-3 py-2 text-center text-sm text-teal-100">{notice}</div>}
      {error && <div role="alert" className="mb-4 rounded-xl border border-rose-400/20 bg-rose-400/10 px-3 py-2 text-center text-sm text-rose-200">{error}</div>}

      <section className="space-y-4">
        {loading ? (
          <div className="rounded-2xl border border-white/[0.06] bg-card/70 py-12 text-center text-sm text-slate-500">Loading devices…</div>
        ) : devices.length ? (
          devices.map((device) => (
            <DeviceCard key={device.id} device={device} onWake={() => handleWake(device.id)} onRefresh={fetchDevices} />
          ))
        ) : (
          <div className="rounded-2xl border border-white/[0.06] bg-card/70 py-12 text-center text-sm text-slate-500">No devices configured.</div>
        )}
      </section>

      <footer className="mt-auto pt-10 text-center text-[11px] text-slate-600">
        Accessible only via LAN or VPN · Port 51820 exposed only.
      </footer>
    </main>
  )
}
