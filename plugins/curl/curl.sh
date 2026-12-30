#!/bin/sh
# curl.sh list -- <dir> <at>
#         send|head|get|edit -- <dir> <at> <id>
#         new -- <dir>
#         ask -- <dir>
#
# ask sends the request that was filled in in hdir's form (hdir 0.1.64), which
# comes in the environment: HDIR_FIELD_METHOD, _URL, _HEADERS, _BODY. What is
# in there is text and nothing more: no variables, no other files.
#
# The HTTP requests of the .http and .rest files in the panel's folder <dir>,
# in the form of REST Client and IntelliJ. <at> is where the window is: nothing
# (the files of <dir>) or `<file>/` (the requests in it). <id> is a row there:
# `<file>/`, or `<number>-<hash>` of a request, the hash being that of what it
# sends; a request sends only while the file still makes the same one.
#
# The files may have come with a repository someone else wrote: what is in them
# is only ever words here, never code or options. curl gets each header as one
# header line of a file, the body from a file and the address on its standard
# input; only http:// and https:// are sent, and only after hdir has asked or
# from its form. What was typed into that form is in no file: all of it goes
# to curl on its standard input. Nothing of the request comes from the
# environment but those fields, and nothing from other files or from scripts.
set -u
set -f
PATH=$PATH:/opt/homebrew/bin:/usr/local/bin
MAX_SIZE=1048576 # of a file
MAX_REQUESTS=1000 # of a file
say() { # <Korean> <English>
  case ${HDIR_LANG:-en} in ko) printf '%s\n' "$1" ;; *) printf '%s\n' "$2" ;; esac
}
die() {
  say "$@" >&2
  exit 2
}

# --- the files --------------------------------------------------------------

