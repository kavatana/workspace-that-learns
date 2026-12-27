# check.sh once more, for a Windows computer without `sh`. What it does, and why, stands at the top of that file.
# Both give the same marks, so a workspace can move between computers.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File check.ps1 start
#   powershell -NoProfile -ExecutionPolicy Bypass -File check.ps1 check
#   powershell -NoProfile -ExecutionPolicy Bypass -File check.ps1 marks <name> <name> ...
#   powershell -NoProfile -ExecutionPolicy Bypass -File check.ps1 stop hook

param([string]$Command = "", [Parameter(ValueFromRemainingArguments = $true)][string[]]$Names = @())

$ErrorActionPreference = "Stop"
$utf8 = New-Object Text.UTF8Encoding $false
$latin = [Text.Encoding]::GetEncoding(28591) # one letter for each byte, and back again
$exact = [Globalization.CultureInfo]::InvariantCulture
$slash = [IO.Path]::DirectorySeparatorChar
$memory = if ($env:MEMORY) { $env:MEMORY.Replace("\", "/") } else { "memory" }
$model = ""
$said = ""
if ($Names.Count -and $Names[0] -ceq "hook" -and [Console]::IsInputRedirected) {
  $said = (New-Object IO.StreamReader ([Console]::OpenStandardInput()), $utf8).ReadToEnd()
}

# What it says goes out in one piece and as UTF-8, whatever the console is set to.
$script:words = New-Object Text.StringBuilder
function Say([string]$text) { [void]$script:words.Append($text).Append("`n") }
function Finish([int]$code) {
  $bytes = $utf8.GetBytes($script:words.ToString())
  $out = [Console]::OpenStandardOutput()
  $out.Write($bytes, 0, $bytes.Length)
  $out.Flush()
  exit $code
}

function Full([string]$name) { [IO.Path]::Combine($root, $name) }
function There([string]$name) { try { [IO.File]::Exists((Full $name)) -or [IO.Directory]::Exists((Full $name)) } catch { $false } }

# Another program, such as Word, may have the file open. That is no reason not to read it.
function Reader([string]$name) { New-Object IO.FileStream (Full $name), ([IO.FileMode]::Open), ([IO.FileAccess]::Read), ([IO.FileShare]"ReadWrite, Delete") }

function PageOf([string]$name) {
  $reader = New-Object IO.StreamReader (Reader $name), $utf8
  try { $text = $reader.ReadToEnd().Replace("`r`n", "`n") } finally { $reader.Dispose() }
  if ($text.EndsWith("`n")) { $text } else { "$text`n" }
}

# The files below a folder, each as ./name, with its time. Left out: hidden names, links, what programs made or
# downloaded, and the notes themselves.
function FilesIn([string]$folder, [string]$before = "./") {
  try { $items = (New-Object IO.DirectoryInfo $folder).GetFileSystemInfos() } catch { return }
  foreach ($item in $items) {
    $name = $before + $item.Name
    if ($item.Name.StartsWith(".") -or @("node_modules", "venv", "target") -ccontains $item.Name -or $name -ceq "./$memory") { continue }
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and @("SymbolicLink", "Junction") -contains $item.LinkType) { continue }
    if ($item -is [IO.DirectoryInfo]) { FilesIn $item.FullName "$name/" } else { New-Object PSObject -Property @{ Name = $name; Time = $item.LastWriteTimeUtc } }
  }
}

function Sorted($names) {
  $list = New-Object "Collections.Generic.List[string]"
  foreach ($name in $names) { $list.Add($name) }
  $list.Sort([StringComparer]::Ordinal)
  , $list.ToArray()
}

# The first 12 signs of the SHA-256. A file counts without its carriage returns, a folder by the names of its files.
function Mark([string]$name) {
  $sha = [Security.Cryptography.SHA256]::Create()
  $file = Full $name
  if ([IO.Directory]::Exists($file)) {
    $list = Sorted @(FilesIn $file | ForEach-Object { $_.Name })
    $bytes = $utf8.GetBytes((@($list | ForEach-Object { "$_`n" }) -join ""))
    $sum = $sha.ComputeHash($bytes)
  }
  else {
    $reader = Reader $name
    try {
      $part = New-Object byte[] 1048576
      while (($size = $reader.Read($part, 0, $part.Length)) -gt 0) {
        $bytes = $latin.GetBytes($latin.GetString($part, 0, $size).Replace("`r", ""))
        [void]$sha.TransformBlock($bytes, 0, $bytes.Length, $null, 0)
      }
      [void]$sha.TransformFinalBlock((New-Object byte[] 0), 0, 0)
      $sum = $sha.Hash
    }
    finally { $reader.Dispose() }
  }
  [BitConverter]::ToString($sum).Replace("-", "").ToLowerInvariant().Substring(0, 12)
}

function Notes {
  $names = foreach ($file in [IO.Directory]::GetFiles((Full $memory), "*.md", "AllDirectories")) { $file.Substring($root.Length).TrimStart("\", "/").Replace("\", "/") }
  Sorted @($names)
}

# What stands under "rests on:" between the first two lines "---" of a note.
function SourcesOf([string]$text) {
  $lines = $text.Split("`n")
  if ($lines[0] -cne "---") { return }
  $on = $false
  foreach ($line in ($lines | Select-Object -Skip 1)) {
    if ($line -ceq "---") { return }
    if ($line -cmatch "^rests on:[ \t]*") { $on = $true }
    elseif (-not ($on -and $line -match "^[ \t]*- +")) {
      if ($line -match "^[^ \t]") { $on = $false }
      continue
    }
    $source = $line.Substring($Matches[0].Length).TrimEnd()
    $mark = ""
    if ($source -match " +\| *([0-9A-Za-z-]*)$") {
      $mark = $Matches[1]
      $source = $source.Substring(0, $source.Length - $Matches[0].Length)
    }
    if ($source -match '^"(.*)"$' -or $source -match "^'(.*)'$") { $source = $Matches[1] }
    if ($source) { New-Object PSObject -Property @{ Name = $source; Mark = $mark } }
  }
}

$dayPattern = "(until|look again)( on)?:?[ *_]+(\d{4}-\d{2}-\d{2})"

function ChangedSources($pages) {
  foreach ($note in $pages.Keys) {
    foreach ($source in (SourcesOf $pages[$note])) {
      $name = $source.Name
      if ($name -cmatch "^https?://") {
        if ($pages[$note] -notmatch "look again( on)?:?[ *_]+\d{4}-\d{2}-\d{2}") { "${note}: `"$name`" is a web page, so this note needs a `"look again`" day" }
      }
      elseif (-not (There $name)) { "${note}: `"$name`" is not there any more" }
      else {
        $now = Mark $name
        if (-not $source.Mark) { "${note}: never compared with `"$name`" (now $now)" }
        elseif ($source.Mark -cne $now) { "${note}: `"$name`" has changed since this was written (now $now)" }
      }
    }
  }
}

function PassedDays($pages) {
  $today = [DateTime]::Now.ToString("yyyy-MM-dd", $exact)
  foreach ($page in $pages.Keys) {
    foreach ($found in [regex]::Matches($pages[$page], $dayPattern, "IgnoreCase, CultureInvariant")) {
      $order = [string]::CompareOrdinal($found.Groups[3].Value, $today)
      $line = $pages[$page].Substring(0, $found.Index).Split("`n").Count
      if ($found.Value -match "^l") { if ($order -le 0) { "$page line ${line}: `"$($found.Value)`" has come" } }
      elseif ($order -lt 0 -and $page -cnotmatch "/changes\.md$") { "$page line ${line}: `"$($found.Value)`" has passed" }
    }
  }
}

$fileEnd = "\.(md|txt|pdf|docx?|xlsx?|pptx?|csv|json|ya?ml|toml|html?|s?css|[cm]?[jt]sx?|vue|py|rb|go|rs|java|kt|swift|php|cs|sql|sh|ps1|png|jpe?g|svg)$"

# Files that the start page points at: Markdown links, and names in backticks that look like a file or a folder.
function LostNames([string]$page) {
  $names = @([regex]::Matches($page, "\]\(([^)\n]+)\)") | ForEach-Object { ($_.Groups[1].Value -replace "#.*", "").Replace("%20", " ") })
  foreach ($found in [regex]::Matches($page, '`([^` \n]+)`')) {
    $name = $found.Groups[1].Value
    if ($name -cmatch "^[A-Z][A-Za-z0-9]*\.js$") { continue } # Node.js, Next.js
    if ($name.EndsWith("/") -or $name -match $fileEnd) { $names += $name }
    elseif ($name.Contains("/") -and (There $name.Split("/")[0])) { $names += $name }
  }
  foreach ($name in ($names | Select-Object -Unique)) {
    if (-not $name -or $name -cmatch '[*<>${}|]|://|^mailto:|^[~/@-]') { continue }
    if (-not (There $name)) { "AGENTS.md names `"$name`", which is not there" }
  }
}

function UnfindableNotes($pages) {
  foreach ($note in $pages.Keys) {
    $name = $note.Substring($note.LastIndexOf("/") + 1)
    if ($note -ceq "AGENTS.md" -or $name -ceq "now.md") { continue }
    $found = $false
    foreach ($page in $pages.Keys) { if ($page -cne $note -and $pages[$page].Contains($name)) { $found = $true; break } }
    if (-not $found) { "$note is named on no page, so nobody will find it" }
  }
}

function ReadPages {
  $pages = New-Object Collections.Specialized.OrderedDictionary ([StringComparer]::Ordinal)
  if (There "AGENTS.md") { $pages["AGENTS.md"] = PageOf "AGENTS.md" }
  foreach ($note in (Notes)) { $pages[$note] = PageOf $note }
  , $pages
}

# Those of these files that Git is told to ignore. PowerShell's own pipe would change the letters and the line ends.
function Ignored([string[]]$names) {
  $start = New-Object Diagnostics.ProcessStartInfo "git", "-c core.quotePath=false check-ignore --stdin"
  $start.WorkingDirectory = $root
  $start.UseShellExecute = $false
  $start.RedirectStandardInput = $true
  $start.RedirectStandardOutput = $true
  $start.StandardOutputEncoding = $utf8
  $git = [Diagnostics.Process]::Start($start)
  $answer = $git.StandardOutput.ReadToEndAsync()
  $bytes = $utf8.GetBytes("x`n" + ($names -join "`n") + "`n") # PowerShell 5.1 may put an invisible sign before the first name
  $git.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
  $git.StandardInput.Close()
  $answer.Result.Split("`n")
}

# Work that is newer than now.md. Two minutes are allowed, because the files of a copy or a clone arrive one by one.
function Unsaved {
  $limit = [IO.File]::GetLastWriteTimeUtc((Full "$memory/now.md")).AddMinutes(2)
  $late = @(FilesIn $root | Where-Object { $_.Time -gt $limit -and @("./AGENTS.md", "./CLAUDE.md") -cnotcontains $_.Name } | ForEach-Object { $_.Name.Substring(2) })
  if ($late.Count -and (There ".git")) {
    try { $ignored = Ignored $late } catch { $ignored = @() } # no Git on this computer: then nothing is left out
    $late = @($late | Where-Object { $ignored -cnotcontains $_ })
  }
  $late = Sorted $late
  if (-not $late.Count) { return "" }
  $more = if ($late.Count -gt 3) { " and $($late.Count - 3) more" } else { "" }
  (@($late | Select-Object -First 3) -join ", ") + $more
}

function Look {
  $late = Unsaved
  if ($late) { "changed after $memory/now.md was saved: $late" }
  $pages = ReadPages
  $start = if ($pages.Contains("AGENTS.md")) { $pages["AGENTS.md"] } else { "" }
  ChangedSources $pages
  $tried = [regex]::Match($start, "^tried with:.*$", "IgnoreCase, Multiline").Value
  if ($model -and $tried -and -not $tried.Contains($model)) {
    "$model has not tried the rules in AGENTS.md yet: a rule about how to work that you do not need can go (then add your name to `"Tried with`")"
  }
  PassedDays $pages
  LostNames $start
  UnfindableNotes $pages
  $count = $start.Split("`n").Count - 1
  if ($count -gt 120) { "AGENTS.md has $count lines, and every session reads all of them: keep what every session needs, move the rest to a note" }
}

function Report([int]$show) {
  $found = @(Look)
  $script:clean = -not $found.Count
  if ($script:clean) { Say "Workspace check: nothing needs a look."; return }
  if ($found.Count -eq 1) { Say "Workspace check: 1 thing needs a look." } else { Say "Workspace check: $($found.Count) things need a look." }
  foreach ($line in ($found | Select-Object -First $show)) { Say "- $line" }
  if ($found.Count -gt $show) { Say "- and $($found.Count - $show) more ($call check)" }
  Say "Put right what your job touches before you rely on it: read the source, correct the note, then put the new mark behind its name."
}

function Usage([string]$why = "") {
  if ($why) { [Console]::Error.WriteLine($why) }
  [Console]::Error.WriteLine("$call start | check | marks <name>... | stop hook")
  Finish 2
}

# The place is the nearest folder, from here upwards, that holds the notes. An app may start its hook somewhere else.
$here = if ($env:CLAUDE_PROJECT_DIR -and $Names.Count -and $Names[0] -ceq "hook") { $env:CLAUDE_PROJECT_DIR } else { (Get-Location).ProviderPath }
$root = $here
while ($root -and -not [IO.File]::Exists([IO.Path]::Combine($root, $memory, "now.md"))) { $root = [IO.Path]::GetDirectoryName($root) }
if (-not $root -and $Command -ceq "marks") { $root = $here } # the first day: marks are needed before there is anything else
if (-not $root) {
  if ($Command -ceq "stop") { exit 0 }
  Say "Workspace check: $here has no $memory/now.md yet. First day here: read references/first-day.md of the skill workspace-that-learns."
  if ($Command -ceq "start") { Finish 0 } else { Finish 2 }
}
$program = $PSCommandPath
$inside = $root.TrimEnd("\", "/") + $slash
if ($program.StartsWith($inside, [StringComparison]::OrdinalIgnoreCase)) { $program = $program.Substring($inside.Length) }
$call = "powershell -NoProfile -ExecutionPolicy Bypass -File `"$program`""

switch -CaseSensitive ($Command) {
  "start" {
    $named = [regex]::Matches($said, '"model" *: *"([^"]*)"')
    if ($named.Count) { $model = $named[$named.Count - 1].Groups[1].Value -replace "\[.*", "" }
    try { Report 8 } catch { Say "Workspace check: it stopped with an error, so look at the notes yourself ($($_.Exception.Message))" }
    Say ""
    Say "$memory/now.md says:"
    $n = 0
    $size = 0
    foreach ($line in (PageOf "$memory/now.md").TrimEnd("`n").Split("`n")) {
      $n++
      $size += $utf8.GetByteCount($line)
      if ($n -gt 60 -or ($n -gt 1 -and $size -gt 8000)) { Say "($memory/now.md goes on. It should be one page: where the work stands, not what happened.)"; break }
      Say $line
    }
    Finish 0
  }
  "check" {
    Report 1000
    if ($script:clean) { Finish 0 } else { Finish 1 }
  }
  "marks" {
    if (-not $Names.Count) { Usage }
    foreach ($name in $Names) {
      if (-not (There $name)) { Usage "There is no `"$name`" here. Names go from the folder that holds $memory/." }
      Say "$name | $(Mark $name)"
    }
    Finish 0
  }
  "stop" {
    if ($said -match '"stop_hook_active" *: *true') { exit 0 }
    $sum = [Security.Cryptography.SHA256]::Create().ComputeHash($utf8.GetBytes($root))
    $reminded = [IO.Path]::Combine([IO.Path]::GetTempPath(), "workspace-check-" + [BitConverter]::ToString($sum, 0, 6).Replace("-", "").ToLowerInvariant())
    if ([IO.File]::Exists($reminded) -and [IO.File]::GetLastWriteTimeUtc($reminded) -gt [DateTime]::UtcNow.AddMinutes(-15)) { exit 0 }
    $late = Unsaved
    $behind = @(ChangedSources (ReadPages) | Select-Object -First 4)
    if (-not $late -and -not $behind.Count) { exit 0 }
    [IO.File]::WriteAllText($reminded, "") # an empty file among the temporary ones, so that it does not ask again for 15 minutes
    $reason = @("Workspace check, before you finish.")
    if ($late) { $reason += "Not written down yet: $late changed after $memory/now.md was saved. Write there where the work stands now: decided, open, next." }
    if ($behind.Count) { $reason += "Put these notes right while you still know why, each with its new mark:"; $reason += $behind }
    $reason += "Were you corrected, or did something go wrong? Change what made it possible, not only this result. Then finish."
    Say (ConvertTo-Json -Compress ([ordered]@{ decision = "block"; reason = ($reason -join "`n") }))
    Finish 0
  }
  default { Usage }
}
