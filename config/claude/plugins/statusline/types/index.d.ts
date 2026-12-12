export type Snapshot = {
  model: string
  ctxPercent: number | null
  quotaPercent: number | null
  quotaResetsAt: number | null
  location: string
  branch: string
  ahead: number
  behind: number
  coldTokens: number | null
}

declare module 'claude-code' {
  interface PluginState {
    statusline: {
      snapshot: Snapshot | null
      effort: string
      now: number
    }
  }
}
