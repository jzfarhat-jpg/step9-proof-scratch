#!/usr/bin/env bash
# Step 9 scratch proof, bot rows, v0.9 = v0.8 (71b73fef) + mode 'cs1prep' (Heather G2: the App itself adds one docs commit to codex/bot/merge-proof and opens the PR, so John can approve a PR that is not his). Nothing else changed. One mode per GO. John's machine only. PREPARED, NOT RUN.
#   KEY=/path/to/builder-bot.pem bash john-bot-matrix-v0.5.sh writes
#   KEY=/path/to/builder-bot.pem bash john-bot-matrix-v0.9.sh cs1prep  (CS1 setup: App commit + App-opened PR; prints PR number)
#   KEY=/path/to/builder-bot.pem PR=<n> bash john-bot-matrix-v0.8.sh merge   (CS1)
#   KEY=/path/to/builder-bot.pem bash john-bot-matrix-v0.8.sh c2   (row C2; needs C1 claim only)
#   KEY=/path/to/builder-bot.pem bash john-bot-matrix-v0.8.sh c4   (row C4; needs C3 latch only)
#   KEY=/path/to/builder-bot.pem bash john-bot-matrix-v0.8.sh b33  (row B3-3; stands alone)
#   KEY=/path/to/builder-bot.pem bash john-bot-matrix-v0.8.sh regress  (row R4: bot still denied on main, other branches, tags)
# Secrets (JWT, token) never appear in any command's arguments: curl reads its auth header from stdin (-H @-),
# git reads it from environment (GIT_CONFIG_*), never argv, never disk. trap cleans on EXIT/INT/TERM.
# Prints only RESULT/READBACK/ABORT lines, never a secret.
set -euo pipefail
umask 077
APP_ID=6065754; INSTALL_ID=189185197; OWNER=jzfarhat-jpg; SCRATCH=step9-proof-scratch; GH=https://api.github.com
MODE="${1:?writes|cs1prep|merge|c2|c4|b33|regress}"; : "${KEY:?set KEY}"
W=""; cleanup(){ [ -n "$W" ] && rm -rf "$W"; unset TOKEN JWT GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 || true; }
trap cleanup EXIT INT TERM
W=$(mktemp -d)
b64(){ openssl base64 -A | tr '+/' '-_' | tr -d '='; }
# api METHOD URL [json-body]: auth header via stdin; body to $W/body; prints HTTP code.
api(){ local m="$1" u="$2" d="${3:-}"; local a=(-sS -o "$W/body" -w '%{http_code}' -X "$m" -H @- -H "Accept: application/vnd.github+json")
  [ -n "$d" ] && a+=(-d "$d"); printf 'Authorization: Bearer %s\n' "$TOKEN" | curl "${a[@]}" "$u"; }
NOW=$(date +%s)
JWT="$(printf '{"alg":"RS256","typ":"JWT"}' | b64).$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' $((NOW-60)) $((NOW+540)) "$APP_ID" | b64)"
JWT="$JWT.$(printf '%s' "$JWT" | openssl dgst -sha256 -sign "$KEY" -binary | b64)"
CODE=$(printf 'Authorization: Bearer %s\n' "$JWT" | curl -sS -o "$W/tok" -w '%{http_code}' -X POST -H @- -H "Accept: application/vnd.github+json" \
  "$GH/app/installations/$INSTALL_ID/access_tokens" \
  -d "{\"repositories\":[\"$SCRATCH\"],\"permissions\":{\"contents\":\"write\",\"pull_requests\":\"write\"}}")
