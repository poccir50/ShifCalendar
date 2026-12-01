# Windows PC로 ShiftMate를 아이폰에 설치하기

첫 설치 경로는 GitHub에서 만든 아이폰용 IPA와 Windows용 AltStore Classic입니다. Mac 구매나 유료 개발자 등록 없이 **개인 Apple 계정으로 서명해 실기기에서 시험**할 수 있는 경로입니다. 먼저 아이폰의 **설정 → 일반 → 정보 → iOS 버전**에서 26.0 이상인지 확인하세요.

## 1. IPA를 아이폰의 파일 앱에 준비

1. 이 대화에서 받은 `ShiftMate-2027-unsigned.ipa`를 **파일에 저장**하세요. GitHub에서 받으려면 PC나 아이폰에서 로그인 후 아래 빌드 목록에서 초록색 성공 표시가 붙은 **ShiftMate iPhone build**를 엽니다.
2. 실행 화면 아래 **Artifacts → ShiftMate-2027-unsigned-iPhone**을 선택합니다. ZIP을 한 번 풀면 `ShiftMate-2027-unsigned.ipa`가 나옵니다. 아이폰 파일 앱에서는 ZIP을 한 번 탭하면 압축이 풀립니다.
3. Windows에서 받았다면 iCloud Drive 등을 통해 그 IPA를 아이폰 ‘파일’에 옮기세요. IPA는 그대로 선택해야 합니다.

