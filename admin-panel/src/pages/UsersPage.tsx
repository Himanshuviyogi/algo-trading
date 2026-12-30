import { WorkspaceHeading, MetricRail, RecordWorkspace } from '@/components/ui/Workspace'
import { useState } from 'react'
import {
  collection, query, orderBy, limit, getDocs,
  where, doc, getDoc,
} from 'firebase/firestore'
import { useQuery } from '@tanstack/react-query'
import {
  Users, Search, Wifi, WifiOff, Crown,
  ChevronRight, X, TrendingUp,
  ShoppingBag, Activity, Phone,
} from 'lucide-react'
import { db } from '@/lib/firebase'
import { fmtDate, fmtRs, pnlColor, cn } from '@/lib/utils'
import Badge from '@/components/ui/Badge'
import Button from '@/components/ui/Button'

/** Returns true when the user has at least one connected broker (any broker type). */
async function _hasConnectedBroker(uid: string): Promise<boolean> {
  const snap = await getDocs(collection(db, 'users', uid, 'broker_connections'))
  return snap.docs.some(d => d.data()?.is_connected === true)
}

// ── Types ─────────────────────────────────────────────────────────────────────

interface UserDoc {
  uid:                string
  phone_number?:      string
  name?:              string | null
  email?:             string | null
  created_at?:        unknown
}

interface UserRow extends UserDoc {
  hasActiveSub:    boolean
  brokerConnected: boolean
  planIds:         string[]
}

interface UserDetail extends UserRow {
  strategies: StrategyRow[]
  orders:     OrderRow[]
  totalPnl:   number
}

interface StrategyRow {
  id:     string
  name?:  string
  symbol?: string
  status: string
  pnl?:   number
}

interface OrderRow {
  id:       string
  symbol:   string
  action:   string
  status:   string
  price:    number
  quantity: number
  placedAt: unknown
}

// ── Queries ───────────────────────────────────────────────────────────────────

async function fetchUsers(): Promise<UserRow[]> {
  const snap = await getDocs(
    query(collection(db, 'users'), orderBy('created_at', 'desc'), limit(200))
  )

  const rows: UserRow[] = []

  await Promise.all(snap.docs.map(async d => {
    const data = d.data() as UserDoc

    // Check active subscription
    const subSnap = await getDocs(
      query(
        collection(db, 'subscriptions'),
        where('user_id', '==', d.id),
        where('is_active', '==', true),
        limit(5),
      )
    )
    const activeSubs = subSnap.docs.filter(s => {
      const exp = (s.data().expiry_date as any)?.toDate?.()
      return exp ? exp > new Date() : true
    })

    // Check broker connection (any broker type — Angel One or Upstox)
    const brokerConnected = await _hasConnectedBroker(d.id)

    rows.push({
      uid:             d.id,
      phone_number:    data.phone_number,
      name:            data.name,
      email:           data.email,
      created_at:      data.created_at,
      hasActiveSub:    activeSubs.length > 0,
      brokerConnected,
      planIds:         activeSubs.map(s => s.data().plan_id as string),
    })
  }))

  return rows
}