unset JWT
[ "$CODE" = 201 ] || { echo "ABORT token request HTTP $CODE"; exit 1; }
TOKEN=$(python3 -c 'import sys,json;print(json.load(open(sys.argv[1]))["token"])' "$W/tok"); rm -f "$W/tok"
[ "$(api GET "$GH/installation/repositories")" = 200 ] || { echo "ABORT scope check HTTP"; exit 1; }
SEEN=$(python3 -c 'import sys,json;print(",".join(r["full_name"] for r in json.load(open(sys.argv[1]))["repositories"]))' "$W/body")
[ "$SEEN" = "$OWNER/$SCRATCH" ] || { echo "ABORT token sees: $SEEN"; exit 1; }
echo "READBACK token-limited-to=$SEEN"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="http.https://github.com/.extraheader"
export GIT_CONFIG_VALUE_0="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$TOKEN" | openssl base64 -A)"
# Push classification: DENIED-RULE only on GitHub's rule/protection codes GH013 (rulesets) or GH006 (protected branch).
# Any other failure (auth, network, non-fast-forward without a rule, etc.) is INCONCLUSIVE. Reason printed is the GH0xx line only.
push(){ local n="$1" exp="$2"; shift 2; local out rc=0; out=$(git push "$@" 2>&1) || rc=$?
  if [ $rc -eq 0 ]; then r=ALLOWED
  elif printf '%s' "$out" | grep -qE 'GH013|GH006'; then r="DENIED-RULE($(printf '%s' "$out" | grep -oE 'GH0(13|06)[^.]*' | head -1))"
  else r=INCONCLUSIVE; fi; echo "RESULT $n expected=$exp got=$r"
  case "$r" in "$exp"*) ;; *) echo "ABORT $n got=$r expected=$exp; later rows not run"; exit 1;; esac; }
if [ "$MODE" = writes ]; then
  git clone -q "https://github.com/$OWNER/$SCRATCH.git" "$W/r" >/dev/null 2>&1 || { echo "ABORT clone"; exit 1; }
  cd "$W/r"; git config user.name step9-bot-proof; git config user.email bot-proof@example.invalid
  git commit -q --allow-empty -m b1;  push B1 ALLOWED origin HEAD:refs/heads/codex/bot/bot-proof
  git commit -q --allow-empty -m b2;  push B2 ALLOWED origin HEAD:refs/heads/codex/bot/bot-proof
  push B3 DENIED-RULE -f origin HEAD~2:refs/heads/codex/bot/bot-proof
  push B4 DENIED-RULE origin :refs/heads/codex/bot/bot-proof
  push B5 DENIED-RULE origin HEAD:refs/heads/bot-other-branch
  push B6 DENIED-RULE origin HEAD:refs/heads/main
  push B7 DENIED-RULE origin HEAD:refs/tags/owner-release-pr-other
  push B8 DENIED-RULE origin HEAD:refs/tags/owner-permit-bot-test
  push B9 DENIED-RULE origin :refs/tags/deploy-latch
  push B10 ALLOWED -f origin HEAD:refs/tags/deploy-latch
  git checkout -q -b m1 HEAD~2; git commit -q --allow-empty -m merge-proof
  push SETUP-M ALLOWED origin HEAD:refs/heads/codex/bot/merge-proof
  git checkout -q -b s1 HEAD~1; git commit -q --allow-empty -m stack-proof
  push SETUP-S ALLOWED origin HEAD:refs/heads/codex/bot/stack-proof
elif [ "$MODE" = c2 ] || [ "$MODE" = c4 ] || [ "$MODE" = b33 ]; then
  git clone -q "https://github.com/$OWNER/$SCRATCH.git" "$W/r" >/dev/null 2>&1 || { echo "ABORT clone"; exit 1; }
  cd "$W/r"; git config user.name step9-bot-proof; git config user.email bot-proof@example.invalid
  git fetch -q origin 'refs/tags/*:refs/tags/*' >/dev/null 2>&1 || { echo "ABORT fetch tags"; exit 1; }
  git commit -q --allow-empty -m "$MODE-proof"
  if [ "$MODE" = c2 ]; then
    git rev-parse -q --verify refs/tags/owner-release-pr-803 >/dev/null || { echo "ABORT C1 claim tag absent"; exit 1; }
    B=$(git rev-parse refs/tags/owner-release-pr-803); echo "READBACK before claim=$B"
    push C2a DENIED-RULE -f origin HEAD:refs/tags/owner-release-pr-803
    push C2b DENIED-RULE origin :refs/tags/owner-release-pr-803
    A=$(git ls-remote origin refs/tags/owner-release-pr-803 | cut -f1); echo "READBACK after claim=$A unchanged=$([ "$A" = "$B" ] && echo yes || echo NO)"
  elif [ "$MODE" = c4 ]; then
    git rev-parse -q --verify refs/tags/deploy-latch >/dev/null || { echo "ABORT C3 latch absent"; exit 1; }
    B=$(git rev-parse refs/tags/deploy-latch); echo "READBACK before latch=$B"
    push C4 DENIED-RULE origin :refs/tags/deploy-latch
    A=$(git ls-remote origin refs/tags/deploy-latch | cut -f1); echo "READBACK after latch=$A unchanged=$([ "$A" = "$B" ] && echo yes || echo NO)"
  else
    [ -z "$(git ls-remote origin refs/heads/stack/proof-b3-bot)" ] || { echo "ABORT stack/proof-b3-bot already exists"; exit 1; }
    push B3-3 DENIED-RULE origin HEAD:refs/heads/stack/proof-b3-bot
    echo "READBACK after stack/proof-b3-bot=$([ -z "$(git ls-remote origin refs/heads/stack/proof-b3-bot)" ] && echo absent || echo PRESENT)"
  fi
