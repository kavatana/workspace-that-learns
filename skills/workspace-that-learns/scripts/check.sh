#!/bin/sh
# Says which notes of a workspace need a second look, and where the work stands.
# It reads text files. It never runs, sends or deletes anything that it finds in them.
#
#   sh check.sh start          for a new session: what needs a look, then memory/now.md
#   sh check.sh check          only what needs a look; exit code 1 when there is something
#   sh check.sh seal <note>    after comparing a note with its sources: remember what they look like now
#   sh check.sh saved          memory/now.md is still right, nothing to add
#   sh check.sh stop hook      for the app's stop event: one reminder when work was not written down
#
# (`start hook` in an app's start event also reads which model is working.)
#
# A note says what it rests on. `seal` writes a short fingerprint behind each name, and when a source changes, the note
# is reported until somebody has read both again:
#
#   ---
#   rests on:
#     - timetable.txt | 3f9c0a1b22de
#     - messages/class.txt | 90be1f0c55a1
#   ---
#
# Anywhere in a note, "until 2026-10-20" and "look again 2027-01-15" are reported once that day has passed.
# The notes live in memory/. For another folder, set MEMORY: MEMORY=docs/agents sh check.sh start

PATH=/usr/bin:/bin:$PATH # on Windows, other programs are also called find and sort
command=${1:-}
memory=${MEMORY:-memory}
input=
if [ "${2:-}" = hook ] && [ ! -t 0 ]; then input=$(cat); fi

me=$(cd "$(dirname "$0")" && pwd -P)/${0##*/}

# The place is the nearest folder, from here upwards, that holds the notes.
cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null || exit 0
here=$PWD
while [ ! -f "$memory/now.md" ] && [ "$PWD" != / ]; do cd .. || break; done
if [ ! -f "$memory/now.md" ]; then
  [ "$command" = stop ] && exit 0
  echo "Workspace check: $here has no $memory/now.md yet. First day here: read references/first-day.md of the skill workspace-that-learns."
  [ "$command" = start ] && exit 0
  exit 2
fi

top=$(pwd -P)
case $me in "$top"/*) call="sh ${me#"$top"/}" ;; *) call="sh \"$me\"" ;; esac

usage() {
  sed -n '5,11p' "$me" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

short_sum() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum; else shasum -a 256; fi | cut -c1-12
}

# A file counts by its words (not by its line ends), a folder by the names of the files in it.
fingerprint() {
  if [ -d "$1" ]; then
    (cd "$1" && find . -name '.?*' -prune -o -type f -print | LC_ALL=C sort) | short_sum
  else
    tr -d '\r' <"$1" | short_sum
  fi
}

# The lines under "rests on:" in the front matter of a note.
sources() {
  tr -d '\r' <"$1" | awk '
    NR == 1 && $0 != "---" { exit }
    NR > 1 && $0 == "---" { exit }
    /^rests on:/ { on = 1; next }
    /^[^ \t-]/ { on = 0 }
    on && /^[ \t]*- / { sub(/^[ \t]*- +/, ""); print }'
}

notes() {
  find "$memory" -type f -name '*.md' | LC_ALL=C sort
}

changed_sources() {
  sources "$1" | while IFS= read -r line; do
    case $line in
      *' | '*) name=${line%" | "*} mark=${line##*" | "} ;;
      *) name=$line mark= ;;
    esac
    case $name in
      http://* | https://*)
        grep -Eiq 'look again:? +[0-9]{4}-[0-9]{2}-[0-9]{2}' "$1" || echo "$1: rests on a web page and has no \"look again\" day"
        continue
        ;;
    esac
    if [ ! -e "$name" ]; then
      echo "$1: \"$name\" is not there any more"
    elif [ -z "$mark" ]; then
      echo "$1: never compared with \"$name\" (compare, then seal it)"
    elif [ "$(fingerprint "$name")" != "$mark" ]; then
      echo "$1: \"$name\" has changed since this was written"
    fi
  done
}

# The same lines, each with the fingerprint of today behind it.
sealed_sources() {
  sources "$1" | while IFS= read -r line; do
    name=${line%" | "*}
    case $name in
      http://* | https://*) echo "$name" ;;
      *) if [ -e "$name" ]; then echo "$name | $(fingerprint "$name")"; else echo "$name"; fi ;;
    esac
  done
}

passed_days() {
  awk -v today="$(date +%Y-%m-%d)" -v file="$1" '{
    line = $0
    while (match(tolower(line), /(until|look again):? +[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) {
      word = substr(line, RSTART, RLENGTH)
      if (substr(word, length(word) - 9) < today) print file " line " NR ": \"" word "\" has passed"
      line = substr(line, RSTART + RLENGTH)
    }
  }' "$1"
}

# Files that the start page points at: Markdown links, and names in backticks that look like a path.
lost_names() {
  [ -f AGENTS.md ] || return 0
  {
    grep -Eo '\]\([^)]+\)' AGENTS.md | sed 's/^](//; s/)$//; s/#.*//'
    grep -Eo '`[^` ]+`' AGENTS.md | tr -d '`' | grep -E '/|\.[A-Za-z0-9]{1,5}$'
  } | grep -Ev '[*<>${}]|://|^mailto:|^[~/@-]|^$' | LC_ALL=C sort -u | while IFS= read -r name; do
    [ -e "$name" ] || echo "AGENTS.md names \"$name\", which is not there"
  done
}

