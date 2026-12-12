import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register, RenderInput } from 'claude-code'

import type { Snapshot } from '../types'

const REFRESH_MS = 5_000
const HIDDEN_HINTS = ['(shift+tab to cycle)', 'esc to interrupt']

const snapshot = atom({ plugin: 'statusline', key: 'snapshot' } as const, null)
const effort = atom({ plugin: 'statusline', key: 'effort' } as const, '')
const now = atom({ plugin: 'statusline', key: 'now' } as const, 0)

async function git($: EngineInterface, cwd: string, ...args: string[]): Promise<string | null> {
  try {
    const ran = await $.process.run(['git', '-C', cwd, '--no-optional-locks', ...args])
    return ran.exitCode === 0 ? ran.stdout.trim() : null
  } catch {
    return null
  }
}

const basename = (path: string) => path.split('/').filter(Boolean).pop() ?? ''

// `claude-opus-5-5` as `opus 5.5`; a name that is not a Claude model id stays as it is.
function modelName(id: string) {
  const match = id.match(/^claude-([a-z]+)-(\d+)(?:-(\d+))?/i)
  if (match === null) return id.toLowerCase()
  const [, family = '', major = '', minor] = match
  return `${family.toLowerCase()} ${major}${minor === undefined ? '' : `.${minor}`}`
}

async function refresh($: EngineInterface) {
  const [model, cwd, usage] = await Promise.all([$.session.model(), $.session.cwd(), $.session.usage()])

  let location = ''
  let branch = ''
  let ahead = 0
  let behind = 0
  const dirs = await git($, cwd, 'rev-parse', '--path-format=absolute', '--git-common-dir', '--git-dir', '--show-toplevel')
  if (dirs !== null) {
    const [commonDir = '', gitDir = '', topLevel = ''] = dirs.split('\n')
    location = basename(commonDir.replace(/\/\.git$/, ''))
    branch =
      (await git($, cwd, 'symbolic-ref', '--short', 'HEAD')) ??
      (await git($, cwd, 'describe', '--tags', '--exact-match', 'HEAD')) ??
      `@${(await git($, cwd, 'rev-parse', '--short', 'HEAD')) ?? ''}`
    const worktree = gitDir !== commonDir ? basename(topLevel) : ''
    if (worktree && worktree !== branch) location = `${location}/${worktree}`
    const counts = await git($, cwd, 'rev-list', '--count', '--left-right', '@{upstream}...@')
    if (counts !== null) {
      const [left = '0', right = '0'] = counts.split('\t')
      behind = Number(left)
      ahead = Number(right)
    }
  }

  const quota = usage.rateLimits.find(limit => limit.kind === 'five_hour')
  const cache = usage.promptCache
  const next: Snapshot = {
    model: modelName(model),
    ctxPercent: usage.context.percent ?? null,
    quotaPercent: quota?.percentUsed ?? null,
    quotaResetsAt: quota?.resetsAt === undefined ? null : Math.floor(Date.parse(quota.resetsAt) / 1000),
    location,
    branch,
    ahead,
    behind,
    coldTokens: cache !== undefined && !cache.isWarm ? (cache.recacheTokens ?? null) : null,
  }
  await update($, snapshot, () => next)
}

// Dim below 50%, yellow from 50%, red from 80%.
function usageColor(percent: number) {
  return percent >= 80 ? 'error' : percent >= 50 ? 'warning' : 'inactive'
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
  const level: string = await read($, effort)
  const nowSeconds = Math.floor((await read($, now)) / 1000)
  const rest = restOfHint(e.props.hint)

  const items = []
  if (s !== null) {
    if (s.model) items.push(<Text color="inactive">{s.model}</Text>)
    if (level) items.push(<Text color="inactive">{level}</Text>)
    if (s.ctxPercent !== null) {
      const pct = Math.round(s.ctxPercent)
      items.push(
        <Text>
          <Text color="inactive">ctx </Text>
          <Text color={usageColor(pct)}>{`${pct}%`}</Text>
        </Text>,
      )
    }
    // Usage refreshes only after a response; past its reset time the
    // percentage belongs to a window that has already started over.
    const isExpired = s.quotaResetsAt !== null && s.quotaResetsAt <= nowSeconds
    const quota = s.quotaPercent === null || isExpired ? 0 : Math.round(s.quotaPercent)
    if (quota >= 50) {
      const reset = s.quotaResetsAt !== null ? `${resetIn(s.quotaResetsAt - nowSeconds)} ` : ''
      items.push(
        <Text>
          <Text color="inactive">{reset}</Text>
          <Text color={usageColor(quota)}>{`${quota}%`}</Text>
        </Text>,
      )
    }
    if (s.location) {
      const arrows = [s.ahead > 0 ? `↑${s.ahead}` : '', s.behind > 0 ? `↓${s.behind}` : ''].filter(Boolean).join(' ')
      items.push(
        <Text>
          <Text color="inactive">{`${s.location} ${s.branch}`}</Text>
          {arrows && <Text>{` ${arrows}`}</Text>}
        </Text>,
      )
    }
    if (s.coldTokens !== null && s.coldTokens >= 100_000) {
      items.push(<Text color="warning">{`cold ${Math.floor(s.coldTokens / 1000)}k`}</Text>)
    }
  }
  if (rest) items.push(<Text color="inactive">{rest}</Text>)

  return (
    <Text wrap="truncate">
      {items.map((item, i) => (
        <Text key={String(i)}>
          {i > 0 && <Text color="inactive"> · </Text>}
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

  // Each request of the main thread carries its effort level; subagents' are their own.
  on('turn.step', async function* ($, e, next) {
    if (e.agentId === undefined && typeof e.effort === 'string') {
      const level = e.effort
      await update($, effort, () => level)
    }
    return yield* next(e)
  })

  on('ui.render', { component: 'PromptHint' }, async ($, e) => draw($, e))
}
