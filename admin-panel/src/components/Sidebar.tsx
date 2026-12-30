import { useEffect, useState } from 'react'
import { NavLink } from 'react-router-dom'
import {
  LayoutDashboard, Users, ShieldCheck, BookOpen,
  Layers, Server, TrendingUp, X, Network, Cpu, CreditCard,
} from 'lucide-react'
import { collection, query, where, onSnapshot } from 'firebase/firestore'
import { db } from '@/lib/firebase'
import { cn } from '@/lib/utils'

function usePendingCount(): number {
  const [count, setCount] = useState(0)
  useEffect(() => {
    const q = query(collection(db, 'activation_requests'), where('status', '==', 'pending'))
    const unsub = onSnapshot(q, snap => setCount(snap.size), () => {})
    return unsub
  }, [])
  return count
}

interface NavItem {
  label:    string
  to:       string
  icon:     React.ElementType
  phase?:   number
  pending?: boolean
}

const NAV_ITEMS: NavItem[] = [
  { label: 'Dashboard',    to: '/dashboard',  icon: LayoutDashboard },
  // { label: 'Signals',      to: '/signals',    icon: Radio },
  { label: 'Users',        to: '/users',      icon: Users },
  { label: 'Subscriptions',to: '/subs',       icon: BookOpen },
  { label: 'Activation',   to: '/activation', icon: CreditCard, pending: true },
  { label: 'Risk Controls',to: '/risk',       icon: ShieldCheck },
  { label: 'Orders',       to: '/orders',     icon: Layers },
  { label: 'Positions',    to: '/positions',  icon: TrendingUp },
  { label: 'IP Pool',      to: '/ip-pool',    icon: Network },
  { label: 'Strategies',   to: '/strategies', icon: Cpu },
  { label: 'Price Server', to: '/server',     icon: Server, phase: 2 },
]

interface Props {
  open:    boolean
  onClose: () => void
}

export default function Sidebar({ open, onClose }: Props) {
  const pendingCount = usePendingCount()

  const groups = [
    { title: 'Overview', items: NAV_ITEMS.filter(i => ['/dashboard'].includes(i.to)) },
    { title: 'Customer management', items: NAV_ITEMS.filter(i => ['/users', '/subs', '/activation'].includes(i.to)) },
    { title: 'Trading operations', items: NAV_ITEMS.filter(i => ['/risk', '/orders', '/positions', '/strategies'].includes(i.to)) },
    { title: 'Infrastructure', items: NAV_ITEMS.filter(i => ['/ip-pool', '/server'].includes(i.to)) },
  ]

  return (
    <>
      {open && <div className="fixed inset-0 z-40 bg-black/40 backdrop-blur-sm lg:hidden" onClick={onClose} aria-hidden="true" />}
      <aside className={cn('aurora-sidebar fixed inset-y-0 left-0 z-50 flex shrink-0 flex-col overflow-hidden transition-all duration-300 lg:relative lg:z-auto lg:translate-x-0',
        open ? 'w-64 translate-x-0' : 'w-64 -translate-x-full lg:w-[76px]')}>
        <div className={cn('flex h-[78px] shrink-0 items-center gap-3 px-4', !open && 'lg:justify-center lg:px-0')}>
          <div className="gradient-brand flex h-10 w-10 shrink-0 items-center justify-center rounded-xl shadow-md text-white">
            <TrendingUp className="h-5 w-5" strokeWidth={2.5} />
          </div>
          {open && <div className="min-w-0 flex-1">
            <div className="text-lg font-extrabold leading-tight tracking-tight">Stockara<span className="text-[hsl(var(--primary))]">.</span></div>
            <div className="text-[10px] font-medium tracking-wide text-[hsl(var(--muted-foreground))]">Admin workspace</div>
          </div>}
          {open && <button type="button" aria-label="Close sidebar" onClick={onClose} className="aurora-icon-btn lg:hidden"><X className="h-5 w-5" /></button>}
        </div>
        <nav className="flex-1 overflow-y-auto px-3 pb-4" aria-label="Admin navigation">
          {groups.map(group => (
            <div key={group.title} className="mb-4">
              {open && <div className="px-3 pb-2 pt-1 text-[10px] font-semibold uppercase tracking-wider text-[hsl(var(--muted-foreground))]">{group.title}</div>}
              {!open && <div className="mx-3 mb-2 border-t border-[hsl(var(--border))]" />}
              <div className="space-y-1">
                {group.items.map(item => {
                  const Icon = item.icon
                  const badge = item.pending && pendingCount > 0 ? pendingCount : null
                  const disabled = (item.phase ?? 1) >= 2
                  const content = <>
                    <Icon className="h-[18px] w-[18px] shrink-0" strokeWidth={1.8} />
                    {open && <span className="flex-1 truncate">{item.label}</span>}
                    {open && disabled && <span className="text-[10px]">Soon</span>}
                    {badge && <span className={cn('aurora-pending', !open && 'absolute right-1 top-1')}>{open ? badge : ''}</span>}
                  </>
                  if (disabled) return <div key={item.to} title={item.label} aria-disabled="true" className={cn('aurora-nav-item relative cursor-not-allowed opacity-50', !open && 'justify-center px-0')}>{content}</div>
                  return <NavLink key={item.to} to={item.to} title={!open ? item.label : undefined} aria-label={item.label}
                    onClick={() => { if (!window.matchMedia('(min-width: 1024px)').matches) onClose() }}
                    className={({ isActive }) => cn('aurora-nav-item relative', isActive && 'aurora-nav-active', !open && 'justify-center px-0')}>{content}</NavLink>
                })}
              </div>
            </div>
          ))}
        </nav>
        <div className="shrink-0 border-t border-[hsl(var(--border))] p-3">
          <div className={cn('flex items-center gap-3 rounded-xl bg-[hsl(var(--muted))] p-3', !open && 'justify-center p-2')}>
            <ShieldCheck className="h-5 w-5 shrink-0 text-[hsl(var(--primary))]" />
            {open && <div className="min-w-0"><div className="text-xs font-semibold">Admin access</div><div className="text-[10px] text-[hsl(var(--muted-foreground))]">Phase 1 · algo-stockara</div></div>}
          </div>
        </div>
      </aside>
    </>
  )
}
