import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register, RenderInput } from 'claude-code'

import type { Snapshot } from '../types'

// Claude Code's statusLine command saves its stdin JSON here, keyed by session id.
const SESSION_FILE = 'cat "${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline/$1.json"'
const REFRESH_MS = 5_000
// dimColor overrides color, so faint hues need hex values that read on both
// light and dark backgrounds.
const FAINT_GREEN = '#6f8a6a'
const FAINT_RED = '#9a5a72'
const HIDDEN_HINTS =['(shift+tab to cycle)', 'esc to interrupt']

const snapshot = atom({ plugin: 'statusline', key: 'snapshot' } as const, null)
const now = atom({ plugin: 'statusline', key: 'now' } as const, 0)

async function run($: EngineInterface, argv: string[]): Promise<string | null> {
  try {
    const ran = await $.process.run(argv)
    return ran.exitCode === 0 ? ran.stdout.trim() : null
  } catch {
    return null
  }
}

async function git($: EngineInterface, cwd: string, ...args: string[]) {
  return run($, ['git', '-C', cwd, '--no-optional-locks', ...args])
}

async function refresh($: EngineInterface) {
  const id = await $.session.id()
  const text = await run($, ['sh', '-c', SESSION_FILE, 'sh', id])
  if (text === null) return
  const data = JSON.parse(text)
  const cwd: string = data.workspace?.current_dir ?? data.cwd

  let location = ''
  let branch = ''
  let ahead = 0
  let behind = 0
  const commonDir = await git($, cwd, 'rev-parse', '--path-format=absolute', '--git-common-dir')
  if (commonDir !== null) {
    location = commonDir.split('/').slice(-2, -1)[0] ?? ''
    branch =
      (await git($, cwd, 'symbolic-ref', '--short', 'HEAD')) ??
      (await git($, cwd, 'describe', '--tags', '--exact-match', 'HEAD')) ??
      `@${(await git($, cwd, 'rev-parse', '--short', 'HEAD')) ?? ''}`
    const worktree: string | undefined = data.workspace?.git_worktree ?? data.worktree?.name
    if (worktree && worktree !== branch) location = `${location}/${worktree}`
    const counts = await git($, cwd, 'rev-list', '--count', '--left-right', '@{upstream}...@')
    if (counts !== null) {
      const [left = '0', right = '0'] = counts.split('\t')
      behind = Number(left)
      ahead = Number(right)
    }
  }

  const cache = data.prompt_cache
  const next: Snapshot = {
    model: String(data.model?.display_name ?? '').toLowerCase(),
    effort: String(data.effort?.level ?? '').toLowerCase(),
    ctxPercent: data.context_window?.used_percentage ?? null,
    quotaPercent: data.rate_limits?.five_hour?.used_percentage ?? null,
    quotaResetsAt: data.rate_limits?.five_hour?.resets_at ?? null,
    location,
    branch,
    ahead,
    behind,
    linesAdded: data.cost?.total_lines_added ?? 0,
    linesRemoved: data.cost?.total_lines_removed ?? 0,
    coldTokens: cache?.warm === false ? (cache.recache_tokens_if_cold ?? null) : null,
  }
  await update($, snapshot, () => next)
}

// Dim below 50%, yellow from 50%, red from 80%.
function usageColor(percent: number) {
  return percent >= 80 ? { color: 'red' } : percent >= 50 ? { color: 'yellow' } : { dimColor: true }
}

function resetIn(seconds: number) {
  const mins = Math.floor(seconds / 60)
  return mins >= 60 ? `${Math.floor(mins / 60)}h ${mins % 60}m` : `${mins}m`
}

// The engine's hint without its key reminders: what stays is live state, such
// as a running background shell.
function restOfHint(hint: string) {
  return hint
    .split(/\r?\n/)
    .join(' · ')
    .split('·')
    .map(part => part.trim())
    .filter(part => /[\p{L}\p{N}]/u.test(part) && !HIDDEN_HINTS.includes(part))
    .join(' · ')
}

async function draw($: EngineInterface, e: RenderInput<'PromptHint'>) {
  const { Text } = $.ui.resolve(e)
  const s: Snapshot | null = await read($, snapshot)
  const nowSeconds = Math.floor((await read($, now)) / 1000)
  const rest = restOfHint(e.props.hint)

  const items = []
  if (s !== null) {
    if (s.model) items.push(<Text dimColor>{s.model}</Text>)
    if (s.effort) items.push(<Text dimColor>{s.effort}</Text>)
    if (s.ctxPercent !== null) {
      const pct = Math.round(s.ctxPercent)
      items.push(
        <Text>
          <Text dimColor>ctx </Text>
          <Text {...usageColor(pct)}>{`${pct}%`}</Text>
        </Text>,
      )
    }
    const quota = s.quotaPercent === null ? 0 : Math.round(s.quotaPercent)
    if (quota >= 50) {
      const reset = s.quotaResetsAt !== null && s.quotaResetsAt > nowSeconds ? `${resetIn(s.quotaResetsAt - nowSeconds)} ` : ''
      items.push(
        <Text>
          <Text dimColor>{reset}</Text>
          <Text {...usageColor(quota)}>{`${quota}%`}</Text>
        </Text>,
      )
    }
    if (s.location) {
      const arrows = [s.ahead > 0 ? `↑${s.ahead}` : '', s.behind > 0 ? `↓${s.behind}` : ''].filter(Boolean).join(' ')
      items.push(
        <Text>
          <Text dimColor>{`${s.location} ${s.branch}`}</Text>
          {arrows && <Text>{` ${arrows}`}</Text>}
        </Text>,
      )
    }
    items.push(
      <Text>
        <Text color={FAINT_GREEN}>{`+${s.linesAdded}`}</Text>{' '}
        <Text color={FAINT_RED}>{`-${s.linesRemoved}`}</Text>
      </Text>,
    )
    if (s.coldTokens !== null && s.coldTokens >= 100_000) {
      items.push(<Text color="yellow">{`cold ${Math.floor(s.coldTokens / 1000)}k`}</Text>)
    }
  }
  if (rest) items.push(<Text dimColor>{rest}</Text>)

  return (
    <Text wrap="truncate">
      {items.map((item, i) => (
        <Text key={String(i)}>
          {i > 0 && <Text dimColor> · </Text>}
          {item}
        </Text>
      ))}
    </Text>
  )
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const started = await next(e)
    const tick = async () => {
      await refresh($).catch(() => {})
      await update($, now, () => Date.now())
    }
    await tick()
    $.clock.every(REFRESH_MS, () => void tick())
    return started
  })

  on('ui.render', { component: 'PromptHint' }, async ($, e) => draw($, e))
}
