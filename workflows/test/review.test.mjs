import assert from 'node:assert/strict'
import { existsSync, readFileSync } from 'node:fs'
import test from 'node:test'

const AsyncFunction = (async () => {}).constructor

function workflow(name, args, agent) {
  const source = readFileSync(new URL(`../review-${name}.js`, import.meta.url), 'utf8')
  const run = new AsyncFunction('args', 'agent', 'pipeline', 'log', source.replace('export const meta', 'const meta'))
  const pipeline = (reviews, find, check) => Promise.all(reviews.map(async r => check(await find(r), r)))
  return run(args, agent, pipeline, () => {})
}

test('a whole-project review needs no branch history, even when checking findings', async () => {
  const args = { reviews: ['design'], local: true, scope: 'the whole project' }
  const phases = []
  const result = await workflow('find', args, (prompt, { schema, phase }) => {
    phases.push(phase)
    assert.match(prompt, /the whole project/)
    assert.doesNotMatch(prompt, /git show|pre_existing|base version|target branch/)
    const finding = schema.properties.findings.items
    assert.equal(finding.properties.origin, undefined)
    assert.ok(!finding.required.includes('origin'))
    return { findings: [{ severity: 'high' }] }
  })
  assert.deepEqual(phases, ['Review', 'Check'])
  assert.equal(result.findings[0].review, 'design')
})

test('the branch round checks code and tests against the target and retains earlier problems as follow-ups', async () => {
  const args = { reviews: ['correctness', 'tests'], base: 'origin/main', scope: 'billing', intent: 'Allow refunds' }
  const result = await workflow('find', args, (prompt, { label, schema }) => {
    assert.match(prompt, /origin\/main, limited to billing/)
    assert.match(prompt, /Allow refunds/)
    assert.ok(schema.properties.findings.items.required.includes('origin'))
    const origin = label.endsWith(':correctness') ? 'introduced' : 'pre_existing'
    return { findings: [{ severity: 'high', origin }] }
  })
  assert.deepEqual(result.findings.map(f => [f.review, f.origin]), [
    ['correctness', 'introduced'], ['tests', 'pre_existing'],
  ])
})

test('a problem fixed on the target after the branch forked still counts as pre-existing', async () => {
  const origins = []
  await workflow('find', { reviews: ['correctness'], base: 'origin/main' }, prompt => {
    origins.push(prompt.match(/git merge-base origin\/main HEAD/)?.[0])
    return { findings: [{ severity: 'high', origin: 'pre_existing' }] }
  })
  assert.deepEqual(origins, ['git merge-base origin/main HEAD', 'git merge-base origin/main HEAD'])
})

test('reviewers and checkers can quote rules of any length verbatim', async () => {
  await workflow('find', { reviews: ['correctness'], local: true, scope: 'billing' }, (_, { schema }) => {
    const rule = schema.properties.findings.items.properties.rule
    assert.equal(rule.maxLength, undefined)
    return { findings: [{ severity: 'medium' }] }
  })
})

test('a missing correctness review leaves the test findings available', async () => {
  const args = { reviews: ['correctness', 'tests'], local: true, scope: 'billing' }
  const result = await workflow('find', args, (_, { label }) => {
    if (label === 'review:correctness') return null
    return { findings: [{ severity: 'high', title: 'Refund amount hidden in setup' }] }
  })
  assert.deepEqual(result.failed, ['correctness'])
  assert.deepEqual(result.findings.map(f => f.title), ['Refund amount hidden in setup'])
})

test('each review reads a skill this repository provides', async () => {
  const skills = []
  const args = { reviews: ['design', 'correctness', 'tests'], local: true, scope: 'billing' }
  await workflow('find', args, prompt => {
    skills.push(prompt.match(/~\/\.claude\/(skills\/\S+\/SKILL\.md)/)[1])
    return { findings: [] }
  })
  assert.equal(skills.length, 3)
  assert.deepEqual(skills.filter(path => !existsSync(new URL(`../../${path}`, import.meta.url))), [])
})

test('a path filter alone cannot turn a branch review into a local review', async () => {
  await assert.rejects(workflow('find', { reviews: ['correctness'], scope: 'billing' }), /requires a base/)
})

for (const { name, local, status } of [
  { name: 'a local fix mixed with existing edits can stay uncommitted', local: true, status: 'uncommitted' },
  { name: 'a branch fix must not report an uncommitted outcome', local: false, status: 'committed' },
]) {
  test(name, async () => {
    const findings = [{ id: 'F1', title: 'Handle partial refunds' }]
    const result = await workflow('fix', { findings, local }, (_, { schema }) => {
      const statuses = schema.properties.outcomes.items.properties.status.enum
      assert.equal(statuses.includes('uncommitted'), status === 'uncommitted')
      return { outcomes: [{ id: 'F1', status, checks: 'passed' }] }
    })
    assert.equal(result.outcomes[0].status, status)
  })
}
