import type { On } from 'claude-code'
import { type Engine, expect, mock, test } from 'claude-code/testing'

const SUBMIT = { kind: 'submit', id: 'command-1', text: 'Use Postgres.' }
const GONE = 410
const SLOW_HOST = { timeoutMs: 20_000 }

function response(status: number, text = '') {
  return { status, ok: status >= 200 && status < 300, headers: {}, text }
}

/**
 * Stands in for the helper and the prompt box. Each request for a command is answered with the
 * next of `commands`; once they run out the loop is told a newer one took over, which ends it.
 */
function fakeHost(
  on: On,
  commands: unknown[],
  options: { draft?: string; drop?: string; isMidTurn?: true } = {},
) {
  const host = {
    reports: [] as { path: string; body: Record<string, unknown> }[],
    submitted: [] as { text: string; asUser?: true }[],
    box: options.draft ?? '',
    clock: mock.clock(on),
  }

  mock.env(on, { HOME: '/Users/me' })
  on('session.start', ($, e) => ({ cwd: e.cwd }))
  on('session.id', () => ({ value: 'session-1' }))
  on('session.cwd', () => ({ value: '/project' }))
  on('session.messages', () => ({ value: [] }))
  on('command.register', ($, e) => ({ value: { command: e.name } }))
  on('http.fetch', ($, e) => {
    const path = e.url.replace('http://phoneio/', '')
    if (path.startsWith('claude/sessions/')) {
      const command = commands.shift()
      return { value: command === undefined ? response(GONE) : response(200, JSON.stringify(command)) }
    }
    host.reports.push({ path, body: JSON.parse(String(e.init?.body)) })
    if (path === 'presence') return { value: response(200, JSON.stringify({ message: 'From the helper.' })) }
    return { value: response(204) }
  })
  on('prompt.read', () => ({ value: { text: host.box, cursor: host.box.length } }))
  on('prompt.submit', ($, e) => {
    if (options.drop !== undefined) return { drop: options.drop }
    if (options.isMidTurn) return new Promise(() => {})
    host.submitted.push({ text: e.text, asUser: e.origin.kind === 'plugin' ? e.origin.asUser : undefined })
    host.box = ''
    return { text: e.text }
  })
  on('prompt.fill', ($, e) => {
    host.box = e.text
    return { isFilled: true, text: host.box, cursor: host.box.length }
  })

  return host
}

/** Starts the session and lets its command loop run until the helper ends it. */
async function startSession($: Engine, host: ReturnType<typeof fakeHost>) {
  await $.session.start({ cwd: '/project', surface: 'terminal', isInteractive: true })
  await host.clock.settle()
}

function runCallMe($: Engine, args: string) {
  return $.command.run({
    command: 'call-me',
    args,
    origin: { kind: 'composer' },
    presentation: { isFullscreen: false, columns: 120 },
  })
}

function outcome(host: ReturnType<typeof fakeHost>) {
  return host.reports.find((report) => report.path === 'claude/commands/command-1/outcome')?.body
}

test('submits the instruction as the person and puts back a half-typed draft', SLOW_HOST, async ($, on) => {
  const host = fakeHost(on, [SUBMIT], { draft: 'half-typed' })

  await startSession($, host)

  expect(host.submitted).toEqual([{ text: 'Use Postgres.', asUser: true }])
  expect(outcome(host)).toEqual({ isDelivered: true })
  expect(host.box).toBe('half-typed')
})

test('tells the helper why the session dropped the instruction', SLOW_HOST, async ($, on) => {
  const host = fakeHost(on, [SUBMIT], { drop: 'a Stop stands' })

  await startSession($, host)

  expect(outcome(host)).toEqual({ isDelivered: false, reason: 'a Stop stands' })
})

test('tells the helper a prompt was taken once the session queues it behind a running turn', SLOW_HOST, async ($, on) => {
  const host = fakeHost(on, [SUBMIT], { isMidTurn: true })
  on('session.state', ($, e) => e)

  await $.session.state({ status: 'busy' })
  await startSession($, host)

  expect(outcome(host)).toEqual({ isDelivered: true })
})

test('reports a prompt the person typed, and not the one it submitted itself', SLOW_HOST, async ($, on) => {
  const host = fakeHost(on, [SUBMIT])
  const prompts = () => host.reports.filter((report) => report.body.type === 'promptSubmitted')

  await startSession($, host)
  expect(prompts()).toEqual([])

  await $.prompt.submit({ text: 'Typed at the keyboard.', wait: false, origin: { kind: 'composer' } })
  await host.clock.settle()
  expect(prompts().map((report) => report.body.isFromPerson)).toEqual([true])
})

test('tells the helper the person is leaving on /call-me, and that they are back on /call-me off', SLOW_HOST, async ($, on) => {
  const host = fakeHost(on, [])
  await startSession($, host)

  const leaving = await runCallMe($, '')
  await runCallMe($, ' Off ')

  expect(leaving.text).toBe('From the helper.')
  expect(host.reports.filter((report) => report.path === 'presence').map((report) => report.body)).toEqual([
    { isLeaving: true },
    { isLeaving: false },
  ])
})

test('answers a multiple-choice question from the phone while it is still open at the Mac', SLOW_HOST, async ($, on) => {
  const question = 'Which database should the sessions table use?'
  const options = [
    { label: 'Postgres', description: 'Already deployed.' },
    { label: 'SQLite', description: 'A single file.' },
  ]
  const questions = [{ header: 'Database', question, options, multiSelect: false }]
  const answers = { [question]: 'Postgres' }
  const commands: unknown[] = []
  const host = fakeHost(on, commands)
  on('tool.call', () => new Promise<never>(() => {}))
  await startSession($, host)

  const asked = $.tool.call({ tool: 'AskUserQuestion', tool_use_id: 'ask-1', questions })
  commands.push({ kind: 'answer', id: 'command-1', ask: 'ask-1', answers })
  await startSession($, host)

  expect((await asked).result).toEqual({ questions, answers })
  expect(outcome(host)).toEqual({ isDelivered: true })
  expect(host.reports.map((report) => report.body.type).filter((type) => type?.toString().startsWith('question'))).toEqual([
    'questionAsked',
    'questionSettled',
  ])
})
