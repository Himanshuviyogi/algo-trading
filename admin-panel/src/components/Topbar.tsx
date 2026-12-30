import { useEffect, useState } from 'react'
import { Menu, LogOut, User, Sun, Moon } from 'lucide-react'
import { useLocation, useNavigate } from 'react-router-dom'
import { useAuth } from '@/contexts/AuthContext'

interface Props { onMenuClick: () => void; sidebarOpen?: boolean }

const TITLES: Record<string, string> = {
  '/dashboard': 'Dashboard', '/signals': 'Signals', '/users': 'Users',
  '/subs': 'Subscriptions', '/activation': 'Activation requests', '/risk': 'Risk controls',
  '/orders': 'Orders', '/positions': 'Positions', '/ip-pool': 'IP pool', '/strategies': 'Strategies',
}

export default function Topbar({ onMenuClick, sidebarOpen }: Props) {
  const { user, logout } = useAuth()
  const navigate = useNavigate()
  const { pathname } = useLocation()
  const [dark, setDark] = useState(() => {
    try { return localStorage.getItem('stockara-admin-theme') === 'dark' || (localStorage.getItem('stockara-admin-theme') === null && document.documentElement.classList.contains('dark')) }
    catch { return document.documentElement.classList.contains('dark') }
  })
  useEffect(() => {
    document.documentElement.classList.toggle('dark', dark)
    try { localStorage.setItem('stockara-admin-theme', dark ? 'dark' : 'light') } catch { /* storage unavailable */ }
  }, [dark])

  const handleLogout = async () => {
    await logout()
    navigate('/login')
  }

  return (
    <header className="aurora-topbar flex h-[68px] shrink-0 items-center justify-between gap-3 px-4 sm:px-6 xl:px-8">
      <div className="flex min-w-0 items-center gap-3">
        <button type="button" onClick={onMenuClick} className="aurora-icon-btn" aria-label="Toggle sidebar" aria-expanded={sidebarOpen}><Menu className="h-5 w-5" /></button>
        <div className="hidden min-w-0 items-center gap-2 text-xs sm:flex">
          <span className="text-[hsl(var(--muted-foreground))]">Workspace</span><span className="text-[hsl(var(--muted-foreground))]">/</span><span className="truncate font-semibold">{TITLES[pathname] ?? 'Dashboard'}</span>
        </div>
      </div>
      <div className="flex min-w-0 items-center gap-2 sm:gap-3">
        <button type="button" className="aurora-icon-btn" onClick={() => setDark(v => !v)} aria-label={dark ? 'Switch to light theme' : 'Switch to dark theme'} title={dark ? 'Light theme' : 'Dark theme'}>{dark ? <Sun className="h-[18px] w-[18px]" /> : <Moon className="h-[18px] w-[18px]" />}</button>
        <div className="hidden h-8 w-px bg-[hsl(var(--border))] sm:block" />
        <div className="flex min-w-0 items-center gap-2">
          <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl bg-[hsl(var(--muted))] text-[hsl(var(--primary))]"><User className="h-[17px] w-[17px]" /></div>
          <div className="hidden min-w-0 sm:block"><div className="max-w-[180px] truncate text-xs font-semibold">{user?.email ?? '—'}</div><div className="text-[10px] text-[hsl(var(--muted-foreground))]">Administrator</div></div>
        </div>
        <button type="button" onClick={handleLogout} className="aurora-icon-btn aurora-logout" aria-label="Sign out" title="Sign out"><LogOut className="h-[18px] w-[18px]" /></button>
      </div>
    </header>
  )
}
