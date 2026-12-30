import { WorkspaceHeading, MetricRail, RecordWorkspace } from '@/components/ui/Workspace'
import { useState, useEffect } from 'react'
import {
  Plus, Pencil, Trash2, Eye, EyeOff,
  AlertTriangle, CheckCircle2, X,
  ChevronDown, ChevronUp, Search, Copy,
  Layers, Sparkles, CheckCircle, ChevronRight,
} from 'lucide-react'
import {
  collection, getDocs, query, orderBy,
} from 'firebase/firestore'
import { db } from '@/lib/firebase'
import {
  useAdminStrategiesLive,
  useCreateAdminStrategy,
  useUpdateAdminStrategy,
  usePublishAdminStrategy,
  useDeleteAdminStrategy,
  type AdminStrategy,
  type AdminStrategyFormValues,
} from '@/hooks/useAdminStrategies'
import { fmtDate, cn } from '@/lib/utils'
import Badge from '@/components/ui/Badge'
import Button from '@/components/ui/Button'

// ── Shared field helpers ──────────────────────────────────────────────────────

function Field({ label, error, children }: { label: string; error?: string; children: React.ReactNode }) {
  return (
    <div className="space-y-1.5">
      <label className="block text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">{label}</label>
      {children}
      {error && <p className="text-xs text-[hsl(var(--loss))]">{error}</p>}
    </div>
  )
}

const inp = (err?: string) => cn(
  'w-full rounded-lg border bg-[hsl(var(--muted))] px-3 py-2 text-sm text-[hsl(var(--foreground))] placeholder-[hsl(var(--muted-foreground))]',
  'focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]',
  err ? 'border-[hsl(var(--loss))]' : 'border-[hsl(var(--border))]',
)

function SectionHeader({ title, open, onToggle }: { title: string; open: boolean; onToggle: () => void }) {
  return (
    <button
      type="button"
      onClick={onToggle}
      className="flex w-full items-center justify-between rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.4)] px-4 py-2.5 text-xs font-bold uppercase tracking-wider text-[hsl(var(--muted-foreground))] hover:bg-[hsl(var(--muted))]"
    >
      {title}
      {open ? <ChevronUp className="h-3.5 w-3.5" /> : <ChevronDown className="h-3.5 w-3.5" />}
    </button>
  )
}

// ── Condition row builder ─────────────────────────────────────────────────────

type CondRow = {
  indicator: string; op: string; valueA: string; paramA: string; logic: string
}

const INDICATORS = [
  'EMA', 'SMA', 'RSI', 'MACD', 'Supertrend', 'Bollinger Bands',
  'ADX', 'ATR', 'VWAP', 'OI Change', 'IV / IV Rank',
  'Option Premium', 'Open Interest (OI)', 'Put Call Ratio (PCR)',
]

function ConditionBuilder({
  label, rows, onChange,
}: {
  label: string
  rows: CondRow[]
  onChange: (rows: CondRow[]) => void
}) {
  const add = () => onChange([...rows, { indicator: 'EMA', op: '>', valueA: '', paramA: '20', logic: 'AND' }])
  const remove = (i: number) => onChange(rows.filter((_, idx) => idx !== i))
  const set = (i: number, patch: Partial<CondRow>) => {
    const next = rows.map((r, idx) => idx === i ? { ...r, ...patch } : r)
    onChange(next)
  }

  return (
    <div className="space-y-2">
      <div className="flex items-center justify-between">
        <p className="text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">{label}</p>
        <button type="button" onClick={add}
          className="flex items-center gap-1 rounded-md px-2 py-1 text-[11px] font-semibold text-[hsl(var(--primary))] hover:bg-[hsl(var(--muted))]">
          <Plus className="h-3 w-3" /> Add
        </button>
      </div>
      {rows.length === 0 && (
        <p className="rounded-lg border border-dashed border-[hsl(var(--border))] px-3 py-2 text-xs text-[hsl(var(--muted-foreground))]">
          No conditions — strategy triggers immediately.
        </p>
      )}
      {rows.map((row, i) => (
        <div key={i} className="rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.6)] p-3 space-y-2">
          <div className="grid grid-cols-5 gap-2">
            <select value={row.indicator} onChange={e => set(i, { indicator: e.target.value })}
              className={cn(inp(), 'col-span-2')}>
              {INDICATORS.map(v => <option key={v} value={v}>{v}</option>)}
            </select>
            <input value={row.paramA} onChange={e => set(i, { paramA: e.target.value })}
              placeholder="Period" className={inp()} />
            <select value={row.op} onChange={e => set(i, { op: e.target.value })} className={inp()}>
              {['>', '<', '>=', '<=', '==', 'Crosses Above', 'Crosses Below'].map(v => (
                <option key={v} value={v}>{v}</option>
              ))}
            </select>
            <input value={row.valueA} onChange={e => set(i, { valueA: e.target.value })}
              placeholder="Value" className={inp()} />
          </div>
          <div className="flex items-center justify-between">
            {i < rows.length - 1 ? (
              <div className="flex gap-1">
                {['AND', 'OR'].map(l => (
                  <button key={l} type="button" onClick={() => set(i, { logic: l })}
                    className={cn(
                      'rounded px-2 py-0.5 text-[10px] font-bold transition-colors',
                      row.logic === l
                        ? 'bg-[hsl(var(--action))] text-white'
                        : 'bg-[hsl(var(--muted))] text-[hsl(var(--muted-foreground))] hover:bg-[hsl(var(--control))]',
                    )}>{l}</button>
                ))}
              </div>
            ) : <span />}
            <button type="button" onClick={() => remove(i)}
              className="rounded p-1 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--loss))]">
              <X className="h-3.5 w-3.5" />
            </button>
          </div>
        </div>
      ))}
    </div>
  )
}

// ── Legs builder (options) ────────────────────────────────────────────────────

type LegRow = { side: string; optType: string; qty: number; strikeN: number; expiry: string }

function LegsBuilder({ legs, onChange }: { legs: LegRow[]; onChange: (l: LegRow[]) => void }) {
  const add = () => onChange([...legs, { side: 'Buy', optType: 'Call', qty: 1, strikeN: 0, expiry: 'Current Week' }])
  const remove = (i: number) => onChange(legs.filter((_, idx) => idx !== i))
  const set = (i: number, patch: Partial<LegRow>) =>
    onChange(legs.map((l, idx) => idx === i ? { ...l, ...patch } : l))

  return (
    <div className="space-y-2">
      <div className="flex items-center justify-between">
        <p className="text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">Options Legs</p>
        <button type="button" onClick={add}
          className="flex items-center gap-1 rounded-md px-2 py-1 text-[11px] font-semibold text-[hsl(var(--primary))] hover:bg-[hsl(var(--muted))]">
          <Plus className="h-3 w-3" /> Add Leg
        </button>
      </div>
      {legs.length === 0 && (
        <p className="rounded-lg border border-dashed border-[hsl(var(--border))] px-3 py-2 text-xs text-[hsl(var(--muted-foreground))]">
          No legs added yet.
        </p>
      )}
      {legs.map((leg, i) => (
        <div key={i} className="grid grid-cols-6 gap-2 rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.6)] p-3">
          <select value={leg.side} onChange={e => set(i, { side: e.target.value })} className={inp()}>
            <option>Buy</option><option>Sell</option>
          </select>
          <select value={leg.optType} onChange={e => set(i, { optType: e.target.value })} className={inp()}>
            <option>Call</option><option>Put</option>
          </select>
          <input type="number" value={leg.qty} onChange={e => set(i, { qty: +e.target.value })}
            placeholder="Qty" className={inp()} />
          <input type="number" value={leg.strikeN} onChange={e => set(i, { strikeN: +e.target.value })}
            placeholder="ATM+N" className={inp()} />
          <select value={leg.expiry} onChange={e => set(i, { expiry: e.target.value })} className={inp()}>
            {['Current Week', 'Next Week', 'Current Month', 'Next Month'].map(v => (
              <option key={v}>{v}</option>
            ))}
          </select>
          <button type="button" onClick={() => remove(i)}
            className="flex items-center justify-center rounded-lg border border-[hsl(var(--border))] text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--loss))]">
            <X className="h-4 w-4" />
          </button>
        </div>
      ))}
    </div>
  )
}

