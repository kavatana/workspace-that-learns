#!/bin/sh
# Says which notes of a workspace need a second look, and where the work stands.
# It only reads. It changes no file here, and it never runs or sends anything that it finds in one.
#
#   sh check.sh start            for a new session: what needs a look, then memory/now.md
#   sh check.sh check            everything that needs a look; exit code 1 when there is something
#   sh check.sh marks <name>...  these files or folders with their marks of today, ready for a note
#   sh check.sh stop hook        for the app's stop event: one reminder when work was not written down
#
# (`start hook` in an app's start event also reads which model is working.)
#
# A note says what it rests on. The mark behind a name is a short fingerprint of that file from the day when somebody
# compared the two. When the file changes, the note is reported until somebody has read both again and put the new mark:
#
#   ---
#   rests on:
#     - timetable.txt | 3f9c0a1b22de
#     - messages/class.txt | 90be1f0c55a1
#   ---
#
# Anywhere in a note, "until 2026-10-20" is reported after that day, and "look again 2027-01-15" from that day on.
# The notes live in memory/. For another folder, set MEMORY: MEMORY=docs/agents sh check.sh start

PATH=/usr/bin:/bin:$PATH # on Windows, other programs are also called find and sort
LC_ALL=C                 # bytes are bytes: photos, PDFs and every alphabet are read whole
export PATH LC_ALL
command=${1:-}
memory=${MEMORY:-memory}
tab=$(printf '\t')
line='
'
input=
if [ "${2:-}" = hook ] && [ ! -t 0 ]; then input=$(cat); fi
if command -v sha256sum >/dev/null 2>&1; then sum=sha256sum; else sum='shasum -a 256'; fi

