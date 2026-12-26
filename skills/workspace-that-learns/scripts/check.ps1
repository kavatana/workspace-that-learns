# check.sh once more, for a Windows computer without `sh`. What it does, and why, stands at the top of that file.
# Both leave the same marks behind the sources, so a workspace can move between computers.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File check.ps1 start
#   ... check.ps1 check          ... check.ps1 seal <note>          ... check.ps1 saved          ... check.ps1 stop hook

param([string]$Command = "", [string]$Argument = "")

$ErrorActionPreference = "Stop"
$utf8 = New-Object System.Text.UTF8Encoding $false
try { [Console]::OutputEncoding = $utf8 } catch { } # an app may start this without a console
$ordinal = [System.StringComparer]::Ordinal
$memory = if ($env:MEMORY) { $env:MEMORY } else { "memory" }
$said = ""
if ($Argument -ceq "hook" -and [Console]::IsInputRedirected) { $said = [Console]::In.ReadToEnd() }

# The place is the nearest folder, from here upwards, that holds the notes.
$here = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { (Get-Location).ProviderPath }
$root = $here
while ($root -and -not [IO.File]::Exists([IO.Path]::Combine($root, $memory, "now.md"))) { $root = Split-Path -Parent $root }
if (-not $root) {
  if ($Command -ceq "stop") { exit 0 }
  "Workspace check: $here has no $memory/now.md yet. First day here: read references/first-day.md of the skill workspace-that-learns."
  if ($Command -ceq "start") { exit 0 }
  exit 2
}

function Full([string]$name) { [IO.Path]::Combine($root, $name) }
function Text([string]$name) { [IO.File]::ReadAllText((Full $name), $utf8) }
function Lines([string]$name) { , ((Text $name) -split "\r?\n") }
function There([string]$name) { try { [IO.File]::Exists((Full $name)) -or [IO.Directory]::Exists((Full $name)) } catch { $false } }

$program = $MyInvocation.MyCommand.Path
if ($program.StartsWith($root + [IO.Path]::DirectorySeparatorChar)) { $program = $program.Substring($root.Length + 1) }
$call = "powershell -NoProfile -ExecutionPolicy Bypass -File `"$program`""

function Usage {
  [Console]::Error.WriteLine("$call start | check | seal <note> | saved | stop hook")
  exit 2
}

# Everything below a folder, each with its path from there. Hidden names and links to other folders are left out.
function Below([string]$folder, [string[]]$skip = @(), [string]$before = "") {
  foreach ($item in (New-Object IO.DirectoryInfo $folder).GetFileSystemInfos()) {
    if ($item.Name.StartsWith(".") -or $skip -ccontains $item.Name -or $skip -ccontains "$before$($item.Name)/") { continue }
    if ($item -isnot [IO.DirectoryInfo]) { New-Object PSObject -Property @{ Name = "$before$($item.Name)"; Time = $item.LastWriteTimeUtc } }
    elseif (@("SymbolicLink", "Junction") -notcontains $item.LinkType) { Below $item.FullName $skip "$before$($item.Name)/" }
  }
}

function ShortSum([byte[]]$bytes) {
  $sha = [Security.Cryptography.SHA256]::Create()
  ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace "-", "").ToLowerInvariant().Substring(0, 12)
}

function Sorted($names) {
  $list = New-Object "System.Collections.Generic.List[string]"
  foreach ($name in $names) { $list.Add($name) }
  $list.Sort($ordinal)
  , $list
}

# A file counts by its words (not by its line ends), a folder by the names of the files in it.
function Fingerprint([string]$name) {
  $file = Full $name
  if ([IO.Directory]::Exists($file)) {
    $names = Sorted @(Below $file | ForEach-Object { "./$($_.Name)" })
    return ShortSum $utf8.GetBytes((@($names | ForEach-Object { "$_`n" }) -join ""))
  }
  $kept = New-Object IO.MemoryStream
  foreach ($byte in [IO.File]::ReadAllBytes($file)) { if ($byte -ne 13) { $kept.WriteByte($byte) } }
  ShortSum $kept.ToArray()
}

# The lines under "rests on:" in the front matter of a note.
function Sources([string]$note) {
  $lines = Lines $note
  if ($lines[0] -cne "---") { return }
  $on = $false
  for ($n = 1; $n -lt $lines.Count; $n++) {
    if ($lines[$n] -ceq "---") { return }
    if ($lines[$n] -cmatch "^rests on:") { $on = $true; continue }
    if ($lines[$n] -match "^[^ \t-]") { $on = $false }
    if ($on -and $lines[$n] -match "^[ \t]*- +") { $lines[$n].Substring($Matches[0].Length) }
  }
}

