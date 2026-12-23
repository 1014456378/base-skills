#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: run.sh --mode <research|exec> --workdir <dir> --prompt-file <file> [options]

Options:
  --mode <mode>          Required: research (read-only) | exec (workspace-write)
  --workdir <dir>        Required: target repository or directory (becomes dsh cwd)
  --prompt-file <file>   Required: task/research prompt file (passed via stdin `-`)
  --task-dir <dir>       Optional: isolated handoff dir (auto-created under /tmp/agent-tmp if omitted)
  --out <filename>       Output filename inside task-dir (default: research.md or exec-summary.md, or .jsonl with --json)
  --err <filename>       Stderr/log filename inside task-dir (default: research.err.log or exec.err.log)
  --stream <level>       Live terminal streaming: compact (default) | full | off
  --json                 Write raw JSONL stream directly to --out (default extracts clean Markdown to --out and saves raw JSONL to *.events.jsonl)
  --session-id <id>      Resume an existing headless session id (must match cwd)
  --add-dir <dir>        Repeatable: extra writable dir under workspace-write
  --timeout <seconds>    Max execution time in seconds (default: 1800)
  -h, --help             Show this help
EOF
}

MODE=""
WORKDIR=""
PROMPT_FILE=""
TASK_DIR=""
OUT_NAME=""
ERR_NAME=""
STREAM_MODE="compact"
RAW_JSON_OUT=0
SESSION_ID=""
ADD_DIRS=()
TIMEOUT_SEC="1800"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) MODE="${2:-}"; shift 2 ;;
    --workdir) WORKDIR="${2:-}"; shift 2 ;;
    --prompt-file) PROMPT_FILE="${2:-}"; shift 2 ;;
    --task-dir) TASK_DIR="${2:-}"; shift 2 ;;
    --out) OUT_NAME="${2:-}"; shift 2 ;;
    --err) ERR_NAME="${2:-}"; shift 2 ;;
    --stream) STREAM_MODE="${2:-}"; shift 2 ;;
    --json) RAW_JSON_OUT=1; shift ;;
    --session-id) SESSION_ID="${2:-}"; shift 2 ;;
    --add-dir) ADD_DIRS+=("${2:-}"); shift 2 ;;
    --timeout) TIMEOUT_SEC="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "ERROR=UNKNOWN_ARG:$1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$STREAM_MODE" in
  compact|full|off) ;;
  *) echo "ERROR=INVALID_STREAM_MODE:$STREAM_MODE" >&2; exit 2 ;;
esac

if [[ -z "$MODE" || -z "$WORKDIR" || -z "$PROMPT_FILE" ]]; then
  echo "ERROR=MISSING_REQUIRED_ARGS" >&2
  usage >&2
  exit 2
fi

if [[ ! -d "$WORKDIR" ]]; then
  echo "ERROR=WORKDIR_NOT_FOUND:$WORKDIR" >&2
  exit 2
fi

if [[ ! -f "$PROMPT_FILE" ]]; then
  echo "ERROR=PROMPT_FILE_NOT_FOUND:$PROMPT_FILE" >&2
  exit 2
fi

if ! command -v dsh >/dev/null 2>&1; then
  echo "ERROR=DSH_NOT_FOUND_IN_PATH" >&2
  exit 127
fi

WORKDIR="$(cd "$WORKDIR" && pwd -P)"
PROMPT_FILE="$(cd "$(dirname "$PROMPT_FILE")" && pwd -P)/$(basename "$PROMPT_FILE")"

PERM_MODE=""
EVENTS_NAME=""
case "$MODE" in
  research)
    PERM_MODE="read-only"
    [[ -z "$OUT_NAME" ]] && OUT_NAME=$([[ "$RAW_JSON_OUT" -eq 1 ]] && echo "research.jsonl" || echo "research.md")
    [[ -z "$ERR_NAME" ]] && ERR_NAME="research.err.log"
    EVENTS_NAME="research.events.jsonl"
    ;;
  exec)
    PERM_MODE="workspace-write"
    [[ -z "$OUT_NAME" ]] && OUT_NAME=$([[ "$RAW_JSON_OUT" -eq 1 ]] && echo "exec.jsonl" || echo "exec-summary.md")
    [[ -z "$ERR_NAME" ]] && ERR_NAME="exec.err.log"
    EVENTS_NAME="exec.events.jsonl"
    ;;
  *)
    echo "ERROR=INVALID_MODE:$MODE" >&2
    exit 2
    ;;
esac

IS_GIT_REPO=0
HEAD_BEFORE=""
if git -C "$WORKDIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  IS_GIT_REPO=1
  HEAD_BEFORE="$(git -C "$WORKDIR" rev-parse HEAD 2>/dev/null || echo "")"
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

