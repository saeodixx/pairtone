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

아직 개발 중이에요. 서버는 내 컴퓨터에서 직접 켜거나, [무료로 인터넷에 올려서](#서버를-인터넷에-올리기) 써요.

## 기능

- **로그인:** 카카오나 Google로 들어오면 폰을 바꿔도 친구 목록이 그대로예요. 로그인 없이 시작해도 돼요. [켜는 방법](#카카오와-google-로그인-켜기)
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
- `server/` 실시간 서버(Node 20 이상). 사진과 친구 목록은 `server/data/`나 Supabase에 저장하고, 보관 기간은 `server.js`의 `KEEP`이에요.
- `render.yaml` 서버를 Render에 올리는 설정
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

테스트는 `server`에서 `npm test`, `app`에서 `flutter test`예요. `dev`나 `main`으로 PR을 올리면 깃허브 액션이 테스트와 안드로이드 빌드를 자동으로 돌려요.

## 서버를 인터넷에 올리기

두 곳을 무료로 써요. **Render**는 서버를 켜 두고, **Supabase**는 사진과 친구 목록을 보관해요. Render 무료 서버는 쉴 때 파일이 지워져서 보관할 곳이 따로 있어야 해요.

1. [Supabase](https://supabase.com)에서 새 프로젝트를 만들어요. 지역은 Singapore로 골라요. Render 서버와 가까워야 빨라요.
2. 왼쪽 SQL Editor에 [`server/supabase.sql`](server/supabase.sql)을 통째로 붙여넣고 Run을 눌러요.
3. Settings > API Keys에서 `sb_secret_`으로 시작하는 열쇠를, 프로젝트 화면에서 `https://….supabase.co` 주소를 확인해요.
4. [Render](https://render.com)에서 New > Blueprint를 누르고 이 저장소와 `render.yaml`이 있는 브랜치를 골라요. `SUPABASE_URL`과 `SUPABASE_SECRET_KEY`를 물으면 3번 값을 넣어요.
5. 켜지면 나오는 `https://….onrender.com` 주소를 앱의 "서버 주소"에 넣어요. 빌드할 때 `--dart-define=SERVER=https://주소`를 붙이면 앱이 주소를 묻지 않아요.

secret 열쇠는 모든 사진과 친구 목록을 읽고 지울 수 있어요. 앱, 깃허브, 대화창에 넣지 않아요. 새어 나갔으면 Supabase에서 새로 만들고 예전 것은 지워요.

올리기 전에 내 컴퓨터에서 Supabase만 붙여 볼 수도 있어요. `server/.env.example`을 `server/.env`로 복사해 채우고 켜요.

```powershell
cd server; node --env-file=.env server.js --local
```

무료라서 생기는 한도예요.

- 15분 동안 아무도 안 쓰면 서버가 쉬어요. 다음에 처음 여는 사람은 1분쯤 기다려요.
- Supabase는 7일 동안 거의 안 쓰면 멈춰요. 메일이 오고, Supabase 화면에서 다시 켜요.
- 사진 한 장은 50MB, 모두 합쳐 1GB까지예요. 한꺼번에 올리는 사진은 3장까지 받아요.
- 사진을 주고받는 양은 Render와 Supabase 모두 한 달에 5GB까지예요. 4MB 사진 한 장을 둘이 열면 Render에서 12MB쯤 써서, 한 달에 400장 남짓이에요. 넘으면 Render가 다음 달까지 서버를 멈춰요. Render에 카드를 등록해 두었으면 멈추지 않고 요금(1GB에 $0.15)이 나와요.
- 새 버전을 올리는 1분쯤은 예전 서버와 새 서버가 같이 떠 있어서, 그때 바꾼 친구 목록이나 보정이 되돌아갈 수 있어요.
- 서버 주소를 아는 사람은 누구나 등록할 수 있어요.

## 카카오와 Google 로그인 켜기

로그인은 없어도 앱을 쓸 수 있어요. 켜 두면 폰을 바꾸거나 앱을 지워도 같은 아이디로 돌아와요. 지금은 안드로이드에서만 돼요.

먼저 위의 "서버를 인터넷에 올리기"를 끝내요. 아래에서 `내프로젝트`는 `https://….supabase.co`의 `….` 자리예요. 둘 중 하나만 켜도 돼요.

**1. 돌아올 주소 (둘 다 필요해요)**

Supabase의 Authentication > URL Configuration > Redirect URLs에 `pairtone://login`을 넣어요. 빠뜨리면 로그인한 뒤 앱으로 돌아오지 않아요.

**2. 카카오**

1. [Kakao Developers](https://developers.kakao.com)에서 앱을 만들어요.
2. 카카오 로그인을 켜고, Redirect URI에 `https://내프로젝트.supabase.co/auth/v1/callback`을 넣어요.
3. 앱 > 일반 > 비즈니스 정보에서 개인 개발자 비즈 앱으로 바꿔요. Supabase가 이메일도 함께 요청하는데, 이메일 동의는 비즈 앱만 켤 수 있어요. 본인인증이 필요해요.
4. 동의항목에서 닉네임, 프로필 사진, 카카오계정(이메일)을 켜요. 이메일은 "선택 동의"로 둬요.
5. Supabase의 Authentication > Providers > Kakao를 켜고, Client ID에는 REST API 키를, Client Secret에는 카카오 로그인의 Client Secret을 넣어요. "Allow users without an email"도 켜요.

**3. Google**

1. [Google Cloud Console](https://console.cloud.google.com)에서 프로젝트를 만들고 OAuth 동의 화면을 채워요.
2. OAuth 클라이언트 ID를 "웹 애플리케이션"으로 만들어요. 안드로이드가 아니에요. 승인된 리디렉션 URI에 `https://내프로젝트.supabase.co/auth/v1/callback`을 넣어요.
3. 나온 Client ID와 Client Secret을 Supabase의 Authentication > Providers > Google에 넣고 켜요.

**4. 버튼이 보이게 빌드하기**

켠 것만 `LOGIN`에 적어요. 적지 않으면 버튼이 나오지 않아요.

```powershell
cd app; flutter build apk --release --target-platform android-arm64 --dart-define=SERVER=https://주소 --dart-define=LOGIN=kakao,google
```

카카오와 Google의 Client Secret은 Supabase 화면에만 넣어요. 앱, 깃허브, Render에는 넣지 않아요.

이미 아이디가 있으면 친구 화면 > 내 프로필에서 로그인을 연결해요. 로그인 하나는 아이디 하나에만 연결돼요. 로그인하는 도중에 서버가 다시 켜지면 처음부터 다시 로그인해야 해요.

계정을 등록하기 전에 에뮬레이터에서 흐름만 볼 수도 있어요. `server`에서 `node fake/run.js`를 켜고, 화면에 나온 두 번호로 `adb reverse tcp:번호 tcp:번호`를 한 번씩 해요. 앱은 `--dart-define=SERVER=http://127.0.0.1:4871 --dart-define=LOGIN=kakao,google`로 디버그 빌드해요. 진짜 카카오와 Google 대신 가짜 로그인 화면이 떠요.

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
