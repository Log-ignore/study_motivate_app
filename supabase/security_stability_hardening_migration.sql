-- Study Motivate v1.11.3/v1.11.4 安定性・共有データ保護 migration
-- Supabase SQL Editorで一括実行可能。既存データを保持し、共有JSONを許可リストで正規化します。
DO $check$
BEGIN
 IF EXISTS(SELECT source_key FROM public.app_notices WHERE source_key IS NOT NULL GROUP BY source_key HAVING count(*)>1) THEN
  RAISE EXCEPTION 'app_notices.source_keyに重複値があるため、unique indexを作成できません。';
 END IF;
END;
$check$;
BEGIN;
ALTER TABLE public.study_daily_stats ADD COLUMN IF NOT EXISTS time_ranges jsonb;
UPDATE public.study_daily_stats SET time_ranges='[]'::jsonb WHERE time_ranges IS NULL;
ALTER TABLE public.study_daily_stats ALTER COLUMN time_ranges SET DEFAULT '[]'::jsonb;
ALTER TABLE public.study_daily_stats ALTER COLUMN time_ranges SET NOT NULL;
ALTER TABLE public.app_notices ADD COLUMN IF NOT EXISTS source_key text;
CREATE UNIQUE INDEX IF NOT EXISTS app_notices_source_key_uidx ON public.app_notices(source_key);
ALTER TABLE public.group_members ADD COLUMN IF NOT EXISTS share_stats_override boolean;
CREATE TABLE IF NOT EXISTS public.scheduled_push_deliveries(
 scheduled_push_id uuid NOT NULL REFERENCES public.scheduled_push_notifications(id) ON DELETE CASCADE,
 endpoint text NOT NULL,status text NOT NULL CHECK(status IN('sent','failed','expired')),
 attempts integer NOT NULL DEFAULT 0 CHECK(attempts>=0),last_error text,
 created_at timestamptz NOT NULL DEFAULT now(),updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(scheduled_push_id,endpoint));
CREATE INDEX IF NOT EXISTS scheduled_push_deliveries_status_idx ON public.scheduled_push_deliveries(scheduled_push_id,status);
ALTER TABLE public.scheduled_push_deliveries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.scheduled_push_deliveries FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.scheduled_push_deliveries TO service_role;
CREATE OR REPLACE FUNCTION public.sanitize_shared_time_ranges(p_ranges jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path=''
AS $sanitize$
 SELECT CASE WHEN pg_column_size(p_ranges)>262144 THEN '[]'::jsonb ELSE (
  SELECT COALESCE(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
   'start_at',CASE WHEN COALESCE(t.value->>'start_at',t.value->>'startAt','') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$' THEN to_jsonb(COALESCE(t.value->>'start_at',t.value->>'startAt')) END,
   'end_at',CASE WHEN COALESCE(t.value->>'end_at',t.value->>'endAt','') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$' THEN to_jsonb(COALESCE(t.value->>'end_at',t.value->>'endAt')) END,
   'subjects',(SELECT COALESCE(jsonb_agg(s.value ORDER BY s.ordinality),'[]'::jsonb)
     FROM jsonb_array_elements(CASE WHEN jsonb_typeof(t.value->'subjects')='array' THEN t.value->'subjects' ELSE '[]'::jsonb END) WITH ORDINALITY AS s(value,ordinality)
     WHERE jsonb_typeof(s.value)='string' AND char_length(s.value #>> '{}')<=40 AND s.ordinality<=20),
   'kind',CASE WHEN t.value->>'kind'='juku' THEN to_jsonb('juku'::text) END,
   'corrected',CASE WHEN jsonb_typeof(t.value->'corrected')='boolean' THEN t.value->'corrected' END,
   'ranges',CASE WHEN jsonb_typeof(t.value->'ranges')='array' THEN (
     SELECT COALESCE(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
       'startAt',CASE WHEN COALESCE(r.value->>'startAt',r.value->>'start_at','') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$' THEN to_jsonb(COALESCE(r.value->>'startAt',r.value->>'start_at')) END,
       'endAt',CASE WHEN COALESCE(r.value->>'endAt',r.value->>'end_at','') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$' THEN to_jsonb(COALESCE(r.value->>'endAt',r.value->>'end_at')) END
     )) ORDER BY r.ordinality),'[]'::jsonb)
     FROM jsonb_array_elements(t.value->'ranges') WITH ORDINALITY AS r(value,ordinality)
     WHERE jsonb_typeof(r.value)='object' AND r.ordinality<=100
       AND (COALESCE(r.value->>'startAt',r.value->>'start_at','') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$'
         OR COALESCE(r.value->>'endAt',r.value->>'end_at','') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$')
   ) END
  )) ORDER BY t.ordinality),'[]'::jsonb)
  FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_ranges)='array' THEN p_ranges ELSE '[]'::jsonb END) WITH ORDINALITY AS t(value,ordinality)
  WHERE jsonb_typeof(t.value)='object' AND t.ordinality<=200
    AND (COALESCE(t.value->>'start_at',t.value->>'startAt','') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$'
      OR COALESCE(t.value->>'end_at',t.value->>'endAt','') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$'
      OR jsonb_typeof(t.value->'subjects')='array'
      OR t.value->>'kind'='juku'
      OR jsonb_typeof(t.value->'corrected')='boolean'
      OR jsonb_typeof(t.value->'ranges')='array')
 ) END;
