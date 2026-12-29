# NotchPlay 배포

[Tools/release.conf](Tools/release.conf)에서 정식 식별자, 버전, 빌드 번호를 관리합니다. 현재 배포 후보는 1.0.0 (1)이며 Apple Silicon과 macOS 14 이상을 대상으로 합니다. 다음 빌드부터 build_number를 올리세요.

| 명령 | 앱 식별자 | 결과 |
|---|---|---|
| `./build.sh --run` | local.notchplay.desktop | 이 Mac의 개발용 앱 설치와 ZIP 생성 |
| `./release.sh --preview` | com.notchplay.desktop.preview | 로컬 서명 DMG와 SHA-256, dist/preview |
| `./release.sh --check` | com.notchplay.desktop | Developer ID와 Apple 공증 프로필 확인 |
| `./release.sh --notarize` | com.notchplay.desktop | Apple 제출, 승인 후 티켓 첨부 및 검증, dist/release |

## 로컬 확인

프로젝트 루트에서 `./release.sh --preview`를 실행합니다. 로컬 서명 키가 필요합니다. LOCAL-ONLY 파일은 이 Mac에서 검증할 때만 사용하세요. 외부 공유 대상에서 제외합니다. DMG를 열고 NotchPlay.app과 Applications 링크를 확인합니다. 기존 설치본을 보존하려면 덮어쓰지 마세요. 브라우저 연결 주소는 개발용 `notchplay-dev://play`, 미리보기 `notchplay-preview://play`, 정식 `notchplay://play`로 구분합니다.

## 정식 배포 준비

1. Xcode를 선택한 Mac에서 키체인에 Developer ID Application 인증서와 그 개인 키가 있는지 `security find-identity -v -p codesigning`으로 확인합니다.
2. 아래 첫 명령으로 Apple 공증 자격 증명을 키체인에 한 번 저장합니다. 비밀 정보는 터미널의 대화형 프롬프트에 입력합니다. 서명할 인증서는 첫 단계에서 확인한 전체 이름을 입력합니다. 프로필 이름은 예시이며 키체인에 저장한 이름과 일치해야 합니다.
3. 사전 검사를 통과한 뒤 Apple로 DMG를 전송할 때만 마지막 명령을 실행합니다.

```bash
export NOTARY_PROFILE="example-notary-profile"
xcrun notarytool store-credentials "$NOTARY_PROFILE"
printf '%s' 'Developer ID Application 인증서 전체 이름 > '
IFS= read -r DEVELOPER_ID
export DEVELOPER_ID
./release.sh --check
./release.sh --notarize
```

공증은 서명한 DMG 한 개를 Apple에 제출합니다. 빌드 중 출력되는 .build/package.* 폴더에 제출 결과가 저장됩니다. 거절되면 notary.json 및 notary-log.json을 확인합니다. 연결이 끊겼다면 제출 ID로 `xcrun notarytool info 제출ID --keychain-profile "$NOTARY_PROFILE"`을 확인합니다. 승인 후 DMG에 티켓을 첨부하고, 이미지 및 마운트한 앱의 서명과 Gatekeeper 판정을 검사합니다. 모든 검사에 통과한 파일만 dist/release 하위에 남습니다. 웹사이트 업로드는 별도 단계입니다.

## 공개 전 점검

- 공개 저장소에는 소스, 빌드에 필요한 아이콘과 샘플 영상, 문서, LICENSE와 NOTICE를 포함합니다. 서명 키, 키체인 파일, 공증 응답, 서명된 앱과 DMG는 소스에서 제외합니다.
- 최초 커밋 전에 `git var GIT_AUTHOR_IDENT`와 `git var GIT_COMMITTER_IDENT`를 로컬에서 확인하세요. 이름과 이메일은 커밋에 기록됩니다. 필요하면 이 저장소에만 공개용 표시 이름과 GitHub 비공개 이메일 주소를 설정하세요.
- 개인 Developer ID로 서명한 배포 파일은 인증서에서 개발자 이름과 팀 ID를 확인할 수 있습니다. 소스 공개와 바이너리 배포는 별도로 결정하세요.
- 앱에 동봉한 `Contents/Resources/LICENSE`와 `NOTICE`를 확인하세요. 동봉 이전에 빌드한 파일을 배포할 때는 두 문서를 함께 제공하세요. 서명된 앱에 직접 파일을 추가하면 서명 검증에 실패합니다.

## 배포 전 점검

- 결과 폴더에서 `shasum -a 256 -c *.dmg.sha256`을 실행합니다. 깨끗한 테스트 Mac에서 브라우저로 내려받은 DMG를 열고 앱을 Applications에 복사하여 실행합니다.
- 개발용에서 정식으로 바꾸면 앱 식별자와 서명이 달라집니다. 처음에는 설정과 손쉬운 사용 권한, 로그인 항목을 다시 확인합니다. 이전 평문 북마크를 삭제하고 정식 앱에서 북마크를 다시 등록하세요. 다른 앱이 연결 주소를 처리하면 등록이 차단되는지 확인하세요.
- 이후 정식 업데이트에서는 같은 팀과 식별자를 유지합니다. 기존 정식 앱의 설정, 자동 부착, 권한 유지 및 브라우저 연결을 실제로 점검합니다. Tools/check-update.sh는 로컬 개발용 서명 전용입니다.

[Apple 공증 안내](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
