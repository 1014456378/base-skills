#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: review.sh --mode <plan|diff-quick|diff-focus> --workdir <dir> [options]

Options:
  --mode <mode>          Required: plan | diff-quick | diff-focus
  --workdir <dir>        Required: target repository or directory to review
  --task-dir <dir>       Optional: isolated handoff dir (auto-created under /tmp/agent-tmp if omitted)
  --prompt-file <file>   Required for plan and diff-focus (passed via stdin)
  --out <filename>       Output filename inside task-dir (default: plan-review.md or code-review.md)
  --log <filename>       Raw JSONL & stderr log filename inside task-dir (default: codex.log)
  --stream <level>       Live terminal streaming: compact (default) | full | off
  --uncommitted          For diff-quick: review staged, unstaged, and untracked changes (default)
  --base <branch>        For diff-quick: review diff against base branch
  --commit <sha>         For diff-quick: review specific commit
  --profile <name>       Codex config profile (default: reviewer)
  --timeout <seconds>    Max execution time in seconds (default: 1800)
  -h, --help             Show this help
EOF
}

MODE=""
WORKDIR=""
TASK_DIR=""
PROMPT_FILE=""
OUT_NAME=""
LOG_NAME="codex.log"
STREAM_MODE="compact"
DIFF_SCOPE="uncommitted"
DIFF_TARGET=""
PROFILE="reviewer"
TIMEOUT_SEC="1800"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) MODE="${2:-}"; shift 2 ;;
    --workdir) WORKDIR="${2:-}"; shift 2 ;;
    --task-dir) TASK_DIR="${2:-}"; shift 2 ;;
    --prompt-file) PROMPT_FILE="${2:-}"; shift 2 ;;
    --out) OUT_NAME="${2:-}"; shift 2 ;;
    --log) LOG_NAME="${2:-}"; shift 2 ;;
    --stream) STREAM_MODE="${2:-}"; shift 2 ;;
    --uncommitted) DIFF_SCOPE="uncommitted"; DIFF_TARGET=""; shift ;;
    --base) DIFF_SCOPE="base"; DIFF_TARGET="${2:-}"; shift 2 ;;
    --commit) DIFF_SCOPE="commit"; DIFF_TARGET="${2:-}"; shift 2 ;;
    --profile) PROFILE="${2:-}"; shift 2 ;;
    --timeout) TIMEOUT_SEC="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "ERROR=UNKNOWN_ARG:$1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$STREAM_MODE" in
  compact|full|off) ;;
  *) echo "ERROR=INVALID_STREAM_MODE:$STREAM_MODE" >&2; exit 2 ;;
esac

if [[ -z "$MODE" || -z "$WORKDIR" ]]; then
  echo "ERROR=MISSING_REQUIRED_ARGS" >&2
  usage >&2
  exit 2
fi

if [[ ! -d "$WORKDIR" ]]; then
  echo "ERROR=WORKDIR_NOT_FOUND:$WORKDIR" >&2
  exit 2
fi

if ! command -v codex >/dev/null 2>&1; then
  echo "ERROR=CODEX_NOT_FOUND_IN_PATH" >&2
  exit 127
fi

WORKDIR="$(cd "$WORKDIR" && pwd -P)"

IS_GIT_REPO=0
if git -C "$WORKDIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  IS_GIT_REPO=1
fi

if [[ -z "$TASK_DIR" ]]; then
  if [[ "$IS_GIT_REPO" -eq 1 ]]; then
    REPO_ROOT="$(git -C "$WORKDIR" rev-parse --show-toplevel)"
    PROJECT_NAME="$(basename "$REPO_ROOT")"
  else
    PROJECT_NAME="$(basename "$WORKDIR")"
    [[ -z "$PROJECT_NAME" || "$PROJECT_NAME" == "/" ]] && PROJECT_NAME="general"
  fi
  BASE_DIR="/tmp/agent-tmp/$PROJECT_NAME"
  mkdir -p "$BASE_DIR"
  TASK_DIR="$(mktemp -d "$BASE_DIR/$(date +%Y%m%d-%H%M%S)-XXXXXX")"
else
  mkdir -p "$TASK_DIR"
fi

