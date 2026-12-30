import { cn } from '@/lib/utils'
import { type LucideIcon } from 'lucide-react'

type Variant = 'primary' | 'secondary' | 'danger' | 'ghost' | 'outline'
type Size    = 'sm' | 'md' | 'lg'

const variantStyles: Record<Variant, string> = {
  primary: 'gradient-brand text-white border-transparent shadow-sm hover:brightness-110',
  secondary: 'bg-[hsl(var(--muted))] text-[hsl(var(--foreground))] border-[hsl(var(--border))] hover:bg-[hsl(var(--accent))]',
  danger: 'bg-red-700 text-white hover:bg-red-800 border-transparent',
  ghost: 'bg-transparent text-[hsl(var(--muted-foreground))] hover:bg-[hsl(var(--accent))] hover:text-[hsl(var(--primary))] border-transparent',
  outline: 'bg-[hsl(var(--card)/0.75)] text-[hsl(var(--foreground))] hover:bg-[hsl(var(--accent))] border-[hsl(var(--border))]',
}

const sizeStyles: Record<Size, string> = {
  sm:  'px-3 py-1.5 text-xs gap-1.5',
  md:  'px-4 py-2 text-sm gap-2',
  lg:  'px-5 py-2.5 text-sm gap-2',
}

interface Props extends React.ButtonHTMLAttributes<HTMLButtonElement> {
  variant?:  Variant
  size?:     Size
  icon?:     LucideIcon
  loading?:  boolean
  children?: React.ReactNode
}

export default function Button({
  variant = 'primary', size = 'md', icon: Icon, loading = false,
  children, className, disabled, ...rest
}: Props) {
  return (
    <button
      disabled={disabled || loading}
      aria-busy={loading || undefined}
      className={cn(
        'inline-flex items-center justify-center rounded-xl border font-semibold',
        'transition-all focus-visible:ring-2 focus-visible:ring-[hsl(var(--ring))] focus-visible:ring-offset-2 focus-visible:ring-offset-[hsl(var(--card))]',
        'disabled:cursor-not-allowed disabled:opacity-50',
        variantStyles[variant],
        sizeStyles[size],
        className,
      )}
      {...rest}
    >
      {loading ? (
        <span aria-hidden="true" className={cn("h-3 w-5 shrink-0 rounded-md", variant === "primary" || variant === "danger" ? "aurora-shimmer-on-action" : "aurora-shimmer")} />
      ) : Icon ? (
        <Icon className="h-4 w-4 shrink-0" />
      ) : null}
      {children}
    </button>
  )
}