async function fetchUserDetail(uid: string): Promise<UserDetail | null> {
  const [userSnap, subSnap, brokerSnaps, stratSnap, orderSnap] = await Promise.all([
    getDoc(doc(db, 'users', uid)),
    getDocs(query(collection(db, 'subscriptions'), where('user_id', '==', uid), where('is_active', '==', true))),
    getDocs(collection(db, 'users', uid, 'broker_connections')),
    getDocs(query(collection(db, 'users', uid, 'strategies'), orderBy('created_at', 'desc'), limit(20))),
    getDocs(query(collection(db, 'orders'), where('user_id', '==', uid), orderBy('placed_at', 'desc'), limit(30))),
  ])

  if (!userSnap.exists()) return null

  const data      = userSnap.data() as UserDoc
  const activeSubs = subSnap.docs.filter(s => {
    const exp = (s.data().expiry_date as any)?.toDate?.()
    return exp ? exp > new Date() : true
  })

  const strategies: StrategyRow[] = stratSnap.docs.map(d => ({
    id:     d.id,
    name:   d.data().name as string | undefined,
    symbol: (d.data().stock as any)?.symbol,
    status: d.data().status as string,
    pnl:    d.data().realised_pnl_rs as number | undefined,
  }))

  const orders: OrderRow[] = orderSnap.docs.map(d => ({
    id:       d.id,
    symbol:   d.data().symbol as string,
    action:   d.data().action as string,
    status:   d.data().status as string,
    price:    d.data().price as number,
    quantity: d.data().quantity as number,
    placedAt: d.data().placed_at,
  }))

  const totalPnl = strategies.reduce((sum, s) => sum + (s.pnl ?? 0), 0)

  return {
    uid,
    phone_number:    data.phone_number,
    name:            data.name,
    email:           data.email,
    created_at:      data.created_at,
    hasActiveSub:    activeSubs.length > 0,
    brokerConnected: brokerSnaps.docs.some(d => d.data()?.is_connected === true),
    planIds:         activeSubs.map(s => s.data().plan_id as string),
    strategies,
    orders,
    totalPnl,
  }
}

// ── User Detail Drawer ────────────────────────────────────────────────────────

