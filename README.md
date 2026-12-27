<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="logo/pairtone-logo-white.svg">
    <img src="logo/pairtone-logo-black.svg" alt="Pairtone" width="420">
  </picture>
</p>

<p align="center">친구랑 사진 한 장을 실시간으로 같이 보정하는 앱</p>

## Pairtone은

- **같이 보정해요.** 친구의 커서와 수정이 내 화면에 바로 보여요.
- **원본 그대로 저장해요.** 보정한 사진을 원본 해상도로 받아요.
- **안드로이드와 iOS**를 목표로 Flutter로 만들고 있어요.

아직 개발 중이에요. 서버는 인터넷에 올리지 않아서, 지금은 직접 켜서 써요.

## 기능

- **친구:** 아이디로 등록하고 바로 불러요. 친구가 아니면 링크나 방 코드로 들어와요.
- **피부 7가지, 얼굴 모양 28가지, 메이크업 7가지:** 얼굴, 눈, 눈썹, 코, 입을 따로 바꿔요.
- **터치 보정 9가지:** 밀기, 잡티 지우기, 매끈하게, 밝게, 음영, 하얗게, 보송하게, 또렷하게, 지우개. 얼굴이 없는 사진에도 써요.
- **색 11가지, 필터 8가지, 자르기**
- **AI:** 기기 안에서 얼굴을 찾아(ML Kit) 피부, 빛, 색을 자동으로 맞춰요. 사진을 AI 회사로 보내지 않아요.
- **7일 뒤 삭제:** 7일 동안 아무도 안 연 사진은 서버에서 지워요. 누가 열면 다시 7일이고, 남은 날짜는 홈에 보여요.
- **사진 가리기:** 홈에서는 사진을 흐리게 가려 둬요. 눈 버튼을 누르면 보이고, 고른 대로 기억해요.

얼굴 보정은 가장 크게 나온 한 사람에게만 걸려요. 터치 보정은 사진 한 장에 300획까지예요.

## 폴더

- `app/` Flutter 앱
- `server/` 실시간 서버(Node 20 이상). 사진과 친구 목록은 `server/data/`에 저장하고, 보관 기간은 `server.js`의 `KEEP`이에요.
- `logo/` 로고

## 실행

```powershell
cd server; npm install; npm start
```

켜지면 `같은 와이파이 친구: http://192.168.x.x:4870` 주소가 나와요. 앱을 처음 켤 때 "서버 주소"에 넣어요.
`npm start -- --local`로 켜면 이 컴퓨터에서만 접속돼요. 에뮬레이터에서는 `10.0.2.2:4870`이에요.

```powershell
cd app; flutter build apk --release --target-platform android-arm64
```

서버를 인터넷에 올린 뒤에는 `--dart-define=SERVER=https://주소`를 붙이면 앱이 주소를 묻지 않아요.

테스트는 `server`에서 `npm test`, `app`에서 `flutter test`예요. `dev`나 `main`으로 PR을 올리면 깃허브 액션이 테스트와 안드로이드 빌드를 자동으로 돌려요.

## 로고

![Pairtone 로고](logo/overview.png)

p와 뒤집힌 p(d)가 동그라미 하나를 같이 써요. 둘이 사진 한 장을 같이 만진다는 뜻이에요.

| 쓰는 곳 | 밝은 배경 | 어두운 배경 |
|---|---|---|
| 그림 + 이름 | [SVG](logo/pairtone-logo-black.svg) · [PNG](logo/pairtone-logo-black-2000.png) | [SVG](logo/pairtone-logo-white.svg) · [PNG](logo/pairtone-logo-white-2000.png) |
| 그림만 | [SVG](logo/pairtone-symbol-black.svg) · [PNG](logo/pairtone-symbol-black-1024.png) | [SVG](logo/pairtone-symbol-white.svg) · [PNG](logo/pairtone-symbol-white-1024.png) |

앱 아이콘은 두 가지예요.

- 검정 바탕: [SVG](logo/pairtone-appicon-black.svg) · [PNG](logo/pairtone-appicon-black-1024.png)
- 흰 바탕: [SVG](logo/pairtone-appicon-white.svg) · [PNG](logo/pairtone-appicon-white-1024.png)

색은 검정 `#111111`과 흰색 `#ffffff`만 써요. 늘리거나 기울이거나 다른 색을 입히지 않아요.

<details>
<summary>처음에 그린 시안 6개</summary>

![로고 시안 6개](logo/concepts.png)

파일은 [`logo/concepts`](logo/concepts)에 있어요.

</details>

## 글꼴

앱 글꼴과 로고의 이름 글자는 [Pretendard](https://github.com/orioncactus/pretendard)(SIL Open Font License 1.1)예요. 로고는 글자를 도형으로 바꿨어요.
