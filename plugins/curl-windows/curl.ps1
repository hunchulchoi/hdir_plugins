# curl.ps1 list -- <dir> <at>
#          send|head|get|edit -- <dir> <at> <id>
#          new -- <dir>
#          ask -- <dir>
#
# The same as curl.sh of the plugin `curl`, for Windows PowerShell 5.1 and
# later, with the curl.exe of Windows (10 1803 and later).
#
# The HTTP requests of the .http and .rest files in the panel's folder <dir>,
# in the form of REST Client and IntelliJ. <at> is where the window is: nothing
# (the files of <dir>) or `<file>/` (the requests in it). <id> is a row there:
# `<file>/`, or `<number>-<hash>` of a request, the hash being that of what it
# sends; a request sends only while the file still makes the same one.
#
# The files may have come with a repository someone else wrote: what is in them
# is only ever values here, never code or options. curl.exe gets the headers,
# the body and the address from files; only http:// and https://
# are sent, and only after hdir has asked. No variable of the environment,
# no other file and no script goes into a request of a file.
#
# `ask` sends what was typed into the form of hdir (0.1.64 and later), which
# gives it in HDIR_FIELD_METHOD, _URL, _HEADERS and _BODY. No variables, no
# comments, no files there: a text is a text. Only this is added: http:// or
# https:// where there is none, and the Content-Type of JSON (shown). Blank
# lines at the end of the body go. curl.exe does not get those variables; what
# was typed goes to its standard input, into no file and, but for the method, no
# argument. (The answer is in a file while it comes: a server that repeats the
# request puts it there.)
#
# Kept in ASCII: Windows PowerShell 5.1 reads a script without a byte order mark
# in the system's code page.
$ErrorActionPreference = 'Stop'
$Given = @($args)
$MaxSize = 1048576 # of a file
$MaxRequests = 1000 # of a file
$FileLeft = 8388608 # of the text the variables of a file make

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

# "3 requests", "1 request"; in Korean a counter word.
function Get-Many([int]$n, [string]$ko, [string]$one, [string]$more) {
    if ($Korean) { return [regex]::Unescape($ko) + " $n" + [regex]::Unescape('\uac1c') }
    if ($n -eq 1) { "$n $one" } else { "$n $more" }
}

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
    if ($n -eq 1) { return '1' + (Word ' \ubc14\uc774\ud2b8' ' byte') }
    if ($n -lt 1024) { return "$n" + (Word ' \ubc14\uc774\ud2b8' ' bytes') }
    if ($n -lt 1048576) { return [string]::Format($culture, '{0:0.0} KiB', $n / 1024) }
    [string]::Format($culture, '{0:0.0} MiB', $n / 1048576)
}

# --- the files --------------------------------------------------------------

