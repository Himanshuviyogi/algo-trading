import { WorkspaceHeading, MetricRail, RecordWorkspace } from '@/components/ui/Workspace'
import { useState } from 'react'
import {
  collection, query, getDocs, doc, addDoc, updateDoc, deleteDoc,
  serverTimestamp, orderBy, where, limit, writeBatch, getDoc, deleteField,
} from 'firebase/firestore'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import {
  Network, Plus, X, Check, Ban, Clock,
  Copy, Trash2, UserCheck, UserX, AlertTriangle,
  CheckCircle2, RefreshCw, Search, ArrowLeftRight, Users,
} from 'lucide-react'
import { db } from '@/lib/firebase'
import { fmtDate, cn } from '@/lib/utils'
import { invalidateUserCache } from '@/lib/priceServer'
import Badge from '@/components/ui/Badge'
import Button from '@/components/ui/Button'

// ── Types ─────────────────────────────────────────────────────────────────────

type IpStatus = 'free' | 'assigned' | 'reserved'

interface IpEntry {
  id:             string
  ip:             string
  label?:         string
  status:         IpStatus
  assigned_to:    string | null
  assigned_at:    unknown
  created_at:     unknown
  proxy_host?:    string
  proxy_port?:    number
  proxy_username?: string
  proxy_password?: string
  proxy_protocol?: string
  userName?:      string
  userPhone?:     string
}

interface IpRequest {
  id:           string
  user_id:      string
  status:       'pending' | 'approved' | 'rejected'
  requested_at: unknown
  resolved_at:  unknown
  note?:        string
  userName?:    string
  userPhone?:   string
  assignedIp?:  string
}

interface UserEntry {
  id:              string
  name?:           string
  phone_number?:   string
  created_at:      unknown
  assigned_ip?:    string
  assigned_ip_id?: string
  proxy_host?:     string
  proxy_port?:     number
  proxy_username?: string
  proxy_password?: string
  proxy_protocol?: string
  proxy_ip?:       string
  // enriched from ip_pool doc
  assigned_at?:    unknown
}

// ── Pagination ────────────────────────────────────────────────────────────────

const PAGE_SIZE = 20

// ── Helpers ───────────────────────────────────────────────────────────────────

function fmtRelative(ts: unknown): string {
  if (!ts) return '—'
  const d = (ts as any)?.toDate ? (ts as any).toDate() : new Date(ts as any)
  const diff = Date.now() - d.getTime()
  const mins = Math.floor(diff / 60000)
  const hrs  = Math.floor(diff / 3600000)
  const days = Math.floor(diff / 86400000)
  if (mins < 1)  return 'just now'
  if (mins < 60) return `${mins}m ago`
  if (hrs  < 24) return `${hrs}h ago`
  if (days < 30) return `${days}d ago`
  return fmtDate(ts as any)
}

function Row({ label, value, mono }: { label: string; value: string; mono?: boolean }) {
  return (
    <div className="flex justify-between gap-4">
      <span className="text-[hsl(var(--muted-foreground))]">{label}</span>
      <span className={cn('text-right text-[hsl(var(--foreground))]', mono && 'font-mono text-xs')}>{value}</span>
    </div>
  )
}

function copyToClipboard(text: string) {
  navigator.clipboard.writeText(text).catch(() => {})
}

// ── Firestore helpers ─────────────────────────────────────────────────────────

async function fetchIpPool(): Promise<IpEntry[]> {
  const snap = await getDocs(
    query(collection(db, 'ip_pool'), orderBy('created_at', 'desc'))
  )
  const entries: IpEntry[] = await Promise.all(
    snap.docs.map(async (d) => {
      const data = d.data()
      let userName: string | undefined
      let userPhone: string | undefined
      if (data.assigned_to) {
        try {
          const userSnap = await getDoc(doc(db, 'users', data.assigned_to))
          if (userSnap.exists()) {
            const u = userSnap.data()
            userName  = u.name  || undefined
            userPhone = u.phone_number || undefined
          }
        } catch { /* non-critical */ }
      }
      return {
        id:             d.id,
        ip:             data.ip             as string,
        label:          data.label          as string | undefined,
        status:         data.status         as IpStatus,
        assigned_to:    data.assigned_to    as string | null,
        assigned_at:    data.assigned_at,
        created_at:     data.created_at,
        proxy_host:     data.proxy_host     as string | undefined,
        proxy_port:     data.proxy_port     as number | undefined,
        proxy_username: data.proxy_username as string | undefined,
        proxy_password: data.proxy_password as string | undefined,
        proxy_protocol: data.proxy_protocol as string | undefined,
        userName,
        userPhone,
      }
    })
  )
  return entries
}

async function fetchIpRequests(): Promise<IpRequest[]> {
  const snap = await getDocs(
    query(
      collection(db, 'ip_requests'),
      orderBy('requested_at', 'desc'),
      limit(100),
    )
  )
  return Promise.all(
    snap.docs.map(async (d) => {
      const data = d.data()
      let userName: string | undefined
      let userPhone: string | undefined
      let assignedIp: string | undefined
      if (data.user_id) {
        try {
          const userSnap = await getDoc(doc(db, 'users', data.user_id))
          if (userSnap.exists()) {
            const u = userSnap.data()
            userName  = u.name         || undefined
            userPhone = u.phone_number || undefined
          }
        } catch { /* non-critical */ }
      }
      if (data.assigned_ip_id) {
        try {
          const ipSnap = await getDoc(doc(db, 'ip_pool', data.assigned_ip_id))
          if (ipSnap.exists()) assignedIp = ipSnap.data().ip as string
        } catch { /* non-critical */ }
      }
      return {
        id:           d.id,
        user_id:      data.user_id      as string,
        status:       data.status       as IpRequest['status'],
        requested_at: data.requested_at,
        resolved_at:  data.resolved_at,
        note:         data.note         as string | undefined,
        userName,
        userPhone,
        assignedIp,
      }
    })
  )
}

async function fetchUsers(): Promise<UserEntry[]> {
  const snap = await getDocs(
    query(collection(db, 'users'), orderBy('created_at', 'desc'), limit(200))
  )
  const entries: UserEntry[] = await Promise.all(
    snap.docs.map(async (d) => {
      const data = d.data()
      let assigned_at: unknown = undefined
      if (data.assigned_ip_id) {
        try {
          const ipSnap = await getDoc(doc(db, 'ip_pool', data.assigned_ip_id))
          if (ipSnap.exists()) {
            assigned_at = ipSnap.data().assigned_at
          }
        } catch { /* non-critical */ }
      }
      return {
        id:              d.id,
        name:            data.name            as string | undefined,
        phone_number:    data.phone_number    as string | undefined,
        created_at:      data.created_at,
        assigned_ip:     data.assigned_ip     as string | undefined,
        assigned_ip_id:  data.assigned_ip_id  as string | undefined,
        proxy_host:      data.proxy_host      as string | undefined,
        proxy_port:      data.proxy_port      as number | undefined,
        proxy_username:  data.proxy_username  as string | undefined,
        proxy_password:  data.proxy_password  as string | undefined,
        proxy_protocol:  data.proxy_protocol  as string | undefined,
        proxy_ip:        data.proxy_ip        as string | undefined,
        assigned_at,
      }
    })
  )
  return entries
}

// IPv6-safe: pool rows written before this fix may carry bracketed hosts/IPs
// ("[2a0:…]"). Strip brackets whenever copying pool values onto a user doc —
// the price server adds brackets itself only when building proxy URLs.
const stripIpBrackets = (s?: string | null) =>
  (s ?? '').toString().trim().replace(/^\[/, '').replace(/\]$/, '') || null

// ── Proxy URL parser ──────────────────────────────────────────────────────────
function parseProxyUrl(raw: string): {
  protocol: string; username: string; password: string
  host: string; port: number; egressIp: string
} | null {
  try {
    const url = new URL(raw.trim())
    const protocol = url.protocol.replace(':', '')
    const username = decodeURIComponent(url.username)
    const password = decodeURIComponent(url.password)
    // WHATWG URLs serialize IPv6 hosts WITH brackets ("[2a0:…]"). Strip them —
    // proxy_host and ip are stored bracket-free; the price server brackets
    // IPv6 hosts itself when building proxy agent URLs.
    const host     = url.hostname.replace(/^\[/, '').replace(/\]$/, '')
    const port     = parseInt(url.port, 10)
    if (!host || !port || !username || !password) return null
    return { protocol, username, password, host, port, egressIp: host }
  } catch { return null }
}

// ── Add IP Modal ──────────────────────────────────────────────────────────────

