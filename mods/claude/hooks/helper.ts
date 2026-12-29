import type { EngineInterface, HttpInit, HttpResponse } from 'claude-code'

const HELPER_URL = 'http://phoneio'
const SOCKET_IN_HOME = '.phoneio/helper.sock'
const JSON_HEADERS = { 'content-type': 'application/json' }

/** One question of a multiple-choice asking, as the helper takes it. */
export type AskedQuestion = {
  header: string
  question: string
  options: { label: string; description?: string }[]
  multiSelect: boolean
}

/** The answer to each question of an asking, by the question's text. */
export type AskAnswers = Record<string, string>

/** What this session tells the helper about itself. */
export type SessionReport =
  | { type: 'sessionStarted'; isFresh: boolean }
  | { type: 'stateChanged'; state: 'busy' | 'waiting' | 'idle' }
  | { type: 'turnCompleted'; turnID: string; turnEnd: string; answer: string }
  | { type: 'promptSubmitted'; isFromPerson: boolean; text: string }
  | { type: 'questionAsked'; askID: string; questions: AskedQuestion[] }
  | { type: 'questionSettled'; askID: string }
  | { type: 'stopped' }
  | { type: 'sessionEnded'; sessionID: string }

/** What the helper asks this session to do. */
export type HelperCommand =
  | { kind: 'submit'; id: string; text: string }
  | { kind: 'answer'; id: string; ask: string; answers: AskAnswers }
  | { kind: 'wait' }

/** How a request for the next command ended. */
export type CommandPoll =
  | { kind: 'command'; command: HelperCommand }
  | { kind: 'superseded' }
  | { kind: 'unreachable' }

const GONE = 410

/** Sends a request to the helper; `undefined` when it is not running. */
async function send(
  $: EngineInterface,
  path: string,
  init: HttpInit = {},
): Promise<HttpResponse | undefined> {
  const home = await $.env.get('HOME')
  if (home === undefined) return undefined
  const socketPath = `${home}/${SOCKET_IN_HOME}`
  try {
    return await $.http.fetch(`${HELPER_URL}/${path}`, { ...init, socketPath })
  } catch {
    return undefined
  }
}

function post($: EngineInterface, path: string, body: unknown) {
  return send($, path, { method: 'POST', headers: JSON_HEADERS, body: JSON.stringify(body) })
}

const HELPER_NOT_RUNNING = 'PhoneIO Helper isn’t running, so it can’t call you. Open it and try again.'

/**
 * Tells the helper the person is leaving the Mac, or is back.
 * Resolves to the helper's answer, worded for the person.
 */
export async function declareLeaving($: EngineInterface, isLeaving: boolean): Promise<string> {
  const response = await send($, 'presence', {
    method: 'PUT',
    headers: JSON_HEADERS,
    body: JSON.stringify({ isLeaving }),
  })
  if (response === undefined || !response.ok) return HELPER_NOT_RUNNING
  return (JSON.parse(response.text) as { message: string }).message
}

/** Reports an event of this session, under its current id unless the report names one. */
export async function report($: EngineInterface, event: SessionReport): Promise<void> {
  const [sessionID, workingDirectory] = await Promise.all([$.session.id(), $.session.cwd()])
  await post($, 'claude/events', { sessionID, workingDirectory, ...event })
}

/** Asks for this session's next command, which the helper may hold open for minutes. */
export async function nextCommand(
  $: EngineInterface,
  loop: string,
  timeoutMs: number,
): Promise<CommandPoll> {
  const session = encodeURIComponent(await $.session.id())
  const path = `claude/sessions/${session}/command?loop=${encodeURIComponent(loop)}`
  const response = await send($, path, { timeoutMs })
  if (response?.status === GONE) return { kind: 'superseded' }
  if (response === undefined || !response.ok) return { kind: 'unreachable' }
  return { kind: 'command', command: JSON.parse(response.text) as HelperCommand }
}

/** Tells the helper whether a command's prompt entered the session. */
export async function reportOutcome(
  $: EngineInterface,
  commandID: string,
  outcome: { isDelivered: boolean; reason?: string },
): Promise<void> {
  await post($, `claude/commands/${encodeURIComponent(commandID)}/outcome`, outcome)
}
