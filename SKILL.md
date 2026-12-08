---
name: resume-clause-skill
description: Bring back old Claude Code desktop sessions of the current project after switching Claude accounts (the sidebar loses them; the records and .jsonl transcripts remain on disk). Restores the exact sessions with history and parent/child links via restore-sessions.ps1; can also open new sessions that re-read the history. Use when the user says "resume", "mở lại phiên cũ", "khôi phục session", "đổi tài khoản", "mất session", or runs /resume-clause-skill.
---

# Bring back old sessions after an account switch

The user writes in Vietnamese; reply in Vietnamese. Never edit project files in this skill.

## Main path: bring back the exact old sessions
Desktop sessions are small records `local_<id>.json` (`cliSessionId` → transcript, `spawnedFrom.sessionId` → parent session) under `%LOCALAPPDATA%\Claude-Data\claude_*\claude-code-sessions\<account>\<org>\`, one folder per account. `restore-sessions.ps1` (next to this file) copies this project's records from other accounts into the current one (backup first, skips ones already there, moves transcripts back from `_resumed\`). The sessions come back with full history and their parent/child links.
**Rule: read from every account, restore into the user's own.** The script scans this project's records in *all* account folders and copies them only into the account the desktop app is using now; it never writes into any other account.
The current account is the folder holding the newest session record (the session running the skill keeps its own record fresh); `~\.claude.json` `oauthAccount` is only a fallback because it is the CLI login and can differ from the desktop app's account (copying there is why restored sessions did not show). The `-List` output names the target folder: before restoring, check that it holds this session's own record (`local_*.json` whose `cliSessionId` is this session's transcript id); if not, stop and pass `-Target` with the right folder. Earlier runs of this skill (titles starting `/resume-clause-skill`) are never listed. A session deleted from the sidebar leaves a `deleted_<id>` marker; the script respects it and does not bring that session back.
Transcripts older than `cleanupPeriodDays` (default 30) are deleted by Claude Code. If `~\.claude\settings.json` does not set it, warn the user once and suggest raising it (only change it if they agree).
`$S` = `"$env:USERPROFILE\.claude\skills\resume-clause-skill\restore-sessions.ps1"`, `<cwd>` = the project folder.

1. **List (safe, run it yourself):** `& $S -Project "<cwd>" -List` (PowerShell). It prints a tree: parents, with children indented; `(phiên con của 'X', đã có)` = its parent is already restored.
2. **Show it like the sidebar:** one entry per session, title in bold, `phiên cha`/`phiên con` and the time underneath, children indented under their parent. If it says 0 sessions, tell the user everything is already restored and stop.
3. **Pick:** AskUserQuestion, `multiSelect: true`, one checkbox per **parent** session (up to 4 questions × 4 options per call), description = its child titles. Picking a parent brings all its children. Add an option "Tất cả" when there are more than a few.
4. **Confirm:** list what will come back (parents + children), and say plainly: the sessions are copied first, then Claude closes by itself and reopens in about 30 seconds, **every running session is interrupted** (finish or pause other work first), a backup is made, nothing is deleted. AskUserQuestion "Khôi phục N phiên này? (Claude sẽ tự tắt rồi mở lại)" `Có` / `Hủy`.
5. **Run it yourself** (only after `Có`), in one PowerShell call, then send a short final message before Claude closes:
```powershell
& "$env:USERPROFILE\.claude\skills\resume-clause-skill\restore-sessions.ps1" -Project "<cwd>" -Only "<title or local_id 1>","<title or local_id 2>"
```
   Leave out `-Only …` for "Tất cả"; use the `local_…` id when titles repeat. It runs in **two phases**, never resetting before the restore is done:
   - **Phase 1 (in this call, app still open):** backup, copy the records into the target, print `restored: …` and `N session(s) restored.` Read that output: if it restored 0, printed `Not restarting`, or shows an error, stop and report; Claude is not touched.
   - **Phase 2 (only after phase 1 restored every record):** it starts a background copy that waits 5s, closes Claude, re-copies any record the app dropped while closing, writes `%TEMP%\restore-sessions.log` and reopens Claude. The output says `Phase 1 done. Phase 2: …`.
   `-NoRestart` does phase 1 only (the user restarts Claude themself). Final message: "Claude sẽ tự tắt và mở lại; khi mở lại, các phiên sẽ có trong sidebar." Copies that the fallback below made earlier (same titles) now duplicate the restored ones; mention archiving them.
6. If the user deleted restored originals by mistake (e.g. while removing duplicates), add `-Undelete`: it removes their `deleted_` markers and copies the cards back. Copies made by the fallback all nest under the session that ran it, so tell the user to delete that group, not the originals.
7. If, after reopening, the sessions do not show, read `%TEMP%\restore-sessions.log` (it names the backup) and offer the fallback below.

# Fallback: new sessions that re-read the history

## 1. Transcript folder
`%USERPROFILE%\.claude\projects\<slug>\` where slug = cwd with every non-alphanumeric char (`:` `\` `_` space `.`) replaced by `-`.
Example: `D:\Work\My_Game` → `D--Work-My-Game`.
If it does not exist, `ls ~/.claude/projects` and pick the closest match.

## 2. List transcripts (never read whole files, some are 60MB+)
Bash, newest first, skip this session's own transcript (a recent file whose last ~200KB contains `resume-clause-skill`: `tail -c 200000 "$f" | grep -q resume-clause-skill`):
```bash
cd "$HOME/.claude/projects/<slug>"
for f in $(ls -t *.jsonl); do
  t=$(grep -o '"customTitle":"[^"]*"' "$f" | tail -1 | cut -d'"' -f4)
  [ -z "$t" ] && t=$(grep -o '"type":"summary","summary":"[^"]*"' "$f" | tail -1 | cut -d'"' -f8)
  [ -z "$t" ] && t=$(grep -m1 '"type":"user"' "$f" | grep -o '"content":"[^"]*' | head -1 | cut -d'"' -f4 | cut -c1-60)
  b=$(grep -o '"gitBranch":"[^"]*"' "$f" | tail -1 | cut -d'"' -f4)
  u=$(grep -m1 '"type":"user"' "$f")
  k=cha; echo "$u" | grep -q 'from the session that started this one' && ! echo "$u" | grep -q 'phiên tiếp nối của phiên cũ' && k=con
  echo "$(date -r "$f" '+%F %R') | $(du -h "$f" | cut -f1) | $b | $k | $f | $t"