function AddIpModal({ onClose }: { onClose: () => void }) {
  const qc = useQueryClient()
  const [proxyUrl,  setProxyUrl]  = useState('')
  const [egressIp,  setEgressIp]  = useState('')
  const [label,     setLabel]     = useState('')
  const [toast,     setToast]     = useState<{ ok: boolean; msg: string } | null>(null)

  const isValidIp = (s: string) => /^(\d{1,3}\.){3}\d{1,3}$/.test(s) || s.includes(':')

  // Auto-fill egress IP from URL when host is a plain IP
  const preview = proxyUrl.trim() ? parseProxyUrl(proxyUrl) : null
  const autoIp  = preview && isValidIp(preview.host) ? preview.host : ''

  // Effective egress IP — manual field takes priority, then auto-filled
  const effectiveEgressIp = egressIp.trim() || autoIp

  const save = useMutation({
    mutationFn: async () => {
      const parsed = parseProxyUrl(proxyUrl)
      if (!parsed) throw new Error('Invalid proxy URL — expected: http://user:pass@host:port')

      const { protocol, username, password, host, port } = parsed
      // Bracket-free forms everywhere — IPv6 literals must not carry "[ ]"
      // into Firestore: the price server adds brackets only where URLs need them.
      const stripBrackets = (s: string) => s.trim().replace(/^\[/, '').replace(/\]$/, '')
      const finalIp = stripBrackets(egressIp) || autoIp

      if (!finalIp) throw new Error('Enter the Egress IP — it is the IPv6 address shown on TrueIP portal')
      if (!isValidIp(finalIp)) throw new Error(`Invalid egress IP: ${finalIp}`)

      const existing = await getDocs(
        query(collection(db, 'ip_pool'), where('ip', '==', finalIp))
      )
      if (!existing.empty) throw new Error('This IP already exists in the pool')

      await addDoc(collection(db, 'ip_pool'), {
        ip:             finalIp,
        label:          label.trim() || null,
        status:         'free',
        assigned_to:    null,
        assigned_at:    null,
        proxy_host:     host,
        proxy_port:     port,
        proxy_username: username,
        proxy_password: password,
        proxy_protocol: protocol,
        created_at:     serverTimestamp(),
      })
    },
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['ip_pool'] })
      setToast({ ok: true, msg: 'IP added to pool.' })
      setTimeout(onClose, 600)
    },
    onError: (e: Error) => setToast({ ok: false, msg: e.message }),
  })

  const inputCls = cn(
    'w-full rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] px-3 py-2 text-sm text-[hsl(var(--foreground))]',
    'placeholder-[hsl(var(--muted-foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]',
  )

  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-black/55 backdrop-blur-sm p-4">
      <div className="max-h-[calc(100dvh-2rem)] overflow-y-auto w-full max-w-sm rounded-2xl border border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl">
        <div className="flex items-center justify-between border-b border-[hsl(var(--border))] px-5 py-4">
          <h2 className="text-base font-bold text-[hsl(var(--foreground))]">Add IP to Pool</h2>
          <button type="button" aria-label="Close dialog" onClick={onClose} className="rounded-md p-1 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]">
            <X className="h-4 w-4" />
          </button>
        </div>
        <div className="space-y-4 px-5 py-4">
          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
              toast.ok
                ? 'border border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]'
                : 'border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
              {toast.msg}
            </div>
          )}

          {/* Field 1 — Proxy URL */}
          <div className="space-y-1.5">
            <label className="block text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
              Proxy URL (from TrueIP) *
            </label>
            <input
              value={proxyUrl}
              onChange={e => setProxyUrl(e.target.value)}
              placeholder="http://u981_1e425c1c:pass@host:port"
              className={inputCls}
            />
          </div>

          {/* Live parse preview */}
          {proxyUrl.trim() && (
            <div className={cn(
              'rounded-lg border px-3 py-2.5 text-xs space-y-0.5',
              preview
                ? 'border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]'
                : 'border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
            )}>
              {preview ? (
                <>
                  <p><span className="opacity-60">Proxy host:</span> <span className="font-mono font-bold">{preview.host}:{preview.port}</span></p>
                  <p><span className="opacity-60">Protocol:</span> {preview.protocol}</p>
                  <p><span className="opacity-60">User:</span> {preview.username}</p>
                </>
              ) : (
                <p>Could not parse URL — check the format.</p>
              )}
            </div>
          )}

          {/* Field 2 — Egress IP */}
          <div className="space-y-1.5">
            <label className="block text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
              Egress IP (whitelist this at broker) *
            </label>
            <input
              value={egressIp}
              onChange={e => setEgressIp(e.target.value)}
              placeholder={autoIp || '2600:3c16:e001:3d::681 or 79.182.54.71'}
              className={inputCls}
            />
            {autoIp && !egressIp && (
              <p className="text-[11px] text-[hsl(var(--profit))]">
                ✓ Auto-detected from URL: {autoIp}
              </p>
            )}
            {!autoIp && (
              <p className="text-[11px] text-[hsl(var(--muted-foreground))]">
                Enter the Egress IP from TrueIP portal — the IPv6/IPv4 address users whitelist at their broker.
              </p>
            )}
          </div>

          {/* Field 3 — Label */}
          <div className="space-y-1.5">
            <label className="block text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
              Label (optional)
            </label>
            <input value={label} onChange={e => setLabel(e.target.value)}
              placeholder="TrueIP IPv6 #1" className={inputCls} />
          </div>

          <div className="flex justify-end gap-3 border-t border-[hsl(var(--border))] pt-3">
            <Button variant="ghost" onClick={onClose}>Cancel</Button>
            <Button
              variant="primary"
              loading={save.isPending}
              disabled={!preview || !effectiveEgressIp}
              onClick={() => save.mutate()}
            >
              Add IP
            </Button>
          </div>
        </div>
      </div>
    </div>
  )
}

// ── Assign IP Drawer (from requests tab) ─────────────────────────────────────

