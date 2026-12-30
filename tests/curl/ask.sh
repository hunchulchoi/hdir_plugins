#!/bin/sh
# The verb `ask` of plugins/curl against the server beside this file:
#   python3 -I tests/curl/server.py 18997 > server.log &
#   sh tests/curl/ask.sh plugins/curl/curl.sh 18997 server.log
# Another shell: SH=dash. No request leaves this computer: other addresses only
# reach a stand-in for curl. It ends with 1 when something is wrong.
S=$1 P=$2 L=$3 bad=0 n=0
unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY
until_() { i=0; until "$@"; do i=$((i + 1)); [ $i -lt 100 ] || return 1; sleep 0.1; done; }
until_ curl -q -s -o /dev/null "http://127.0.0.1:$P/" || { echo 'BAD: no server'; exit 1; }
D=$(mktemp -d); T=$(mktemp -d); F=$(mktemp -d)
ask() { # <method> <url> <headers> <body>
  HDIR_LANG=en TMPDIR=$T HDIR_FIELD_METHOD=$1 HDIR_FIELD_URL=$2 HDIR_FIELD_HEADERS=$3 HDIR_FIELD_BODY=$4 ${SH:-sh} "$S" ask -- "$D" 2>&1; echo "rc=$?"
}
is() { # <name> <wanted text>... (what was said is in $out)
  name=$1; shift; n=$((n + 1))
  for w; do case $out in *"$w"*) ;; *) echo "BAD $name: no [$w] in:"; echo "$out"; bad=$((bad + 1)); return ;; esac; done
}
no() { case $out in *"$2"*) echo "BAD $1: there is [$2] in:"; echo "$out"; bad=$((bad + 1)) ;; esac; }
nl='
'
A=127.0.0.1:$P
out=$(ask GET "$A/x?q=1" '' ''); is get "> GET http://$A/x?q=1" 'SAW GET /x?q=1' "BODY ''" 'HTTP 200' rc=0; no get Content-Type:\ application/json
out=$(ask '' "localhost:$P" '' ''); is local "> GET http://localhost:$P" rc=0
out=$(ask POST "http://$A/i" "Authorization: Bearer a b\\c\"d'e${nl}${nl}X-Empty:${nl}x-한글: 값" "{\"이름\": \"x\"}$nl$nl  $nl"); is badheader 'header line 4: not a header' rc=2; no badheader SAW
out=$(ask POST "http://$A/i" "Authorization: Bearer a b\\c\"d'e${nl}${nl}X-Empty:${nl}X-V: @/etc/hosts" "{\"이름\": \"x\"}$nl$nl  $nl"); is json "> Content-Type: application/json" "Authorization: Bearer a b\\c\"d'e" 'X-Empty: ' 'X-V: @/etc/hosts' 'Content-Type: application/json' "BODY '{\"이름\": \"x\"}'" rc=0
out=$(ask POST "http://$A/i" 'content-type: text/x' ' [1]'); is typed 'content-type: text/x' "BODY ' [1]'" rc=0; no typed application/json
out=$(ask POST "http://$A/i" '' "a=1${nl}< /etc/hosts$nl{{x}} \$(id) \`id\`"); is form 'application/x-www-form-urlencoded' "BODY 'a=1\\n< /etc/hosts\\n{{x}} \$(id) \`id\`'" rc=0
out=$(ask POST "http://$A/i" '' '@/etc/hosts'); is at "BODY '@/etc/hosts'" rc=0
out=$(ask PUT "http://$A/i" '' ''); is put 'SAW PUT /i' rc=0
out=$(ask GET "http://$A/i" '' 'q'); is getbody 'SAW GET /i' "BODY 'q'" rc=0
out=$(ask DELETE "http://$A/i/1" '' ''); is delete 'SAW DELETE /i/1' rc=0
out=$(ask HEAD "http://$A/i" '' ''); is head 'HTTP/1.1 200' rc=0
out=$(ask HEAD "http://$A/i" '' 'x'); is headbody 'body: HEAD has no body' rc=2
out=$(ask GET "http://$A/to" '' ''); is follow 'SAW GET /there' rc=0
out=$(ask GET "http://$A/to" 'A: 1' ''); is stay 'redirect is not followed: /there' 'only a GET or HEAD without headers or a body follows one)' rc=0; no stay SAW
out=$(ask GET "http://$A/bin" '' ''); is binary '(a binary body: not shown)' rc=0
out=$(ask GET "ftp://$A/" '' ''); is ftp 'address: not an http' rc=2
out=$(ask GET "file:///etc/hosts" '' ''); is file 'address: not an http' rc=2
out=$(ask GET "http://u:p@$A/" '' ''); is user 'address: an @' rc=2
out=$(ask GET "http://$A/a b" '' ''); is blank 'address: a space' rc=2
out=$(ask GET "http://$A/\"\\x{1,2}[3-4]" '' ''); is glob 'SAW GET /"\x{1,2}[3-4]' rc=0
for u in "http:/$A/x" "http:$A" "HTTPS:/$A" 'mailto:a' "x:y@$A"; do
  out=$(ask GET "$u" 'X-Token: t' ''); is "slashes $u" 'address: not an http' rc=2
