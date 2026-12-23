-- 방별 "친구 확인 필요". 끄면 끝 사진만 올려도 그 방에서 인정 (혼자 쓰는 방용)
begin;
alter table rooms add column need_check boolean not null default true;

-- 방 만들기: p_check 추가 (기본 true라 이전 화면도 그대로 동작)
drop function create_room(text, int, jsonb, int, int, boolean);
create function create_room(p_name text, p_weekly int, p_kinds jsonb, p_coupons int, p_fine int, p_show boolean, p_check boolean default true) returns bigint
language plpgsql security definer set search_path = public as $fn$
declare rid bigint;
begin
  insert into rooms (name, owner, weekly, kinds, coupons, fine, show_weight, need_check)
    values (p_name, auth.uid(), p_weekly, p_kinds, p_coupons, p_fine, p_show, p_check) returning id into rid;
  insert into room_members (room_id, user_id) values (rid, auth.uid());
  return rid;
end $fn$;
revoke execute on function create_room from public, anon;
grant execute on function create_room to authenticated;

-- 투표 적용에 need_check 추가
create or replace function tally(pid bigint) returns text
language plpgsql security definer set search_path = public as $fn$
declare p proposals; m int; y int; n int;
begin
  select * into p from proposals where id = pid;
  if p.status <> 'open' then return p.status; end if;
  select count(*) into m from room_members where room_id = p.room_id;
  select count(*) filter (where yes), count(*) filter (where not yes) into y, n from votes where proposal_id = pid;
  if y * 2 > m then
    update rooms set
      name = coalesce(p.changes->>'name', name),
      weekly = coalesce((p.changes->>'weekly')::int, weekly),
      kinds = coalesce(p.changes->'kinds', kinds),
      coupons = coalesce((p.changes->>'coupons')::int, coupons),
      fine = coalesce((p.changes->>'fine')::int, fine),
      show_weight = coalesce((p.changes->>'show_weight')::boolean, show_weight),
      need_check = coalesce((p.changes->>'need_check')::boolean, need_check)
    where id = p.room_id;
    update proposals set status = 'applied' where id = pid;
    return 'applied';
  elsif n * 2 >= m then
    update proposals set status = 'rejected' where id = pid;
    return 'rejected';
  end if;
  return 'open';
end $fn$;

-- 😈 자격도 같은 인정 기준 (rules.js counted()와 같음)
create or replace function can_notice(r bigint) returns boolean
language sql stable security definer set search_path = public as $fn$
  with rm as (select * from rooms where id = r and is_member(r)),
  lw as (
    select w.kind from workouts w join workout_rooms wr on wr.workout_id = w.id and wr.room_id = r
    where w.user_id = auth.uid()
      and (w.approved_by is not null or (not (select need_check from rm) and w.end_photo is not null))
      and w.created_at >= (date_trunc('week', now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul') - interval '7 days'
      and w.created_at <  (date_trunc('week', now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul'))
  select exists (select 1 from rm) and (
    coalesce((select is_admin from profiles where id = auth.uid()), false)
    or (select owner from rm) = auth.uid()
    or ((select count(*) from lw) >= (select weekly from rm)
        and not exists (select 1 from rm, jsonb_array_elements(rm.kinds) k
                        where (select count(*) from lw where lw.kind = k->>'name') < (k->>'min')::int)));
$fn$;
commit;