function AssignDrawer({
  request,
  freeIps,
  onClose,
}: {
  request:  IpRequest
  freeIps:  IpEntry[]
  onClose:  () => void
}) {
  const qc = useQueryClient()
  const [selectedIpId, setSelectedIpId] = useState<string>('')
  const [toast, setToast] = useState<{ ok: boolean; msg: string } | null>(null)

  const assign = useMutation({
    mutationFn: async () => {
      if (!selectedIpId) throw new Error('Select an IP to assign')
      const ipEntry = freeIps.find(i => i.id === selectedIpId)
      if (!ipEntry) throw new Error('IP not found')

      const batch = writeBatch(db)

      batch.update(doc(db, 'ip_pool', selectedIpId), {
        status:      'assigned',
        assigned_to: request.user_id,
        assigned_at: serverTimestamp(),
      })

      batch.update(doc(db, 'ip_requests', request.id), {
        status:         'approved',
        assigned_ip_id: selectedIpId,
        resolved_at:    serverTimestamp(),
      })

      batch.update(doc(db, 'users', request.user_id), {
        assigned_ip:      stripIpBrackets(ipEntry.ip),
        assigned_ip_id:   selectedIpId,
        proxy_host:       stripIpBrackets(ipEntry.proxy_host),
        proxy_port:       ipEntry.proxy_port     ?? null,
        proxy_username:   ipEntry.proxy_username ?? null,
        proxy_password:   ipEntry.proxy_password ?? null,
        proxy_protocol:   ipEntry.proxy_protocol ?? 'http',
        proxy_ip:         stripIpBrackets(ipEntry.ip),
      })

      await batch.commit()
    },
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['ip_pool'] })
      qc.invalidateQueries({ queryKey: ['ip_requests'] })
      setToast({ ok: true, msg: 'IP assigned successfully.' })
      setTimeout(onClose, 700)
    },
    onError: (e: Error) => setToast({ ok: false, msg: e.message }),
  })

  const reject = useMutation({
    mutationFn: async () => {
      await updateDoc(doc(db, 'ip_requests', request.id), {
        status:      'rejected',
        resolved_at: serverTimestamp(),
      })
    },
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['ip_requests'] })
      setToast({ ok: true, msg: 'Request rejected.' })
      setTimeout(onClose, 600)
    },
    onError: (e: Error) => setToast({ ok: false, msg: e.message }),
  })

  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex justify-end bg-black/50 backdrop-blur-sm" onClick={onClose}>
      <div
        className="flex h-full w-full max-w-md flex-col border-l border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl"
        onClick={e => e.stopPropagation()}
      >
        <div className="workspace-dialog-heading flex items-center justify-between border-b border-[hsl(var(--border))] px-6 py-4">
          <div>
            <p className="text-base font-bold text-[hsl(var(--foreground))]">Assign IP</p>
            <p className="text-xs text-[hsl(var(--muted-foreground))]">
              {request.userName || request.user_id.slice(0, 16) + '…'}
            </p>
          </div>
          <button type="button" aria-label="Close dialog" onClick={onClose} className="rounded-md p-1.5 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]">
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="flex-1 overflow-y-auto space-y-5 p-6">
          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
              toast.ok
                ? 'border border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]'
                : 'border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
              {toast.msg}
            </div>
          )}

          <div className="rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.4)] p-4 space-y-2 text-sm">
            <Row label="User ID"    value={request.user_id} mono />
            <Row label="Phone"      value={request.userPhone ?? '—'} />
            <Row label="Requested"  value={fmtDate(request.requested_at as any)} />
            {request.note && <Row label="Note" value={request.note} />}
          </div>

          <div className="space-y-2">
            <p className="text-[11px] font-bold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
              Available IPs ({freeIps.length})
            </p>
            {freeIps.length === 0 ? (
              <p className="rounded-lg border border-[hsl(var(--border))] py-6 text-center text-sm text-[hsl(var(--muted-foreground))]">
                No free IPs in pool. Add more IPs first.
              </p>
            ) : (
              <div className="space-y-1.5">
                {freeIps.map(ip => (
                  <label
                    key={ip.id}
                    className={cn(
                      'flex cursor-pointer items-center gap-3 rounded-lg border px-3 py-2.5 transition-colors',
                      selectedIpId === ip.id
                        ? 'border-[hsl(var(--ring))] bg-[hsl(var(--accent))]'
                        : 'border-[hsl(var(--border))] hover:border-[hsl(var(--border))]',
                    )}
                  >
                    <input
                      type="radio"
                      name="ip"
                      value={ip.id}
                      checked={selectedIpId === ip.id}
                      onChange={() => setSelectedIpId(ip.id)}
                      className="accent-indigo-500"
                    />
                    <div className="flex-1">
                      <p className="font-mono text-sm text-[hsl(var(--foreground))]">{ip.ip}</p>
                      {ip.label && <p className="text-[11px] text-[hsl(var(--muted-foreground))]">{ip.label}</p>}
                    </div>
                    <Badge variant="success">FREE</Badge>
                  </label>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="border-t border-[hsl(var(--border))] p-4 flex gap-3">
          <Button
            variant="danger"
            size="sm"
            icon={Ban}
            loading={reject.isPending}
            onClick={() => reject.mutate()}
            className="flex-1 justify-center"
          >
            Reject
          </Button>
          <Button
            variant="primary"
            size="sm"
            icon={Check}
            loading={assign.isPending}
            disabled={!selectedIpId || freeIps.length === 0}
            onClick={() => assign.mutate()}
            className="flex-1 justify-center"
          >
            Assign & Approve
          </Button>
        </div>
      </div>
    </div>
  )
}

// ── Replace IP Drawer ─────────────────────────────────────────────────────────

function ReplaceDrawer({
  entry,
  freeIps,
  onClose,
}: {
  entry:   IpEntry
  freeIps: IpEntry[]
  onClose: () => void
}) {
  const qc = useQueryClient()
  const [selectedIpId, setSelectedIpId] = useState<string>('')
  const [toast, setToast] = useState<{ ok: boolean; msg: string } | null>(null)

  const replace = useMutation({
    mutationFn: async () => {
      if (!selectedIpId) throw new Error('Select a replacement IP')
      const newIp = freeIps.find(i => i.id === selectedIpId)
      if (!newIp) throw new Error('Selected IP not found')
      if (!entry.assigned_to) throw new Error('Current IP has no assigned user')

      const batch = writeBatch(db)

      // 1. Free the old IP
      batch.update(doc(db, 'ip_pool', entry.id), {
        status:      'free',
        assigned_to: null,
        assigned_at: null,
      })

      // 2. Mark new IP as assigned
      batch.update(doc(db, 'ip_pool', selectedIpId), {
        status:      'assigned',
        assigned_to: entry.assigned_to,
        assigned_at: serverTimestamp(),
      })

      // 3. Update user doc with new proxy credentials
      batch.update(doc(db, 'users', entry.assigned_to), {
        assigned_ip:    stripIpBrackets(newIp.ip),
        assigned_ip_id: selectedIpId,
        proxy_host:     stripIpBrackets(newIp.proxy_host),
        proxy_port:     newIp.proxy_port     ?? null,
        proxy_username: newIp.proxy_username ?? null,
        proxy_password: newIp.proxy_password ?? null,
        proxy_protocol: newIp.proxy_protocol ?? 'http',
        proxy_ip:       stripIpBrackets(newIp.ip),
      })

      await batch.commit()
    },
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['ip_pool'] })
      setToast({ ok: true, msg: 'IP replaced successfully.' })
      setTimeout(onClose, 700)
    },
    onError: (e: Error) => setToast({ ok: false, msg: e.message }),
  })

  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex justify-end bg-black/50 backdrop-blur-sm" onClick={onClose}>
      <div
        className="flex h-full w-full max-w-md flex-col border-l border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl"
        onClick={e => e.stopPropagation()}
      >
        <div className="workspace-dialog-heading flex items-center justify-between border-b border-[hsl(var(--border))] px-6 py-4">
          <div>
            <p className="text-base font-bold text-[hsl(var(--foreground))]">Replace IP</p>
            <p className="text-xs text-[hsl(var(--muted-foreground))]">
              Current: <span className="font-mono">{entry.ip}</span>
              {entry.userName ? ` · ${entry.userName}` : ''}
            </p>
          </div>
          <button type="button" aria-label="Close dialog" onClick={onClose} className="rounded-md p-1.5 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]">
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="flex-1 overflow-y-auto space-y-5 p-6">
          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
              toast.ok
                ? 'border border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]'
                : 'border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
              {toast.msg}
            </div>
          )}

          {/* Current assignment info */}
          <div className="rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.4)] p-4 space-y-2 text-sm">
            <p className="text-[11px] font-bold uppercase tracking-wider text-[hsl(var(--muted-foreground))] mb-1">Current assignment</p>
            <Row label="IP"         value={entry.ip} mono />
            {entry.userName  && <Row label="User"  value={entry.userName} />}
            {entry.userPhone && <Row label="Phone" value={entry.userPhone} />}
            {entry.assigned_to && <Row label="UID" value={entry.assigned_to} mono />}
          </div>

          {/* Free IPs picker */}
          <div className="space-y-2">
            <p className="text-[11px] font-bold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
              Replace with ({freeIps.length} available)
            </p>
            {freeIps.length === 0 ? (
              <p className="rounded-lg border border-[hsl(var(--border))] py-6 text-center text-sm text-[hsl(var(--muted-foreground))]">
                No free IPs available. Add more IPs first.
              </p>
            ) : (
              <div className="space-y-1.5">
                {freeIps.map(ip => (
                  <label
                    key={ip.id}
                    className={cn(
                      'flex cursor-pointer items-center gap-3 rounded-lg border px-3 py-2.5 transition-colors',
                      selectedIpId === ip.id
                        ? 'border-[hsl(var(--ring))] bg-[hsl(var(--accent))]'
                        : 'border-[hsl(var(--border))] hover:border-[hsl(var(--border))]',
                    )}
                  >
                    <input
                      type="radio"
                      name="replace-ip"
                      value={ip.id}
                      checked={selectedIpId === ip.id}
                      onChange={() => setSelectedIpId(ip.id)}
                      className="accent-indigo-500"
                    />
                    <div className="flex-1">
                      <p className="font-mono text-sm text-[hsl(var(--foreground))]">{ip.ip}</p>
                      {ip.label && <p className="text-[11px] text-[hsl(var(--muted-foreground))]">{ip.label}</p>}
                    </div>
                    <Badge variant="success">FREE</Badge>
                  </label>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="border-t border-[hsl(var(--border))] p-4 flex gap-3">
          <Button variant="ghost" size="sm" onClick={onClose} className="flex-1 justify-center">
            Cancel
          </Button>
          <Button
            variant="primary"
            size="sm"
            icon={ArrowLeftRight}
            loading={replace.isPending}
            disabled={!selectedIpId || freeIps.length === 0}
            onClick={() => replace.mutate()}
            className="flex-1 justify-center"
          >
            Replace
          </Button>
        </div>
      </div>
    </div>
  )
}

// ── Revoke confirm ────────────────────────────────────────────────────────────

function RevokeModal({
  entry,
  onClose,
}: {
  entry:   IpEntry
  onClose: () => void
}) {
  const qc = useQueryClient()
  const [toast, setToast] = useState<{ ok: boolean; msg: string } | null>(null)

  const revoke = useMutation({
    mutationFn: async () => {
      const batch = writeBatch(db)

      batch.update(doc(db, 'ip_pool', entry.id), {
        status:      'free',
        assigned_to: null,
        assigned_at: null,
      })

      if (entry.assigned_to) {
        batch.update(doc(db, 'users', entry.assigned_to), {
          assigned_ip:    deleteField(),
          assigned_ip_id: deleteField(),
          proxy_host:     deleteField(),
          proxy_port:     deleteField(),
          proxy_username: deleteField(),
          proxy_password: deleteField(),
          proxy_protocol: deleteField(),
          proxy_ip:       deleteField(),
        })
      }

      await batch.commit()
    },
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['ip_pool'] })
      setToast({ ok: true, msg: 'IP revoked and freed.' })
      setTimeout(onClose, 600)
    },
    onError: (e: Error) => setToast({ ok: false, msg: e.message }),
  })

  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-black/55 backdrop-blur-sm p-4">
      <div className="max-h-[calc(100dvh-2rem)] overflow-y-auto w-full max-w-sm rounded-2xl border border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl">
        <div className="flex items-center justify-between border-b border-[hsl(var(--border))] px-5 py-4">
          <h2 className="text-base font-bold text-[hsl(var(--foreground))]">Revoke IP</h2>
          <button type="button" aria-label="Close dialog" onClick={onClose} className="rounded-md p-1 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]">
            <X className="h-4 w-4" />
          </button>
        </div>
        <div className="space-y-4 px-5 py-4">
          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
              toast.ok
                ? 'border border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]'
                : 'border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
              {toast.msg}
            </div>
          )}
          <div className="rounded-xl border border-[hsl(var(--warn-border)/0.4)] bg-[hsl(var(--warn-bg))] p-4 text-sm text-[hsl(var(--warn))] space-y-1">
            <div className="flex items-center gap-2 font-semibold">
              <AlertTriangle className="h-4 w-4" />
              Confirm revoke
            </div>
            <p className="text-[hsl(var(--warn)/0.7)]">
              IP <span className="font-mono font-bold text-[hsl(var(--warn))]">{entry.ip}</span> will be
              freed. The user will lose their assigned IP immediately.
            </p>
          </div>
          <div className="flex justify-end gap-3 border-t border-[hsl(var(--border))] pt-3">
            <Button variant="ghost" onClick={onClose}>Cancel</Button>
            <Button variant="danger" loading={revoke.isPending} onClick={() => revoke.mutate()}>
              Revoke
            </Button>
          </div>
        </div>
      </div>
    </div>
  )
}

