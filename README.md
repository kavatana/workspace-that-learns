# A workspace that learns

You open a new chat with your AI agent, and you explain it all again: who you are, what you want, what is finished, and what you already corrected last week.

This skill puts all of that into the folder you work in, and keeps it true. The chat may forget. The folder does not.

Open a folder in an agent that works with files on your computer, such as Claude Code, Codex or the ChatGPT desktop app, and send it this:

```text
Make this folder a workspace that learns. Use the skill at https://github.com/kavatana/workspace-that-learns
```

That is all you have to do. No prompt to learn, no template to fill in.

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
- It sends nothing anywhere, and it changes no file. It is a short [shell script](skills/workspace-that-learns/scripts/check.sh) that you can read, with a [twin for Windows](skills/workspace-that-learns/scripts/check.ps1).
- It does not copy passwords or PINs into notes.
- It does not switch itself on. Your app asks you once whether the check may run by itself.

## If you are the agent

The person wants the folder that is open now to become a workspace that learns.

1. Copy the folder `skills/workspace-that-learns` of this repository to `.agents/skills/workspace-that-learns` in the person's folder. `npx skills add kavatana/workspace-that-learns` does it, and so does cloning the repository into a temporary folder and copying that one folder. Leave the rest of the repository out.
2. Read its `SKILL.md`, then follow `references/first-day.md`.

## Install it by hand

```sh
npx skills add kavatana/workspace-that-learns
```

or `gh skill install kavatana/workspace-that-learns`. Then ask your agent to use it.

## Tests

`node --test` runs the check against made-up folders: changed sources, passed days, lost files, unsaved work, a year of notes, and notes that try to run a command. GitHub runs the same tests on Linux, macOS and Windows for every change.

## Who made it

I am [Ka Vatana](https://kavatana.me), a software engineer in Phnom Penh. My own projects are built with agents, each in a folder of its own. The method here is what those folders taught me.

MIT license. Change it, and let your agent change it.
