#!/bin/sh
# curl.sh list -- <dir> <at>
#         send|head|get|edit -- <dir> <at> <id>
#         new -- <dir>
#
# The HTTP requests of the .http and .rest files in the panel's folder <dir>,
# in the form of REST Client and IntelliJ. <at> is where the window is: nothing
# (the files of <dir>) or `<file>/` (the requests in it). <id> is a row there:
# `<file>/`, or the number of a request.
#
# The files may have come with a repository someone else wrote: what is in them
# is only ever words here, never code or options. curl gets each header as one
# argument, the body from a file and the address after `--`; only http:// and
# https:// are sent, and only after hdir has asked. Nothing is read from the
# environment, from other files or from scripts.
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

utf8() { # <file>: hdir reads the list as UTF-8 and would take none of it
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
LIB='
function msg(k, e) { return ko ? k : e }
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function js(s,   out, i, c) {
  if (s !~ JSRE) return s
  out = ""
  for (i = 1; i <= length(s); i++) {
    c = substr(s, i, 1)
    out = out ((c in jesc) ? jesc[c] : c)
  }
  return out
}
function size(n) {
  n += 0
  if (n < 1024) return n (ko ? " 바이트" : " bytes")
  if (n < 1048576) return sprintf("%.1f KiB", n / 1024)
  return sprintf("%.1f MiB", n / 1048576)
}
BEGIN {
  Q = sprintf("%c", 39); BS = sprintf("%c", 92)
  ko = ENVIRON["HDIR_LANG"] == "ko"
  for (i = 1; i < 32; i++) jesc[sprintf("%c", i)] = sprintf("%cu%04x", 92, i)
  jesc[sprintf("%c", 127)] = BS "u007f"; jesc["\""] = BS "\""; jesc[BS] = BS BS
  JSRE = "[" sprintf("%c-%c%c", 1, 31, 127) "\"" BS BS "]"
}
'

# A .http file in requests:
#   list         the rows in JSON, for hdir
#   count        "<requests> <of them wrong>"
#   pick <id>    that request into files in $tmp: method, url, how (none, head
#                or x: whether curl needs -I or -X), headers (one a line), body
#   line <id>    the line it begins at
# A request that is wrong is a row with its reason; picking it fails.
PARSE='
function start(b) { n = b; name[n] = ""; at[n] = NR; nh[n] = 0; nb[n] = 0; err[n] = ""; st = "head" }
function bad(l, why) {
  if (st == "out" || n == 0) { if (gerr == "") gerr = msg("줄 ", "line ") l ": " why }
  else if (err[n] == "") err[n] = msg("줄 ", "line ") l ": " why
}
function fail(l, why) { if (E == "") E = msg("줄 ", "line ") l ": " why; return 0 }
# {{name}} by the variables of the file; a value may use others (and not
# without end: a file may be written to make it so)
function expand(s, depth,   out, i, j, k) {
  if (depth == 0) { XE = ""; XN = 0 }
  out = ""
  while ((i = index(s, "{{")) > 0) {
    j = index(substr(s, i + 2), "}}")
    if (j == 0) break
    k = trim(substr(s, i + 2, j - 1))
    out = out substr(s, 1, i - 1)
    s = substr(s, i + j + 3)
    if (!(k in vars)) {
      if (XE == "") XE = msg("정의되지 않은 변수 {{", "undefined variable {{") k "}}"
      return ""
    }
    if (depth >= 10) {
      if (XE == "") XE = msg("변수가 서로를 부름: {{", "variables that use each other: {{") k "}}"
      return ""
    }
    if (++XN > 10000 || length(out) > 1048576) {
      if (XE == "") XE = msg("변수를 펼친 글이 너무 큼", "the variables make too much text")
      return ""
    }
    out = out expand(vars[k], depth + 1)
    if (XE != "") return ""
  }
  return out s
}
function build(b,   w, nw, raw, i, line, k, v, last) {
  E = err[b]; M = ""; U = ""; NH = 0; BODY = ""; HASBODY = 0
  nw = split(rl[b], w, /[ \t]+/)
  if (nw > 1 && w[nw] ~ /^HTTP\/[0-9.]+$/) nw--
  if (nw == 1) { M = "GET"; raw = w[1] }
  else if (nw == 2 && w[1] ~ /^[A-Za-z]+$/ && length(w[1]) <= 20) { M = toupper(w[1]); raw = w[2] }
  else return fail(rln[b], msg("첫 줄은 \"메서드 주소\"", "the first line is \"METHOD address\""))
  U = expand(raw)
  if (XE != "") { U = raw; return fail(rln[b], XE) }
  if (U ~ CTL || U ~ /[ \t]/) return fail(rln[b], msg("주소에 빈칸이나 제어 문자가 있음", "a space or a control character in the address"))
  if (tolower(U) !~ /^https?:\/\/[^\/?#]/) return fail(rln[b], msg("http:// 나 https:// 주소가 아님", "not an http:// or https:// address"))
  for (i = 1; i <= nh[b]; i++) {
    line = hd[b, i]
    if (line !~ TOKEN) return fail(hdl[b, i], msg("헤더가 아님 (이름: 값)", "not a header (Name: value)"))
    line = expand(line)
    if (XE != "") return fail(hdl[b, i], XE)
    if (line ~ CTL) return fail(hdl[b, i], msg("헤더에 제어 문자가 있음", "a control character in a header"))
    k = trim(substr(line, 1, index(line, ":") - 1))
    v = trim(substr(line, index(line, ":") + 1))
    # (curl takes "Name:" for "leave that header out", "Name;" for an empty one)
    H[++NH] = v == "" ? k ";" : k ": " v
  }
  last = nb[b]
  while (last > 0 && body[b, last] ~ /^[ \t]*$/) last--
  for (i = 1; i <= last; i++) {
    # (the body from a file and the scripts that read the answer)
    if (body[b, i] ~ /^<@?[ \t]+[^ \t]/)
      return fail(bdl[b, i], msg("파일에서 본문 읽기(< 파일)는 하지 않음", "a body from a file (< file) is not read"))
    if (body[b, i] ~ /^>>?!?[ \t]/)
      return fail(bdl[b, i], msg("응답 처리(> …)는 하지 않음", "handling the answer (> ...) is not done"))
    v = expand(body[b, i])
    if (XE != "") return fail(bdl[b, i], XE)
    BODY = BODY (i > 1 ? "\n" : "") v
  }
  HASBODY = last > 0
  if (M == "HEAD" && HASBODY) return fail(rln[b], msg("HEAD에는 본문이 없음", "HEAD has no body"))
  return E == ""
}
# What curl needs to send that method: data alone makes a POST.
function how() {
  if (M == "HEAD") return "head"
  if ((M == "GET" && !HASBODY) || (M == "POST" && HASBODY)) return "none"
  return "x"
}
function sq(s,   out, i) {
  out = ""
  while ((i = index(s, Q)) > 0) {
    out = out substr(s, 1, i - 1) Q BS Q Q
    s = substr(s, i + 1)
  }
  return Q out s Q
}
# One word for sh. hdir does not copy a text with control characters (a body
# of several lines): those are written for printf %b.
function word(s,   out, i, c) {
  if (s !~ ANYCTL) return sq(s)
  out = ""
  for (i = 1; i <= length(s); i++) {
    c = substr(s, i, 1)
    out = out (c == BS ? BS BS : (c in pesc) ? pesc[c] : c)
  }
  return "\"$(printf %b " sq(out) ")\""
}
function command(   c, i, h) {
  c = "curl -sS -L --globoff"
  h = how()
  if (h == "head") c = c " -I"
  else if (h == "x") c = c " -X " M
  for (i = 1; i <= NH; i++) c = c " -H " word(H[i])
  if (HASBODY) c = c " --data-raw " word(BODY)
  return c " " sq(U)
}
function row(id, b,   nm, state, addr, copy) {
  nm = name[b] != "" ? name[b] : msg("요청 ", "request ") id
  copy = ""
  if (E != "") {
    state = "error"
    addr = msg("오류: ", "error: ") E
    nerr++
    if (nerr <= 3) errs = errs (errs == "" ? "" : "; ") E
  } else {
    state = M ~ /^(GET|HEAD|OPTIONS)$/ ? "ok" : "warn"
    addr = U
    copy = ",\"copy\":\"" js(command()) "\""
  }
  rows = rows sep "{\"id\":\"" id "\",\"cells\":[\"" js(nm) "\",\"" js(M) "\",\"" js(addr) "\"],\"state\":\"" state "\",\"path\":\"" js(ENVIRON["CURL_PATH"]) "\"" copy "}"
  sep = ","
}
function pick(b,   d, i) {
  if (E != "") { print E > "/dev/stderr"; exit 3 }
  d = ENVIRON["CURL_TMP"]
  print M > (d "/method")
  print U > (d "/url")
  print how() > (d "/how")
  for (i = 1; i <= NH; i++) print H[i] > (d "/headers")
  if (HASBODY) printf "%s", BODY > (d "/body")
  close(d "/method"); close(d "/url"); close(d "/how"); close(d "/headers"); close(d "/body")
}
BEGIN {
  mode = ENVIRON["CURL_MODE"]; want = ENVIRON["CURL_ID"] + 0
  for (i = 1; i < 32; i++) pesc[sprintf("%c", i)] = sprintf("%c0%03o", 92, i)
  pesc[sprintf("%c", 127)] = BS "0177"; pesc["\n"] = BS "n"; pesc["\t"] = BS "t"
  # (a tab may be in a header or a body; nothing else below a space)
  CTL = "[" sprintf("%c-%c%c-%c%c", 1, 8, 10, 31, 127) "]"
  ANYCTL = "[" sprintf("%c-%c%c", 1, 31, 127) "]"
  TOKEN = "^[-!#$%&" Q "*+.^_`|~0-9A-Za-z]+[ \t]*:"
  VAR = "^@[A-Za-z0-9_.-]+[ \t]*="
  n = 0; st = "out"
}
{
  sub(/\r$/, "")
  if (NR == 1) sub(/^\357\273\277/, "")
  line = $0
  if (line ~ /^###/) {
    start(n + 1)
    name[n] = trim(substr(line, match(line, /^#+/) + RLENGTH))
    next
  }
  if (st == "body") { body[n, ++nb[n]] = line; bdl[n, nb[n]] = NR; next }
  t = trim(line)
  if (t == "") { if (st == "hdrs") st = "body"; next }
  if (t ~ /^(#|\/\/)/) {
    if (st == "head" && name[n] == "" && match(t, /^(#+|\/\/+)[ \t]*@name[ \t]+/))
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
    build(b)
    if (mode == "list") row(id, b)
    else if (mode == "count") { if (E != "") nerr++ }
    else if (id == want) { pick(b); exit 0 }
  }
  if (mode == "count") { print id " " (nerr + 0) (more ? " +" : ""); exit 0 }
  if (mode != "list") {
    print msg("그 번호의 요청이 없음 (파일이 바뀌었으면 r)", "there is no request of that number (r, if the file has changed)") > "/dev/stderr"
    exit 4
  }
  note = ENVIRON["CURL_NAME"] " · " msg("요청 " id "개", id " requests")
  if (more) note = note " · " msg("앞의 " MAX "개만", "the first " MAX " only")
  if (gerr != "") note = note " · " gerr
  if (nerr > 0) note = note " · " msg("오류 ", "errors ") nerr ": " errs (nerr > 3 ? " …" : "")
  print "{\"rows\":[" rows "],\"note\":\"" js(note) "\"}"
}
'

parse() { # <list | count | pick | line> [<id>] <the file on stdin>
  CURL_MODE=$1 CURL_ID=${2:-0} CURL_TMP=${tmp:-} LC_ALL=C awk -v MAX="$MAX_REQUESTS" "$LIB$PARSE"
}

# The files of <dir>: one row each, `<name>/`.
TOP='
END {
  print "{\"rows\":[" rows "],\"note\":\"" js(nfiles ? ENVIRON["CURL_DIR"] " · " msg(".http 파일 " nfiles "개", nfiles " .http files") : msg("이 폴더에 .http 파일이 없음 (n으로 새로 만들기)", "no .http file in this folder (n makes one)")) "\"}"
}
{
  # name, path, bytes, then "<requests> <wrong>[ +]", "big" or "bad"
  split($0, f, "\t")
  if (f[4] == "big") { count = msg("1 MiB 넘음", "over 1 MiB"); state = "error" }
  else if (f[4] == "bad") { count = msg("UTF-8 아님", "not UTF-8"); state = "error" }
  else {
    split(f[4], c, " ")
    count = msg("요청 " c[1] "개", c[1] " requests") (c[3] == "+" ? "+" : "")
    state = "ok"
    if (c[2] > 0) { count = count msg(", 오류 ", ", wrong ") c[2]; state = "warn" }
  }
  rows = rows (nfiles++ ? "," : "") "{\"id\":\"" js(f[1]) "/\",\"cells\":[\"" js(f[1]) "\",\"" js(count) "\",\"" size(f[3]) "\"],\"state\":\"" state "\",\"path\":\"" js(f[2]) "\"}"
}
'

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
  CURL_NAME=${file##*/} CURL_PATH=$file parse list <"$file"
}

# --- sending ----------------------------------------------------------------

# request <max-time> <curl options>...: sends the picked request. What -w writes
# comes out; curl says on stderr why it failed.
request() {
  max=$1
  shift
  method=$(cat "$tmp/method") url=$(cat "$tmp/url") how=$(cat "$tmp/how")
  set -- -q -sS --globoff --proto =http,https --proto-redir =http,https \
    -L --max-redirs 5 --connect-timeout 10 --max-time "$max" "$@"
  case $how in
    head) set -- "$@" -I ;;
    x) set -- "$@" -X "$method" ;;
  esac
  if [ -f "$tmp/headers" ]; then
    while IFS= read -r header; do set -- "$@" -H "$header"; done <"$tmp/headers"
  fi
  # (a text after -d or --data-raw that begins with @ would name a file)
  [ -f "$tmp/body" ] && set -- "$@" --data-binary "@$tmp/body"
  curl "$@" -- "$url"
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
  printf '> %s %s\n' "$(cat "$tmp/method")" "$(cat "$tmp/url")"
  info=$(request 28 -D "$tmp/head" -o "$tmp/answer" \
    -w '%{http_code} %{time_total} %{size_download}') || exit
  tr -d '\r' <"$tmp/head"
  set -- $info
  if [ "$what" = all ] && [ "$(cat "$tmp/how")" != head ] && [ -s "$tmp/answer" ]; then
    type=$(last_header content-type | tr 'A-Z' 'a-z')
    case $type in
      image/* | audio/* | video/* | font/* | application/octet-stream* | application/pdf* | \
        application/zip* | application/gzip* | application/x-tar* | application/x-7z*)
        say "(바이너리 본문: c로 내려받기)" "(a binary body: c downloads it)"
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
  printf '%s' "${name:-download}"
}

get() {
  [ "$(cat "$tmp/how")" != head ] ||
    die 'HEAD 요청에는 내려받을 본문이 없음' 'a HEAD request has no body to download'
  part=$(mktemp "${dir%/}/.hdir-curl.XXXXXX") ||
    die '패널의 폴더에 쓸 수 없음' "cannot write in the panel's folder"
  trap 'rm -rf "$tmp"; rm -f "$part"' EXIT
  # (as a file made by any other program here would be)
  mask=$(umask)
  chmod "$(printf '%o' $((0666 & ~0$mask)))" "$part"
  info=$(request 120 --fail -D "$tmp/head" -o "$part" -w '%{http_code} %{url_effective}')
  rc=$?
  if [ "$rc" = 22 ]; then
    die "서버가 오류로 답함 (HTTP ${info%% *}): 저장하지 않음" "the server answered with an error (HTTP ${info%% *}): not saved"
  fi
  [ "$rc" = 0 ] || exit "$rc"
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
  new) [ $# -eq 3 ] ;;
  send | head | get | edit) [ $# -eq 5 ] ;;
  *) die 'unknown verb' 'unknown verb' ;;
esac || die '인자가 맞지 않음' 'wrong arguments'
[ "$2" = -- ] || die '인자가 맞지 않음' 'wrong arguments'
dir=$3 at=${4:-} id=${5:-}
case $dir in
  /*) [ -d "$dir" ] || die "폴더가 아님: $dir" "not a folder: $dir" ;;
  *) die '패널의 폴더를 모름' "the panel's folder is not known" ;;
esac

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
    case $id in *[!0-9]* | '' | 0*) id=0 ;; esac
    edit "$file" "$(parse line "$id" <"$file" 2>/dev/null)"
    ;;
  *)
    [ -n "$at" ] || die '파일 안에서만 됨: Enter로 들어가기' 'only inside a file: Enter goes into it'
    case $id in
      '' | *[!0-9]* | 0*) die '요청 번호가 아님' 'not the number of a request' ;;
    esac
    [ ${#id} -le 6 ] || die '요청 번호가 아님' 'not the number of a request'
    [ "${HDIR_OFFLINE:-}" != 1 ] || die '오프라인 모드라 보내지 않음' 'offline mode: nothing is sent'
    command -v curl >/dev/null || die 'curl 명령이 없음' 'there is no curl program'
    file=$(file_of "$at") || exit
    utf8 "$file" || die "UTF-8 파일이 아님: ${file##*/}" "not a UTF-8 file: ${file##*/}"
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/hdir-curl.XXXXXX") || die '임시 폴더를 만들 수 없음' 'cannot make a temporary folder'
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 130' HUP INT TERM
    parse pick "$id" <"$file" || exit
    case $verb in
      send) what=all && send ;;
      head) what=head && send ;;
      get) get ;;
    esac
    ;;
esac