// ── Delete IP confirm ─────────────────────────────────────────────────────────

function DeleteIpModal({ entry, onClose }: { entry: IpEntry; onClose: () => void }) {
  const qc = useQueryClient()
  const [toast, setToast] = useState<{ ok: boolean; msg: string } | null>(null)

  const del = useMutation({
    mutationFn: () => deleteDoc(doc(db, 'ip_pool', entry.id)),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['ip_pool'] })
      setToast({ ok: true, msg: 'IP removed from pool.' })
      setTimeout(onClose, 600)
    },
    onError: (e: Error) => setToast({ ok: false, msg: e.message }),
  })

  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-black/55 backdrop-blur-sm p-4">
      <div className="max-h-[calc(100dvh-2rem)] overflow-y-auto w-full max-w-sm rounded-2xl border border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl p-5 space-y-4">
        {toast && (
          <div className={cn(
            'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
            toast.ok
              ? 'border border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]'
              : 'border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
          )}>
            {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
            {toast.msg}
          </div>
        )}
        <p className="text-sm text-[hsl(var(--foreground))]">
          Permanently remove <span className="font-mono font-bold text-[hsl(var(--foreground))]">{entry.ip}</span> from the pool?
          {entry.status === 'assigned' && (
            <span className="block mt-1 text-[hsl(var(--loss))] font-semibold">
              This IP is currently assigned — revoke it first.
            </span>
          )}
        </p>
        <div className="flex justify-end gap-3">
          <Button variant="ghost" size="sm" onClick={onClose}>Cancel</Button>
          <Button
            variant="danger"
            size="sm"
            icon={Trash2}
            loading={del.isPending}
            disabled={entry.status === 'assigned'}
            onClick={() => del.mutate()}
          >
            Delete
          </Button>
        </div>
      </div>
    </div>
  )
}

// ── UserAssignDrawer (Users tab → "Assign IP") ────────────────────────────────