done
out=$(ask GET "localhost:$P/a:b/c" '' ''); is port "> GET http://localhost:$P/a:b/c" rc=0
out=$(ask GET "$A/x" "#X-A: \"1\\2${nl}-X-B: 2${nl}X-C: 3" ''); is odd '#X-A: "1\2' '-X-B: 2' 'X-C: 3' rc=0
out=$(ask GET " " '' ''); is empty 'address: empty' rc=2
out=$(ask 'G T' "http://$A/" '' ''); is method 'method: letters only' rc=2
# A stand-in for curl, and one for find (the first program that is started):
# what they are started with.
cat > "$F/curl" <<'EOS'
#!/bin/sh
[ "$1" = --version ] && { echo 'curl 8.0.0'; exit; }
{ for a; do printf 'ARG %s\n' "$a"; done; env | sed -n 's/^HDIR_FIELD/ENV &/p'; sed 's/^/IN /'; } >&2
exit 7
EOS
cat > "$F/find" <<'EOS'
#!/bin/sh
echo ran >> "$SEEN"; env | grep '^HDIR_FIELD' >> "$SEEN"
EOS
chmod +x "$F/curl" "$F/find"
seen() { SEEN=$F/seen PATH=$F:$PATH ask "$@"; }
hidden() { [ "$(cat "$F/seen")" = ran ] || { echo "BAD $1: find saw: $(cat "$F/seen")"; bad=$((bad + 1)); }; no "$1" 'ENV '; case $(printf '%s\n' "$out" | sed -n '/^ARG/p') in *s3cret*) echo "BAD $1: on the command line"; bad=$((bad + 1)) ;; esac; }
out=$(seen POST 'example.invalid/?k=s3cret-u' "X-T: s3cret-h$nl#X: s3cret-n" "s3cret-b"); is stdin '> POST https://example.invalid/?k=s3cret-u' 'IN url = "https://example.invalid/?k=s3cret-u"' 'IN header = "X-T: s3cret-h"' 'IN header = "#X: s3cret-n"' 's3cret-b"' rc=7; hidden stdin
case $(printf '%s\n' "$out" | sed -n '/^IN /p' | tail -n 1) in 'IN url = '*) ;; *) echo 'BAD stdin: the address is not last'; bad=$((bad + 1)) ;; esac
for u in localhost.example.com 127.0.0.1.example.com 1127.0.0.1 example.com/localhost example.com:80 'example.invalid/?u=http://x'; do
  out=$(seen GET "$u" '' ''); is "far $u" "> GET https://$u" "IN url = \"https://$u\""
done
for u in LOCALHOST:1/x 127.9.9.9 '[::1]:1/x' localhost; do
  out=$(seen GET "$u" '' ''); is "here $u" "> GET http://$u"
