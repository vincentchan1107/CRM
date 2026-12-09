-- Achiever 臨時遊戲評分（獨立表，唔動 CRM 資料）
-- Supabase → SQL Editor → Run 本檔即可（可重複 Run）
-- 功能：四個評分項目、開關評分、每項重置、SOPHIA、特別評審 MIKRON（只限捉景傷身）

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

create table if not exists public.game_categories (
  id text primary key,
  name text not null,
  sort_order int not null default 0,
  special_mikron boolean not null default false
);

create table if not exists public.game_meta (
  id int primary key default 1 check (id = 1),
  active_category_id text references public.game_categories(id) on delete set null,
  display_category_id text references public.game_categories(id) on delete set null,
  updated_at timestamptz not null default now()
);

create table if not exists public.game_scores (
  id uuid primary key default gen_random_uuid(),
  judge_id text not null references public.game_judges(id) on delete cascade,
  team_slot int not null references public.game_teams(slot) on delete cascade,
  score int not null check (score between 1 and 10),
  category_id text references public.game_categories(id) on delete cascade,
  created_at timestamptz not null default now()
);

-- 升級舊表：補 category_id
alter table public.game_scores
  add column if not exists category_id text references public.game_categories(id) on delete cascade;

-- 種子評分項目（先插入，方便之後填舊分數）
insert into public.game_categories (id, name, sort_order, special_mikron) values
  ('protagonist', '我就是是主角', 1, false),
  ('uniform', '創意校服大匯演', 2, false),
  ('teamname', '最佳組別名稱', 3, false),
  ('photo', '捉景傷身', 4, true)
on conflict (id) do update
  set name = excluded.name,
      sort_order = excluded.sort_order,
      special_mikron = excluded.special_mikron;

-- 舊分數無 category → 歸入第一項目
update public.game_scores
set category_id = 'protagonist'
where category_id is null;

-- 之後禁止 null
alter table public.game_scores alter column category_id set not null;

-- 重建 unique：同一評審同一項目同一隊只可一分
alter table public.game_scores drop constraint if exists game_scores_judge_id_team_slot_key;
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'game_scores_judge_category_team_key'
  ) then
    alter table public.game_scores
      add constraint game_scores_judge_category_team_key unique (judge_id, category_id, team_slot);
  end if;
end $$;

create index if not exists game_scores_judge_idx on public.game_scores (judge_id);
create index if not exists game_scores_team_idx on public.game_scores (team_slot);
create index if not exists game_scores_category_idx on public.game_scores (category_id);

-- 只准喺「已開啟」項目評分；每位評審每項目最多 4 隊
create or replace function public.game_enforce_score_limit()
returns trigger
language plpgsql
as $$
declare
  n int;
  active_id text;
begin
  select active_category_id into active_id from public.game_meta where id = 1;
  if active_id is null or active_id <> new.category_id then
    raise exception '而家冇開啟此評分項目，無法提交';
  end if;

  select count(*) into n
  from public.game_scores
  where judge_id = new.judge_id
    and category_id = new.category_id;
  if n >= 4 then
    raise exception '每位評審最多只可評 4 隊（本項目）';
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
alter table public.game_categories enable row level security;
alter table public.game_meta enable row level security;

drop policy if exists game_teams_select on public.game_teams;
drop policy if exists game_teams_upsert on public.game_teams;
drop policy if exists game_teams_update on public.game_teams;
drop policy if exists game_judges_select on public.game_judges;
drop policy if exists game_scores_select on public.game_scores;
drop policy if exists game_scores_insert on public.game_scores;
drop policy if exists game_scores_delete on public.game_scores;
drop policy if exists game_categories_select on public.game_categories;
drop policy if exists game_meta_select on public.game_meta;
drop policy if exists game_meta_upsert on public.game_meta;
drop policy if exists game_meta_update on public.game_meta;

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
create policy game_scores_delete on public.game_scores
  for delete to anon, authenticated using (true);
-- 刻意唔開 update：評分後不可更改；重置用 delete

create policy game_categories_select on public.game_categories
  for select to anon, authenticated using (true);

create policy game_meta_select on public.game_meta
  for select to anon, authenticated using (true);
create policy game_meta_upsert on public.game_meta
  for insert to anon, authenticated with check (true);
create policy game_meta_update on public.game_meta
  for update to anon, authenticated using (true) with check (true);

insert into public.game_teams (slot, name)
select s, ''
from generate_series(1, 8) as s
on conflict (slot) do nothing;

insert into public.game_meta (id, active_category_id, display_category_id)
values (1, null, null)
on conflict (id) do nothing;

-- SOPHA → SOPHIA（遷移舊分數後刪除舊帳）
insert into public.game_judges (id, display_name, password_plain) values
  ('alex', 'ALEX', 'alex'),
  ('vincentw', 'VINCENTW', 'vincentw'),
  ('dick', 'DICK', 'dick'),
  ('ben', 'BEN', 'ben'),
  ('helen', 'HELEN', 'helen'),
  ('sophia', 'SOPHIA', 'sophia'),
  ('rosalind', 'ROSALIND', 'rosalind'),
  ('andrew', 'ANDREW', 'andrew'),
  ('vincentc', 'VINCENTC', 'vincentc'),
  ('mikron', 'MIKRON', 'mikron')
on conflict (id) do update
  set display_name = excluded.display_name,
      password_plain = excluded.password_plain;

update public.game_scores set judge_id = 'sophia' where judge_id = 'sopha';
delete from public.game_judges where id = 'sopha';

-- Realtime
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
  begin
    alter publication supabase_realtime add table public.game_meta;
  exception when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.game_categories;
  exception when duplicate_object then null;
  end;
end $$;