[개발 브랜치 아이폰 빌드 목록](https://github.com/poccir50/ShifCalendar/actions/workflows/build-native-ios.yml?query=branch%3Afeature%2Fshiftmate-2027-native)

## 2. Windows에서 AltServer 설치

1. AltStore 공식 Windows 안내에 있는 링크로 **Apple 배포판 iTunes와 iCloud**를 설치합니다. 공식 안내서는 Microsoft Store판을 이미 쓰는 경우의 추가 설정도 제공합니다.
2. 같은 안내서의 **AltServer for Windows**를 내려받아 ZIP을 풀고 `Setup.exe`를 실행합니다. Windows 시작 메뉴에서 **AltServer → 관리자 권한으로 실행**합니다. 개인 네트워크 접근을 묻는 경우 홈 네트워크를 허용하세요.
3. USB로 잠금 해제한 아이폰을 연결합니다. 아이폰에서 **이 컴퓨터를 신뢰**를 누릅니다. Windows iTunes에서 기기를 선택하고 **요약 → Wi-Fi를 통해 이 iPhone 동기화 → 적용**을 선택합니다.
4. Windows 작업표시줄 오른쪽의 AltServer 마름모 아이콘 → **Install AltStore → 내 iPhone**을 선택합니다. 공식 AltServer 인증 화면에서 본인의 Apple 계정으로 인증합니다. 등록·인증 정보는 저장소나 대화로 전송할 필요가 없습니다.

[AltStore 공식 Windows 화면별 설치 안내](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)

## 3. 아이폰에서 ShiftMate 서명 및 설치

1. **설정 → 일반 → VPN 및 기기 관리**에서 본인의 개발자 계정을 선택한 뒤 **신뢰**를 승인합니다. iOS 버전에 따라 ‘프로파일 및 기기 관리’처럼 표시될 수 있습니다.
2. **설정 → 개인정보 보호 및 보안 → 개발자 모드**를 켭니다. 요청에 따라 재시동하고 잠금 해제 후 활성화를 승인합니다.
3. Windows에서 AltServer를 켜 둔 상태로 USB를 유지하거나 같은 Wi-Fi에 연결합니다. 아이폰에서 **AltStore Classic → My Apps → 왼쪽 위 +**를 누르고 준비한 IPA를 선택합니다. 로그인 요청 시 같은 Apple 계정을 사용합니다.
4. 앱 확장을 유지할지 물으면 **Keep App Extensions(확장 유지)**를 선택하세요. ShiftMate는 다시 알림을 위해 **AlarmWidget** 확장을 포함합니다. 무료 계정의 App ID가 부족하면 AltStore → My Apps → View App IDs에서 만료일을 확인하세요.
5. 홈 화면에서 **ShiftMate**를 엽니다. **알람 → 주간근무 기상 알람**을 켜고 시스템 알람 권한을 허용합니다. **설정 → 파일에서 알람음 가져오기**에서 원하는 음원을 고릅니다.

[AltStore 앱 ID와 확장 설명](https://faq.altstore.io/altstore-classic/app-ids) · [Apple 무료 계정 한도](https://developer.apple.com/help/account/basics/about-your-developer-account/)

## 4. 기본 시계 알람을 유지한 채 실기기에서 확인

| 시험 | 실행 | 합격 기준 |
| --- | --- | --- |
| 잠금·무음·집중 모드 | 무음과 평소 쓰는 집중 모드를 켠 뒤 앱에서 **15초 뒤 테스트 알람**을 누르고 바로 화면을 잠급니다. | 잠금화면에 시스템 알람과 설정한 음원이 함께 나타납니다. |
| 다시 알림과 종료 | 같은 알람에서 **다시 알림**을 누른 뒤 5분(또는 설정값) 기다립니다. 두 번째 울림에서 종료합니다. | 설정한 시간 뒤 같은 알람이 다시 울리고, 잠금화면에서 종료됩니다. |
| 앱 종료 후 작동 | 테스트를 다시 예약해 성공 안내를 확인한 뒤 앱 전환기에서 ShiftMate를 위로 밀어 종료하고 화면을 잠급니다. | 앱을 다시 실행하지 않아도 예약 시각에 소리가 납니다. |
| 일정 변경·중복 방지 | 알람 목록에 보이는 가까운 주간근무일을 휴무로 바꿉니다. 목록에서 빠지는지 보고 ‘회사표·자동 계산’으로 복귀한 뒤 두 번 새로고침합니다. | 해당일 04:50 예약이 사라졌다가 정확히 한 건만 복귀합니다. |
| 실제 출근일 | 기본 시계에 몇 분 뒤 예비 알람을 두고, 다음 주간근무일 전날 ShiftMate 목록의 날짜·04:50·음원을 확인합니다. | 해당일 04:50에 아이폰에서 직접 소리를 듣고 종료합니다. |

예약 목록이 비면 **알람 탭의 권한, 마지막 예약일, 예약 대기**를 확인하세요. 권한을 거절했다면 아이폰 **설정 → 앱 → ShiftMate**에서 알람을 허용한 뒤 앱을 다시 여세요. 테스트가 울리지 않으면 기본 시계 알람을 계속 사용하고 iOS 버전, 시스템 권한, 앱 확장 유지 여부, 기본음과 가져온 음원 각각의 테스트 결과를 확인하세요.

## 5. 무료 설치를 계속 쓰거나 장기 배포로 전환

| 방식 | 비용과 사용 기한 | 사용자에게 필요한 일 |
| --- | --- | --- |
| Windows + AltStore Classic + 무료 Apple 계정 | 무료 서명은 발급 후 7일. 개인 기기당 설치 앱 3개, 등록 App ID 10개 제한이 적용됩니다. | 7일이 지나기 전에 PC에서 AltServer를 실행하고 같은 Wi-Fi 또는 USB 상태로 AltStore → My Apps → **Refresh All**. 앱·위젯의 만료 표시를 확인합니다. |
| TestFlight | 일반 Apple Developer Program 연 US$99. 2026년 12월 1일 확인한 한국 Apple Developer 앱 내 구입 가격은 연 129,000원입니다. 베타 빌드는 업로드 후 최대 90일입니다. | 멤버십 및 인증서·프로파일 승인, App Store Connect 앱 등록, 새 서명 빌드 업로드와 정기 갱신이 필요합니다. |
| App Store | 같은 유료 멤버십과 Apple 심사가 필요합니다. 일반 배포본에는 무료 서명의 주간 갱신이나 TestFlight 빌드의 90일 기한이 적용되지 않습니다. | 실기기 검증 후 장기간 사용할 때 선택할 수 있습니다. 심사 승인이나 배포 완료는 별도 단계입니다. |

**서명 갱신과 알람 보충은 별개입니다.** 무료 설치는 매주 **Refresh All**로 서명을 갱신하고, 이어서 **ShiftMate → 알람**을 한 번 열어 다음 날짜까지 예약됐는지 확인하세요. 같은 계정으로 업데이트하고, 앱을 지우기 전에는 앱 설정에서 백업하세요. 공개 저장소의 표준 GitHub Actions macOS 러너 사용은 무료입니다.

[AltStore 갱신](https://faq.altstore.io/altstore-classic/your-altstore) · [Apple 멤버십 비용](https://developer.apple.com/kr/programs/enroll/) · [한국 App Store 멤버십 가격](https://apps.apple.com/kr/app/apple-developer/id640199958) · [TestFlight 테스트 기한](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) · [GitHub Actions 요금](https://docs.github.com/en/actions/concepts/billing-and-usage)