$sanitize$;
REVOKE ALL ON FUNCTION public.sanitize_shared_time_ranges(jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.sanitize_shared_time_ranges(jsonb) TO authenticated;
CREATE OR REPLACE FUNCTION public.sanitize_study_daily_stats_time_ranges()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$ BEGIN NEW.time_ranges:=public.sanitize_shared_time_ranges(NEW.time_ranges);RETURN NEW;END; $fn$;
DROP TRIGGER IF EXISTS study_daily_stats_time_ranges_sanitize ON public.study_daily_stats;
CREATE TRIGGER study_daily_stats_time_ranges_sanitize BEFORE INSERT OR UPDATE OF time_ranges ON public.study_daily_stats
FOR EACH ROW EXECUTE FUNCTION public.sanitize_study_daily_stats_time_ranges();
REVOKE ALL ON FUNCTION public.sanitize_study_daily_stats_time_ranges() FROM PUBLIC,anon,authenticated;
UPDATE public.study_daily_stats SET time_ranges=public.sanitize_shared_time_ranges(time_ranges)
WHERE time_ranges IS DISTINCT FROM public.sanitize_shared_time_ranges(time_ranges);
CREATE OR REPLACE FUNCTION public.merge_whiteboard_jsonb(a jsonb,b jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=''
AS $fn$
DECLARE
 x jsonb:=CASE WHEN jsonb_typeof(a)='object' THEN a ELSE '{}'::jsonb END;
 y jsonb:=CASE WHEN jsonb_typeof(b)='object' THEN b ELSE '{}'::jsonb END;
 cap numeric:=extract(epoch from now())*1000+300000;
 xr numeric:=CASE WHEN COALESCE(x->>'resetUpdatedAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (x->>'resetUpdatedAt')::numeric<=cap THEN (x->>'resetUpdatedAt')::numeric ELSE 0 END ELSE 0 END;
 yr numeric:=CASE WHEN COALESCE(y->>'resetUpdatedAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (y->>'resetUpdatedAt')::numeric<=cap THEN (y->>'resetUpdatedAt')::numeric ELSE 0 END ELSE 0 END;
 xt numeric:=CASE WHEN COALESCE(x->>'resetAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (x->>'resetAt')::numeric<=cap THEN (x->>'resetAt')::numeric ELSE 0 END ELSE 0 END;
 yt numeric:=CASE WHEN COALESCE(y->>'resetAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (y->>'resetAt')::numeric<=cap THEN (y->>'resetAt')::numeric ELSE 0 END ELSE 0 END;
 rt numeric;rr numeric;nn jsonb;ss jsonb;
BEGIN
 IF COALESCE(x->>'schemaVersion','')<>'2' THEN RETURN jsonb_set(COALESCE(y,'{}'::jsonb),'{schemaVersion}','2'::jsonb,true); END IF;
 rr:=GREATEST(xr,yr);rt:=CASE WHEN xr>yr THEN xt WHEN yr>xr THEN yt ELSE GREATEST(xt,yt) END;
 SELECT COALESCE(jsonb_agg(item ORDER BY item->>'id'),'[]'::jsonb) INTO nn FROM(
  SELECT DISTINCT ON(COALESCE(NULLIF(item->>'id',''),md5(item::text))) item FROM(
   SELECT value item FROM jsonb_array_elements(CASE WHEN jsonb_typeof(x->'notes')='array' THEN x->'notes' ELSE '[]'::jsonb END)
   UNION ALL SELECT value FROM jsonb_array_elements(CASE WHEN jsonb_typeof(y->'notes')='array' THEN y->'notes' ELSE '[]'::jsonb END)
  ) q WHERE jsonb_typeof(item)='object' AND (rt=0 OR (CASE WHEN COALESCE(item->>'updatedAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (item->>'updatedAt')::numeric<=cap THEN (item->>'updatedAt')::numeric ELSE 0 END ELSE 0 END)>rt)
  ORDER BY COALESCE(NULLIF(item->>'id',''),md5(item::text)),CASE WHEN COALESCE(item->>'updatedAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (item->>'updatedAt')::numeric<=cap THEN (item->>'updatedAt')::numeric ELSE 0 END ELSE 0 END DESC,item::text DESC
 ) q;
 SELECT COALESCE(jsonb_agg(item ORDER BY item->>'id'),'[]'::jsonb) INTO ss FROM(
  SELECT DISTINCT ON(COALESCE(NULLIF(item->>'id',''),md5(item::text))) item FROM(
   SELECT value item FROM jsonb_array_elements(CASE WHEN jsonb_typeof(x->'strokes')='array' THEN x->'strokes' ELSE '[]'::jsonb END)
   UNION ALL SELECT value FROM jsonb_array_elements(CASE WHEN jsonb_typeof(y->'strokes')='array' THEN y->'strokes' ELSE '[]'::jsonb END)
  ) q WHERE jsonb_typeof(item)='object' AND (rt=0 OR (CASE WHEN COALESCE(item->>'createdAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (item->>'createdAt')::numeric<=cap THEN (item->>'createdAt')::numeric ELSE 0 END ELSE 0 END)>rt)
  ORDER BY COALESCE(NULLIF(item->>'id',''),md5(item::text)),CASE WHEN COALESCE(item->>'createdAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (item->>'createdAt')::numeric<=cap THEN (item->>'createdAt')::numeric ELSE 0 END ELSE 0 END DESC,item::text DESC
 ) q;
 RETURN jsonb_build_object('schemaVersion',2,'notes',nn,'strokes',ss,'resetAt',rt,'resetUpdatedAt',rr,'space',CASE WHEN jsonb_typeof(y->'space')='object' THEN y->'space' WHEN jsonb_typeof(x->'space')='object' THEN x->'space' ELSE jsonb_build_object('width',0,'height',0) END);
END;
$fn$;
CREATE OR REPLACE FUNCTION public.guard_group_whiteboard_merge()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$ BEGIN NEW.board_data:=public.merge_whiteboard_jsonb(OLD.board_data,NEW.board_data);RETURN NEW;END; $fn$;
DROP TRIGGER IF EXISTS group_whiteboards_merge_before_update ON public.group_whiteboards;
CREATE TRIGGER group_whiteboards_merge_before_update BEFORE UPDATE OF board_data ON public.group_whiteboards
FOR EACH ROW EXECUTE FUNCTION public.guard_group_whiteboard_merge();
CREATE OR REPLACE FUNCTION public.merge_group_whiteboard(
 p_group_id uuid,p_board_data jsonb,p_updated_by uuid
) RETURNS public.group_whiteboards
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE saved public.group_whiteboards;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'authentication required'; END IF;
 IF p_updated_by IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION '更新者IDがログインユーザーと一致しません'; END IF;
 IF NOT public.is_group_member(auth.uid(),p_group_id) THEN RAISE EXCEPTION 'グループ参加者のみ共有ボードを編集できます'; END IF;
 IF p_board_data IS NULL OR jsonb_typeof(p_board_data)<>'object' THEN RAISE EXCEPTION '共有ボードのデータ形式が不正です'; END IF;
 IF pg_column_size(p_board_data)>2097152 THEN RAISE EXCEPTION '共有ホワイトボードのデータは2MiB以下にしてください'; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_board_data->'notes')='array' THEN p_board_data->'notes' ELSE '[]'::jsonb END))>500 THEN RAISE EXCEPTION 'メモは500件までです'; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_board_data->'strokes')='array' THEN p_board_data->'strokes' ELSE '[]'::jsonb END))>3000 THEN RAISE EXCEPTION 'ストロークは3000件までです'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_board_data->'strokes')='array' THEN p_board_data->'strokes' ELSE '[]'::jsonb END) st WHERE CASE WHEN jsonb_typeof(st.value->'points')='array' THEN jsonb_array_length(st.value->'points')>5000 ELSE false END) THEN RAISE EXCEPTION '1ストロークあたりの点は5000件までです'; END IF;
 INSERT INTO public.group_whiteboards(group_id,board_data,updated_by) VALUES(p_group_id,p_board_data,p_updated_by)
 ON CONFLICT(group_id) DO UPDATE SET board_data=public.merge_whiteboard_jsonb(public.group_whiteboards.board_data,EXCLUDED.board_data),updated_by=EXCLUDED.updated_by,updated_at=pg_catalog.now()
 RETURNING * INTO saved;
 RETURN saved;
END;
$fn$;
REVOKE ALL ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.guard_group_whiteboard_merge() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.merge_whiteboard_jsonb(jsonb,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.merge_whiteboard_jsonb(jsonb,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) TO authenticated;
create or replace function public.get_friend_request_profiles(p_user_ids uuid[])
returns table(id uuid, username text, display_name text, share_stats boolean)
language plpgsql stable security definer set search_path = ''
as $fn$
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  if coalesce(cardinality(p_user_ids),0) > 100 then
    raise exception 'too many profile ids';
  end if;
  return query
    select p.id,p.username,p.display_name,p.share_stats
    from public.profiles p
    where p.id = any(coalesce(p_user_ids,'{}'::uuid[]))
      and not public.is_blocked_between(auth.uid(),p.id)
      and exists (
        select 1 from public.friend_requests fr
        where fr.status='pending'
          and ((fr.requester_id=auth.uid() and fr.recipient_id=p.id)
            or (fr.recipient_id=auth.uid() and fr.requester_id=p.id))
      );
end;
$fn$;
create or replace function public.get_group_member_profiles(p_group_id uuid)
returns table(id uuid, username text, display_name text, share_stats boolean, role text)
language plpgsql stable security definer set search_path = ''
as $fn$
begin
  if auth.uid() is null or not public.is_group_member(auth.uid(),p_group_id) then
    raise exception 'グループ参加者のみ利用できます';
  end if;
  return query
    select p.id,p.username,p.display_name,(coalesce(gm.share_stats_override,p.share_stats) and not public.is_blocked_between(auth.uid(),p.id)),gm.role
    from public.group_members gm
    join public.profiles p on p.id=gm.user_id
    where gm.group_id=p_group_id
    order by case when gm.role='owner' then 0 else 1 end,p.username;
end;
$fn$;
create or replace function public.get_visible_user_presence(p_user_ids uuid[])
returns table(user_id uuid, is_online boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select p.user_id, (p.last_seen_at >= now() - interval '120 seconds') as is_online
  from public.user_presence p
  join public.app_users target_user on target_user.id = p.user_id and target_user.is_disabled is false
  where p.user_id = any(coalesce(p_user_ids, '{}'::uuid[]))
    and cardinality(coalesce(p_user_ids, '{}'::uuid[])) <= 500
    and exists (select 1 from public.app_users caller where caller.id = auth.uid() and caller.is_disabled is false)
    and (
      p.user_id = auth.uid()
      or exists (
        select 1 from public.app_users admin_user
        where admin_user.id = auth.uid() and admin_user.is_admin is true and admin_user.is_disabled is false
      )
      or (
        not public.is_blocked_between(auth.uid(),p.user_id)
        and (
          exists (
            select 1 from public.friend_requests f
            where f.status='accepted'
              and ((f.requester_id=auth.uid() and f.recipient_id=p.user_id)
                or (f.recipient_id=auth.uid() and f.requester_id=p.user_id))
          )
          or exists (
            select 1 from public.group_members mine
            join public.group_members other on other.group_id=mine.group_id
            where mine.user_id=auth.uid() and other.user_id=p.user_id
          )
        )
      )
    );
$$;
create or replace function public.get_public_profile(p_user_id uuid,p_group_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  v_profile public.profiles%rowtype;
  v_visible boolean;
  v_total bigint := 0;
  v_week bigint := 0;
  v_daily jsonb := '[]'::jsonb;
  v_subjects jsonb := '{}'::jsonb;
  v_stats_visible boolean := false;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select * into v_profile from public.profiles where id=p_user_id;
  if not found then raise exception 'プロフィールが見つかりません'; end if;

  v_visible := p_user_id=auth.uid()
    or (
      not public.is_blocked_between(auth.uid(),p_user_id)
      and (
        exists (
          select 1 from public.friend_requests fr
          where fr.status in ('accepted','pending')
            and ((fr.requester_id=auth.uid() and fr.recipient_id=p_user_id)
              or (fr.recipient_id=auth.uid() and fr.requester_id=p_user_id))
        )
        or exists (
          select 1 from public.group_members a
          join public.group_members b on b.group_id=a.group_id
          where a.user_id=auth.uid() and b.user_id=p_user_id
        )
      )
    );
  if not v_visible then raise exception 'このプロフィールを閲覧する権限がありません'; end if;

  if p_user_id=auth.uid() then
    v_stats_visible := true;
  elsif p_group_id is not null then
    if not public.is_group_member(auth.uid(),p_group_id) then
      raise exception 'グループ参加者のみ利用できます';
    end if;
    select (coalesce(gm.share_stats_override,v_profile.share_stats)
      and not public.is_blocked_between(auth.uid(),p_user_id)) into v_stats_visible
    from public.group_members gm
    where gm.group_id=p_group_id and gm.user_id=p_user_id;
    if not found then raise exception '対象ユーザーはこのグループのメンバーではありません'; end if;
  else
    v_stats_visible := coalesce(v_profile.share_stats,false) and not public.is_blocked_between(auth.uid(),p_user_id);
  end if;

  if v_stats_visible then
    select coalesce(sum(total_seconds),0)::bigint into v_total
    from public.study_daily_stats where user_id=p_user_id;

    select coalesce(sum(total_seconds),0)::bigint into v_week
    from public.study_daily_stats
    where user_id=p_user_id
      and study_date >= ((now() at time zone 'Asia/Tokyo')::date-6);

    select coalesce(jsonb_agg(jsonb_build_object(
      'study_date',d.study_date,
      'total_seconds',d.total_seconds,
      'time_ranges',CASE WHEN v_profile.share_stats THEN d.public_time_ranges ELSE '[]'::jsonb END
    ) order by d.study_date), '[]'::jsonb)
    into v_daily
    from (
      select s.study_date,s.total_seconds,
        public.sanitize_shared_time_ranges(s.time_ranges) as public_time_ranges
      from public.study_daily_stats s
      where s.user_id=p_user_id
        and s.study_date >= ((now() at time zone 'Asia/Tokyo')::date-729)
      order by s.study_date
    ) d;

    select coalesce(jsonb_object_agg(subject_name,seconds),'{}'::jsonb)
    into v_subjects
    from (
      select e.key as subject_name,sum((e.value)::bigint)::bigint as seconds
      from public.study_daily_stats s
      cross join lateral jsonb_each_text(s.subject_seconds) e
      where s.user_id=p_user_id
        and s.study_date >= ((now() at time zone 'Asia/Tokyo')::date-6)
      group by e.key
    ) x;
  end if;

  return jsonb_build_object(
    'user_id',v_profile.id,
    'username',v_profile.username,
    'display_name',v_profile.display_name,
    'share_stats',v_profile.share_stats,
    'stats_visible',v_stats_visible,
    'total_seconds',v_total,
    'week_seconds',v_week,
    'daily_stats',v_daily,
    'subject_stats',v_subjects
  );
end;
$fn$;
REVOKE ALL ON FUNCTION public.get_friend_request_profiles(uuid[]) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_friend_request_profiles(uuid[]) TO authenticated;
REVOKE ALL ON FUNCTION public.get_group_member_profiles(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_group_member_profiles(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_visible_user_presence(uuid[]) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_visible_user_presence(uuid[]) TO authenticated;
REVOKE ALL ON FUNCTION public.get_public_profile(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_public_profile(uuid,uuid) TO authenticated;
DROP POLICY IF EXISTS "profiles_read_self_or_friend" ON public.profiles;
CREATE POLICY "profiles_read_self_or_friend" ON public.profiles FOR SELECT TO authenticated
USING (profiles.id=(select auth.uid()) OR (
 NOT public.is_blocked_between((select auth.uid()),profiles.id)
 AND (
  public.are_friends((select auth.uid()),profiles.id)
  OR public.can_view_shared_stats((select auth.uid()),profiles.id)
  OR EXISTS(SELECT 1 FROM public.friend_requests fr WHERE fr.status='pending'
   AND ((fr.requester_id=(select auth.uid()) AND fr.recipient_id=profiles.id)
     OR (fr.recipient_id=(select auth.uid()) AND fr.requester_id=profiles.id)))
 )
));
DROP POLICY IF EXISTS "group_members_leave_self" ON public.group_members;
CREATE POLICY "group_members_leave_self" ON public.group_members FOR DELETE TO authenticated
USING (user_id=(select auth.uid()) AND role<>'owner');
CREATE OR REPLACE FUNCTION public.prevent_friend_request_identity_change()
RETURNS trigger LANGUAGE plpgsql SET search_path=''
AS $fn$
BEGIN
 IF OLD.id IS DISTINCT FROM NEW.id OR OLD.requester_id IS DISTINCT FROM NEW.requester_id
    OR OLD.recipient_id IS DISTINCT FROM NEW.recipient_id OR OLD.created_at IS DISTINCT FROM NEW.created_at THEN
  RAISE EXCEPTION '申請者・宛先・作成日時は変更できません';
 END IF;
 IF OLD.status<>'pending' OR NEW.status NOT IN('accepted','declined') THEN
  RAISE EXCEPTION '申請状態の変更が許可されていません';
 END IF;
 RETURN NEW;
END;
$fn$;
DROP TRIGGER IF EXISTS protect_friend_request_identity ON public.friend_requests;
CREATE TRIGGER protect_friend_request_identity BEFORE UPDATE ON public.friend_requests
FOR EACH ROW EXECUTE FUNCTION public.prevent_friend_request_identity_change();
REVOKE ALL ON FUNCTION public.prevent_friend_request_identity_change() FROM PUBLIC,anon,authenticated;
REVOKE INSERT,UPDATE ON TABLE public.friend_requests FROM authenticated;
REVOKE INSERT (id,requester_id,recipient_id,status,created_at,updated_at) ON TABLE public.friend_requests FROM authenticated;
REVOKE UPDATE (id,requester_id,recipient_id,status,created_at,updated_at) ON TABLE public.friend_requests FROM authenticated;
GRANT INSERT (requester_id,recipient_id,status) ON TABLE public.friend_requests TO authenticated;
GRANT UPDATE (status,updated_at) ON TABLE public.friend_requests TO authenticated;
REVOKE EXECUTE ON FUNCTION public.create_profile_for_app_user() FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.sync_app_username_from_profile() FROM PUBLIC,anon,authenticated;
COMMIT;