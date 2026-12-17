-- テスト実施日まで毎日送るPush通知の予約・重複防止
-- Supabase SQL Editorで一度実行してください。
begin;

do $preflight$
begin
  if not exists(select 1 from pg_catalog.pg_extension where extname='pg_cron') then
    raise exception 'pg_cronが未有効です。Supabase DashboardのIntegrations -> Cronから有効化してください。';
  end if;
  if not exists(select 1 from pg_catalog.pg_extension where extname='pg_net') then
    raise exception 'pg_netが未有効です。Supabase DashboardのDatabase -> Extensionsから有効化してください。';
  end if;
  if not exists(select 1 from vault.decrypted_secrets where name='study_motivate_push_cron_secret' and decrypted_secret is not null and decrypted_secret<>'') then
    raise exception 'Vaultにstudy_motivate_push_cron_secretがありません。既存のPUSH_CRON_SECRETを確認してください。';
  end if;
end;
$preflight$;

create table if not exists public.test_push_reminders (
  user_id uuid not null references public.app_users(id) on delete cascade,
  test_id text not null check(char_length(test_id) between 1 and 80),
  test_name text not null check(char_length(test_name) between 1 and 100),
  test_date date not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key(user_id,test_id)
);
create index if not exists test_push_reminders_date_idx on public.test_push_reminders(test_date);
alter table public.test_push_reminders enable row level security;
revoke all on public.test_push_reminders from public,anon,authenticated;
grant all on public.test_push_reminders to service_role;

create table if not exists public.test_push_reminder_events (
  user_id uuid not null references public.app_users(id) on delete cascade,
  test_id text not null,
  reminder_date date not null,
  sent_at timestamptz not null default now(),
  primary key(user_id,test_id,reminder_date)
);
alter table public.test_push_reminder_events enable row level security;
revoke all on public.test_push_reminder_events from public,anon,authenticated;
grant all on public.test_push_reminder_events to service_role;

select cron.unschedule(jobid) from cron.job where jobname='study-motivate-test-reminders';
select cron.schedule('study-motivate-test-reminders','0 23 * * *',$cron$
  select net.http_post(
    url := 'https://yibfbtfmzhmfkdmnstoi.supabase.co/functions/v1/push-notifications',
    headers := jsonb_build_object(
      'Content-Type','application/json',
      'apikey','sb_publishable_KNbMKwNW4MGcQAJHBIbkmw_2Mw6py14',
      'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='study_motivate_push_cron_secret')
    ),
    body := '{"action":"dispatch_test_reminders"}'::jsonb
  );
$cron$);

commit;
