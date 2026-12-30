/**
 * useAdminStrategies — TanStack Query + Firestore hooks for admin_strategies collection.
 *
 * Admin strategies have the same field shape as users/{uid}/strategies docs
 * so the Flutter app can deep-copy them verbatim into a user's subcollection.
 */

import {
  collection, query, orderBy, limit, onSnapshot,
  addDoc, deleteDoc, doc, increment,
  setDoc, serverTimestamp, type QuerySnapshot, type DocumentData,
} from 'firebase/firestore'
import { useMutation } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { db } from '@/lib/firebase'

// ── Types ─────────────────────────────────────────────────────────────────────

export interface AdminStrategy {
  id:            string
  name:          string
  source:        'admin'
  strategy_type: 'options' | 'stocks'
  status:        'live' | 'active' | 'watching' | 'closed'
  is_published:  boolean
  copy_count:    number
  created_at?:   unknown
  updated_at?:   unknown
  // step 1 — setup
  market?:         string
  underlying?:     string
  stock_name?:     string
  expiry?:         string
  strategy_style?: string
  timeframe?:      string
  product_type?:   string
  opt_underlying_type?: string
  // step 2 — conditions
  entry_conditions?:  Record<string, unknown>[]
  exit_conditions?:   Record<string, unknown>[]
  filter_conditions?: Record<string, unknown>[]
  // step 3 — legs / sizing
  legs?:            Record<string, unknown>[]
  order_type?:      string
  position_sizing?: string
  lots?:            number
  shares?:          number
  capital_pct?:     number
  capital_amount?:  number
  // step 4 — risk
  sl_pct?:            number
  target_pct?:        number
  sl_mode?:           string
  tgt_mode?:          string
  trailing_sl?:       boolean
  trailing_sl_value?: number
  max_loss?:          number | null
  time_exit?:         string
  sqoff_behaviour?:   string
  move_sl_to_cost?:   boolean
  start_time?:        string
  end_time?:          string
  trading_days?:      string[]
  re_entry?:          boolean
  re_entry_mode?:     string
  re_entry_wait_min?: number
  paper_trade?:       boolean
  deploy_duration?:   string
  // metadata
  description?: string
  tags?:        string[]
  confidence?:  string
  plan_ids?:    string[]
  // mirrors algo_signals shape so the same card component works
  stock?:    { name?: string; symbol?: string; exchange?: string }
  trade?:    { action?: string; entry_price?: number; order_type?: string; product_type?: string }
  analysis?: { target?: number; stoploss?: number; duration?: string }
}

export type AdminStrategyFormValues = Omit<AdminStrategy, 'id' | 'created_at' | 'updated_at' | 'copy_count'>

// ── Real-time listener ────────────────────────────────────────────────────────

export function useAdminStrategiesLive(): {
  strategies: AdminStrategy[]
  loading:    boolean
  error:      string | null
} {
  const [strategies, setStrategies] = useState<AdminStrategy[]>([])
  const [loading,    setLoading]    = useState(true)
  const [error,      setError]      = useState<string | null>(null)

  useEffect(() => {
    const q = query(
      collection(db, 'admin_strategies'),
      orderBy('created_at', 'desc'),
      limit(100),
    )
    const unsub = onSnapshot(
      q,
      (snap: QuerySnapshot<DocumentData>) => {
        setStrategies(snap.docs.map(d => ({ id: d.id, ...d.data() } as AdminStrategy)))
        setLoading(false)
      },
      (err) => { setError(err.message); setLoading(false) },
    )
    return unsub
  }, [])

  return { strategies, loading, error }
}

// ── Mutations ─────────────────────────────────────────────────────────────────

export function useCreateAdminStrategy() {
  return useMutation({
    mutationFn: async (values: AdminStrategyFormValues) => {
      await addDoc(collection(db, 'admin_strategies'), {
        ...values,
        copy_count: 0,
        created_at: serverTimestamp(),
        updated_at: serverTimestamp(),
      })
    },
  })
}

export function useUpdateAdminStrategy() {
  return useMutation({
    mutationFn: async ({ id, values }: { id: string; values: Partial<AdminStrategy> }) => {
      const { id: _id, created_at: _ca, copy_count: _cc, ...rest } = values as AdminStrategy
      void _id; void _ca; void _cc
      // Strip undefined — Firestore rejects undefined values
      const clean = Object.fromEntries(
        Object.entries(rest).filter(([, v]) => v !== undefined)
      )
      await setDoc(doc(db, 'admin_strategies', id), {
        ...clean,
        updated_at: serverTimestamp(),
      }, { merge: true })
    },
  })
}

export function usePublishAdminStrategy() {
  return useMutation({
    mutationFn: async ({ id, publish }: { id: string; publish: boolean }) => {
      await setDoc(doc(db, 'admin_strategies', id), {
        is_published: publish,
        status:       publish ? 'live' : 'active',
        updated_at:   serverTimestamp(),
      }, { merge: true })
    },
  })
}

export function useDeleteAdminStrategy() {
  return useMutation({
    mutationFn: async (id: string) => {
      await deleteDoc(doc(db, 'admin_strategies', id))
    },
  })
}

export function useIncrementCopyCount() {
  return useMutation({
    mutationFn: async (id: string) => {
      await setDoc(doc(db, 'admin_strategies', id), {
        copy_count: increment(1),
      }, { merge: true })
    },
  })
}