// ── Toggle helper ─────────────────────────────────────────────────────────────

function Toggle({ checked, onChange, label, sub }: {
  checked: boolean; onChange: (v: boolean) => void; label: string; sub?: string
}) {
  return (
    <div className="flex items-center justify-between rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--muted)/0.5)] px-4 py-3">
      <div>
        <p className="text-xs font-semibold text-[hsl(var(--foreground))]">{label}</p>
        {sub && <p className="mt-0.5 text-[11px] text-[hsl(var(--muted-foreground))]">{sub}</p>}
      </div>
      <button type="button" onClick={() => onChange(!checked)}
        className={cn('relative inline-flex h-6 w-11 items-center rounded-full transition-colors',
          checked ? 'bg-[hsl(var(--action))]' : 'bg-[hsl(var(--control))]')}>
        <span className={cn('inline-block h-4 w-4 rounded-full bg-[#ffffff] shadow transition-transform',
          checked ? 'translate-x-6' : 'translate-x-1')} />
      </button>
    </div>
  )
}

// ── Strategy form modal ───────────────────────────────────────────────────────

interface FormState {
  name:          string
  strategy_type: 'options' | 'stocks'
  // step 1
  underlying:    string
  stock_name:    string
  expiry:        string
  strategy_style: string
  timeframe:     string
  product_type:  string
  // conditions
  entryConds:    CondRow[]
  exitConds:     CondRow[]
  filterConds:   CondRow[]
  // legs
  legs:          LegRow[]
  order_type:    string
  position_sizing: string
  lots:          string
  shares:        string
  capital_pct:   string
  // risk
  sl_pct:        string
  target_pct:    string
  sl_mode:       string
  tgt_mode:      string
  trailing_sl:   boolean
  trailing_sl_value: string
  max_loss:      string
  time_exit:     string
  move_sl_to_cost: boolean
  paper_trade:   boolean
  // metadata
  description:   string
  tags:          string
  confidence:    string
  plan_ids:      string[]
  is_published:  boolean
}

const BLANK: FormState = {
  name: 'My Admin Strategy',
  strategy_type: 'options',
  underlying: 'NIFTY', stock_name: '', expiry: 'Current Week',
  strategy_style: 'Buying', timeframe: '5m', product_type: 'Intraday',
  entryConds: [{ indicator: 'EMA', op: '>', valueA: '', paramA: '20', logic: 'AND' }],
  exitConds: [], filterConds: [],
  legs: [
    { side: 'Buy', optType: 'Call', qty: 1, strikeN: 0, expiry: 'Current Week' },
    { side: 'Sell', optType: 'Call', qty: 1, strikeN: 2, expiry: 'Current Week' },
  ],
  order_type: 'Market Order', position_sizing: 'Fixed Lots',
  lots: '1', shares: '10', capital_pct: '5',
  sl_pct: '30', target_pct: '50', sl_mode: '%', tgt_mode: '%',
  trailing_sl: false, trailing_sl_value: '1',
  max_loss: '', time_exit: 'Square off at 3:15 PM',
  move_sl_to_cost: false, paper_trade: false,
  description: '', tags: '', confidence: 'medium',
  plan_ids: [],
  is_published: false,
}

function strategyToForm(s: AdminStrategy): FormState {
  const entryConds = (s.entry_conditions ?? []).map(c => ({
    indicator: (c.indicator as string) ?? 'EMA',
    op:        (c.operator  as string) ?? '>',
    valueA:    (c.value_a   as string) ?? '',
    paramA:    (c.param_a   as string) ?? '',
    logic:     (c.logic     as string) ?? 'AND',
  }))
  const exitConds = (s.exit_conditions ?? []).map(c => ({
    indicator: (c.indicator as string) ?? 'EMA',
    op:        (c.operator  as string) ?? '>',
    valueA:    (c.value_a   as string) ?? '',
    paramA:    (c.param_a   as string) ?? '',
    logic:     (c.logic     as string) ?? 'AND',
  }))
  const filterConds = (s.filter_conditions ?? []).map(c => ({
    indicator: (c.indicator as string) ?? 'EMA',
    op:        (c.operator  as string) ?? '>',
    valueA:    (c.value_a   as string) ?? '',
    paramA:    (c.param_a   as string) ?? '',
    logic:     (c.logic     as string) ?? 'AND',
  }))
  const legs: LegRow[] = (s.legs ?? []).map(l => ({
    side:    (l.side        as string) ?? 'Buy',
    optType: (l.option_type as string) ?? 'Call',
    qty:     (l.quantity    as number) ?? 1,
    strikeN: (l.strike_n    as number) ?? 0,
    expiry:  (l.expiry      as string) ?? 'Current Week',
  }))
  return {
    name:           s.name ?? '',
    strategy_type:  s.strategy_type ?? 'options',
    underlying:     s.underlying ?? 'NIFTY',
    stock_name:     s.stock_name ?? '',
    expiry:         s.expiry ?? 'Current Week',
    strategy_style: s.strategy_style ?? 'Buying',
    timeframe:      s.timeframe ?? '5m',
    product_type:   s.product_type ?? 'Intraday',
    entryConds, exitConds, filterConds, legs,
    order_type:      s.order_type      ?? 'Market Order',
    position_sizing: s.position_sizing ?? 'Fixed Lots',
    lots:            String(s.lots    ?? 1),
    shares:          String(s.shares  ?? 10),
    capital_pct:     String(s.capital_pct ?? 5),
    sl_pct:          String(s.sl_pct     ?? 30),
    target_pct:      String(s.target_pct ?? 50),
    sl_mode:         s.sl_mode   ?? '%',
    tgt_mode:        s.tgt_mode  ?? '%',
    trailing_sl:     s.trailing_sl ?? false,
    trailing_sl_value: String(s.trailing_sl_value ?? 1),
    max_loss:        s.max_loss != null ? String(s.max_loss) : '',
    time_exit:       s.time_exit ?? 'Square off at 3:15 PM',
    move_sl_to_cost: s.move_sl_to_cost ?? false,
    paper_trade:     s.paper_trade ?? false,
    description:     s.description ?? '',
    tags:            (s.tags ?? []).join(', '),
    confidence:      s.confidence ?? 'medium',
    plan_ids:        s.plan_ids ?? [],
    is_published:    s.is_published ?? false,
  }
}

