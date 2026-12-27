# Connect the check to an app

The check has to run without anybody thinking of it: when a chat begins, and before the agent finishes. Apps call this a hook. Connect the app you are running in now. The next app connects itself in the same way, because the start page tells its agent to look.

Add to a settings file that exists; never write over it. The app will ask the person to trust the new hook. That question is theirs to answer, so say what it is: a small program in this folder that reads the notes and says which ones are old.

## Claude Code

`.claude/settings.json`:

```json
{
  "hooks": {
    "SessionStart": [
      { "hooks": [{ "type": "command", "timeout": 15, "command": "sh \"$CLAUDE_PROJECT_DIR/.agents/skills/workspace-that-learns/scripts/check.sh\" start hook" }] }
    ],
    "Stop": [
      { "hooks": [{ "type": "command", "timeout": 15, "command": "sh \"$CLAUDE_PROJECT_DIR/.agents/skills/workspace-that-learns/scripts/check.sh\" stop hook" }] }
    ]
  }
}
```

On Windows without `sh` (it comes with Git for Windows):

```json
{
  "hooks": {
    "SessionStart": [
      { "hooks": [{ "type": "command", "timeout": 30, "command": "powershell.exe", "args": ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "${CLAUDE_PROJECT_DIR}/.agents/skills/workspace-that-learns/scripts/check.ps1", "start", "hook"] }] }
    ],
    "Stop": [
      { "hooks": [{ "type": "command", "timeout": 30, "command": "powershell.exe", "args": ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "${CLAUDE_PROJECT_DIR}/.agents/skills/workspace-that-learns/scripts/check.ps1", "stop", "hook"] }] }
    ]
  }
}
```

Claude Code finds skills in `.claude/skills/`. Link the one copy instead of making a second: `ln -s ../../.agents/skills/workspace-that-learns .claude/skills/workspace-that-learns`. Where links are not allowed, as on many Windows computers, leave it: the start page leads to the skill.

## Codex and the ChatGPT desktop app

`.codex/hooks.json`, for every system:

```json
{
  "hooks": {
    "SessionStart": [
      { "hooks": [{ "type": "command", "timeout": 30, "command": "d=$PWD; while [ -n \"$d\" ]; do f=$d/.agents/skills/workspace-that-learns/scripts/check.sh; if [ -f \"$f\" ]; then exec sh \"$f\" start hook; fi; d=${d%/*}; done", "commandWindows": "powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/workspace-that-learns/scripts/check.ps1 start hook" }] }
    ],
    "Stop": [
      { "hooks": [{ "type": "command", "timeout": 30, "command": "d=$PWD; while [ -n \"$d\" ]; do f=$d/.agents/skills/workspace-that-learns/scripts/check.sh; if [ -f \"$f\" ]; then exec sh \"$f\" stop hook; fi; d=${d%/*}; done", "commandWindows": "powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/workspace-that-learns/scripts/check.ps1 stop hook" }] }
    ]
  }
}
```

The person has to look at new hooks once and trust them (`/hooks`). `.agents/` and `.codex/` are locked for writing by default, so a change to a skill asks them as well. That is right: both decide what later chats do.

## Any other app

Look up its hooks in its own documentation of today; names and formats change. You need an event when a session begins, whose output reaches the agent, and one when a turn ends, which can send the agent back once with a reason. `start hook` prints plain text. `stop hook` prints nothing, or `{"decision": "block", "reason": "…"}`. If the app wants another shape, put a small adapter beside the check and note it in `memory/changes.md`.

No hooks at all, or the app refuses to let you write its settings? Do not look for a way around it. The line on the start page is enough for the beginning of a chat. Tell the person in one sentence what is missing and what they can say to get it, and be stricter with yourself about saving. If the start page itself was refused, nothing leads the next chat to the notes: give them the sentence to begin with, "Read memory/now.md first."
