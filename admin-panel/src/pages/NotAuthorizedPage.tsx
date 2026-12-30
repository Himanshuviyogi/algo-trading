import { ShieldOff } from 'lucide-react'
import { useNavigate } from 'react-router-dom'
import { useAuth } from '@/contexts/AuthContext'

export default function NotAuthorizedPage() {
  const { logout } = useAuth()
  const navigate   = useNavigate()

  return (
    <div className="flex aurora-auth min-h-screen items-center justify-center px-4 py-8">
      <div className="access-deck text-center">
      <div className="mx-auto flex h-16 w-16 items-center justify-center rounded-2xl border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))]">
        <ShieldOff className="h-8 w-8 text-[hsl(var(--loss))]" />
      </div>
      <h1 className="text-xl font-bold text-[hsl(var(--foreground))]">Access not authorized</h1>
      <p className="mx-auto max-w-sm text-sm text-[hsl(var(--muted-foreground))]">
        Your account is not listed as an admin. Contact the project owner to add your
        user ID to the <strong className="text-[hsl(var(--primary))]">admins</strong> collection in Firestore.
      </p>
      <button
        onClick={() => { logout().then(() => navigate('/login')) }}
        className="mt-2 rounded-xl border border-[hsl(var(--border))] bg-[hsl(var(--card))] px-6 py-2.5 text-sm font-semibold text-[hsl(var(--muted-foreground))] shadow-sm hover:bg-[hsl(var(--info-bg))] hover:text-[hsl(var(--primary))] transition-colors"
      >
        Sign out
      </button>
      </div>
    </div>
  )
}