function formToPayload(f: FormState): AdminStrategyFormValues {
  const isOpt = f.strategy_type === 'options'
  const entryConds = f.entryConds.map(c => ({
    indicator: c.indicator, operator: c.op,
    value_a: c.valueA, param_a: c.paramA, logic: c.logic,
    lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false,
  }))
  const exitConds = f.exitConds.map(c => ({
    indicator: c.indicator, operator: c.op,
    value_a: c.valueA, param_a: c.paramA, logic: c.logic,
    lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false,
  }))
  const filterConds = f.filterConds.map(c => ({
    indicator: c.indicator, operator: c.op,
    value_a: c.valueA, param_a: c.paramA, logic: c.logic,
    lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false,
  }))
  const legs = f.legs.map(l => ({
    side: l.side, option_type: l.optType, quantity: l.qty,
    strike_mode: 'ATM+N', strike_n: l.strikeN,
    use_setup_expiry: true, expiry: l.expiry,
  }))
  const sym = isOpt ? f.underlying : f.underlying.toUpperCase()

  return {
    name:          f.name,
    source:        'admin',
    strategy_type: f.strategy_type,
    status:        f.is_published ? 'live' : 'active',
    is_published:  f.is_published,
    market:        isOpt ? 'NSE F&O' : 'NSE Equity',
    underlying:    sym,
    stock_name:    f.stock_name,
    expiry:        f.expiry,
    strategy_style: f.strategy_style,
    timeframe:     f.timeframe,
    product_type:  f.product_type,
    entry_conditions:  entryConds,
    exit_conditions:   exitConds,
    filter_conditions: filterConds,
    legs: isOpt ? legs : [],
    order_type:      f.order_type,
    position_sizing: f.position_sizing,
    lots:        parseInt(f.lots)       || 1,
    shares:      parseInt(f.shares)     || 10,
    capital_pct: parseFloat(f.capital_pct) || 5,
    sl_pct:         parseFloat(f.sl_pct)         || 0,
    target_pct:     parseFloat(f.target_pct)     || 0,
    sl_mode:        f.sl_mode,
    tgt_mode:       f.tgt_mode,
    trailing_sl:    f.trailing_sl,
    trailing_sl_value: parseFloat(f.trailing_sl_value) || 1,
    max_loss:       f.max_loss ? parseFloat(f.max_loss) : null,
    time_exit:      f.time_exit,
    move_sl_to_cost: f.move_sl_to_cost,
    paper_trade:    f.paper_trade,
    description:    f.description,
    tags:           f.tags.split(',').map(t => t.trim().toLowerCase()).filter(Boolean),
    confidence:     f.confidence,
    plan_ids:       f.plan_ids,
    deploy_duration: 'forever',
    // mirror stock/trade/analysis so the Flutter card reads it correctly
    stock: {
      symbol:   sym,
      name:     isOpt ? sym : f.stock_name,
      exchange: isOpt ? 'NFO' : 'NSE',
    },
    trade: {
      action:       'BUY',
      order_type:   f.order_type.replace(' Order', '').toUpperCase(),
      product_type: isOpt ? 'NRML' : (f.product_type === 'Intraday' ? 'MIS' : 'CNC'),
    },
    analysis: {
      duration: f.timeframe,
    },
  }
}

interface FormModalProps {
  edit?:    AdminStrategy | null
  onClose:  () => void
}