if [[ -z "$OUT_NAME" ]]; then
  case "$MODE" in
    plan) OUT_NAME="plan-review.md" ;;
    diff-quick|diff-focus) OUT_NAME="code-review.md" ;;
    *) echo "ERROR=INVALID_MODE:$MODE" >&2; exit 2 ;;
  esac
fi

OUT_PATH="$TASK_DIR/$OUT_NAME"
LOG_PATH="$TASK_DIR/$LOG_NAME"

# Clear stale output before running so a failed run can never be mistaken for fresh output.
rm -f "$OUT_PATH"

CMD=(codex exec -p "$PROFILE" --sandbox read-only --ephemeral --json -C "$WORKDIR" -o "$OUT_PATH")

STDIN_FILE=""
case "$MODE" in
  plan|diff-focus)
    if [[ -z "$PROMPT_FILE" || ! -f "$PROMPT_FILE" ]]; then
      echo "ERROR=PROMPT_FILE_REQUIRED_AND_MUST_EXIST:$PROMPT_FILE" >&2
      exit 2
    fi
    if [[ "$IS_GIT_REPO" -eq 0 ]]; then
      CMD+=(--skip-git-repo-check)
    fi
    CMD+=(-)
    STDIN_FILE="$PROMPT_FILE"
    ;;
  diff-quick)
    if [[ "$IS_GIT_REPO" -eq 0 ]]; then
      echo "ERROR=DIFF_QUICK_REQUIRES_GIT_REPO:$WORKDIR" >&2
      exit 2
    fi
    CMD+=(review)
    case "$DIFF_SCOPE" in
      uncommitted) CMD+=(--uncommitted) ;;
      base)
        if [[ -z "$DIFF_TARGET" ]]; then
          echo "ERROR=MISSING_BASE_BRANCH" >&2; exit 2
        fi
        CMD+=(--base "$DIFF_TARGET")
        ;;
      commit)
        if [[ -z "$DIFF_TARGET" ]]; then
          echo "ERROR=MISSING_COMMIT_SHA" >&2; exit 2
        fi
        CMD+=(--commit "$DIFF_TARGET")
        ;;
    esac
    ;;
  *)
    echo "ERROR=INVALID_MODE:$MODE" >&2
    exit 2
    ;;
esac

set +e
python3 -u - "$TIMEOUT_SEC" "$LOG_PATH" "$STDIN_FILE" "$STREAM_MODE" "$PROFILE" "$MODE" "${CMD[@]}" <<'PY'
import json
import os
import signal
import subprocess
import sys
import threading

timeout_sec = int(sys.argv[1])
log_path = sys.argv[2]
stdin_file = sys.argv[3]
stream_mode = sys.argv[4]
profile = sys.argv[5]
mode = sys.argv[6]
cmd = sys.argv[7:]

print_lock = threading.Lock()
log_lock = threading.Lock()
state = {"timed_out": False}
started_exec_ids = set()

def emit(line: str) -> None:
    if stream_mode == "off":
        return
    with print_lock:
        sys.stdout.write(line + "\n")
        sys.stdout.flush()

def write_log(text: str) -> None:
    with log_lock:
        log_fh.write(text)
        log_fh.flush()

def compact_text(text: str, limit: int = 140) -> str:
    s = " ".join(str(text).split())
    return s if len(s) <= limit else s[: limit - 1] + "…"

SKIP_STDERR_SUBSTRINGS = (
    "WARNING: This thread is configured to ask a human",
    "To review requests yourself",
    "To change the thread's saved reviewer",
    "To disable approval prompts",
    "DARWIN_USER_TEMP_DIR",
    "xcrun_db-",
)

