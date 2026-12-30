import { WorkspaceHeading } from '@/components/ui/Workspace'
import { useEffect, useState, useCallback } from 'react'
import { collection, query, orderBy, onSnapshot, type Timestamp } from 'firebase/firestore'
import { getFunctions, httpsCallable } from 'firebase/functions'
import { db } from '@/lib/firebase'
import {
  CreditCard, Clock, CheckCircle, XCircle,
  User, Phone, Banknote, QrCode, MessageSquare,
  X, AlertTriangle, Calendar, Settings2,
} from 'lucide-react'

// ── Types ─────────────────────────────────────────────────────────────────────
type RequestStatus = 'pending' | 'approved' | 'rejected'
type PaymentMethod = 'request' | 'qr_bank'

interface ActivationRequest {
  id:               string
  user_id:          string
  type:             string
  plan_id:          string
  plan_name:        string
  duration_months:  number
  amount:           number
  payment_method:   PaymentMethod
  status:           RequestStatus
  user_name:        string
  user_phone:       string
  note:             string
  rejection_reason?: string
  created_at:       Timestamp
  updated_at:       Timestamp
}

type Tab = 'pending' | 'approved' | 'rejected' | 'all'

// ── Helpers ───────────────────────────────────────────────────────────────────
function formatTs(ts: Timestamp): string {
  const d = ts.toDate()
  const diffMins = Math.floor((Date.now() - d.getTime()) / 60_000)
  if (diffMins < 1)  return 'Just now'
  if (diffMins < 60) return `${diffMins}m ago`
  const diffHrs = Math.floor(diffMins / 60)
  if (diffHrs < 24)  return `${diffHrs}h ago`
  return d.toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' })
}

function durationLabel(months: number): string {
  if (months === 0)  return 'Today'
  if (months === 12) return '1 Year'
  if (months === 6)  return '6 Months'
  if (months === 3)  return '3 Months'
  return '1 Month'
}

const STATUS_STYLES: Record<RequestStatus, { card: string; badge: string; icon: React.ReactNode; label: string }> = {
  pending:  { card: 'border-[hsl(var(--warn-border))]  bg-[hsl(var(--warn-bg))]',   badge: 'bg-[hsl(var(--warn-bg))]  border-[hsl(var(--warn-border))]  text-[hsl(var(--warn))]',  icon: <Clock size={11} />,       label: 'Pending'  },
  approved: { card: 'border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))]', badge: 'bg-[hsl(var(--profit-bg))] border-[hsl(var(--profit-border))] text-[hsl(var(--profit))]', icon: <CheckCircle size={11} />, label: 'Approved' },
  rejected: { card: 'border-[hsl(var(--loss-border))]    bg-[hsl(var(--loss-bg))]',      badge: 'bg-[hsl(var(--loss-bg))]    border-[hsl(var(--loss-border))]    text-[hsl(var(--loss))]',    icon: <XCircle size={11} />,     label: 'Rejected' },
}

const PAYMENT_LABELS: Record<PaymentMethod, { label: string; icon: React.ReactNode }> = {
  request: { label: 'Request Only',       icon: <MessageSquare size={12} /> },
  qr_bank: { label: 'QR / Bank Transfer', icon: <QrCode size={12} /> },
}

// ── Duration override ─────────────────────────────────────────────────────────
interface DurationOverride {
  mode:       'default' | 'days' | 'exact'
  days:       number
  startDate:  string
  expiryDate: string
}

const todayISO = () => new Date().toISOString().slice(0, 10)
const defaultOverride = (): DurationOverride => ({ mode: 'default', days: 30, startDate: todayISO(), expiryDate: todayISO() })

const DAY_PRESETS = [
  { label: '1 Week', days: 7 }, { label: '1 Month', days: 30 },
  { label: '3 Months', days: 90 }, { label: '6 Months', days: 180 }, { label: '1 Year', days: 365 },
]

function overrideSummary(ov: DurationOverride): string {
  if (ov.mode === 'default') return 'Use requested duration'
  if (ov.mode === 'exact')   return `Active ${ov.startDate} → ${ov.expiryDate}`
  const end = new Date(ov.startDate); end.setDate(end.getDate() + ov.days)
  return `${ov.days} days · starts ${ov.startDate} · ends ${end.toISOString().slice(0, 10)}`
}