function StrategyFormModal({ edit, onClose }: FormModalProps) {
  const isEdit    = !!edit
  const create    = useCreateAdminStrategy()
  const update    = useUpdateAdminStrategy()
  const planOpts  = usePlanOptions()
  const isPending = create.isPending || update.isPending

  const [form, setForm] = useState<FormState>(() => edit ? strategyToForm(edit) : { ...BLANK })
  const [toast, setToast] = useState<{ ok: boolean; msg: string } | null>(null)

  // section open/close
  const [secSetup,   setSecSetup]   = useState(true)
  const [secConds,   setSecConds]   = useState(true)
  const [secLegs,    setSecLegs]    = useState(true)
  const [secRisk,    setSecRisk]    = useState(false)
  const [secMeta,    setSecMeta]    = useState(false)

  const set = (patch: Partial<FormState>) => setForm(f => ({ ...f, ...patch }))
  const isOpt = form.strategy_type === 'options'

  const togglePlan = (planId: string) => {
    const curr = form.plan_ids ?? []
    set({ plan_ids: curr.includes(planId) ? curr.filter(p => p !== planId) : [...curr, planId] })
  }

  const onSubmit = async (e: React.FormEvent) => {
    e.preventDefault()
    if (!form.name.trim()) { setToast({ ok: false, msg: 'Strategy name is required.' }); return }
    const payload = formToPayload(form)
    try {
      if (isEdit) {
        await update.mutateAsync({ id: edit!.id, values: payload as Partial<AdminStrategy> })
      } else {
        await create.mutateAsync(payload)
      }
      setToast({ ok: true, msg: isEdit ? 'Strategy updated.' : 'Strategy created!' })
      setTimeout(onClose, 700)
    } catch (err: unknown) {
      setToast({ ok: false, msg: err instanceof Error ? err.message : 'Write failed.' })
    }
  }

  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex items-start justify-center overflow-y-auto bg-black/55 backdrop-blur-sm p-4 pt-6">
      <div className="w-full max-w-3xl rounded-2xl border border-[hsl(var(--border))] bg-[hsl(var(--card))] shadow-2xl">

        {/* Header */}
        <div className="workspace-dialog-heading flex items-center justify-between border-b border-[hsl(var(--border))] px-6 py-4">
          <h2 className="text-base font-bold text-[hsl(var(--foreground))]">
            {isEdit ? 'Edit Admin Strategy' : 'Create Admin Strategy'}
          </h2>
          <button type="button" aria-label="Close dialog" onClick={onClose} className="rounded-md p-1 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--foreground))]">
            <X className="h-5 w-5" />
          </button>
        </div>

        <form onSubmit={onSubmit} className="space-y-4 px-6 py-5">

          {toast && (
            <div className={cn(
              'flex items-center gap-2 rounded-lg px-4 py-3 text-sm',
              toast.ok
                ? 'border border-[hsl(var(--profit-border))] bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))]'
                : 'border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))]',
            )}>
              {toast.ok ? <CheckCircle2 className="h-4 w-4 shrink-0" /> : <AlertTriangle className="h-4 w-4 shrink-0" />}
              {toast.msg}
            </div>
          )}

          {/* ── Strategy name ───────────────────────────────────────────── */}
          <Field label="Strategy Name">
            <input value={form.name} onChange={e => set({ name: e.target.value })}
              placeholder="Bull Call Spread – NIFTY Weekly" className={inp()} />
          </Field>

          {/* ── Type toggle ─────────────────────────────────────────────── */}
          <div className="flex gap-2">
            {(['options', 'stocks'] as const).map(t => (
              <button key={t} type="button"
                onClick={() => set({ strategy_type: t })}
                className={cn(
                  'flex-1 rounded-lg border py-2 text-xs font-bold uppercase transition-colors',
                  form.strategy_type === t
                    ? 'border-[hsl(var(--ring))] bg-[hsl(var(--accent))] text-[hsl(var(--primary))]'
                    : 'border-[hsl(var(--border))] bg-[hsl(var(--muted))] text-[hsl(var(--muted-foreground))] hover:border-[hsl(var(--border))]',
                )}>{t}</button>
            ))}
          </div>

          {/* ── Section 1 — Setup ───────────────────────────────────────── */}
          <SectionHeader title="1 · Setup" open={secSetup} onToggle={() => setSecSetup(v => !v)} />
          {secSetup && (
            <div className="rounded-xl border border-[hsl(var(--border))] p-4 space-y-3">
              {isOpt ? (
                <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                  <Field label="Underlying">
                    <select value={form.underlying} onChange={e => set({ underlying: e.target.value })} className={inp()}>
                      {['NIFTY', 'BANKNIFTY', 'FINNIFTY', 'MIDCPNIFTY', 'SENSEX'].map(v => (
                        <option key={v}>{v}</option>
                      ))}
                    </select>
                  </Field>
                  <Field label="Expiry">
                    <select value={form.expiry} onChange={e => set({ expiry: e.target.value })} className={inp()}>
                      {['Current Week', 'Next Week', 'Current Month', 'Next Month'].map(v => (
                        <option key={v}>{v}</option>
                      ))}
                    </select>
                  </Field>
                  <Field label="Style">
                    <select value={form.strategy_style} onChange={e => set({ strategy_style: e.target.value })} className={inp()}>
                      {['Buying', 'Selling', 'Spread', 'Hedged'].map(v => <option key={v}>{v}</option>)}
                    </select>
                  </Field>
                  <Field label="Timeframe">
                    <select value={form.timeframe} onChange={e => set({ timeframe: e.target.value })} className={inp()}>
                      {['1m', '3m', '5m', '15m', '1h', '1D'].map(v => <option key={v}>{v}</option>)}
                    </select>
                  </Field>
                </div>
              ) : (
                <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                  <Field label="Symbol">
                    <input value={form.underlying} onChange={e => set({ underlying: e.target.value.toUpperCase() })}
                      placeholder="RELIANCE" className={inp()} />
                  </Field>
                  <Field label="Company Name">
                    <input value={form.stock_name} onChange={e => set({ stock_name: e.target.value })}
                      placeholder="Reliance Industries" className={inp()} />
                  </Field>
                  <Field label="Product">
                    <select value={form.product_type} onChange={e => set({ product_type: e.target.value })} className={inp()}>
                      <option>Intraday</option><option>Delivery</option>
                    </select>
                  </Field>
                  <Field label="Timeframe">
                    <select value={form.timeframe} onChange={e => set({ timeframe: e.target.value })} className={inp()}>
                      {['1m', '3m', '5m', '15m', '1h', '1D'].map(v => <option key={v}>{v}</option>)}
                    </select>
                  </Field>
                </div>
              )}
            </div>
          )}

          {/* ── Section 2 — Conditions ──────────────────────────────────── */}
          <SectionHeader title="2 · Entry / Exit Conditions" open={secConds} onToggle={() => setSecConds(v => !v)} />
          {secConds && (
            <div className="rounded-xl border border-[hsl(var(--border))] p-4 space-y-5">
              <ConditionBuilder label="Entry Conditions" rows={form.entryConds}
                onChange={rows => set({ entryConds: rows })} />
              <ConditionBuilder label="Exit Conditions" rows={form.exitConds}
                onChange={rows => set({ exitConds: rows })} />
              <ConditionBuilder label="Filter Conditions" rows={form.filterConds}
                onChange={rows => set({ filterConds: rows })} />
            </div>
          )}

          {/* ── Section 3 — Legs / Position ─────────────────────────────── */}
          <SectionHeader title={isOpt ? '3 · Options Legs' : '3 · Position Sizing'} open={secLegs} onToggle={() => setSecLegs(v => !v)} />
          {secLegs && (
            <div className="rounded-xl border border-[hsl(var(--border))] p-4 space-y-4">
              {isOpt && (
                <LegsBuilder legs={form.legs} onChange={legs => set({ legs })} />
              )}
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                <Field label="Order Type">
                  <select value={form.order_type} onChange={e => set({ order_type: e.target.value })} className={inp()}>
                    {['Market Order', 'Limit Order', 'SL Order', 'SL-M Order'].map(v => <option key={v}>{v}</option>)}
                  </select>
                </Field>
                <Field label="Sizing Mode">
                  <select value={form.position_sizing} onChange={e => set({ position_sizing: e.target.value })} className={inp()}>
                    <option>{isOpt ? 'Fixed Lots' : 'Fixed Shares'}</option>
                    <option>% of Capital</option>
                  </select>
                </Field>
                {form.position_sizing === '% of Capital' ? (
                  <Field label="% of Capital">
                    <input type="number" value={form.capital_pct}
                      onChange={e => set({ capital_pct: e.target.value })}
                      placeholder="5" className={inp()} />
                  </Field>
                ) : isOpt ? (
                  <Field label="Lots">
                    <input type="number" value={form.lots}
                      onChange={e => set({ lots: e.target.value })}
                      placeholder="1" className={inp()} />
                  </Field>
                ) : (
                  <Field label="Shares">
                    <input type="number" value={form.shares}
                      onChange={e => set({ shares: e.target.value })}
                      placeholder="10" className={inp()} />
                  </Field>
                )}
              </div>
            </div>
          )}

          {/* ── Section 4 — Risk & Exit ──────────────────────────────────── */}
          <SectionHeader title="4 · Risk & Exit" open={secRisk} onToggle={() => setSecRisk(v => !v)} />
          {secRisk && (
            <div className="rounded-xl border border-[hsl(var(--border))] p-4 space-y-4">
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                <Field label={`Stop Loss (${form.sl_mode})`}>
                  <input type="number" step="0.1" value={form.sl_pct}
                    onChange={e => set({ sl_pct: e.target.value })}
                    placeholder="30" className={inp()} />
                </Field>
                <Field label="SL Mode">
                  <select value={form.sl_mode} onChange={e => set({ sl_mode: e.target.value })} className={inp()}>
                    <option value="%">%</option><option value="₹">₹</option>
                  </select>
                </Field>
                <Field label={`Target (${form.tgt_mode})`}>
                  <input type="number" step="0.1" value={form.target_pct}
                    onChange={e => set({ target_pct: e.target.value })}
                    placeholder="50" className={inp()} />
                </Field>
                <Field label="Target Mode">
                  <select value={form.tgt_mode} onChange={e => set({ tgt_mode: e.target.value })} className={inp()}>
                    <option value="%">%</option><option value="₹">₹</option>
                  </select>
                </Field>
              </div>
              <div className="grid grid-cols-2 gap-3">
                <Field label="Max Loss ₹ (optional)">
                  <input type="number" value={form.max_loss}
                    onChange={e => set({ max_loss: e.target.value })}
                    placeholder="5000" className={inp()} />
                </Field>
                <Field label="Time Exit">
                  <select value={form.time_exit} onChange={e => set({ time_exit: e.target.value })} className={inp()}>
                    {['Square off at 3:15 PM', 'Square off at 3:00 PM', 'Square off at 2:30 PM', 'No time-based exit'].map(v => (
                      <option key={v}>{v}</option>
                    ))}
                  </select>
                </Field>
              </div>
              <div className="grid grid-cols-2 gap-3">
                <Toggle checked={form.trailing_sl} onChange={v => set({ trailing_sl: v })}
                  label="Trailing Stop Loss" sub="Raise SL as trade moves in profit" />
                <Toggle checked={form.move_sl_to_cost} onChange={v => set({ move_sl_to_cost: v })}
                  label="Move SL to Cost" sub="Breakeven stop once in profit" />
              </div>
              {form.trailing_sl && (
                <Field label="Trail SL %">
                  <input type="number" step="0.1" value={form.trailing_sl_value}
                    onChange={e => set({ trailing_sl_value: e.target.value })}
                    placeholder="1" className={cn(inp(), 'max-w-[160px]')} />
                </Field>
              )}
              <Toggle checked={form.paper_trade} onChange={v => set({ paper_trade: v })}
                label="Paper Trade Only" sub="Users who copy this will simulate, not execute real orders" />
            </div>
          )}

          {/* ── Section 5 — Metadata ────────────────────────────────────── */}
          <SectionHeader title="5 · Metadata & Visibility" open={secMeta} onToggle={() => setSecMeta(v => !v)} />
          {secMeta && (
            <div className="rounded-xl border border-[hsl(var(--border))] p-4 space-y-4">
              <div className="grid grid-cols-2 gap-3">
                <Field label="Confidence">
                  <select value={form.confidence} onChange={e => set({ confidence: e.target.value })} className={inp()}>
                    {['low', 'medium', 'high'].map(v => <option key={v}>{v}</option>)}
                  </select>
                </Field>
                <Field label="Tags (comma separated)">
                  <input value={form.tags} onChange={e => set({ tags: e.target.value })}
                    placeholder="breakout, momentum, weekly" className={inp()} />
                </Field>
              </div>
              <Field label="Description / Notes">
                <textarea rows={3} value={form.description}
                  onChange={e => set({ description: e.target.value })}
                  placeholder="Why this strategy works, risk notes, ideal market conditions…"
                  className={cn(inp(), 'resize-none')} />
              </Field>
              <Field label="Plans (which subscribers see this)">
                <div className="flex flex-wrap gap-2">
                  {planOpts.length === 0 && (
                    <p className="text-xs text-[hsl(var(--muted-foreground))]">
                      No plans found — create plans in the Subscriptions page first.
                    </p>
                  )}
                  {planOpts.map(plan => {
                    const checked = form.plan_ids.includes(plan.id)
                    return (
                      <button key={plan.id} type="button" onClick={() => togglePlan(plan.id)}
                        className={cn(
                          'rounded-full border px-3 py-1.5 text-xs font-semibold transition-colors',
                          checked
                            ? 'border-[hsl(var(--ring))] bg-[hsl(var(--accent))] text-[hsl(var(--primary))]'
                            : 'border-[hsl(var(--border))] bg-[hsl(var(--muted))] text-[hsl(var(--muted-foreground))] hover:border-[hsl(var(--border))]',
                        )}>
                        {plan.name}
                        <span className="ml-1 opacity-50 text-[10px]">({plan.fcmTopic})</span>
                      </button>
                    )
                  })}
                </div>
              </Field>
            </div>
          )}

          {/* ── Publish toggle ──────────────────────────────────────────── */}
          <Toggle
            checked={form.is_published}
            onChange={v => set({ is_published: v })}
            label="Publish Strategy"
            sub="Makes it visible in the app's Admin tab and sends a push notification"
          />

          {/* Footer */}
          <div className="flex justify-end gap-3 border-t border-[hsl(var(--border))] pt-4">
            <Button type="button" variant="ghost" onClick={onClose}>Cancel</Button>
            <Button type="submit" variant="primary" loading={isPending}>
              {isEdit ? 'Save Changes' : 'Create Strategy'}
            </Button>
          </div>

        </form>
      </div>
    </div>
  )
}

