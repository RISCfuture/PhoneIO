import type { EngineInterface, Register } from 'claude-code'
import {
  type AskAnswers,
  declareLeaving,
  type HelperCommand,
  nextCommand,
  report,
  reportOutcome,
  type SessionReport,
} from './helper'

const PLUGIN_NAME = 'phoneio'
const POLL_TIMEOUT_MS = 300_000
const RETRY_MS = 5_000

/** The slash command that says the person is leaving the Mac; `off` as its argument takes it back. */
const CALL_ME = {
  name: 'call-me',
  description: 'Has PhoneIO phone you when a session is ready for you; “off” when you’re back.',
  argumentHint: '[off]',
  immediate: true,
} as const
const BACK = 'off'

const QUESTION_TOOL = 'AskUserQuestion'
const ALREADY_ANSWERED = 'The question was already answered.'

/** The askings open at the Mac, each with the way to answer it from the phone. */
const openAsks = new Map<string, (answers: AskAnswers) => void>()

/** The origins of a prompt the person entered themselves, at the terminal or from another device. */
const PERSON_ORIGINS: readonly string[] = ['composer', 'bridge']

/** Whether a turn is running, behind which the session queues a prompt submitted now. */
let isBusy = false

/**
 * Submits the helper's instruction as the person's prompt, and puts back a draft they had
 * half typed if submitting cleared it. Mid-turn the session queues it, and the helper is told it
 * was taken without waiting for the turn to end.
 */
async function submit($: EngineInterface, command: HelperCommand & { kind: 'submit' }) {
  const draft = await $.prompt.read()
  if (isBusy) {
    void $.prompt.submit({ text: command.text, asUser: true })
    await reportOutcome($, command.id, { isDelivered: true })
    return
  }
  const result = await $.prompt.submit({ text: command.text, asUser: true })
  if (result.drop !== undefined) {
    await reportOutcome($, command.id, { isDelivered: false, reason: result.drop })
    return
  }
  await reportOutcome($, command.id, { isDelivered: true })
  if (draft.text !== '' && (await $.prompt.read()).text === '') {
    await $.prompt.fill({ text: draft.text })
  }
}

/** Answers the asking the helper names, if it is still open at the Mac. */
async function answerAsk($: EngineInterface, command: HelperCommand & { kind: 'answer' }) {
  const answer = openAsks.get(command.ask)
  if (answer === undefined) {
    await reportOutcome($, command.id, { isDelivered: false, reason: ALREADY_ANSWERED })
    return
  }
  answer(command.answers)
  await reportOutcome($, command.id, { isDelivered: true })
}

/**
 * Whether the session has no conversation behind it, as one resumed or reloaded would. A
 * transcript that can't be read counts as having one.
 */
async function hasNoMessages($: EngineInterface) {
  try {
    const newest = await $.session.messages({ last: 1 })
    return !('deny' in newest) && newest.length === 0
  } catch {
    return false
  }
}

/**
 * Carries out the helper's commands until a newer loop of this session takes over.
 * A reload starts a new loop, which is how the helper tells the old one to end.
 */
async function runCommands($: EngineInterface) {
  const loop = String(await $.clock.now())
  await report($, { type: 'sessionStarted', isFresh: await hasNoMessages($) })
  for (;;) {
    const poll = await nextCommand($, loop, POLL_TIMEOUT_MS)
    if (poll.kind === 'superseded') return
    if (poll.kind === 'unreachable') await $.clock.sleep(RETRY_MS)
    else if (poll.command.kind === 'submit') await submit($, poll.command)
    else if (poll.command.kind === 'answer') await answerAsk($, poll.command)
  }
}

/** Whether a person sits at this session's prompt; a scripted run has nobody to phone. */
let hasPerson = false

/** Reports an event of this session, unless nobody sits at its prompt. */
async function tell($: EngineInterface, event: SessionReport) {
  if (hasPerson) await report($, event)
}

export const register: Register = (on) => {
  on('session.start', async ($, e, next) => {
    const result = await next(e)
    hasPerson = e.isInteractive
    if (e.isInteractive) {
      await $.command.register(CALL_ME)
      $.clock.after(0, () => void runCommands($))
    }
    return result
  })

  on('command.run', { command: CALL_ME.name }, async ($, e) => ({
    text: await declareLeaving($, e.args.trim().toLowerCase() !== BACK),
  }))

  on('session.state', async ($, e, next) => {
    isBusy = e.status === 'busy'
    void tell($, { type: 'stateChanged', state: e.status })
    return next(e)
  })

  on('turn.complete', async ($, e, next) => {
    const result = await next(e)
    if (e.agentId === undefined) {
      void tell($, { type: 'turnCompleted', turnID: e.turnId, turnEnd: e.reason, answer: e.answer })
    }
    return result
  })

  on('tool.call', { tool: QUESTION_TOOL }, async ($, e, next) => {
    const askID = e.tool_use_id
    if (!hasPerson || askID === undefined || e.tool !== QUESTION_TOOL) return next(e)
    const fromPhone = new Promise<AskAnswers>((resolve) => openAsks.set(askID, resolve))
    void tell($, { type: 'questionAsked', askID, questions: e.questions })
    try {
      return await Promise.race([
        next(e),
        fromPhone.then((answers) => ({ result: { questions: e.questions, answers } })),
      ])
    } finally {
      openAsks.delete(askID)
      void tell($, { type: 'questionSettled', askID })
    }
  })

  on('prompt.submit', async ($, e, next) => {
    const result = await next(e)
    const isOwn = e.origin.kind === 'plugin' && e.origin.name === PLUGIN_NAME
    if (result.drop === undefined && !isOwn) {
      const isFromPerson = PERSON_ORIGINS.includes(e.origin.kind)
      void tell($, { type: 'promptSubmitted', isFromPerson, text: e.text })
    }
    return result
  })

  on('session.stop', async ($, e, next) => {
    void tell($, { type: 'stopped' })
    return next(e)
  })

  on('session.end', async ($, e, next) => {
    await tell($, { type: 'sessionEnded', sessionID: e.sessionId })
    return next(e)
  })
}
