import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

const scratchRepository = 'jzfarhat-jpg/step9-proof-scratch';
const scratchRepositoryId = 1484137899;
const founderId = 335239078;
const founderLogin = 'jzfarhat-jpg';
const founderTriggerDecision = '7456221830';
const scratchOutput = 'codex-worker-proof.txt';

export const sha256 = value => createHash('sha256').update(value, 'utf8').digest('hex');

function requireField(condition, code) {
  if (!condition) throw new Error(code);
}

function positiveId(value) {
  return Number.isSafeInteger(value) && value > 0;
}

export function validateDispatch(pilot, event, env) {
  requireField(pilot.enabled === true, 'PILOT_DISABLED');
  requireField(pilot.repository === scratchRepository && pilot.repositoryId === scratchRepositoryId, 'PILOT_NOT_SCRATCH');
  requireField(pilot.outputPath === scratchOutput, 'PILOT_OUTPUT_PATH');
  requireField(/^[0-9a-f]{40}$/.test(pilot.baseCommit), 'PILOT_BASE');
  requireField(/^[A-Z0-9][A-Z0-9-]{5,63}$/.test(pilot.slot ?? ''), 'PILOT_SLOT');
  requireField(/^[A-Z0-9][A-Z0-9-]{5,79}$/.test(pilot.reference ?? ''), 'PILOT_REFERENCE');
  requireField(positiveId(pilot.issueNumber) && positiveId(pilot.issueId), 'PILOT_ISSUE');
  requireField(positiveId(pilot.actorId), 'PILOT_ACTOR');
  requireField(/^[a-zA-Z0-9-]{1,39}(?:\[bot\])?$/.test(pilot.actor ?? ''), 'PILOT_ACTOR');
  if (pilot.actorId === founderId || pilot.actor === founderLogin) {
    requireField(pilot.actorId === founderId && pilot.actor === founderLogin &&
      pilot.founderTriggerDecision === founderTriggerDecision, 'PILOT_ACTOR');
  }
  requireField(positiveId(pilot.githubAppId), 'PILOT_APP_PROVENANCE');
  requireField(/^[0-9a-f]{64}$/.test(pilot.taskSha256), 'PILOT_TASK_HASH');

  requireField(env.eventName === 'issue_comment' && event.action === 'created', 'TRIGGER_EVENT');
  requireField(env.runAttempt === '1' && env.triggeringActor === env.actor, 'TRIGGER_ATTEMPT');
  requireField(env.repository === scratchRepository && event.repository?.full_name === scratchRepository, 'TRIGGER_REPOSITORY');
  requireField(event.repository?.id === scratchRepositoryId && event.repository?.default_branch === 'main', 'TRIGGER_REPOSITORY');

  const { comment, issue, sender } = event;
  requireField(issue?.number === pilot.issueNumber && issue?.id === pilot.issueId, 'TRIGGER_ISSUE');
  requireField(issue.state === 'open' && issue.pull_request == null, 'TRIGGER_ISSUE');
  requireField(issue.labels?.some(label => label.name === 'codex-task'), 'TRIGGER_LABEL');
  requireField(env.actor === pilot.actor && env.actorId === String(pilot.actorId), 'TRIGGER_ACTOR');
  requireField(sender?.id === pilot.actorId && comment?.user?.id === pilot.actorId, 'TRIGGER_ACTOR');
  requireField(sender.login === pilot.actor && comment.user.login === pilot.actor, 'TRIGGER_ACTOR');
  requireField(comment.performed_via_github_app?.id === pilot.githubAppId, 'TRIGGER_APP_PROVENANCE');
  requireField(positiveId(comment.id), 'TRIGGER_COMMENT');

  const commentText = typeof comment.body === 'string' ? comment.body.replaceAll('\r\n', '\n').replace(/\n$/, '') : '';
  requireField(commentText === `/codex-run\nRef: ${pilot.reference}`, 'TRIGGER_COMMAND');
  requireField(typeof issue.body === 'string' && issue.body.length > 0 && issue.body.length <= 4000, 'TASK_CONTENT');
  requireField(sha256(issue.body) === pilot.taskSha256, 'TASK_CHANGED');

  return {
    repository: scratchRepository,
    issue: pilot.issueNumber,
    comment: comment.id,
    slot: pilot.slot,
    reference: pilot.reference,
    baseCommit: pilot.baseCommit,
    taskSha256: pilot.taskSha256,
    outputPath: pilot.outputPath,
    task: issue.body,
  };
}

export function dispatchEnvironment(env = process.env) {
  return {
    eventName: env.GITHUB_EVENT_NAME,
    runAttempt: env.GITHUB_RUN_ATTEMPT,
    actor: env.GITHUB_ACTOR,
    actorId: env.GITHUB_ACTOR_ID,
    triggeringActor: env.GITHUB_TRIGGERING_ACTOR,
    repository: env.GITHUB_REPOSITORY,
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const [pilotPath, eventPath] = process.argv.slice(2);
    const readJson = path => JSON.parse(readFileSync(path, 'utf8'));
    const result = validateDispatch(readJson(pilotPath), readJson(eventPath), dispatchEnvironment());
    process.stdout.write(`${JSON.stringify(result)}\n`);
  } catch (error) {
    // Reject before printing any user-controlled data to the workflow log.
    const reason = /^(?:PILOT|TRIGGER|TASK)_[A-Z_]+$/.test(error.message) ? error.message : 'INVALID_INPUT';
    process.stderr.write(`${reason}\n`);
    process.exitCode = 1;
  }
}