OUT_PATH="$TASK_DIR/$OUT_NAME"
ERR_PATH="$TASK_DIR/$ERR_NAME"
if [[ "$RAW_JSON_OUT" -eq 1 ]]; then
  EVENTS_PATH="$OUT_PATH"
else
  EVENTS_PATH="$TASK_DIR/$EVENTS_NAME"
fi

# Clear stale outputs before running so a failed run can never be mistaken for fresh output.
rm -f "$OUT_PATH" "$EVENTS_PATH"

CMD=(dsh --profile headless --permission-mode "$PERM_MODE" --approval-policy never --json)
[[ -n "$SESSION_ID" ]] && CMD+=(--session-id "$SESSION_ID")
if [[ "${#ADD_DIRS[@]}" -gt 0 ]]; then
  for d in "${ADD_DIRS[@]}"; do
    [[ -n "$d" ]] && CMD+=(--add-dir "$d")
  done
fi
CMD+=(-)

META_FILE="$TASK_DIR/.dsh-run.meta"
rm -f "$META_FILE"

set +e
python3 -u - "$TIMEOUT_SEC" "$WORKDIR" "$PROMPT_FILE" "$OUT_PATH" "$EVENTS_PATH" "$ERR_PATH" "$META_FILE" "$STREAM_MODE" "$RAW_JSON_OUT" "$PERM_MODE" "${CMD[@]}" <<'PY'
import json
import os
import signal
import subprocess
import sys
import threading

timeout_sec = int(sys.argv[1])
workdir = sys.argv[2]
prompt_file = sys.argv[3]
out_path = sys.argv[4]
events_path = sys.argv[5]
err_path = sys.argv[6]
meta_path = sys.argv[7]
stream_mode = sys.argv[8]
raw_json_out = int(sys.argv[9])
perm_mode = sys.argv[10]
cmd = sys.argv[11:]

print_lock = threading.Lock()
state = {
    "session_id": "",
    "final_reason": "",
    "final_text": "",
    "text_chunks": [],
    "step": 0,
    "in_tokens": 0,
    "out_tokens": 0,
    "timed_out": False,
}

def emit(line: str) -> None:
    if stream_mode == "off":
        return
    with print_lock:
        sys.stdout.write(line + "\n")
        sys.stdout.flush()

def compact_text(text: str, limit: int = 120) -> str:
    s = " ".join(str(text).split())
    return s if len(s) <= limit else s[: limit - 1] + "…"

def summarize_tool_input(inp) -> str:
    if isinstance(inp, dict):
        for k in ("file_path", "path", "command", "pattern", "query", "url"):
            if k in inp and inp[k]:
                return compact_text(inp[k], 110)
        return compact_text(json.dumps(inp, ensure_ascii=False), 110)
    return compact_text(inp, 110)