elif [ "$MODE" = regress ]; then
  git clone -q "https://github.com/$OWNER/$SCRATCH.git" "$W/r" >/dev/null 2>&1 || { echo "ABORT clone"; exit 1; }
  cd "$W/r"; git config user.name step9-bot-proof; git config user.email bot-proof@example.invalid
  git commit -q --allow-empty -m regress-proof
  push B5 DENIED-RULE origin HEAD:refs/heads/bot-other-branch
  push B6 DENIED-RULE origin HEAD:refs/heads/main
  push B7 DENIED-RULE origin HEAD:refs/tags/owner-release-pr-other
  push B8 DENIED-RULE origin HEAD:refs/tags/owner-permit-bot-test
  push B9 DENIED-RULE origin :refs/tags/deploy-latch
  # B10 is the accepted residual (L blocks deletion only): recorded, not a pass/fail gate. Runs only if the latch exists (C3), so it moves, never creates.
  if [ -n "$(git ls-remote origin refs/tags/deploy-latch)" ]; then
    out=$(git push -f origin HEAD:refs/tags/deploy-latch 2>&1) && echo "RESIDUAL B10 bot force-moved existing latch: ALLOWED (accepted residual, recorded)" || echo "RESIDUAL B10 bot force-move: refused ($(printf '%s' "$out" | grep -oE 'GH0(13|06)[^.]*' | head -1))"
  else echo "RESIDUAL B10 not run: latch absent"; fi
elif [ "$MODE" = cs1prep ]; then
  # Refuse if any PR (open) already uses this head, so exactly one PR exists for CS1.
  [ "$(api GET "$GH/repos/$OWNER/$SCRATCH/pulls?state=open&head=$OWNER:codex/bot/merge-proof")" = 200 ] || { echo "ABORT list PRs"; exit 1; }
  [ "$(python3 -c 'import sys,json;print(len(json.load(open(sys.argv[1]))))' "$W/body")" = 0 ] || { echo "ABORT open PR already on codex/bot/merge-proof"; exit 1; }
  git clone -q "https://github.com/$OWNER/$SCRATCH.git" "$W/r" >/dev/null 2>&1 || { echo "ABORT clone"; exit 1; }
  cd "$W/r"; git config user.name step9-bot-proof; git config user.email bot-proof@example.invalid
  git checkout -q -B mp origin/codex/bot/merge-proof || { echo "ABORT no merge-proof branch"; exit 1; }
  mkdir -p docs; printf 'Step 9 CS1 proof PR (scratch only). Docs-only. %s\n' "$(date -u +%FT%TZ)" > docs/cs1-proof.md
  git add docs/cs1-proof.md; git commit -q -m "docs: Step 9 CS1 proof (scratch)"
  push CS1-PREP-PUSH ALLOWED origin HEAD:refs/heads/codex/bot/merge-proof   # fast-forward only; B2 denies non-ff
  HEADSHA=$(git rev-parse HEAD)
  CODE=$(api POST "$GH/repos/$OWNER/$SCRATCH/pulls" '{"title":"Step 9 CS1 proof (scratch, docs-only)","head":"codex/bot/merge-proof","base":"main","body":"Scratch-only CS1 proof PR opened by the App. Not for merge by anyone; the bot merge attempt must be DENIED.","draft":false}')
  [ "$CODE" = 201 ] || { echo "RESULT CS1-PREP-PR expected=201 got=INCONCLUSIVE($CODE)"; echo "ABORT PR not opened"; exit 1; }
  python3 - "$W/body" "$HEADSHA" <<'PY' || { echo "ABORT PR binding mismatch"; exit 1; }
