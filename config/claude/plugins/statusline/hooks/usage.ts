export function usageColor(percent: number) {
  return percent >= 80 ? 'error' : percent >= 50 ? 'warning' : undefined
}

export function quotaDisplay(used: number | null, resetAt: number | null | undefined, now: number) {
  if (used === null || (resetAt != null && resetAt <= now)) return
  const percent = Math.round(used)
  const color = usageColor(percent)
  if (!color) return
  let reset = ''
  if (resetAt != null) {
    const mins = Math.floor((resetAt - now) / 60)
    reset = mins >= 60 ? `${Math.floor(mins / 60)}h ${mins % 60}m ` : `${mins}m `
  }
  return { color, reset, label: `${percent}%` }
}