// ── Delete confirm ────────────────────────────────────────────────────────────

function DeleteConfirm({ strategy, onClose }: { strategy: AdminStrategy; onClose: () => void }) {
  const del = useDeleteAdminStrategy()
  return (
    <div className="workspace-overlay fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-black/55 backdrop-blur-sm p-4">
      <div className="max-h-[calc(100dvh-2rem)] overflow-y-auto w-full max-w-sm rounded-2xl border border-[hsl(var(--border))] bg-[hsl(var(--card))] p-6 shadow-2xl">
        <div className="mb-4 flex h-11 w-11 items-center justify-center rounded-xl bg-[hsl(var(--loss-bg))]">
          <Trash2 className="h-5 w-5 text-[hsl(var(--loss))]" />
        </div>
        <h3 className="text-base font-bold text-[hsl(var(--foreground))]">Delete strategy?</h3>
        <p className="mt-1 text-sm text-[hsl(var(--muted-foreground))]">
          <strong className="text-[hsl(var(--foreground))]">{strategy.name}</strong> will be permanently deleted.
          Users who already copied it keep their copy.
        </p>
        <div className="mt-5 flex gap-3">
          <Button variant="ghost" className="flex-1" onClick={onClose}>Cancel</Button>
          <Button variant="danger" className="flex-1" loading={del.isPending}
            onClick={async () => { await del.mutateAsync(strategy.id); onClose() }}>
            Delete
          </Button>
        </div>
      </div>
    </div>
  )
}

// ── Type / style badges ───────────────────────────────────────────────────────

function TypeBadge({ type }: { type: string }) {
  const map: Record<string, string> = {
    options: 'bg-purple-600/15 text-purple-400',
    stocks:  'bg-[hsl(var(--accent))] text-[hsl(var(--primary))]',
  }
  return (
    <span className={cn('rounded-full px-2 py-0.5 text-[10px] font-bold uppercase', map[type] ?? 'bg-[hsl(var(--muted))] text-[hsl(var(--muted-foreground))]')}>
      {type}
    </span>
  )
}

// ── Main page ─────────────────────────────────────────────────────────────────

// ── Live plan IDs from Firestore ─────────────────────────────────────────────
// Used in the strategy form so the admin picks from real plans, not hardcoded strings.
interface PlanOption { id: string; name: string; fcmTopic: string }

function usePlanOptions(): PlanOption[] {
  const [plans, setPlans] = useState<PlanOption[]>([])
  useEffect(() => {
    getDocs(query(collection(db, 'subscription_plans'), orderBy('created_at', 'desc')))
      .then(snap => {
        setPlans(snap.docs.map(d => ({
          id:       d.id,
          name:     (d.data().name  as string) ?? d.id,
          fcmTopic: (d.data().fcm_topic as string) ?? d.id,
        })))
      })
      .catch(() => {})
  }, [])
  return plans
}

// ── Seed strategy presets ─────────────────────────────────────────────────────
// 5 ready-made templates covering common strategies.
// Admin clicks "Seed" to write them into Firestore as drafts.