# A name of a file that may be shown and opened: ending in .http or .rest, not
# beginning with `-`, and nothing Windows takes for something else. Nor what
# cmd.exe would read as its own (an editor may be a .cmd behind a program).
function Test-FileName([string]$name) {
    $name -match '\.(http|rest)\z' -and $name -notmatch '^-' -and $name -notmatch '[\\/:*?"<>|\x00-\x1f&%^()!;,=''`]' -and
    $name -notmatch '(?i)^(con|prn|aux|nul|conin\$|conout\$|com[0-9\u00b9\u00b2\u00b3]|lpt[0-9\u00b9\u00b2\u00b3])[ ]*(\.|\z)'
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

# The lines of a file read as UTF-8; $null if it is not, as in curl.sh. (Not
# File.ReadAllText: it would read UTF-16 by its byte order mark. Nor a NUL:
# UTF-16 without one is UTF-8 by the bytes.)
function Read-Lines([string]$path) {
    try {
        $text = (New-Object Text.UTF8Encoding $false, $true).GetString([IO.File]::ReadAllBytes($path))
    } catch [Text.DecoderFallbackException] {
        return $null
    }
    if ($text.IndexOf([char]0) -ge 0) { return $null }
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

function New-Block([int]$no, [bool]$stay) {
    @{ Name = ''; At = $no; Line = $null; LineNo = 0; Err = ''; Query = ''; NoRedirect = $stay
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
    $stay = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $no = $i + 1
        $line = $lines[$i]
        if (Test-Start $line '###') {
            $b = New-Block $no $false
            $blocks.Add($b)
            $st = 'head'
            $stay = $false
            $b.Name = Trim-Blank ($line.TrimStart('#'))
            continue
        }
        # (IntelliJ: the file an answer was saved in)
        if ($line -cmatch '^<>([ \t]|\z)') { continue }
        if ($st -eq 'body') { $b.Body.Add(@($line, $no)); continue }
        $t = Trim-Blank $line
        if ($t -eq '') {
            if ($st -eq 'hdrs') { $st = 'body' }
            continue
        }
        if ((Test-Start $t '#') -or (Test-Start $t '//')) {
            if ($t -cmatch '^(#+|//+)[ \t]*@no-redirect[ \t]*\z') {
                if ($st -eq 'out') { $stay = $true } else { $b.NoRedirect = $true }
            } elseif ($st -eq 'head' -and $b.Name -eq '' -and $t -cmatch '^(#+|//+)[ \t]*@name[ \t]+(.*)$') {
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
            $b = New-Block $no $stay
            $blocks.Add($b)
            $st = 'head'
            $stay = $false
        }
        if ($st -eq 'head') {
            $b.Line = $t
            $b.LineNo = $no
            $st = 'hdrs'
            continue
        }
        # (REST Client: the query of the address may go on over the next lines)
        if ($b.Headers.Count -eq 0 -and $t -match '^[?&]') {
            $b.Query += $t -replace '[ \t]+HTTP/[0-9.]+\z', ''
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

# {{name}} by the variables of the file; a value may use others. A file may be
# written to make that go on without end or to make a great deal of text:
# $script:XB is what is left of the 1 MiB of the request, or of the 8 MiB of
# the file ($script:FileLeft) when that is less, $script:XN counts its
# uses of a variable. An error goes into $script:XE. (A name has no `{`: as in
# curl.sh, `{{{a}}` is `{` and a.)
$VarUse = New-Object Text.RegularExpressions.Regex '\{\{([^{]*?)\}\}'
function Get-TooBig { Word '\ubcc0\uc218\ub97c \ud3bc\uce5c \uae00\uc774 \ub108\ubb34 \ud07c (\uc694\uccad \ud558\ub098\uc5d0 1 MiB, \ud30c\uc77c \uc804\uccb4\uc5d0 8 MiB\uae4c\uc9c0)' 'the variables make too much text (1 MiB a request, 8 MiB a file at most)' }
function Expand-Text([string]$text, [int]$depth) {
    if ($depth -eq 0) { $script:XE = '' }
    if ($text.IndexOf('{{', [StringComparison]::Ordinal) -lt 0) {
        if ($text.Length -gt $script:XB) { $script:XE = Get-TooBig; return '' }
        return $text
    }
    $out = New-Object Text.StringBuilder
    $p = 0
    for ($m = $VarUse.Match($text); $m.Success; $m = $m.NextMatch()) {
        $null = $out.Append($text, $p, $m.Index - $p)
        $p = $m.Index + $m.Length
        $k = Trim-Blank $m.Groups[1].Value
        if (-not $Vars.ContainsKey($k)) {
            $script:XE = (Word '\uc815\uc758\ub418\uc9c0 \uc54a\uc740 \ubcc0\uc218 {{' 'undefined variable {{') + (Get-Cut $k 100) + '}}'
            return ''
        }
        if ($depth -ge 10) {
            $script:XE = (Word '\ubcc0\uc218\uac00 \uc11c\ub85c\ub97c \ubd80\ub984: {{' 'variables that use each other: {{') + (Get-Cut $k 100) + '}}'
            return ''
        }
        $script:XN++
        if ($script:XN -gt 10000) { $script:XE = Get-TooBig; return '' }
        $null = $out.Append((Expand-Text $Vars[$k] ($depth + 1)))
        if ($script:XE -ne '') { return '' }
        if ($out.Length -gt $script:XB) { $script:XE = Get-TooBig; return '' }
    }
    $null = $out.Append($text, $p, $text.Length - $p)
    if ($out.Length -gt $script:XB) { $script:XE = Get-TooBig; return '' }
    $out.ToString()
}

# At most $n characters.
function Get-Cut([string]$text, [int]$n) {
    if ($text.Length -le $n) { return $text }
    $text.Substring(0, $n - 3) + '...'
}

# What a part of the request leaves of its 1 MiB.
function Use-Budget($r, [string]$text, [int]$no) {
    $script:XB -= $text.Length + 1
    if ($script:XB -lt 0) { $null = Set-Fail $r $no (Get-TooBig); return $false }
    $true
}

function Set-Fail($r, [int]$no, [string]$why) {
    if ($r.Error -eq '') { $r.Error = (Word '\uc904 ' 'line ') + "$no" + ': ' + $why }
}

$Control = '[\x01-\x08\x0a-\x1f\x7f]'
$Token = '^[-!#$%&''*+.^_`|~0-9A-Za-z]+[ \t]*:'

# The request of a block: Method, Url, Headers, Body, HasBody, Follow, Size,
# or its Error. With $headOnly, no body is made (the count of the files).
function Build-Request($b, [bool]$headOnly) {
    $r = @{ Error = $b.Err; Method = ''; Url = ''; Body = ''; HasBody = $false; Follow = $false; Size = 0
        Headers = (New-Object Collections.Generic.List[string]) }
    $script:XB = [Math]::Min(1048576, $script:FileLeft)
    $start = $script:XB
    $script:XN = 0
    try { $null = Build-Into $r $b $headOnly } finally {
        $r.Size = $start - $script:XB
        # (one budget for all the requests of a list)
        $script:FileLeft -= $r.Size
    }
    $r
}
# What is wrong with an address, or nothing.
function Get-UrlFault([string]$url) {
    if ($url -match $Control -or $url -match '[ \t]') {
        return (Word '\uc8fc\uc18c\uc5d0 \ube48\uce78\uc774\ub098 \uc81c\uc5b4 \ubb38\uc790\uac00 \uc788\uc74c' 'a space or a control character in the address')
    }
    if ($url -notmatch '^https?://[^/?#]') {
        return (Word 'http:// \ub098 https:// \uc8fc\uc18c\uac00 \uc544\ub2d8' 'not an http:// or https:// address')
    }
    $auth = $url.Substring($url.IndexOf('://', [StringComparison]::Ordinal) + 3) -replace '[/?#].*$', ''
    # (user@host: the row would show one host and the request go to another)
    if ($auth.Contains('@') -or $auth.Contains('\')) {
        return (Word '\uc8fc\uc18c\uc5d0 @(\uc0ac\uc6a9\uc790 \uc815\ubcf4)\ub098 \\\uac00 \uc788\uc74c' 'an @ (user information) or a \ in the address')
    }
    ''
}
function Get-NoHeader { Word '\ud5e4\ub354\uac00 \uc544\ub2d8 (\uc774\ub984: \uac12)' 'not a header (Name: value)' }
# Adds a header line; what is wrong with it, or nothing.
function Add-Header($r, [string]$line) {
    if ($line -match $Control) {
        return (Word '\ud5e4\ub354\uc5d0 \uc81c\uc5b4 \ubb38\uc790\uac00 \uc788\uc74c' 'a control character in a header')
    }
    $colon = $line.IndexOf([char]':')
    $k = Trim-Blank ($line.Substring(0, $colon))
    $v = Trim-Blank ($line.Substring($colon + 1))
    # (curl takes "Name:" for "leave that header out", "Name;" for an empty one)
    # (.Length: -eq goes by the culture, to which U+200B is nothing)
    if ($v.Length -eq 0) { $r.Headers.Add("$k;") } else { $r.Headers.Add("${k}: $v") }
    ''
}
# (where an answer sends it, only what carries nothing of its own: a token in
# a header or a body is not to go to another place than the row shows)
function Test-Follow($r) { (@('GET', 'HEAD') -ccontains $r.Method) -and $r.Headers.Count -eq 0 -and -not $r.HasBody }
function Get-HeadBody { Word 'HEAD\uc5d0\ub294 \ubcf8\ubb38\uc774 \uc5c6\uc74c' 'HEAD has no body' }

function Build-Into($r, $b, [bool]$headOnly) {
    if ($r.Error -ne '') { return }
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
    $raw += $b.Query
    $r.Url = Expand-Text $raw 0
    if ($XE -ne '') {
        $r.Url = $raw
        return Set-Fail $r $b.LineNo $XE
    }
    if (-not (Use-Budget $r $r.Url $b.LineNo)) { return }
    $fault = Get-UrlFault $r.Url
    if ($fault -ne '') { return Set-Fail $r $b.LineNo $fault }
    foreach ($h in $b.Headers) {
        $line = [string]$h[0]
        if ($line -notmatch $Token) {
            return Set-Fail $r $h[1] (Get-NoHeader)
        }
        $line = Expand-Text $line 0
        if ($XE -ne '') { return Set-Fail $r $h[1] $XE }
        if (-not (Use-Budget $r $line $h[1])) { return }
        $fault = Add-Header $r $line
        if ($fault -ne '') { return Set-Fail $r $h[1] $fault }
    }
    $last = $b.Body.Count
    while ($last -gt 0 -and [string]$b.Body[$last - 1][0] -match '^[ \t]*$') { $last-- }
    $r.HasBody = $last -gt 0
    if ($r.Method -ceq 'HEAD' -and $r.HasBody) {
        return Set-Fail $r $b.LineNo (Get-HeadBody)
    }
    $r.Follow = -not $b.NoRedirect -and (Test-Follow $r)
    if ($headOnly) { return }
    $parts = New-Object Collections.Generic.List[string]
    for ($i = 0; $i -lt $last; $i++) {
        $line = [string]$b.Body[$i][0]
        # (the body from a file and the scripts that read the answer)
        # (also <./file and <C:\file; but not </tag>, which ends with >)
        if ($line -match '^<@?[ \t]+[^ \t]' -or $line -match '^<@?(\.\.?[/\\]|~/|\\|[A-Za-z]:[/\\])' -or ($line -match '^<@?/' -and $line.IndexOf('>') -lt 0)) {
            return Set-Fail $r $b.Body[$i][1] (Word '\ud30c\uc77c\uc5d0\uc11c \ubcf8\ubb38 \uc77d\uae30(< \ud30c\uc77c)\ub294 \ud558\uc9c0 \uc54a\uc74c' 'a body from a file (< file) is not read')
        }
        if ($line -match '^>>?!?[ \t]') {
            return Set-Fail $r $b.Body[$i][1] (Word '\uc751\ub2f5 \ucc98\ub9ac(> ...)\ub294 \ud558\uc9c0 \uc54a\uc74c' 'handling the answer (> ...) is not done')
        }
        $v = Expand-Text $line 0
        if ($XE -ne '') { return Set-Fail $r $b.Body[$i][1] $XE }
        if (-not (Use-Budget $r $v $b.Body[$i][1])) { return }
        $parts.Add($v)
    }
    $r.Body = $parts -join "`n"
}

# --- a request from the form of hdir ----------------------------------------

# What was typed. The variables are gone from here on: curl.exe is not to have
# them.
function Read-Fields {
    $typed = @{}
    # (asked for one by one, .NET Framework may take an empty one for one that
    # is not there; and $null alone would be an empty text to .NET, which .NET 9
    # keeps as an empty variable)
    $all = [Environment]::GetEnvironmentVariables()
    # (.Keys would be a variable of that name)
    foreach ($name in @($all.get_Keys())) {
        if ($name -notlike 'HDIR_FIELD_*') { continue }
        $typed[$name.Substring(11)] = [string]$all[$name]
        [Environment]::SetEnvironmentVariable($name, [NullString]::Value)
    }
    if ($null -eq $typed.URL) { Fail 'hdir 0.1.64 \uc774\uc0c1\uc774 \ud544\uc694\ud568' 'hdir 0.1.64 or later is needed' }
    $typed
}

# The request of the fields. An error ends the run: nothing is sent.
function Build-Typed($typed) {
    $r = @{ Error = ''; Method = 'GET'; Url = ([string]$typed.URL).Trim(); Body = ''; HasBody = $false; Follow = $false
        Added = ''; Headers = (New-Object Collections.Generic.List[string]) }
    $method = ([string]$typed.METHOD).Trim()
    if ($method.Length -gt 0) { $r.Method = $method.ToUpperInvariant() }
    if ($r.Method -cnotmatch '^[A-Z]{1,20}\z') { Fail '\uba54\uc11c\ub4dc: \uae00\uc790\ub9cc \ub428' 'method: letters only' }
    # (an address of this computer is seldom there with https)
    if ($r.Url.Length -eq 0) { Fail '\uc8fc\uc18c: \ube44\uc5b4 \uc788\uc74c' 'address: empty' }
    if ($r.Url -notmatch '^[A-Za-z][A-Za-z0-9+.-]*://') {
        # (http:/a.example would go to a host called http; host:8080 is one)
        if ($r.Url -match '^https?:|^[A-Za-z][A-Za-z0-9+.-]*:[^0-9/?#]') {
            Fail '\uc8fc\uc18c: http://\ub098 https:// \uc8fc\uc18c\uac00 \uc544\ub2d8' 'address: not an http:// or https:// address'
        }
        $scheme = 'https://'
        if ($r.Url -match '^(localhost|127\.\d{1,3}\.\d{1,3}\.\d{1,3}|\[::1\])(:\d*)?([/?#]|\z)') { $scheme = 'http://' }
        $r.Url = $scheme + $r.Url
    }
    $fault = Get-UrlFault $r.Url
    if ($fault -ne '') { Fail '\uc8fc\uc18c: ' 'address: ' $fault }
    $no = 0
    foreach ($line in ([string]$typed.HEADERS -split "`r?`n")) {
        $no++
        $line = Trim-Blank $line
        if ($line.Length -eq 0) { continue }
        if ($line -match $Token) { $fault = Add-Header $r $line } else { $fault = Get-NoHeader }
        if ($fault -ne '') { Fail "\ud5e4\ub354 ${no}\uc904: " "header line ${no}: " $fault }
    }
    # (blank lines at its end are not sent, as in a file)
    $lines = [string]$typed.BODY -split "`r?`n"
    $last = $lines.Count
    while ($last -gt 0 -and $lines[$last - 1] -match '^[ \t]*$') { $last-- }
    if ($last -gt 0) { $r.Body = $lines[0..($last - 1)] -join "`n" }
    $r.HasBody = $r.Body.Length -gt 0
    # (curl.exe reads its standard input as a text of Windows, which ends there)
    if ($r.Body.IndexOf([char]26) -ge 0) { Fail '\ubcf8\ubb38: Ctrl+Z \ubb38\uc790(0x1A)\ub294 \ubcf4\ub0bc \uc218 \uc5c6\uc74c' 'body: Ctrl+Z (0x1A) cannot be sent' }
    if ($r.Method -ceq 'HEAD' -and $r.HasBody) { Fail '\ubcf8\ubb38: ' 'body: ' (Get-HeadBody) }
    if ($r.Body -match '\A\s*[\[{]' -and @($r.Headers -match '^Content-Type[:;]').Count -eq 0) {
        $r.Added = 'Content-Type: application/json'
        $r.Headers.Add($r.Added)
    }
    $r.Follow = Test-Follow $r
    $r
}

# The hash of what the request sends: 8 hex digits of its SHA-256.
function Get-Hash($r) {
    $text = New-Object Text.StringBuilder
    $follow = 'stay'
    if ($r.Follow) { $follow = 'follow' }
    $null = $text.Append($r.Method + "`n" + $follow + "`n" + $r.Url + "`n")
    foreach ($h in $r.Headers) { $null = $text.Append($h + "`n") }
    $null = $text.Append("`n").Append($r.Body)
    $sha = [Security.Cryptography.SHA256]::Create()
    $sum = $sha.ComputeHash($Utf8.GetBytes($text.ToString()))
    $sha.Dispose()
    (@($sum[0..3] | ForEach-Object { $_.ToString('x2') }) -join '')
}

# What curl needs to send that method: data alone makes a POST.
function Get-How($r) {
    if ($r.Method -ceq 'HEAD') { return 'head' }
    if (($r.Method -ceq 'GET' -and -not $r.HasBody) -or ($r.Method -ceq 'POST' -and $r.HasBody)) { return 'none' }
    'x'
}

# curl.exe may read its arguments in the code page of the system: what is not
# ASCII in the address goes as %XX of UTF-8, as a browser sends it; and a " as
# %22, as no " of a file is to reach curl.exe among its arguments.
function ConvertTo-Ascii([string]$url) {
    $out = New-Object Text.StringBuilder
    foreach ($byte in $Utf8.GetBytes($url)) {
        if ($byte -lt 128 -and $byte -ne 34) { $null = $out.Append([char]$byte) } else { $null = $out.Append(('%{0:X2}' -f $byte)) }
    }
    $out.ToString()
}

# --- copy as curl.exe -------------------------------------------------------

# A text for PowerShell: single quotes, a quote in it doubled. hdir does not
# copy a text with control characters (a body of several lines): those are
# joined in as "`n" and the like.
$SingleQuote = '[''\u2018\u2019\u201a\u201b]'
function ConvertTo-PsWord([string]$word) {
    if ($word -notmatch '[\x00-\x1f\x7f]') { return "'" + ($word -replace $SingleQuote, '$0$0') + "'" }
    $parts = New-Object Collections.Generic.List[string]
    foreach ($piece in [regex]::Split($word, '([\x00-\x1f\x7f])')) {
        if ($piece -eq '') { continue }
        if ($piece.Length -eq 1 -and $piece -match '[\x00-\x1f\x7f]') {
            $code = [int][char]$piece
            if ($code -eq 10) { $parts.Add('"`n"') }
            elseif ($code -eq 13) { $parts.Add('"`r"') }
            elseif ($code -eq 9) { $parts.Add('"`t"') }
            else { $parts.Add("([string][char]$code)") }
        } else {
            $parts.Add("'" + ($piece -replace $SingleQuote, '$0$0') + "'")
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

# PowerShell passes its arguments to a program in more than one way (5.1 drops
# a " in one, or splits one there; 7.3 writes \" for it), and curl.exe may
# read them in the code page of the system. So nothing of the file goes to
# curl.exe as an argument but the address, in ASCII and without a ": the
# command writes the headers and the body into files of its own first, as
# UTF-8, and curl.exe reads those.
function Get-CopyCommand($r) {
    $files = @()
    $write = ''
    # (as s sends it)
    # (quoted: a , makes an array of a word in PowerShell)
    $words = @('-sS', '--globoff', '--proto', "'=http,https'", '--proto-redir', "'=http,https'", '--max-redirs', '5',
        '--connect-timeout', '10', '--max-time', '120')
    if ($r.Follow) { $words += '-L' }
    switch (Get-How $r) {
        'head' { $words += '-I' }
        'x' { $words += @('-X', $r.Method) }
    }
    if ($r.Headers.Count -gt 0) {
        $files += '$h'
        $write += '[IO.File]::WriteAllText($h, ' + (ConvertTo-PsWord (($r.Headers -join "`n") + "`n")) + ', $u); '
        $words += @('-H', '"@$h"')
    }
    if ($r.HasBody) {
        $files += '$d'
        $write += '[IO.File]::WriteAllText($d, ' + (ConvertTo-PsWord $r.Body) + ', $u); '
        $words += @('--data-binary', '"@$d"')
    }
    $words += ConvertTo-PsWord (ConvertTo-Ascii $r.Url)
    $curl = 'curl.exe ' + ($words -join ' ')
    if ($files.Count -eq 0) { return $curl }
    $make = (@($files | ForEach-Object { $_ + ' = [IO.Path]::GetTempFileName(); ' }) -join '')
    '& { $u = New-Object Text.UTF8Encoding $false; ' + $make + 'try { ' + $write + $curl +
    ' } finally { Remove-Item -LiteralPath ' + ($files -join ', ') + ' -ErrorAction SilentlyContinue } }'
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
                $script:FileLeft = 8388608
                $wrong = 0
                foreach ($b in $blocks) { if ((Build-Request $b $true).Error -ne '') { $wrong++ } }
                $count = Get-Many $blocks.Count '\uc694\uccad' 'request' 'requests'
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
        $note = $Dir + $Dot + (Get-Many $rows.Count '.http \ud30c\uc77c' '.http file' '.http files')
    } else {
        $note = (Word '\uc774 \ud3f4\ub354\uc5d0 .http \ud30c\uc77c\uc774 \uc5c6\uc74c' 'no .http file in this folder') + $Dot +
            (Word 'n \uc0c8 \uc694\uccad' 'n new request') + $Dot + (Word 'N \uc0c8 requests.http' 'N new requests.http')
    }
    Write-Json $rows.ToArray() $note
}

# The requests of the file of <at>: one row each, `<number>-<hash>`. hdir takes
# 1 MiB of a list: what does not fit is left out, a curl command first.
function Show-Requests {
    $path = Get-FilePath $At
    $name = [IO.Path]::GetFileName($path)
    $lines = Read-Lines $path
    if ($null -eq $lines) { Fail 'UTF-8 \ud30c\uc77c\uc774 \uc544\ub2d8: ' 'not a UTF-8 file: ' $name }
    $rows = New-Object Collections.Generic.List[object]
    $errors = New-Object Collections.Generic.List[string]
    $count = 0
    $nerr = 0
    $noCopy = 0
    $cut = $false
    $out = 0
    $script:FileLeft = 8388608
    foreach ($b in (Read-Blocks $lines)) {
        $count++
        $r = Build-Request $b $false
        $title = $b.Name
        if ($title -eq '') { $title = (Word '\uc694\uccad ' 'request ') + "$count" }
        $row = [ordered]@{ id = "$count" }
        if ($r.Error -ne '') {
            $row.cells = @((Get-Cut $title 300), $r.Method, (Get-Cut ((Word '\uc624\ub958: ' 'error: ') + $r.Error) 2000))
            $row.state = 'error'
            $nerr++
            $e = Get-Cut $r.Error 200
            if ($errors.Count -lt 3 -and -not $errors.Contains($e)) { $errors.Add($e) }
        } else {
            $row.id = "$count-" + (Get-Hash $r)
            $method = $r.Method
            if (-not $r.Follow -and $b.NoRedirect) { $method += ' (no-redirect)' }
            $row.cells = @((Get-Cut $title 300), $method, (Get-Cut $r.Url 2000))
            if (@('GET', 'HEAD', 'OPTIONS') -ccontains $r.Method) { $row.state = 'ok' } else { $row.state = 'warn' }
        }
        $row.path = $path
        # (no curl command larger than 16 KB, nor one that would not fit: hdir
        # takes 1 MiB of a list; the row says so)
        $copy = $null
        $copySize = 0
        if ($r.Error -eq '') {
            $copy = Get-CopyCommand $r
            $copySize = $Utf8.GetByteCount((ConvertTo-Json -Compress -InputObject $copy)) + 8
            if ($copy.Length -gt 16384 -or $out + $copySize + 3000 -gt 1000000) {
                $copy = $null
                $noCopy++
                $row.cells[1] += ' ' + [char]0x00B7 + ' ' + (Word '\ub108\ubb34 \ucee4\uc11c \ubcf5\uc0ac \uc548 \ud568' 'too large to copy')
            }
        }
        $size = $Utf8.GetByteCount((ConvertTo-Json -Compress -InputObject $row)) + 1
        if ($out + $size -gt 1000000) {
            $cut = $true
            $count--
            break
        }
        if ($null -ne $copy) {
            $row.copy = $copy
            $size += $copySize
        }
        $out += $size
        $rows.Add($row)
    }
    $note = $name + $Dot + (Get-Many $count '\uc694\uccad' 'request' 'requests')
    if ($More) { $note += $Dot + (Word "\uc55e\uc758 $MaxRequests\uac1c\ub9cc" "the first $MaxRequests only") }
    if ($cut) { $note += $Dot + (Word "\ubaa9\ub85d\uc774 \ub108\ubb34 \ucee4\uc11c \uc55e\uc758 $count\uac1c\ub9cc" "too large a list: the first $count only") }
    if ($noCopy -gt 0) {
        $note += $Dot + (Word "\ub108\ubb34 \ucee4\uc11c \ubcf5\uc0ac \uc548 \ud568: \uc694\uccad $noCopy\uac1c" ('too large to copy: ' + (Get-Many $noCopy '' 'request' 'requests')))
    }
    if ($GlobalError -ne '') { $note += $Dot + (Get-Cut $GlobalError 200) }
    if ($nerr -gt 0) {
        $label = 'errors '
        if ($nerr -eq 1) { $label = 'error ' }
        $note += $Dot + (Word '\uc624\ub958 ' $label) + "${nerr}: " + ($errors -join '; ')
        if ($nerr -gt $errors.Count) { $note += ' ' + [char]0x2026 }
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

# Runs curl.exe, with $config on its standard input if there is one; what -w
# writes comes back. It says on stderr why it failed.
# The file it writes the body to is watched: past $limit bytes curl.exe is
# stopped (it stops by itself at --max-filesize when the answer says its size).
function Invoke-Curl([string[]]$words, [string]$file, [long]$limit, [string]$config) {
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $Curl
    $start.Arguments = (@($words) | ForEach-Object { Quoted $_ }) -join ' '
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.StandardOutputEncoding = $Utf8
    if ($config -ne '') {
        $start.RedirectStandardInput = $true
        # (in a console of code page 65001, .NET Framework writes a byte order
        # mark there by itself, which curl.exe takes for a part of the first
        # name. This is the same code page without one: the console stays as it
        # is.)
        if ([Console]::InputEncoding.CodePage -eq 65001 -and [Console]::InputEncoding.GetPreamble().Length -gt 0) {
            try { [Console]::InputEncoding = $Utf8 } catch { }
        }
    }
    $run = [Diagnostics.Process]::Start($start)
    $text = $run.StandardOutput.ReadToEndAsync()
    if ($config -ne '') {
        # (the bytes themselves: the writer has the encoding of the console. A
        # curl.exe that ended has closed its end, and says why)
        $bytes = $Utf8.GetBytes($config)
        try {
            $run.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
            $run.StandardInput.BaseStream.Close()
        } catch [IO.IOException] { }
    }
    $over = $false
    while (-not $run.WaitForExit(50)) {
        if ([IO.File]::Exists($file) -and (New-Object IO.FileInfo $file).Length -gt $limit) {
            $over = $true
            try { $run.Kill() } catch { }
            $null = $run.WaitForExit(5000)
            break
        }
    }
    $run.WaitForExit()
    if (-not $over -and [IO.File]::Exists($file) -and (New-Object IO.FileInfo $file).Length -gt $limit) { $over = $true }
    @{ Code = $run.ExitCode; Out = $text.Result.Trim(); Over = $over }
}

# A text in the quotes of a config of curl.
function ConvertTo-Quoted([string]$text) {
    '"' + ($text -replace '[\\"]', '\$0').Replace("`r", '\r').Replace("`n", '\n') + '"'
}

# Sends the request. The headers go in a file too: curl.exe might read them in
# the code page of the system. (A text after -d or --data-raw that begins with
# @ would name a file: the body goes as one.)
# What was typed into the form goes into no file: hdir ends this script hard
# when its window is closed, and a file with a token would stay. curl.exe gets
# all of it as a config on its standard input.
# Only GET and HEAD go where an answer sends them: a body or a method going to
# another place than the row shows is not done.
function Send-Request($r, [int]$max, [long]$limit, [string]$outFile, [string[]]$more) {
    $words = @('-q', '-sS', '--globoff', '--proto', '=http,https', '--connect-timeout', '10',
        '--max-time', "$max", '--max-filesize', "$limit") + $more
    if ($r.Follow) { $words += @('-L', '--max-redirs', '5', '--proto-redir', '=http,https') }
    switch (Get-How $r) {
        'head' { $words += '-I' }
        'x' { $words += @('-X', $r.Method) }
    }
    $address = 'url = ' + (ConvertTo-Quoted (ConvertTo-Ascii $r.Url)) + "`n"
    if ($Verb -ceq 'ask') {
        $config = ''
        foreach ($line in $r.Headers) { $config += 'header = ' + (ConvertTo-Quoted $line) + "`n" }
        # (data-raw: a text that begins with @ names no file)
        if ($r.HasBody) { $config += 'data-raw = ' + (ConvertTo-Quoted $r.Body) + "`n" }
        # (the address last: curl.exe takes a config that was cut short, when this
        # script ends in the middle, and has nowhere to send it then)
        $config += $address
        $words += @('-o', $outFile, '-K', '-')
        $res = Invoke-Curl $words $outFile $limit $config
    } else {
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
        # (the address from a config file too)
        $file = Join-Path $Tmp 'config'
        [IO.File]::WriteAllText($file, $address, $Utf8)
        $words += @('-o', $outFile, '-K', $file)
        $res = Invoke-Curl $words $outFile $limit ''
    }
    if ($res.Code -eq 63 -or $res.Over) {
        if ([IO.File]::Exists($outFile)) { [IO.File]::Delete($outFile) }
        $mib = [string]($limit / 1048576)
        Fail "\uc751\ub2f5\uc774 $mib MiB\ubcf4\ub2e4 \ud07c: \ubc1b\uc9c0 \uc54a\uc74c" "the answer is larger than $mib MiB: not taken"
    }
    $res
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
    if ($r.Added) { Write-Text "> $($r.Added)`n" }
    $body = Join-Path $Tmp 'answer'
    $res = Send-Request $r 28 10485760 $body @('-D', (Join-Path $Tmp 'head'),
        '-w', '%{http_code} %{time_total} %{size_download}')
    if ($res.Code -ne 0) { exit $res.Code }
    $head = Read-Head
    Write-Text $head
    if ($all -and (Get-How $r) -ne 'head' -and [IO.File]::Exists($body) -and (New-Object IO.FileInfo $body).Length -gt 0) {
        $type = (Get-LastHeader $head 'Content-Type').ToLowerInvariant()
        if ($type -match '^(image|audio|video|font)/|^application/(octet-stream|pdf|zip|gzip|x-tar|x-7z)') {
            # (a typed request has no row to press c on)
            if ($Verb -ceq 'ask') { $what = Word '(\ubc14\uc774\ub108\ub9ac \ubcf8\ubb38: \ubcf4\uc774\uc9c0 \uc54a\uc74c)' '(a binary body: not shown)' }
            else { $what = Word '(\ubc14\uc774\ub108\ub9ac \ubcf8\ubb38: c\ub85c \ub0b4\ub824\ubc1b\uae30)' '(a binary body: c downloads it)' }
            Write-Text ($what + "`n")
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
    if (-not $r.Follow -and $res.Out -match '^3\d\d ') {
        $to = Get-LastHeader $head 'Location'
        Write-Text ((Word '(\uc62e\uaca8 \uac00\ub77c\ub294 \ub2f5\uc744 \ub530\ub974\uc9c0 \uc54a\uc74c: ' '(the redirect is not followed: ') + $to + ")`n")
        if ($Verb -ceq 'ask') { $why = Word '(\ud5e4\ub354\u00b7\ubcf8\ubb38 \uc5c6\ub294 GET\u00b7HEAD\ub9cc \ub530\ub984)' '(only a GET or HEAD without headers or a body follows one)' }
        else { $why = Word '(\ud5e4\ub354\u00b7\ubcf8\ubb38 \uc5c6\ub294 GET\u00b7HEAD\ub9cc, # @no-redirect\uac00 \uc5c6\uc744 \ub54c \ub530\ub984)' '(only a GET or HEAD without headers or a body follows one, without # @no-redirect)' }
        Write-Text ($why + "`n")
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
# `-` (an option) or `.` (hidden). The names Windows acts on by themselves (a
# shortcut, a folder's settings) are not given: `<name>.download`.
function Get-CleanName([string]$name) {
    $name = $name -replace '[\x00-\x1f\x7f]', ''
    $name = $name.Substring([Math]::Max($name.LastIndexOf([char]'/'), $name.LastIndexOf([char]'\')) + 1)
    $name = ($name -replace '[:*?"<>|]', '_').TrimEnd([char[]]@([char]32, [char]46))
    if ($name -match '^[-.]' -or $name -match '^(con|prn|aux|nul|com[0-9\u00b9\u00b2\u00b3]|lpt[0-9\u00b9\u00b2\u00b3])(\.|\z)') {
        $name = '_' + $name
    }
    if ($name -eq '' -or $name.Length -gt 200) { return 'download' }
    if ($name -match '(?i)^desktop\.ini\z|\.(lnk|url|scf|library-ms|appref-ms)\z') { $name += '.download' }
    # (a download is not to become a request file of the folder)
    if ($name -match '(?i)\.(http|rest)\z') { $name += '.txt' }
    $name
}

function Save-Answer($r) {
    if ((Get-How $r) -eq 'head') { Fail 'HEAD \uc694\uccad\uc5d0\ub294 \ub0b4\ub824\ubc1b\uc744 \ubcf8\ubb38\uc774 \uc5c6\uc74c' 'a HEAD request has no body to download' }
    # (curl.exe might not take every name of a folder: the file is copied there
    # after)
    $part = Join-Path $Tmp 'download'
    $res = Send-Request $r 120 2147483648 $part @('--fail', '-D', (Join-Path $Tmp 'head'),
        '-w', '%{http_code} %{url_effective}')
    $fields = @($res.Out -split ' ', 2)
    if ($res.Code -eq 22) {
        Fail '\uc11c\ubc84\uac00 \uc624\ub958\ub85c \ub2f5\ud568: \uc800\uc7a5\ud558\uc9c0 \uc54a\uc74c, HTTP ' 'the server answered with an error: not saved, HTTP ' $fields[0]
    }
    if ($res.Code -ne 0) { exit $res.Code }
    if ($fields[0] -match '^3\d\d\z') {
        Fail '\uc62e\uaca8 \uac00\ub77c\ub294 \ub2f5: \ub530\ub974\uc9c0 \uc54a\uc544 \uc800\uc7a5\ud558\uc9c0 \uc54a\uc74c, HTTP ' 'a redirect: not followed, not saved, HTTP ' $fields[0]
    }
    # (curl.exe makes no file for an empty body)
    if (-not [IO.File]::Exists($part)) { [IO.File]::WriteAllBytes($part, [byte[]]@()) }
    $url = $r.Url
    if ($fields.Count -gt 1) { $url = $fields[1] }
    $name = Get-CleanName (Get-GivenName (Read-Head) $url)
    $to = [IO.Path]::Combine($Dir, $name)
    if (Test-There $to) { Fail '\ud328\ub110\uc758 \ud3f4\ub354\uc5d0 \uc774\ubbf8 \uc788\uc74c: ' "already in the panel's folder: " $name }
    # (a copy takes the permissions of the folder; one stopped half way is left
    # under a name of its own, which a later download clears away. A move does
    # not write over a file.)
    $copy = [IO.Path]::Combine($Dir, '.hdir-curl.' + [guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::Copy($part, $copy, $false)
        # ("downloaded from the Internet", as a browser marks it)
        try {
            Set-Content -LiteralPath $copy -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3" -ErrorAction Stop
        } catch { }
        try {
            [IO.File]::Move($copy, $to)
        } catch [IO.IOException] {
            if (Test-There $to) { Fail '\ud328\ub110\uc758 \ud3f4\ub354\uc5d0 \uc774\ubbf8 \uc788\uc74c: ' "already in the panel's folder: " $name }
            throw
        }
    } finally {
        if ([IO.File]::Exists($copy)) { [IO.File]::Delete($copy) }
    }
    Write-Text ((Word '\uc800\uc7a5\ud568: ' 'saved: ') + $name + "`n")
}

# What a download or a run stopped hard left: older than an hour, this user's
# (owned by the user, or by what the user's programs make things owned by: the
# Administrators when it runs as one).
function Clear-Stale([string]$dir, [string]$pattern, [bool]$folders) {
    $me = [Security.Principal.WindowsIdentity]::GetCurrent()
    $mine = @($me.User, $me.Owner)
    $old = [DateTime]::UtcNow.AddHours(-1)
    try {
        if ($folders) { $found = @([IO.Directory]::GetDirectories($dir, $pattern)) } else { $found = @([IO.Directory]::GetFiles($dir, $pattern)) }
    } catch { return }
    foreach ($path in $found) {
        try {
            $info = Get-Item -LiteralPath $path -Force
            if ($info.LastWriteTimeUtc -gt $old -or ($info.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
            $owner = (Get-Acl -LiteralPath $path).GetOwner([Security.Principal.SecurityIdentifier])
            if ($mine -notcontains $owner) { continue }
            # (Directory.Delete takes a link inside away, not what it leads to)
            if ($folders) { [IO.Directory]::Delete($path, $true) } else { [IO.File]::Delete($path) }
        } catch { }
    }
}

# --- editing ----------------------------------------------------------------

# In $env:VISUAL or $env:EDITOR if set (a program and its options, split at
# spaces, as in "code -w"; or the whole, if that is a file, as in C:\Program
# Files\...), else Notepad. Not a .cmd or .bat: cmd.exe would read the name of
# the file as its own words.
function Edit-File([string]$path) {
    $editor = $env:VISUAL
    if (-not $editor) { $editor = $env:EDITOR }
    if (-not $editor) { $editor = 'notepad.exe' }
    $editor = $editor.Trim()
    if ([IO.File]::Exists($editor)) {
        $program = $editor
        $rest = @($path)
    } else {
        $words = @($editor -split '\s+')
        $program = $words[0]
        $rest = @($words | Select-Object -Skip 1) + @($path)
    }
    $found = @(Get-Command $program -CommandType Application -ErrorAction SilentlyContinue | ForEach-Object { $_.Path })
    if ($found.Count -gt 0) { $program = $found[0] }
    if ($program -match '(?i)\.(cmd|bat)\z') {
        Fail '.cmd\ub098 .bat \ud3b8\uc9d1\uae30\ub294 \uc4f0\uc9c0 \uc54a\uc74c (.exe\ub97c VISUAL\uc774\ub098 EDITOR\ub85c): ' 'a .cmd or .bat editor is not used (set VISUAL or EDITOR to the .exe): ' $program
    }
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $program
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
$Counts = @{ list = 4; new = 3; ask = 3; send = 5; head = 5; get = 5; edit = 5 }
if (@('list', 'new', 'ask', 'send', 'head', 'get', 'edit') -cnotcontains $Verb) { Fail 'unknown verb' 'unknown verb' }
# (PowerShell makes two arguments of one like `-a:b`)
if ($Given.Count -ne $Counts[$Verb] -or [string]$Given[1] -cne '--') { Fail '\uc778\uc790\uac00 \ub9de\uc9c0 \uc54a\uc74c' 'wrong arguments' }
$Dir = [string]$Given[2]
$At = [string]$Given[3]
$Id = [string]$Given[4]
# (and before .NET Framework, which takes them for an error)
if ($Dir -match '[\t\n]') { Fail '\ud0ed\uc774\ub098 \uc904\ubc14\uafc8\uc774 \ub4e0 \ud3f4\ub354 \uc774\ub984\uc740 \uc4f0\uc9c0 \uc54a\uc74c' 'a folder name with a tab or a newline is not used' }
if (-not [IO.Path]::IsPathRooted($Dir) -or $Dir -match '^\\\\\?\\') { Fail '\ud328\ub110\uc758 \ud3f4\ub354\ub97c \ubaa8\ub984' "the panel's folder is not known" }
if (-not [IO.Directory]::Exists($Dir)) { Fail '\ud3f4\ub354\uac00 \uc544\ub2d8: ' 'not a folder: ' $Dir }
Clear-Stale ([IO.Path]::GetTempPath()) 'hdir-curl.*' $true

switch ($Verb) {
    'list' { if ($At -eq '') { Show-Files } else { Show-Requests } }
    'new' { New-File }
    'edit' {
        # (goes to no line)
        if ($At -eq '') { Edit-File (Get-FilePath $Id) } else { Edit-File (Get-FilePath $At) }
    }
    default {
        if ($Verb -ceq 'ask') {
            $typed = Read-Fields
        } else {
            if ($At -eq '') { Fail '\ud30c\uc77c \uc548\uc5d0\uc11c\ub9cc \ub428: Enter\ub85c \ub4e4\uc5b4\uac00\uae30' 'only inside a file: Enter goes into it' }
            if ($Id -cnotmatch '^([1-9][0-9]{0,5})(-([0-9a-f]{8}))?\z') { Fail '\uc694\uccad \ubc88\ud638\uac00 \uc544\ub2d8' 'not the number of a request' }
            $number = [int]$Matches[1]
            $want = [string]$Matches[3]
        }
        if ($env:HDIR_OFFLINE -eq '1') { Fail '\uc624\ud504\ub77c\uc778 \ubaa8\ub4dc\ub77c \ubcf4\ub0b4\uc9c0 \uc54a\uc74c' 'offline mode: nothing is sent' }
        $Curl = @(Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue |
                ForEach-Object { $_.Path })[0]
        if (-not $Curl) { Fail 'curl.exe\uac00 \uc5c6\uc74c' 'there is no curl.exe' }
        # (7.55 reads headers from a file, -H @file)
        $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($Curl).ProductVersion
        if ($version -match '^(\d+)\.(\d+)' -and ([int]$Matches[1] -lt 7 -or ([int]$Matches[1] -eq 7 -and [int]$Matches[2] -lt 55))) {
            Fail 'curl 7.55 \uc774\uc0c1\uc774 \ud544\uc694\ud568, \uc9c0\uae08: ' 'curl 7.55 or later is needed, this one: ' $version
        }
        $Jq = @(Get-Command jq.exe -CommandType Application -ErrorAction SilentlyContinue |
                ForEach-Object { $_.Path })[0]
        if ($Verb -ceq 'ask') {
            $r = Build-Typed $typed
        } else {
            $script:FileLeft = 1048576
            $b = Get-Block (Get-FilePath $At) $number
            if ($null -eq $b) {
                Fail '\ud30c\uc77c\uc774 \ubc14\ub00c\uc5c8\uc74c: r\ub85c \ub2e4\uc2dc \uc77d\uae30' 'the file changed: r reads it again'
            }
            $r = Build-Request $b $false
            if ($r.Error -ne '') { Fail '' '' $r.Error }
            # (what is sent is what the row showed, or nothing)
            if ((Get-Hash $r) -cne $want) { Fail '\ud30c\uc77c\uc774 \ubc14\ub00c\uc5c8\uc74c: r\ub85c \ub2e4\uc2dc \uc77d\uae30' 'the file changed: r reads it again' }
        }
        $Tmp = Join-Path ([IO.Path]::GetTempPath()) ('hdir-curl.' + [guid]::NewGuid().ToString('N'))
        $null = [IO.Directory]::CreateDirectory($Tmp)
        try {
            switch ($Verb) {
                'send' { Show-Answer $r $true }
                'ask' { Show-Answer $r $true }
                'head' { Show-Answer $r $false }
                'get' {
                    Clear-Stale $Dir '.hdir-curl.*' $false
                    Save-Answer $r
                }
            }
        } finally {
            Remove-Item -LiteralPath $Tmp -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
