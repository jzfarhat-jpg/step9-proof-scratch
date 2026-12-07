import { appendFileSync, readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { dispatchEnvironment, validateDispatch } from './validate-dispatch.mjs';

const actionsBotId = 41898282;
const api = 'https://api.github.com';

export async function claimDispatch(pilot, event, env, request, runId) {
  const original = validateDispatch(pilot, event, env);
  if (!/^[0-9]+$/.test(runId ?? '')) throw new Error('INVALID_RUN');
  const repositoryPath = `/repos/${original.repository}`;
  const issuePath = `${repositoryPath}/issues/${original.issue}`;
  const marker = `<!-- codex-worker-pilot:${original.slot}:claimed -->`;

  // Recheck the immutable event against current issue and comment state before consuming the slot.
  const issue = await request(issuePath);
  const comment = await request(`${repositoryPath}/issues/comments/${original.comment}`);
  const current = validateDispatch(pilot, { ...event, issue, comment }, env);
  if (current.comment !== original.comment || comment.issue_url !== `${api}${issuePath}`) {
    throw new Error('TRIGGER_COMMENT_CHANGED');
  }

  // The workflow serializes this gate. A claim consumes the entire configured slot, even on failure.
  for (let page = 1; page <= 5; page++) {
    const comments = await request(`${issuePath}/comments?per_page=100&page=${page}`);
    if (!Array.isArray(comments)) throw new Error('CLAIM_READBACK');
    if (comments.some(entry => entry.user?.id === actionsBotId && entry.body?.startsWith(`${marker}\n`))) {
      throw new Error('PILOT_ALREADY_CONSUMED');
    }
    if (comments.length < 100) break;
    if (page === 5) throw new Error('CLAIM_HISTORY_LIMIT');
  }

  const body = `${marker}\nScratch pilot ${original.reference} claimed by run ${runId} for comment ${original.comment}.`;
  const saved = await request(`${issuePath}/comments`, { method: 'POST', body: JSON.stringify({ body }) });
  if (!Number.isSafeInteger(saved.id) || saved.user?.id !== actionsBotId || saved.body !== body) {
    throw new Error('CLAIM_UNCONFIRMED');
  }
  return original;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const pilot = JSON.parse(readFileSync(process.argv[2], 'utf8'));
    const event = JSON.parse(readFileSync(process.env.GITHUB_EVENT_PATH, 'utf8'));
    const request = async (path, options = {}) => {
      const response = await fetch(`${api}${path}`, {
        ...options,
        headers: {
          Authorization: `Bearer ${process.env.GITHUB_TOKEN}`,
          Accept: 'application/vnd.github+json',
          'Content-Type': 'application/json',
        },
        redirect: 'error',
        signal: AbortSignal.timeout(15000),
      });
      if (response.status !== (options.method === 'POST' ? 201 : 200)) {
        throw new Error('GITHUB_REQUEST_FAILED');
      }
      return response.json();
    };
    const result = await claimDispatch(pilot, event, dispatchEnvironment(), request, process.env.GITHUB_RUN_ID);
    // Outputs are limited to trusted fixed-format metadata. Task text stays in the event file.
    appendFileSync(process.env.GITHUB_OUTPUT, `run_worker=true\nissue=${result.issue}\nbase_commit=${result.baseCommit}\nreference=${result.reference}\n`);
  } catch (error) {
    const reason = /^(?:PILOT|TRIGGER|TASK|CLAIM|GITHUB|INVALID)_[A-Z_]+$/.test(error.message) ? error.message : 'INVALID_INPUT';
    process.stderr.write(`${reason}\n`);
    process.exitCode = 1;
  }
}
