// What the check has to notice, tried on made-up folders. Run: node --test
// CHECK_WITH says which program is tried: sh (default), another shell such as dash, or powershell / pwsh for check.ps1.
import { after, test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const skill = path.join(path.dirname(fileURLToPath(import.meta.url)), "../skills/workspace-that-learns");
const shell = process.env.CHECK_WITH || "sh";
const windows = /^(powershell|pwsh)$/.test(shell);
const inSkill = "skills/workspace-that-learns/scripts/" + (windows ? "check.ps1" : "check.sh");
const made = [];
after(() => made.forEach((folder) => rmSync(folder, { recursive: true, force: true, maxRetries: 5 })));

/** The mark that both programs have to give: the first 12 signs of the SHA-256 of a file without its carriage returns. */
const markOf = (content) => createHash("sha256").update(Buffer.from(content).filter((byte) => byte !== 13)).digest("hex").slice(0, 12);

/** A small workspace on disk. Every file is an hour old, so that nothing counts as "just changed" by accident. */
function place(files = {}, { skillIn = ".agents" } = {}) {
  const root = mkdtempSync(path.join(tmpdir(), "a place "));
  made.push(root);
  cpSync(skill, path.join(root, skillIn, "skills/workspace-that-learns"), { recursive: true });
  const all = {
    "AGENTS.md": "# Mina's school folder\n\nThe notes about classes, bills and people are in memory: classes.md, bills.md.\n",
    "memory/now.md": "# Now\nNext: the outline for Writing.\n",
    "timetable.txt": "Mon Writing B12\n",
    ...files,
  };
  for (const [name, text] of Object.entries(all)) if (text !== null) write(root, name, text, 60);
  return root;
}
function write(root, name, text, minutesAgo = 0) {
  const file = path.join(root, name);
  mkdirSync(path.dirname(file), { recursive: true });
  writeFileSync(file, text);
  age(root, name, minutesAgo);
}
function age(root, name, minutesAgo) {
  const when = Date.now() / 1000 - minutesAgo * 60;
  utimesSync(path.join(root, name), when, when);
}
const plain = { MEMORY: "", CLAUDE_PROJECT_DIR: "" };
function start(program, words, options) {
  const all = windows ? ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", program, ...words] : [program.replaceAll("\\", "/"), ...words];
  const done = spawnSync(shell, all, { encoding: "utf8", timeout: 60_000, ...options, env: { ...process.env, ...plain, ...options.env } });
  return { code: done.status, out: done.stdout.replaceAll("\r\n", "\n"), err: done.stderr };
}
const run = (root, words, { input = "", cwd = root, env = {}, skillIn = ".agents" } = {}) => start(path.join(root, skillIn, inSkill), words, { cwd, input, env });
const note = (...sources) => `---\nrests on:\n${sources.map((name) => `  - ${name}\n`).join("")}---\n# Classes\nWriting is in room B12.\n`;
const compared = (name, content) => `${name} | ${markOf(content)}`;
const TIMETABLE = "Mon Writing B12\n";

test("a note that matches its sources is quiet, and the check says that it looked", () => {
  const root = place({ "memory/classes.md": note(compared("timetable.txt", TIMETABLE)) });
  const { code, out, err } = run(root, ["check"]);
  assert.equal(code, 0, out + err);
  assert.match(out, /^Workspace check: nothing needs a look/);
});

test("a note is reported with the name of the source that changed, and with the mark of today", () => {
  const root = place({
    "memory/classes.md": note(compared("timetable.txt", TIMETABLE), compared("class messages.txt", "Writing stays in B12.\n")),
    "class messages.txt": "From Monday Writing is in C04.\n",
  });
  const { code, out } = run(root, ["check"]);
  assert.equal(code, 1);
  assert.match(out, new RegExp(`memory/classes\\.md: "class messages\\.txt" has changed since this was written \\(now ${markOf("From Monday Writing is in C04.\n")}\\)`));
  assert.doesNotMatch(out, /"timetable\.txt" has changed/);
});

test("the mark from the report, written behind the name, makes the note quiet again", () => {
  const root = place({ "memory/classes.md": note(compared("timetable.txt", "an older timetable")) });
  const mark = run(root, ["check"]).out.match(/\(now ([0-9a-f]{12})\)/)[1];
  write(root, "memory/classes.md", note(`timetable.txt | ${mark}`), 60);
  assert.equal(run(root, ["check"]).code, 0);
});

test("a source that is gone is reported as gone, not as changed", () => {
  const root = place({ "memory/classes.md": note("old timetable.txt | 0123456789ab") });
  const { code, out } = run(root, ["check"]);
  assert.equal(code, 1);
  assert.match(out, /memory\/classes\.md: "old timetable\.txt" is not there any more/);
});

test("a note that was never compared with its source is reported", () => {
  const root = place({ "memory/classes.md": note("timetable.txt") });
  assert.match(run(root, ["check"]).out, new RegExp(`memory/classes\\.md: never compared with "timetable\\.txt" \\(now ${markOf(TIMETABLE)}\\)`));
});

test("`marks` gives the lines for a new note, before it is written", () => {
  const root = place({ "class messages.txt": "hello\n" });
  const { code, out } = run(root, ["marks", "timetable.txt", "class messages.txt"]);
  assert.equal(code, 0);
  assert.equal(out, `timetable.txt | ${markOf(TIMETABLE)}\nclass messages.txt | ${markOf("hello\n")}\n`);
});

test("`marks` also works on the first day, before there is a now.md", () => {
  const root = place({ "AGENTS.md": null, "memory/now.md": null });
  assert.equal(run(root, ["marks", "timetable.txt"]).out, `timetable.txt | ${markOf(TIMETABLE)}\n`);
});

test("a folder as a source counts when a paper comes or goes, and not when one is edited", () => {
  const names = markOf("./deep/two.txt\n./one.txt\n");
  const root = place({ "memory/classes.md": note(`homework | ${names}`), "homework/one.txt": "essay\n", "homework/deep/two.txt": "x", "homework/.hidden": "x" });
  assert.equal(run(root, ["check"]).code, 0, run(root, ["check"]).out);
  write(root, "homework/one.txt", "essay, 300 words\n", 60);
  assert.equal(run(root, ["check"]).code, 0);
  write(root, "homework/three.txt", "grammar\n", 60);
  assert.match(run(root, ["check"]).out, /"homework" has changed/);
});

test("a note can rest on the whole place: a new paper counts, a new note does not", () => {
  const root = place();
  const line = run(root, ["marks", "."]).out.trim();
  write(root, "memory/classes.md", note(line), 60);
  assert.equal(run(root, ["check"]).code, 0, run(root, ["check"]).out);
  write(root, "IMG_2240.txt", "an old photo, moved here today", 9000);
  assert.match(run(root, ["check"]).out, /memory\/classes\.md: "\." has changed/);
});

test("a source may be a web page, if the note says when to look again", () => {
  const page = "https://example.org/prices";
  const without = place({ "memory/classes.md": note(page) });
  assert.match(run(without, ["check"]).out, /memory\/classes\.md: "https:\/\/example\.org\/prices" is a web page, so this note needs a "look again" day/);
  const later = place({ "memory/classes.md": `${note(page)}Look again on 2999-01-01.\n` });
  assert.equal(run(later, ["check"]).code, 0);
});

test("line ends of another system are not a change", () => {
  const two = "Mon Writing B12\nTue Grammar B12\n";
  const root = place({ "memory/classes.md": note(compared("timetable.txt", two)).replaceAll("\n", "\r\n"), "timetable.txt": two.replaceAll("\n", "\r\n") });
  assert.equal(run(root, ["check"]).code, 0, run(root, ["check"]).out);
});

test("a photo is read whole, also where the language of the computer is set to UTF-8", () => {
  const photo = Buffer.from([0xff, 0xd8, 0xff, 13, 10, 0, 1, 2, 3, 0xfe]);
  const root = place({ "memory/classes.md": note(compared("board.jpg", photo)), "board.jpg": photo });
  const env = { LC_ALL: "en_US.UTF-8", LANG: "en_US.UTF-8" };
  assert.equal(run(root, ["check"], { env }).code, 0, run(root, ["check"], { env }).out);
  write(root, "board.jpg", Buffer.concat([photo, Buffer.from([7])]), 60);
  assert.match(run(root, ["check"], { env }).out, /"board\.jpg" has changed/);
});

test("names and words in every alphabet come through whole", () => {
  const long = "អក្សរ ".repeat(120);
  const root = place({ "memory/classes.md": note(compared("កិច្ចការផ្ទះ.txt", "ក")), "កិច្ចការផ្ទះ.txt": "ខ", "memory/now.md": `# Now\n${long}ចប់\n` });
  const { out } = run(root, ["start"]);
  assert.match(out, /"កិច្ចការផ្ទះ\.txt" has changed/);
  assert.ok(out.includes(`${long}ចប់\n`), out);
});

test("a page that a Windows editor saved is read like any other, and a name may stand in quotes", () => {
  const root = place({ "memory/classes.md": `\ufeff${note('"timetable.txt"')}` });
  assert.match(run(root, ["check"]).out, /never compared with "timetable\.txt"/);
});

test("a day that has passed is reported with its place, a day to come is not", () => {
  const root = place({ "memory/bills.md": "# Bills\nInternet: 21 dollars, until 2020-10-20.\nRent: the same until 2999-01-01.\nPrices: look again on 2021-02-03\n" });
  const { code, out } = run(root, ["check"]);
  assert.equal(code, 1);
  assert.match(out, /memory\/bills\.md line 2: "until 2020-10-20" has passed/);
  assert.match(out, /memory\/bills\.md line 4: "look again on 2021-02-03" has come/);
  assert.doesNotMatch(out, /2999/);
});

test("on the day itself, `look again` is due and `until` still holds", () => {
  const now = new Date();
  const today = [now.getFullYear(), now.getMonth() + 1, now.getDate()].map((part) => String(part).padStart(2, "0")).join("-");
  const root = place({ "memory/bills.md": `Internet: until ${today}\nPrices: look again ${today}\n` });
  const { out } = run(root, ["check"]);
  assert.match(out, /look again/);
  assert.doesNotMatch(out, /until/);
});

test("a day that has passed counts on the start page too, and is history on the page of changes", () => {
  const root = place({
    "AGENTS.md": "# Place\n- Never touch the shop page, until 2020-03-12.\nSee memory/changes.md\n",
    "memory/changes.md": "- the old price held until 2020-03-12\nThe whole place: look again 2020-05-01\n",
  });
  const { out } = run(root, ["check"]);
  assert.match(out, /AGENTS\.md line 2: "until 2020-03-12" has passed/);
  assert.match(out, /memory\/changes\.md line 2: "look again 2020-05-01" has come/);
  assert.match(out, /^Workspace check: 2 things/);
});

test("the start page may not name a file that is gone", () => {
  const root = place({ "AGENTS.md": "# Place\nSee [the plan](docs/plan.md#today), `src/discount.js`, `notes.txt`, `old/` and `memory/sub`.\nAlso [the timetable](timetable.txt) and `timetable.txt`.\n" });
  const { out } = run(root, ["check"]);
  for (const name of ["docs/plan.md", "src/discount.js", "notes.txt", "old/", "memory/sub"]) assert.ok(out.includes(`AGENTS.md names "${name}", which is not there`), `${name}\n${out}`);
  assert.doesNotMatch(out, /timetable/);
});

test("commands, addresses, code and branches on the start page are not taken for files", () => {
  const root = place({ "AGENTS.md": "# Place\nRun `npm run check`, read <https://example.org/a.html>, open `src/*.js` or `$HOME/x.txt`.\nNo `Math.round`, `Node.js` 22, `application/json`, `origin/main`, `/api/users`, `@me/thing`, `--fix`, [mail](mailto:a@example.org), [up](#top).\n" });
  const { code, out } = run(root, ["check"]);
  assert.equal(code, 0, out);
});

test("a note that no page names is reported, because nobody will find it", () => {
  const root = place({ "memory/landlord.md": "# Landlord\nCall after six.\n" });
  assert.match(run(root, ["check"]).out, /memory\/landlord\.md is named on no page/);
  write(root, "AGENTS.md", "# Place\nSee memory/landlord.md\n", 60);
  assert.equal(run(root, ["check"]).code, 0);
});

test("a start page that has grown too long is reported", () => {
  const root = place({ "AGENTS.md": `# Place\n${"- a rule\n".repeat(200)}` });
  assert.match(run(root, ["check"]).out, /AGENTS\.md has 201 lines/);
});

test("a session starts with what needs a look and with where the work stands", () => {
  const root = place({ "memory/bills.md": "Internet until 2020-10-20\n" });
  const { code, out } = run(root, ["start"]);
  assert.equal(code, 0, "a start never fails, or the app would show an error");
  assert.match(out, /^Workspace check: 1 thing needs a look/);
  assert.match(out, /Next: the outline for Writing\./);
});

test("a long list is cut at the start, the rest is counted, and `check` shows all of it", () => {
  const root = place({ "memory/bills.md": Array.from({ length: 30 }, (_, n) => `Bill ${n} until 2020-10-20\n`).join("") });
  const { out } = run(root, ["start"]);
  assert.match(out, /^Workspace check: 30 things need a look/);
  assert.match(out, /and 22 more/);
  assert.ok(out.split("\n").length < 25, out);
  assert.equal(run(root, ["check"]).out.match(/has passed/g).length, 30);
});

test("a now.md that has grown into a diary is cut, and that is said", () => {
  const root = place({ "memory/now.md": Array.from({ length: 300 }, (_, n) => `Line ${n}.\n`).join("") });
  const { out } = run(root, ["start"]);
  assert.ok(out.includes("Line 59.\n") && !out.includes("Line 60."), out);
  assert.match(out, /memory\/now\.md goes on/);
});

test("work done after now.md was saved is named at the next start", () => {
  const root = place();
  for (const name of ["essay outline.txt", "b.txt", "c.txt", "d.txt", "e.txt"]) write(root, name, "1. cost\n", 10);
  assert.match(run(root, ["start"]).out, /changed after memory\/now\.md was saved: b\.txt, c\.txt, d\.txt and 2 more/);
});

test("files that arrived together, as in a copy or a clone, are not unsaved work", () => {
  const root = place();
  age(root, "memory/now.md", 10);
  age(root, "timetable.txt", 9.5);
  assert.equal(run(root, ["check"]).code, 0);
});

test("what programs made is not work: packages, hidden folders, and what Git ignores", () => {
  const root = place({ ".gitignore": "*.log\nout/\n" });
  spawnSync("git", ["init", "-q"], { cwd: root });
  for (const name of ["node_modules/thing/index.js", ".cache/x", "server.log", "out/page.html"]) write(root, name, "x", 0);
  assert.equal(run(root, ["check"]).code, 0, run(root, ["check"]).out);
  write(root, "essay.txt", "x", 0);
  assert.match(run(root, ["check"]).out, /was saved: essay\.txt\n/);
});

test("the end of a turn asks once for unsaved work, in words both apps understand", () => {
  const root = place();
  write(root, process.platform === "win32" ? "the best outline.txt" : 'the "best"\t\u0007outline.txt', "1. cost\n", 0);
  const first = run(root, ["stop", "hook"], { input: '{"hook_event_name":"Stop","stop_hook_active":false}' });
  assert.equal(first.code, 0, first.err);
  const answer = JSON.parse(first.out);
  assert.equal(answer.decision, "block");
  assert.match(answer.reason, /memory\/now\.md/);
  assert.match(answer.reason, /best/);
  assert.equal(run(root, ["stop", "hook"], { input: "{}" }).out, "", "not again a moment later");
});

test("the end of a turn is quiet when everything is saved, or when the app is already going on because of it", () => {
  const root = place();
  assert.equal(run(root, ["stop", "hook"], { input: "{}" }).out, "");
  write(root, "essay.txt", "new", 0);
  assert.equal(run(root, ["stop", "hook"], { input: '{"stop_hook_active": true}' }).out, "");
});

test("the end of a turn also names the note that the work has just made wrong", () => {
  const root = place({ "memory/classes.md": note(compared("timetable.txt", TIMETABLE)) });
  write(root, "timetable.txt", "Mon Writing C04\n", 0);
  const { reason } = JSON.parse(run(root, ["stop", "hook"], { input: "{}" }).out);
  assert.match(reason, /memory\/classes\.md: ["']timetable\.txt/);
  assert.ok(reason.includes(markOf("Mon Writing C04\n")), reason);
});

test("it changes nothing in the workspace, whatever it is asked and whatever stands in the notes", () => {
  const root = place({ "memory/classes.md": note("timetable.txt", "$(touch hacked).txt", "`touch hacked`", "x; touch hacked"), "memory/bills.md": "until 2020-01-01 $(touch hacked) `touch hacked`\n" });
  write(root, "essay.txt", "new", 0);
  const all = () => readdirSync(root, { recursive: true }).sort().map((name) => `${name} ${statSync(path.join(root, name)).mtimeMs}`);
  const before = all();
  for (const words of [["start"], ["start", "hook"], ["check"], ["marks", "timetable.txt"], ["stop", "hook"], ["what"]]) run(root, words, { input: "{}" });
  assert.deepEqual(all(), before);
});

test("a model that has not tried the rules is told so, and one that has is not", () => {
  const root = place({ "AGENTS.md": "# Place\n- Write short.\n\nTried with: claude-opus-5-6, gpt-6.3-astra\n" });
  const as = (model) => run(root, ["start", "hook"], { input: JSON.stringify({ hook_event_name: "SessionStart", model }) }).out;
  assert.match(as("claude-opus-6"), /claude-opus-6 has not tried the rules/);
  assert.doesNotMatch(as("claude-opus-5-6[1m]"), /has not tried/);
  assert.doesNotMatch(as("gpt-6.3-astra"), /has not tried/);
});

test("it finds the place from a folder below it", () => {
  const root = place({ "homework/writing/plan.txt": "x" });
  assert.match(run(root, ["start"], { cwd: path.join(root, "homework/writing") }).out, /Next: the outline for Writing/);
});

test("started by hand it looks at the folder it is started in, not at another one that is open in the app", () => {
  const open = place({ "memory/now.md": "# Now\nThe other folder.\n" });
  const root = place();
  const env = { CLAUDE_PROJECT_DIR: open };
  assert.match(run(root, ["start"], { env }).out, /the outline for Writing/);
  assert.match(run(root, ["start", "hook"], { env, input: "{}" }).out, /The other folder/);
});

test("the notes may live in another folder", () => {
  const root = place({ "AGENTS.md": "# Place\n", "memory/now.md": null, "docs/agents/now.md": "Next: ship it.\n" });
  assert.match(run(root, ["start"], { env: { MEMORY: "docs/agents" } }).out, /Next: ship it\./);
});

test("in a folder that was never set up it says so and does no harm", () => {
  const root = place({ "AGENTS.md": null, "memory/now.md": null });
  const { code, out } = run(root, ["start"]);
  assert.equal(code, 0);
  assert.match(out, /has no memory\/now\.md yet/);
  assert.equal(run(root, ["stop", "hook"], { input: "{}" }).out, "");
  assert.equal(existsSync(path.join(root, "memory")), false);
});

test("a wrong call is answered with how to call it, also from the program's own folder", () => {
  const root = place();
  for (const words of [[], ["what"], ["marks"], ["marks", "nothing.txt"]]) assert.equal(run(root, words).code, 2, words.join(" "));
  const own = path.join(root, ".agents/skills/workspace-that-learns");
  const { code, err } = start(path.join("scripts", path.basename(inSkill)), ["what"], { cwd: own });
  assert.equal(code, 2);
  assert.match(err, /marks <name>/);
});

test("a year of notes does not make the start of a session slow", () => {
  const files = {};
  const names = [];
  for (let n = 0; n < 100; n++) {
    names.push(`note-${n}.md`);
    for (const part of [0, 1, 2]) files[`papers/${n}/${part}.txt`] = `paper ${n} ${part}\n`.repeat(100);
    files[`memory/note-${n}.md`] = note(...[0, 1, 2].map((part) => compared(`papers/${n}/${part}.txt`, files[`papers/${n}/${part}.txt`])));
  }
  const root = place({ ...files, "AGENTS.md": `# Place\n${names.join(" ")}\n` });
  const began = Date.now();
  const { out } = run(root, ["start"]);
  assert.match(out, /^Workspace check: nothing needs a look/);
  assert.ok(Date.now() - began < 5_000, `${Date.now() - began} ms`);
});

test("the start page made from the template names every page that the first day leaves behind", () => {
  const page = readFileSync(path.join(skill, "assets/start-page.md"), "utf8");
  for (const name of ["memory/now.md", "memory/changes.md"]) assert.ok(page.includes(`\`${name}\``), name);
});

test("the README names every file of the skill, so that an agent can fetch them one by one", () => {
  const page = readFileSync(path.join(path.dirname(path.dirname(skill)), "README.md"), "utf8");
  const files = readdirSync(skill, { recursive: true, withFileTypes: true }).filter((entry) => entry.isFile() && !entry.name.startsWith("."));
  for (const { parentPath, name } of files) {
    const file = path.relative(skill, path.join(parentPath, name)).replaceAll("\\", "/");
    assert.ok(page.includes(`\`${file}\``), file);
  }
  assert.match(page, new RegExp(`${["no", "one", "two", "three", "four", "five", "six", "seven", "eight"][files.length]} text files`));
});

/** The hook commands exactly as references/connect.md tells an agent to write them down: Claude Code, Claude Code on Windows, Codex. */
function hooks() {
  const page = readFileSync(path.join(skill, "references/connect.md"), "utf8");
  const blocks = [...page.matchAll(/^```json\r?\n([\s\S]*?)^```\r?$/gm)].map((block) => JSON.parse(block[1]));
  return blocks.map(({ hooks }) => ({ start: hooks.SessionStart[0].hooks[0], stop: hooks.Stop[0].hooks[0] }));
}
const HOOK_INPUT = JSON.stringify({ hook_event_name: "any", model: "some-model", stop_hook_active: false });
const answer = (done) => ({ code: done.status, out: done.stdout, err: done.stderr });
const asShell = (command, cwd, env = {}) => answer(spawnSync("sh", ["-c", command], { cwd, input: HOOK_INPUT, encoding: "utf8", env: { ...process.env, ...plain, ...env } }));

test("the commands in connect.md work as they stand there, also from a folder below", { skip: windows && "for sh" }, () => {
  const [claude, , codex] = hooks();
  const root = place({ "homework/plan.txt": "x" });
  write(root, "essay.txt", "new", 0);
  for (const cwd of [root, path.join(root, "homework")]) {
    for (const [{ command }, env] of [[claude.start, { CLAUDE_PROJECT_DIR: root }], [codex.start, {}]]) {
      const { code, out, err } = asShell(command, cwd, env);
      assert.equal(code, 0, err);
      assert.match(out, /Next: the outline for Writing/);
    }
  }
  assert.equal(JSON.parse(asShell(claude.stop.command, root, { CLAUDE_PROJECT_DIR: root }).out).decision, "block");
});

test("the command for Codex finds a workspace inside a bigger one, and is quiet where there is none", { skip: windows && "for sh" }, () => {
  const { start: begin, stop } = hooks()[2];
  const big = mkdtempSync(path.join(tmpdir(), "a bigger place "));
  made.push(big);
  cpSync(place({ "deep/x.txt": "x" }), path.join(big, "school"), { recursive: true, preserveTimestamps: true });
  assert.match(asShell(begin.command, path.join(big, "school/deep")).out, /Next: the outline for Writing/);
  const nowhere = asShell(stop.command, big);
  assert.deepEqual([nowhere.code, nowhere.out], [0, ""]);
});

test("the Windows commands in connect.md work as they stand there", { skip: process.platform !== "win32" && "for Windows" }, () => {
  const [, claude, codex] = hooks();
  const [root, second] = [place(), place()];
  for (const each of [root, second]) write(each, "essay.txt", "new", 0);
  const env = { ...process.env, ...plain };
  const inClaude = ({ command, args }) =>
    answer(spawnSync(command, args.map((word) => word.replace("${CLAUDE_PROJECT_DIR}", root)), { cwd: tmpdir(), input: HOOK_INPUT, encoding: "utf8", env: { ...env, CLAUDE_PROJECT_DIR: root } }));
  const inCodex = ({ commandWindows }) => answer(spawnSync(commandWindows, { shell: true, cwd: second, input: HOOK_INPUT, encoding: "utf8", env }));
  for (const { code, out, err } of [inClaude(claude.start), inCodex(codex.start)]) {
    assert.equal(code, 0, err);
    assert.match(out, /Next: the outline for Writing/);
  }
  for (const { out } of [inClaude(claude.stop), inCodex(codex.stop)]) assert.equal(JSON.parse(out).decision, "block");
});

test("it also works from the folder where Claude Code keeps skills, and names itself where it really lies", () => {
  const root = place({ "memory/bills.md": "until 2020-10-20\n".repeat(9) }, { skillIn: ".claude" });
  assert.match(run(root, ["start"], { skillIn: ".claude" }).out, /\.claude[\\/]skills[\\/]workspace-that-learns[\\/]scripts[\\/]check\.(sh|ps1)"? check\)/);
});
