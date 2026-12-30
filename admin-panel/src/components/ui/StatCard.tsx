import { type LucideIcon } from 'lucide-react'
import { cn } from '@/lib/utils'

interface Props {
  label:      string
  value:      string | number
  sub?:       string
  icon:       LucideIcon
  iconColor?: string
  iconBg?:    string
  trend?:     'up' | 'down' | 'neutral'
  loading?:   boolean
}

export default function StatCard({
  label, value, sub, icon: Icon, iconColor = 'text-[hsl(var(--primary))]',
  iconBg = 'bg-[hsl(var(--accent))]', loading = false,
}: Props) {
  return (
    <div className="aurora-surface aurora-metric min-w-0 rounded-2xl border border-[hsl(var(--border))] p-4 sm:p-5">
      <div className="flex items-start justify-between gap-3">
        <div className="min-w-0 space-y-2">
          <p className="text-xs font-medium text-[hsl(var(--muted-foreground))]">
            {label}
          </p>
          {loading ? (
            <div className="h-8 w-24 max-w-full aurora-shimmer rounded-md" />
          ) : (
            <p className="break-words text-[26px] font-bold tracking-tight tabular-nums text-[hsl(var(--foreground))]">{value}</p>
          )}
          {sub && !loading && (
            <p className="text-xs text-[hsl(var(--muted-foreground))]">{sub}</p>
          )}
        </div>
        <div className={cn('flex h-10 w-10 shrink-0 items-center justify-center rounded-xl', iconBg)}>
          <Icon className={cn('h-5 w-5', iconColor)} />
        </div>
      </div>
    </div>
  )
}