function UserAssignDrawer({
  user,
  freeIps,
  onClose,
}: {
  user:    UserEntry
  freeIps: IpEntry[]
  onClose: () => void
}) {
  const qc = useQueryClient()
  const [selectedIpId, setSelectedIpId] = useState<string>('')
  const [toast, setToast] = useState<{ ok: boolean; msg: string } | null>(null)

  const assign = useMutation({
    mutationFn: async () => {
      if (!selectedIpId) throw new Error('Select an IP to assign')
      const ipEntry = freeIps.find(i => i.id === selectedIpId)
      if (!ipEntry) throw new Error('IP not found')

      const batch = writeBatch(db)

      batch.update(doc(db, 'ip_pool', selectedIpId), {
        status:      'assigned',
        assigned_to: user.id,
        assigned_at: serverTimestamp(),
      })

      batch.update(doc(db, 'users', user.id), {
        assigned_ip:    ipEntry.ip,
        assigned_ip_id: selectedIpId,
        proxy_host:     ipEntry.proxy_host     ?? null,
        proxy_port:     ipEntry.proxy_port     ?? null,
        proxy_username: ipEntry.proxy_username ?? null,
        proxy_password: ipEntry.proxy_password ?? null,
        proxy_protocol: ipEntry.proxy_protocol ?? 'http',
        proxy_ip:       ipEntry.ip,
      })

      await batch.commit()
    },
    onSuccess: () => {
      invalidateUserCache(user.id)
      qc.invalidateQueries({ queryKey: ['ip_pool'] })
      qc.invalidateQueries({ queryKey: ['users'] })
      setToast({ ok: true, msg: 'IP assigned successfully.' })
      setTimeout(onClose, 700)
    },
    onError: (e: Error) => setToast({ ok: false, msg: e.message }),
  })

  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex justify-end bg-black/50 backdrop-blur-sm" onClick={onClose}>
      <div
        className="flex h-full w-full max-w-md flex-col border-l border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl"
        onClick={e => e.stopPropagation()}
      >
        <div className="workspace-dialog-heading flex items-center justify-between border-b border-[hsl(var(--border))] px-6 py-4">
          <div>
            <p className="text-base font-bold text-[hsl(var(--foreground))]">Assign IP</p>
            <p className="text-xs text-[hsl(var(--muted-foreground))]">
              {user.name || user.phone_number || user.id.slice(0, 16) + '…'}
            </p>
          </div>
          <button type="button" aria-label="Close dialog" onClick={onClose} className="rounded-md p-1.5 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]">
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="flex-1 overflow-y-auto space-y-5 p-6">
          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
              toast.ok
                ? 'border border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]'
                : 'border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
              {toast.msg}
            </div>
          )}

          {/* User info */}
          <div className="rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.4)] p-4 space-y-2 text-sm">
            <p className="text-[11px] font-bold uppercase tracking-wider text-[hsl(var(--muted-foreground))] mb-1">User</p>
            {user.name       && <Row label="Name"  value={user.name} />}
            {user.phone_number && <Row label="Phone" value={user.phone_number} />}
            <Row label="UID" value={user.id} mono />
            <Row label="Joined" value={fmtDate(user.created_at as any)} />
          </div>

          {/* Free IPs picker */}
          <div className="space-y-2">
            <p className="text-[11px] font-bold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
              Available IPs ({freeIps.length})
            </p>
            {freeIps.length === 0 ? (
              <p className="rounded-lg border border-[hsl(var(--border))] py-6 text-center text-sm text-[hsl(var(--muted-foreground))]">
                No free IPs in pool. Add more IPs first.
              </p>
            ) : (
              <div className="space-y-1.5">
                {freeIps.map(ip => (
                  <label
                    key={ip.id}
                    className={cn(
                      'flex cursor-pointer items-center gap-3 rounded-lg border px-3 py-2.5 transition-colors',
                      selectedIpId === ip.id
                        ? 'border-[hsl(var(--ring))] bg-[hsl(var(--accent))]'
                        : 'border-[hsl(var(--border))] hover:border-[hsl(var(--border))]',
                    )}
                  >
                    <input
                      type="radio"
                      name="user-assign-ip"
                      value={ip.id}
                      checked={selectedIpId === ip.id}
                      onChange={() => setSelectedIpId(ip.id)}
                      className="accent-indigo-500"
                    />
                    <div className="flex-1">
                      <p className="font-mono text-sm text-[hsl(var(--foreground))]">{ip.ip}</p>
                      {ip.label && <p className="text-[11px] text-[hsl(var(--muted-foreground))]">{ip.label}</p>}
                    </div>
                    <Badge variant="success">FREE</Badge>
                  </label>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="border-t border-[hsl(var(--border))] p-4 flex gap-3">
          <Button variant="ghost" size="sm" onClick={onClose} className="flex-1 justify-center">
            Cancel
          </Button>
          <Button
            variant="primary"
            size="sm"
            icon={UserCheck}
            loading={assign.isPending}
            disabled={!selectedIpId || freeIps.length === 0}
            onClick={() => assign.mutate()}
            className="flex-1 justify-center"
          >
            Assign IP
          </Button>
        </div>
      </div>
    </div>
  )
}

// ── UserChangeDrawer (Users tab → "Change IP") ────────────────────────────────

function UserChangeDrawer({
  user,
  freeIps,
  onClose,
}: {
  user:    UserEntry
  freeIps: IpEntry[]
  onClose: () => void
}) {
  const qc = useQueryClient()
  const [selectedIpId, setSelectedIpId] = useState<string>('')
  const [toast, setToast] = useState<{ ok: boolean; msg: string } | null>(null)

  const change = useMutation({
    mutationFn: async () => {
      if (!selectedIpId) throw new Error('Select a replacement IP')
      const newIp = freeIps.find(i => i.id === selectedIpId)
      if (!newIp) throw new Error('Selected IP not found')
      if (!user.assigned_ip_id) throw new Error('User has no current IP assignment')

      const batch = writeBatch(db)

      // 1. Free the old IP
      batch.update(doc(db, 'ip_pool', user.assigned_ip_id), {
        status:      'free',
        assigned_to: null,
        assigned_at: null,
      })

      // 2. Mark new IP as assigned
      batch.update(doc(db, 'ip_pool', selectedIpId), {
        status:      'assigned',
        assigned_to: user.id,
        assigned_at: serverTimestamp(),
      })

      // 3. Update user doc with new proxy credentials
      batch.update(doc(db, 'users', user.id), {
        assigned_ip:    newIp.ip,
        assigned_ip_id: selectedIpId,
        proxy_host:     newIp.proxy_host     ?? null,
        proxy_port:     newIp.proxy_port     ?? null,
        proxy_username: newIp.proxy_username ?? null,
        proxy_password: newIp.proxy_password ?? null,
        proxy_protocol: newIp.proxy_protocol ?? 'http',
        proxy_ip:       newIp.ip,
      })

      await batch.commit()
    },
    onSuccess: () => {
      invalidateUserCache(user.id)
      qc.invalidateQueries({ queryKey: ['ip_pool'] })
      qc.invalidateQueries({ queryKey: ['users'] })
      setToast({ ok: true, msg: 'IP changed successfully.' })
      setTimeout(onClose, 700)
    },
    onError: (e: Error) => setToast({ ok: false, msg: e.message }),
  })

  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex justify-end bg-black/50 backdrop-blur-sm" onClick={onClose}>
      <div
        className="flex h-full w-full max-w-md flex-col border-l border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl"
        onClick={e => e.stopPropagation()}
      >
        <div className="workspace-dialog-heading flex items-center justify-between border-b border-[hsl(var(--border))] px-6 py-4">
          <div>
            <p className="text-base font-bold text-[hsl(var(--foreground))]">Change IP</p>
            <p className="text-xs text-[hsl(var(--muted-foreground))]">
              {user.name || user.phone_number || user.id.slice(0, 16) + '…'}
            </p>
          </div>
          <button type="button" aria-label="Close dialog" onClick={onClose} className="rounded-md p-1.5 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]">
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="flex-1 overflow-y-auto space-y-5 p-6">
          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
              toast.ok
                ? 'border border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]'
                : 'border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
              {toast.msg}
            </div>
          )}

          {/* Current assignment */}
          <div className="rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.4)] p-4 space-y-2 text-sm">
            <p className="text-[11px] font-bold uppercase tracking-wider text-[hsl(var(--muted-foreground))] mb-1">Current IP</p>
            <Row label="IP"      value={user.assigned_ip ?? '—'} mono />
            {user.proxy_host && (
              <Row label="Proxy" value={`${user.proxy_host}:${user.proxy_port}`} mono />
            )}
            {!!user.assigned_at && (
              <Row label="Assigned" value={fmtRelative(user.assigned_at)} />
            )}
          </div>

          {/* Free IPs picker */}
          <div className="space-y-2">
            <p className="text-[11px] font-bold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
              Change to ({freeIps.length} available)
            </p>
            {freeIps.length === 0 ? (
              <p className="rounded-lg border border-[hsl(var(--border))] py-6 text-center text-sm text-[hsl(var(--muted-foreground))]">
                No free IPs available. Add more IPs first.
              </p>
            ) : (
              <div className="space-y-1.5">
                {freeIps.map(ip => (
                  <label
                    key={ip.id}
                    className={cn(
                      'flex cursor-pointer items-center gap-3 rounded-lg border px-3 py-2.5 transition-colors',
                      selectedIpId === ip.id
                        ? 'border-[hsl(var(--ring))] bg-[hsl(var(--accent))]'
                        : 'border-[hsl(var(--border))] hover:border-[hsl(var(--border))]',
                    )}
                  >
                    <input
                      type="radio"
                      name="user-change-ip"
                      value={ip.id}
                      checked={selectedIpId === ip.id}
                      onChange={() => setSelectedIpId(ip.id)}
                      className="accent-indigo-500"
                    />
                    <div className="flex-1">
                      <p className="font-mono text-sm text-[hsl(var(--foreground))]">{ip.ip}</p>
                      {ip.label && <p className="text-[11px] text-[hsl(var(--muted-foreground))]">{ip.label}</p>}
                    </div>
                    <Badge variant="success">FREE</Badge>
                  </label>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="border-t border-[hsl(var(--border))] p-4 flex gap-3">
          <Button variant="ghost" size="sm" onClick={onClose} className="flex-1 justify-center">
            Cancel
          </Button>
          <Button
            variant="primary"
            size="sm"
            icon={ArrowLeftRight}
            loading={change.isPending}
            disabled={!selectedIpId || freeIps.length === 0}
            onClick={() => change.mutate()}
            className="flex-1 justify-center"
          >
            Change IP
          </Button>
        </div>
      </div>
    </div>
  )
}

// ── UserRevokeModal (Users tab → "Remove IP") ─────────────────────────────────

function UserRevokeModal({
  user,
  onClose,
}: {
  user:    UserEntry
  onClose: () => void
}) {
  const qc = useQueryClient()
  const [toast, setToast] = useState<{ ok: boolean; msg: string } | null>(null)

  const revoke = useMutation({
    mutationFn: async () => {
      const batch = writeBatch(db)

      if (user.assigned_ip_id) {
        batch.update(doc(db, 'ip_pool', user.assigned_ip_id), {
          status:      'free',
          assigned_to: null,
          assigned_at: null,
        })
      }

      batch.update(doc(db, 'users', user.id), {
        assigned_ip:    deleteField(),
        assigned_ip_id: deleteField(),
        proxy_host:     deleteField(),
        proxy_port:     deleteField(),
        proxy_username: deleteField(),
        proxy_password: deleteField(),
        proxy_protocol: deleteField(),
        proxy_ip:       deleteField(),
      })

      await batch.commit()
    },
    onSuccess: () => {
      invalidateUserCache(user.id)
      qc.invalidateQueries({ queryKey: ['ip_pool'] })
      qc.invalidateQueries({ queryKey: ['users'] })
      setToast({ ok: true, msg: 'IP removed from user.' })
      setTimeout(onClose, 600)
    },
    onError: (e: Error) => setToast({ ok: false, msg: e.message }),
  })

  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-black/55 backdrop-blur-sm p-4">
      <div className="max-h-[calc(100dvh-2rem)] overflow-y-auto w-full max-w-sm rounded-2xl border border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl">
        <div className="flex items-center justify-between border-b border-[hsl(var(--border))] px-5 py-4">
          <h2 className="text-base font-bold text-[hsl(var(--foreground))]">Remove IP</h2>
          <button type="button" aria-label="Close dialog" onClick={onClose} className="rounded-md p-1 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]">
            <X className="h-4 w-4" />
          </button>
        </div>
        <div className="space-y-4 px-5 py-4">
          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
              toast.ok
                ? 'border border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]'
                : 'border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
              {toast.msg}
            </div>
          )}
          <div className="rounded-xl border border-[hsl(var(--warn-border)/0.4)] bg-[hsl(var(--warn-bg))] p-4 text-sm text-[hsl(var(--warn))] space-y-1">
            <div className="flex items-center gap-2 font-semibold">
              <AlertTriangle className="h-4 w-4" />
              Confirm removal
            </div>
            <p className="text-[hsl(var(--warn)/0.7)]">
              Remove IP{' '}
              <span className="font-mono font-bold text-[hsl(var(--warn))]">{user.assigned_ip}</span>
              {' '}from{' '}
              <span className="font-bold">{user.name || user.phone_number || 'this user'}</span>?
              The user will lose access immediately.
            </p>
          </div>
          <div className="flex justify-end gap-3 border-t border-[hsl(var(--border))] pt-3">
            <Button variant="ghost" onClick={onClose}>Cancel</Button>
            <Button variant="danger" loading={revoke.isPending} onClick={() => revoke.mutate()}>
              Remove IP
            </Button>
          </div>
        </div>
      </div>
    </div>
  )
}

// ── Main Page ─────────────────────────────────────────────────────────────────

export default function IpPoolPage() {

  const [tab,              setTab]              = useState<'pool' | 'users' | 'requests'>('pool')
  const [search,           setSearch]           = useState('')
  const [userFilter,       setUserFilter]       = useState<'all' | 'with-ip' | 'without-ip'>('all')
  const [userPage,         setUserPage]         = useState(0)
  const [showAddModal,     setShowAddModal]     = useState(false)
  const [assignReq,        setAssignReq]        = useState<IpRequest | null>(null)
  const [replaceEntry,     setReplaceEntry]     = useState<IpEntry | null>(null)
  const [revokeEntry,      setRevokeEntry]      = useState<IpEntry | null>(null)
  const [deleteEntry,      setDeleteEntry]      = useState<IpEntry | null>(null)
  const [directAssignUser, setDirectAssignUser] = useState<UserEntry | null>(null)
  const [changeIpUser,     setChangeIpUser]     = useState<UserEntry | null>(null)
  const [removeIpUser,     setRemoveIpUser]     = useState<UserEntry | null>(null)
  const [copied,           setCopied]           = useState<string | null>(null)

  const { data: pool = [], isLoading: poolLoading, refetch: refetchPool } = useQuery({
    queryKey: ['ip_pool'],
    queryFn:  fetchIpPool,
    staleTime: 60_000,
  })

  const { data: requests = [], isLoading: reqLoading, refetch: refetchReqs } = useQuery({
    queryKey: ['ip_requests'],
    queryFn:  fetchIpRequests,
    staleTime: 30_000,
  })

  const { data: users = [], isLoading: usersLoading, refetch: refetchUsers } = useQuery({
    queryKey: ['users'],
    queryFn:  fetchUsers,
    staleTime: 60_000,
  })

  const freeIps     = pool.filter(e => e.status === 'free')
  const assignedIps = pool.filter(e => e.status === 'assigned')
  const pendingReqs = requests.filter(r => r.status === 'pending')
  const usersWithIp = users.filter(u => !!u.assigned_ip)

  const filteredPool = pool.filter(e => {
    const q = search.toLowerCase()
    return !q
      || e.ip.includes(q)
      || e.label?.toLowerCase().includes(q)
      || e.assigned_to?.toLowerCase().includes(q)
      || e.userName?.toLowerCase().includes(q)
      || e.userPhone?.includes(q)
  })

  const filteredReqs = requests.filter(r => {
    const q = search.toLowerCase()
    return !q
      || r.user_id.includes(q)
      || r.userName?.toLowerCase().includes(q)
      || r.userPhone?.includes(q)
  })

  const filteredUsers = users.filter(u => {
    const q = search.toLowerCase()
    const matchesSearch = !q
      || u.name?.toLowerCase().includes(q)
      || u.phone_number?.includes(q)
      || u.id.toLowerCase().includes(q)
      || u.assigned_ip?.includes(q)
    const matchesFilter =
      userFilter === 'all'
        ? true
        : userFilter === 'with-ip'
        ? !!u.assigned_ip
        : !u.assigned_ip
    return matchesSearch && matchesFilter
  })

  const totalUserPages = Math.max(1, Math.ceil(filteredUsers.length / PAGE_SIZE))
  const pagedUsers = filteredUsers.slice(userPage * PAGE_SIZE, (userPage + 1) * PAGE_SIZE)

  // Reset page when filter/search changes
  function handleUserSearch(q: string) {
    setSearch(q)
    setUserPage(0)
  }
  function handleUserFilter(f: 'all' | 'with-ip' | 'without-ip') {
    setUserFilter(f)
    setUserPage(0)
  }

  function handleCopy(ip: string) {
    copyToClipboard(ip)
    setCopied(ip)
    setTimeout(() => setCopied(null), 1500)
  }

  const statusVariant = (s: IpStatus) => {
    if (s === 'free')     return 'success'
    if (s === 'assigned') return 'info'
    return 'muted'
  }

  const reqVariant = (s: IpRequest['status']) => {
    if (s === 'pending')  return 'warning'
    if (s === 'approved') return 'success'
    return 'danger'
  }

  function userInitial(u: UserEntry): string {
    if (u.name) return u.name.trim()[0].toUpperCase()
    if (u.phone_number) return u.phone_number.trim()[0]
    return '?'
  }

  const isAnyLoading = poolLoading || reqLoading || usersLoading

  return (
    <div className="space-y-5">

      <WorkspaceHeading title="IP Pool" description="Manage IP inventory and assignment requests." icon={Network}>
        <Button variant="outline" size="sm" icon={RefreshCw} onClick={() => { refetchPool(); refetchReqs(); refetchUsers() }} loading={isAnyLoading}>Refresh</Button>
        <Button icon={Plus} size="sm" onClick={() => setShowAddModal(true)}>Add IP</Button>
      </WorkspaceHeading>

      <MetricRail loading={isAnyLoading} items={[
        { label: 'Total IPs',        value: pool.length,          onClick: () => setTab('pool'),     selected: tab === 'pool' },
        { label: 'Available',        value: freeIps.length,       tone: 'positive' },
        { label: 'Assigned',         value: assignedIps.length,   tone: 'brand' },
        { label: 'Users',            value: users.length,         onClick: () => setTab('users'),    selected: tab === 'users' },
        { label: 'With IP',          value: usersWithIp.length,   tone: 'brand' },
        { label: 'Pending requests', value: pendingReqs.length,   tone: 'warning', onClick: () => setTab('requests'), selected: tab === 'requests' },
      ]} />

      <RecordWorkspace
        title={tab === 'pool' ? 'IP inventory' : tab === 'users' ? 'All users' : 'Assignment requests'}
        count={tab === 'pool' ? filteredPool.length : tab === 'users' ? filteredUsers.length : filteredReqs.length}
        loading={tab === 'pool' ? poolLoading : tab === 'users' ? usersLoading : reqLoading}
        onReset={() => { setSearch(''); setUserFilter('all'); setUserPage(0) }}
      >
        {/* Tabs + Search */}
        <div className="workspace-filters">
          <div className="flex rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--card))] p-0.5 aurora-surface">
            {(['pool', 'users', 'requests'] as const).map(t => (
              <button
                key={t}
                onClick={() => { setTab(t); setSearch(''); setUserFilter('all'); setUserPage(0) }}
                className={cn(
                  'rounded-md px-4 py-1.5 text-sm font-semibold transition-colors capitalize',
                  tab === t ? 'bg-[hsl(var(--action))] text-white' : 'text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]',
                )}
              >
                {t === 'requests'
                  ? `Requests${pendingReqs.length > 0 ? ` (${pendingReqs.length})` : ''}`
                  : t === 'users'
                  ? 'Users'
                  : 'IP Pool'}
              </button>
            ))}
          </div>
          <div className="relative min-w-[220px]">
            <Search className="absolute left-3 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-[hsl(var(--muted-foreground))]" />
            <input
              value={search}
              onChange={e => tab === 'users' ? handleUserSearch(e.target.value) : setSearch(e.target.value)}
              placeholder={tab === 'users' ? 'Search name, phone, IP…' : 'Search IP, user, label…'}
              className="w-full rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] py-2 pl-9 pr-3 text-sm text-[hsl(var(--foreground))] placeholder-[hsl(var(--muted-foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]"
            />
          </div>
        </div>

        {/* ── IP Pool Tab ── */}
        {tab === 'pool' && (
          <div className="record-body overflow-hidden">
            {poolLoading ? (
              <div className="space-y-px">
                {Array.from({ length: 5 }).map((_, i) => (
                  <div key={i} className="h-14 aurora-shimmer bg-[hsl(var(--muted)/0.6)]" style={{ opacity: 1 - i * 0.1 }} />
                ))}
              </div>
            ) : filteredPool.length === 0 ? (
              <div className="flex flex-col items-center gap-2 py-16 text-[hsl(var(--muted-foreground))]">
                <Network className="h-8 w-8" />
                <p className="text-sm">{pool.length === 0 ? 'No IPs in pool yet' : 'No results'}</p>
              </div>
            ) : (
              <div className="overflow-x-auto">
                <table aria-label="IP inventory" className="w-full text-sm">
                  <thead>
                    <tr className="border-b border-[hsl(var(--border))] text-left text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
                      <th className="px-4 py-3">IP Address</th>
                      <th className="px-4 py-3">Status</th>
                      <th className="px-4 py-3">Assigned To</th>
                      <th className="px-4 py-3">Assigned At</th>
                      <th className="px-4 py-3 text-right">Actions</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-[hsl(var(--border))]">
                    {filteredPool.map(entry => (
                      <tr key={entry.id} className="hover:bg-[hsl(var(--muted)/0.4)] transition-colors">
                        <td data-label="IP Address" className="px-4 py-3">
                          <div className="flex items-center gap-2">
                            <span className="font-mono text-sm font-semibold text-[hsl(var(--foreground))]">{entry.ip}</span>
                            <button
                              onClick={() => handleCopy(entry.ip)}
                              className="rounded p-0.5 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]"
                              title="Copy IP"
                            >
                              {copied === entry.ip
                                ? <Check className="h-3.5 w-3.5 text-[hsl(var(--profit))]" />
                                : <Copy className="h-3.5 w-3.5" />}
                            </button>
                          </div>
                          {entry.label && (
                            <p className="text-[11px] text-[hsl(var(--muted-foreground))]">{entry.label}</p>
                          )}
                          {!!entry.created_at && (
                            <p className="text-[11px] text-[hsl(var(--muted-foreground))]">Added {fmtRelative(entry.created_at as any)}</p>
                          )}
                        </td>
                        <td data-label="Status" className="px-4 py-3">
                          <Badge variant={statusVariant(entry.status) as any}>
                            {entry.status.toUpperCase()}
                          </Badge>
                        </td>
                        <td data-label="Assigned To" className="px-4 py-3">
                          {entry.assigned_to ? (
                            <div>
                              <p className="text-sm text-[hsl(var(--foreground))]">{entry.userName || '—'}</p>
                              <p className="font-mono text-[11px] text-[hsl(var(--muted-foreground))]">
                                {entry.userPhone || entry.assigned_to.slice(0, 16) + '…'}
                              </p>
                              {!!entry.assigned_at && (
                                <p className="text-[11px] text-[hsl(var(--muted-foreground))]">Assigned {fmtRelative(entry.assigned_at as any)}</p>
                              )}
                            </div>
                          ) : (
                            <span className="text-[hsl(var(--muted-foreground))]">—</span>
                          )}
                        </td>
                        <td data-label="Assigned At" className="px-4 py-3 text-xs text-[hsl(var(--muted-foreground))]">
                          {entry.assigned_at ? fmtDate(entry.assigned_at as any) : '—'}
                        </td>
                        <td data-label="Actions" className="px-4 py-3 text-right">
                          <div className="flex items-center justify-end gap-1.5">
                            {entry.status === 'free' && (
                              <button
                                onClick={() => setDirectAssignUser({ id: '', name: undefined, phone_number: undefined, created_at: null, assigned_ip: undefined, assigned_ip_id: undefined } as unknown as UserEntry)}
                                className="hidden"
                                aria-hidden="true"
                              />
                            )}
                            {entry.status === 'free' && (
                              <button
                                onClick={() => {
                                  // Open UserAssignDrawer pre-populated with no user — reuse DirectAssign flow via pool tab
                                  // We set a synthetic UserEntry with empty id to trigger the drawer
                                  // Actually open assign directly inline — pool tab uses its own assign path
                                  // For pool tab, keep existing direct-assign pattern via a minimal synthetic entry
                                  setDirectAssignUser({
                                    id: '__from_pool__' + entry.id,
                                    name: undefined,
                                    phone_number: undefined,
                                    created_at: null,
                                    assigned_ip: undefined,
                                    assigned_ip_id: undefined,
                                    _poolEntry: entry,
                                  } as any)
                                }}
                                className="inline-flex items-center gap-1 rounded-lg border border-[hsl(var(--border))] px-2.5 py-1.5 text-xs text-[hsl(var(--primary))] hover:bg-[hsl(var(--accent))]"
                                title="Assign to a user"
                              >
                                <UserCheck className="h-3.5 w-3.5" /> Assign
                              </button>
                            )}
                            {entry.status === 'assigned' && (
                              <>
                                <button
                                  onClick={() => setReplaceEntry(entry)}
                                  className="inline-flex items-center gap-1 rounded-lg border border-[hsl(var(--border))] px-2.5 py-1.5 text-xs text-[hsl(var(--foreground))] hover:bg-[hsl(var(--muted))]"
                                  title="Replace with a different IP"
                                >
                                  <ArrowLeftRight className="h-3.5 w-3.5" /> Replace
                                </button>
                                <button
                                  onClick={() => setRevokeEntry(entry)}
                                  className="inline-flex items-center gap-1 rounded-lg border border-[hsl(var(--border))] px-2.5 py-1.5 text-xs text-[hsl(var(--warn))] hover:bg-[hsl(var(--warn-bg))]"
                                  title="Revoke assignment"
                                >
                                  <UserX className="h-3.5 w-3.5" /> Revoke
                                </button>
                              </>
                            )}
                            <button
                              onClick={() => setDeleteEntry(entry)}
                              className="inline-flex items-center gap-1 rounded-lg border border-[hsl(var(--border))] px-2.5 py-1.5 text-xs text-[hsl(var(--loss))] hover:bg-[hsl(var(--loss-bg))]"
                              title="Delete IP from pool"
                            >
                              <Trash2 className="h-3.5 w-3.5" />
                            </button>
                          </div>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        )}

        {/* ── Users Tab ── */}
        {tab === 'users' && (
          <div className="record-body overflow-hidden">
            {/* Filter toggles */}
            <div className="flex items-center gap-2 px-4 pt-3 pb-1">
              {(['all', 'with-ip', 'without-ip'] as const).map(f => (
                <button
                  key={f}
                  onClick={() => handleUserFilter(f)}
                  className={cn(
                    'rounded-md px-3 py-1 text-xs font-semibold transition-colors',
                    userFilter === f
                      ? 'bg-[hsl(var(--action))] text-white'
                      : 'border border-[hsl(var(--border))] text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]',
                  )}
                >
                  {f === 'all' ? 'All' : f === 'with-ip' ? 'With IP' : 'Without IP'}
                </button>
              ))}
              <span className="ml-auto text-xs text-[hsl(var(--muted-foreground))]">
                {filteredUsers.length} user{filteredUsers.length !== 1 ? 's' : ''}
              </span>
            </div>

            {usersLoading ? (
              <div className="space-y-px p-2">
                {Array.from({ length: 5 }).map((_, i) => (
                  <div key={i} className="h-16 aurora-shimmer bg-[hsl(var(--muted)/0.6)] rounded-lg" style={{ opacity: 1 - i * 0.1 }} />
                ))}
              </div>
            ) : filteredUsers.length === 0 ? (
              <div className="flex flex-col items-center gap-2 py-16 text-[hsl(var(--muted-foreground))]">
                <Users className="h-8 w-8" />
                <p className="text-sm">{users.length === 0 ? 'No users found' : 'No results'}</p>
              </div>
            ) : (
              <>
                <div className="overflow-x-auto">
                  <table aria-label="Users list" className="w-full text-sm">
                    <thead>
                      <tr className="border-b border-[hsl(var(--border))] text-left text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
                        <th className="px-4 py-3">User</th>
                        <th className="px-4 py-3">Assigned IP</th>
                        <th className="px-4 py-3">Proxy</th>
                        <th className="px-4 py-3">Assigned</th>
                        <th className="px-4 py-3">Joined</th>
                        <th className="px-4 py-3 text-right">Actions</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-[hsl(var(--border))]">
                      {pagedUsers.map(u => (
                        <tr key={u.id} className="hover:bg-[hsl(var(--muted)/0.4)] transition-colors">
                          {/* User col */}
                          <td data-label="User" className="px-4 py-3">
                            <div className="flex items-center gap-2.5">
                              <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-[hsl(var(--accent))] text-sm font-bold text-[hsl(var(--primary))]">
                                {userInitial(u)}
                              </div>
                              <div className="min-w-0">
                                <p className="font-semibold text-[hsl(var(--foreground))] truncate">{u.name || '—'}</p>
                                <p className="text-[11px] text-[hsl(var(--muted-foreground))] truncate">{u.phone_number || u.id.slice(0, 16) + '…'}</p>
                              </div>
                            </div>
                          </td>

                          {/* Assigned IP col */}
                          <td data-label="Assigned IP" className="px-4 py-3">
                            {u.assigned_ip ? (
                              <div className="flex items-center gap-1.5">
                                <span className="font-mono text-sm text-[hsl(var(--profit))]">{u.assigned_ip}</span>
                                <button
                                  onClick={() => handleCopy(u.assigned_ip!)}
                                  className="rounded p-0.5 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]"
                                  title="Copy IP"
                                >
                                  {copied === u.assigned_ip
                                    ? <Check className="h-3 w-3 text-[hsl(var(--profit))]" />
                                    : <Copy className="h-3 w-3" />}
                                </button>
                              </div>
                            ) : (
                              <span className="text-xs text-[hsl(var(--muted-foreground))]">No IP</span>
                            )}
                          </td>

                          {/* Proxy col */}
                          <td data-label="Proxy" className="px-4 py-3">
                            {u.proxy_host ? (
                              <span className="font-mono text-[11px] text-[hsl(var(--muted-foreground))]">
                                {u.proxy_host}:{u.proxy_port}
                              </span>
                            ) : (
                              <span className="text-[hsl(var(--muted-foreground))]">—</span>
                            )}
                          </td>

                          {/* Assigned At col */}
                          <td data-label="Assigned" className="px-4 py-3 text-xs text-[hsl(var(--muted-foreground))]">
                            {u.assigned_at ? fmtRelative(u.assigned_at) : '—'}
                          </td>

                          {/* Joined col */}
                          <td data-label="Joined" className="px-4 py-3 text-xs text-[hsl(var(--muted-foreground))]">
                            {u.created_at ? fmtRelative(u.created_at) : '—'}
                          </td>

                          {/* Actions col */}
                          <td data-label="Actions" className="px-4 py-3 text-right">
                            <div className="flex items-center justify-end gap-1.5">
                              {!u.assigned_ip ? (
                                <button
                                  onClick={() => setDirectAssignUser(u)}
                                  className="inline-flex items-center gap-1 rounded-lg border border-[hsl(var(--border))] px-2.5 py-1.5 text-xs text-[hsl(var(--primary))] hover:bg-[hsl(var(--accent))]"
                                  title="Assign an IP"
                                >
                                  <UserCheck className="h-3.5 w-3.5" /> Assign IP
                                </button>
                              ) : (
                                <>
                                  <button
                                    onClick={() => setChangeIpUser(u)}
                                    className="inline-flex items-center gap-1 rounded-lg border border-[hsl(var(--border))] px-2.5 py-1.5 text-xs text-[hsl(var(--foreground))] hover:bg-[hsl(var(--muted))]"
                                    title="Change to a different IP"
                                  >
                                    <ArrowLeftRight className="h-3.5 w-3.5" /> Change IP
                                  </button>
                                  <button
                                    onClick={() => setRemoveIpUser(u)}
                                    className="inline-flex items-center gap-1 rounded-lg border border-[hsl(var(--border))] px-2.5 py-1.5 text-xs text-[hsl(var(--warn))] hover:bg-[hsl(var(--warn-bg))]"
                                    title="Remove IP from user"
                                  >
                                    <UserX className="h-3.5 w-3.5" /> Remove IP
                                  </button>
                                </>
                              )}
                            </div>
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>

                {/* Pagination */}
                {totalUserPages > 1 && (
                  <div className="flex items-center justify-between border-t border-[hsl(var(--border))] px-4 py-3">
                    <span className="text-xs text-[hsl(var(--muted-foreground))]">
                      Page {userPage + 1} of {totalUserPages} · {filteredUsers.length} users
                    </span>
                    <div className="flex gap-2">
                      <Button
                        variant="outline"
                        size="sm"
                        disabled={userPage === 0}
                        onClick={() => setUserPage(p => p - 1)}
                      >
                        Previous
                      </Button>
                      <Button
                        variant="outline"
                        size="sm"
                        disabled={userPage >= totalUserPages - 1}
                        onClick={() => setUserPage(p => p + 1)}
                      >
                        Next
                      </Button>
                    </div>
                  </div>
                )}
              </>
            )}
          </div>
        )}

        {/* ── Requests Tab ── */}
        {tab === 'requests' && (
          <div className="record-body overflow-hidden">
            {reqLoading ? (
              <div className="space-y-px">
                {Array.from({ length: 4 }).map((_, i) => (
                  <div key={i} className="h-14 aurora-shimmer bg-[hsl(var(--muted)/0.6)]" style={{ opacity: 1 - i * 0.1 }} />
                ))}
              </div>
            ) : filteredReqs.length === 0 ? (
              <div className="flex flex-col items-center gap-2 py-16 text-[hsl(var(--muted-foreground))]">
                <Clock className="h-8 w-8" />
                <p className="text-sm">{requests.length === 0 ? 'No IP requests yet' : 'No results'}</p>
              </div>
            ) : (
              <div className="overflow-x-auto">
                <table aria-label="IP assignment requests" className="w-full text-sm">
                  <thead>
                    <tr className="border-b border-[hsl(var(--border))] text-left text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
                      <th className="px-4 py-3">User</th>
                      <th className="px-4 py-3">Status</th>
                      <th className="px-4 py-3">Assigned IP</th>
                      <th className="px-4 py-3">Requested</th>
                      <th className="px-4 py-3 text-right">Action</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-[hsl(var(--border))]">
                    {filteredReqs.map(r => (
                      <tr key={r.id} className="hover:bg-[hsl(var(--muted)/0.4)] transition-colors">
                        <td data-label="User" className="px-4 py-3">
                          <p className="font-semibold text-[hsl(var(--foreground))]">{r.userName || '—'}</p>
                          <p className="text-[11px] text-[hsl(var(--muted-foreground))]">{r.userPhone || r.user_id.slice(0, 16) + '…'}</p>
                        </td>
                        <td data-label="Status" className="px-4 py-3">
                          <Badge variant={reqVariant(r.status) as any}>
                            {r.status.toUpperCase()}
                          </Badge>
                        </td>
                        <td data-label="Assigned IP" className="px-4 py-3 font-mono text-sm text-[hsl(var(--foreground))]">
                          {r.assignedIp ?? '—'}
                        </td>
                        <td data-label="Requested" className="px-4 py-3 text-xs text-[hsl(var(--muted-foreground))]">
                          {fmtDate(r.requested_at as any)}
                        </td>
                        <td data-label="Action" className="px-4 py-3 text-right">
                          {r.status === 'pending' ? (
                            <button
                              onClick={() => setAssignReq(r)}
                              className="inline-flex items-center gap-1 rounded-lg border border-[hsl(var(--ring))] bg-[hsl(var(--accent))] px-2.5 py-1.5 text-xs text-[hsl(var(--primary))] hover:bg-[hsl(var(--accent))]"
                            >
                              <UserCheck className="h-3.5 w-3.5" /> Review
                            </button>
                          ) : (
                            <span className="text-xs text-[hsl(var(--muted-foreground))]">
                              {fmtDate(r.resolved_at as any)}
                            </span>
                          )}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        )}
      </RecordWorkspace>

      {/* Modals / Drawers */}
      {showAddModal && <AddIpModal onClose={() => setShowAddModal(false)} />}
      {assignReq    && <AssignDrawer request={assignReq} freeIps={freeIps} onClose={() => setAssignReq(null)} />}
      {replaceEntry && <ReplaceDrawer entry={replaceEntry} freeIps={freeIps} onClose={() => setReplaceEntry(null)} />}
      {revokeEntry  && <RevokeModal entry={revokeEntry} onClose={() => setRevokeEntry(null)} />}
      {deleteEntry  && <DeleteIpModal entry={deleteEntry} onClose={() => setDeleteEntry(null)} />}

      {/* Pool tab → Assign from IP row (uses UserAssignDrawer with synthetic lookup) */}
      {directAssignUser && (directAssignUser as any)._poolEntry ? (
        <PoolRowAssignDrawer
          poolEntry={(directAssignUser as any)._poolEntry as IpEntry}
          onClose={() => setDirectAssignUser(null)}
        />
      ) : directAssignUser ? (
        <UserAssignDrawer user={directAssignUser} freeIps={freeIps} onClose={() => setDirectAssignUser(null)} />
      ) : null}

      {changeIpUser  && <UserChangeDrawer user={changeIpUser}  freeIps={freeIps} onClose={() => setChangeIpUser(null)} />}
      {removeIpUser  && <UserRevokeModal  user={removeIpUser}              onClose={() => setRemoveIpUser(null)} />}
    </div>
  )
}

// ── Pool Row Assign Drawer (from Pool tab "Assign" button) ────────────────────
// Keeps original DirectAssignDrawer behaviour: takes a specific IP, asks for UID

function PoolRowAssignDrawer({
  poolEntry,
  onClose,
}: {
  poolEntry: IpEntry
  onClose:   () => void
}) {
  const qc = useQueryClient()
  const [uid,       setUid]       = useState('')
  const [userName,  setUserName]  = useState<string | null>(null)
  const [userPhone, setUserPhone] = useState<string | null>(null)
  const [looking,   setLooking]   = useState(false)
  const [toast,     setToast]     = useState<{ ok: boolean; msg: string } | null>(null)

  async function lookupUser() {
    if (!uid.trim()) return
    setLooking(true)
    setUserName(null)
    setUserPhone(null)
    try {
      const snap = await getDoc(doc(db, 'users', uid.trim()))
      if (snap.exists()) {
        const d = snap.data()
        setUserName(d.name || null)
        setUserPhone(d.phone_number || null)
      } else {
        setToast({ ok: false, msg: 'User not found in Firestore.' })
      }
    } catch (e: any) {
      setToast({ ok: false, msg: e.message })
    } finally {
      setLooking(false)
    }
  }

  const assign = useMutation({
    mutationFn: async () => {
      const userId = uid.trim()
      if (!userId) throw new Error('Enter a Firebase UID')

      const userSnap = await getDoc(doc(db, 'users', userId))
      if (!userSnap.exists()) throw new Error('User not found')

      const batch = writeBatch(db)

      batch.update(doc(db, 'ip_pool', poolEntry.id), {
        status:      'assigned',
        assigned_to: userId,
        assigned_at: serverTimestamp(),
      })

      batch.update(doc(db, 'users', userId), {
        assigned_ip:    poolEntry.ip,
        assigned_ip_id: poolEntry.id,
        proxy_host:     poolEntry.proxy_host     ?? null,
        proxy_port:     poolEntry.proxy_port     ?? null,
        proxy_username: poolEntry.proxy_username ?? null,
        proxy_password: poolEntry.proxy_password ?? null,
        proxy_protocol: poolEntry.proxy_protocol ?? 'http',
        proxy_ip:       poolEntry.ip,
      })

      await batch.commit()
    },
    onSuccess: () => {
      invalidateUserCache(uid.trim())
      qc.invalidateQueries({ queryKey: ['ip_pool'] })
      qc.invalidateQueries({ queryKey: ['users'] })
      setToast({ ok: true, msg: 'IP assigned successfully.' })
      setTimeout(onClose, 700)
    },
    onError: (e: Error) => setToast({ ok: false, msg: e.message }),
  })

  const inputCls = cn(
    'w-full rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] px-3 py-2 text-sm text-[hsl(var(--foreground))]',
    'placeholder-[hsl(var(--muted-foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]',
  )

  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex justify-end bg-black/50 backdrop-blur-sm" onClick={onClose}>
      <div
        className="flex h-full w-full max-w-md flex-col border-l border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl"
        onClick={e => e.stopPropagation()}
      >
        <div className="workspace-dialog-heading flex items-center justify-between border-b border-[hsl(var(--border))] px-6 py-4">
          <div>
            <p className="text-base font-bold text-[hsl(var(--foreground))]">Assign IP Directly</p>
            <p className="font-mono text-xs text-[hsl(var(--muted-foreground))]">{poolEntry.ip}</p>
          </div>
          <button type="button" aria-label="Close dialog" onClick={onClose} className="rounded-md p-1.5 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]">
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="flex-1 overflow-y-auto space-y-5 p-6">
          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
              toast.ok
                ? 'border border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]'
                : 'border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
              {toast.msg}
            </div>
          )}

          {/* IP info */}
          <div className="rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.4)] p-4 space-y-2 text-sm">
            <Row label="IP"       value={poolEntry.ip} mono />
            <Row label="Status"   value={poolEntry.status.toUpperCase()} />
            {poolEntry.label && <Row label="Label" value={poolEntry.label} />}
            {poolEntry.proxy_host && (
              <Row label="Proxy" value={`${poolEntry.proxy_host}:${poolEntry.proxy_port}`} mono />
            )}
          </div>

          {/* UID input + lookup */}
          <div className="space-y-2">
            <label className="block text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
              Firebase UID *
            </label>
            <div className="flex gap-2">
              <input
                value={uid}
                onChange={e => { setUid(e.target.value); setUserName(null); setUserPhone(null) }}
                onKeyDown={e => { if (e.key === 'Enter') lookupUser() }}
                placeholder="Paste Firebase UID here"
                className={cn(inputCls, 'flex-1')}
              />
              <Button variant="outline" size="sm" loading={looking} onClick={lookupUser}>
                Lookup
              </Button>
            </div>
          </div>

          {/* Resolved user info */}
          {(userName || userPhone) && (
            <div className="rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.4)] p-4 space-y-2 text-sm">
              <p className="text-[11px] font-bold uppercase tracking-wider text-[hsl(var(--muted-foreground))] mb-1">User found</p>
              {userName  && <Row label="Name"  value={userName} />}
              {userPhone && <Row label="Phone" value={userPhone} />}
            </div>
          )}
        </div>

        <div className="border-t border-[hsl(var(--border))] p-4 flex gap-3">
          <Button variant="ghost" size="sm" onClick={onClose} className="flex-1 justify-center">
            Cancel
          </Button>
          <Button
            variant="primary"
            size="sm"
            icon={UserCheck}
            loading={assign.isPending}
            disabled={!uid.trim()}
            onClick={() => assign.mutate()}
            className="flex-1 justify-center"
          >
            Assign
          </Button>
        </div>
      </div>
    </div>
  )
}