function UserDrawer({ uid, onClose }: { uid: string; onClose: () => void }) {
  const { data, isLoading } = useQuery({
    queryKey: ['user_detail', uid],
    queryFn:  () => fetchUserDetail(uid),
  })

  const statusVariant = (s: string) => {
    if (s === 'in_position') return 'info'
    if (s === 'target_hit') return 'success'
    if (s === 'sl_hit' || s === 'stoploss_hit') return 'danger'
    if (s === 'watching') return 'warning'
    if (s === 'closed') return 'muted'
    return 'default'
  }

  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex justify-end bg-black/50 backdrop-blur-sm" onClick={onClose}>
      <div
        className="flex h-full w-full max-w-xl flex-col overflow-y-auto border-l border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl"
        onClick={e => e.stopPropagation()}
      >
        {/* Header */}
        <div className="workspace-dialog-heading flex items-center justify-between border-b border-[hsl(var(--border))] px-6 py-4">
          <div>
            <p className="text-base font-bold text-[hsl(var(--foreground))]">
              {data?.name || data?.phone_number || uid}
            </p>
            <p className="text-xs text-[hsl(var(--muted-foreground))]">{data?.email || data?.phone_number}</p>
          </div>
          <button type="button" aria-label="Close dialog" onClick={onClose} className="rounded-md p-1.5 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]">
            <X className="h-5 w-5" />
          </button>
        </div>

        {isLoading ? (
          <div className="flex flex-1 items-center justify-center">
            <div className="h-5 w-28 rounded-md aurora-shimmer" />
          </div>
        ) : !data ? (
          <p className="p-6 text-sm text-[hsl(var(--muted-foreground))]">User not found.</p>
        ) : (
          <div className="space-y-6 p-6">

            {/* Stats strip */}
            <div className="grid grid-cols-3 gap-3">
              {[
                { label: 'Strategies', value: data.strategies.length, icon: Activity },
                { label: 'Orders',     value: data.orders.length,     icon: ShoppingBag },
                { label: 'Total P&L',  value: fmtRs(data.totalPnl),   icon: TrendingUp, color: pnlColor(data.totalPnl) },
              ].map(({ label, value, icon: Icon, color }) => (
                <div key={label} className="rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.5)] p-3 text-center">
                  <Icon className={cn('mx-auto mb-1 h-4 w-4', color ?? 'text-[hsl(var(--muted-foreground))]')} />
                  <p className={cn('text-sm font-bold', color ?? 'text-[hsl(var(--foreground))]')}>{value}</p>
                  <p className="text-[10px] text-[hsl(var(--muted-foreground))]">{label}</p>
                </div>
              ))}
            </div>

            {/* Meta */}
            <div className="rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.4)] p-4 space-y-2 text-sm">
              <Row label="UID"      value={data.uid} mono />
              <Row label="Phone"    value={data.phone_number ?? '—'} />
              <Row label="Joined"   value={fmtDate(data.created_at as Parameters<typeof fmtDate>[0])} />
              <Row label="Broker"   value={data.brokerConnected ? 'Connected' : 'Not connected'}
                   valueClass={data.brokerConnected ? 'text-[hsl(var(--profit))]' : 'text-[hsl(var(--loss))]'} />
              <Row label="Plans"    value={data.planIds.length ? data.planIds.join(', ') : 'None'} />
            </div>

            {/* Strategies */}
            <Section title={`Strategies (${data.strategies.length})`}>
              {data.strategies.length === 0
                ? <Empty text="No strategies" />
                : data.strategies.map(s => (
                  <div key={s.id} className="flex items-center justify-between rounded-lg border border-[hsl(var(--border))] px-3 py-2.5">
                    <div>
                      <p className="text-sm font-semibold text-[hsl(var(--foreground))]">{s.symbol ?? s.name ?? s.id.slice(0, 8)}</p>
                      <p className="text-[11px] text-[hsl(var(--muted-foreground))]">{s.name}</p>
                    </div>
                    <div className="flex items-center gap-2">
                      {s.pnl !== undefined && s.pnl !== 0 && (
                        <span className={cn('text-xs font-bold', pnlColor(s.pnl))}>{fmtRs(s.pnl)}</span>
                      )}
                      <Badge variant={statusVariant(s.status) as any}>{s.status}</Badge>
                    </div>
                  </div>
                ))
              }
            </Section>

            {/* Recent orders */}
            <Section title={`Recent Orders (${data.orders.length})`}>
              {data.orders.length === 0
                ? <Empty text="No orders" />
                : data.orders.slice(0, 10).map(o => (
                  <div key={o.id} className="flex items-center justify-between rounded-lg border border-[hsl(var(--border))] px-3 py-2.5">
                    <div>
                      <div className="flex items-center gap-1.5">
                        <span className="text-sm font-semibold text-[hsl(var(--foreground))]">{o.symbol}</span>
                        <span className={cn(
                          'rounded px-1.5 py-0.5 text-[9px] font-bold',
                          o.action === 'BUY' ? 'bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]' : 'bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
                        )}>{o.action}</span>
                      </div>
                      <p className="text-[11px] text-[hsl(var(--muted-foreground))]">
                        {o.quantity} × ₹{o.price} · {fmtDate(o.placedAt as Parameters<typeof fmtDate>[0])}
                      </p>
                    </div>
                    <Badge variant={
                      o.status === 'complete' ? 'success'
                      : o.status === 'rejected' || o.status === 'cancelled' ? 'danger'
                      : 'warning'
                    }>{o.status}</Badge>
                  </div>
                ))
              }
            </Section>
          </div>
        )}
      </div>
    </div>
  )
}

// ── Helpers ───────────────────────────────────────────────────────────────────

function Row({ label, value, mono, valueClass }: { label: string; value: string; mono?: boolean; valueClass?: string }) {
  return (
    <div className="flex justify-between gap-4">
      <span className="text-[hsl(var(--muted-foreground))]">{label}</span>
      <span className={cn('text-right text-[hsl(var(--foreground))]', mono && 'font-mono text-xs', valueClass)}>{value}</span>
    </div>
  )
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div className="space-y-2">
      <p className="text-[11px] font-bold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">{title}</p>
      <div className="space-y-1.5">{children}</div>
    </div>
  )
}

