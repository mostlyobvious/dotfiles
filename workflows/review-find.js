export const meta = {
  name: 'review-find',
  description: 'Run the named code reviews in scope, then keep only findings backed by evidence',
  whenToUse: 'Rounds of the review-rounds skill: local mode requires local: true and scope, branch mode requires base; args: { reviews: ["design"] or ["correctness", "tests"], local, base, scope, intent, effort }',
  phases: [
    { title: 'Review', detail: 'one agent per review skill' },
    { title: 'Check', detail: 'one skeptic per review drops unbacked findings' },
  ],
}

const REVIEWS = [
  { key: 'design', skill: 'codebase-design', focus: 'the Architecture and domain review section, including its linked domain-modeling skill' },
  { key: 'correctness', skill: 'review-correctness', focus: 'correctness, consistency and needless additions', effort: 'high' },
  { key: 'tests', skill: 'test-design', focus: 'design of the tests in scope' },
].filter(review => (args?.reviews ?? []).includes(review.key))

if (REVIEWS.length === 0) throw new Error('args.reviews names none of: design, correctness, tests')

const local = args.local === true
const base = local ? null : args.base
if (local && !args.scope) throw new Error('local mode requires a scope')
if (!local && !base) throw new Error('branch mode requires a base')

const FINDING = {
  type: 'object',
  properties: {
    severity: { type: 'string', enum: ['high', 'medium', 'low'] },
    file: { type: 'string' },
    line: { type: 'integer' },
    title: { type: 'string', maxLength: 60, description: 'Plain-language label' },
    problem: { type: 'string', maxLength: 280, description: 'One sentence: what breaks or costs, under which condition' },
    failure_scenario: { type: 'string', maxLength: 200, description: 'For a bug, one sentence: concrete input or state → wrong output, error, or crash' },
    expected: { type: 'string', maxLength: 120, description: 'For a bug: what the same input or state produces once fixed' },
    rule: { type: 'string', description: 'For a rule break: the instruction-file rule, quoted word for word' },
    fix: { type: 'string', maxLength: 160, description: 'One sentence: the smallest change that resolves it' },
    evidence: { type: 'string', maxLength: 300, description: 'The command, test, or file:line that shows the problem; name it, do not narrate it' },
  },
  required: ['severity', 'file', 'title', 'problem', 'fix', 'evidence'],
}
if (base) {
  FINDING.properties.origin = { type: 'string', enum: ['introduced', 'pre_existing'] }
  FINDING.required.push('origin')
}

const FINDINGS = {
  type: 'object',
  properties: { findings: { type: 'array', items: FINDING } },
  required: ['findings'],
}

const scope = base
  ? `the changes on the current branch against ${base}` + (args.scope ? `, limited to ${args.scope}` : '')
  : `the current workspace: ${args.scope}`
const classify = base
  ? `Mark each finding introduced when the branch adds or worsens it, pre_existing when \`git show $(git merge-base ${base} HEAD):<file>\` already has it. `
  : 'Review the current files directly, including untracked files in scope. '

const intent = base && args.intent
  ? `\n\nThe merge request description states the author's intent:\n\n${args.intent}\n\n` +
    `Keep a finding that contradicts a decision this description states only when it names what that decision breaks.`
  : ''

const limits = ` Skip mutation testing, the full test suite and CI logs; the pipeline runs them once at the end. ` +
  `Run project commands through \`devenv shell --\` when the repository has devenv.nix. ` +
  `Leave tracked and untracked files and the index untouched; leave tool caches such as mutants/ in place. ` +
  `A report with a field over its maxLength is rejected, so aim a fifth under each field's maxLength.`

const results = await pipeline(
  REVIEWS,
  review => agent(
    `Read ~/.claude/skills/${review.skill}/SKILL.md and follow it yourself, without the Skill tool, to review ${scope}, ` +
    `focusing on ${review.focus}.` + limits + ` Return every finding the skill reports, ` +
    `each with the file:line or command output that shows it; write and run no probe scripts, a checker replays each finding next. ` +
    classify + `Give every bug a failure_scenario and its expected result, and every instruction-file break its quoted rule.` +
    intent,
    { label: `review:${review.key}`, phase: 'Review', schema: FINDINGS, effort: args?.effort ?? review.effort },
  ),
  (found, review) => !found?.findings.length ? found : agent(
    `You are checking review findings for ${scope}. For each finding below, run the check ` +
    `that would confirm or refute it (read the code, run the test, run the command). ` +
    `Keep a finding only when your check confirms it; rewrite its evidence to name that check. ` +
    `For a bug, the check replays its failure_scenario; drop a bug without one. ` +
    `For a rule break, confirm the quoted rule appears in the instruction file. ` +
    (base ? `Correct origin by comparing with the file at \`git merge-base ${base} HEAD\`. ` : '') +
    `Drop findings that are style preference without a named cost.` + limits +
    intent + `\n\n` +
    JSON.stringify(found.findings, null, 2),
    { label: `check:${review.key}`, phase: 'Check', schema: FINDINGS, effort: args?.effort },
  ),
)

const order = { high: 0, medium: 1, low: 2 }
const findings = results
  .flatMap((result, index) => (result?.findings ?? []).map(finding => ({ ...finding, review: REVIEWS[index].key })))
  .sort((a, b) => order[a.severity] - order[b.severity])
  .map((finding, index) => ({ id: `F${index + 1}`, ...finding }))

const failed = REVIEWS.filter((_, index) => !results[index]).map(review => review.key)
if (failed.length) log(`No result from: ${failed.join(', ')}`)

return { findings, failed }