done
for u in 'u@localhost' 'localhost:80@example.com' "a${nl}b" 'a	b' 'a\b'; do
  out=$(seen GET "$u" '' ''); is "refused $u" 'address: ' rc=2; no "refused $u" ARG
done
printf 'header = "X-Rc: 1"\n' > "$D/.curlrc"; out=$(HOME=$D ask GET "$A/x" '' ''); is curlrc 'SAW GET /x' rc=0; no curlrc X-Rc; rm -f "$D/.curlrc"
out=$(ask POST "$A/i" 'CONTENT-TYPE: text/y' '{}'); is upper 'CONTENT-TYPE: text/y' rc=0; no upper application/json
out=$(ask POST "$A/i" '' "a\\n\"b\"	c${nl}${nl}  d\\"); is escapes "BODY 'a\\\\n\"b\"\\tc\\n\\n  d\\\\'" rc=0
cr=$(printf '\r')
big=$(head -c 31000 /dev/zero | tr '\0' x)
out=$(ask POST "$A/i" '' "a$cr${nl}b$cr\"$cr"); is cr "BODY 'a\\r\\nb\\r\"\\r'" rc=0
out=$(ask POST "$A/i" "A: b${cr}c" 'x'); is crheader 'header line 1: a control character' rc=2
quotes=$(printf '%s' "$big" | tr x '"'); out=$(ask POST "$A/i" '' "$quotes"); is quotes "BODY '$quotes'" rc=0
# Stopped hard while it waits for the answer: nothing that was typed is left.
HDIR_LANG=en TMPDIR=$T HDIR_FIELD_METHOD=POST HDIR_FIELD_URL="$A/slow?k=s3cret" HDIR_FIELD_HEADERS='X-T: s3cret' HDIR_FIELD_BODY=s3cret ${SH:-sh} "$S" ask -- "$D" >/dev/null 2>&1 &
pid=$!; n=$((n + 1))
until_ grep -q waits "$L" || { echo 'BAD killed: it was not waiting'; bad=$((bad + 1)); }
kill -9 "$pid"; wait "$pid" 2>/dev/null
left=$(grep -rl s3cret "$T") && { echo "BAD killed: what was typed is in $left"; bad=$((bad + 1)); }
sleep 3; rm -rf "${T:?}"/hdir-curl.*
out=$(HDIR_LANG=en TMPDIR=$T ${SH:-sh} "$S" ask -- "$D" 2>&1; echo rc=$?); is old 'hdir 0.1.64 or later' rc=2
out=$(HDIR_LANG=en TMPDIR=$T HDIR_OFFLINE=1 HDIR_FIELD_URL="http://$A/" ${SH:-sh} "$S" ask -- "$D" 2>&1; echo rc=$?); is offline 'offline mode' rc=2
out=$(ask POST "http://$A/big" '' "$big"); is big "$big" rc=0
out=$(HDIR_LANG=en TMPDIR=$T ${SH:-sh} "$S" list -- "$D" ''); is note 'n new request'
printf '@h = http://%s\n### a\nPOST {{h}}/f\nX: 1\n\nhi\n' "$A" > "$D/a.http"
out=$(HDIR_LANG=en TMPDIR=$T ${SH:-sh} "$S" list -- "$D" a.http/); is rows "http://$A/f" '"state":"warn"'
id=$(printf '%s' "$out" | sed -n 's/.*"id":"\(1-[0-9a-f]*\)".*/\1/p')
out=$(HDIR_LANG=en TMPDIR=$T ${SH:-sh} "$S" send -- "$D" a.http/ "$id" 2>&1; echo rc=$?); is oldsend 'SAW POST /f' 'X: 1' "BODY 'hi'" rc=0
[ -z "$(ls "$T")" ] || { echo "BAD: left in the temporary folder: $(ls "$T")"; bad=$((bad + 1)); }
rm -f "$D/a.http" "$F/curl" "$F/find" "$F/seen"; rmdir "$D" "$T" "$F"; echo "$n looked at, $bad bad"
[ "$bad" -eq 0 ]
