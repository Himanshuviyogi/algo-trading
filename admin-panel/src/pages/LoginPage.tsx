import { useEffect, useState } from 'react'
import { useNavigate, useLocation } from 'react-router-dom'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import { Eye, EyeOff, TrendingUp, AlertCircle } from 'lucide-react'
import { useAuth } from '@/contexts/AuthContext'
import { cn } from '@/lib/utils'

const schema = z.object({
  email:    z.string().email('Enter a valid email'),
  password: z.string().min(6, 'Password must be at least 6 characters'),
})
type FormValues = z.infer<typeof schema>

export default function LoginPage() {
  const { user, loading, login, error, clearError } = useAuth()
  const navigate  = useNavigate()
  const location  = useLocation()
  const from      = (location.state as { from?: Location })?.from?.pathname ?? '/dashboard'

  const [showPw, setShowPw]         = useState(false)
  const [submitting, setSubmitting] = useState(false)

  const { register, handleSubmit, formState: { errors } } = useForm<FormValues>({
    resolver: zodResolver(schema),
  })

  useEffect(() => {
    if (!loading && user) navigate(from, { replace: true })
  }, [user, loading, from, navigate])

  const onSubmit = async (values: FormValues) => {
    setSubmitting(true)
    clearError()
    try {
      await login(values.email, values.password)
      navigate(from, { replace: true })
    } catch {
      // error handled by AuthContext
    } finally {
      setSubmitting(false)
    }
  }

  return (
    /* Full-page — matches the Flutter app's animated blue background */
    <div className="relative flex aurora-auth min-h-screen items-center justify-center overflow-hidden px-4 py-8">
      {/* Background blobs — mirrors Flutter AppBackground */}
      <div className="pointer-events-none absolute inset-0 overflow-hidden">
        <div className="absolute -left-16 -top-16 h-72 w-72 rounded-full bg-[hsl(var(--primary)/0.1)] blur-3xl" />
        <div className="absolute -bottom-16 -right-16 h-80 w-80 rounded-full bg-[hsl(var(--secondary)/0.1)] blur-3xl" />
        <div className="absolute right-10 top-28 h-48 w-48 rounded-full bg-[hsl(var(--primary)/0.07)] blur-2xl" />
      </div>

      <div className="auth-deck">
        <div className="auth-visual">
          <div className="auth-brand"><span className="auth-brand-icon"><TrendingUp size={26} strokeWidth={2.5} /></span><div>Stockara<span>.</span><small>Administration</small></div></div>
          <div className="auth-visual-main"><h2>Trading operations.<br />In one workspace.</h2><p>Manage signals, strategies, subscriptions and broker operations from your admin account.</p></div>
          <div className="auth-visual-foot">Secure account access · Authorized administrators only</div>
        </div>
      {/* Card */}
      <div className="auth-form-panel relative min-w-0 overflow-hidden bg-[hsl(var(--card))]">
        {/* Top gradient bar */}
        

        <div className="p-6 sm:p-10">
          {/* Logo */}
          <div className="mb-7 flex flex-col items-start gap-3">
            <div className="auth-mobile-logo flex h-12 w-12 items-center justify-center rounded-2xl gradient-brand">
              <TrendingUp className="h-7 w-7 text-white" strokeWidth={2.5} />
            </div>
            <div className="text-left">
              <h1 className="text-2xl font-bold tracking-tight text-[hsl(var(--foreground))]">
                Sign in to Stockara
              </h1>
              <p className="mt-1 text-sm text-[hsl(var(--muted-foreground))]">
                Sign in with your admin account
              </p>
            </div>
          </div>

          {/* Error banner */}
          {error && (
            <div className="mb-4 flex items-start gap-3 rounded-xl border border-[hsl(var(--loss-border))] bg-[hsl(var(--loss-bg))] px-4 py-3 text-sm text-[hsl(var(--loss))]">
              <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />
              <span>{error}</span>
            </div>
          )}

          {/* Form */}
          <form onSubmit={handleSubmit(onSubmit)} className="space-y-4">
            {/* Email */}
            <div className="space-y-1.5">
              <label className="block text-xs font-semibold uppercase tracking-widest text-[hsl(var(--muted-foreground))]">
                Email
              </label>
              <input
                type="email"
                autoComplete="email"
                placeholder="admin@stockara.in"
                {...register('email')}
                className={cn(
                  'w-full rounded-xl border bg-[hsl(var(--muted))] px-4 py-3 text-sm text-[hsl(var(--foreground))] placeholder-[hsl(var(--muted-foreground))]',
                  'focus:outline-none focus:ring-2 focus:ring-[hsl(var(--primary)/0.4)] focus:border-[hsl(var(--primary))]',
                  'transition-colors',
                  errors.email ? 'border-[hsl(var(--loss))]' : 'border-[hsl(var(--border))]',
                )}
              />
              {errors.email && (
                <p className="text-xs text-[hsl(var(--loss))]">{errors.email.message}</p>
              )}
            </div>

            {/* Password */}
            <div className="space-y-1.5">
              <label className="block text-xs font-semibold uppercase tracking-widest text-[hsl(var(--muted-foreground))]">
                Password
              </label>
              <div className="relative">
                <input
                  type={showPw ? 'text' : 'password'}
                  autoComplete="current-password"
                  placeholder="••••••••"
                  {...register('password')}
                  className={cn(
                    'w-full rounded-xl border bg-[hsl(var(--muted))] px-4 py-3 pr-11 text-sm text-[hsl(var(--foreground))] placeholder-[hsl(var(--muted-foreground))]',
                    'focus:outline-none focus:ring-2 focus:ring-[hsl(var(--primary)/0.4)] focus:border-[hsl(var(--primary))]',
                    'transition-colors',
                    errors.password ? 'border-[hsl(var(--loss))]' : 'border-[hsl(var(--border))]',
                  )}
                />
                <button
                  type="button"
                  aria-label={showPw ? 'Hide password' : 'Show password'}
                  onClick={() => setShowPw(!showPw)}
                  className="absolute right-3 top-1/2 -translate-y-1/2 text-[hsl(var(--muted-foreground))] hover:text-[hsl(var(--muted-foreground))]"
                >
                  {showPw ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
                </button>
              </div>
              {errors.password && (
                <p className="text-xs text-[hsl(var(--loss))]">{errors.password.message}</p>
              )}
            </div>

            {/* Submit */}
            <button
              type="submit"
              disabled={submitting}
              className={cn(
                'mt-2 w-full rounded-xl gradient-brand py-3 text-sm font-bold text-white shadow-md shadow-[#1D6FED]/25',
                'hover:opacity-90 focus:outline-none focus:ring-2 focus:ring-[hsl(var(--primary)/0.5)]',
                'transition-opacity disabled:cursor-not-allowed disabled:opacity-50',
              )}
            >
              {submitting ? (
                <span className="flex items-center justify-center gap-2">
                  <span className="h-3 w-5 shrink-0 rounded-md aurora-shimmer-on-action" />
                  Signing in…
                </span>
              ) : (
                'Sign in'
              )}
            </button>
          </form>

          <p className="mt-6 text-center text-xs text-[hsl(var(--muted-foreground))]">
            Admin access only · Contact the owner to request access
          </p>
        </div>
      </div>
      </div>
    </div>
  )
}
