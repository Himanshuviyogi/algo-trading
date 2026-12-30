import { useEffect, useState } from 'react'
import { Outlet, useLocation } from 'react-router-dom'
import Sidebar from './Sidebar'
import Topbar from './Topbar'

export default function Layout() {
  const [sidebarOpen, setSidebarOpen] = useState(() => window.matchMedia('(min-width: 1024px)').matches)
  const location = useLocation()

  useEffect(() => {
    const mq = window.matchMedia('(min-width: 1024px)')
    const handleChange = (event: MediaQueryListEvent) => setSidebarOpen(event.matches)
    mq.addEventListener('change', handleChange)
    return () => mq.removeEventListener('change', handleChange)
  }, [])

  useEffect(() => {
    if (!window.matchMedia('(min-width: 1024px)').matches) setSidebarOpen(false)
  }, [location.pathname])

  return (
    <div className="aurora-shell flex h-screen min-w-0 overflow-hidden">
      <Sidebar open={sidebarOpen} onClose={() => setSidebarOpen(false)} />
      <div className="flex min-w-0 flex-1 flex-col overflow-hidden">
        <Topbar onMenuClick={() => setSidebarOpen(open => !open)} sidebarOpen={sidebarOpen} />
        <main className="aurora-workspace min-w-0 flex-1 overflow-y-auto px-4 pb-8 pt-5 sm:px-6 xl:px-8">
          <div className="mx-auto max-w-[1600px]">
            <Outlet />
          </div>
        </main>
      </div>
    </div>
  )
}
