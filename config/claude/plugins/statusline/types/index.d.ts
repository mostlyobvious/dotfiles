export type Snapshot = {
  model: string
  effort: string
  ctxPercent: number | null
  quotaPercent: number | null
  quotaResetsAt: number | null
  location: string
  branch: string
  ahead: number
  behind: number
  linesAdded: number
  linesRemoved: number
  coldTokens: number | null
}

declare module 'claude-code' {
  interface PluginState {
    statusline: {
      snapshot: Snapshot | null
      now: number
    }
  }
}
