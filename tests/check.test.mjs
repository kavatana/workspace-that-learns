// What the check has to notice, tried on made-up folders. Run: node --test
import { after, test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const skill = path.join(path.dirname(fileURLToPath(import.meta.url)), "../skills/workspace-that-learns");
const made = [];
after(() => made.forEach((folder) => rmSync(folder, { recursive: true, force: true })));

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
const read = (root, name) => readFileSync(path.join(root, name), "utf8");
function run(root, words, { input = "", cwd = root, env = {}, skillIn = ".agents" } = {}) {
  const program = path.join(root, skillIn, "skills/workspace-that-learns/scripts/check.sh");
  const done = spawnSync("sh", [program, ...words], { cwd, input, encoding: "utf8", timeout: 20_000, env: { ...process.env, MEMORY: "", CLAUDE_PROJECT_DIR: "", ...env } });
  return { code: done.status, out: done.stdout, err: done.stderr };
}
const note = (...sources) => `---\nrests on:\n${sources.map((name) => `  - ${name}\n`).join("")}---\n# Classes\nWriting is in room B12.\n`;

test("a note that matches its sources is quiet, and the check says that it looked", () => {
  const root = place({ "memory/classes.md": note("timetable.txt") });
  assert.equal(run(root, ["seal", "memory/classes.md"]).code, 0);
  const { code, out } = run(root, ["check"]);
  assert.equal(code, 0);
  assert.match(out, /^Workspace check: nothing needs a look/);
});

test("a note is reported, with the name of the source that changed", () => {
  const root = place({ "memory/classes.md": note("timetable.txt", "class messages.txt"), "class messages.txt": "Writing stays in B12.\n" });
  run(root, ["seal", "memory/classes.md"]);
  write(root, "class messages.txt", "From Monday Writing is in C04.\n", 60);
  const { code, out } = run(root, ["check"]);
  assert.equal(code, 1);
  assert.match(out, /memory\/classes\.md: "class messages\.txt" has changed/);
  assert.doesNotMatch(out, /"timetable\.txt" has changed/);
});

test("sealing again after the note was put right makes it quiet, and keeps the note's words", () => {
  const root = place({ "memory/classes.md": note("timetable.txt") });
  run(root, ["seal", "memory/classes.md"]);
  write(root, "timetable.txt", "Mon Writing C04\n", 60);
  assert.equal(run(root, ["check"]).code, 1);
  write(root, "memory/classes.md", read(root, "memory/classes.md").replace("B12", "C04"), 60);
  run(root, ["seal", "memory/classes.md"]);
  assert.equal(run(root, ["check"]).code, 0);
  assert.match(read(root, "memory/classes.md"), /^---\nrests on:\n  - timetable\.txt \| [0-9a-f]{12}\n---\n# Classes\nWriting is in room C04\.\n$/);
});

test("a source that is gone is reported as gone, not as changed", () => {
  const root = place({ "memory/classes.md": note("old timetable.txt") });
  const { code, out } = run(root, ["check"]);
  assert.equal(code, 1);
  assert.match(out, /memory\/classes\.md: "old timetable\.txt" is not there any more/);
});

test("a note that was never compared with its source is reported", () => {
  const root = place({ "memory/classes.md": note("timetable.txt") });
  assert.match(run(root, ["check"]).out, /memory\/classes\.md: never compared with "timetable\.txt"/);
});

test("a folder as a source counts when a paper is added, and not when one is edited", () => {
  const root = place({ "memory/classes.md": note("homework"), "homework/one.txt": "essay\n" });
  run(root, ["seal", "memory/classes.md"]);
  write(root, "homework/one.txt", "essay, 300 words\n", 60);
  assert.equal(run(root, ["check"]).code, 0);
  write(root, "homework/two.txt", "grammar\n", 60);
  assert.match(run(root, ["check"]).out, /"homework" has changed/);
});

test("a source may be a web page, if the note says when to look again", () => {
  const page = "https://example.org/prices";
  const without = place({ "memory/classes.md": note(page) });
  assert.match(run(without, ["check"]).out, /memory\/classes\.md: rests on a web page and has no "look again" day/);
  const later = place({ "memory/classes.md": `${note(page)}Look again 2999-01-01.\n` });
  assert.equal(run(later, ["check"]).code, 0);
});

test("line ends of another system are not a change", () => {
  const root = place({ "memory/classes.md": note("timetable.txt"), "timetable.txt": "Mon Writing B12\nTue Grammar B12\n" });
  run(root, ["seal", "memory/classes.md"]);
  write(root, "timetable.txt", "Mon Writing B12\r\nTue Grammar B12\r\n", 60);
  assert.equal(run(root, ["check"]).code, 0);
});

test("a day that has passed is reported with its place, a day to come is not", () => {
  const root = place({ "memory/bills.md": "# Bills\nInternet: 21 dollars, until 2020-10-20.\nRent: the same until 2999-01-01.\nPrices: look again 2021-02-03\n" });
  const { code, out } = run(root, ["check"]);
  assert.equal(code, 1);
  assert.match(out, /memory\/bills\.md line 2: "until 2020-10-20" has passed/);
  assert.match(out, /memory\/bills\.md line 4: "look again 2021-02-03" has passed/);
  assert.doesNotMatch(out, /2999/);
});

test("a day that has passed counts on the start page too", () => {
  const root = place({ "AGENTS.md": "# Place\n- Never touch the shop page, until 2020-03-12.\n" });
  assert.match(run(root, ["check"]).out, /AGENTS\.md line 2: "until 2020-03-12" has passed/);
});

test("the start page may not name a file that is gone; commands and addresses are left alone", () => {
  const root = place({ "AGENTS.md": "# Place\nSee [the plan](docs/plan.md), `src/discount.js` and `timetable.txt`.\nRun `npm run check`, read <https://example.org/a.html>, open `src/*.js` or `$HOME/x.txt`.\n" });
  const { out } = run(root, ["check"]);
  assert.match(out, /AGENTS\.md names "docs\/plan\.md", which is not there/);
  assert.match(out, /AGENTS\.md names "src\/discount\.js", which is not there/);
  assert.doesNotMatch(out, /timetable|npm|example|\*|HOME/);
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
  assert.equal(code, 0, "a start never fails, or the app would not open");
  assert.match(out, /^Workspace check: 1 thing needs a look/);
  assert.match(out, /Next: the outline for Writing\./);
});

test("a long list is cut, and the number that is left out is said", () => {
  const root = place({ "memory/bills.md": Array.from({ length: 30 }, (_, n) => `Bill ${n} until 2020-10-20\n`).join("") });
  const { out } = run(root, ["start"]);
  assert.match(out, /^Workspace check: 30 things need a look/);
  assert.match(out, /and 22 more/);
  assert.ok(out.split("\n").length < 25, out);
});

test("work done after now.md was saved is named at the next start", () => {
  const root = place();
  write(root, "essay outline.txt", "1. cost\n", 10);
  assert.match(run(root, ["start"]).out, /changed after memory\/now\.md was saved: essay outline\.txt/);
});

test("files that arrived together, as in a copy or a clone, are not unsaved work", () => {
  const root = place();
  age(root, "memory/now.md", 10);
  age(root, "timetable.txt", 9.5);
  assert.equal(run(root, ["check"]).code, 0);
});

test("folders full of other people's files are not searched", () => {
  const root = place();
  write(root, "node_modules/thing/index.js", "x", 0);
  write(root, ".git/index", "x", 0);
  assert.equal(run(root, ["check"]).code, 0);
});

test("the end of a turn asks once for unsaved work, in words both apps understand", () => {
  const root = place();
  write(root, 'the "best" outline.txt', "1. cost\n", 0);
  const first = run(root, ["stop", "hook"], { input: '{"hook_event_name":"Stop","stop_hook_active":false}' });
  assert.equal(first.code, 0);
  const answer = JSON.parse(first.out);
  assert.equal(answer.decision, "block");
  assert.match(answer.reason, /memory\/now\.md/);
  assert.match(answer.reason, /best/);
  assert.equal(run(root, ["stop", "hook"], { input: "{}" }).out, "", "not again a moment later");
});

test("the reminder leaves no file behind in the workspace, and names the program where it really lies", () => {
  const root = place({}, { skillIn: ".claude" });
  write(root, "essay.txt", "new", 0);
  const before = readdirSync(path.join(root, "memory"));
  const { reason } = JSON.parse(run(root, ["stop", "hook"], { input: "{}", skillIn: ".claude" }).out);
  assert.match(reason, /sh \.claude\/skills\/workspace-that-learns\/scripts\/check\.sh saved/);
  assert.deepEqual(readdirSync(path.join(root, "memory")), before);
});

test("called from its own folder, it still knows how it is called", () => {
  const root = place();
  const own = path.join(root, ".agents/skills/workspace-that-learns");
  const wrong = spawnSync("sh", ["scripts/check.sh", "what"], { cwd: own, encoding: "utf8", env: { ...process.env, MEMORY: "", CLAUDE_PROJECT_DIR: "" } });
  assert.equal(wrong.status, 2);
  assert.match(wrong.stderr, /check\.sh seal <note>/);
});

test("the end of a turn is quiet when everything is saved, or when the app is already going on because of it", () => {
  const root = place();
  assert.equal(run(root, ["stop", "hook"], { input: "{}" }).out, "");
  write(root, "essay.txt", "new", 0);
  assert.equal(run(root, ["stop", "hook"], { input: '{"stop_hook_active": true}' }).out, "");
});

test("the end of a turn also names the note that the work has just made wrong", () => {
  const root = place({ "memory/classes.md": note("timetable.txt") });
  run(root, ["seal", "memory/classes.md"]);
  write(root, "timetable.txt", "Mon Writing C04\n", 0);
  assert.match(JSON.parse(run(root, ["stop", "hook"], { input: "{}" }).out).reason, /memory\/classes\.md/);
});

test("`saved` says that there is nothing to add", () => {
  const root = place();
  write(root, "essay.txt", "new", 5);
  assert.equal(run(root, ["check"]).code, 1);
  assert.equal(run(root, ["saved"]).code, 0);
  assert.equal(run(root, ["check"]).code, 0);
  assert.equal(read(root, "memory/now.md"), "# Now\nNext: the outline for Writing.\n");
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

test("a wrong call is answered with how to call it", () => {
  const root = place();
  for (const words of [[], ["what"], ["seal"], ["seal", "memory/nothing.md"], ["seal", "timetable.txt"]]) assert.equal(run(root, words).code, 2, words.join(" "));
});

test("it only reads: a note cannot make it run a command", () => {
  const root = place({ "memory/classes.md": note("$(touch hacked).txt", "`touch hacked`", "x; touch hacked"), "memory/bills.md": "until 2020-01-01 $(touch hacked) `touch hacked`\n" });
  run(root, ["start"]);
  run(root, ["seal", "memory/classes.md"]);
  run(root, ["stop", "hook"], { input: "{}" });
  assert.equal(existsSync(path.join(root, "hacked")), false);
});

/** The hook commands exactly as references/connect.md tells an agent to write them down. */
function commands() {
  const page = readFileSync(path.join(skill, "references/connect.md"), "utf8");
  const blocks = [...page.matchAll(/^```json\n([\s\S]*?)^```$/gm)].map((block) => JSON.parse(block[1]));
  return blocks.map(({ hooks }) => ({ start: hooks.SessionStart[0].hooks[0].command, stop: hooks.Stop[0].hooks[0].command }));
}
const asHook = (command, cwd, env = {}) => {
  const input = JSON.stringify({ hook_event_name: "any", model: "some-model", stop_hook_active: false });
  const done = spawnSync("sh", ["-c", command], { cwd, input, encoding: "utf8", env: { ...process.env, MEMORY: "", CLAUDE_PROJECT_DIR: "", ...env } });
  return { code: done.status, out: done.stdout, err: done.stderr };
};

test("the commands in connect.md work as they stand there, also from a folder below", () => {
  const [claude, codex] = commands();
  const root = place({ "homework/plan.txt": "x" });
  spawnSync("git", ["init", "-q"], { cwd: root });
  write(root, "essay.txt", "new", 0);
  for (const cwd of [root, path.join(root, "homework")]) {
    for (const [command, env] of [[claude.start, { CLAUDE_PROJECT_DIR: root }], [codex.start, {}]]) {
      const { code, out, err } = asHook(command, cwd, env);
      assert.equal(code, 0, err);
      assert.match(out, /Next: the outline for Writing/);
    }
  }
  assert.equal(JSON.parse(asHook(claude.stop, root, { CLAUDE_PROJECT_DIR: root }).out).decision, "block");
});

test("the command for Codex also finds a workspace that lies inside a bigger repository", () => {
  const { start, stop } = commands()[1];
  const big = mkdtempSync(path.join(tmpdir(), "a bigger place "));
  made.push(big);
  spawnSync("git", ["init", "-q"], { cwd: big });
  const root = place();
  cpSync(root, path.join(big, "school"), { recursive: true, preserveTimestamps: true });
  assert.match(asHook(start, path.join(big, "school")).out, /Next: the outline for Writing/);
  const nowhere = asHook(stop, big);
  assert.deepEqual([nowhere.code, nowhere.out], [0, ""], "where there is no workspace it stays quiet");
});

test("it also works from the folder where Claude Code keeps skills", () => {
  const root = place({}, { skillIn: ".claude" });
  assert.match(run(root, ["start"], { skillIn: ".claude" }).out, /Next: the outline for Writing/);
});
