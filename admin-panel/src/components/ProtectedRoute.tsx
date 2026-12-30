import { Navigate, useLocation } from 'react-router-dom'
import { useAuth } from '@/contexts/AuthContext'

interface Props {
  children: React.ReactNode
}

/**
 * Wraps any route that requires authentication.
 * Redirects unauthenticated users to /login.
 * Redirects non-admin users (not in admins collection) to /not-authorized.
 */
export default function ProtectedRoute({ children }: Props) {
  const { user, loading, isAdmin } = useAuth()
  const location = useLocation()

  if (loading) {
    return (
      <div className="aurora-auth flex h-screen items-center justify-center">
        <div className="flex flex-col items-center gap-3">
          <div className="h-5 w-28 rounded-md aurora-shimmer" />
          <span className="text-sm text-[hsl(var(--muted-foreground))]">Loading session…</span>
        </div>
      </div>
    )
  }

  if (!user) {
    return <Navigate to="/login" state={{ from: location }} replace />
  }

  if (!isAdmin) {
    return <Navigate to="/not-authorized" replace />
  }

  return <>{children}</>
}