const SEED_PRESETS: Array<{ label: string; tag: string; desc: string; payload: AdminStrategyFormValues }> = [
  {
    label: 'NIFTY Bull Call Spread',
    tag:   'Options · Weekly',
    desc:  'Buy ATM CE + Sell ATM+2 CE on NIFTY. Entry on EMA crossover.',
    payload: {
      name: 'NIFTY Bull Call Spread',
      source: 'admin', strategy_type: 'options',
      status: 'active', is_published: false,
      market: 'NSE F&O', underlying: 'NIFTY', stock_name: '',
      expiry: 'Current Week', strategy_style: 'Spread',
      timeframe: '5m', product_type: 'Intraday',
      entry_conditions: [
        { indicator: 'EMA', operator: 'Crosses Above', value_a: '20', param_a: '9', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
        { indicator: 'RSI', operator: '>', value_a: '50', param_a: '14', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
      ],
      exit_conditions: [
        { indicator: 'EMA', operator: 'Crosses Below', value_a: '20', param_a: '9', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
      ],
      filter_conditions: [
        { indicator: 'ADX', operator: '>', value_a: '20', param_a: '14', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
      ],
      legs: [
        { side: 'Buy',  option_type: 'Call', quantity: 1, strike_mode: 'ATM+N', strike_n: 0,  use_setup_expiry: true, expiry: 'Current Week' },
        { side: 'Sell', option_type: 'Call', quantity: 1, strike_mode: 'ATM+N', strike_n: 2,  use_setup_expiry: true, expiry: 'Current Week' },
      ],
      order_type: 'Market', position_sizing: 'Fixed Lots', lots: 1, shares: 10, capital_pct: 5,
      sl_pct: 30, target_pct: 50, sl_mode: '%', tgt_mode: '%',
      trailing_sl: false, trailing_sl_value: 1,
      time_exit: 'Square off at 3:15 PM', move_sl_to_cost: true, paper_trade: false,
      description: 'Bullish spread on NIFTY — limited risk, defined reward.',
      tags: ['nifty', 'bull-spread', 'weekly'],
      confidence: 'high', plan_ids: [],
      deploy_duration: 'forever',
      stock: { symbol: 'NIFTY', name: 'NIFTY', exchange: 'NFO' },
      trade: { action: 'BUY', order_type: 'MARKET', product_type: 'NRML' },
      analysis: { duration: '5m' },
    },
  },
  {
    label: 'BANKNIFTY Straddle Sell',
    tag:   'Options · Weekly',
    desc:  'Sell ATM CE + ATM PE on BANKNIFTY. Profits in low-volatility range.',
    payload: {
      name: 'BANKNIFTY ATM Straddle Sell',
      source: 'admin', strategy_type: 'options',
      status: 'active', is_published: false,
      market: 'NSE F&O', underlying: 'BANKNIFTY', stock_name: '',
      expiry: 'Current Week', strategy_style: 'Selling',
      timeframe: '15m', product_type: 'Intraday',
      entry_conditions: [
        { indicator: 'IV / IV Rank', operator: '>', value_a: '20', param_a: '', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
      ],
      exit_conditions: [
        { indicator: 'Option Premium', operator: '<', value_a: '50', param_a: '', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
      ],
      filter_conditions: [],
      legs: [
        { side: 'Sell', option_type: 'Call', quantity: 1, strike_mode: 'ATM+N', strike_n: 0, use_setup_expiry: true, expiry: 'Current Week' },
        { side: 'Sell', option_type: 'Put',  quantity: 1, strike_mode: 'ATM+N', strike_n: 0, use_setup_expiry: true, expiry: 'Current Week' },
      ],
      order_type: 'Market', position_sizing: 'Fixed Lots', lots: 1, shares: 10, capital_pct: 5,
      sl_pct: 50, target_pct: 40, sl_mode: '%', tgt_mode: '%',
      trailing_sl: true, trailing_sl_value: 10,
      time_exit: 'Square off at 3:15 PM', move_sl_to_cost: false, paper_trade: false,
      description: 'Neutral straddle on BANKNIFTY — collect premium in sideways market.',
      tags: ['banknifty', 'straddle', 'selling'],
      confidence: 'medium', plan_ids: [],
      deploy_duration: 'forever',
      stock: { symbol: 'BANKNIFTY', name: 'BANKNIFTY', exchange: 'NFO' },
      trade: { action: 'SELL', order_type: 'MARKET', product_type: 'NRML' },
      analysis: { duration: '15m' },
    },
  },
  {
    label: 'NIFTY Supertrend Buy',
    tag:   'Options · Intraday',
    desc:  'Buy NIFTY ATM CE when Supertrend flips bullish on 5m.',
    payload: {
      name: 'NIFTY Supertrend CE Buy',
      source: 'admin', strategy_type: 'options',
      status: 'active', is_published: false,
      market: 'NSE F&O', underlying: 'NIFTY', stock_name: '',
      expiry: 'Current Week', strategy_style: 'Buying',
      timeframe: '5m', product_type: 'Intraday',
      entry_conditions: [
        { indicator: 'Supertrend', operator: 'Crosses Above', value_a: '0', param_a: '7,3', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
        { indicator: 'VWAP', operator: '>', value_a: '0', param_a: '', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
      ],
      exit_conditions: [
        { indicator: 'Supertrend', operator: 'Crosses Below', value_a: '0', param_a: '7,3', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
      ],
      filter_conditions: [],
      legs: [
        { side: 'Buy', option_type: 'Call', quantity: 1, strike_mode: 'ATM+N', strike_n: 0, use_setup_expiry: true, expiry: 'Current Week' },
      ],
      order_type: 'Market', position_sizing: 'Fixed Lots', lots: 1, shares: 10, capital_pct: 5,
      sl_pct: 25, target_pct: 60, sl_mode: '%', tgt_mode: '%',
      trailing_sl: true, trailing_sl_value: 15,
      time_exit: 'Square off at 3:15 PM', move_sl_to_cost: true, paper_trade: false,
      description: 'Momentum buy on NIFTY using Supertrend + VWAP filter.',
      tags: ['nifty', 'supertrend', 'momentum'],
      confidence: 'high', plan_ids: [],
      deploy_duration: 'forever',
      stock: { symbol: 'NIFTY', name: 'NIFTY', exchange: 'NFO' },
      trade: { action: 'BUY', order_type: 'MARKET', product_type: 'NRML' },
      analysis: { duration: '5m' },
    },
  },
  {
    label: 'RELIANCE EMA Crossover',
    tag:   'Stocks · Intraday',
    desc:  'Buy RELIANCE on 9/20 EMA cross with RSI > 55. MIS intraday.',
    payload: {
      name: 'RELIANCE EMA 9/20 Crossover',
      source: 'admin', strategy_type: 'stocks',
      status: 'active', is_published: false,
      market: 'NSE Equity', underlying: 'RELIANCE', stock_name: 'Reliance Industries',
      expiry: '', strategy_style: 'Buying',
      timeframe: '5m', product_type: 'Intraday',
      entry_conditions: [
        { indicator: 'EMA', operator: 'Crosses Above', value_a: '20', param_a: '9',  logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
        { indicator: 'RSI', operator: '>',             value_a: '55', param_a: '14', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
      ],
      exit_conditions: [
        { indicator: 'EMA', operator: 'Crosses Below', value_a: '20', param_a: '9', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
      ],
      filter_conditions: [
        { indicator: 'ADX', operator: '>', value_a: '25', param_a: '14', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
      ],
      legs: [],
      order_type: 'Market', position_sizing: 'Fixed Shares', lots: 1, shares: 25, capital_pct: 10,
      sl_pct: 1.5, target_pct: 3, sl_mode: '%', tgt_mode: '%',
      trailing_sl: true, trailing_sl_value: 0.5,
      time_exit: 'Square off at 3:15 PM', move_sl_to_cost: true, paper_trade: false,
      description: 'Classic EMA crossover on RELIANCE with RSI + ADX filters.',
      tags: ['reliance', 'ema-crossover', 'intraday'],
      confidence: 'medium', plan_ids: [],
      deploy_duration: 'forever',
      stock: { symbol: 'RELIANCE', name: 'Reliance Industries', exchange: 'NSE' },
      trade: { action: 'BUY', order_type: 'MARKET', product_type: 'MIS' },
      analysis: { duration: '5m' },
    },
  },
  {
    label: 'FINNIFTY Iron Condor',
    tag:   'Options · Monthly',
    desc:  'Four-leg iron condor on FINNIFTY. Collect premium in ranging market.',
    payload: {
      name: 'FINNIFTY Iron Condor',
      source: 'admin', strategy_type: 'options',
      status: 'active', is_published: false,
      market: 'NSE F&O', underlying: 'FINNIFTY', stock_name: '',
      expiry: 'Current Month', strategy_style: 'Hedged',
      timeframe: '1D', product_type: 'Intraday',
      entry_conditions: [
        { indicator: 'IV / IV Rank', operator: '>', value_a: '25', param_a: '', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
        { indicator: 'ADX',          operator: '<', value_a: '20', param_a: '14', logic: 'AND', lhs_type: 'Indicator', rhs_is_indicator: false, rhs_none: false },
      ],
      exit_conditions: [],
      filter_conditions: [],
      legs: [
        { side: 'Sell', option_type: 'Call', quantity: 1, strike_mode: 'ATM+N', strike_n:  2, use_setup_expiry: true, expiry: 'Current Month' },
        { side: 'Buy',  option_type: 'Call', quantity: 1, strike_mode: 'ATM+N', strike_n:  4, use_setup_expiry: true, expiry: 'Current Month' },
        { side: 'Sell', option_type: 'Put',  quantity: 1, strike_mode: 'ATM+N', strike_n: -2, use_setup_expiry: true, expiry: 'Current Month' },
        { side: 'Buy',  option_type: 'Put',  quantity: 1, strike_mode: 'ATM+N', strike_n: -4, use_setup_expiry: true, expiry: 'Current Month' },
      ],
      order_type: 'Market', position_sizing: 'Fixed Lots', lots: 1, shares: 10, capital_pct: 5,
      sl_pct: 100, target_pct: 50, sl_mode: '%', tgt_mode: '%',
      trailing_sl: false, trailing_sl_value: 1,
      time_exit: 'Square off at 3:15 PM', move_sl_to_cost: false, paper_trade: false,
      description: 'Neutral iron condor on FINNIFTY — defined risk on both sides.',
      tags: ['finnifty', 'iron-condor', 'hedged', 'monthly'],
      confidence: 'medium', plan_ids: [],
      deploy_duration: 'forever',
      stock: { symbol: 'FINNIFTY', name: 'FINNIFTY', exchange: 'NFO' },
      trade: { action: 'SELL', order_type: 'MARKET', product_type: 'NRML' },
      analysis: { duration: '1D' },
    },
  },
]

// ── SeedStrategies panel ──────────────────────────────────────────────────────
function SeedStrategies({ existingNames }: { existingNames: Set<string> }) {
  const create = useCreateAdminStrategy()
  const [seeding,  setSeeding]  = useState<string | null>(null)
  const [seeded,   setSeeded]   = useState<Set<string>>(() => new Set())
  const [open,     setOpen]     = useState(false)

  const seed = async (preset: typeof SEED_PRESETS[number]) => {
    setSeeding(preset.label)
    try {
      await create.mutateAsync(preset.payload)
      setSeeded(prev => new Set([...prev, preset.label]))
    } catch (e) {
      console.error('[Seed]', e)
    } finally {
      setSeeding(null)
    }
  }

  const allSeeded = SEED_PRESETS.every(p => existingNames.has(p.label) || seeded.has(p.label))

  return (
    <div className="rounded-2xl border border-[hsl(var(--border))] bg-[hsl(var(--card))] overflow-hidden">
      {/* Toggle header */}
      <button
        type="button"
        onClick={() => setOpen(v => !v)}
        className="flex w-full items-center justify-between px-5 py-4 hover:bg-[hsl(var(--muted)/0.4)] transition-colors"
      >
        <div className="flex items-center gap-3">
          <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-gradient-to-br from-[#1D6FED]/15 to-[#06B6D4]/15">
            <Sparkles className="h-4 w-4 text-[#1D6FED]" />
          </div>
          <div className="text-left">
            <p className="text-sm font-bold text-[hsl(var(--foreground))]">Seed Strategies</p>
            <p className="text-[11px] text-[hsl(var(--muted-foreground))]">
              5 ready-made templates — click Seed to add any as a draft
            </p>
          </div>
        </div>
        <div className="flex items-center gap-2">
          {allSeeded && (
            <span className="rounded-full bg-emerald-100 px-2 py-0.5 text-[10px] font-bold text-emerald-700">
              All seeded
            </span>
          )}
          <ChevronRight className={`h-4 w-4 text-[hsl(var(--muted-foreground))] transition-transform ${open ? 'rotate-90' : ''}`} />
        </div>
      </button>

      {/* Preset list */}
      {open && (
        <div className="border-t border-[hsl(var(--border))] divide-y divide-[hsl(var(--border))]">
          {SEED_PRESETS.map(preset => {
            const alreadyExists = existingNames.has(preset.label) || seeded.has(preset.label)
            const isSeeding     = seeding === preset.label
            return (
              <div key={preset.label} className="flex items-center justify-between gap-4 px-5 py-3.5 hover:bg-[hsl(var(--muted)/0.3)] transition-colors">
                <div className="min-w-0 flex-1">
                  <div className="flex items-center gap-2 flex-wrap">
                    <p className="text-sm font-semibold text-[hsl(var(--foreground))]">{preset.label}</p>
                    <span className="rounded-full bg-[hsl(var(--muted))] px-2 py-0.5 text-[10px] font-bold text-[hsl(var(--muted-foreground))] uppercase tracking-wide">
                      {preset.tag}
                    </span>
                  </div>
                  <p className="mt-0.5 text-xs text-[hsl(var(--muted-foreground))] truncate">{preset.desc}</p>
                </div>
                <button
                  disabled={alreadyExists || isSeeding}
                  onClick={() => seed(preset)}
                  className={`shrink-0 flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-bold transition-all ${
                    alreadyExists
                      ? 'cursor-default bg-emerald-100 text-emerald-700'
                      : 'gradient-brand text-white hover:opacity-90 disabled:opacity-60'
                  }`}
                >
                  {isSeeding
                    ? <span className="h-3.5 w-3.5 animate-spin rounded-full border-2 border-white border-t-transparent" />
                    : alreadyExists
                      ? <><CheckCircle className="h-3.5 w-3.5" /> Seeded</>
                      : <>Seed →</>
                  }
                </button>
              </div>
            )
          })}
        </div>
      )}
    </div>
  )
}

export default function StrategiesPage() {
  const { strategies, loading, error } = useAdminStrategiesLive()
  const publishMut = usePublishAdminStrategy()

  const [search,       setSearch]       = useState('')
  const [filterType,   setFilterType]   = useState('all')
  const [filterPub,    setFilterPub]    = useState('all')
  const [showForm,     setShowForm]     = useState(false)
  const [editTarget,   setEditTarget]   = useState<AdminStrategy | null>(null)
  const [deleteTarget, setDeleteTarget] = useState<AdminStrategy | null>(null)
  const [publishError, setPublishError] = useState<string | null>(null)

  const handlePublish = async (id: string, publish: boolean) => {
    setPublishError(null)
    try {
      await publishMut.mutateAsync({ id, publish })
    } catch (e: unknown) {
      const msg = e instanceof Error ? e.message : JSON.stringify(e)
      console.error('[Publish] error:', e)
      setPublishError(msg)
    }
  }

  const filtered = strategies.filter(s => {
    const q = search.toLowerCase()
    const matchSearch = !q || s.name?.toLowerCase().includes(q) || s.underlying?.toLowerCase().includes(q)
    const matchType = filterType === 'all' || s.strategy_type === filterType
    const matchPub  = filterPub  === 'all' ||
      (filterPub === 'live'  && s.is_published) ||
      (filterPub === 'draft' && !s.is_published)
    return matchSearch && matchType && matchPub
  })

  const liveCount  = strategies.filter(s => s.is_published).length
  const draftCount = strategies.filter(s => !s.is_published).length

  return (
    <div className="space-y-5">

      <WorkspaceHeading title="Admin Strategies" description="Build, publish and review admin-defined strategies." icon={Layers}>
        <Button icon={Plus} onClick={() => { setEditTarget(null); setShowForm(true) }}>New Strategy</Button>
      </WorkspaceHeading>
      <MetricRail loading={loading} items={[
        { label: 'All strategies', value: strategies.length, onClick: () => setFilterPub('all'), selected: filterPub === 'all' },
        { label: 'Published', value: liveCount, tone: 'positive', onClick: () => setFilterPub('live'), selected: filterPub === 'live' },
        { label: 'Draft', value: draftCount, tone: 'brand', onClick: () => setFilterPub('draft'), selected: filterPub === 'draft' },
        { label: 'Total copies', value: strategies.reduce((acc, s) => acc + (s.copy_count ?? 0), 0) },
      ]} />

      <SeedStrategies existingNames={new Set(strategies.map(s => s.name))} />
      <RecordWorkspace title="Strategy library" count={filtered.length} loading={loading} onReset={() => { setSearch(''); setFilterType('all'); setFilterPub('all') }}>
      {/* Filters */}
      <div className="workspace-filters">
        <div className="relative min-w-[200px]">
          <Search className="absolute left-3 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-[hsl(var(--muted-foreground))]" />
          <input value={search} onChange={e => setSearch(e.target.value)}
            placeholder="Search strategy or symbol…"
            className="w-full rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] py-2 pl-9 pr-3 text-sm text-[hsl(var(--foreground))] placeholder-[hsl(var(--muted-foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]" />
        </div>
        <select value={filterType} onChange={e => setFilterType(e.target.value)}
          className="rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] px-3 py-2 text-sm text-[hsl(var(--foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]">
          <option value="all">All Types</option>
          <option value="options">Options</option>
          <option value="stocks">Stocks</option>
        </select>
        <select value={filterPub} onChange={e => setFilterPub(e.target.value)}
          className="rounded-lg border border-[hsl(var(--border))] bg-[hsl(var(--muted))] px-3 py-2 text-sm text-[hsl(var(--foreground))] focus:outline-none focus:ring-2 focus:ring-[hsl(var(--ring))]">
          <option value="all">All Status</option>
          <option value="live">Published</option>
          <option value="draft">Draft</option>
        </select>
      </div>

      {error && (
        <div className="flex items-center gap-2 rounded-lg border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] px-4 py-3 text-sm text-[hsl(var(--loss))]">
          <AlertTriangle className="h-4 w-4 shrink-0" /> {error}
        </div>
      )}
      {publishError && (
        <div className="flex items-center justify-between gap-2 rounded-lg border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] px-4 py-3 text-sm text-[hsl(var(--loss))]">
          <span className="flex items-center gap-2"><AlertTriangle className="h-4 w-4 shrink-0" /> Publish failed: {publishError}</span>
          <button onClick={() => setPublishError(null)} className="rounded p-0.5 hover:opacity-70"><X className="h-3.5 w-3.5" /></button>
        </div>
      )}

      {/* Table */}
      <div className="record-body overflow-hidden">
        {loading ? (
          <div className="space-y-px">
            {Array.from({ length: 5 }).map((_, i) => (
              <div key={i} className="h-16 aurora-shimmer bg-[hsl(var(--muted)/0.6)]" style={{ opacity: 1 - i * 0.15 }} />
            ))}
          </div>
        ) : filtered.length === 0 ? (
          <div className="flex flex-col items-center gap-2 py-16 text-[hsl(var(--muted-foreground))]">
            <Layers className="h-8 w-8" />
            <p className="text-sm">No strategies found</p>
            <button onClick={() => { setSearch(''); setFilterType('all'); setFilterPub('all') }}
              className="text-xs text-[hsl(var(--primary))] hover:underline">Clear filters</button>
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table aria-label="Strategy library" className="w-full text-sm">
              <thead>
                <tr className="border-b border-[hsl(var(--border))] text-left text-[11px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">
                  <th className="px-4 py-3">Strategy</th>
                  <th className="px-4 py-3">Type</th>
                  <th className="px-4 py-3">Conditions</th>
                  <th className="px-4 py-3">Risk</th>
                  <th className="px-4 py-3">Plans</th>
                  <th className="px-4 py-3">Copies</th>
                  <th className="px-4 py-3">Status</th>
                  <th className="px-4 py-3">Created</th>
                  <th className="px-4 py-3 text-right">Actions</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-[hsl(var(--border))]">
                {filtered.map(s => (
                  <tr key={s.id} className="hover:bg-[hsl(var(--muted)/0.4)] transition-colors">

                    {/* Strategy name + underlying */}
                    <td data-label="Strategy" className="px-4 py-3">
                      <div className="flex flex-col">
                        <span className="font-semibold text-[hsl(var(--foreground))]">{s.name}</span>
                        <span className="text-[11px] text-[hsl(var(--muted-foreground))]">
                          {s.underlying}{s.strategy_style ? ` · ${s.strategy_style}` : ''}
                        </span>
                      </div>
                    </td>

                    {/* Type */}
                    <td data-label="Type" className="px-4 py-3"><TypeBadge type={s.strategy_type} /></td>

                    {/* Conditions count */}
                    <td data-label="Conditions" className="px-4 py-3">
                      <div className="text-xs space-y-0.5 text-[hsl(var(--muted-foreground))]">
                        <p>Entry: {s.entry_conditions?.length ?? 0}</p>
                        <p>Exit: {s.exit_conditions?.length ?? 0}</p>
                      </div>
                    </td>

                    {/* Risk summary */}
                    <td data-label="Risk" className="px-4 py-3">
                      <div className="text-xs space-y-0.5">
                        <p className="text-[hsl(var(--loss))]">SL {s.sl_pct ?? '—'}{s.sl_mode ?? '%'}</p>
                        <p className="text-[hsl(var(--profit))]">TGT {s.target_pct ?? '—'}{s.tgt_mode ?? '%'}</p>
                      </div>
                    </td>

                    {/* Plans */}
                    <td data-label="Plans" className="px-4 py-3">
                      <div className="flex flex-wrap gap-1">
                        {(s.plan_ids ?? []).map(p => (
                          <span key={p} className="rounded bg-[hsl(var(--muted))] px-1.5 py-0.5 text-[10px] text-[hsl(var(--muted-foreground))]">{p}</span>
                        ))}
                      </div>
                    </td>

                    {/* Copy count */}
                    <td data-label="Copies" className="px-4 py-3">
                      <div className="flex items-center gap-1 text-xs text-[hsl(var(--muted-foreground))]">
                        <Copy className="h-3 w-3" />
                        {s.copy_count ?? 0}
                      </div>
                    </td>

                    {/* Status */}
                    <td data-label="Status" className="px-4 py-3">
                      {s.is_published
                        ? <Badge variant="success">LIVE</Badge>
                        : <Badge variant="muted">DRAFT</Badge>}
                    </td>

                    {/* Created at */}
                    <td data-label="Created" className="px-4 py-3 text-xs text-[hsl(var(--muted-foreground))]">
                      {fmtDate(s.created_at as Parameters<typeof fmtDate>[0])}
                    </td>

                    {/* Actions */}
                    <td data-label="Actions" className="px-4 py-3">
                      <div className="flex items-center justify-end gap-1">
                        {/* Publish / Unpublish */}
                        <button
                          title={s.is_published ? 'Unpublish' : 'Publish'}
                          disabled={publishMut.isPending}
                          onClick={() => handlePublish(s.id, !s.is_published)}
                          className={cn(
                            'rounded-md p-1.5 transition-colors',
                            s.is_published
                              ? 'text-[hsl(var(--profit))] hover:bg-[hsl(var(--profit-bg))]'
                              : 'text-[hsl(var(--muted-foreground))] hover:bg-[hsl(var(--muted))] hover:text-[hsl(var(--profit))]',
                          )}>
                          {s.is_published ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
                        </button>
                        {/* Edit */}
                        <button
                          title="Edit"
                          onClick={() => { setEditTarget(s); setShowForm(true) }}
                          className="rounded-md p-1.5 text-[hsl(var(--muted-foreground))] transition-colors hover:bg-[hsl(var(--muted))] hover:text-[hsl(var(--primary))]">
                          <Pencil className="h-4 w-4" />
                        </button>
                        {/* Delete */}
                        <button
                          title="Delete"
                          onClick={() => setDeleteTarget(s)}
                          className="rounded-md p-1.5 text-[hsl(var(--muted-foreground))] transition-colors hover:bg-[hsl(var(--muted))] hover:text-[hsl(var(--loss))]">
                          <Trash2 className="h-4 w-4" />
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

      </RecordWorkspace>

      {/* Modals */}
      {showForm && (
        <StrategyFormModal
          edit={editTarget}
          onClose={() => { setShowForm(false); setEditTarget(null) }}
        />
      )}
      {deleteTarget && (
        <DeleteConfirm
          strategy={deleteTarget}
          onClose={() => setDeleteTarget(null)}
        />
      )}

    </div>
  )
}
