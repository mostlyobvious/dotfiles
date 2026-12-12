export const meta = {
  name: 'review-fix',
  description: 'Fix picked review findings in order, each verified and committed on its own',
  whenToUse: 'Step 3 of the review-pipeline skill; args: { findings, note }',
  phases: [{ title: 'Fix', detail: 'one agent works through the findings in order' }],
}

const OUTCOME = {
  type: 'object',
  properties: {
    id: { type: 'string' },
    status: { type: 'string', enum: ['committed', 'no_change_needed', 'blocked'] },
    commit: { type: 'string', description: 'Hash and subject of the commit, when committed' },
    checks: { type: 'string', description: 'Commands run to verify, with their result' },
    reason: { type: 'string', description: 'Why no commit was made, when not committed' },
  },
  required: ['id', 'status', 'checks'],
}

const findings = args?.findings ?? []
const note = args?.note ? `\nThe user added: ${args.note}\n` : ''

const result = await agent(
  `Fix these review findings in the current checkout, one at a time, in the order given:\n\n` +
  `${JSON.stringify(findings, null, 2)}\n${note}\n` +
  `For each finding:\n` +
  `1. Confirm the problem still exists; an earlier fix may have resolved it. ` +
  `If it does not, report no_change_needed.\n` +
  `2. Make the smallest change that resolves it, with a test when it changes behaviour.\n` +
  `3. Run the repository's formatter, the tests covering the change, and mutation testing ` +
  `when the project uses it. Report each command and its result.\n` +
  `4. Commit with the commit skill, one commit per finding. Stage only files this fix changed; ` +
  `leave other uncommitted changes untouched. Do not push.\n` +
  `When a fix needs a decision the finding does not settle, or checks fail after a reasonable ` +
  `attempt, revert that finding's edits, report it blocked with the reason, and go on to the next.\n` +
  `Start services once when the checks need them, and stop them after the last finding.\n` +
  `Return one outcome per finding, in order.`,
  {
    label: 'fix',
    phase: 'Fix',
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
