#!/bin/sh
# The verb `ask` of plugins/curl against the server beside this file:
#   python3 -I tests/curl/server.py 18997 &
#   sh tests/curl/ask.sh plugins/curl/curl.sh 18997
# Another shell: SH=dash. No request leaves this computer: `example.invalid`
# is a name that no DNS server knows.
S=$1 P=$2 bad=0 n=0
D=$(mktemp -d); T=$(mktemp -d)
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
out=$(ask GET 'example.invalid/?u=http://x' '' ''); is scheme '> GET https://example.invalid/?u=http://x' 'Could not resolve'
out=$(HDIR_LANG=en ${SH:-sh} "$S" ask -- "$D" 2>&1; echo rc=$?); is old 'hdir 0.1.64 or later' rc=2
out=$(HDIR_LANG=en HDIR_OFFLINE=1 HDIR_FIELD_URL="http://$A/" ${SH:-sh} "$S" ask -- "$D" 2>&1; echo rc=$?); is offline 'offline mode' rc=2
big=$(head -c 31000 /dev/zero | tr '\0' x); out=$(ask POST "http://$A/big" '' "$big"); is big "$big" rc=0
out=$(HDIR_LANG=en ${SH:-sh} "$S" list -- "$D" ''); is note 'n new request'
printf '@h = http://%s\n### a\nPOST {{h}}/f\nX: 1\n\nhi\n' "$A" > "$D/a.http"
out=$(HDIR_LANG=en ${SH:-sh} "$S" list -- "$D" a.http/); is rows "http://$A/f" '"state":"warn"'
id=$(printf '%s' "$out" | sed -n 's/.*"id":"\(1-[0-9a-f]*\)".*/\1/p')
out=$(HDIR_LANG=en ${SH:-sh} "$S" send -- "$D" a.http/ "$id" 2>&1; echo rc=$?); is oldsend 'SAW POST /f' 'X: 1' "BODY 'hi'" rc=0
[ -z "$(ls "$T")" ] || { echo "BAD: left in the temporary folder: $(ls "$T")"; bad=$((bad + 1)); }
rm -f "$D/a.http"; rmdir "$D" "$T"; echo "$n looked at, $bad bad"
