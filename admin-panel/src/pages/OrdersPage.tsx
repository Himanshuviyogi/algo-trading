import { WorkspaceHeading, MetricRail, RecordWorkspace } from '@/components/ui/Workspace'
import { useState, useEffect } from 'react'
import {
  collection, query, orderBy, limit, onSnapshot,
  where, type QueryConstraint,
} from 'firebase/firestore'
import { db } from '@/lib/firebase'
import { fmtDate, cn } from '@/lib/utils'
import { Search, Layers, AlertTriangle } from 'lucide-react'
import Badge from '@/components/ui/Badge'

// ── Types ─────────────────────────────────────────────────────────────────────

interface Order {
  id:               string
  user_id:          string
  symbol:           string
  exchange:         string
  action:           string
  order_type:       string
  quantity:         number
  price:            number
  angel_order_id?:  string | null
  status:           string
  rejection_reason?: string | null
  order_role?:      string
  placed_at:        unknown
  updated_at:       unknown
  strategy_id?:     string
}

// ── Real-time hook ────────────────────────────────────────────────────────────

function useOrders(filterStatus: string, filterAction: string, searchUid: string) {
  const [orders,  setOrders]  = useState<Order[]>([])
  const [loading, setLoading] = useState(true)
  const [error,   setError]   = useState<string | null>(null)

  useEffect(() => {
    setLoading(true)
    const constraints: QueryConstraint[] = [
      orderBy('placed_at', 'desc'),
      limit(200),
    ]
    if (filterStatus !== 'all') constraints.unshift(where('status', '==', filterStatus))

    const q = query(collection(db, 'orders'), ...constraints)

    const unsub = onSnapshot(q,
      snap => {
        let docs = snap.docs.map(d => ({ id: d.id, ...d.data() } as Order))
        if (filterAction !== 'all') docs = docs.filter(o => o.action === filterAction)
        if (searchUid.trim()) docs = docs.filter(o => o.user_id.includes(searchUid.trim()) || o.symbol.toUpperCase().includes(searchUid.trim().toUpperCase()))
        setOrders(docs)
        setLoading(false)
      },
      err => { setError(err.message); setLoading(false) },
    )
    return unsub
  }, [filterStatus, filterAction, searchUid])

  return { orders, loading, error }
}

// ── Status / role badge helpers ───────────────────────────────────────────────

function statusBadge(status: string) {
  const map: Record<string, 'success' | 'warning' | 'danger' | 'muted' | 'info'> = {
    complete:  'success',
    open:      'info',
    pending:   'warning',
    rejected:  'danger',
    cancelled: 'muted',
  }
  return <Badge variant={map[status] ?? 'muted'}>{status}</Badge>
}

function roleBadge(role?: string | null) {
  if (!role || role === 'entry') return null
  const map: Record<string, string> = {
    exit:           'bg-purple-600/15 text-purple-400',
    bracket_sl:     'bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
    bracket_target: 'bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]',
  }
  return (
    <span className={cn('rounded-full px-2 py-0.5 text-[9px] font-bold uppercase', map[role] ?? 'bg-[hsl(var(--muted))] text-[hsl(var(--muted-foreground))]')}>
      {role.replace('_', ' ')}
    </span>
  )
}

// ── Page ──────────────────────────────────────────────────────────────────────

const STATUS_OPTIONS = ['all', 'complete', 'open', 'pending', 'rejected', 'cancelled']
const ACTION_OPTIONS = ['all', 'BUY', 'SELL']