done
```
`ls *.jsonl` only lists the top level, so transcripts already moved to `_resumed/` never show up again.

## 3. Already reopened?
Load and call `mcp__ccd_session_mgmt__list_sessions` with `include_archived: true`. Mark transcripts that already have a session with the same title and the same cwd; don't pre-select them.

## 4. Pick (always, even with args)
First print the full list like the desktop sidebar, not a table: one entry per session, newest first, title on its own line, a grey detail line under it:
```
**1. Boss fight gameplay** · phiên con
   16 phút trước · feature/new-level · 62.6MB

**2. Phiên làm level mới** · phiên cha · đã có trên desktop
   23 giờ trước · feature/new-level · 1.1MB
```
Relative time in Vietnamese (phút/giờ/ngày trước). `phiên con` = started by another session, `phiên cha` = everything else. Add `· đã có trên desktop` only when step 3 found it.
Args only filter or pre-select, never skip the picker: `all` → preselect every row not yet on desktop; a number N → rows modified in the last N days; other words → titles containing them.
Then the picker: **one checkbox per session, never grouped by day.** AskUserQuestion with up to 4 questions × 4 options = 16 sessions per call, each question `multiSelect: true`, header `#1–4`, `#5–8`…, question "Chọn phiên cần mở lại (#1–4)?". Each option: label = `#n Tên phiên` (shortened if long), description = `phiên cha|con · 14 phút trước · 63MB`. Pre-tick nothing; options matching the args go first. More than 16 sessions → after the first call, ask again for the next 16 (with an option "Không chọn thêm" to stop). Mention the user can also type numbers (e.g. `17,20`) in "Other".

## 5. Confirm
Show the chosen titles and say plainly: "Phiên cũ sẽ được chuyển vào _resumed (không xoá hẳn, khôi phục được)". Then AskUserQuestion once more: "Tạo lại N phiên này?" with options `Có` / `Hủy`. Only on `Có` go to step 6. On `Hủy`, stop. **Never call start_session without this confirmation.**

## 6. Per pick: move, start, roll back on failure
If 2+, call `mcp__ccd_session__mark_chapter` first ("Mở lại phiên cũ"). Load `mcp__ccd_session__start_session` via ToolSearch if deferred. For each pick, with `D` = transcript folder and `U` = old uuid:
1. Move it, never hard-delete: `mkdir -p "$D/_resumed" && mv "$D/$U.jsonl" "$D/_resumed/"`. Also `mv "$D/$U" "$D/_resumed/"` if the folder `$D/$U/` exists (subagent/tool-result files).
2. `start_session` with `initiation: "user_asked"`, `context: "fresh"`, `use_worktree: false`, `title` = the old title exactly, and the prompt below, where `<path>` = `D\_resumed\U.jsonl` and `<note>` = `D\_resumed\U.handoff.md` (full Windows paths).
3. If start_session fails, move the `.jsonl` (and folder) back to `$D/` and report that pick as failed.

Prompt:
> Đây là phiên tiếp nối của phiên cũ "<title>" (bị mất khỏi sidebar do đổi tài khoản Claude). Toàn bộ lịch sử phiên cũ nằm ở `<path>`. Đây là lịch sử đầy đủ của bạn: cần chi tiết cũ thì grep file này bất cứ lúc nào (file có thể rất lớn, đừng đọc cả file). Nếu `<note>` đã tồn tại thì đọc nó trước. Phiên cũ có thể cũng là phiên mở lại: nếu tin nhắn đầu của `<path>` bắt đầu bằng "Đây là phiên tiếp nối của phiên cũ", hãy đọc handoff note và transcript mà nó trỏ tới, rồi lặp lại cho tới phiên gốc.
> 1. Đọc phần cuối: `tail -c 3000000 "<path>"`, lọc các dòng `"type":"user"` / `"type":"assistant"`, chỉ lấy text, bỏ tool_result. Chưa đủ ngữ cảnh thì tăng lên ~5MB.
> 2. Xác định task cuối cùng, những gì đã làm xong, những gì còn dang dở.
> 3. Chạy `git status` và `git log -5 --oneline` trong project.
> 4. Ghi handoff note ngắn vào `<note>`: tên phiên cũ, task cuối, đã xong, còn lại, các file chính.
> 5. Trả lời user bằng tiếng Việt: tóm tắt ngắn phiên cũ dừng ở đâu và việc còn lại.
> 6. Sau đó chờ chỉ thị, KHÔNG sửa file nào của project.

## 7. Report
List opened sessions as `[title](#local_<id>)` using the ids returned by start_session, plus skipped/failed picks. Mention that the old transcripts are in `_resumed\` and can be moved back to restore them.
