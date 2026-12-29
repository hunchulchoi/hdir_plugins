# hdir plugins

[hdir](https://github.com/hunchulchoi/hdir)의 플러그인 저장소입니다(설치 기능은 hdir 0.1.49부터). hdir의 플러그인 창(`\ x +`)이나 `hdir plugin install <이름>`이 여기서 받아 설치합니다.

> **플러그인은 내 권한으로 도는 프로그램이고 hdir는 가두지 않습니다.** 설치는 아무것도 실행하지 않고, 처음 열 때 hdir가 실행할 명령을 모두 보이고 묻습니다. 읽어 보고 믿을 수 있는 것만 허락하세요.

| 이름 | OS | 하는 일 | 필요한 것 |
|---|---|---|---|
| `s3` | Linux, macOS, Windows | S3 버킷(AWS, MinIO, R2): 다니며 보기, 내려받기, 올리기, 삭제 | `aws` |
| `k8s-pods` | Linux, macOS | Kubernetes 파드: 로그, 자세히, 셸, 삭제 | `kubectl`, `awk` |
| `windows-services` | Windows | Windows 서비스: 보기만 | |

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
