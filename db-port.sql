-- ============================================================
--  망남 신활력증진사업 사이트 — 어항·항만시설 개선 지원신청 스키마
--  실행 위치: Supabase(academy 재사용) > SQL Editor > New query > 전체 붙여넣기 > Run
--  실행 순서: db-schema.sql → db-auth.sql → db-helpdesk.sql → db-programs.sql → (이 파일)
--  용도: 주민이 어항재생·항만시설 개선 수요를 접수하면(공개),
--        앵커조직이 관련 지원사업 매칭·검토·처리하는 창구.
-- ============================================================

create table if not exists public.mn_port_requests (
  id            bigint generated always as identity primary key,
  name          text not null,                        -- 신청인
  contact       text not null,                        -- 연락처
  village       text,                                 -- 마을(행정리)
  category      text not null,                        -- 시설 분류 (선착장, 방파제, 안전시설 등)
  location      text,                                 -- 시설 위치 (예: 망남항 물양장 동측)
  current_state text not null,                        -- 현황·문제점
  request       text not null,                        -- 개선 요청 내용
  effect        text,                                 -- 기대 효과
  matched       jsonb not null default '[]'::jsonb,   -- 안내된 지원사업 id 목록
  status        text not null default 'new',          -- new(접수) | review(검토중) | done(처리완료) | hold(보류)
  staff_note    text,                                 -- 담당자 메모 (처리 경과)
  created_at    timestamptz not null default now()
);

alter table public.mn_port_requests enable row level security;

-- 누구나 접수(insert), 조회·상태 변경·삭제는 로그인 회원만
drop policy if exists mn_port_insert on public.mn_port_requests;
drop policy if exists mn_port_manage on public.mn_port_requests;
create policy mn_port_insert on public.mn_port_requests
  for insert with check ( true );
create policy mn_port_manage on public.mn_port_requests
  for all using ( auth.role() = 'authenticated' )
  with check ( auth.role() = 'authenticated' );

-- 끝. Run 후 에러 없으면 성공.
