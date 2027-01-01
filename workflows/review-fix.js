export const meta = {
  name: 'review-fix',
  description: 'Fix picked review findings in order, verifying each fix separately',
  whenToUse: 'Selected fixes of the review-rounds skill, with local: true in local mode; args: { findings, note, effort, local }',
  phases: [{ title: 'Fix', detail: 'one agent works through the findings in order' }],
}

const local = args?.local === true
const OUTCOME = {
  type: 'object',
  properties: {
    id: { type: 'string' },
    status: { type: 'string', enum: ['committed', 'no_change_needed', 'blocked', ...(local ? ['uncommitted'] : [])] },
    commit: { type: 'string', description: 'Hash and subject of the commit, when committed' },
    checks: { type: 'string', description: 'Commands run to verify, with their result' },
    reason: { type: 'string', description: 'Why no commit was made, when not committed' },
  },
  required: ['id', 'status', 'checks'],
}

const findings = args?.findings ?? []
const note = args?.note ? `\nThe user added: ${args.note}\n` : ''

const preserve = local
  ? `Before editing, identify staged, unstaged and untracked work. Preserve it and the index entries for unrelated changes. ` +
    `Commit only the fix's own changes, isolating hunks even within a shared file. If you cannot isolate a verified fix, ` +
    `leave it uncommitted, report uncommitted with the reason, and keep it out of later commits.\n`
  : ''

const result = await agent(
  `Fix these review findings in the checkout selected under the worktree rules, one at a time, in the order given:\n\n` +
  `${JSON.stringify(findings, null, 2)}\n${note}\n` +
  preserve + `For each finding:\n` +
  `1. Confirm the problem still exists; an earlier fix may have resolved it. ` +
  `If it does not, report no_change_needed.\n` +
  `2. Make the smallest change that resolves it, with a test when it changes behaviour.\n` +
  `3. Run the repository's formatter and the tests covering the change. ` +
  `Report each command and its result.\n` +
  `4. Commit with the commit skill, one isolated commit per finding${local ? ' when possible' : ''}. ` +
  `Stage only the fix and leave other changes untouched. Do not push.\n` +
  `When a fix needs a decision the finding does not settle, or checks fail after a reasonable ` +
  `attempt, revert only that finding's edits, report it blocked with the reason, and go on to the next.\n` +
  `Return one outcome per finding, in order.`,
  {
    label: 'fix',
    phase: 'Fix',
    effort: args?.effort,
    schema: { type: 'object', properties: { outcomes: { type: 'array', items: OUTCOME } }, required: ['outcomes'] },
  },
)

const byId = new Map((result?.outcomes ?? []).map(o => [o.id, o]))
const outcomes = findings.map(f => ({
  title: f.title,
  ...(byId.get(f.id) ?? { status: 'blocked', checks: '', reason: 'the fix agent reported no outcome' }),
  id: f.id,
}))
for (const o of outcomes) log(`${o.id} ${o.status}: ${o.title}`)

return { outcomes }
