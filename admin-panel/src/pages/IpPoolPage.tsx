import { useState } from 'react'
import {
  collection, query, getDocs, doc, addDoc, updateDoc, deleteDoc,
  serverTimestamp, orderBy, where, limit, writeBatch, getDoc, deleteField,
} from 'firebase/firestore'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import {
  Network, Plus, X, Check, Ban, Clock,
  Copy, Trash2, UserCheck, UserX, AlertTriangle,
  CheckCircle2, RefreshCw, Search,
} from 'lucide-react'
import { db } from '@/lib/firebase'
import { fmtDate, cn } from '@/lib/utils'
import Badge from '@/components/ui/Badge'
import Button from '@/components/ui/Button'

// ── Types ─────────────────────────────────────────────────────────────────────

type IpStatus = 'free' | 'assigned' | 'reserved'

interface IpEntry {
  id:          string
  ip:          string
  label?:      string         // admin note e.g. "Hetzner VPS #2"
  status:      IpStatus
  assigned_to: string | null  // Firebase UID or null
  assigned_at: unknown
  created_at:  unknown
  // resolved from users collection (not stored)
  userName?:   string
  userPhone?:  string
}

interface IpRequest {
  id:           string
  user_id:      string
  status:       'pending' | 'approved' | 'rejected'
  requested_at: unknown
  resolved_at:  unknown
  note?:        string
  // resolved
  userName?:    string
  userPhone?:   string
  assignedIp?:  string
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
        id:          d.id,
        ip:          data.ip          as string,
        label:       data.label       as string | undefined,
        status:      data.status      as IpStatus,
        assigned_to: data.assigned_to as string | null,
        assigned_at: data.assigned_at,
        created_at:  data.created_at,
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

// ── Add IP Modal ──────────────────────────────────────────────────────────────

function AddIpModal({ onClose }: { onClose: () => void }) {
  const qc = useQueryClient()
  const [ip,    setIp]    = useState('')
  const [label, setLabel] = useState('')
  const [toast, setToast] = useState<{ ok: boolean; msg: string } | null>(null)

  const ipRegex = /^(\d{1,3}\.){3}\d{1,3}$/

  const save = useMutation({
    mutationFn: async () => {
      if (!ipRegex.test(ip.trim())) throw new Error('Invalid IP address format')
      // Check for duplicate
      const existing = await getDocs(
        query(collection(db, 'ip_pool'), where('ip', '==', ip.trim()))
      )
      if (!existing.empty) throw new Error('This IP already exists in the pool')
      await addDoc(collection(db, 'ip_pool'), {
        ip:          ip.trim(),
        label:       label.trim() || null,
        status:      'free',
        assigned_to: null,
        assigned_at: null,
        created_at:  serverTimestamp(),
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
    'w-full rounded-lg border border-gray-700 bg-gray-800 px-3 py-2 text-sm text-white',
    'placeholder-gray-600 focus:outline-none focus:ring-2 focus:ring-indigo-500',
  )

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4">
      <div className="w-full max-w-sm rounded-2xl border border-gray-800 bg-gray-900 shadow-2xl">
        <div className="flex items-center justify-between border-b border-gray-800 px-5 py-4">
          <h2 className="text-base font-bold text-white">Add IP to Pool</h2>
          <button onClick={onClose} className="rounded-md p-1 text-gray-500 hover:text-white">
            <X className="h-4 w-4" />
          </button>
        </div>
        <div className="space-y-4 px-5 py-4">
          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
              toast.ok
                ? 'border border-emerald-800 bg-emerald-950 text-emerald-300'
                : 'border border-red-800 bg-red-950 text-red-300',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
              {toast.msg}
            </div>
          )}
          <div className="space-y-1.5">
            <label className="block text-[11px] font-semibold uppercase tracking-wider text-gray-500">
              IP Address *
            </label>
            <input
              value={ip}
              onChange={e => setIp(e.target.value)}
              placeholder="31.172.87.142"
              className={inputCls}
            />
          </div>
          <div className="space-y-1.5">
            <label className="block text-[11px] font-semibold uppercase tracking-wider text-gray-500">
              Label (optional)
            </label>
            <input
              value={label}
              onChange={e => setLabel(e.target.value)}
              placeholder="Hetzner VPS #2"
              className={inputCls}
            />
          </div>
          <div className="flex justify-end gap-3 border-t border-gray-800 pt-3">
            <Button variant="ghost" onClick={onClose}>Cancel</Button>
            <Button
              variant="primary"
              loading={save.isPending}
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

// ── Assign IP Drawer ──────────────────────────────────────────────────────────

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

      // Update ip_pool doc
      batch.update(doc(db, 'ip_pool', selectedIpId), {
        status:      'assigned',
        assigned_to: request.user_id,
        assigned_at: serverTimestamp(),
      })

      // Update ip_request doc
      batch.update(doc(db, 'ip_requests', request.id), {
        status:         'approved',
        assigned_ip_id: selectedIpId,
        resolved_at:    serverTimestamp(),
      })

      // Write assigned_ip to user's doc for quick lookup by the app
      batch.update(doc(db, 'users', request.user_id), {
        assigned_ip:    ipEntry.ip,
        assigned_ip_id: selectedIpId,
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
    <div className="fixed inset-0 z-50 flex justify-end bg-black/60" onClick={onClose}>
      <div
        className="flex h-full w-full max-w-md flex-col border-l border-gray-800 bg-gray-900 shadow-2xl"
        onClick={e => e.stopPropagation()}
      >
        <div className="flex items-center justify-between border-b border-gray-800 px-6 py-4">
          <div>
            <p className="text-base font-bold text-white">Assign IP</p>
            <p className="text-xs text-gray-500">
              {request.userName || request.user_id.slice(0, 16) + '…'}
            </p>
          </div>
          <button onClick={onClose} className="rounded-md p-1.5 text-gray-400 hover:text-white">
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="flex-1 overflow-y-auto space-y-5 p-6">
          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
              toast.ok
                ? 'border border-emerald-800 bg-emerald-950 text-emerald-300'
                : 'border border-red-800 bg-red-950 text-red-300',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
              {toast.msg}
            </div>
          )}

          {/* Request info */}
          <div className="rounded-xl border border-gray-800 bg-gray-800/40 p-4 space-y-2 text-sm">
            <Row label="User ID"    value={request.user_id} mono />
            <Row label="Phone"      value={request.userPhone ?? '—'} />
            <Row label="Requested"  value={fmtDate(request.requested_at as any)} />
            {request.note && <Row label="Note" value={request.note} />}
          </div>

          {/* Free IPs picker */}
          <div className="space-y-2">
            <p className="text-[11px] font-bold uppercase tracking-wider text-gray-500">
              Available IPs ({freeIps.length})
            </p>
            {freeIps.length === 0 ? (
              <p className="rounded-lg border border-gray-800 py-6 text-center text-sm text-gray-600">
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
                        ? 'border-indigo-500 bg-indigo-600/10'
                        : 'border-gray-800 hover:border-gray-700',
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
                      <p className="font-mono text-sm text-white">{ip.ip}</p>
                      {ip.label && <p className="text-[11px] text-gray-500">{ip.label}</p>}
                    </div>
                    <Badge variant="success">FREE</Badge>
                  </label>
                ))}
              </div>
            )}
          </div>
        </div>

