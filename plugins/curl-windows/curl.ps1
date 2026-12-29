# curl.ps1 list -- <dir> <at>
#          send|head|get|edit -- <dir> <at> <id>
#          new -- <dir>
#
# The same as curl.sh of the plugin `curl`, for Windows PowerShell 5.1 and
# later, with the curl.exe of Windows (10 1803 and later).
#
# The HTTP requests of the .http and .rest files in the panel's folder <dir>,
# in the form of REST Client and IntelliJ. <at> is where the window is: nothing
# (the files of <dir>) or `<file>/` (the requests in it). <id> is a row there:
# `<file>/`, or the number of a request.
#
# The files may have come with a repository someone else wrote: what is in them
# is only ever values here, never code or options. curl.exe gets the headers
# and the body from files and the address after `--`; only http:// and https://
# are sent, and only after hdir has asked. Nothing is read from the
# environment, from other files or from scripts.
#
# Kept in ASCII: Windows PowerShell 5.1 reads a script without a byte order mark
# in the system's code page.
$ErrorActionPreference = 'Stop'
$Given = @($args)
$MaxSize = 1048576 # of a file
$MaxRequests = 1000 # of a file

# The words of both languages; `\u` is read by Regex.Unescape.
$Korean = $env:HDIR_LANG -eq 'ko'
function Word([string]$ko, [string]$en) {
    if ($Korean) { [regex]::Unescape($ko) } else { $en }
}
$Utf8 = New-Object Text.UTF8Encoding $false
function Fail([string]$ko, [string]$en, [string]$what) {
    $text = (Word $ko $en) + $what + "`n"
    $bytes = $Utf8.GetBytes($text)
    $stderr = [Console]::OpenStandardError()
    $stderr.Write($bytes, 0, $bytes.Length)
    $stderr.Flush()
    exit 2
}
$Stdout = [Console]::OpenStandardOutput()
function Write-Bytes([byte[]]$bytes) {
    if ($null -ne $bytes -and $bytes.Length -gt 0) { $Stdout.Write($bytes, 0, $bytes.Length) }
    $Stdout.Flush()
}
function Write-Text([string]$text) { Write-Bytes $Utf8.GetBytes($text) }

$Dot = ' ' + [char]0x00B7 + ' '

# Is something there, a link that leads nowhere too?
function Test-There([string]$path) {
    try {
        $null = [IO.File]::GetAttributes($path)
        $true
    } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] {
        $false
    }
}

function Get-Size([double]$n) {
    $culture = [Globalization.CultureInfo]::InvariantCulture
    if ($n -lt 1024) { return "$n" + (Word ' \ubc14\uc774\ud2b8' ' bytes') }
    if ($n -lt 1048576) { return [string]::Format($culture, '{0:0.0} KiB', $n / 1024) }
    [string]::Format($culture, '{0:0.0} MiB', $n / 1048576)
}

# --- the files --------------------------------------------------------------

# A name of a file that may be shown and opened: ending in .http or .rest, not
# beginning with `-`, and nothing Windows takes for something else.
function Test-FileName([string]$name) {
    $name -match '\.(http|rest)\z' -and $name -notmatch '^-' -and $name -notmatch '[\\/:*?"<>|\x00-\x1f]'
}

