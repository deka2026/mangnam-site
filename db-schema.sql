-- ============================================================
--  망남 신활력증진사업 사이트 — DB 스키마
--  실행 위치: Supabase(academy 재사용) > SQL Editor > New query > 전체 붙여넣기 > Run
--  테이블 접두사 mn_ = 망남(Mangnam). academy 기존 테이블과 섞이지 않게 분리.
-- ============================================================

-- ------------------------------------------------------------
-- 0) 관리자 판별 함수 확인용 (academy에 이미 있으면 이 블록은 건너뜀)
--    is_admin() 이 없다는 오류가 나면 아래 주석을 풀어서 한 번만 실행하세요.
-- ------------------------------------------------------------
-- create or replace function public.is_admin()
-- returns boolean language sql security definer stable as $$
--   select exists (
--     select 1 from public.profiles
--     where email = (auth.jwt() ->> 'email') and role = 'admin'
--   );
-- $$;


-- ------------------------------------------------------------
-- 1) mn_reports : 사업결과보고 = 공개 블로그 게시판 글
-- ------------------------------------------------------------
create table if not exists public.mn_reports (
  id           bigint generated always as identity primary key,
  title        text not null,                       -- 제목
  subproject   int  not null default 0,             -- 0=일반/전체, 1~6=단위사업 번호(A1~A3,B1~B3)
  content      text not null default '',            -- 본문(AI 검수 후 최종본)
  photos       jsonb not null default '[]'::jsonb,  -- 사진 URL 배열
  status       text not null default 'published',   -- draft(임시) | published(게시)
  author_email text,                                -- 작성자
  created_at   timestamptz not null default now()
);

-- ------------------------------------------------------------
-- 2) mn_inquiries : 공개 문의창 (문의자, 연락처, 내용)
-- ------------------------------------------------------------
create table if not exists public.mn_inquiries (
  id         bigint generated always as identity primary key,
  name       text not null,                          -- 문의자
  contact    text not null,                          -- 연락처
  message    text not null default '',               -- 문의 내용(선택)
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------------
-- 3) mn_monthly_personal : 개인별 월간 사업실적
--    한 사람이 한 달에 1건 (임시저장 → 최종저장)
-- ------------------------------------------------------------
create table if not exists public.mn_monthly_personal (
  id         bigint generated always as identity primary key,
  user_email text not null,                          -- 로그인 사용자 이메일
  user_name  text,                                   -- 표시용 이름
  year       int  not null,
  month      int  not null,
  content    jsonb not null default '{}'::jsonb,      -- 실적 항목(자유 구조)
  status     text not null default 'temp',            -- temp(임시) | final(최종)
  updated_at timestamptz not null default now(),
  unique (user_email, year, month)
);

-- ------------------------------------------------------------
-- 4) mn_monthly_subproject : 단위사업(6개)별 월간 사업실적
--    단위사업 1건이 한 달에 1건 (임시저장 → 최종저장)
-- ------------------------------------------------------------
create table if not exists public.mn_monthly_subproject (
  id           bigint generated always as identity primary key,
  subproject   int  not null,                         -- 1~6 (A1~A3, B1~B3)
  year         int  not null,
  month        int  not null,
  content      jsonb not null default '{}'::jsonb,
  status       text not null default 'temp',           -- temp | final
  author_email text,
  updated_at   timestamptz not null default now(),
  unique (subproject, year, month)
);


-- ============================================================
--  RLS(행 수준 보안) — 공개읽기 / 작성은 로그인·관리자만
-- ============================================================
alter table public.mn_reports            enable row level security;
alter table public.mn_inquiries          enable row level security;
alter table public.mn_monthly_personal   enable row level security;
alter table public.mn_monthly_subproject enable row level security;

-- ---- mn_reports : 게시글은 누구나 읽기(게시 상태만), 쓰기·수정·삭제는 로그인 사용자
drop policy if exists mn_reports_read   on public.mn_reports;
drop policy if exists mn_reports_write  on public.mn_reports;
create policy mn_reports_read  on public.mn_reports
  for select using ( status = 'published' or auth.role() = 'authenticated' );
create policy mn_reports_write on public.mn_reports
  for all using ( auth.role() = 'authenticated' )
  with check ( auth.role() = 'authenticated' );

-- ---- mn_inquiries : 문의는 누구나 등록(insert), 조회·삭제는 관리자만
drop policy if exists mn_inquiries_insert on public.mn_inquiries;
drop policy if exists mn_inquiries_admin  on public.mn_inquiries;
drop policy if exists mn_inquiries_del    on public.mn_inquiries;
create policy mn_inquiries_insert on public.mn_inquiries
  for insert with check ( true );
create policy mn_inquiries_admin on public.mn_inquiries
  for select using ( is_admin() );
create policy mn_inquiries_del on public.mn_inquiries
  for delete using ( is_admin() );

-- ---- mn_monthly_personal : 로그인 사용자는 조회 가능, 본인 행만 쓰기(관리자는 전부)
drop policy if exists mn_mp_read  on public.mn_monthly_personal;
drop policy if exists mn_mp_write on public.mn_monthly_personal;
create policy mn_mp_read  on public.mn_monthly_personal
  for select using ( auth.role() = 'authenticated' );
create policy mn_mp_write on public.mn_monthly_personal
  for all using (
    is_admin() or user_email = (auth.jwt() ->> 'email')
  ) with check (
    is_admin() or user_email = (auth.jwt() ->> 'email')
  );

-- ---- mn_monthly_subproject : 로그인 사용자 조회·작성 (관리자는 전부)
drop policy if exists mn_ms_read  on public.mn_monthly_subproject;
drop policy if exists mn_ms_write on public.mn_monthly_subproject;
create policy mn_ms_read  on public.mn_monthly_subproject
  for select using ( auth.role() = 'authenticated' );
create policy mn_ms_write on public.mn_monthly_subproject
  for all using ( auth.role() = 'authenticated' )
  with check ( auth.role() = 'authenticated' );


-- ============================================================
--  사진 저장소(Storage) — 공개 읽기 버킷 mn-photos
-- ============================================================
insert into storage.buckets (id, name, public)
values ('mn-photos', 'mn-photos', true)
on conflict (id) do nothing;

-- 버킷 정책: 누구나 읽기, 로그인 사용자만 업로드/삭제
drop policy if exists mn_photos_read   on storage.objects;
drop policy if exists mn_photos_upload on storage.objects;
drop policy if exists mn_photos_del    on storage.objects;
create policy mn_photos_read on storage.objects
  for select using ( bucket_id = 'mn-photos' );
create policy mn_photos_upload on storage.objects
  for insert with check ( bucket_id = 'mn-photos' and auth.role() = 'authenticated' );
create policy mn_photos_del on storage.objects
  for delete using ( bucket_id = 'mn-photos' and auth.role() = 'authenticated' );

-- 끝. Run 후 에러 없으면 성공. is_admin() 오류가 나면 맨 위 0)번 블록 주석 해제 후 재실행.