        {/* Footer actions */}
        <div className="border-t border-gray-800 p-4 flex gap-3">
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

      // Free the IP
      batch.update(doc(db, 'ip_pool', entry.id), {
        status:      'free',
        assigned_to: null,
        assigned_at: null,
      })

      // Remove from user doc
      if (entry.assigned_to) {
        batch.update(doc(db, 'users', entry.assigned_to), {
          assigned_ip:    deleteField(),
          assigned_ip_id: deleteField(),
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
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4">
      <div className="w-full max-w-sm rounded-2xl border border-gray-800 bg-gray-900 shadow-2xl">
        <div className="flex items-center justify-between border-b border-gray-800 px-5 py-4">
          <h2 className="text-base font-bold text-white">Revoke IP</h2>
          <button onClick={onClose} className="rounded-md p-1 text-gray-500 hover:text-white">
            <X className="h-4 w-4" />
          </button>
        </div>
        <div className="space-y-4 px-5 py-4">
          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
              toast.ok
                ? 'border border-emerald-800 bg-emerald-950 text-emerald-300'
                : 'border border-red-800 bg-red-950 text-red-300',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
              {toast.msg}
            </div>
          )}
          <div className="rounded-xl border border-amber-800/40 bg-amber-950/30 p-4 text-sm text-amber-300 space-y-1">
            <div className="flex items-center gap-2 font-semibold">
              <AlertTriangle className="h-4 w-4" />
              Confirm revoke
            </div>
            <p className="text-amber-400/70">
              IP <span className="font-mono font-bold text-amber-300">{entry.ip}</span> will be
              freed. The user will lose their assigned IP immediately.
            </p>
          </div>
          <div className="flex justify-end gap-3 border-t border-gray-800 pt-3">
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
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4">
      <div className="w-full max-w-sm rounded-2xl border border-gray-800 bg-gray-900 shadow-2xl p-5 space-y-4">
        {toast && (
          <div className={cn(
            'flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm',
            toast.ok
              ? 'border border-emerald-800 bg-emerald-950 text-emerald-300'
              : 'border border-red-800 bg-red-950 text-red-300',
          )}>
            {toast.ok ? <CheckCircle2 className="h-4 w-4" /> : <AlertTriangle className="h-4 w-4" />}
            {toast.msg}
          </div>
        )}
        <p className="text-sm text-gray-300">
          Permanently remove <span className="font-mono font-bold text-white">{entry.ip}</span> from the pool?
          {entry.status === 'assigned' && (
            <span className="block mt-1 text-red-400 font-semibold">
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

// ── Helpers ───────────────────────────────────────────────────────────────────

function Row({ label, value, mono }: { label: string; value: string; mono?: boolean }) {
  return (
    <div className="flex justify-between gap-4">
      <span className="text-gray-500">{label}</span>
      <span className={cn('text-right text-white', mono && 'font-mono text-xs')}>{value}</span>
    </div>
  )
}

function copyToClipboard(text: string) {
  navigator.clipboard.writeText(text).catch(() => {})
}

// ── Main Page ─────────────────────────────────────────────────────────────────
export default function IpPoolPage() {

  const [tab,          setTab]          = useState<'pool' | 'requests'>('pool')
  const [search,       setSearch]       = useState('')
  const [showAddModal, setShowAddModal] = useState(false)
  const [assignReq,    setAssignReq]    = useState<IpRequest | null>(null)
  const [revokeEntry,  setRevokeEntry]  = useState<IpEntry | null>(null)
  const [deleteEntry,  setDeleteEntry]  = useState<IpEntry | null>(null)
  const [copied,       setCopied]       = useState<string | null>(null)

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

  const freeIps     = pool.filter(e => e.status === 'free')
  const assignedIps = pool.filter(e => e.status === 'assigned')
  const pendingReqs = requests.filter(r => r.status === 'pending')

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

  return (
    <div className="space-y-5">

      {/* Header */}
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-xl font-bold text-white">IP Pool</h1>
          <p className="mt-0.5 text-xs text-gray-500">
            {pool.length} total · {freeIps.length} free · {assignedIps.length} assigned
            {pendingReqs.length > 0 && (
              <span className="ml-2 rounded-full bg-amber-600/20 px-2 py-0.5 text-amber-400 font-bold">
                {pendingReqs.length} pending request{pendingReqs.length > 1 ? 's' : ''}
              </span>
            )}
          </p>
        </div>
        <div className="flex items-center gap-2">
          <Button
            variant="ghost"
            size="sm"
            icon={RefreshCw}
            onClick={() => { refetchPool(); refetchReqs() }}
            loading={poolLoading || reqLoading}
          >
            Refresh
          </Button>
          <Button icon={Plus} size="sm" onClick={() => setShowAddModal(true)}>
            Add IP
          </Button>
        </div>
      </div>

      {/* Stats strip */}
      <div className="grid grid-cols-3 gap-3">
        {[
          { label: 'Total IPs',    value: pool.length,          color: 'text-white' },
          { label: 'Free',         value: freeIps.length,       color: 'text-emerald-400' },
          { label: 'Pending Reqs', value: pendingReqs.length,   color: pendingReqs.length > 0 ? 'text-amber-400' : 'text-gray-500' },
        ].map(({ label, value, color }) => (
          <div key={label} className="rounded-xl border border-gray-800 bg-gray-900 p-4 text-center">
            <p className={cn('text-2xl font-bold', color)}>{value}</p>
            <p className="mt-0.5 text-[11px] text-gray-500">{label}</p>
          </div>
        ))}
      </div>

      {/* Tabs + Search */}
      <div className="flex flex-wrap items-center gap-3">
        <div className="flex rounded-lg border border-gray-800 bg-gray-900 p-0.5">
          {(['pool', 'requests'] as const).map(t => (
            <button
              key={t}
              onClick={() => setTab(t)}
              className={cn(
                'rounded-md px-4 py-1.5 text-sm font-semibold transition-colors capitalize',
                tab === t ? 'bg-indigo-600 text-white' : 'text-gray-500 hover:text-white',
              )}
            >
              {t === 'requests' ? `Requests${pendingReqs.length > 0 ? ` (${pendingReqs.length})` : ''}` : 'IP Pool'}
            </button>
          ))}
        </div>
        <div className="relative min-w-[220px]">
          <Search className="absolute left-3 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-gray-500" />
          <input
            value={search}
            onChange={e => setSearch(e.target.value)}
            placeholder="Search IP, user, label…"
            className="w-full rounded-lg border border-gray-700 bg-gray-800 py-2 pl-9 pr-3 text-sm text-white placeholder-gray-600 focus:outline-none focus:ring-2 focus:ring-indigo-500"
          />
        </div>
      </div>

      {/* ── IP Pool Tab ── */}
      {tab === 'pool' && (
        <div className="overflow-hidden rounded-xl border border-gray-800 bg-gray-900">
          {poolLoading ? (
            <div className="space-y-px">
              {Array.from({ length: 5 }).map((_, i) => (
                <div key={i} className="h-14 animate-pulse bg-gray-800/60" style={{ opacity: 1 - i * 0.1 }} />
              ))}
            </div>
          ) : filteredPool.length === 0 ? (
            <div className="flex flex-col items-center gap-2 py-16 text-gray-600">
              <Network className="h-8 w-8" />
              <p className="text-sm">{pool.length === 0 ? 'No IPs in pool yet' : 'No results'}</p>
            </div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead>
                  <tr className="border-b border-gray-800 text-left text-[11px] font-semibold uppercase tracking-wider text-gray-500">
                    <th className="px-4 py-3">IP Address</th>
                    <th className="px-4 py-3">Status</th>
                    <th className="px-4 py-3">Assigned To</th>
                    <th className="px-4 py-3">Assigned At</th>
                    <th className="px-4 py-3 text-right">Actions</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-gray-800">
                  {filteredPool.map(entry => (
                    <tr key={entry.id} className="hover:bg-gray-800/40 transition-colors">
                      <td className="px-4 py-3">
                        <div className="flex items-center gap-2">
                          <span className="font-mono text-sm font-semibold text-white">{entry.ip}</span>
                          <button
                            onClick={() => handleCopy(entry.ip)}
                            className="rounded p-0.5 text-gray-600 hover:text-gray-300"
                            title="Copy IP"
                          >
                            {copied === entry.ip
                              ? <Check className="h-3.5 w-3.5 text-emerald-400" />
                              : <Copy className="h-3.5 w-3.5" />}
                          </button>
                        </div>
                        {entry.label && (
                          <p className="text-[11px] text-gray-500">{entry.label}</p>
                        )}
                      </td>
                      <td className="px-4 py-3">
                        <Badge variant={statusVariant(entry.status) as any}>
                          {entry.status.toUpperCase()}
                        </Badge>
                      </td>
                      <td className="px-4 py-3">
                        {entry.assigned_to ? (
                          <div>
                            <p className="text-sm text-white">{entry.userName || '—'}</p>
                            <p className="font-mono text-[11px] text-gray-500">
                              {entry.userPhone || entry.assigned_to.slice(0, 16) + '…'}
                            </p>
                          </div>
                        ) : (
                          <span className="text-gray-600">—</span>
                        )}
                      </td>
                      <td className="px-4 py-3 text-xs text-gray-500">
                        {entry.assigned_at ? fmtDate(entry.assigned_at as any) : '—'}
                      </td>
                      <td className="px-4 py-3 text-right">
                        <div className="flex items-center justify-end gap-1.5">
                          {entry.status === 'assigned' && (
                            <button
                              onClick={() => setRevokeEntry(entry)}
                              className="inline-flex items-center gap-1 rounded-lg border border-gray-700 px-2.5 py-1.5 text-xs text-amber-400 hover:bg-amber-900/30"
                              title="Revoke assignment"
                            >
                              <UserX className="h-3.5 w-3.5" /> Revoke
                            </button>
                          )}
                          <button
                            onClick={() => setDeleteEntry(entry)}
                            className="inline-flex items-center gap-1 rounded-lg border border-gray-700 px-2.5 py-1.5 text-xs text-red-400 hover:bg-red-900/30"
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

      {/* ── Requests Tab ── */}
      {tab === 'requests' && (
        <div className="overflow-hidden rounded-xl border border-gray-800 bg-gray-900">
          {reqLoading ? (
            <div className="space-y-px">
              {Array.from({ length: 4 }).map((_, i) => (
                <div key={i} className="h-14 animate-pulse bg-gray-800/60" style={{ opacity: 1 - i * 0.1 }} />
              ))}
            </div>
          ) : filteredReqs.length === 0 ? (
            <div className="flex flex-col items-center gap-2 py-16 text-gray-600">
              <Clock className="h-8 w-8" />
              <p className="text-sm">{requests.length === 0 ? 'No IP requests yet' : 'No results'}</p>
            </div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead>
                  <tr className="border-b border-gray-800 text-left text-[11px] font-semibold uppercase tracking-wider text-gray-500">
                    <th className="px-4 py-3">User</th>
                    <th className="px-4 py-3">Status</th>
                    <th className="px-4 py-3">Assigned IP</th>
                    <th className="px-4 py-3">Requested</th>
                    <th className="px-4 py-3 text-right">Action</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-gray-800">
                  {filteredReqs.map(r => (
                    <tr key={r.id} className="hover:bg-gray-800/40 transition-colors">
                      <td className="px-4 py-3">
                        <p className="font-semibold text-white">{r.userName || '—'}</p>
                        <p className="text-[11px] text-gray-500">{r.userPhone || r.user_id.slice(0, 16) + '…'}</p>
                      </td>
                      <td className="px-4 py-3">
                        <Badge variant={reqVariant(r.status) as any}>
                          {r.status.toUpperCase()}
                        </Badge>
                      </td>
                      <td className="px-4 py-3 font-mono text-sm text-gray-300">
                        {r.assignedIp ?? '—'}
                      </td>
                      <td className="px-4 py-3 text-xs text-gray-500">
                        {fmtDate(r.requested_at as any)}
                      </td>
                      <td className="px-4 py-3 text-right">
                        {r.status === 'pending' ? (
                          <button
                            onClick={() => setAssignReq(r)}
                            className="inline-flex items-center gap-1 rounded-lg border border-indigo-700 bg-indigo-600/15 px-2.5 py-1.5 text-xs text-indigo-400 hover:bg-indigo-600/25"
                          >
                            <UserCheck className="h-3.5 w-3.5" /> Review
                          </button>
                        ) : (
                          <span className="text-xs text-gray-600">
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

      {/* Modals / Drawers */}
      {showAddModal && <AddIpModal onClose={() => setShowAddModal(false)} />}
      {assignReq    && <AssignDrawer request={assignReq} freeIps={freeIps} onClose={() => setAssignReq(null)} />}
      {revokeEntry  && <RevokeModal  entry={revokeEntry}                   onClose={() => setRevokeEntry(null)} />}
      {deleteEntry  && <DeleteIpModal entry={deleteEntry}                  onClose={() => setDeleteEntry(null)} />}
    </div>
  )
}
