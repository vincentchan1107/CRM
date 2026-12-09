-- Achiever 臨時遊戲評分（獨立表，唔動 CRM 資料）
-- Supabase → SQL Editor → Run 本檔即可
-- Realtime：Dashboard 訂閱 game_scores / game_teams

create table if not exists public.game_teams (
  slot int primary key check (slot between 1 and 8),
  name text not null default '',
  updated_at timestamptz not null default now()
);

create table if not exists public.game_judges (
  id text primary key,
  display_name text not null,
  password_plain text not null
);

create table if not exists public.game_scores (
  id uuid primary key default gen_random_uuid(),
  judge_id text not null references public.game_judges(id) on delete cascade,
  team_slot int not null references public.game_teams(slot) on delete cascade,
  score int not null check (score between 1 and 10),
  created_at timestamptz not null default now(),
  unique (judge_id, team_slot)
);

create index if not exists game_scores_judge_idx on public.game_scores (judge_id);
create index if not exists game_scores_team_idx on public.game_scores (team_slot);

-- 每位評審最多 4 隊；提交後唔准改（無 update policy）
create or replace function public.game_enforce_score_limit()
returns trigger
language plpgsql
as $$
declare
  n int;
begin
  select count(*) into n from public.game_scores where judge_id = new.judge_id;
  if n >= 4 then
    raise exception '每位評審最多只可評 4 隊';
  end if;
  return new;
end;
$$;

drop trigger if exists game_scores_limit_trg on public.game_scores;
create trigger game_scores_limit_trg
  before insert on public.game_scores
  for each row execute function public.game_enforce_score_limit();

alter table public.game_teams enable row level security;
alter table public.game_judges enable row level security;
alter table public.game_scores enable row level security;

drop policy if exists game_teams_select on public.game_teams;
drop policy if exists game_teams_upsert on public.game_teams;
drop policy if exists game_teams_update on public.game_teams;
drop policy if exists game_judges_select on public.game_judges;
drop policy if exists game_scores_select on public.game_scores;
drop policy if exists game_scores_insert on public.game_scores;

create policy game_teams_select on public.game_teams
  for select to anon, authenticated using (true);
create policy game_teams_upsert on public.game_teams
  for insert to anon, authenticated with check (true);
create policy game_teams_update on public.game_teams
  for update to anon, authenticated using (true) with check (true);

create policy game_judges_select on public.game_judges
  for select to anon, authenticated using (true);

create policy game_scores_select on public.game_scores
  for select to anon, authenticated using (true);
create policy game_scores_insert on public.game_scores
  for insert to anon, authenticated with check (true);
-- 刻意唔開 update/delete：評分後不可更改

insert into public.game_teams (slot, name)
select s, ''
from generate_series(1, 8) as s
on conflict (slot) do nothing;

insert into public.game_judges (id, display_name, password_plain) values
  ('alex', 'ALEX', 'alex'),
  ('vincentw', 'VINCENTW', 'vincentw'),
  ('dick', 'DICK', 'dick'),
  ('ben', 'BEN', 'ben'),
  ('helen', 'HELEN', 'helen'),
  ('sopha', 'SOPHA', 'sopha'),
  ('rosalind', 'ROSALIND', 'rosalind'),
  ('andrew', 'ANDREW', 'andrew'),
  ('vincentc', 'VINCENTC', 'vincentc')
on conflict (id) do update
  set display_name = excluded.display_name,
      password_plain = excluded.password_plain;

-- 啟用 Realtime（若已加入會忽略錯誤）
do $$
begin
  begin
    alter publication supabase_realtime add table public.game_scores;
  exception when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.game_teams;
  exception when duplicate_object then null;
  end;
end $$;