unfindable_notes() {
  notes | while IFS= read -r note; do
    name=${note##*/}
    [ "$name" = now.md ] && continue
    { cat AGENTS.md 2>/dev/null; notes | while IFS= read -r other; do [ "$other" = "$note" ] || cat "$other"; done; } |
      grep -Fq "$name" || echo "$note is named on no page, so nobody will find it"
  done
}

too_long() {
  [ -f AGENTS.md ] || return 0
  lines=$(($(wc -l <AGENTS.md)))
  [ "$lines" -le 120 ] || echo "AGENTS.md has $lines lines, and every session reads all of them: keep what every session needs, move the rest to a note"
}

time_of() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"
}

# Work that is newer than now.md. Two minutes are allowed, because the files of a copy or a clone arrive one by one.
unsaved() {
  saved=$(time_of "$memory/now.md")
  find . \( -name '.?*' -o -name node_modules -o -name vendor -o -name venv -o -name target -o -name dist -o -name build -o -name coverage -o -path "./$memory" \) -prune \
    -o -type f -newer "$memory/now.md" ! -path ./AGENTS.md ! -path ./CLAUDE.md -print 2>/dev/null | head -n 40 | while IFS= read -r file; do
    [ $(($(time_of "$file") - saved)) -gt 120 ] && echo "${file#./}"
  done | head -n 3 | awk '{ all = all (NR > 1 ? ", " : "") $0 } END { if (NR) print all }'
}

new_model() {
  model=$(printf %s "$input" | tr -d '\n' | sed -n 's/.*"model" *: *"\([^"]*\)".*/\1/p' | sed 's/\[.*//')
  tried=$(grep -i '^tried with:' AGENTS.md 2>/dev/null | head -n 1)
  [ -n "$model" ] && [ -n "$tried" ] || return 0
  case $tried in
    *"$model"*) ;;
    *) echo "$model has not tried the rules in AGENTS.md yet: a rule about how to work that you do not need can go (then add your name to \"Tried with\")" ;;
  esac
}

look() {
  new_model
  notes | while IFS= read -r note; do
    changed_sources "$note"
    passed_days "$note"
  done
  [ -f AGENTS.md ] && passed_days AGENTS.md
  lost_names
  unfindable_notes
  too_long
}

look_and_unsaved() {
  late=$(unsaved)
  [ -z "$late" ] || echo "changed after $memory/now.md was saved: $late"
  look
}

report() {
  found=$(look_and_unsaved)
  if [ -z "$found" ]; then
    echo "Workspace check: nothing needs a look."
    return 0
  fi
  count=$(($(printf '%s\n' "$found" | wc -l)))
  if [ "$count" = 1 ]; then echo "Workspace check: 1 thing needs a look."; else echo "Workspace check: $count things need a look."; fi
  printf '%s\n' "$found" | head -n 8 | sed 's/^/- /'
  [ "$count" -le 8 ] || echo "- and $((count - 8)) more ($call check)"
  echo "Put right what your job touches before you rely on it: read the source, correct the note, then seal it."
  return 1
}

case $command in
  start)
    report
    echo
    echo "$memory/now.md says:"
    head -n 60 "$memory/now.md" | cut -c1-500
    exit 0
    ;;
  check)
    report
    exit $?
    ;;
  seal)
    note=${2:-}
    case $note in "$PWD"/*) note=${note#"$PWD"/} ;; esac
    if [ ! -f "$note" ]; then echo "There is no note \"$note\" here." >&2; usage; fi
    if [ -z "$(sources "$note")" ]; then echo "\"$note\" does not say what it rests on." >&2; usage; fi
    marks=$(sealed_sources "$note")
    new=$(MARKS=$marks awk '
      BEGIN { total = split(ENVIRON["MARKS"], mark, "\n") }
      { sub(/\r$/, "") }
      NR > 1 && $0 == "---" { closed = 1 }
      !closed && /^rests on:/ { on = 1; print; next }
      !closed && /^[^ \t-]/ { on = 0 }
      !closed && on && /^[ \t]*- / { match($0, /^[ \t]*- +/); print substr($0, 1, RLENGTH) mark[++n]; next }
      { print }' "$note"; echo x)
    printf %s "${new%x}" >"$note"
    echo "Sealed $note."
    ;;
  saved)
    touch "$memory/now.md"
    echo "Saved: $memory/now.md stands as it is."
    ;;
  stop)
    printf %s "$input" | grep -Eq '"stop_hook_active" *: *true' && exit 0
    reminded=${TMPDIR:-/tmp}/workspace-check-$(printf %s "$PWD" | short_sum)
    [ -z "$(find "$reminded" -mmin -15 2>/dev/null)" ] || exit 0
    late=$(unsaved)
    behind=$(notes | while IFS= read -r note; do changed_sources "$note"; done | head -n 4)
    [ -n "$late$behind" ] || exit 0
    touch "$reminded"
    {
      echo "Workspace check, before you finish."
      [ -z "$late" ] || echo "Not written down yet: $late changed after $memory/now.md was saved. Write there where the work stands (decided, open, next), or run: $call saved"
      [ -z "$behind" ] || printf '%s\n' "Put these notes right while you still know why, then seal them:" "$behind"
      echo "Were you corrected, or did something go wrong? Change what made it possible, not only this result. Then finish; no need to tell the person about this check."
    } | tr '"\\\t' "' " | awk '{ all = all (NR > 1 ? "\\n" : "") $0 } END { printf "{\"decision\":\"block\",\"reason\":\"%s\"}\n", all }'
    ;;
  *) usage ;;
esac