# <id> or <at> of a file, `<name>/`: its path. One name in <dir>, a plain file
# and no link.
function Get-FilePath([string]$given) {
    if (-not $given.EndsWith('/', [StringComparison]::Ordinal)) { Fail '\ud30c\uc77c\uc774 \uc544\ub2d8' 'not a file' }
    $name = $given.Substring(0, $given.Length - 1)
    if ($name -eq '' -or $name -eq '.' -or $name -eq '..' -or -not (Test-FileName $name)) {
        Fail '\uc4f8 \uc218 \uc5c6\ub294 \uc774\ub984: ' 'not a name to use: ' $name
    }
    $path = [IO.Path]::Combine($Dir, $name)
    $info = New-Object IO.FileInfo $path
    if (-not $info.Exists -or ($info.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Fail '\ub9c1\ud06c\ub098 \ud30c\uc77c\uc774 \uc544\ub2cc \uac83\uc740 \uc5f4\uc9c0 \uc54a\uc74c: ' 'a link or what is not a file is not opened: ' $name
    }
    if ($info.Length -gt $MaxSize) { Fail '1 MiB\ubcf4\ub2e4 \ucee4\uc11c \uc5f4\uc9c0 \uc54a\uc74c: ' 'larger than 1 MiB, not opened: ' $name }
    $path
}

# The lines of a file read as UTF-8; $null if it is not.
function Read-Lines([string]$path) {
    try {
        $text = [IO.File]::ReadAllText($path, (New-Object Text.UTF8Encoding $false, $true))
    } catch [Text.DecoderFallbackException] {
        return $null
    }
    if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
    , ($text -split "`r?`n")
}

function Get-Sample {
    if ($Korean) {
        return [regex]::Unescape(@'
# HTTP \uc694\uccad \ud30c\uc77c: REST Client(VS Code)\uc640 IntelliJ\uc758 .http \ud615\uc2dd
#
#   ### \uc774\ub984        \uc694\uccad\uc758 \uc2dc\uc791. \ub4a4\uc758 \uae00\uc774 \uc774\ub984
#   \uba54\uc11c\ub4dc \uc8fc\uc18c     \uadf8\ub2e4\uc74c \uccab \uc904. \uba54\uc11c\ub4dc\ub97c \ube7c\uba74 GET
#   \uc774\ub984: \uac12        \ud5e4\ub354. \ube48 \uc904 \ub2e4\uc74c\ubd80\ud130 \ub2e4\uc74c ### \uc55e\uae4c\uc9c0\uac00 \ubcf8\ubb38
#   @\uc774\ub984 = \uac12      \ubcc0\uc218. {{\uc774\ub984}}\uc73c\ub85c \uc4f4\ub2e4. \uc774 \ud30c\uc77c\uc758 \ubcc0\uc218\ub9cc (\ud658\uacbd \ubcc0\uc218, \uc2a4\ud06c\ub9bd\ud2b8 \uc5c6\uc74c)
#   # \ub610\ub294 //       \uc8fc\uc11d (\ubcf8\ubb38 \ubc16\uc5d0\uc11c\ub9cc)
#
# \ud1a0\ud070\uc744 \uc801\uc73c\uba74 \uc774 \ud30c\uc77c\uc5d0 \ube44\ubc00\uc774 \uc0dd\uae41\ub2c8\ub2e4. \uc800\uc7a5\uc18c\uc5d0 \uc62c\ub9ac\uc9c0 \ub9c8\uc138\uc694.

@host = https://example.com
@token = change-me

### \uccab \ud654\uba74
GET {{host}}/
Accept: text/html

### \ub9cc\ub4e4\uae30
POST {{host}}/items
Authorization: Bearer {{token}}
Content-Type: application/json

{"name": "x"}
'@)
    }
    @'
# HTTP requests in the .http form of REST Client (VS Code) and IntelliJ.
#
#   ### name        a request begins; the text after it is its name
#   METHOD address  the first line after that; without a method it is GET
#   Name: value     a header; after a blank line comes the body, up to the next ###
#   @name = value   a variable, used as {{name}}; of this file only (no
#                   environment variables, no scripts)
#   # or //         a comment (outside a body)
#
# With a token in it this file holds a secret: do not commit it.

@host = https://example.com
@token = change-me

### Home page
GET {{host}}/
Accept: text/html

### Create
POST {{host}}/items
Authorization: Bearer {{token}}
Content-Type: application/json

{"name": "x"}
'@
}

# --- the requests -----------------------------------------------------------

function Trim-Blank([string]$text) { $text.Trim([char[]]@([char]32, [char]9)) }
function Test-Start([string]$text, [string]$start) { $text.StartsWith($start, [StringComparison]::Ordinal) }

$Vars = New-Object 'Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
$GlobalError = ''

function New-Block([int]$no) {
    @{ Name = ''; At = $no; Line = $null; LineNo = 0; Err = ''
        Headers = (New-Object Collections.Generic.List[object])
        Body = (New-Object Collections.Generic.List[object]) }
}

# The requests of the file, in order: blocks with a request line, at most
# $MaxRequests ($script:More tells if there were more). The variables go into
# $Vars.
function Read-Blocks([string[]]$lines) {
    $Vars.Clear()
    $script:GlobalError = ''
    $script:More = $false
    $blocks = New-Object Collections.Generic.List[object]
    $b = $null
    $st = 'out'
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $no = $i + 1
        $line = $lines[$i]
        if (Test-Start $line '###') {
            $b = New-Block $no
            $blocks.Add($b)
            $st = 'head'
            $b.Name = Trim-Blank ($line.TrimStart('#'))
            continue
        }
        if ($st -eq 'body') { $b.Body.Add(@($line, $no)); continue }
        $t = Trim-Blank $line
        if ($t -eq '') {
            if ($st -eq 'hdrs') { $st = 'body' }
            continue
        }
        if ((Test-Start $t '#') -or (Test-Start $t '//')) {
            if ($st -eq 'head' -and $b.Name -eq '' -and $t -cmatch '^(#+|//+)[ \t]*@name[ \t]+(.*)$') {
                $b.Name = Trim-Blank $Matches[2]
            }
            continue
        }
        if (Test-Start $t '@') {
            if ($t -cmatch '^@([A-Za-z0-9_.-]+)[ \t]*=(.*)$') {
                $Vars[$Matches[1]] = Trim-Blank $Matches[2]
            } else {
                $why = (Word '\uc904 ' 'line ') + "$no" + ': ' + (Word '\ubcc0\uc218 \uc904\uc774 \uc544\ub2d8 (@\uc774\ub984 = \uac12)' 'not a variable line (@name = value)')
                if ($st -eq 'out' -or $null -eq $b) {
                    if ($script:GlobalError -eq '') { $script:GlobalError = $why }
                } elseif ($b.Err -eq '') { $b.Err = $why }
            }
            continue
        }
        if ($st -eq 'out') {
            $b = New-Block $no
            $blocks.Add($b)
            $st = 'head'
        }
        if ($st -eq 'head') {
            $b.Line = $t
            $b.LineNo = $no
            $st = 'hdrs'
            continue
        }
        $b.Headers.Add(@($t, $no))
    }
    # (a ### with no request after it is not one)
    $out = New-Object Collections.Generic.List[object]
    foreach ($b in $blocks) {
        if ($null -eq $b.Line) {
            if ($b.Err -ne '' -and $script:GlobalError -eq '') { $script:GlobalError = $b.Err }
            continue
        }
        if ($out.Count -ge $MaxRequests) {
            $script:More = $true
            break
        }
        $out.Add($b)
    }
    , $out
}

# {{name}} by the variables of the file; a value may use others (and not
# without end: a file may be written to make it so). An error goes into
# $script:XE.
function Expand-Text([string]$text, [int]$depth) {
    if ($depth -eq 0) {
        $script:XE = ''
        $script:XN = 0
    }
    $out = New-Object Text.StringBuilder
    while (($i = $text.IndexOf('{{', [StringComparison]::Ordinal)) -ge 0) {
        $j = $text.IndexOf('}}', $i + 2, [StringComparison]::Ordinal)
        if ($j -lt 0) { break }
        $k = Trim-Blank ($text.Substring($i + 2, $j - $i - 2))
        $null = $out.Append($text.Substring(0, $i))
        $text = $text.Substring($j + 2)
        if (-not $Vars.ContainsKey($k)) {
            if ($script:XE -eq '') { $script:XE = (Word '\uc815\uc758\ub418\uc9c0 \uc54a\uc740 \ubcc0\uc218 {{' 'undefined variable {{') + $k + '}}' }
            return ''
        }
        if ($depth -ge 10) {
            if ($script:XE -eq '') { $script:XE = (Word '\ubcc0\uc218\uac00 \uc11c\ub85c\ub97c \ubd80\ub984: {{' 'variables that use each other: {{') + $k + '}}' }
            return ''
        }
        $script:XN++
        if ($script:XN -gt 10000 -or $out.Length -gt 1048576) {
            if ($script:XE -eq '') { $script:XE = Word '\ubcc0\uc218\ub97c \ud3bc\uce5c \uae00\uc774 \ub108\ubb34 \ud07c' 'the variables make too much text' }
            return ''
        }
        $null = $out.Append((Expand-Text $Vars[$k] ($depth + 1)))
        if ($script:XE -ne '') { return '' }
    }
    $null = $out.Append($text)
    $out.ToString()
}

function Set-Fail($r, [int]$no, [string]$why) {
    if ($r.Error -eq '') { $r.Error = (Word '\uc904 ' 'line ') + "$no" + ': ' + $why }
    $r
}

$Control = '[\x01-\x08\x0a-\x1f\x7f]'
$Token = '^[-!#$%&''*+.^_`|~0-9A-Za-z]+[ \t]*:'

# The request of a block: Method, Url, Headers, Body, HasBody, or its Error.
function Build-Request($b) {
    $r = @{ Error = $b.Err; Method = ''; Url = ''; Body = ''; HasBody = $false
        Headers = (New-Object Collections.Generic.List[string]) }
    $words = @((Trim-Blank $b.Line) -split '[ \t]+')
    $n = $words.Count
    if ($n -gt 1 -and $words[$n - 1] -cmatch '^HTTP/[0-9.]+$') { $n-- }
    if ($n -eq 1) {
        $r.Method = 'GET'
        $raw = $words[0]
    } elseif ($n -eq 2 -and $words[0] -match '^[A-Za-z]{1,20}$') {
        $r.Method = $words[0].ToUpperInvariant()
        $raw = $words[1]
    } else {
        return Set-Fail $r $b.LineNo (Word '\uccab \uc904\uc740 "\uba54\uc11c\ub4dc \uc8fc\uc18c"' 'the first line is "METHOD address"')
    }
    $r.Url = Expand-Text $raw 0
    if ($XE -ne '') {
        $r.Url = $raw
        return Set-Fail $r $b.LineNo $XE
    }
    if ($r.Url -match $Control -or $r.Url -match '[ \t]') {
        return Set-Fail $r $b.LineNo (Word '\uc8fc\uc18c\uc5d0 \ube48\uce78\uc774\ub098 \uc81c\uc5b4 \ubb38\uc790\uac00 \uc788\uc74c' 'a space or a control character in the address')
    }
    if ($r.Url -notmatch '^https?://[^/?#]') {
        return Set-Fail $r $b.LineNo (Word 'http:// \ub098 https:// \uc8fc\uc18c\uac00 \uc544\ub2d8' 'not an http:// or https:// address')
    }
    foreach ($h in $b.Headers) {
        $line = [string]$h[0]
        if ($line -notmatch $Token) {
            return Set-Fail $r $h[1] (Word '\ud5e4\ub354\uac00 \uc544\ub2d8 (\uc774\ub984: \uac12)' 'not a header (Name: value)')
        }
        $line = Expand-Text $line 0
        if ($XE -ne '') { return Set-Fail $r $h[1] $XE }
        if ($line -match $Control) {
            return Set-Fail $r $h[1] (Word '\ud5e4\ub354\uc5d0 \uc81c\uc5b4 \ubb38\uc790\uac00 \uc788\uc74c' 'a control character in a header')
        }
        $colon = $line.IndexOf([char]':')
        $k = Trim-Blank ($line.Substring(0, $colon))
        $v = Trim-Blank ($line.Substring($colon + 1))
        # (curl takes "Name:" for "leave that header out", "Name;" for an empty one)
        if ($v -eq '') { $r.Headers.Add("$k;") } else { $r.Headers.Add("${k}: $v") }
    }
    $last = $b.Body.Count
    while ($last -gt 0 -and [string]$b.Body[$last - 1][0] -match '^[ \t]*$') { $last-- }
    $parts = New-Object Collections.Generic.List[string]
    for ($i = 0; $i -lt $last; $i++) {
        $line = [string]$b.Body[$i][0]
        # (the body from a file and the scripts that read the answer)
        if ($line -match '^<@?[ \t]+[^ \t]') {
            return Set-Fail $r $b.Body[$i][1] (Word '\ud30c\uc77c\uc5d0\uc11c \ubcf8\ubb38 \uc77d\uae30(< \ud30c\uc77c)\ub294 \ud558\uc9c0 \uc54a\uc74c' 'a body from a file (< file) is not read')
        }
        if ($line -match '^>>?!?[ \t]') {
            return Set-Fail $r $b.Body[$i][1] (Word '\uc751\ub2f5 \ucc98\ub9ac(> ...)\ub294 \ud558\uc9c0 \uc54a\uc74c' 'handling the answer (> ...) is not done')
        }
        $v = Expand-Text $line 0
        if ($XE -ne '') { return Set-Fail $r $b.Body[$i][1] $XE }
        $parts.Add($v)
    }
    $r.Body = $parts -join "`n"
    $r.HasBody = $last -gt 0
    if ($r.Method -ceq 'HEAD' -and $r.HasBody) {
        return Set-Fail $r $b.LineNo (Word 'HEAD\uc5d0\ub294 \ubcf8\ubb38\uc774 \uc5c6\uc74c' 'HEAD has no body')
    }
    $r
}

# What curl needs to send that method: data alone makes a POST.
function Get-How($r) {
    if ($r.Method -ceq 'HEAD') { return 'head' }
    if (($r.Method -ceq 'GET' -and -not $r.HasBody) -or ($r.Method -ceq 'POST' -and $r.HasBody)) { return 'none' }
    'x'
}

# curl.exe may read its arguments in the code page of the system: what is not
# ASCII in the address goes as %XX of UTF-8, as a browser sends it.
function ConvertTo-Ascii([string]$url) {
    $out = New-Object Text.StringBuilder
    foreach ($byte in $Utf8.GetBytes($url)) {
        if ($byte -lt 128) { $null = $out.Append([char]$byte) } else { $null = $out.Append(('%{0:X2}' -f $byte)) }
    }
    $out.ToString()
}

# --- copy as curl.exe -------------------------------------------------------

# One word for PowerShell. hdir does not copy a text with control characters (a
# body of several lines): those are joined in as "`n" and the like.
$SingleQuote = '[''\u2018\u2019\u201a\u201b]'
function ConvertTo-PsWord([string]$word) {
    if ($word -notmatch '[\x00-\x1f\x7f]') { return "'" + ($word -replace $SingleQuote, '$0$0') + "'" }
    $parts = @()
    foreach ($piece in [regex]::Split($word, '([\x00-\x1f\x7f])')) {
        if ($piece -eq '') { continue }
        if ($piece.Length -eq 1 -and $piece -match '[\x00-\x1f\x7f]') {
            $code = [int][char]$piece
            if ($code -eq 10) { $parts += '"`n"' }
            elseif ($code -eq 13) { $parts += '"`r"' }
            elseif ($code -eq 9) { $parts += '"`t"' }
            else { $parts += "([string][char]$code)" }
        } else {
            $parts += "'" + ($piece -replace $SingleQuote, '$0$0') + "'"
        }
    }
    '(' + ($parts -join ' + ') + ')'
}

# As CommandLineToArgvW takes a line apart again.
function Quoted([string]$word) {
    if ($word -ne '' -and $word -notmatch '[\s"]') { return $word }
    $word = [regex]::Replace($word, '(\\*)"', '$1$1\"')
    '"' + [regex]::Replace($word, '(\\+)\z', '$1$1') + '"'
}

# Windows PowerShell 5.1 passes a " in an argument on as it is, and so it is
# lost; PowerShell 7.3 and later write \" for it. Where it matters the command
# asks for the old way and writes \" itself, so that both send the same.
function Get-CopyCommand($r) {
    $words = @('-sS', '-L', '--globoff')
    switch (Get-How $r) {
        'head' { $words += '-I' }
        'x' { $words += @('-X', $r.Method) }
    }
    foreach ($h in $r.Headers) { $words += @('-H', $h) }
    if ($r.HasBody) { $words += @('--data-raw', $r.Body) }
    $words += ConvertTo-Ascii $r.Url
    $legacy = @($words | Where-Object { $_ -match '"' -or ($_ -match '\s' -and $_ -match '\\\z') }).Count -gt 0
    if ($legacy) {
        $words = @($words | ForEach-Object {
                $w = [regex]::Replace($_, '(\\*)"', '$1$1\"')
                if ($w -match '\s') { $w = [regex]::Replace($w, '(\\+)\z', '$1$1') }
                $w
            })
    }
    $line = 'curl.exe ' + (@($words | ForEach-Object { ConvertTo-PsWord $_ }) -join ' ')
    if ($legacy) { $line = '& { $PSNativeCommandArgumentPassing = ''Legacy''; ' + $line + ' }' }
    $line
}

# --- the list ---------------------------------------------------------------

function Write-Json($rows, [string]$note) {
    $document = @{ rows = @($rows); note = $note }
    Write-Text (ConvertTo-Json -Depth 4 -Compress -InputObject $document)
}

# The files of <dir>: one row each, `<name>/`.
function Show-Files {
    $rows = New-Object Collections.Generic.List[object]
    # (in the order of the characters: Sort-Object goes by the rules of a
    # language, which are not the same in PowerShell 5.1 and 7)
    # (and only the names are sorted: PowerShell 7 sorts a copy of a second
    # array given to Array.Sort)
    $byName = @{}
    foreach ($f in @(Get-ChildItem -LiteralPath $Dir -Force -File -ErrorAction SilentlyContinue)) { $byName[$f.Name] = $f }
    $names = [string[]]@($byName.Keys)
    [Array]::Sort($names, [StringComparer]::Ordinal)
    foreach ($info in @($names | ForEach-Object { $byName[$_] })) {
        if (-not (Test-FileName $info.Name) -or ($info.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        $state = 'ok'
        if ($info.Length -gt $MaxSize) {
            $count = Word '1 MiB \ub118\uc74c' 'over 1 MiB'
            $state = 'error'
        } else {
            $lines = Read-Lines $info.FullName
            if ($null -eq $lines) {
                $count = Word 'UTF-8 \uc544\ub2d8' 'not UTF-8'
                $state = 'error'
            } else {
                $blocks = Read-Blocks $lines
                $wrong = 0
                foreach ($b in $blocks) { if ((Build-Request $b).Error -ne '') { $wrong++ } }
                $count = Word "\uc694\uccad $($blocks.Count)\uac1c" "$($blocks.Count) requests"
                if ($More) { $count += '+' }
                if ($wrong -gt 0) {
                    $count += (Word ', \uc624\ub958 ' ', wrong ') + "$wrong"
                    $state = 'warn'
                }
            }
        }
        $rows.Add([ordered]@{ id = $info.Name + '/'; cells = @($info.Name, $count, (Get-Size $info.Length))
                state = $state; path = $info.FullName })
    }
    if ($rows.Count -gt 0) {
        $note = $Dir + $Dot + (Word ".http \ud30c\uc77c $($rows.Count)\uac1c" "$($rows.Count) .http files")
    } else {
        $note = Word '\uc774 \ud3f4\ub354\uc5d0 .http \ud30c\uc77c\uc774 \uc5c6\uc74c (n\uc73c\ub85c \uc0c8\ub85c \ub9cc\ub4e4\uae30)' 'no .http file in this folder (n makes one)'
    }
    Write-Json $rows.ToArray() $note
}

# The requests of the file of <at>: one row each, by number.
function Show-Requests {
    $path = Get-FilePath $At
    $name = [IO.Path]::GetFileName($path)
    $lines = Read-Lines $path
    if ($null -eq $lines) { Fail 'UTF-8 \ud30c\uc77c\uc774 \uc544\ub2d8: ' 'not a UTF-8 file: ' $name }
    $rows = New-Object Collections.Generic.List[object]
    $errors = @()
    $count = 0
    foreach ($b in (Read-Blocks $lines)) {
        $count++
        $r = Build-Request $b
        $title = $b.Name
        if ($title -eq '') { $title = (Word '\uc694\uccad ' 'request ') + "$count" }
        $row = [ordered]@{ id = "$count" }
        if ($r.Error -ne '') {
            $row.cells = @($title, $r.Method, ((Word '\uc624\ub958: ' 'error: ') + $r.Error))
            $row.state = 'error'
            $errors += $r.Error
        } else {
            $row.cells = @($title, $r.Method, $r.Url)
            if (@('GET', 'HEAD', 'OPTIONS') -ccontains $r.Method) { $row.state = 'ok' } else { $row.state = 'warn' }
        }
        $row.path = $path
        if ($r.Error -eq '') { $row.copy = Get-CopyCommand $r }
        $rows.Add($row)
    }
    $note = $name + $Dot + (Word "\uc694\uccad $count\uac1c" "$count requests")
    if ($More) { $note += $Dot + (Word "\uc55e\uc758 $MaxRequests\uac1c\ub9cc" "the first $MaxRequests only") }
    if ($GlobalError -ne '') { $note += $Dot + $GlobalError }
    if ($errors.Count -gt 0) {
        $note += $Dot + (Word '\uc624\ub958 ' 'errors ') + "$($errors.Count): " + (@($errors | Select-Object -First 3) -join '; ')
        if ($errors.Count -gt 3) { $note += ' ' + [char]0x2026 }
    }
    Write-Json $rows.ToArray() $note
}

# The block of that number in a file, or $null.
function Get-Block([string]$path, [int]$want) {
    $lines = Read-Lines $path
    if ($null -eq $lines) { Fail 'UTF-8 \ud30c\uc77c\uc774 \uc544\ub2d8: ' 'not a UTF-8 file: ' ([IO.Path]::GetFileName($path)) }
    $blocks = Read-Blocks $lines
    if ($want -lt 1 -or $want -gt $blocks.Count) { return $null }
    $blocks[$want - 1]
}

# --- sending ----------------------------------------------------------------

# Runs curl.exe; what -w writes comes back. It says on stderr why it failed.
function Invoke-Curl([string[]]$words) {
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $Curl
    $start.Arguments = (@($words) | ForEach-Object { Quoted $_ }) -join ' '
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.StandardOutputEncoding = $Utf8
    $run = [Diagnostics.Process]::Start($start)
    $text = $run.StandardOutput.ReadToEnd()
    $run.WaitForExit()
    @{ Code = $run.ExitCode; Out = $text.Trim() }
}

# Sends the request. The headers go in a file too: curl.exe might read them in
# the code page of the system. (A text after -d or --data-raw that begins with
# @ would name a file: the body goes as one.)
function Send-Request($r, [int]$max, [string[]]$more) {
    $words = @('-q', '-sS', '--globoff', '--proto', '=http,https', '--proto-redir', '=http,https',
        '-L', '--max-redirs', '5', '--connect-timeout', '10', '--max-time', "$max") + $more
    switch (Get-How $r) {
        'head' { $words += '-I' }
        'x' { $words += @('-X', $r.Method) }
    }
    if ($r.Headers.Count -gt 0) {
        $file = Join-Path $Tmp 'headers'
        [IO.File]::WriteAllText($file, (($r.Headers -join "`n") + "`n"), $Utf8)
        $words += @('-H', "@$file")
    }
    if ($r.HasBody) {
        $file = Join-Path $Tmp 'body'
        [IO.File]::WriteAllText($file, $r.Body, $Utf8)
        $words += @('--data-binary', "@$file")
    }
    $words += @('--', (ConvertTo-Ascii $r.Url))
    Invoke-Curl $words
}

function Read-Head {
    $path = Join-Path $Tmp 'head'
    if (-not [IO.File]::Exists($path)) { return '' }
    [IO.File]::ReadAllText($path, $Utf8) -replace "`r", ''
}

# A header of the last answer (-L writes those of every one).
function Get-LastHeader([string]$head, [string]$name) {
    $value = ''
    foreach ($line in $head -split "`n") {
        if ($line -match '^HTTP/') { $value = '' }
        elseif ($line.StartsWith("${name}:", [StringComparison]::OrdinalIgnoreCase)) {
            $value = Trim-Blank ($line.Substring($name.Length + 1))
        }
    }
    $value
}

function Get-Footer([string]$out) {
    $f = @($out -split ' ')
    $culture = [Globalization.CultureInfo]::InvariantCulture
    $t = [double]::Parse($f[1], $culture)
    if ($t -lt 1) { $time = [string]::Format($culture, '{0:0} ms', $t * 1000) } else { $time = [string]::Format($culture, '{0:0.00} s', $t) }
    "-- HTTP $($f[0]), $time, " + (Get-Size ([double]::Parse($f[2], $culture))) + "`n"
}

function Write-File([string]$path) {
    $bytes = [IO.File]::ReadAllBytes($path)
    Write-Bytes $bytes
    if ($bytes.Length -gt 0 -and $bytes[$bytes.Length - 1] -ne 10) { Write-Text "`n" }
}

function Show-Answer($r, [bool]$all) {
    Write-Text "> $($r.Method) $($r.Url)`n"
    $body = Join-Path $Tmp 'answer'
    $res = Send-Request $r 28 @('-D', (Join-Path $Tmp 'head'), '-o', $body,
        '-w', '%{http_code} %{time_total} %{size_download}')
    if ($res.Code -ne 0) { exit $res.Code }
    $head = Read-Head
    Write-Text $head
    if ($all -and (Get-How $r) -ne 'head' -and [IO.File]::Exists($body) -and (New-Object IO.FileInfo $body).Length -gt 0) {
        $type = (Get-LastHeader $head 'Content-Type').ToLowerInvariant()
        if ($type -match '^(image|audio|video|font)/|^application/(octet-stream|pdf|zip|gzip|x-tar|x-7z)') {
            Write-Text ((Word '(\ubc14\uc774\ub108\ub9ac \ubcf8\ubb38: c\ub85c \ub0b4\ub824\ubc1b\uae30)' '(a binary body: c downloads it)') + "`n")
        } elseif ($type -match 'json' -and $Jq) {
            $start = New-Object Diagnostics.ProcessStartInfo
            $start.FileName = $Jq
            $start.Arguments = '. ' + (Quoted $body)
            $start.UseShellExecute = $false
            $start.RedirectStandardOutput = $true
            $start.RedirectStandardError = $true
            $run = [Diagnostics.Process]::Start($start)
            $pretty = New-Object IO.MemoryStream
            $run.StandardOutput.BaseStream.CopyTo($pretty)
            $null = $run.StandardError.ReadToEnd()
            $run.WaitForExit()
            if ($run.ExitCode -eq 0) { Write-Bytes $pretty.ToArray() } else { Write-File $body }
        } else {
            Write-File $body
        }
        Write-Text "`n"
    }
    Write-Text (Get-Footer $res.Out)
}

# --- downloading ------------------------------------------------------------

# The name the answer gives (Content-Disposition), or the last part of the
# address. Empty if neither has one.
function Get-GivenName([string]$head, [string]$url) {
    $cd = Get-LastHeader $head 'Content-Disposition'
    if ($cd -match '(?i)filename\*[ \t]*=[ \t]*"?([^;"]*)') {
        $v = Trim-Blank $Matches[1]
        if ($v -match '^utf-8''[^'']*''(.*)$') { return [uri]::UnescapeDataString($Matches[1]) }
    }
    if ($cd -match '(?i)filename[ \t]*=[ \t]*(?:"((?:[^"\\]|\\.)*)"|([^; \t]*))') {
        $v = "$($Matches[1])$($Matches[2])"
        $v = [regex]::Replace($v, '\\(.)', '$1')
        if ($v -ne '') { return $v }
    }
    $u = $url -replace '#.*$', '' -replace '\?.*$', '' -replace '^[A-Za-z]+://[^/]*', ''
    [uri]::UnescapeDataString($u.Substring($u.LastIndexOf([char]'/') + 1))
}

# No slash, no control characters and nothing Windows takes for something else
# (a drive, a stream, a device, a dot or a space it drops); not beginning with
# `-` (an option) or `.` (hidden).
function Get-CleanName([string]$name) {
    $name = $name -replace '[\x00-\x1f\x7f]', ''
    $name = $name.Substring([Math]::Max($name.LastIndexOf([char]'/'), $name.LastIndexOf([char]'\')) + 1)
    $name = ($name -replace '[:*?"<>|]', '_').TrimEnd([char[]]@([char]32, [char]46))
    if ($name -match '^[-.]' -or $name -match '^(con|prn|aux|nul|com[0-9\u00b9\u00b2\u00b3]|lpt[0-9\u00b9\u00b2\u00b3])(\.|\z)') {
        $name = '_' + $name
    }
    if ($name -eq '' -or $name.Length -gt 200) { return 'download' }
    $name
}

function Save-Answer($r) {
    if ((Get-How $r) -eq 'head') { Fail 'HEAD \uc694\uccad\uc5d0\ub294 \ub0b4\ub824\ubc1b\uc744 \ubcf8\ubb38\uc774 \uc5c6\uc74c' 'a HEAD request has no body to download' }
    # (curl.exe might not take every name of a folder: the file is copied there
    # after)
    $part = Join-Path $Tmp 'download'
    $res = Send-Request $r 120 @('--fail', '-D', (Join-Path $Tmp 'head'), '-o', $part,
        '-w', '%{http_code} %{url_effective}')
    $fields = @($res.Out -split ' ', 2)
    if ($res.Code -eq 22) {
        Fail '\uc11c\ubc84\uac00 \uc624\ub958\ub85c \ub2f5\ud568: \uc800\uc7a5\ud558\uc9c0 \uc54a\uc74c, HTTP ' 'the server answered with an error: not saved, HTTP ' $fields[0]
    }
    if ($res.Code -ne 0) { exit $res.Code }
    # (curl.exe makes no file for an empty body)
    if (-not [IO.File]::Exists($part)) { [IO.File]::WriteAllBytes($part, [byte[]]@()) }
    $url = $r.Url
    if ($fields.Count -gt 1) { $url = $fields[1] }
    $name = Get-CleanName (Get-GivenName (Read-Head) $url)
    $to = [IO.Path]::Combine($Dir, $name)
    if (Test-There $to) { Fail '\ud328\ub110\uc758 \ud3f4\ub354\uc5d0 \uc774\ubbf8 \uc788\uc74c: ' "already in the panel's folder: " $name }
    # (a copy takes the permissions of the folder; it does not write over one)
    try {
        [IO.File]::Copy($part, $to, $false)
    } catch [IO.IOException] {
        if (Test-There $to) { Fail '\ud328\ub110\uc758 \ud3f4\ub354\uc5d0 \uc774\ubbf8 \uc788\uc74c: ' "already in the panel's folder: " $name }
        throw
    }
    Write-Text ((Word '\uc800\uc7a5\ud568: ' 'saved: ') + $name + "`n")
}

# --- editing ----------------------------------------------------------------

# In $env:VISUAL or $env:EDITOR if set (a program and its options, split at
# spaces, as in "code -w"), else Notepad.
function Edit-File([string]$path) {
    $editor = $env:VISUAL
    if (-not $editor) { $editor = $env:EDITOR }
    if (-not $editor) { $editor = 'notepad.exe' }
    $words = @($editor.Trim() -split '\s+')
    $rest = @($words | Select-Object -Skip 1) + @($path)
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $words[0]
    $start.Arguments = (@($rest) | ForEach-Object { Quoted $_ }) -join ' '
    $start.UseShellExecute = $false
    $run = [Diagnostics.Process]::Start($start)
    $run.WaitForExit()
}

# A new requests.http with examples, only where there is none.
function New-File {
    $path = [IO.Path]::Combine($Dir, 'requests.http')
    if (Test-There $path) { Fail '\uc774\ubbf8 \uc788\uc74c: requests.http (e\ub85c \ud3b8\uc9d1)' 'already there: requests.http (e edits it)' }
    $text = ((Get-Sample) -replace "`r?`n", "`r`n") + "`r`n"
    try {
        $stream = New-Object IO.FileStream -ArgumentList $path, ([IO.FileMode]::CreateNew), ([IO.FileAccess]::Write)
    } catch {
        Fail '\ub9cc\ub4e4 \uc218 \uc5c6\uc74c: ' 'cannot make: ' $path
    }
    try {
        $bytes = $Utf8.GetBytes($text)
        $stream.Write($bytes, 0, $bytes.Length)
    } finally {
        $stream.Close()
    }
    Edit-File $path
}

# ----------------------------------------------------------------------------

$Verb = [string]$Given[0]
$Counts = @{ list = 4; new = 3; send = 5; head = 5; get = 5; edit = 5 }
if (@('list', 'new', 'send', 'head', 'get', 'edit') -cnotcontains $Verb) { Fail 'unknown verb' 'unknown verb' }
# (PowerShell makes two arguments of one like `-a:b`)
if ($Given.Count -ne $Counts[$Verb] -or [string]$Given[1] -cne '--') { Fail '\uc778\uc790\uac00 \ub9de\uc9c0 \uc54a\uc74c' 'wrong arguments' }
$Dir = [string]$Given[2]
$At = [string]$Given[3]
$Id = [string]$Given[4]
if (-not [IO.Path]::IsPathRooted($Dir) -or $Dir -match '^\\\\\?\\') { Fail '\ud328\ub110\uc758 \ud3f4\ub354\ub97c \ubaa8\ub984' "the panel's folder is not known" }
if (-not [IO.Directory]::Exists($Dir)) { Fail '\ud3f4\ub354\uac00 \uc544\ub2d8: ' 'not a folder: ' $Dir }

switch ($Verb) {
    'list' { if ($At -eq '') { Show-Files } else { Show-Requests } }
    'new' { New-File }
    'edit' {
        # (goes to no line)
        if ($At -eq '') { Edit-File (Get-FilePath $Id) } else { Edit-File (Get-FilePath $At) }
    }
    default {
        if ($At -eq '') { Fail '\ud30c\uc77c \uc548\uc5d0\uc11c\ub9cc \ub428: Enter\ub85c \ub4e4\uc5b4\uac00\uae30' 'only inside a file: Enter goes into it' }
        if ($Id -cnotmatch '^[1-9][0-9]{0,5}\z') { Fail '\uc694\uccad \ubc88\ud638\uac00 \uc544\ub2d8' 'not the number of a request' }
        if ($env:HDIR_OFFLINE -eq '1') { Fail '\uc624\ud504\ub77c\uc778 \ubaa8\ub4dc\ub77c \ubcf4\ub0b4\uc9c0 \uc54a\uc74c' 'offline mode: nothing is sent' }
        $Curl = @(Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue |
                ForEach-Object { $_.Path })[0]
        if (-not $Curl) { Fail 'curl.exe\uac00 \uc5c6\uc74c' 'there is no curl.exe' }
        $Jq = @(Get-Command jq.exe -CommandType Application -ErrorAction SilentlyContinue |
                ForEach-Object { $_.Path })[0]
        $b = Get-Block (Get-FilePath $At) ([int]$Id)
        if ($null -eq $b) {
            Fail '\uadf8 \ubc88\ud638\uc758 \uc694\uccad\uc774 \uc5c6\uc74c (\ud30c\uc77c\uc774 \ubc14\ub00c\uc5c8\uc73c\uba74 r)' 'there is no request of that number (r, if the file has changed)'
        }
        $r = Build-Request $b
        if ($r.Error -ne '') { Fail '' '' $r.Error }
        $Tmp = Join-Path ([IO.Path]::GetTempPath()) ('hdir-curl.' + [guid]::NewGuid().ToString('N'))
        $null = [IO.Directory]::CreateDirectory($Tmp)
        try {
            switch ($Verb) {
                'send' { Show-Answer $r $true }
                'head' { Show-Answer $r $false }
                'get' { Save-Answer $r }
            }
        } finally {
            Remove-Item -LiteralPath $Tmp -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
