# resume-clause-skill

Claude Code skill (Windows) for bringing back your old Claude Desktop **Code** sessions after switching Claude accounts. The sidebar stops showing them, but their records and `.jsonl` transcripts are still on disk.

## Main way: get the exact old sessions back

Claude Desktop keeps one small card per session (`local_<id>.json`), stored in one folder per account under `%LOCALAPPDATA%\Claude-Data\claude_*\claude-code-sessions\<account>\<org>\` (older app versions use `%APPDATA%\Claude\claude-code-sessions`). Each card points to its transcript through `cliSessionId`, and to its parent session through `spawnedFrom`.

`restore-sessions.ps1` reads this project's cards from every account folder and copies them only into the current account's folder. The current account is the folder of the newest card, because the session running the script keeps its own card up to date. `~\.claude.json` is only a fallback: it holds the CLI login, which can differ from the desktop app's account. You get back the same sessions with their full history and their parent/child links.

- `-List` shows what can be restored, as a parent/child tree. It changes nothing.
- `-Only "title words","local_<id>"` restores only some sessions. Their child sessions come with them.
- It backs up the folder first and only copies cards. It never deletes anything.
- If a session was deleted from the sidebar, the app left a `deleted_<id>` marker. The script respects it and does not bring that session back, unless you add `-Undelete`, which removes the marker and copies the card back.
- It needs only one command, which runs in two phases. Phase 1 copies the cards while Claude is still open and reports them. Phase 2 starts only if every card was copied: a background copy of the script closes Claude, copies again any card the app dropped while closing, and reopens Claude, writing a log to `%TEMP%\restore-sessions.log`. Closing Claude interrupts every running session. `-NoRestart` runs phase 1 only.
- Earlier runs of this skill (titles starting `/resume-clause-skill`) are not listed.

```powershell
& "$env:USERPROFILE\.claude\skills\resume-clause-skill\restore-sessions.ps1" -Project "D:\Work\My_Game" -List
```

```powershell
& "$env:USERPROFILE\.claude\skills\resume-clause-skill\restore-sessions.ps1" -Project "D:\Work\My_Game"
```

## Fallback: open new sessions that re-read the history

The skill can also open one new session per old transcript, with the same title. The new session reads the old transcript as its history and writes a handoff note. The old transcript is moved to `_resumed\`, where it is kept, not deleted.

## Install

```powershell
git clone https://github.com/vuddl/resume-clause-skill "$env:USERPROFILE\.claude\skills\resume-clause-skill"
```

Then run `/resume-clause-skill` in a Claude Desktop session in the project folder.

## Notes

- This is unofficial. The card format is undocumented and may change between app versions. Similar tool: [sahol3/claude-code-session-restorer](https://github.com/sahol3/claude-code-session-restorer).
- Claude Code deletes transcripts older than `cleanupPeriodDays` (30 days by default). Raise it in `~\.claude\settings.json` if you want old sessions to stay restorable.
