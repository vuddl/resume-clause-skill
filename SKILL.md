---
name: resume-clause-skill
description: Reopen old Claude Code sessions of the current project as new desktop sessions (after switching Claude accounts the sidebar loses them, but the .jsonl transcripts remain). Use when the user says "resume", "mở lại phiên cũ", "khôi phục session", "đổi tài khoản", "mất session", or runs /resume-clause-skill. Args: `all`, a number of days (e.g. `3`), or words from a title.
---

# Reopen old sessions as desktop sessions

The user writes in Vietnamese; reply in Vietnamese. Never edit project files in this skill.

## 1. Transcript folder
`C:\Users\vuddl\.claude\projects\<slug>\` where slug = cwd with every non-alphanumeric char (`:` `\` `_` space `.`) replaced by `-`.
Example: `D:\GitLabClone\As30_prision_Escape` → `D--GitLabClone-As30-prision-Escape`.
If it does not exist, `ls ~/.claude/projects` and pick the closest match.

## 2. List transcripts (never read whole files, some are 60MB+)
Bash, newest first, skip this session's own transcript (a recent file whose last ~200KB contains `resume-clause-skill`: `tail -c 200000 "$f" | grep -q resume-clause-skill`):
```bash
cd "/c/Users/vuddl/.claude/projects/<slug>"
for f in $(ls -t *.jsonl); do
  t=$(grep -o '"customTitle":"[^"]*"' "$f" | tail -1 | cut -d'"' -f4)
  [ -z "$t" ] && t=$(grep -o '"type":"summary","summary":"[^"]*"' "$f" | tail -1 | cut -d'"' -f8)
  [ -z "$t" ] && t=$(grep -m1 '"type":"user"' "$f" | grep -o '"content":"[^"]*' | head -1 | cut -d'"' -f4 | cut -c1-60)
  echo "$(date -r "$f" '+%F %R') | $(du -h "$f" | cut -f1) | $f | $t"
done
```
`ls *.jsonl` only lists the top level, so transcripts already moved to `_resumed/` never show up again.

## 3. Already reopened?
Load and call `mcp__ccd_session_mgmt__list_sessions` with `include_archived: true`. Mark transcripts that already have a session with the same title and the same cwd; don't pre-select them.

## 4. Pick (always, even with args)
First print the full list as a markdown table: `# | Tên phiên | Sửa lần cuối | Dung lượng | Đã có trên desktop (có/không)`.
Args only filter or pre-select, never skip the picker: `all` → preselect every row not yet on desktop; a number N → rows modified in the last N days; other words → titles containing them.
Then AskUserQuestion, `multiSelect: true` (max 4 options per question, 4 questions per call): split the candidates across questions, or for longer lists offer options like "Tất cả trong N ngày gần đây" and tell the user to type row numbers (e.g. `1,3,5`) in "Other".

## 5. Confirm
Show the chosen titles and say plainly: "Phiên cũ sẽ được chuyển vào _resumed (không xoá hẳn, khôi phục được)". Then AskUserQuestion once more: "Tạo lại N phiên này?" with options `Có` / `Hủy`. Only on `Có` go to step 6. On `Hủy`, stop. **Never call start_session without this confirmation.**

## 6. Per pick: move, start, roll back on failure
If 2+, call `mcp__ccd_session__mark_chapter` first ("Mở lại phiên cũ"). Load `mcp__ccd_session__start_session` via ToolSearch if deferred. For each pick, with `D` = transcript folder and `U` = old uuid:
1. Move it, never hard-delete: `mkdir -p "$D/_resumed" && mv "$D/$U.jsonl" "$D/_resumed/"`. Also `mv "$D/$U" "$D/_resumed/"` if the folder `$D/$U/` exists (subagent/tool-result files).
2. `start_session` with `initiation: "user_asked"`, `context: "fresh"`, `use_worktree: false`, `title` = the old title exactly, and the prompt below, where `<path>` = `D\_resumed\U.jsonl` and `<note>` = `D\_resumed\U.handoff.md` (full Windows paths).
3. If start_session fails, move the `.jsonl` (and folder) back to `$D/` and report that pick as failed.

Prompt:
> Đây là phiên tiếp nối của phiên cũ "<title>" (bị mất khỏi sidebar do đổi tài khoản Claude). Toàn bộ lịch sử phiên cũ nằm ở `<path>`. Đây là lịch sử đầy đủ của bạn: cần chi tiết cũ thì grep file này bất cứ lúc nào (file có thể rất lớn, đừng đọc cả file). Nếu `<note>` đã tồn tại thì đọc nó trước.
> 1. Đọc phần cuối: `tail -c 3000000 "<path>"`, lọc các dòng `"type":"user"` / `"type":"assistant"`, chỉ lấy text, bỏ tool_result. Chưa đủ ngữ cảnh thì tăng lên ~5MB.
> 2. Xác định task cuối cùng, những gì đã làm xong, những gì còn dang dở.
> 3. Chạy `git status` và `git log -5 --oneline` trong project.
> 4. Ghi handoff note ngắn vào `<note>`: tên phiên cũ, task cuối, đã xong, còn lại, các file chính.
> 5. Trả lời user bằng tiếng Việt: tóm tắt ngắn phiên cũ dừng ở đâu và việc còn lại.
> 6. Sau đó chờ chỉ thị, KHÔNG sửa file nào của project.

## 7. Report
List opened sessions as `[title](#local_<id>)` using the ids returned by start_session, plus skipped/failed picks. Mention that the old transcripts are in `_resumed\` and can be moved back to restore them.
