# YOUNA 홈페이지

AI 스트리머 유나의 공식 홈페이지. GitHub Pages(`main` 루트)로 공개: https://vrckikyos.github.io/youna/

## 자동으로 돌아가는 것
| 무엇 | 어떻게 | 파일 |
|---|---|---|
| LIVE 표시 | GitHub Actions가 약 10분마다 치지직 확인 → `live.json`. 열려 있는 페이지는 2분마다 Cloudflare 워커(astera-live)로 바로 확인 | `scripts/update-live.ps1`, `.github/workflows/update-live.yml` |
| 방송 기록 | 방송 시작·종료 시각을 `live-history.json`에 쌓음 | 위와 같음 |
| 유튜브 롱폼·숏츠 | 하루 5번(12:17, 12:47, 18:17, 23:17, 23:47) 유튜브 확인 → `videos.json` | `scripts/update-videos.ps1`, `.github/workflows/update-videos.yml` |
| 유나에게 가르쳐 주기 | 구글 Apps Script(구글 시트)에 저장 | `index.html` 안의 `API` 주소 |

- 채널 정보는 `channels.json` (치지직 채널 ID, 유튜브 채널 ID).
- `live.json`, `live-history.json`, `videos.json`은 봇이 만드는 파일이라 직접 고치지 않는다.
- 저장소 Settings → Secrets and variables → Actions 에 `YOUTUBE_API_KEY`를 넣으면 모든 영상을 가져온다. 없으면 최근 15개만.
- 이미지: `img/youna_full.png`(전신), `img/youna_bust.png`(상반신·공유 이미지·아이콘).
