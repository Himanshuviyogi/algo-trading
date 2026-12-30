import { useEffect, useState, type ReactNode, type CSSProperties } from 'react'
import { LayoutGrid, List, type LucideIcon } from 'lucide-react'
import { cn } from '@/lib/utils'

type Tone = 'neutral' | 'positive' | 'negative' | 'warning' | 'brand'
type Metric = { label: string; value: ReactNode; detail?: string; tone?: Tone; onClick?: () => void; selected?: boolean }

export function WorkspaceHeading({ title, description, icon: Icon, children }: {
  title: string; description?: ReactNode; icon: LucideIcon; children?: ReactNode
}) {
  return <div className="workspace-heading">
    <div className="workspace-heading-main">
      <span className="workspace-heading-icon"><Icon size={23} strokeWidth={1.8} /></span>
      <div className="min-w-0"><h1>{title}</h1>{description && <p className="workspace-subtitle">{description}</p>}</div>
    </div>
    {children && <div className="workspace-actions">{children}</div>}
  </div>
}

export function MetricRail({ items, loading = false, wide = false }: { items: Metric[]; loading?: boolean; wide?: boolean }) {
  return <div className={cn('workspace-metrics', wide && 'workspace-metrics-wide')} style={{ '--metric-count': items.length } as CSSProperties}>
    {items.map(item => {
      const content = <><div className="workspace-metric-label">{item.label}</div>
        {loading ? <div className="aurora-shimmer mt-2 h-7 w-20 rounded-md" /> : <div className={cn('workspace-metric-value', 'metric-' + (item.tone ?? 'neutral'))}>{item.value}</div>}
        {item.detail && <div className="workspace-metric-detail">{item.detail}</div>}</>
      return item.onClick ? <button type="button" key={item.label} onClick={item.onClick} aria-pressed={item.selected} className={cn('workspace-metric', item.selected && 'workspace-metric-active')}>{content}</button>
        : <div key={item.label} className="workspace-metric">{content}</div>
    })}
  </div>
}

export function RecordWorkspace({ title, count, loading = false, onReset, children }: {
  title: string; count: number; loading?: boolean; onReset?: () => void; children: ReactNode
}) {
  const [view, setView] = useState<'auto' | 'table' | 'cards'>('auto')
  const [compact, setCompact] = useState(() => window.matchMedia('(max-width: 700px)').matches)
  useEffect(() => {
    const mq = window.matchMedia('(max-width: 700px)')
    const change = (event: MediaQueryListEvent) => setCompact(event.matches)
    mq.addEventListener('change', change)
    return () => mq.removeEventListener('change', change)
  }, [])
  const effectiveView = view === 'auto' ? (compact ? 'cards' : 'table') : view
  return <section className={cn('record-workspace', view === 'auto' ? 'records-auto' : view === 'cards' ? 'records-cards' : 'records-table')}>
    <div className="record-heading">
      <div className="flex flex-wrap items-center gap-2 min-w-0"><h2>{title}</h2><span className="record-count">{loading ? 'Loading…' : count + ' shown'}</span></div>
      <div className="flex items-center gap-2">
        {onReset && <button type="button" onClick={onReset} className="record-reset">Reset filters</button>}
        <div className="record-view" role="group" aria-label="Record layout">
          <button type="button" aria-pressed={effectiveView === 'table'} title="Table view" aria-label="Table view" onClick={() => setView('table')}><List size={16} /></button>
          <button type="button" aria-pressed={effectiveView === 'cards'} title="Card view" aria-label="Card view" onClick={() => setView('cards')}><LayoutGrid size={16} /></button>
        </div>
      </div>
    </div>
    {children}
  </section>
}