export default function OrdersPage() {
  const [filterStatus, setFilterStatus] = useState('all')
  const [filterAction, setFilterAction] = useState('all')
  const [search,       setSearch]       = useState('')

  const { orders, loading, error } = useOrders(filterStatus, filterAction, search)

  const counts = {
    complete:  orders.filter(o => o.status === 'complete').length,
    active:    orders.filter(o => o.status === 'open' || o.status === 'pending').length,
    rejected:  orders.filter(o => o.status === 'rejected' || o.status === 'cancelled').length,
  }

  return (
    <div className="space-y-5">

      <WorkspaceHeading title="Orders" description="Track broker order execution and status." icon={Layers}>
        <span className="workspace-live">Order stream</span>
      </WorkspaceHeading>
      <MetricRail loading={loading} items={[
        { label: 'Orders shown', value: orders.length },
        { label: 'Open / pending', value: counts.active, tone: 'brand' },
        { label: 'Complete', value: counts.complete, tone: 'positive' },
        { label: 'Rejected / cancelled', value: counts.rejected, tone: 'negative' },
      ]} />

      <RecordWorkspace title="Execution ledger" count={orders.length} loading={loading} onReset={() => { setSearch(''); setFilterStatus('all'); setFilterAction('all') }}>
      {/* Filters */}
      <div className="workspace-filters">
        <div className="relative min-w-[220px]">
          <Search className="absolute left-3 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-[hsl(var(--muted-foreground))]" />
          <input value={search} onChange={e => setSearch(e.target.value)}
            placeholder="Symbol or user UID…"
            className="w-full rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] py-2 pl-9 pr-3 text-sm text-[hsl(var(--foreground))] placeholder-[hsl(var(--muted-foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]" />
        </div>

        <select value={filterStatus} onChange={e => setFilterStatus(e.target.value)}
          className="rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] px-3 py-2 text-sm text-[hsl(var(--foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]">
          {STATUS_OPTIONS.map(s => <option key={s} value={s}>{s === 'all' ? 'All Status' : s}</option>)}
        </select>

        <select value={filterAction} onChange={e => setFilterAction(e.target.value)}
          className="rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] px-3 py-2 text-sm text-[hsl(var(--foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]">
          {ACTION_OPTIONS.map(a => <option key={a} value={a}>{a === 'all' ? 'All Actions' : a}</option>)}
        </select>
      </div>

      {/* Error */}
      {error && (
        <div className="flex items-center gap-2 rounded-lg border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] px-4 py-3 text-sm text-[hsl(var(--loss))]">
          <AlertTriangle className="h-4 w-4 shrink-0" /> {error}
        </div>
      )}

      {/* Table */}
      <div className="record-body overflow-hidden">
        {loading ? (
          <div className="space-y-px">
            {Array.from({ length: 8 }).map((_, i) => (
              <div key={i} className="h-14 aurora-shimmer bg-[hsl(var(--muted)/0.6)]" style={{ opacity: 1 - i * 0.1 }} />
            ))}
          </div>
        ) : orders.length === 0 ? (
          <div className="flex flex-col items-center gap-2 py-16 text-[hsl(var(--muted-foreground))]">
            <Layers className="h-8 w-8" />
            <p className="text-sm">No orders match your filters</p>
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table aria-label="Execution ledger" className="w-full text-sm">
              <thead>
                <tr className="border-b border-[hsl(var(--border))] text-left text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
                  <th className="px-4 py-3">Symbol</th>
                  <th className="px-4 py-3">User</th>
                  <th className="px-4 py-3">Side</th>
                  <th className="px-4 py-3">Qty × Price</th>
                  <th className="px-4 py-3">Type</th>
                  <th className="px-4 py-3">Angel ID</th>
                  <th className="px-4 py-3">Status</th>
                  <th className="px-4 py-3">Placed</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-[hsl(var(--border))]">
                {orders.map(o => (
                  <tr key={o.id} className="hover:bg-[hsl(var(--muted)/0.4)] transition-colors">
                    <td data-label="Symbol" className="px-4 py-3">
                      <div>
                        <span className="font-semibold text-[hsl(var(--foreground))]">{o.symbol}</span>
                        <span className="ml-1.5 text-[10px] text-[hsl(var(--muted-foreground))]">{o.exchange}</span>
                      </div>
                      {roleBadge(o.order_role)}
                    </td>
                    <td data-label="User" className="px-4 py-3">
                      <span className="font-mono text-xs text-[hsl(var(--muted-foreground))]">{o.user_id?.slice(0, 12)}…</span>
                    </td>
                    <td data-label="Side" className="px-4 py-3">
                      <span className={cn(
                        'rounded px-2 py-0.5 text-xs font-bold',
                        o.action === 'BUY' ? 'bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]' : 'bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
                      )}>
                        {o.action}
                      </span>
                    </td>
                    <td data-label="Qty × Price" className="px-4 py-3 text-[hsl(var(--foreground))]">
                      {o.quantity} × ₹{o.price?.toFixed(2)}
                    </td>
                    <td data-label="Type" className="px-4 py-3 text-xs text-[hsl(var(--muted-foreground))]">{o.order_type}</td>
                    <td data-label="Angel ID" className="px-4 py-3">
                      {o.angel_order_id
                        ? <span className="font-mono text-xs text-[hsl(var(--primary))]">{o.angel_order_id}</span>
                        : <span className="text-xs text-[hsl(var(--muted-foreground))]">—</span>}
                    </td>
                    <td data-label="Status" className="px-4 py-3">
                      <div className="space-y-1">
                        {statusBadge(o.status)}
                        {o.rejection_reason && (
                          <p className="text-[10px] text-[hsl(var(--loss))] max-w-[180px] truncate" title={o.rejection_reason}>
                            {o.rejection_reason}
                          </p>
                        )}
                      </div>
                    </td>
                    <td data-label="Placed" className="px-4 py-3 text-xs text-[hsl(var(--muted-foreground))] whitespace-nowrap">
                      {fmtDate(o.placed_at as Parameters<typeof fmtDate>[0])}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
      </RecordWorkspace>

    </div>
  )
}