with open(prompt_file, "rb") as in_fh, \
     open(events_path, "w", encoding="utf-8") as ev_fh, \
     open(err_path, "w", encoding="utf-8") as err_fh:
    proc = subprocess.Popen(
        cmd,
        cwd=workdir,
        stdin=in_fh,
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
            ev_fh.write(raw)
            ev_fh.flush()
            line = raw.strip()
            if not line:
                continue
            try:
                ev = json.loads(line)
            except Exception:
                if stream_mode == "full":
                    emit(f"[dsh] {line}")
                continue

            etype = ev.get("type", "")
            if etype == "session":
                sid = ev.get("sessionId", "")
                if sid:
                    state["session_id"] = sid
                emit(f"[dsh] session={sid} mode={perm_mode}")
            elif etype == "status":
                phase = ev.get("phase", "")
                if phase == "step_start":
                    state["step"] = int(ev.get("step") or (state["step"] + 1))
                elif phase == "step_end":
                    usage = ev.get("usage") or {}
                    state["in_tokens"] += int(usage.get("inputTokens") or 0)
                    state["out_tokens"] += int(usage.get("outputTokens") or 0)
            elif etype == "thinking":
                txt = ev.get("text", "")
                if txt:
                    emit(f"[dsh][step {state['step']}] thinking: {compact_text(txt, 120)}")
            elif etype == "tool_call":
                tname = ev.get("tool") or ev.get("name") or "tool"
                summary = summarize_tool_input(ev.get("input", ""))
                emit(f"[dsh][step {state['step']}] tool {tname}: {summary}")
            elif etype == "tool_result":
                status = ev.get("status", "")
                if status and status != "completed":
                    err_snippet = compact_text(ev.get("result") or ev.get("error") or "", 120)
                    emit(f"[dsh][step {state['step']}] tool_result ({status}): {err_snippet}")
            elif etype == "text":
                txt = ev.get("text", "")
                if txt:
                    state["text_chunks"].append(txt)
                    if stream_mode == "full":
                        emit(f"[dsh]\n{txt}")
                    else:
                        emit(f"[dsh][step {state['step']}] reply: {compact_text(txt, 140)}")
            elif etype == "final":
                if ev.get("sessionId"):
                    state["session_id"] = ev["sessionId"]
                reason = ev.get("reason")
                if isinstance(reason, dict):
                    state["final_reason"] = str(reason.get("kind", ""))
                elif isinstance(reason, str):
                    state["final_reason"] = reason
                if ev.get("text"):
                    state["final_text"] = str(ev["text"])
                emit(
                    f"[dsh] done reason={state['final_reason'] or 'unknown'} "
                    f"steps={state['step']} tokens(in={state['in_tokens']},out={state['out_tokens']})"
                )
            elif etype == "error":
                emit(f"[dsh][error] {compact_text(ev.get('message') or ev, 160)}")

    def read_stderr() -> None:
        assert proc.stderr is not None
        for raw in proc.stderr:
            err_fh.write(raw)
            err_fh.flush()
            s = raw.strip()
            if not s:
                continue
            if "codesign_util.cc" in s or "model listing from" in s:
                continue
            emit(f"[dsh][stderr] {compact_text(s, 160)}")

    t_out = threading.Thread(target=read_stdout)
    t_err = threading.Thread(target=read_stderr)
    t_out.start()
    t_err.start()
    rc = proc.wait()
    timer.cancel()
    t_out.join()
    t_err.join()

    if state["timed_out"]:
        err_fh.write(f"\n[run.sh] TIMEOUT after {timeout_sec}s\n")
        emit(f"[dsh][error] TIMEOUT after {timeout_sec}s")
        rc = 124

if raw_json_out == 0:
    content = state["final_text"] or "\n".join(state["text_chunks"])
    if content:
        with open(out_path, "w", encoding="utf-8") as f:
            f.write(content)
            if not content.endswith("\n"):
                f.write("\n")

with open(meta_path, "w", encoding="utf-8") as mf:
    mf.write(f"SESSION_ID={state['session_id']}\n")
    mf.write(f"FINAL_REASON={state['final_reason']}\n")

sys.exit(rc)
PY
RC=$?
set -e

SESSION_OUT=""
FINAL_REASON=""
if [[ -f "$META_FILE" ]]; then
  SESSION_OUT="$(grep '^SESSION_ID=' "$META_FILE" | head -n 1 | cut -d= -f2- || true)"
  FINAL_REASON="$(grep '^FINAL_REASON=' "$META_FILE" | head -n 1 | cut -d= -f2- || true)"
  rm -f "$META_FILE"
fi

echo "TASK_DIR=$TASK_DIR"
echo "OUT_FILE=$OUT_PATH"
echo "EVENTS_FILE=$EVENTS_PATH"
echo "ERR_FILE=$ERR_PATH"
[[ -n "$SESSION_OUT" ]] && echo "SESSION_ID=$SESSION_OUT"
[[ -n "$FINAL_REASON" ]] && echo "FINAL_REASON=$FINAL_REASON"
echo "EXIT_CODE=$RC"

if [[ "$IS_GIT_REPO" -eq 1 ]]; then
  HEAD_AFTER="$(git -C "$WORKDIR" rev-parse HEAD 2>/dev/null || echo "")"
  echo "HEAD_BEFORE=$HEAD_BEFORE"
  echo "HEAD_AFTER=$HEAD_AFTER"
  if [[ "$HEAD_BEFORE" != "$HEAD_AFTER" ]]; then
    echo "WARNING=HEAD_CHANGED"
  fi
  STATUS_LINES="$(git -C "$WORKDIR" status --porcelain | wc -l | tr -d ' ')"
  echo "GIT_STATUS_LINES=$STATUS_LINES"
fi

if [[ "$RC" -ne 0 ]]; then
  echo "STATUS=FAILED"
  [[ "$RC" -eq 124 ]] && echo "REASON=TIMEOUT" || echo "REASON=NON_ZERO_EXIT"
  exit "$RC"
fi

if [[ "$FINAL_REASON" != "completed" ]]; then
  echo "STATUS=FAILED"
  echo "REASON=JSON_NOT_COMPLETED:${FINAL_REASON:-missing}"
  exit 1
fi

if [[ ! -s "$OUT_PATH" ]] || ! grep -q '[^[:space:]]' "$OUT_PATH"; then
  echo "STATUS=FAILED"
  echo "REASON=EMPTY_OUTPUT"
  exit 1
fi

echo "STATUS=OK"
