-- ============================================================
--  망남 사이트 — 이나라도움 상담 문답 축적 테이블
--  실행: Supabase > SQL Editor > 전체 붙여넣기 > Run
-- ============================================================

create table if not exists public.mn_helpdesk (
  id         bigint generated always as identity primary key,
  question   text not null,                        -- 직원이 물어본 내용
  answer     text not null default '',             -- 제공된 답변(요약)
  sources    jsonb not null default '[]'::jsonb,   -- 근거 매뉴얼 섹션 [{t:제목, p:쪽}]
  matched    boolean not null default true,        -- 매뉴얼에서 답을 찾았는지
  asked_by   text,                                 -- 질문자 이메일
  helpful    int,                                  -- 도움됨 평가 (1=도움됨, 0=아님, null=미평가)
  created_at timestamptz not null default now()
);

alter table public.mn_helpdesk enable row level security;

-- 승인회원: 조회·질문등록·평가 가능
drop policy if exists mn_hd_read   on public.mn_helpdesk;
drop policy if exists mn_hd_insert on public.mn_helpdesk;
drop policy if exists mn_hd_update on public.mn_helpdesk;
drop policy if exists mn_hd_del    on public.mn_helpdesk;
create policy mn_hd_read on public.mn_helpdesk
  for select using ( mn_is_member() );
create policy mn_hd_insert on public.mn_helpdesk
  for insert with check ( mn_is_member() );
create policy mn_hd_update on public.mn_helpdesk
  for update using ( mn_is_member() ) with check ( mn_is_member() );
create policy mn_hd_del on public.mn_helpdesk
  for delete using ( is_admin() );

-- ============================================================
--  개선의견 테이블 (사이트 테스트용 — 각 페이지 우하단 💬 위젯)
-- ============================================================
create table if not exists public.mn_feedback (
  id           bigint generated always as identity primary key,
  page         text not null,                       -- 의견을 남긴 페이지 경로
  opinion      text not null,                       -- 개선의견 내용
  author_email text,
  created_at   timestamptz not null default now()
);

alter table public.mn_feedback enable row level security;

drop policy if exists mn_fb_insert on public.mn_feedback;
drop policy if exists mn_fb_read   on public.mn_feedback;
drop policy if exists mn_fb_del    on public.mn_feedback;
create policy mn_fb_insert on public.mn_feedback
  for insert with check ( mn_is_member() );
create policy mn_fb_read on public.mn_feedback
  for select using ( is_admin() );
create policy mn_fb_del on public.mn_feedback
  for delete using ( is_admin() );

-- 끝. Run 후 "Success" 나오면 완료.
