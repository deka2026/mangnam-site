-- ============================================================
--  망남 신활력증진사업 사이트 — 프로그램 운영(교육·행사) 스키마
--  실행 위치: Supabase(academy 재사용) > SQL Editor > New query > 전체 붙여넣기 > Run
--  실행 순서: db-schema.sql → db-auth.sql → db-helpdesk.sql → (이 파일)
--  용도: 참가 신청 접수 / 회차별 출석 / 만족도 설문 — 마을학교·건강관리실 등
--        매 프로그램 반복되는 운영 서류를 사이트에서 처리한다.
-- ============================================================

-- ------------------------------------------------------------
-- 1) mn_programs : 프로그램(교육·행사) 기본 정보
-- ------------------------------------------------------------
create table if not exists public.mn_programs (
  id           bigint generated always as identity primary key,
  title        text not null,                        -- 예: 망남 마을학교 스마트폰 교실 1기
  subproject   int  not null default 0,              -- 0=일반, 1~6=단위사업(A1~B3)
  sessions     int  not null default 1,              -- 총 회차 수 (출석부 칸 수)
  start_date   date,
  end_date     date,
  location     text,                                 -- 장소
  instructor   text,                                 -- 강사
  capacity     int,                                  -- 정원 (null=제한 없음)
  note         text,                                 -- 안내문 (공개 신청 페이지에 표시)
  status       text not null default 'open',         -- open(모집중) | closed(마감) | done(종료)
  created_by   text,
  created_at   timestamptz not null default now()
);

-- ------------------------------------------------------------
-- 2) mn_program_applicants : 참가 신청자
-- ------------------------------------------------------------
create table if not exists public.mn_program_applicants (
  id          bigint generated always as identity primary key,
  program_id  bigint not null references public.mn_programs(id) on delete cascade,
  name        text not null,
  contact     text not null,
  village     text,                                  -- 마을(행정리)
  note        text,                                  -- 요청사항
  created_at  timestamptz not null default now()
);
create index if not exists mn_pa_program_idx on public.mn_program_applicants(program_id);

-- ------------------------------------------------------------
-- 3) mn_program_attendance : 회차별 출석 (체크 시 upsert)
-- ------------------------------------------------------------
create table if not exists public.mn_program_attendance (
  id           bigint generated always as identity primary key,
  program_id   bigint not null references public.mn_programs(id) on delete cascade,
  applicant_id bigint not null references public.mn_program_applicants(id) on delete cascade,
  session_no   int not null,                         -- 1 ~ sessions
  present      boolean not null default true,
  unique (program_id, applicant_id, session_no)
);
create index if not exists mn_att_program_idx on public.mn_program_attendance(program_id);

-- ------------------------------------------------------------
-- 4) mn_program_surveys : 만족도 설문 (익명)
-- ------------------------------------------------------------
create table if not exists public.mn_program_surveys (
  id          bigint generated always as identity primary key,
  program_id  bigint not null references public.mn_programs(id) on delete cascade,
  score       int not null check (score between 1 and 5),  -- 전체 만족도
  score_content   int check (score_content between 1 and 5),   -- 내용
  score_operation int check (score_operation between 1 and 5), -- 운영·진행
  good        text,                                  -- 좋았던 점
  improve     text,                                  -- 개선할 점
  created_at  timestamptz not null default now()
);
create index if not exists mn_sv_program_idx on public.mn_program_surveys(program_id);

-- ============================================================
--  RLS — 프로그램 정보는 공개 읽기(신청 페이지용),
--        신청·설문은 누구나 등록, 명단·출석·집계는 로그인 회원만
-- ============================================================
alter table public.mn_programs           enable row level security;
alter table public.mn_program_applicants enable row level security;
alter table public.mn_program_attendance enable row level security;
alter table public.mn_program_surveys    enable row level security;

-- mn_programs : 누구나 읽기(신청·설문 페이지), 쓰기는 로그인 회원
drop policy if exists mn_pg_read  on public.mn_programs;
drop policy if exists mn_pg_write on public.mn_programs;
create policy mn_pg_read  on public.mn_programs
  for select using ( true );
create policy mn_pg_write on public.mn_programs
  for all using ( auth.role() = 'authenticated' )
  with check ( auth.role() = 'authenticated' );

-- mn_program_applicants : 누구나 신청(insert), 조회·수정·삭제는 로그인 회원
drop policy if exists mn_pa_insert on public.mn_program_applicants;
drop policy if exists mn_pa_manage on public.mn_program_applicants;
create policy mn_pa_insert on public.mn_program_applicants
  for insert with check ( true );
create policy mn_pa_manage on public.mn_program_applicants
  for all using ( auth.role() = 'authenticated' )
  with check ( auth.role() = 'authenticated' );

-- mn_program_attendance : 로그인 회원 전용
drop policy if exists mn_att_all on public.mn_program_attendance;
create policy mn_att_all on public.mn_program_attendance
  for all using ( auth.role() = 'authenticated' )
  with check ( auth.role() = 'authenticated' );

-- mn_program_surveys : 누구나 제출(insert), 집계 조회·삭제는 로그인 회원
drop policy if exists mn_sv_insert on public.mn_program_surveys;
drop policy if exists mn_sv_manage on public.mn_program_surveys;
create policy mn_sv_insert on public.mn_program_surveys
  for insert with check ( true );
create policy mn_sv_manage on public.mn_program_surveys
  for all using ( auth.role() = 'authenticated' )
  with check ( auth.role() = 'authenticated' );

-- 끝. Run 후 에러 없으면 성공.
