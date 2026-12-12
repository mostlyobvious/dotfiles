export const meta = {
  name: 'review-fix',
  description: 'Fix picked review findings one at a time, each verified and committed on its own',
  whenToUse: 'Step 3 of the review-pipeline skill; args: { findings, note }',
  phases: [{ title: 'Fix', detail: 'one agent per finding, in order' }],
}

const OUTCOME = {
  type: 'object',
  properties: {
    status: { type: 'string', enum: ['committed', 'no_change_needed', 'blocked'] },
    commit: { type: 'string', description: 'Hash and subject of the commit, when committed' },
    checks: { type: 'string', description: 'Commands run to verify, with their result' },
    reason: { type: 'string', description: 'Why no commit was made, when not committed' },
  },
  required: ['status', 'checks'],
}

const findings = args?.findings ?? []
const note = args?.note ? `\nThe user added: ${args.note}\n` : ''
const outcomes = []

for (const finding of findings) {
  const outcome = await agent(
    `Fix this review finding in the current checkout, and only this one:\n\n` +
    `${JSON.stringify(finding, null, 2)}\n${note}\n` +
    `1. Confirm the problem still exists; earlier fixes in this run may have resolved it. ` +
    `If it does not, report no_change_needed.\n` +
    `2. Make the smallest change that resolves it, with a test when it changes behaviour.\n` +
    `3. Run the repository's formatter, the tests covering the change, and mutation testing ` +
    `when the project uses it. Report each command and its result.\n` +
    `4. Commit with the commit skill. Stage only files this fix changed; leave other ` +
    `uncommitted changes untouched. Do not push.\n` +
    `When the fix needs a decision the finding does not settle, or checks fail after ` +
    `a reasonable attempt, revert your edits and report blocked with the reason.`,
    { label: `fix:${finding.id}`, phase: 'Fix', schema: OUTCOME },
  )
  outcomes.push({ id: finding.id, title: finding.title, ...(outcome ?? { status: 'blocked', checks: '', reason: 'the fix agent returned nothing' }) })
  log(`${finding.id} ${outcomes.at(-1).status}: ${finding.title}`)
}

return { outcomes }
