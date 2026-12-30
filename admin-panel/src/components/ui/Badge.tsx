import { cn } from '@/lib/utils'

type Variant = 'default' | 'success' | 'warning' | 'danger' | 'info' | 'muted'

const styles: Record<Variant, string> = {
  default: 'bg-[hsl(var(--accent))] text-[hsl(var(--primary))] border-[hsl(var(--primary)/0.18)]',
  success: 'bg-[hsl(var(--profit-bg))] text-[hsl(var(--profit))] border-[hsl(var(--profit-border))]',
  warning: 'bg-[hsl(var(--warn-bg))] text-[hsl(var(--warn))] border-[hsl(var(--warn-border))]',
  danger: 'bg-[hsl(var(--loss-bg))] text-[hsl(var(--loss))] border-[hsl(var(--loss-border))]',
  info: 'bg-[hsl(var(--info-bg))] text-[hsl(var(--info))] border-[hsl(var(--info-border))]',
  muted: 'bg-[hsl(var(--muted))] text-[hsl(var(--muted-foreground))] border-[hsl(var(--border))]',
}

interface Props {
  variant?: Variant
  children: React.ReactNode
  className?: string
}

export default function Badge({ variant = 'default', children, className }: Props) {
  return (
    <span
      className={cn(
        'inline-flex items-center rounded-lg border px-2 py-1 text-[10px] font-semibold tracking-wide whitespace-nowrap',
        styles[variant],
        className,
      )}
    >
      {children}
    </span>
  )
}
