# YOUNA 홈페이지 — 작업 규칙

README.md를 먼저 읽을 것. 사용자는 한국어로 소통하며 비개발자이므로 설명도 한국어로, 쉽게.

- 정적 사이트(Cloudflare Pages 프로젝트 `aiyouna` + GitHub Pages, repo `vrckikyos/youna`, `main` 루트, 한 장짜리 `index.html`). 공개 주소: https://aiyouna.pages.dev/ (기존 주소 https://vrckikyos.github.io/youna/ 도 계속 열림)
- 푸시 전 반드시 `git pull --rebase` (봇이 `live.json`, `live-history.json`, `videos.json`, `reply-state.json`을 커밋함). 이 세 파일과 `reply-state.json`은 직접 편집하지 않는다.
- 한글이 들어간 `.ps1` 파일은 **UTF-8 BOM**으로 저장한다.
- 큰 디자인 변경은 공개 사이트에 올리기 전에 로컬 미리보기로 먼저 보여주고 승인받는다.
- YouTube API 키는 GitHub Secret `YOUTUBE_API_KEY`에만 둔다. 키 값을 코드·채팅에 넣지 않는다.
