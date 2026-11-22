# FolderDownload

Windows PC와 Android 폰 사이에서 폴더와 파일을 케이블 없이 같은 Wi-Fi(LAN)로 주고받는 앱입니다. 처음 연결할 때 QR 코드를 한 번 스캔하면 됩니다.

## 주요 기능

- **QR 페어링**: Windows 앱에 표시된 QR을 Android 앱으로 스캔해 연결합니다. 한 번 연결한 기기는 신뢰 기기로 저장되어 다음부터 목록에서 바로 연결됩니다.
- **폴더 전송**: PC의 폴더를 폰으로 가져옵니다. 하위 폴더와 빈 폴더까지 구조를 그대로 복사합니다.
- **파일 선택 전송**: 폴더 대신 원하는 파일만 골라 보낼 수 있습니다.
- **폰 → PC 전송**: 폰에서 고른 폴더나 파일을 PC로 보냅니다.
- **무결성 검증**: 파일마다 SHA-256으로 확인하고, 불일치하면 1회 재전송합니다.
- **충돌 처리**: 같은 파일은 건너뛰고, 내용이 다르면 사본으로 저장합니다.
- **진행률과 결과 요약**: 전체 진행, 속도, 현재 파일, 성공/건너뜀/실패 목록을 보여 줍니다.
- **끊김 감지**: 연결이 끊기면 안내하고 임시 파일을 정리합니다. 다시 연결하면 받은 파일은 건너뜁니다.

## 개인정보와 권한

- 계정, 서버, 광고, 분석이 없습니다. 모든 통신은 같은 LAN 안의 두 기기 사이에서만 이루어지며, 개발자 서버로 전송되는 데이터는 없습니다.
- Android 권한
  - `CAMERA`: 페어링 QR 스캔에만 사용합니다.
  - `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`: LAN 연결과 연결 실패 원인 안내에 사용합니다.
  - `WAKE_LOCK`: 전송 중 화면 꺼짐을 방지합니다.
- 저장소 접근은 광범위한 저장소 권한 없이 Android의 Storage Access Framework(폴더/파일 선택 창)로만 처리합니다.

## 구성

```
app/             Flutter 앱(Windows, Android), Android는 Kotlin SAF 브리지 포함
packages/fd_core 프로토콜, 전송, 스캔 등 공용 Dart 패키지
docs/            기획서, 설계서, 테스트 설계서, 검증 결과서
```

## 빌드

Flutter 3.50 이상이 필요합니다.

```
cd app
flutter pub get
flutter run -d windows        # Windows
flutter build apk --release   # Android
```

`v*` 태그를 push하면 GitHub Actions가 Android APK와 Windows zip을 빌드해 Release에 올립니다.
Android 릴리스 서명은 `android/key.properties`(저장소에 포함하지 않음)를 사용합니다.

## 문서

- [기획서](docs/FolderDownload_기획서.md)
- [설계서](docs/FolderDownload_설계서.md)
- [테스트 설계서](docs/FolderDownload_테스트설계서.md)
