# resume-clause-skill

Claude Code skill: reopen old sessions of the current project as new Claude Desktop sessions (e.g. after switching Claude accounts, when the sidebar loses them but the `.jsonl` transcripts remain).

- Shows a table of old sessions to pick from, then asks for confirmation.
- Opens one new session per pick with the same title; it reads the old transcript as its full history and writes a handoff note.
- Moves the old transcript to `_resumed/` (not deleted, restorable) so it is not listed twice.

## Install

```powershell
git clone https://github.com/vuddl/resume-clause-skill "$env:USERPROFILE\.claude\skills\resume-clause-skill"
```

Then run `/resume-clause-skill` (optional args: `all`, a number of days, or words from a title) in a Claude Desktop session in the project folder.
