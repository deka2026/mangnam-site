# 망남항 어촌신활력증진사업 사이트

완도군 망남마을 어촌신활력증진사업(해양수산부, 2023~2026)의 공개 홍보 + 업무 시스템.

- **시행**: 완도군 · **운영(앵커조직)**: 사회혁신교육원 사회적협동조합
- **데이터**: Supabase (로그인·DB·사진저장·RLS)

## 구성

| 파일 | 역할 |
|---|---|
| `index.html` | 공개 프론트 — 사업소개, 추진전략(단위사업 6개), 사업소식 게시판, 문의창 |
| `admin.html` | 로그인/회원가입(승인제) + 대시보드 (회원관리·문의함·개선의견 — 최고관리자) |
| `report.html` | 사업결과보고 작성 → AI 검수 → 임시저장/게시 (사진 업로드 포함) |
| `monthly-personal.html` | 개인별 월간 사업실적 (임시저장·최종저장) |
| `monthly-subproject.html` | 단위사업 6개별 월간 사업실적 (임시저장·최종저장) |
| `monthly-report.html` | 월간보고 취합 — 단위사업·개인 실적 자동 취합 → 한글(HWPX) 보고서 초안 다운로드, AI 종합요약(선택) |
| `programs.html` | 프로그램 운영 관리(로그인) — 교육·행사 등록, 신청자 명단, 회차별 출석, 설문 집계, 출석부·설문결과 hwpx, 수료증 A4 인쇄 |
| `program.html` | 공개 신청·설문 페이지 — `?id=N` 참가 신청, `?id=N&mode=survey` 익명 만족도 설문 (링크 공유형) |
| `port-request.html` | 어항·항만시설 개선 지원신청(공개) — 원하는 개선 내용 입력 → 지원사업 안내(매칭+AI) → 신청서 hwpx + 사이트 접수 |
| `port-requests.html` | 어항시설 개선 접수함(로그인) — 상태·처리 메모 관리, 개별 신청서·접수대장 hwpx |
| `port-policy-data.js` | 어항·항만시설 지원사업 지식베이스 (분류·키워드 매칭) |
| `helpdesk.html` | 이나라도움 도우미 — e나라도움 매뉴얼 기반 상담(AI 자연어 답변 지원), 문답 자동 축적·검색 |
| `manual-data.js` | e나라도움 보조사업자 매뉴얼(기획재정부) 48개 섹션 지식베이스 |
| `hwpx-lib.js` | 마크다운 → 한글(HWPX) 브라우저 변환 라이브러리 (`tools/make-hwpx-lib.py`가 생성 — 직접 수정 금지) |
| `supabase/functions/mn-ai/` | 공용 AI Edge Function — review(보고서 검수)·helpdesk(자연어 답변)·summary(월간 종합요약) |
| `db-*.sql` | Supabase 스키마 (테이블·RLS·스토리지) — 실행 순서: schema → auth → helpdesk → programs → port |

## 권한 구조

- 프론트(index)는 전부 공개, 백엔드 페이지는 **로그인 + 최고관리자 승인** 필요
- 회원가입 → `mn_members` 승인 대기 → 최고관리자 승인 후 로그인 가능
- DB 쓰기 권한은 RLS로 승인회원(`mn_is_member()`)에게만 부여

> 참고: HTML에 포함된 Supabase publishable key는 공개용으로 설계된 키이며, 데이터 보호는 RLS가 담당한다.

## AI 연결 (Edge Function `mn-ai`)

프런트 5곳(`report.html` 검수·홍보문안 / `helpdesk.html` 자연어 답변 / `monthly-report.html` 종합요약 /
`port-request.html` 주민 안내·문안 다듬기)이 `sb.functions.invoke('mn-ai', ...)`로 호출한다.
함수가 미배포·키 미설정이면 각 페이지는 기존 동작(안내 문구·매뉴얼 발췌·요약 없는 초안)으로 자동 폴백하므로 사이트는 그대로 쓸 수 있다.
모드별 권한: `port`·`portdoc`은 주민용 공개(비로그인, 입력 길이 제한), 나머지는 로그인+승인회원 전용.

배포 절차 (서버 담당):

```bash
supabase secrets set ANTHROPIC_API_KEY=sk-ant-...   # 키 설정
supabase functions deploy mn-ai                      # 배포 (JWT 검증 기본값 유지)
```

호출 권한은 함수 내부에서 로그인 + `mn_members` 승인 회원인지 다시 확인한다.
