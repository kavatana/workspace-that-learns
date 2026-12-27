# A workspace that learns

You open a new chat with your AI agent, and you explain it all again: who you are, what you want, what is finished, and what you already corrected last week.

This skill puts all of that into the folder you work in, and keeps it true. The chat may forget. The folder does not.

Open a folder in an agent that works with files on your computer, such as Claude Code, Codex or the ChatGPT desktop app, and send it this:

```text
Make this folder a workspace that learns. Use the skill at https://github.com/kavatana/workspace-that-learns
```

No prompt to learn, no template to fill in. Your app may ask you to allow a step or two, such as writing the start page or running the small check. If it refuses one, your agent tells you what is missing and what you can say.

## What is different afterwards

- **You start with what you want.** A new chat, or another agent, finds out by itself where the work stands.
- **You correct something once.** The agent changes the thing in the folder that let the mistake happen, not only the answer in front of you.
- **Old notes are noticed.** Every note names the papers it rests on. When a timetable, a price or a line of code changes, the note is reported and put right.
- **The rules get better, not longer.** A rule leaves when its reason is gone, when a template or a test does its work, or when a stronger model does not need it.
- **It grows with your work.** A job that comes back becomes a skill. A skill that falls short is mended on the spot, and that includes this one.

## What it looks like

```text
your folder
├── AGENTS.md            the start page that every agent reads first
├── memory/              what is known, in plain text that you can open and read
│   ├── now.md           where the work stands: decided, open, next
│   ├── classes.md       one page for each subject, with the papers it rests on
│   └── changes.md       what changed in this workspace, and why
└── .agents/skills/      how the work that comes back is done here
```

A small program looks at the notes when a chat begins. It reads and compares. It decides nothing:

```text
Workspace check: 2 things need a look.
- memory/classes.md: "class messages.txt" has changed since this was written (now 7ae33bf50d14)
- memory/bills.md line 2: "until 2026-10-20" has passed
```

The agent reads the source, corrects the note, and goes on with what you asked for.

## What it does not do

- It does not move, change or delete your own files.
- The check sends nothing anywhere, and it changes none of your files. It is a short [shell script](skills/workspace-that-learns/scripts/check.sh) that you can read, with a [twin for Windows](skills/workspace-that-learns/scripts/check.ps1).
- It does not copy passwords or PINs into notes.
- It does not switch itself on. The check runs by itself only when your app lets it, and that is your decision.

## If you are the agent

The person wants the folder that is open now to become a workspace that learns.

1. Get the skill into `.agents/skills/workspace-that-learns` in the person's folder. It is only the folder `skills/workspace-that-learns` of this repository, six text files. Nothing has to be installed for it: `curl --create-dirs` can fetch each one from `https://raw.githubusercontent.com/kavatana/workspace-that-learns/main/skills/workspace-that-learns/`, namely `SKILL.md`, `references/first-day.md`, `references/connect.md`, `assets/start-page.md`, `scripts/check.sh` and `scripts/check.ps1`. A clone in a temporary folder does it as well, and so does a copy that is already on the person's computer.
2. Read its `SKILL.md`, then follow `references/first-day.md`. It has you set up the place before you open the person's papers. Keep that order.

## Install it by hand

```sh
npx skills add kavatana/workspace-that-learns
```

or, with the GitHub command line:

```sh
gh skill install kavatana/workspace-that-learns workspace-that-learns --agent codex --scope project
```

Both put it into `.agents/skills`, where every agent can reach it. Then send your agent this: "Make this folder a workspace that learns."

## Tests

`node --test` runs the check against made-up folders: changed sources, passed days, lost files, unsaved work, a year of notes, and notes that try to run a command. GitHub runs the same tests on Linux, macOS and Windows for every change.

## Who made it

I am [Ka Vatana](https://kavatana.me), a software engineer in Phnom Penh. My own projects are built with agents, each in a folder of its own. The method here is what those folders taught me.

MIT license. Change it, and let your agent change it.