// ── Toast ─────────────────────────────────────────────────────────────────────
function Toast({ ok, msg, onDone }: { ok: boolean; msg: string; onDone: () => void }) {
  useEffect(() => { const t = setTimeout(onDone, 3500); return () => clearTimeout(t) }, [onDone])
  return (
    <div className={`fixed bottom-6 left-1/2 z-[200] -translate-x-1/2 flex items-center gap-2.5 rounded-xl border px-5 py-3 text-sm font-semibold shadow-xl ${ok ? 'border-[hsl(var(--profit-border))] bg-[hsl(var(--card))] text-[hsl(var(--profit))] shadow-emerald-100' : 'border-[hsl(var(--loss-border))] bg-[hsl(var(--card))] text-[hsl(var(--loss))] shadow-red-100'}`}>
      {ok ? <CheckCircle size={16} /> : <XCircle size={16} />}
      {msg}
    </div>
  )
}

// ── Main ──────────────────────────────────────────────────────────────────────
export default function ActivationRequestsPage() {
  const [requests,      setRequests]      = useState<ActivationRequest[]>([])
  const [tab,           setTab]           = useState<Tab>('pending')
  const [loading,       setLoading]       = useState(true)
  const [actionLoading, setActionLoading] = useState<string | null>(null)
  const [toast,         setToast]         = useState<{ ok: boolean; msg: string } | null>(null)
  const [rejectModal,   setRejectModal]   = useState<{ id: string; name: string } | null>(null)
  const [rejectReason,  setRejectReason]  = useState('')
  const [overrides,     setOverrides]     = useState<Record<string, DurationOverride>>({})
  const [overrideOpen,  setOverrideOpen]  = useState<string | null>(null)

  const getOv  = (id: string) => overrides[id] ?? defaultOverride()
  const patchOv = (id: string, p: Partial<DurationOverride>) =>
    setOverrides(prev => ({ ...prev, [id]: { ...getOv(id), ...p } }))

  useEffect(() => {
    const unsub = onSnapshot(
      query(collection(db, 'activation_requests'), orderBy('created_at', 'desc')),
      snap => { setRequests(snap.docs.map(d => ({ id: d.id, ...d.data() } as ActivationRequest))); setLoading(false) },
      err  => { console.error(err); setLoading(false) },
    )
    return unsub
  }, [])

  const approve = useCallback(async (req: ActivationRequest) => {
    setActionLoading(req.id)
    try {
      const ov = overrides[req.id]
      const payload: Record<string, unknown> = { requestId: req.id }
      if (ov && ov.mode !== 'default') {
        if (ov.mode === 'exact') { payload.overrideStartDate = ov.startDate; payload.overrideExpiryDate = ov.expiryDate }
        else { payload.overrideDays = ov.days; payload.overrideStartDate = ov.startDate }
      }
      await httpsCallable(getFunctions(), 'approveActivationRequest')(payload)
      setToast({ ok: true, msg: `✅ Activated for ${req.user_phone}${ov && ov.mode !== 'default' ? ` · ${overrideSummary(ov)}` : ''}` })
      setOverrideOpen(null)
    } catch (e: unknown) {
      setToast({ ok: false, msg: `Approve failed: ${e instanceof Error ? e.message : String(e)}` })
    } finally { setActionLoading(null) }
  }, [overrides])

  const confirmReject = async () => {
    if (!rejectModal) return
    setActionLoading(rejectModal.id)
    try {
      await httpsCallable(getFunctions(), 'rejectActivationRequest')({ requestId: rejectModal.id, rejectionReason: rejectReason })
      setToast({ ok: true, msg: 'Request rejected and user notified.' })
      setRejectModal(null)
    } catch (e: unknown) {
      setToast({ ok: false, msg: `Reject failed: ${e instanceof Error ? e.message : String(e)}` })
    } finally { setActionLoading(null) }
  }

  const filtered = requests.filter(r => tab === 'all' || r.status === tab)
  const counts = {
    pending:  requests.filter(r => r.status === 'pending').length,
    approved: requests.filter(r => r.status === 'approved').length,
    rejected: requests.filter(r => r.status === 'rejected').length,
    all:      requests.length,
  }

  return (
    <div className="space-y-6">
      {toast && <Toast ok={toast.ok} msg={toast.msg} onDone={() => setToast(null)} />}

      <WorkspaceHeading title="Activation Requests" description="Review manual payments and subscription activation requests." icon={CreditCard}>
        {counts.pending > 0 && <span className="workspace-review-count"><AlertTriangle size={15} /> {counts.pending} pending approval</span>}
      </WorkspaceHeading>

      {/* Stat tabs */}
      <div className="activation-tabs grid grid-cols-2 gap-2 sm:grid-cols-4">
        {([
          { id: 'pending',  label: 'Pending',  active: 'gradient-brand border-[hsl(var(--primary))]',  inactive: 'bg-[hsl(var(--card))] border-[hsl(var(--border))] hover:border-[hsl(var(--warn-border))]',  num: 'text-[hsl(var(--warn))]',   count: counts.pending  },
          { id: 'approved', label: 'Approved', active: 'gradient-brand border-[hsl(var(--primary))]', inactive: 'bg-[hsl(var(--card))] border-[hsl(var(--border))] hover:border-[hsl(var(--profit-border))]', num: 'text-[hsl(var(--profit))]', count: counts.approved },
          { id: 'rejected', label: 'Rejected', active: 'gradient-brand border-[hsl(var(--primary))]',    inactive: 'bg-[hsl(var(--card))] border-[hsl(var(--border))] hover:border-[hsl(var(--loss-border))]',    num: 'text-[hsl(var(--loss))]',     count: counts.rejected },
          { id: 'all',      label: 'Total',    active: 'gradient-brand border-[hsl(var(--primary))]', inactive: 'bg-[hsl(var(--card))] border-[hsl(var(--border))] hover:border-[hsl(var(--primary)/0.3)]', num: 'text-[hsl(var(--primary))]',  count: counts.all      },
        ] as const).map(s => (
          <button
            key={s.id}
            onClick={() => setTab(s.id)}
            aria-pressed={tab === s.id}
            className={`rounded-xl border p-4 text-left shadow-sm transition-all ${tab === s.id ? s.active + ' shadow-md' : s.inactive}`}
          >
            <p className={`text-[10px] font-black uppercase tracking-widest ${tab === s.id ? 'text-white/70' : 'text-[hsl(var(--muted-foreground))]'}`}>{s.label}</p>
            <p className={`mt-1 text-2xl font-bold ${tab === s.id ? 'text-white' : s.num}`}>{s.count}</p>
          </button>
        ))}
      </div>

      {/* List */}
      {loading ? (
        <div className="space-y-3 py-4" role="status" aria-label="Loading activation requests">
          {[0, 1, 2].map(i => <div key={i} className="aurora-shimmer h-28 rounded-2xl" />)}
        </div>
      ) : filtered.length === 0 ? (
        <div className="rounded-xl border border-dashed border-[hsl(var(--border))] bg-[hsl(var(--card))] py-16 text-center aurora-surface">
          <CreditCard size={36} className="mx-auto mb-3 text-[hsl(var(--info))]" />
          <p className="text-sm text-[hsl(var(--muted-foreground))]">No {tab === 'all' ? '' : tab} requests</p>
        </div>
      ) : (
        <div className="space-y-4">
          {filtered.map(req => {
            const ss = STATUS_STYLES[req.status]
            const pl = PAYMENT_LABELS[req.payment_method] ?? PAYMENT_LABELS['request']
            const isActioning = actionLoading === req.id

            return (
              <div key={req.id} className={`activation-card overflow-hidden rounded-2xl border bg-[hsl(var(--card))] aurora-surface ${ss.card}`}>
                {/* Header strip */}
                <div className="flex items-center justify-between border-b border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.6)] px-5 py-3">
                  <div className="flex items-center gap-2.5">
                    <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-gradient-to-br from-[hsl(var(--primary)/0.1)] to-[hsl(var(--secondary)/0.1)]">
                      <CreditCard size={15} className="text-[hsl(var(--primary))]" />
                    </div>
                    <div>
                      <p className="text-sm font-bold text-[hsl(var(--foreground))]">{req.plan_name || req.plan_id}</p>
                      <p className="font-mono text-[10px] text-[hsl(var(--muted-foreground))]">{req.id.slice(0, 18)}…</p>
                    </div>
                  </div>
                  <span className={`inline-flex items-center gap-1 rounded-full border px-2.5 py-1 text-[10px] font-black uppercase tracking-wider ${ss.badge}`}>
                    {ss.icon} {ss.label}
                  </span>
                </div>

                <div className={req.status === "pending" ? "activation-review pending" : "activation-review"}>
                  <div className="activation-details min-w-0">
                {/* Body */}
                <div className="grid grid-cols-2 gap-4 p-5">
                  <div>
                    <p className="mb-1 text-[10px] font-black uppercase tracking-widest text-[hsl(var(--muted-foreground))]">User</p>
                    <div className="flex items-center gap-1.5">
                      <User size={12} className="shrink-0 text-[hsl(var(--primary))]" />
                      <span className="truncate text-sm font-bold text-[hsl(var(--foreground))]">{req.user_name || req.user_phone}</span>
                    </div>
                    <div className="mt-0.5 flex items-center gap-1.5">
                      <Phone size={11} className="shrink-0 text-[hsl(var(--foreground))]" />
                      <span className="text-[11px] text-[hsl(var(--muted-foreground))]">{req.user_phone}</span>
                    </div>
                  </div>
                  <div>
                    <p className="mb-1 text-[10px] font-black uppercase tracking-widest text-[hsl(var(--muted-foreground))]">Plan</p>
                    <p className="text-sm font-bold text-[hsl(var(--foreground))]">{req.plan_name || req.plan_id}</p>
                    <p className="text-[11px] text-[hsl(var(--muted-foreground))]">{durationLabel(req.duration_months)}</p>
                  </div>
                  <div>
                    <p className="mb-1 text-[10px] font-black uppercase tracking-widest text-[hsl(var(--muted-foreground))]">Amount</p>
                    <div className="flex items-center gap-1.5">
                      <Banknote size={14} className="text-[hsl(var(--profit))]" />
                      <span className="text-base font-black text-[hsl(var(--foreground))]">₹{req.amount}</span>
                    </div>
                    <div className="mt-0.5 flex items-center gap-1 text-[hsl(var(--muted-foreground))]">
                      {pl.icon}<span className="text-[11px]">{pl.label}</span>
                    </div>
                  </div>
                  <div>
                    <p className="mb-1 text-[10px] font-black uppercase tracking-widest text-[hsl(var(--muted-foreground))]">Requested</p>
                    <p className="text-sm font-medium text-[hsl(var(--muted-foreground))]">{formatTs(req.created_at)}</p>
                    {req.updated_at && req.status !== 'pending' && (
                      <p className="mt-0.5 text-[11px] text-[hsl(var(--muted-foreground))]">
                        {req.status === 'approved' ? 'Approved' : 'Rejected'}: {formatTs(req.updated_at)}
                      </p>
                    )}
                  </div>
                </div>

                {req.note && (
                  <div className="px-5 pb-3">
                    <div className="rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--info-bg))] px-3 py-2 text-xs italic text-[hsl(var(--muted-foreground))]">
                      💬 "{req.note}"
                    </div>
                  </div>
                )}

                {req.status === 'rejected' && req.rejection_reason && (
                  <div className="px-5 pb-3">
                    <div className="rounded-lg border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] px-3 py-2 text-xs text-[hsl(var(--loss))]">
                      ❌ Reason: {req.rejection_reason}
                    </div>
                  </div>
                )}

                  </div>
                {/* Actions */}
                {req.status === 'pending' && (
                  <div className="activation-actions space-y-3 p-5">
                    {/* Override toggle */}
                    <button
                      onClick={() => setOverrideOpen(overrideOpen === req.id ? null : req.id)}
                      className={`flex w-full items-center justify-between rounded-xl border px-3 py-2 text-xs font-bold transition-all ${
                        overrideOpen === req.id
                          ? 'border-[hsl(var(--primary)/0.3)] bg-[hsl(var(--primary)/0.05)] text-[hsl(var(--primary))]'
                          : getOv(req.id).mode !== 'default'
                            ? 'border-[hsl(var(--warn-border))] bg-[hsl(var(--warn-bg))] text-[hsl(var(--warn))]'
                            : 'border-[hsl(var(--border))] bg-[hsl(var(--muted))] text-[hsl(var(--muted-foreground))] hover:border-[hsl(var(--primary)/0.3)] hover:text-[hsl(var(--primary))]'
                      }`}
                    >
                      <span className="flex items-center gap-1.5">
                        <Settings2 size={12} />
                        {getOv(req.id).mode !== 'default' ? `Override: ${overrideSummary(getOv(req.id))}` : 'Override plan duration (optional)'}
                      </span>
                      <span className="text-[10px] opacity-50">{overrideOpen === req.id ? '▲' : '▼'}</span>
                    </button>

                    {overrideOpen === req.id && (
                      <div className="space-y-4 rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.8)] p-4">
                        <div className="flex gap-2">
                          {(['default', 'days', 'exact'] as const).map(m => (
                            <button key={m} onClick={() => patchOv(req.id, { mode: m })}
                              className={`flex-1 rounded-lg border py-1.5 text-[11px] font-black uppercase tracking-wide transition-all ${
                                getOv(req.id).mode === m
                                  ? 'gradient-brand border-[hsl(var(--primary))] text-white'
                                  : 'border-[hsl(var(--border))] bg-[hsl(var(--card))] text-[hsl(var(--muted-foreground))] hover:border-[hsl(var(--primary)/0.4)]'
                              }`}>
                              {m === 'default' ? 'Default' : m === 'days' ? '# Days' : 'Exact Date'}
                            </button>
                          ))}
                        </div>

                        {getOv(req.id).mode === 'days' && (
                          <div className="space-y-3">
                            <div className="flex flex-wrap gap-2">
                              {DAY_PRESETS.map(p => (
                                <button key={p.days} onClick={() => patchOv(req.id, { days: p.days })}
                                  className={`rounded-full border px-3 py-1 text-[11px] font-bold transition-all ${getOv(req.id).days === p.days ? 'gradient-brand border-[hsl(var(--primary))] text-white' : 'border-[hsl(var(--border))] bg-[hsl(var(--card))] text-[hsl(var(--muted-foreground))] hover:border-[hsl(var(--primary)/0.4)]'}`}>
                                  {p.label}
                                </button>
                              ))}
                            </div>
                            <div className="flex items-center gap-2">
                              <label className="shrink-0 text-[10px] font-black uppercase tracking-widest text-[hsl(var(--muted-foreground))]">Custom days</label>
                              <input type="number" min={1} max={1825} value={getOv(req.id).days}
                                onChange={e => patchOv(req.id, { days: Math.max(1, parseInt(e.target.value) || 1) })}
                                className="w-20 rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--card))] px-2 py-1.5 text-center text-xs text-[hsl(var(--foreground))] outline-none focus:border-[hsl(var(--primary))] aurora-surface" />
                            </div>
                            <div className="flex items-center gap-2">
                              <Calendar size={12} className="shrink-0 text-[hsl(var(--muted-foreground))]" />
                              <label className="shrink-0 text-[10px] font-black uppercase tracking-widest text-[hsl(var(--muted-foreground))]">Start date</label>
                              <input type="date" value={getOv(req.id).startDate}
                                onChange={e => patchOv(req.id, { startDate: e.target.value })}
                                className="flex-1 rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--card))] px-2 py-1.5 text-xs text-[hsl(var(--foreground))] outline-none focus:border-[hsl(var(--primary))] aurora-surface" />
                            </div>
                            <p className="rounded-lg bg-[hsl(var(--primary)/0.08)] px-3 py-1.5 text-[11px] font-medium text-[hsl(var(--primary))]">{overrideSummary(getOv(req.id))}</p>
                          </div>
                        )}

                        {getOv(req.id).mode === 'exact' && (
                          <div className="space-y-3">
                            {(['startDate', 'expiryDate'] as const).map(field => (
                              <div key={field} className="flex items-center gap-2">
                                <Calendar size={12} className="shrink-0 text-[hsl(var(--muted-foreground))]" />
                                <label className="shrink-0 text-[10px] font-black uppercase tracking-widest text-[hsl(var(--muted-foreground))]">{field === 'startDate' ? 'Start date' : 'Active till'}</label>
                                <input type="date" value={getOv(req.id)[field]}
                                  min={field === 'expiryDate' ? getOv(req.id).startDate : undefined}
                                  onChange={e => patchOv(req.id, { [field]: e.target.value })}
                                  className="flex-1 rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--card))] px-2 py-1.5 text-xs text-[hsl(var(--foreground))] outline-none focus:border-[hsl(var(--primary))] aurora-surface" />
                              </div>
                            ))}
                            <p className="rounded-lg bg-[hsl(var(--primary)/0.08)] px-3 py-1.5 text-[11px] font-medium text-[hsl(var(--primary))]">{overrideSummary(getOv(req.id))}</p>
                          </div>
                        )}

                        {getOv(req.id).mode !== 'default' && (
                          <button onClick={() => patchOv(req.id, { mode: 'default' })}
                            className="text-[11px] text-[hsl(var(--muted-foreground))] underline hover:text-[hsl(var(--loss))] transition-colors">
                            Reset to requested duration
                          </button>
                        )}
                      </div>
                    )}

                    <div className="grid gap-2">
                      <button disabled={isActioning} onClick={() => approve(req)}
                        className="flex flex-1 items-center justify-center gap-2 rounded-xl gradient-brand py-3 text-xs font-semibold text-white transition-all hover:bg-emerald-500 disabled:opacity-50">
                        {isActioning ? <div className="h-3 w-5 shrink-0 rounded-md aurora-shimmer-on-action" /> : <CheckCircle size={14} />}
                        Approve &amp; Activate
                      </button>
                      <button disabled={isActioning} onClick={() => { setRejectReason(''); setRejectModal({ id: req.id, name: req.user_phone }) }}
                        className="flex flex-1 items-center justify-center gap-2 rounded-xl border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] py-3 text-xs font-semibold text-[hsl(var(--loss))] transition-all hover:bg-[hsl(var(--loss-bg))] disabled:opacity-50">
                        <XCircle size={14} /> Reject
                      </button>
                    </div>
                  </div>
                )}
                </div>
              </div>
            )
          })}
        </div>
      )}

      {/* Reject modal */}
      {rejectModal && (
        <div className="workspace-overlay fixed inset-0 z-[100] flex items-center justify-center overflow-y-auto bg-black/40 p-4 backdrop-blur-sm" onClick={() => setRejectModal(null)}>
          <div className="w-full max-w-md overflow-hidden rounded-2xl border border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl" onClick={e => e.stopPropagation()}>
            <div className="h-1 w-full gradient-brand" />
            <div className="workspace-dialog-heading flex items-center justify-between border-b border-[hsl(var(--border))] px-6 py-4">
              <h2 className="text-sm font-black uppercase tracking-wider text-[hsl(var(--foreground))]">Reject Request</h2>
              <button onClick={() => setRejectModal(null)} className="rounded-md p-1 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--muted-foreground))]"><X size={18} /></button>
            </div>
            <div className="space-y-4 p-6">
              <p className="text-sm text-[hsl(var(--muted-foreground))]">
                Rejecting request from <span className="font-bold text-[hsl(var(--foreground))]">{rejectModal.name}</span>. The user will receive a push notification.
              </p>
              <div>
                <label className="mb-1.5 block text-[10px] font-black uppercase tracking-widest text-[hsl(var(--muted-foreground))]">Reason (optional)</label>
                <textarea rows={3}
                  className="w-full resize-none rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--muted))] px-4 py-3 text-sm text-[hsl(var(--foreground))] outline-none placeholder:text-[hsl(var(--muted-foreground))] focus:border-[hsl(var(--loss))] focus:ring-1 focus:ring-[hsl(var(--loss))]"
                  placeholder="e.g. Payment not received, invalid screenshot..."
                  value={rejectReason} onChange={e => setRejectReason(e.target.value)} />
              </div>
            </div>
            <div className="flex gap-3 border-t border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.6)] p-5">
              <button className="flex-1 py-2.5 text-xs font-bold text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--muted-foreground))] transition-colors" onClick={() => setRejectModal(null)}>Cancel</button>
              <button disabled={actionLoading === rejectModal.id}
                className="flex flex-1 items-center justify-center gap-2 rounded-xl bg-red-600 py-2.5 text-xs font-black uppercase tracking-wider text-white transition-all hover:bg-red-500 disabled:opacity-50"
                onClick={confirmReject}>
                {actionLoading === rejectModal.id ? <div className="h-3 w-5 shrink-0 rounded-md aurora-shimmer-on-action" /> : <XCircle size={14} />}
                Confirm Reject
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