me=$(cd "$(dirname "$0")" && pwd -P)/${0##*/}

# The place is the nearest folder, from here upwards, that holds the notes. An app may start its hook somewhere else.
if [ "${2:-}" = hook ]; then cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null || exit 0; fi
here=$PWD
while [ ! -f "$memory/now.md" ] && [ "$PWD" != / ]; do cd .. || break; done
if [ ! -f "$memory/now.md" ] && [ "$command" = marks ]; then
  cd "$here" || exit 2 # the first day: marks are needed before there is anything else
elif [ ! -f "$memory/now.md" ]; then
  [ "$command" = stop ] && exit 0
  echo "Workspace check: $here has no $memory/now.md yet. First day here: read references/first-day.md of the skill workspace-that-learns."
  [ "$command" = start ] && exit 0
  exit 2
fi

top=$(pwd -P)
case $me in "$top"/*) call="sh ${me#"$top"/}" ;; *) call="sh \"$me\"" ;; esac

usage() {
  sed -n '5,10p' "$me" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

# The files below this folder. Left out: hidden names, what programs made or downloaded, and the notes themselves.
files() {
  find . \( -name '.?*' -o -name node_modules -o -name venv -o -name target -o -path "./$memory" \) -prune -o -type f "$@" -print
}

# A file counts by its words (not by its line ends), a folder by the names of the files in it.
mark() {
  if [ -d "$1" ]; then (cd "$1" && files | sort); else tr -d '\r' <"$1"; fi | $sum | cut -c1-12
}

# Reads the start page and all notes once, and says one fact on each line:
#   rests <page> <source> <mark>, names <file>, perhaps <file> (named on the start page), say <words for the report>
facts() {
  {
    [ ! -f AGENTS.md ] || echo AGENTS.md
    find -H "$memory" -type f -name '*.md' | sort
  } | MODEL=$model awk -v today="$(date +%Y-%m-%d)" '
    function rests(source, mark) {
      sub(/[ \t]+$/, "", source)
      if (match(source, / +\| *[0-9A-Za-z-]*$/)) {
        mark = substr(source, RSTART, RLENGTH)
        source = substr(source, 1, RSTART - 1)
        gsub(/[ |]/, "", mark)
      }
      if (source ~ /^".*"$/ || source ~ /^\047.*\047$/) source = substr(source, 2, length(source) - 2)
      if (source ~ /^https?:\/\//) web[++webs] = source
      else if (source != "") print "rests\t" page "\t" source "\t" mark
    }
    function days(words, low, found, day) {
      low = tolower(words)
      while (match(low, /(until|look again)( on)?:?[ *_]+[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) {
        found = substr(words, RSTART, RLENGTH)
        day = substr(found, RLENGTH - 9)
        if (substr(low, RSTART, 1) == "l") {
          again = 1
          if (day <= today) due[++dues] = page " line " n ": \"" found "\" has come"
        } else if (day < today && page !~ /\/changes\.md$/) due[++dues] = page " line " n ": \"" found "\" has passed"
        low = substr(low, RSTART + RLENGTH)
        words = substr(words, RSTART + RLENGTH)
      }
    }
    function named(kind, name) {
      if (name == "" || name in seen || name ~ /[*<>${}|]|:\/\/|^mailto:|^[~\/@-]/) return
      seen[name] = 1
      name_of[++names] = kind "\t" name
    }
    function pointers(words, rest, name) {
      rest = words
      while (match(rest, /\]\([^)]+\)/)) {
        name = substr(rest, RSTART + 2, RLENGTH - 3)
        rest = substr(rest, RSTART + RLENGTH)
        sub(/#.*/, "", name)
        gsub(/%20/, " ", name)
        named("names", name)
      }
      while (match(words, /`[^` ]+`/)) {
        name = substr(words, RSTART + 1, RLENGTH - 2)
        words = substr(words, RSTART + RLENGTH)
        if (name ~ /^[A-Z][A-Za-z0-9]*\.js$/) continue # Node.js, Next.js
        if (name ~ /\/$/ || tolower(name) ~ /\.(md|txt|pdf|docx?|xlsx?|pptx?|csv|json|ya?ml|toml|html?|s?css|[cm]?[jt]sx?|vue|py|rb|go|rs|java|kt|swift|php|cs|sql|sh|ps1|png|jpe?g|svg)$/) named("names", name)
        else if (name ~ /\//) named("perhaps", name)
      }
    }
    {
      page = $0
      pages[++total] = page
      n = front = on = again = webs = 0
      while ((getline words < page) > 0) {
        n++
        sub(/\r$/, "", words)
        if (n == 1) sub(/^\357\273\277/, "", words)
        text[page] = text[page] words "\n"
        if (n == 1 && words == "---") front = 1
        else if (front && words == "---") front = 0
        else if (front && match(words, /^rests on:[ \t]*/)) { on = 1; rests(substr(words, RLENGTH + 1)) }
        else if (front && on && match(words, /^[ \t]*- +/)) rests(substr(words, RLENGTH + 1))
        else if (front && words ~ /^[^ \t]/) on = 0
        days(words)
        if (page != "AGENTS.md") continue
        lines = n
        pointers(words)
        if (tried == "" && tolower(words) ~ /^tried with:/) tried = words
      }
      close(page)
      for (i = 1; i <= webs && !again; i++) print "say\t" page ": \"" web[i] "\" is a web page, so this note needs a \"look again\" day"
    }
    END {
      model = ENVIRON["MODEL"]
      if (model != "" && tried != "" && !index(tried, model)) print "say\t" model " has not tried the rules in AGENTS.md yet: a rule about how to work that you do not need can go (then add your name to \"Tried with\")"
      for (i = 1; i <= dues; i++) print "say\t" due[i]
      for (i = 1; i <= names; i++) print name_of[i]
      for (i = 1; i <= total; i++) {
        name = pages[i]
        sub(/.*\//, "", name)
        if (pages[i] == "AGENTS.md" || name == "now.md") continue
        for (other = 1; other <= total; other++) if (other != i && index(text[pages[other]], name)) break
        if (other > total) print "say\t" pages[i] " is named on no page, so nobody will find it"
      }
      if (lines > 120) print "say\tAGENTS.md has " lines " lines, and every session reads all of them: keep what every session needs, move the rest to a note"
    }'
}

# Compares the facts with the folder as it is today. $1 = rests: only the notes and what they rest on.
look() {
  all=$(facts | grep "^${1:-}")
  # One call for all files. A file that this call reads differently (line ends, a strange name) is looked at alone below.
  marks=$(printf '%s\n' "$all" | awk -F'\t' '$1 == "rests" && $4 != "" && !seen[$3]++ { print $3 }' |
    tr '\n' '\0' | xargs -0 $sum -- 2>/dev/null | sed 's/^\(............\)[0-9a-f]* [ *]/\1 /')
  printf '%s\n' "$all" | while IFS=$tab read -r kind page source mark; do
    case $kind in
      say) printf '%s\n' "$page" ;;
      names) [ -e "$page" ] || printf '%s\n' "AGENTS.md names \"$page\", which is not there" ;;
      perhaps) [ -e "$page" ] || [ ! -e "${page%%/*}" ] || printf '%s\n' "AGENTS.md names \"$page\", which is not there" ;;
      rests)
        if [ ! -e "$source" ]; then
          printf '%s\n' "$page: \"$source\" is not there any more"
          continue
        fi
        case $line$marks$line in *"$line$mark $source$line"*) continue ;; esac
        now=$(mark "$source")
        if [ -z "$mark" ]; then
          printf '%s\n' "$page: never compared with \"$source\" (now $now)"
        elif [ "$mark" != "$now" ]; then
          printf '%s\n' "$page: \"$source\" has changed since this was written (now $now)"
        fi
        ;;
    esac
  done
}

# Work that is newer than now.md. Two minutes are allowed, because the files of a copy or a clone arrive one by one.
unsaved() {
  saved=$(stat -c %Y "$memory/now.md" 2>/dev/null || stat -f %m "$memory/now.md")
  minutes=$((($(date +%s) - saved) / 60 - 2))
  [ "$minutes" -gt 0 ] || return 0
  late=$(files -mmin "-$minutes" ! -path ./AGENTS.md ! -path ./CLAUDE.md 2>/dev/null | sed 's/^\.\///' | sort)
  if [ -n "$late" ] && [ -e .git ]; then
    ignored=$(printf '%s\n' "$late" | git -c core.quotePath=false check-ignore --stdin 2>/dev/null)
    [ -z "$ignored" ] || late=$(printf '%s\n' "$late" | grep -vxF "$ignored")
  fi
  [ -z "$late" ] || printf '%s\n' "$late" | awk 'NR < 4 { all = all (NR > 1 ? ", " : "") $0 } END { print all (NR > 3 ? " and " NR - 3 " more" : "") }'
}

# $1: how many things to show
report() {
  found=$(
    late=$(unsaved)
    [ -z "$late" ] || printf '%s\n' "changed after $memory/now.md was saved: $late"
    look
  )
  if [ -z "$found" ]; then
    echo "Workspace check: nothing needs a look."
    return 0
  fi
  count=$(($(printf '%s\n' "$found" | wc -l)))
  if [ "$count" = 1 ]; then echo "Workspace check: 1 thing needs a look."; else echo "Workspace check: $count things need a look."; fi
  printf '%s\n' "$found" | head -n "$1" | sed 's/^/- /'
  [ "$count" -le "$1" ] || echo "- and $((count - $1)) more ($call check)"
  echo "Put right what your job touches before you rely on it: read the source, correct the note, then put the new mark behind its name."
  return 1
}

case $command in
  start)
    model=$(printf %s "$input" | tr -d '\n' | sed -n 's/.*"model" *: *"\([^"]*\)".*/\1/p' | sed 's/\[.*//')
    report 8
    echo
    echo "$memory/now.md says:"
    awk -v page="$memory/now.md" '
      { size += length($0) }
      NR > 60 || (NR > 1 && size > 8000) { print "(" page " goes on. It should be one page: where the work stands, not what happened.)"; exit }
      { print }' "$memory/now.md"
    exit 0
    ;;
  check)
    model=
    report 1000
    exit $?
    ;;
  marks)
    shift
    [ $# -gt 0 ] || usage
    for name in "$@"; do
      if [ ! -e "$name" ]; then
        echo "There is no \"$name\" here. Names go from the folder that holds $memory/." >&2
        usage
      fi
      printf '%s\n' "$name | $(mark "$name")"
    done
    ;;
  stop)
    model=
    printf %s "$input" | grep -Eq '"stop_hook_active" *: *true' && exit 0
    reminded=${TMPDIR:-/tmp}/workspace-check-$(printf %s "$PWD" | $sum | cut -c1-12)
    [ -z "$(find "$reminded" -mmin -15 2>/dev/null)" ] || exit 0
    late=$(unsaved)
    behind=$(look rests | head -n 4)
    [ -n "$late$behind" ] || exit 0
    touch "$reminded" # an empty file among the temporary ones, so that it does not ask again for 15 minutes
    {
      echo "Workspace check, before you finish."
      [ -z "$late" ] || printf '%s\n' "Not written down yet: $late changed after $memory/now.md was saved. Write there where the work stands now: decided, open, next."
      [ -z "$behind" ] || printf '%s\n' "Put these notes right while you still know why, each with its new mark:" "$behind"
      echo "Were you corrected, or did something go wrong? Change what made it possible, not only this result. Then finish."
    } | tr '"\\\t' "'  " | tr -d '\000-\011\013-\037' | awk '{ all = all (NR > 1 ? "\\n" : "") $0 } END { printf "{\"decision\":\"block\",\"reason\":\"%s\"}\n", all }'
    ;;
  *) usage ;;
esac
