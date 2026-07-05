-- ============================================================
--  망남 사이트 — 회원가입·승인 체계 (2차 스키마)
--  실행: Supabase > SQL Editor > 전체 붙여넣기 > Run
--  내용: ① 회원 테이블 ② 승인회원 판별 함수 ③ 기존 테이블 쓰기권한 강화
-- ============================================================

-- ------------------------------------------------------------
-- 1) mn_members : 회원 명부 (가입 신청 → 최고관리자 승인)
-- ------------------------------------------------------------
create table if not exists public.mn_members (
  email      text primary key,
  name       text not null,
  approved   boolean not null default false,   -- 최고관리자 승인 여부
  created_at timestamptz not null default now()
);

alter table public.mn_members enable row level security;

-- 가입 신청은 누구나(익명) 등록 가능
drop policy if exists mn_members_signup on public.mn_members;
create policy mn_members_signup on public.mn_members
  for insert with check ( true );

-- 본인 행은 본인이 조회 가능 (승인 상태 확인용)
drop policy if exists mn_members_self on public.mn_members;
create policy mn_members_self on public.mn_members
  for select using ( email = (auth.jwt() ->> 'email') );

-- 최고관리자(admin)는 전체 조회·승인(수정)·삭제 가능
drop policy if exists mn_members_admin_read on public.mn_members;
drop policy if exists mn_members_admin_upd  on public.mn_members;
drop policy if exists mn_members_admin_del  on public.mn_members;
create policy mn_members_admin_read on public.mn_members
  for select using ( is_admin() );
create policy mn_members_admin_upd on public.mn_members
  for update using ( is_admin() ) with check ( is_admin() );
create policy mn_members_admin_del on public.mn_members
  for delete using ( is_admin() );

-- ------------------------------------------------------------
-- 2) mn_is_member() : "승인된 회원 또는 최고관리자" 판별 함수
-- ------------------------------------------------------------
create or replace function public.mn_is_member()
returns boolean language sql security definer stable as $$
  select exists (
    select 1 from public.mn_members
    where email = (auth.jwt() ->> 'email') and approved = true
  ) or public.is_admin();
$$;

-- ------------------------------------------------------------
-- 3) 기존 테이블 쓰기 권한 강화
--    (로그인만 하면 쓰기 가능 → "승인된 회원"만 쓰기 가능)
-- ------------------------------------------------------------

-- mn_reports : 읽기(게시글)는 그대로 공개, 쓰기는 승인회원만
drop policy if exists mn_reports_write on public.mn_reports;
create policy mn_reports_write on public.mn_reports
  for all using ( mn_is_member() )
  with check ( mn_is_member() );

-- mn_monthly_personal : 조회·쓰기 모두 승인회원만 (본인 행 원칙 유지)
drop policy if exists mn_mp_read  on public.mn_monthly_personal;
drop policy if exists mn_mp_write on public.mn_monthly_personal;
create policy mn_mp_read on public.mn_monthly_personal
  for select using ( mn_is_member() );
create policy mn_mp_write on public.mn_monthly_personal
  for all using (
    is_admin() or (mn_is_member() and user_email = (auth.jwt() ->> 'email'))
  ) with check (
    is_admin() or (mn_is_member() and user_email = (auth.jwt() ->> 'email'))
  );

-- mn_monthly_subproject : 조회·쓰기 모두 승인회원만
drop policy if exists mn_ms_read  on public.mn_monthly_subproject;
drop policy if exists mn_ms_write on public.mn_monthly_subproject;
create policy mn_ms_read on public.mn_monthly_subproject
  for select using ( mn_is_member() );
create policy mn_ms_write on public.mn_monthly_subproject
  for all using ( mn_is_member() )
  with check ( mn_is_member() );

-- 사진 업로드/삭제도 승인회원만 (읽기는 공개 유지)
drop policy if exists mn_photos_upload on storage.objects;
drop policy if exists mn_photos_del    on storage.objects;
create policy mn_photos_upload on storage.objects
  for insert with check ( bucket_id = 'mn-photos' and mn_is_member() );
create policy mn_photos_del on storage.objects
  for delete using ( bucket_id = 'mn-photos' and mn_is_member() );

-- 끝. Run 후 "Success" 나오면 완료.