function Notes {
  $names = foreach ($file in [IO.Directory]::GetFiles((Full $memory), "*.md", "AllDirectories")) { $file.Substring($root.Length + 1).Replace("\", "/") }
  Sorted @($names)
}

function ChangedSources([string]$note) {
  foreach ($line in (Sources $note)) {
    $cut = $line.LastIndexOf(" | ")
    $name = if ($cut -ge 0) { $line.Substring(0, $cut) } else { $line }
    $mark = if ($cut -ge 0) { $line.Substring($cut + 3) } else { "" }
    if ($name -cmatch "^https?://") {
      if ((Text $note) -notmatch "look again:? +\d{4}-\d{2}-\d{2}") { "${note}: rests on a web page and has no `"look again`" day" }
    }
    elseif (-not (There $name)) { "${note}: `"$name`" is not there any more" }
    elseif (-not $mark) { "${note}: never compared with `"$name`" (compare, then seal it)" }
    elseif ((Fingerprint $name) -cne $mark) { "${note}: `"$name`" has changed since this was written" }
  }
}

function PassedDays([string]$file) {
  $today = (Get-Date).ToString("yyyy-MM-dd", [Globalization.CultureInfo]::InvariantCulture)
  $n = 0
  foreach ($line in (Lines $file)) {
    $n++
    foreach ($found in [regex]::Matches($line, "(until|look again):? +(\d{4}-\d{2}-\d{2})", "IgnoreCase")) {
      if ([string]::CompareOrdinal($found.Groups[2].Value, $today) -lt 0) { "$file line ${n}: `"$($found.Value)`" has passed" }
    }
  }
}

# Files that the start page points at: Markdown links, and names in backticks that look like a path.
function LostNames {
  if (-not (There "AGENTS.md")) { return }
  $page = Text "AGENTS.md"
  $names = @([regex]::Matches($page, "\]\(([^)\r\n]+)\)") | ForEach-Object { $_.Groups[1].Value -replace "#.*", "" })
  $names += @([regex]::Matches($page, '`([^` \r\n]+)`') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -match "/|\.[A-Za-z0-9]{1,5}$" })
  foreach ($name in (Sorted @($names | Select-Object -Unique))) {
    if (-not $name -or $name -match '[*<>${}]|://|^mailto:|^[~/@-]') { continue }
    if (-not (There $name)) { "AGENTS.md names `"$name`", which is not there" }
  }
}

function UnfindableNotes {
  $notes = Notes
  foreach ($note in $notes) {
    $name = $note.Substring($note.LastIndexOf("/") + 1)
    if ($name -ceq "now.md") { continue }
    $pages = @($notes | Where-Object { $_ -cne $note })
    if (There "AGENTS.md") { $pages += "AGENTS.md" }
    if (-not ($pages | Where-Object { (Text $_).Contains($name) })) { "$note is named on no page, so nobody will find it" }
  }
}

function TooLong {
  if (-not (There "AGENTS.md")) { return }
  $count = [regex]::Matches((Text "AGENTS.md"), "\n").Count
  if ($count -gt 120) { "AGENTS.md has $count lines, and every session reads all of them: keep what every session needs, move the rest to a note" }
}

# Work that is newer than now.md. Two minutes are allowed, because the files of a copy or a clone arrive one by one.
function Unsaved {
  $limit = [IO.File]::GetLastWriteTimeUtc((Full "$memory/now.md")).AddMinutes(2)
  $skip = "node_modules", "vendor", "venv", "target", "dist", "build", "coverage", "$memory/"
  $late = @(Below $root $skip | Where-Object { $_.Time -gt $limit -and @("AGENTS.md", "CLAUDE.md") -cnotcontains $_.Name } | Select-Object -First 3 | ForEach-Object { $_.Name })
  $late -join ", "
}

function NewModel {
  $named = @([regex]::Matches($said, '"model" *: *"([^"]*)"'))
  if (-not $named.Count -or -not (There "AGENTS.md")) { return }
  $model = $named[-1].Groups[1].Value -replace "\[.*", ""
  $tried = @((Lines "AGENTS.md") | Where-Object { $_ -match "^tried with:" })
  if ($model -and $tried.Count -and -not $tried[0].Contains($model)) {
    "$model has not tried the rules in AGENTS.md yet: a rule about how to work that you do not need can go (then add your name to `"Tried with`")"
  }
}

function Look {
  $late = Unsaved
  if ($late) { "changed after $memory/now.md was saved: $late" }
  NewModel
  foreach ($note in (Notes)) { ChangedSources $note; PassedDays $note }
  if (There "AGENTS.md") { PassedDays "AGENTS.md" }
  LostNames
  UnfindableNotes
  TooLong
}

function Report {
  $found = @(Look)
  if (-not $found.Count) { "Workspace check: nothing needs a look."; return }
  if ($found.Count -eq 1) { "Workspace check: 1 thing needs a look." } else { "Workspace check: $($found.Count) things need a look." }
  $found | Select-Object -First 8 | ForEach-Object { "- $_" }
  if ($found.Count -gt 8) { "- and $($found.Count - 8) more ($call check)" }
  "Put right what your job touches before you rely on it: read the source, correct the note, then seal it."
}

switch -CaseSensitive ($Command) {
  "start" {
    Report
    ""
    "$memory/now.md says:"
    Lines "$memory/now.md" | ForEach-Object { $_ } | Select-Object -First 60 | ForEach-Object { if ($_.Length -gt 500) { $_.Substring(0, 500) } else { $_ } }
    exit 0
  }
  "check" {
    $report = @(Report)
    $report
    if ($report.Count -gt 1) { exit 1 }
    exit 0
  }
  "seal" {
    $note = $Argument
    if ($note.StartsWith($root + [IO.Path]::DirectorySeparatorChar)) { $note = $note.Substring($root.Length + 1) }
    if ([IO.Path]::DirectorySeparatorChar -eq "\") { $note = $note.Replace("\", "/") }
    if (-not $note -or -not [IO.File]::Exists((Full $note))) { [Console]::Error.WriteLine("There is no note `"$note`" here."); Usage }
    if (-not @(Sources $note).Count) { [Console]::Error.WriteLine("`"$note`" does not say what it rests on."); Usage }
    $on = $false
    $closed = $false
    $n = 0
    $new = foreach ($line in (Lines $note)) {
      $n++
      if ($n -gt 1 -and $line -ceq "---") { $closed = $true }
      if (-not $closed -and $line -cmatch "^rests on:") { $on = $true; $line; continue }
      if (-not $closed -and $line -match "^[^ \t-]") { $on = $false }
      if (-not $closed -and $on -and $line -match "^[ \t]*- +") {
        $start = $Matches[0]
        $name = $line.Substring($start.Length)
        if ($name.LastIndexOf(" | ") -ge 0) { $name = $name.Substring(0, $name.LastIndexOf(" | ")) }
        if ($name -cnotmatch "^https?://" -and (There $name)) { "$start$name | $(Fingerprint $name)" } else { "$start$name" }
        continue
      }
      $line
    }
    $words = (@($new) -join "`n").TrimEnd("`n") + "`n"
    [IO.File]::WriteAllText((Full $note), $words, $utf8)
    "Sealed $note."
    exit 0
  }
  "saved" {
    [IO.File]::SetLastWriteTimeUtc((Full "$memory/now.md"), [DateTime]::UtcNow)
    "Saved: $memory/now.md stands as it is."
    exit 0
  }
  "stop" {
    if ($said -match '"stop_hook_active" *: *true') { exit 0 }
    $reminded = [IO.Path]::Combine([IO.Path]::GetTempPath(), "workspace-check-$(ShortSum $utf8.GetBytes($root))")
    if ([IO.File]::Exists($reminded) -and [IO.File]::GetLastWriteTimeUtc($reminded) -gt [DateTime]::UtcNow.AddMinutes(-15)) { exit 0 }
    $late = Unsaved
    $behind = @(foreach ($note in (Notes)) { ChangedSources $note } ) | Select-Object -First 4
    if (-not $late -and -not $behind) { exit 0 }
    [IO.File]::WriteAllText($reminded, "")
    $words = @("Workspace check, before you finish.")
    if ($late) { $words += "Not written down yet: $late changed after $memory/now.md was saved. Write there where the work stands (decided, open, next), or run: $call saved" }
    if ($behind) { $words += "Put these notes right while you still know why, then seal them:"; $words += $behind }
    $words += "Were you corrected, or did something go wrong? Change what made it possible, not only this result. Then finish; no need to tell the person about this check."
    New-Object PSObject -Property @{ decision = "block"; reason = ($words -join "`n") } | ConvertTo-Json -Compress
    exit 0
  }
  default { Usage }
}