# <id> or <at> of a file, `<name>/`: its path. One name in <dir>, ending in .http
# or .rest, a plain file and no link.
file_of() {
  name=${1%/}
  [ "$name/" = "$1" ] || die '파일이 아님' 'not a file'
  case $name in
    '' | */* | -* | . | ..) die "쓸 수 없는 이름: $name" "not a name to use: $name" ;;
    *.[hH][tT][tT][pP] | *.[rR][eE][sS][tT]) ;;
    *) die ".http나 .rest 파일이 아님: $name" "not a .http or .rest file: $name" ;;
  esac
  path=${dir%/}/$name
  if [ -L "$path" ] || [ ! -f "$path" ]; then
    die "링크나 파일이 아닌 것은 열지 않음: $name" "a link or what is not a file is not opened: $name"
  fi
  [ "$(wc -c <"$path" | tr -d ' ')" -le "$MAX_SIZE" ] ||
    die "1 MiB보다 커서 열지 않음: $name" "larger than 1 MiB, not opened: $name"
  printf '%s' "$path"
}

# <file>: hdir reads the list as UTF-8 and would take none of it. No NUL
# either: UTF-16 without a byte order mark is UTF-8 by the bytes, and is no
# more read here than by curl.ps1.
utf8() {
  [ "$(LC_ALL=C tr -dc '\000' <"$1" | wc -c | tr -d ' ')" = 0 ] || return 1
  ! command -v iconv >/dev/null || iconv -f UTF-8 -t UTF-8 <"$1" >/dev/null 2>&1
}

sample() {
  case ${HDIR_LANG:-en} in
    ko) cat <<'EOF'
# HTTP 요청 파일: REST Client(VS Code)와 IntelliJ의 .http 형식
#
#   ### 이름        요청의 시작. 뒤의 글이 이름
#   메서드 주소     그다음 첫 줄. 메서드를 빼면 GET
#   이름: 값        헤더. 빈 줄 다음부터 다음 ### 앞까지가 본문
#   @이름 = 값      변수. {{이름}}으로 쓴다. 이 파일의 변수만 (환경 변수, 스크립트 없음)
#   # 또는 //       주석 (본문 밖에서만)
#
# 토큰을 적으면 이 파일에 비밀이 생깁니다. 그래서 나만 읽고 쓸 수 있게(600)
# 만들었습니다. 저장소에 올리지 마세요.

@host = https://example.com
@token = change-me

### 첫 화면
GET {{host}}/
Accept: text/html

### 만들기
POST {{host}}/items
Authorization: Bearer {{token}}
Content-Type: application/json

{"name": "x"}
EOF
      ;;
    *) cat <<'EOF'
# HTTP requests in the .http form of REST Client (VS Code) and IntelliJ.
#
#   ### name        a request begins; the text after it is its name
#   METHOD address  the first line after that; without a method it is GET
#   Name: value     a header; after a blank line comes the body, up to the next ###
#   @name = value   a variable, used as {{name}}; of this file only (no
#                   environment variables, no scripts)
#   # or //         a comment (outside a body)
#
# With a token in it this file holds a secret: it was made for you alone to
# read and write (600). Do not commit it.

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
EOF
      ;;
  esac
}


# What the awk programs below share. LC_ALL=C: bytes pass through as they are.
# Long texts are made with split and join, never a character or a piece at a
# time onto a growing one: that takes time as the square of the length. So do
# gsub and a split by a regular expression in the awk of macOS; a split by one
# character does not.
LIB='
function msg(k, e) { return ko ? k : e }
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
# a[1..n] as one text
function join(a, n,   step, i) {
  for (step = 1; step < n; step *= 2)
    for (i = 1; i + step <= n; i += 2 * step) { a[i] = a[i] a[i + step]; delete a[i + step] }
  return n > 0 ? a[1] : ""
}
# Every c (one character, not a space) in s as r. (The awk of macOS splits by
# a newline too, whatever the character: so by lines first.)
function rep(s, c, r,   m, p, i) {
  if (!index(s, c)) return s
  if (c != "\n" && index(s, "\n")) {
    m = split(s, p, "\n")
    for (i = 1; i <= m; i++) p[i] = rep(p[i], c, r) (i < m ? "\n" : "")
    return join(p, m)
  }
  m = split(s, p, c)
  for (i = 1; i < m; i++) p[i] = p[i] r
  return join(p, m)
}
function js(s,   c) {
  if (s !~ JSRE) return s
  s = rep(rep(s, BS, BS BS), "\"", BS "\"")
  if (s ~ JCTL) for (c in jesc) s = rep(s, c, jesc[c])
  return s
}
# At most n bytes, and no part of a character at the end.
function cut(s, n) {
  if (length(s) <= n) return s
  s = substr(s, 1, n - 3)
  sub(HIGH, "", s)
  return s "..."
}
function size(n) {
  n += 0
  if (n < 1024) return n (ko ? " 바이트" : n == 1 ? " byte" : " bytes")
  if (n < 1048576) return sprintf("%.1f KiB", n / 1024)
  return sprintf("%.1f MiB", n / 1048576)
}
# Why u is not an address to send to; "" if it is one.
function url_wrong(u,   auth) {
  if (u ~ CTL || u ~ /[ \t]/) return msg("주소에 빈칸이나 제어 문자가 있음", "a space or a control character in the address")
  if (tolower(u) !~ /^https?:\/\/[^\/?#]/) return msg("http:// 나 https:// 주소가 아님", "not an http:// or https:// address")
  auth = substr(u, index(u, "://") + 3)
  sub(/[\/?#].*/, "", auth)
  # (user@host: the row would show one host and the request go to another)
  if (index(auth, "@") || index(auth, BS)) return msg("주소에 @(사용자 정보)나 \\가 있음", "an @ (user information) or a \\ in the address")
  return ""
}
# The header in line as curl takes it.
function put_headers(d,   i, f) {
  for (i = 1; i <= NH; i++) { f = d (H[i] ~ /^#/ ? "/hashes" : "/headers"); print H[i] > f }
  close(d "/headers"); close(d "/hashes")
}
function header(line,   k, v) {
  k = trim(substr(line, 1, index(line, ":") - 1))
  v = trim(substr(line, index(line, ":") + 1))
  # (curl takes "Name:" for "leave that header out", "Name;" for an empty one)
  return v == "" ? k ";" : k ": " v
}
# What curl needs to send that method: data alone makes a POST.
function how(m, hasbody) {
  if (m == "HEAD") return "head"
  if ((m == "GET" && !hasbody) || (m == "POST" && hasbody)) return "none"
  return "x"
}
function many(n, ko_word, one, more) { return ko ? ko_word " " n "개" : n " " (n == 1 ? one : more) }
BEGIN {
  Q = sprintf("%c", 39); BS = sprintf("%c", 92)
  ko = ENVIRON["HDIR_LANG"] == "ko"
  for (i = 1; i < 32; i++) jesc[sprintf("%c", i)] = sprintf("%cu%04x", 92, i)
  jesc[sprintf("%c", 127)] = BS "u007f"
  JSRE = "[" sprintf("%c-%c%c", 1, 31, 127) "\"" BS BS "]"
  JCTL = "[" sprintf("%c-%c%c", 1, 31, 127) "]"
  HIGH = "[" sprintf("%c-%c", 128, 255) "]+$"
  # (a tab may be in a header or a body; nothing else below a space)
  CTL = "[" sprintf("%c-%c%c-%c%c", 1, 8, 10, 31, 127) "]"
  TOKEN = "^[-!#$%&" Q "*+.^_`|~0-9A-Za-z]+[ \t]*:"
}
'

# A .http file in requests:
#   list         the rows in JSON, for hdir
#   count        "<requests> <of them wrong>" (their bodies are not made)
#   pick <n>     request n into files in $tmp: method, url, how (none, head or
#                x: whether curl needs -I or -X), follow (yes or no: redirects),
#                headers (one a line), body, and canon: all of it, for the hash
#   line <n>     the line it begins at
# A request that is wrong is a row with its reason; picking it fails.
PARSE='
function start(b) {
  n = b; name[n] = ""; at[n] = NR; nh[n] = 0; nb[n] = 0; err[n] = ""; qs[n] = ""
  noredir[n] = pend; pend = 0; st = "head"
}
function bad(l, why) {
  if (st == "out" || n == 0) { if (gerr == "") gerr = msg("줄 ", "line ") l ": " why }
  else if (err[n] == "") err[n] = msg("줄 ", "line ") l ": " why
}
function fail(l, why) { if (E == "") E = msg("줄 ", "line ") l ": " why; return 0 }
function toobig() { return msg("변수를 펼친 글이 너무 큼 (요청 하나에 1 MiB, 파일 전체에 8 MiB까지)", "the variables make too much text (1 MiB a request, 8 MiB a file at most)") }
# {{name}} by the variables of the file; a value may use others. A file may be
# written to make that go on without end or to make a great deal of text: XB
# is what is left of the 1 MiB of the request, or of the 8 MiB of the file when
# that is less (a list makes every request of it); XN counts uses of a variable.
function expand(s, depth,   np, p, i, j, k, r, piece, m, total) {
  if (depth == 0) XE = ""
  if (index(s, "{{") == 0) {
    if (length(s) > XB) { XE = toobig(); return "" }
    return s
  }
  # (by "{": two of them make an empty part, and the name is in the next)
  np = split(s, p, "{")
  m = 0; piece[++m] = p[1]; total = length(p[1])
  for (i = 2; i <= np; i++) {
    if (p[i] != "" || i == np || !(j = index(p[i + 1], "}}"))) {
      piece[++m] = "{" p[i]; total += length(p[i]) + 1
      continue
    }
    i++
    k = trim(substr(p[i], 1, j - 1))
    if (!(k in vars)) {
      XE = msg("정의되지 않은 변수 {{", "undefined variable {{") cut(k, 100) "}}"
      return ""
    }
    if (depth >= 10) {
      XE = msg("변수가 서로를 부름: {{", "variables that use each other: {{") cut(k, 100) "}}"
      return ""
    }
    if (++XN > 10000) { XE = toobig(); return "" }
    r = expand(vars[k], depth + 1)
    if (XE != "") return ""
    piece[++m] = r
    piece[++m] = substr(p[i], j + 2)
    total += length(r) + length(p[i]) - j - 1
    if (total > XB) { XE = toobig(); return "" }
  }
  if (total > XB) { XE = toobig(); return "" }
  return join(piece, m)
}
# what one part of the request leaves
function spend(t, l) {
  XB -= length(t) + 1
  if (XB < 0) return fail(l, toobig())
  return 1
}
function build(b, head_only,   w, nw, raw, i, line, v, last, part) {
  E = err[b]; M = ""; U = ""; NH = 0; BODY = ""; HASBODY = 0
  XB = 1048576
  # (one budget for all the requests of a list, FB being what they took)
  if (mode != "pick" && 8388608 - FB < XB) XB = 8388608 - FB
  XB0 = XB; XN = 0
  FOLLOW = 0
  if (E != "") return 0
  nw = split(rl[b], w, /[ \t]+/)
  if (nw > 1 && w[nw] ~ /^HTTP\/[0-9.]+$/) nw--
  if (nw == 1) { M = "GET"; raw = w[1] }
  else if (nw == 2 && w[1] ~ /^[A-Za-z]+$/ && length(w[1]) <= 20) { M = toupper(w[1]); raw = w[2] }
  else return fail(rln[b], msg("첫 줄은 \"메서드 주소\"", "the first line is \"METHOD address\""))
  raw = raw qs[b]
  U = expand(raw)
  if (XE != "") { U = raw; return fail(rln[b], XE) }
  if (!spend(U, rln[b])) return 0
  if ((v = url_wrong(U)) != "") return fail(rln[b], v)
  for (i = 1; i <= nh[b]; i++) {
    line = hd[b, i]
    if (line !~ TOKEN) return fail(hdl[b, i], msg("헤더가 아님 (이름: 값)", "not a header (Name: value)"))
    line = expand(line)
    if (XE != "") return fail(hdl[b, i], XE)
    if (!spend(line, hdl[b, i])) return 0
    if (line ~ CTL) return fail(hdl[b, i], msg("헤더에 제어 문자가 있음", "a control character in a header"))
    H[++NH] = header(line)
  }
  last = nb[b]
  while (last > 0 && body[b, last] ~ /^[ \t]*$/) last--
  HASBODY = last > 0
  if (M == "HEAD" && HASBODY) return fail(rln[b], msg("HEAD에는 본문이 없음", "HEAD has no body"))
  # (where an answer sends it, only what carries nothing of its own: a token in
  # a header or a body is not to go to another place than the row shows)
  FOLLOW = (M == "GET" || M == "HEAD") && !noredir[b] && NH == 0 && !HASBODY
  if (head_only) return E == ""
  for (i = 1; i <= last; i++) {
    # (the body from a file and the scripts that read the answer)
    # (also <./file and <C:\file; but not </tag>, which ends with >)
    if (body[b, i] ~ /^<@?[ \t]+[^ \t]/ || body[b, i] ~ /^<@?(\.\.?[\/\\]|~[\/]|\\|[A-Za-z]:[\/\\])/ || (body[b, i] ~ /^<@?\// && index(body[b, i], ">") == 0))
      return fail(bdl[b, i], msg("파일에서 본문 읽기(< 파일)는 하지 않음", "a body from a file (< file) is not read"))
    if (body[b, i] ~ /^>>?!?[ \t]/)
      return fail(bdl[b, i], msg("응답 처리(> …)는 하지 않음", "handling the answer (> ...) is not done"))
    v = expand(body[b, i])
    if (XE != "") return fail(bdl[b, i], XE)
    if (!spend(v, bdl[b, i])) return 0
    part[i] = (i > 1 ? "\n" : "") v
  }
  BODY = join(part, last)
  return E == ""
}
function canon(   c, i) {
  c[1] = M "\n" (FOLLOW ? "follow" : "stay") "\n" U "\n"
  for (i = 1; i <= NH; i++) c[i + 1] = H[i] "\n"
  c[NH + 2] = "\n" BODY
  return join(c, NH + 2)
}
# One word for sh and for fish alike: in single quotes, but a quote and a
# backslash each outside them, after a backslash (fish would read a backslash
# inside them as one that escapes).
function sq(s,   np, p, i) {
  np = split(s, p, BS)
  for (i = 1; i <= np; i++) {
    p[i] = rep(p[i], Q, Q BS Q Q)
    if (i < np) p[i] = p[i] Q BS BS Q
  }
  return Q join(p, np) Q
}
# hdir does not copy a text with control characters (a body of several lines):
# those are written for printf %b.
function word(s,   c) {
  if (s !~ ANYCTL) return sq(s)
  s = rep(s, BS, BS BS)
  for (c in pesc) s = rep(s, c, pesc[c])
  return "\"$(printf %b " sq(s) ")\""
}
function command(   c, i, h) {
  # (as s sends it; =x quoted, as zsh would take it for the path of a program)
  c = "curl -sS --globoff --proto " sq("=http,https") " --proto-redir " sq("=http,https") " --max-redirs 5 --connect-timeout 10 --max-time 120" (FOLLOW ? " -L" : "")
  h = how(M, HASBODY)
  if (h == "head") c = c " -I"
  else if (h == "x") c = c " -X " M
  for (i = 1; i <= NH; i++) c = c " -H " word(H[i])
  if (HASBODY) c = c " --data-raw " word(BODY)
  return c " " sq(U)
}
# The row of request id, but its id and its hash: those come at the end. No
# curl command larger than 16 KB, and none that would not fit: hdir takes
# 1 MiB of a list. The row says so.
function row(id, b,   nm, state, addr, r, copy, how2) {
  nm = name[b] != "" ? name[b] : msg("요청 ", "request ") id
  how2 = M
  if (E != "") {
    state = "error"
    addr = msg("오류: ", "error: ") E
    nerr++
    if (nerr <= 3 && cut(E, 200) != lasterr) errs = errs (errs == "" ? "" : "; ") (lasterr = cut(E, 200))
  } else {
    state = M ~ /^(GET|HEAD|OPTIONS)$/ ? "ok" : "warn"
    addr = U
    if (!FOLLOW && noredir[b]) how2 = how2 " (no-redirect)"
    copy = command()
    copy = length(copy) <= 16384 ? ",\"copy\":\"" js(copy) "\"" : ""
    if (copy == "" || OUT + length(copy) + 3000 > 1000000) {
      copy = ""
      nocopy++
      how2 = how2 " · " msg("너무 커서 복사 안 함", "too large to copy")
    }
  }
  r = "\",\"cells\":[\"" js(cut(nm, 300)) "\",\"" js(how2) "\",\"" js(cut(addr, 2000)) "\"],\"state\":\"" state "\",\"path\":\"" PATHJS "\"" copy
  if (OUT + length(r) + 40 > 1000000) { cutrows = 1; return 0 }
  OUT += length(r) + 40
  rowtext[id] = r
  return 1
}
function pick(b,   d, i) {
  if (E != "") { print E > "/dev/stderr"; exit 3 }
  d = ENVIRON["CURL_TMP"]
  print M > (d "/method")
  print U > (d "/url")
  print how(M, HASBODY) > (d "/how")
  print (FOLLOW ? "yes" : "no") > (d "/follow")
  put_headers(d)
  if (HASBODY) printf "%s", BODY > (d "/body")
  printf "%s", canon() > (d "/canon")
  close(d "/method"); close(d "/url"); close(d "/how"); close(d "/follow"); close(d "/body"); close(d "/canon")
}
# The hashes of the requests written as files c.<id> in $CURL_TMP: one cksum
# for them all. As 8 hex digits, like `printf %08x` in the shell.
function hashes(   cmd, line, f, c) {
  if (!nhash) return
  cmd = "cd \"$CURL_TMP\" && cksum c.*"
  while ((cmd | getline line) > 0) {
    split(line, f, " ")
    c = f[1] + 0
    sub(/^c\./, "", f[3])
    hash[f[3]] = sprintf("%04x%04x", int(c / 65536), c % 65536)
  }
  close(cmd)
}
BEGIN {
  mode = ENVIRON["CURL_MODE"]; want = ENVIRON["CURL_ID"] + 0
  for (i = 1; i < 32; i++) pesc[sprintf("%c", i)] = sprintf("%c0%03o", 92, i)
  pesc[sprintf("%c", 127)] = BS "0177"; pesc["\n"] = BS "n"; pesc["\t"] = BS "t"
  ANYCTL = "[" sprintf("%c-%c%c", 1, 31, 127) "]"
  VAR = "^@[A-Za-z0-9_.-]+[ \t]*="
  n = 0; st = "out"; pend = 0
  PATHJS = js(ENVIRON["CURL_PATH"])
}
{
  sub(/\r$/, "")
  if (NR == 1) sub(/^\357\273\277/, "")
  line = $0
  if (line ~ /^###/) {
    pend = 0
    start(n + 1)
    name[n] = trim(substr(line, match(line, /^#+/) + RLENGTH))
    next
  }
  # (IntelliJ: the file an answer was saved in)
  if (line ~ /^<>([ \t]|$)/) next
  if (st == "body") { body[n, ++nb[n]] = line; bdl[n, nb[n]] = NR; next }
  t = trim(line)
  if (t == "") { if (st == "hdrs") st = "body"; next }
  if (t ~ /^(#|\/\/)/) {
    if (t ~ /^(#+|\/\/+)[ \t]*@no-redirect[ \t]*$/) {
      if (st == "out") pend = 1
      else noredir[n] = 1
    } else if (st == "head" && name[n] == "" && match(t, /^(#+|\/\/+)[ \t]*@name[ \t]+/))
      name[n] = trim(substr(t, RLENGTH + 1))
    next
  }
  if (t ~ /^@/) {
    if (t ~ VAR) {
      k = trim(substr(t, 2, index(t, "=") - 2))
      vars[k] = trim(substr(t, index(t, "=") + 1))
    } else bad(NR, msg("변수 줄이 아님 (@이름 = 값)", "not a variable line (@name = value)"))
    next
  }
  if (st == "out") start(n + 1)
  if (st == "head") { rl[n] = t; rln[n] = NR; st = "hdrs"; next }
  # (REST Client: the query of the address may go on over the next lines)
  if (nh[n] == 0 && t ~ /^[?&]/) { sub(/[ \t]+HTTP\/[0-9.]+$/, "", t); qs[n] = qs[n] t; next }
  hd[n, ++nh[n]] = t; hdl[n, nh[n]] = NR
}
END {
  id = 0
  for (b = 1; b <= n; b++) {
    # (a ### with no request after it is not one)
    if (!(b in rl)) { if (err[b] != "" && gerr == "") gerr = err[b]; continue }
    if (id >= MAX) { more = 1; break }
    id++
    if (mode == "line") { if (id == want) { print at[b]; exit 0 } continue }
    if (mode == "count") { if (!build(b, 1)) nerr++; FB += XB0 - XB; continue }
    if (mode == "pick") { if (id == want) { build(b); pick(b); exit 0 } continue }
    build(b)
    FB += XB0 - XB
    if (!row(id, b)) { id--; break }
    if (E == "") {
      f = ENVIRON["CURL_TMP"] "/c." id
      printf "%s", canon() > f
      close(f)
      nhash++
    }
  }
  if (mode == "count") { print id " " (nerr + 0) (more ? " +" : ""); exit 0 }
  if (mode != "list") {
    print msg("파일이 바뀌었음: r로 다시 읽기", "the file changed: r reads it again") > "/dev/stderr"
    exit 4
  }
  hashes()
  printf "{\"rows\":["
  for (i = 1; i <= id; i++) printf "%s{\"id\":\"%s%s", (i > 1 ? "," : ""), i, ((i in hash) ? "-" hash[i] : "") rowtext[i] "}"
  note = ENVIRON["CURL_NAME"] " · " many(id, "요청", "request", "requests")
  if (more) note = note " · " msg("앞의 " MAX "개만", "the first " MAX " only")
  if (cutrows) note = note " · " msg("목록이 너무 커서 앞의 " id "개만", "too large a list: the first " id " only")
  if (nocopy) note = note " · " msg("너무 커서 복사 안 함: 요청 " nocopy "개", "too large to copy: " many(nocopy, "", "request", "requests"))
  if (gerr != "") note = note " · " cut(gerr, 200)
  if (nerr > 0) note = note " · " msg("오류 ", (nerr == 1 ? "error " : "errors ")) nerr ": " errs (nerr > 3 ? " …" : "")
  print "],\"note\":\"" js(note) "\"}"
}
'

parse() { # <list | count | pick | line> [<n>] <the file on stdin>
  CURL_MODE=$1 CURL_ID=${2:-0} CURL_TMP=${tmp:-} LC_ALL=C awk -v MAX="$MAX_REQUESTS" "$LIB$PARSE"
}

# The files of <dir>: one row each, `<name>/`.
TOP='
END {
  print "{\"rows\":[" rows "],\"note\":\"" js(nfiles ? ENVIRON["CURL_DIR"] " · " many(nfiles, ".http 파일", ".http file", ".http files") : msg("이 폴더에 .http 파일이 없음 · n 새 요청 · N 새 requests.http", "no .http file in this folder · n new request · N new requests.http")) "\"}"
}
{
  # name, path, bytes, then "<requests> <wrong>[ +]", "big" or "bad"
  split($0, f, "\t")
  if (f[4] == "big") { count = msg("1 MiB 넘음", "over 1 MiB"); state = "error" }
  else if (f[4] == "bad") { count = msg("UTF-8 아님", "not UTF-8"); state = "error" }
  else {
    split(f[4], c, " ")
    count = many(c[1], "요청", "request", "requests") (c[3] == "+" ? "+" : "")
    state = "ok"
    if (c[2] > 0) { count = count msg(", 오류 ", ", wrong ") c[2]; state = "warn" }
  }
  rows = rows (nfiles++ ? "," : "") "{\"id\":\"" js(f[1]) "/\",\"cells\":[\"" js(f[1]) "\",\"" js(count) "\",\"" size(f[3]) "\"],\"state\":\"" state "\",\"path\":\"" js(f[2]) "\"}"
}
'

# The temporary folders this left behind when it was stopped hard (kill -9,
# the power gone): this user's, older than an hour.
sweep() {
  find "${TMPROOT%/}/" -maxdepth 1 -type d -name 'hdir-curl.*' -user "$(id -u)" -mmin +60 \
    -exec rm -rf {} + 2>/dev/null
}

make_tmp() {
  tmp=$(mktemp -d "${TMPROOT%/}/hdir-curl.XXXXXX") || die '임시 폴더를 만들 수 없음' 'cannot make a temporary folder'
  trap 'rm -rf "$tmp"' EXIT
  trap 'exit 130' HUP INT QUIT TERM
  trap 'exit 141' PIPE
}

list_files() {
  set +f
  for path in "${dir%/}"/*.[hH][tT][tT][pP] "${dir%/}"/*.[rR][eE][sS][tT]; do
    [ -f "$path" ] && [ ! -L "$path" ] || continue
    name=${path##*/}
    case $name in -* | *[[:cntrl:]]*) continue ;; esac
    printf '%s' "$name" | { ! command -v iconv >/dev/null || iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1; } || continue
    bytes=$(wc -c <"$path" | tr -d ' ')
    if [ "$bytes" -gt "$MAX_SIZE" ]; then
      what=big
    elif ! utf8 "$path"; then
      what=bad
    else
      what=$(parse count <"$path")
    fi
    printf '%s\t%s\t%s\t%s\n' "$name" "$path" "$bytes" "$what"
  done | CURL_DIR=$dir LC_ALL=C awk "$LIB$TOP"
  set -f
}

list_requests() {
  file=$(file_of "$at") || exit
  if ! utf8 "$file"; then
    die "UTF-8 파일이 아님: ${file##*/}" "not a UTF-8 file: ${file##*/}"
  fi
  make_tmp
  CURL_NAME=${file##*/} CURL_PATH=$file parse list <"$file"
}

# --- the form ---------------------------------------------------------------

# CURL_FORM=show: checks what was filled in and prints what will be sent, the
# address and the header that was not written there. Into files go only the
# method and the choices of `how` and `follow`: this may be stopped hard, and
# what was typed may hold a token.
# CURL_FORM=config: the request as a config of curl.
FORM='
function bad(k, e) { print msg(k, e) > "/dev/stderr"; exit 2 }
# (in the quotes of a config \ and " are written with a backslash, and a CR as
# \r. A line ends the setting: that of the body is \n, and only the body has
# any. curl 7.55 reads these as well)
function quoted(s) {
  s = rep(rep(s, BS, BS BS), "\"", BS "\"")
  return rep(s, sprintf("%c", 13), BS "r")
}
BEGIN {
  d = ENVIRON["CURL_TMP"]
  M = toupper(trim(ENVIRON["HDIR_FIELD_METHOD"]))
  if (M == "") M = "GET"
  if (M !~ /^[A-Z]+$/ || length(M) > 20) bad("메서드: 글자만 됨", "method: letters only")
  U = trim(ENVIRON["HDIR_FIELD_URL"])
  if (U == "") bad("주소: 비어 있음", "address: empty")
  if (U !~ /^[A-Za-z][-+.A-Za-z0-9]*:\/\//) {
    # (http:/a.example would become the host "http"; host:8080 is one)
    if (tolower(U) ~ /^https?:/ || U ~ /^[A-Za-z][-+.A-Za-z0-9]*:[^0-9\/?#]/)
      bad("주소: http://나 https:// 주소가 아님", "address: not an http:// or https:// address")
    host = tolower(U); sub(/[\/?#].*/, "", host)
    here = host ~ /^(localhost|127\.[0-9]+\.[0-9]+\.[0-9]+|\[::1\])(:[0-9]*)?$/
    U = (here ? "http://" : "https://") U
  }
  if ((why = url_wrong(U)) != "") bad("주소: " why, "address: " why)
  n = split(ENVIRON["HDIR_FIELD_HEADERS"], line, "\n")
  for (i = 1; i <= n; i++) {
    sub(/\r$/, "", line[i])
    if (line[i] ~ /^[ \t]*$/) continue
    h = trim(line[i])
    if (h !~ TOKEN) bad("헤더 " i "줄: 헤더가 아님 (이름: 값)", "header line " i ": not a header (Name: value)")
    if (h ~ CTL) bad("헤더 " i "줄: 제어 문자가 있음", "header line " i ": a control character")
    H[++NH] = header(h)
    if (tolower(trim(substr(h, 1, index(h, ":") - 1))) == "content-type") typed = 1
  }
  last = split(ENVIRON["HDIR_FIELD_BODY"], part, "\n")
  while (last > 0 && part[last] ~ /^[ \t\r]*$/) delete part[last--]
  for (i = 1; i <= last && first == ""; i++) first = substr(trim(part[i]), 1, 1)
  if (last > 0 && M == "HEAD") bad("본문: HEAD에는 본문이 없음", "body: HEAD has no body")
  # (curl alone would call it application/x-www-form-urlencoded)
  if (!typed && (first == "{" || first == "[")) H[++NH] = added = "Content-Type: application/json"
  if (ENVIRON["CURL_FORM"] == "config") {
    for (i = 1; i <= NH; i++) print "header = \"" quoted(H[i]) "\""
    if (last > 0) {
      # (data-raw: a text that begins with @ names no file)
      printf "data-raw = \""
      for (i = 1; i <= last; i++) printf "%s%s", (i > 1 ? BS "n" : ""), quoted(part[i])
      print "\""
    }
    # (the address last: curl takes a config that was cut short as it is, and
    # without an address it sends nothing)
    print "url = \"" quoted(U) "\""
    exit
  }
  print M > (d "/method"); close(d "/method")
  print how(M, last > 0) > (d "/how"); close(d "/how")
  # (the same rule as for a request of a file)
  print ((M == "GET" || M == "HEAD") && NH == 0 && last == 0 ? "yes" : "no") > (d "/follow"); close(d "/follow")
  print "> " M " " U
  if (added != "") print "> " added
}
'

form() { # <show | config>
  CURL_FORM=$1 CURL_TMP=$tmp HDIR_FIELD_METHOD=$f_method HDIR_FIELD_URL=$f_url \
    HDIR_FIELD_HEADERS=$f_headers HDIR_FIELD_BODY=$f_body LC_ALL=C awk "$LIB$FORM"
}

# --- sending ----------------------------------------------------------------

# request <max-time> <max-filesize> <curl options>...: sends the picked request.
# What -w writes comes out; curl says on stderr why it failed. Nothing of the
# request is among the arguments, where every user of the computer sees them
# (ps): the headers and the body are read from files in $tmp (0700), the
# address from a config on stdin; those of the form all from that config.
request() {
  max=$1 limit=$2
  shift 2
  method=$(cat "$tmp/method") how=$(cat "$tmp/how")
  set -- -q -sS --globoff --proto =http,https --connect-timeout 10 \
    --max-time "$max" --max-filesize "$limit" "$@"
  # (only what carries nothing of its own goes where an answer sends it)
  [ "$(cat "$tmp/follow")" = yes ] && set -- "$@" -L --max-redirs 5 --proto-redir =http,https
  case $how in
    head) set -- "$@" -I ;;
    x) set -- "$@" -X "$method" ;;
  esac
  if [ "$verb" = ask ]; then
    form config | curl "$@" -K -
    return
  fi
  [ -f "$tmp/headers" ] && set -- "$@" -H "@$tmp/headers"
  [ -f "$tmp/body" ] && set -- "$@" --data-binary "@$tmp/body"
  # (in the quotes of a config, \ and " are written with a backslash. A
  # header that begins with # goes this way too: a newer curl takes such a
  # line of a file of headers for a comment)
  {
    sed 's/[\\"]/\\&/g; s/^/url = "/; s/$/"/' "$tmp/url"
    [ ! -f "$tmp/hashes" ] || sed 's/[\\"]/\\&/g; s/^/header = "/; s/$/"/' "$tmp/hashes"
  } | curl "$@" -K -
}

# fetch <max-time> <limit> <file> <curl options>...: the body into <file>, at
# most <limit> bytes. curl stops at --max-filesize when the answer says its
# size; one that does not (or an older curl) is stopped here, by head. What -w
# writes goes into $tmp/info.
fetch() {
  max=$1 limit=$2 out=$3
  shift 3
  { request "$max" "$limit" -o /dev/fd/3 "$@" >"$tmp/info"; echo $? >"$tmp/rc"; } 3>&1 |
    head -c $((limit + 1)) >"$out"
  rc=$(cat "$tmp/rc")
  if [ "$rc" = 63 ] || [ "$(wc -c <"$out" | tr -d ' ')" -gt "$limit" ]; then
    rm -f "$out"
    die "응답이 $((limit / 1048576)) MiB보다 큼: 받지 않음" "the answer is larger than $((limit / 1048576)) MiB: not taken"
  fi
  return "$rc"
}

# curl 7.55 reads headers from a file (-H @file).
check_curl() {
  set -- $(curl --version 2>/dev/null | head -n 1)
  ver=${2:-0}
  major=${ver%%.*} minor=${ver#*.}
  minor=${minor%%.*}
  case $major$minor in '' | *[!0-9]*) major=0 minor=0 ;; esac
  [ "$major" -gt 7 ] || { [ "$major" -eq 7 ] && [ "$minor" -ge 55 ]; } ||
    die "curl 7.55 이상이 필요함 (지금 $ver)" "curl 7.55 or later is needed (this one: $ver)"
}

# A header of the last answer (-L writes those of every one).
last_header() { # <name in lower case>
  tr -d '\r' <"$tmp/head" | LC_ALL=C awk -v want="$1:" '
    /^HTTP\// { v = "" }
    tolower(substr($0, 1, length(want))) == want { v = substr($0, length(want) + 1); sub(/^[ \t]+/, "", v) }
    END { print v }'
}

footer() { # <code> <seconds> <bytes>
  CURL_CODE=$1 CURL_TIME=$2 CURL_BYTES=$3 LC_ALL=C awk "$LIB"'BEGIN {
    t = ENVIRON["CURL_TIME"] + 0
    time = t < 1 ? sprintf("%d ms", t * 1000 + 0.5) : sprintf("%.2f s", t)
    print "-- HTTP " ENVIRON["CURL_CODE"] ", " time ", " size(ENVIRON["CURL_BYTES"])
  }'
}

ends_in_newline() {
  [ ! -s "$1" ] || [ "$(tail -c 1 "$1" | od -An -c | tr -d ' ')" = '\n' ]
}

send() { # <all | head>
  if [ "$verb" = ask ]; then
    form show || exit
  else
    printf '> %s %s\n' "$(cat "$tmp/method")" "$(cat "$tmp/url")"
  fi
  fetch 28 10485760 "$tmp/answer" -D "$tmp/head" \
    -w '%{http_code} %{time_total} %{size_download}' || exit
  info=$(cat "$tmp/info")
  tr -d '\r' <"$tmp/head"
  set -- $info
  if [ "$what" = all ] && [ "$(cat "$tmp/how")" != head ] && [ -s "$tmp/answer" ]; then
    type=$(last_header content-type | tr 'A-Z' 'a-z')
    case $type in
      image/* | audio/* | video/* | font/* | application/octet-stream* | application/pdf* | \
        application/zip* | application/gzip* | application/x-tar* | application/x-7z*)
        # (what was typed has no row to press c on)
        if [ "$verb" = ask ]; then
          say "(바이너리 본문: 보이지 않음)" "(a binary body: not shown)"
        else
          say "(바이너리 본문: c로 내려받기)" "(a binary body: c downloads it)"
        fi
        ;;
      *json*)
        if command -v jq >/dev/null && jq . <"$tmp/answer" >"$tmp/pretty" 2>/dev/null; then
          cat "$tmp/pretty"
        else
          cat "$tmp/answer"
          ends_in_newline "$tmp/answer" || echo
        fi
        ;;
      *)
        cat "$tmp/answer"
        ends_in_newline "$tmp/answer" || echo
        ;;
    esac
    echo
  fi
  case $1 in
    3??) [ "$(cat "$tmp/follow")" = yes ] || {
      to=$(last_header location)
      say "(옮겨 가라는 답을 따르지 않음: $to)" "(the redirect is not followed: $to)"
      if [ "$verb" = ask ]; then
        say "(헤더·본문 없는 GET·HEAD만 따름)" "(only a GET or HEAD without headers or a body follows one)"
      else
        say "(헤더·본문 없는 GET·HEAD만, # @no-redirect가 없을 때 따름)" \
          "(only a GET or HEAD without headers or a body follows one, without # @no-redirect)"
      fi
    } ;;
  esac
  footer "$1" "$2" "$3"
}

# --- downloading ------------------------------------------------------------

# The name the answer gives (Content-Disposition), or the last part of the
# address; for `printf %b`, as %XX becomes a byte. Empty if neither has one.
NAME='
function doubled(s,   out, i) {
  out = ""
  while ((i = index(s, BS)) > 0) { out = out substr(s, 1, i) BS; s = substr(s, i + 1) }
  return out s
}
function decoded(s,   out, i, a, b) {
  out = ""
  while ((i = index(s, "%")) > 0) {
    if (i + 2 <= length(s)) {
      a = index(HEX, toupper(substr(s, i + 1, 1))) - 1
      b = index(HEX, toupper(substr(s, i + 2, 1))) - 1
    } else a = b = -1
    if (a < 0 || b < 0) { out = out doubled(substr(s, 1, i)); s = substr(s, i + 1); continue }
    out = out doubled(substr(s, 1, i - 1)) sprintf("%c0%03o", 92, a * 16 + b)
    s = substr(s, i + 3)
  }
  return out doubled(s)
}
BEGIN { BS = sprintf("%c", 92); Q = sprintf("%c", 39); HEX = "0123456789ABCDEF" }
/^HTTP\// { cd = "" }
tolower(substr($0, 1, 20)) == "content-disposition:" { cd = substr($0, 21) }
END {
  low = tolower(cd)
  if ((i = index(low, "filename*=")) > 0) {
    v = substr(cd, i + 10)
    sub(/;.*/, "", v); gsub(/^[ \t"]+|[ \t"]+$/, "", v)
    # (charset, a quote, language, a quote, the text)
    if ((j = index(v, Q)) > 0 && tolower(substr(v, 1, j - 1)) == "utf-8") {
      v = substr(v, j + 1)
      if ((j = index(v, Q)) > 0) { print decoded(substr(v, j + 1)); exit }
    }
  }
  if ((i = index(low, "filename=")) > 0) {
    v = substr(cd, i + 9); sub(/^[ \t]+/, "", v)
    if (substr(v, 1, 1) == "\"") {
      out = ""
      for (k = 2; k <= length(v); k++) {
        c = substr(v, k, 1)
        if (c == "\"") break
        if (c == BS) { k++; c = substr(v, k, 1) }
        out = out c
      }
      v = out
    } else sub(/[; \t].*/, "", v)
    if (v != "") { print doubled(v); exit }
  }
  u = ENVIRON["CURL_URL"]
  sub(/#.*/, "", u); sub(/\?.*/, "", u)
  sub(/^[A-Za-z]+:\/\/[^\/]*/, "", u)
  sub(/.*\//, "", u)
  print decoded(u)
}
'

# No slash, no control characters; not empty, `.` or `..`; not beginning with
# `-` (an option) or `.` (hidden, and a dot file may be read by programs).

# No slash, no control characters; not empty, `.` or `..`; not beginning with
# `-` (an option) or `.` (hidden, and a dot file may be read by programs). The
# names Windows acts on by themselves (a shortcut, a folder's settings) are not
# given, here either: the folder may be shared with it.
clean_name() {
  name=$(printf '%b' "$1" | tr -d '\000-\037\177'; echo x)
  name=${name%x}
  name=${name##*/}
  name=${name##*\\}
  case $name in
    '' | . | ..) name= ;;
    -* | .*) name=_$name ;;
  esac
  [ "$(printf '%s' "$name" | wc -c)" -le 200 ] || name=
  name=${name:-download}
  case $(printf '%s' "$name" | tr 'A-Z' 'a-z') in
    desktop.ini | *.lnk | *.url | *.scf | *.library-ms | *.appref-ms) name=$name.download ;;
    # (a download is not to become a request file of the folder)
    *.http | *.rest) name=$name.txt ;;
  esac
  printf '%s' "$name"
}

get() {
  [ "$(cat "$tmp/how")" != head ] ||
    die 'HEAD 요청에는 내려받을 본문이 없음' 'a HEAD request has no body to download'
  # (what a download stopped hard left: this user's, older than an hour)
  find "${dir%/}/" -maxdepth 1 -type f -name '.hdir-curl.*' -user "$(id -u)" -mmin +60 \
    -exec rm -f {} + 2>/dev/null
  part=$(mktemp "${dir%/}/.hdir-curl.XXXXXX") ||
    die '패널의 폴더에 쓸 수 없음' "cannot write in the panel's folder"
  trap 'rm -rf "$tmp"; rm -f "$part"' EXIT
  # (as a file made by any other program here would be)
  mask=$(umask)
  chmod "$(printf '%o' $((0666 & ~0$mask)))" "$part"
  # (macOS: "downloaded from the Internet", as a browser marks it)
  if [ "$(uname)" = Darwin ] && command -v xattr >/dev/null; then
    xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");hdir-curl;" "$part" 2>/dev/null
  fi
  fetch 120 2147483648 "$part" --fail -D "$tmp/head" -w '%{http_code} %{url_effective}'
  rc=$?
  info=$(cat "$tmp/info")
  if [ "$rc" = 22 ]; then
    die "서버가 오류로 답함 (HTTP ${info%% *}): 저장하지 않음" "the server answered with an error (HTTP ${info%% *}): not saved"
  fi
  [ "$rc" = 0 ] || exit "$rc"
  case ${info%% *} in
    3??) die "옮겨 가라는 답 (HTTP ${info%% *}): 따르지 않아 저장하지 않음" "a redirect (HTTP ${info%% *}): not followed, not saved" ;;
  esac
  raw=$(tr -d '\r' <"$tmp/head" | CURL_URL=${info#* } LC_ALL=C awk "$NAME")
  name=$(clean_name "$raw")
  to=${dir%/}/$name
  # (ln and mv would put it into a folder of that name)
  if [ -e "$to" ] || [ -L "$to" ]; then
    die "패널의 폴더에 이미 있음: $name" "already in the panel's folder: $name"
  fi
  if ln "$part" "$to" 2>/dev/null; then
    rm -f "$part"
  elif [ -e "$to" ] || [ -L "$to" ]; then
    die "패널의 폴더에 이미 있음: $name" "already in the panel's folder: $name"
  else
    # (a file system without hard links: -n keeps one that came in between)
    mv -n "$part" "$to" 2>/dev/null
    [ ! -e "$part" ] || die "패널의 폴더에 이미 있음: $name" "already in the panel's folder: $name"
  fi
  say "저장함: $name" "saved: $name"
}

# --- editing ----------------------------------------------------------------

edit() { # <file> [<line>]
  editor=${VISUAL:-${EDITOR:-vi}}
  # (split into words on purpose, as in "code -w")
  set -- "$1" "${2:-}" $editor
  file=$1 line=$2
  shift 2
  case ${1##*/} in
    vi | vim | nvim | nano) [ -z "$line" ] || set -- "$@" "+$line" ;;
  esac
  exec "$@" "$file"
}

# --------------------------------------------------------------------------

verb=${1:-}
case $verb in
  list) [ $# -eq 4 ] ;;
  new | ask) [ $# -eq 3 ] ;;
  send | head | get | edit) [ $# -eq 5 ] ;;
  *) die 'unknown verb' 'unknown verb' ;;
esac || die '인자가 맞지 않음' 'wrong arguments'
[ "$2" = -- ] || die '인자가 맞지 않음' 'wrong arguments'
dir=$3 at=${4:-} id=${5:-}
case $dir in
  /*) [ -d "$dir" ] || die "폴더가 아님: $dir" "not a folder: $dir" ;;
  *) die '패널의 폴더를 모름' "the panel's folder is not known" ;;
esac
tab=$(printf '\t')
case $dir in
  *"$tab"* | *'
'*) die '탭이나 줄바꿈이 든 폴더 이름은 쓰지 않음' 'a folder name with a tab or a newline is not used' ;;
esac
# (first of all: no other program has a use for them)
unset f_method f_url f_headers f_body
asked=${HDIR_FIELD_URL+yes}
f_method=${HDIR_FIELD_METHOD:-} f_url=${HDIR_FIELD_URL:-}
f_headers=${HDIR_FIELD_HEADERS:-} f_body=${HDIR_FIELD_BODY:-}
unset HDIR_FIELD_METHOD HDIR_FIELD_URL HDIR_FIELD_HEADERS HDIR_FIELD_BODY
TMPROOT=${TMPDIR:-/tmp}
case $TMPROOT in /*) ;; *) TMPROOT=/tmp ;; esac
sweep

case $verb in
  list)
    if [ -z "$at" ]; then list_files; else list_requests; fi
    ;;
  new)
    file=${dir%/}/requests.http
    if [ -e "$file" ] || [ -L "$file" ]; then
      die '이미 있음: requests.http (e로 편집)' 'already there: requests.http (e edits it)'
    fi
    # (it may come to hold a token)
    (umask 077 && set -C && sample >"$file") || die "만들 수 없음: $file" "cannot make: $file"
    edit "$file"
    ;;
  edit)
    if [ -z "$at" ]; then
      file=$(file_of "$id") || exit
      edit "$file"
    fi
    file=$(file_of "$at") || exit
    num=${id%%-*}
    case $num in *[!0-9]* | '' | 0*) num=0 ;; esac
    edit "$file" "$(parse line "$num" <"$file" 2>/dev/null)"
    ;;
  ask)
    # (an older hdir does not know the fields, and starts this all the same)
    [ "$asked" = yes ] ||
      die 'hdir 0.1.64 이상이 필요함' 'hdir 0.1.64 or later is needed'
    [ "${HDIR_OFFLINE:-}" != 1 ] || die '오프라인 모드라 보내지 않음' 'offline mode: nothing is sent'
    command -v curl >/dev/null || die 'curl 명령이 없음' 'there is no curl program'
    check_curl
    make_tmp
    what=all && send
    ;;
  *)
    [ -n "$at" ] || die '파일 안에서만 됨: Enter로 들어가기' 'only inside a file: Enter goes into it'
    case $id in
      *-*) num=${id%%-*} want=${id#*-} ;;
      *) num=$id want= ;;
    esac
    case $num in
      '' | *[!0-9]* | 0*) die '요청 번호가 아님' 'not the number of a request' ;;
    esac
    case $want in
      *[!0-9a-f]*) die '요청 번호가 아님' 'not the number of a request' ;;
    esac
    [ ${#num} -le 6 ] && { [ -z "$want" ] || [ ${#want} -eq 8 ]; } ||
      die '요청 번호가 아님' 'not the number of a request'
    [ "${HDIR_OFFLINE:-}" != 1 ] || die '오프라인 모드라 보내지 않음' 'offline mode: nothing is sent'
    command -v curl >/dev/null || die 'curl 명령이 없음' 'there is no curl program'
    check_curl
    file=$(file_of "$at") || exit
    utf8 "$file" || die "UTF-8 파일이 아님: ${file##*/}" "not a UTF-8 file: ${file##*/}"
    make_tmp
    parse pick "$num" <"$file" || exit
    # (what is sent is what the row showed, or nothing)
    set -- $(cksum <"$tmp/canon")
    [ "$(printf '%08x' "$1")" = "$want" ] ||
      die '파일이 바뀌었음: r로 다시 읽기' 'the file changed: r reads it again'
    case $verb in
      send) what=all && send ;;
      head) what=head && send ;;
      get) get ;;
    esac
    ;;
esac