stdin_fh = open(stdin_file, "rb") if stdin_file else subprocess.DEVNULL
with open(log_path, "w", encoding="utf-8") as log_fh:
    proc = subprocess.Popen(
        cmd,
        stdin=stdin_fh,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        encoding="utf-8",
        errors="replace",
        bufsize=1,
        start_new_session=True,
    )

    def on_timeout() -> None:
        state["timed_out"] = True
        try:
            os.killpg(proc.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        def hard_kill() -> None:
            if proc.poll() is None:
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
        t_kill = threading.Timer(5.0, hard_kill)
        t_kill.daemon = True
        t_kill.start()

    timer = threading.Timer(timeout_sec, on_timeout)
    timer.daemon = True
    timer.start()

    def read_stdout() -> None:
        assert proc.stdout is not None
        for raw in proc.stdout:
            write_log(raw)
            line = raw.strip()
            if not line:
                continue
            try:
                ev = json.loads(line)
            except Exception:
                if stream_mode == "full":
                    emit(f"[codex] {line}")
                continue

            etype = ev.get("type", "")
            if etype == "thread.started":
                tid = ev.get("thread_id", "")
                emit(f"[codex] started profile={profile} mode={mode} sandbox=read-only thread={tid}")
            elif etype in ("item.started", "item.completed"):
                item = ev.get("item") or {}
                itype = item.get("type", "")
                iid = item.get("id", "")
                if itype == "command_execution":
                    command = item.get("command", "")
                    if etype == "item.started":
                        started_exec_ids.add(iid)
                        emit(f"[codex][exec] {compact_text(command, 130)}")
                    else:
                        code = item.get("exit_code")
                        if iid not in started_exec_ids:
                            emit(f"[codex][exec] {compact_text(command, 120)} (exit={code})")
                        elif code not in (None, 0):
                            emit(f"[codex][exec] exit={code}")
                elif itype == "reasoning" and etype == "item.completed":
                    txt = item.get("text") or item.get("summary") or ""
                    if txt:
                        emit(f"[codex][thinking] {compact_text(txt, 140)}")
                elif itype == "agent_message" and etype == "item.completed":
                    txt = item.get("text", "")
                    phase = item.get("phase", "")
                    if not txt:
                        continue
                    if phase == "final_answer":
                        if stream_mode == "full":
                            emit(f"[codex]\n{txt}")
                        else:
                            first_line = next((ln.strip() for ln in txt.splitlines() if ln.strip()), "")
                            emit(f"[codex][final] {compact_text(first_line, 140)} ({len(txt)} chars)")
                    else:
                        emit(f"[codex] {compact_text(txt, 180)}")
            elif etype == "turn.completed":
                usage = ev.get("usage") or {}
                emit(
                    f"[codex] done tokens(in={usage.get('input_tokens', 0)},"
                    f"out={usage.get('output_tokens', 0)},"
                    f"reasoning={usage.get('reasoning_output_tokens', 0)})"
                )
            elif etype in ("error", "turn.failed"):
                emit(f"[codex][error] {compact_text(ev.get('message') or ev.get('error') or ev, 180)}")

    def read_stderr() -> None:
        assert proc.stderr is not None
        for raw in proc.stderr:
            write_log(raw)
            s = raw.strip()
            if not s:
                continue
            if any(sub in s for sub in SKIP_STDERR_SUBSTRINGS):
                continue
            emit(f"[codex][stderr] {compact_text(s, 160)}")

    t_out = threading.Thread(target=read_stdout)
    t_err = threading.Thread(target=read_stderr)
    t_out.start()
    t_err.start()
    rc = proc.wait()
    timer.cancel()
    t_out.join()
    t_err.join()

    if state["timed_out"]:
        write_log(f"\n[review.sh] TIMEOUT after {timeout_sec}s\n")
        emit(f"[codex][error] TIMEOUT after {timeout_sec}s")
        rc = 124

if stdin_file:
    stdin_fh.close()
sys.exit(rc)
PY
RC=$?
set -e

echo "TASK_DIR=$TASK_DIR"
echo "OUT_FILE=$OUT_PATH"
echo "LOG_FILE=$LOG_PATH"
echo "EXIT_CODE=$RC"

if [[ "$RC" -ne 0 ]]; then
  echo "STATUS=FAILED"
  [[ "$RC" -eq 124 ]] && echo "REASON=TIMEOUT" || echo "REASON=NON_ZERO_EXIT"
  exit "$RC"
fi

if [[ ! -s "$OUT_PATH" ]] || ! grep -q '[^[:space:]]' "$OUT_PATH"; then
  echo "STATUS=FAILED"
  echo "REASON=EMPTY_OUTPUT"
  exit 1
fi

echo "STATUS=OK"