function Empty({ text }: { text: string }) {
  return <p className="rounded-lg border border-[hsl(var(--border))] px-3 py-4 text-center text-xs text-[hsl(var(--muted-foreground))]">{text}</p>
}

// ── Main page ─────────────────────────────────────────────────────────────────

export default function UsersPage() {
  const [search,     setSearch]     = useState('')
  const [filterSub,  setFilterSub]  = useState<'all' | 'active' | 'none'>('all')
  const [filterBrok, setFilterBrok] = useState<'all' | 'yes' | 'no'>('all')
  const [selected,   setSelected]   = useState<string | null>(null)

  const { data: users = [], isLoading, refetch } = useQuery({
    queryKey: ['users'],
    queryFn:  fetchUsers,
    staleTime: 5 * 60_000,
  })

  const filtered = users.filter(u => {
    const q = search.toLowerCase()
    const matchQ = !q
      || u.name?.toLowerCase().includes(q)
      || u.phone_number?.includes(q)
      || u.email?.toLowerCase().includes(q)
      || u.uid.includes(q)
    const matchSub = filterSub === 'all'
      || (filterSub === 'active' && u.hasActiveSub)
      || (filterSub === 'none'   && !u.hasActiveSub)
    const matchBrok = filterBrok === 'all'
      || (filterBrok === 'yes' && u.brokerConnected)
      || (filterBrok === 'no'  && !u.brokerConnected)
    return matchQ && matchSub && matchBrok
  })

  return (
    <div className="space-y-5">

      <WorkspaceHeading title="Users" description="Account directory, subscriptions and broker connections." icon={Users}>
        <Button variant="outline" size="sm" onClick={() => refetch()} loading={isLoading}>Refresh</Button>
      </WorkspaceHeading>
      <MetricRail loading={isLoading} items={[
        { label: 'Total users', value: users.length, onClick: () => { setFilterSub('all'); setFilterBrok('all') }, selected: filterSub === 'all' && filterBrok === 'all' },
        { label: 'Subscribed', value: users.filter(u => u.hasActiveSub).length, tone: 'positive', onClick: () => { setFilterSub('active'); setFilterBrok('all') }, selected: filterSub === 'active' && filterBrok === 'all' },
        { label: 'No active plan', value: users.filter(u => !u.hasActiveSub).length, onClick: () => { setFilterSub('none'); setFilterBrok('all') }, selected: filterSub === 'none' && filterBrok === 'all' },
        { label: 'Broker connected', value: users.filter(u => u.brokerConnected).length, tone: 'brand', onClick: () => { setFilterSub('all'); setFilterBrok('yes') }, selected: filterBrok === 'yes' && filterSub === 'all' },
      ]} />

      <RecordWorkspace title="Customer directory" count={filtered.length} loading={isLoading} onReset={() => { setSearch(''); setFilterSub('all'); setFilterBrok('all') }}>
      {/* Filters */}
      <div className="workspace-filters">
        <div className="relative min-w-[220px]">
          <Search className="absolute left-3 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-[hsl(var(--muted-foreground))]" />
          <input value={search} onChange={e => setSearch(e.target.value)}
            placeholder="Name, phone, email, UID…"
            className="w-full rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] py-2 pl-9 pr-3 text-sm text-[hsl(var(--foreground))] placeholder-[hsl(var(--muted-foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]" />
        </div>
        <select value={filterSub} onChange={e => setFilterSub(e.target.value as any)}
          className="rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] px-3 py-2 text-sm text-[hsl(var(--foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]">
          <option value="all">All Subscription</option>
          <option value="active">Active Sub</option>
          <option value="none">No Sub</option>
        </select>
        <select value={filterBrok} onChange={e => setFilterBrok(e.target.value as any)}
          className="rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] px-3 py-2 text-sm text-[hsl(var(--foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]">
          <option value="all">All Broker</option>
          <option value="yes">Broker Connected</option>
          <option value="no">Not Connected</option>
        </select>
      </div>

      {/* Table */}
      <div className="record-body overflow-hidden">
        {isLoading ? (
          <div className="space-y-px">
            {Array.from({ length: 8 }).map((_, i) => (
              <div key={i} className="h-14 aurora-shimmer bg-[hsl(var(--muted)/0.6)]" style={{ opacity: 1 - i * 0.1 }} />
            ))}
          </div>
        ) : filtered.length === 0 ? (
          <div className="flex flex-col items-center gap-2 py-16 text-[hsl(var(--muted-foreground))]">
            <Users className="h-8 w-8" />
            <p className="text-sm">No users found</p>
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table aria-label="Customer directory" className="w-full text-sm">
              <thead>
                <tr className="border-b border-[hsl(var(--border))] text-left text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
                  <th className="px-4 py-3">User</th>
                  <th className="px-4 py-3">Phone</th>
                  <th className="px-4 py-3">Subscription</th>
                  <th className="px-4 py-3">Broker</th>
                  <th className="px-4 py-3">Joined</th>
                  <th className="px-4 py-3 text-right">Detail</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-[hsl(var(--border))]">
                {filtered.map(u => (
                  <tr key={u.uid} className="hover:bg-[hsl(var(--muted)/0.4)] transition-colors">
                    <td data-label="User" className="px-4 py-3">
                      <div className="flex items-center gap-3">
                        <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-[hsl(var(--accent))] text-xs font-bold text-[hsl(var(--primary))]">
                          {(u.name || u.phone_number || 'U')[0].toUpperCase()}
                        </div>
                        <div>
                          <p className="font-semibold text-[hsl(var(--foreground))]">{u.name || '—'}</p>
                          <p className="text-[11px] text-[hsl(var(--muted-foreground))] font-mono">{u.uid.slice(0, 12)}…</p>
                        </div>
                      </div>
                    </td>
                    <td data-label="Phone" className="px-4 py-3 text-[hsl(var(--foreground))]">
                      <div className="flex items-center gap-1.5">
                        <Phone className="h-3 w-3 text-[hsl(var(--muted-foreground))]" />
                        {u.phone_number || u.email || '—'}
                      </div>
                    </td>
                    <td data-label="Subscription" className="px-4 py-3">
                      {u.hasActiveSub ? (
                        <div className="flex flex-wrap gap-1">
                          {u.planIds.map(p => (
                            <Badge key={p} variant="success">
                              <Crown className="mr-1 h-2.5 w-2.5" />{p}
                            </Badge>
                          ))}
                        </div>
                      ) : (
                        <Badge variant="muted">No plan</Badge>
                      )}
                    </td>
                    <td data-label="Broker" className="px-4 py-3">
                      {u.brokerConnected
                        ? <div className="flex items-center gap-1.5 text-[hsl(var(--profit))]"><Wifi className="h-3.5 w-3.5" /><span className="text-xs">Connected</span></div>
                        : <div className="flex items-center gap-1.5 text-[hsl(var(--muted-foreground))]"><WifiOff className="h-3.5 w-3.5" /><span className="text-xs">—</span></div>}
                    </td>
                    <td data-label="Joined" className="px-4 py-3 text-xs text-[hsl(var(--muted-foreground))]">{fmtDate(u.created_at as Parameters<typeof fmtDate>[0])}</td>
                    <td data-label="Detail" className="px-4 py-3 text-right">
                      <button onClick={() => setSelected(u.uid)}
                        className="inline-flex items-center gap-1 rounded-lg border border-[hsl(var(--border))] px-2.5 py-1.5 text-xs text-[hsl(var(--muted-foreground))] hover:bg-[hsl(var(--muted))] hover:text-[hsl(var(--foreground))]">
                        View <ChevronRight className="h-3.5 w-3.5" />
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      </RecordWorkspace>

      {selected && <UserDrawer uid={selected} onClose={() => setSelected(null)} />}
    </div>
  )
}
