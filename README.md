# hdir plugins

[hdir](https://github.com/hunchulchoi/hdir)의 플러그인 저장소입니다(설치 기능은 hdir 0.1.50부터). hdir의 플러그인 창(`\ x +`)이나 `hdir plugin install <이름>`이 여기서 받아 설치합니다.

> **플러그인은 내 권한으로 도는 프로그램이고 hdir는 가두지 않습니다.** 설치는 아무것도 실행하지 않고, 처음 열 때 hdir가 실행할 명령을 모두 보이고 묻습니다. 읽어 보고 믿을 수 있는 것만 허락하세요.

| 이름 | OS | 하는 일 | 필요한 것 |
|---|---|---|---|
| `s3` | Linux, macOS, Windows | S3 버킷(AWS, MinIO, R2): 다니며 보기, 내려받기, 올리기, 삭제 | `aws` |
| `k8s-pods` | Linux, macOS | Kubernetes 파드: 로그, 자세히, 셸, 삭제 | `kubectl`, `awk` |
| `curl` | Linux, macOS, Windows | HTTP 요청 파일(.http): 패널 폴더의 .http 파일에서 요청을 골라 보내기, 응답 보기, curl 명령으로 복사, 내려받기 | `curl`(Windows는 들어 있는 `curl.exe`), 있으면 `jq` |
| `windows-services` | Windows | Windows 서비스: 보기만 | |

## `curl`: HTTP 요청 파일

VS Code의 REST Client나 IntelliJ처럼 패널 폴더의 `.http`·`.rest` 파일에 적어 둔 요청을 보냅니다.

- 창의 맨 위는 패널 폴더의 `.http`·`.rest` 파일입니다(하위 폴더는 보지 않음). Enter로 파일에 들어가면 요청이 한 줄씩 나오고, 주소는 변수를 펼친 그대로 보입니다.
- 키: `s` 보내기, `h` 응답 헤더만, `c` 응답 본문을 패널의 폴더로 내려받기(있는 파일에는 쓰지 않음), `y` curl 명령으로 복사(Windows는 PowerShell용 `curl.exe` 명령), `e` 편집(`$VISUAL`, `$EDITOR`, 없으면 vi, Windows는 메모장), `n` 폴더에 `requests.http`가 없을 때 예제가 든 새 파일. vim 프리셋에서 `h`는 hdir의 상위 폴더 키라 동작 목록(`\ a`)에서 고릅니다.
- 형식: `###`가 요청의 시작이고 뒤의 글이 이름, 그다음 첫 줄이 `메서드 주소`(메서드를 빼면 GET), 이어서 헤더, 빈 줄, 본문. `#`·`//`는 주석. `@이름 = 값`으로 변수를 정하고 `{{이름}}`으로 씁니다.

  ```http
  @host = https://example.com
  @token = abc

  ### 만들기
  POST {{host}}/items
  Authorization: Bearer {{token}}
  Content-Type: application/json

  {"name": "x"}
  ```

- **남이 쓴 파일일 수 있습니다**(받은 저장소 안의 파일). 그래서 보내기는 늘 묻고, 그 파일의 변수만 읽습니다. 환경 변수·`{{$...}}`·`http-client.env.json`, 다른 파일에서 본문 읽기(`< 파일`), 응답 처리 스크립트(`> ...`)는 하지 않고 그 요청을 오류로 보입니다. `http://`·`https://`만 보내고, 1 MiB가 넘는 파일과 링크는 열지 않으며, 한 파일의 요청은 1,000개까지 봅니다.
- **토큰을 적으면 그 파일에 비밀이 생깁니다.** `y`는 토큰까지 든 명령 전체를 복사합니다. 저장소에 올리지 마세요(`n`이 만드는 파일은 Unix에서 나만 읽는 600).
- 오프라인 모드에서는 보내지 않습니다.

## 인터넷이 없는 컴퓨터에 설치하기

1. 인터넷이 되는 컴퓨터에서 **`signed` 브랜치**를 zip으로 받습니다: <https://github.com/hunchulchoi/hdir_plugins/archive/refs/heads/signed.zip> (또는 `git clone -b signed`). main에는 서명된 목록이 없습니다.
2. 그 zip을 옮깁니다.
3. `hdir plugin install --from hdir_plugins-signed.zip s3`, 또는 hdir의 파일 패널에서 그 zip에 커서를 두고 플러그인 설치를 고릅니다.

옮기는 동안 바뀌었는지는 서명으로 검사합니다(아래).

## 검사하는 것

- `index.json`(`signed` 브랜치)이 플러그인마다 설치할 파일과 그 크기, SHA-256, 실행 비트를 적습니다. 여기 적지 않은 파일은 설치하지 않고, 하나라도 맞지 않으면 아무것도 쓰지 않습니다.
- `index.json.minisig`는 `index.json`의 서명(minisign, Ed25519)입니다. 공개 키는 hdir에 들어 있고 [`hdir_plugins.pub`](hdir_plugins.pub)에도 있습니다. 서명이 맞지 않는 목록은 hdir가 쓰지 않습니다.
- 서명은 이 저장소가 낸 목록이라는 것만 보증합니다. 플러그인이 안전하다는 보증이 아닙니다.
- 서명은 main에 올라갈 때 이 저장소의 CI가 하고, main의 파일에 `index.json`과 서명을 더해 `signed` 브랜치에 커밋합니다. hdir는 `signed`를 읽습니다. 비밀 키는 저장소의 Actions 비밀 값에만 있습니다.
- 예비 키([`hdir_plugins.standby.pub`](hdir_plugins.standby.pub))의 공개 키도 hdir에 들어 있습니다. 그 비밀 키는 저장소 주인이 인터넷에 닿지 않는 곳에 둡니다. 주 키를 잃으면 이 키로 바꿔 서명하고, 설치된 hdir는 그대로 받습니다.
- main에는 PR로만 들어갑니다(CI 통과 필요). 서명 커밋을 올리는 CI만 예외입니다.

minisign으로 직접 확인하기(`signed` 브랜치에서):

```sh
minisign -Vm index.json -p hdir_plugins.pub
```

## 플러그인을 더하거나 고치기

1. `plugins/<폴더>/`에 `plugin.toml`과 프로그램을 둡니다. 하위 폴더는 두지 않습니다. `.bat`·`.cmd`는 받지 않습니다. 형식: [hdir의 `docs/plugins.md`](https://github.com/hunchulchoi/hdir/blob/main/docs/plugins.md).
2. `hdir plugin check plugins/<폴더>`로 검사합니다.
3. `catalog.toml`에 항목을 더하거나 `version`을 올립니다.
4. `python3 tools/make-index.py --validate`로 확인하고 main에 PR을 냅니다. `index.json`은 커밋하지 않습니다. main에 들어가면 CI가 목록을 만들고, 바뀐 것이 있으면 `serial`을 올려 서명한 뒤 `signed`에 올립니다.

규격은 hdir의 [`docs/plugin-registry.md`](https://github.com/hunchulchoi/hdir/blob/main/docs/plugin-registry.md)에 있습니다.