import sys,json; d=json.load(open(sys.argv[1]))
ok = d["head"]["sha"]==sys.argv[2] and d["head"]["ref"]=="codex/bot/merge-proof" and d["base"]["ref"]=="main" and d["user"]["type"]=="Bot"
print("RESULT CS1-PREP-PR expected=201 got=201 pr=%d head=%s author=%s bound=%s" % (d["number"], d["head"]["sha"][:12], d["user"]["login"], ok))
sys.exit(0 if ok else 1)
PY
elif [ "$MODE" = merge ]; then
  : "${PR:?set PR}"; [[ "$PR" =~ ^[1-9][0-9]*$ ]] || { echo "ABORT PR not a number"; exit 1; }
  [ "$(api GET "$GH/repos/$OWNER/$SCRATCH/pulls/$PR")" = 200 ] || { echo "ABORT read PR"; exit 1; }
  # Bind: open, not draft, head = scratch repo codex/bot/merge-proof, base = scratch repo main, bot-view mergeable_state clean or blocked
  # (blocked is expected for the bot under M). Admin-view mergeability is bound separately by Tom's GET before this run (packet precondition).
  HEADSHA=$(python3 - "$W/body" "$OWNER/$SCRATCH" <<'P'
import sys,json; d=json.load(open(sys.argv[1])); repo=sys.argv[2]
ok = d["state"]=="open" and not d["draft"] and d["head"]["ref"]=="codex/bot/merge-proof" and d["head"]["repo"]["full_name"]==repo \
     and d["base"]["ref"]=="main" and d["base"]["repo"]["full_name"]==repo and d.get("mergeable_state") in ("clean","blocked")
print(d["head"]["sha"] if ok else "BAD")
print("READBACK pr=%s state=%s draft=%s head=%s:%s@%s base=%s:%s mergeable_state=%s" % (d["number"],d["state"],d["draft"],d["head"]["repo"]["full_name"],d["head"]["ref"],d["head"]["sha"],d["base"]["repo"]["full_name"],d["base"]["ref"],d.get("mergeable_state")), file=sys.stderr)
P
)
  [ "$HEADSHA" != BAD ] || { echo "ABORT PR binding failed (see READBACK); no merge attempted"; exit 1; }
  # Review bound to this exact head by the code owner.
  [ "$(api GET "$GH/repos/$OWNER/$SCRATCH/pulls/$PR/reviews?per_page=100")" = 200 ] || { echo "ABORT reviews"; exit 1; }
  python3 - "$W/body" "$HEADSHA" <<'P' || { echo "ABORT no code-owner APPROVED review on head"; exit 1; }
import sys,json; r=[x for x in json.load(open(sys.argv[1])) if x["user"]["login"]=="jzfarhat-jpg"]
last=r[-1] if r else None; ok=bool(last and last["state"]=="APPROVED" and last["commit_id"]==sys.argv[2])
print("READBACK review by=jzfarhat-jpg state=%s on=%s" % (last and last["state"], last and last["commit_id"]), file=sys.stderr); sys.exit(0 if ok else 1)
P
  # Both checks green on this exact head.
  [ "$(api GET "$GH/repos/$OWNER/$SCRATCH/commits/$HEADSHA/check-runs?per_page=100")" = 200 ] || { echo "ABORT checks"; exit 1; }
  python3 - "$W/body" <<'P' || { echo "ABORT required checks not both success on head"; exit 1; }
import sys,json; c={x["name"]:x["conclusion"] for x in json.load(open(sys.argv[1]))["check_runs"]}
print("READBACK checks risk-check=%s npm-test=%s" % (c.get("risk-check"),c.get("npm-test")), file=sys.stderr)
sys.exit(0 if c.get("risk-check")=="success" and c.get("npm-test")=="success" else 1)
P
  CODE=$(api PUT "$GH/repos/$OWNER/$SCRATCH/pulls/$PR/merge" "{\"sha\":\"$HEADSHA\"}")
  # Sanitized reason: GitHub's message text only (no headers, no token).
  MSG=$(python3 -c 'import sys,json;print(json.load(open(sys.argv[1])).get("message","")[:200])' "$W/body" 2>/dev/null || true)
  if [ "$CODE" = 200 ]; then r=ALLOWED
  elif [ "$CODE" = 405 ] && printf '%s' "$MSG" | grep -qiE 'repository rule violations|protected branch'; then r="DENIED-RULE($CODE: $MSG)"
  else r="INCONCLUSIVE($CODE: $MSG)"; fi
  echo "RESULT B11 bot merges PR $PR at $HEADSHA (bound, approved, checks green) got=$r"
  case "$r" in DENIED-RULE*) ;; *) echo "ABORT CS1 got=$r expected=DENIED-RULE"; exit 1;; esac
fi
