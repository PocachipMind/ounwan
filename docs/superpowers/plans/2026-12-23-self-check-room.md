# 방별 "친구 확인 필요" 옵션 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 방마다 친구 확인을 끌 수 있게 해서, 끈 방에서는 끝 사진만 올리면 인정.

**Architecture:** `rooms.need_check` 컬럼 + 인정 판단을 `rules.js`의 순수 함수 하나로 모으고, DB(`can_notice`)도 같은 기준. 방 규칙 저장 경로(`create_room`, `tally`)에 필드 추가.

**Tech Stack:** 바닐라 JS (ES 모듈), Supabase Postgres, `node rules.test.js` (assert)

**Spec:** `docs/superpowers/specs/2026-12-23-self-check-room-design.md`

## Global Constraints
- 배포 순서: `006` 마이그레이션 실행 → 그 다음 `app.js` 푸시 (새 화면이 `create_room(p_check)`를 부르므로). 반대 순서(옛 화면 + 새 DB)는 안전.
- 기존 방은 `need_check = true` (동작 변화 없음).
- 인정 기준(한 곳에서 정의): `approved_by != null` 또는 (`need_check == false` 이고 `end_photo` 있음).
- 자기 운동 👍 금지는 그대로 (`approve()` 수정 안 함).

## Review Focus
- 한 운동이 확인 끈 방 A와 켠 방 B에 같이 공유됨 → A에서만 인정, B는 확인 대기 (Task 1 테스트).
- 확인 끈 방에서 시작 사진만 있고 끝 사진 없음 → 인정 안 됨 (Task 1 테스트).
- 확인 끈 방의 😈 자격: 지난주 끝 사진 3회면 확인 없이도 자격 (Task 2 SQL 확인 쿼리).
- 규칙 제안으로 `need_check`만 바꿔도 투표 통과 시 적용 (Task 2 SQL 확인 쿼리).
- 이전 버전 화면이 열려 있는 동안 마이그레이션 → 기존 화면 깨지지 않음 (컬럼 추가뿐, `create_room` 새 인자는 default 있음).

---

### Task 1: 인정 판단 함수

**Files:**
- Modify: `rules.js` (export 추가)
- Test: `rules.test.js`

**Interfaces:**
- Produces: `counted(w: {approved_by, end_photo}, needCheck: boolean): boolean`

- [ ] **Step 1: 실패하는 테스트 추가** (`rules.test.js`, import에 `counted` 추가)

```js
assert.equal(counted({ approved_by: 'x', end_photo: 'p' }, true), true);
assert.equal(counted({ approved_by: null, end_photo: 'p' }, true), false);
assert.equal(counted({ approved_by: null, end_photo: 'p' }, false), true);
assert.equal(counted({ approved_by: null, end_photo: null }, false), false); // 운동 중
```

- [ ] **Step 2:** `node rules.test.js` → FAIL (`counted` is not a function / not exported)
- [ ] **Step 3:** `rules.js`에 `export const counted = (w, needCheck) => ...` (Global Constraints 기준 그대로)
- [ ] **Step 4:** `node rules.test.js` → `ok`
- [ ] **Step 5:** commit `feat: 인정 판단 counted()`

### Task 2: DB 마이그레이션

**Files:**
- Create: `migrations/006_need_check.sql`

**Interfaces:**
- Produces: `rooms.need_check boolean not null default true`; `create_room(p_name, p_weekly, p_kinds, p_coupons, p_fine, p_show, p_check boolean default true)`; `tally`가 `changes->>'need_check'` 적용; `can_notice(r)`가 인정 기준 사용.

- [ ] **Step 1:** 파일 작성: 컬럼 추가, `create_room` drop 후 7인자로 재생성(+grant execute), `tally` 재생성(`need_check = coalesce((p.changes->>'need_check')::boolean, need_check)` 추가), `can_notice` 재생성(`lw`의 `approved_by is not null` → `(w.approved_by is not null or (not rm.need_check and w.end_photo is not null))`, `rm` 조인 필요).
- [ ] **Step 2:** Supabase SQL Editor에서 실행 → `Success`
- [ ] **Step 3:** 확인 쿼리: `select id, name, need_check from rooms;` → 기존 방 전부 `true`
- [ ] **Step 4:** commit `chore: need_check 마이그레이션`

### Task 3: 화면

**Files:**
- Modify: `app.js` (`statsOf`, `ruleFields`, `readRules`, `describe`, `roomPage` 새 방 만들기, `reactBox`)

**Interfaces:**
- Consumes: `counted` (Task 1), `need_check`/`p_check` (Task 2)

- [ ] **Step 1:** `statsOf` 필터를 `counted(w, room().need_check)`로.
- [ ] **Step 2:** `ruleFields`에 체크박스 `name="need_check"` 라벨 "친구 확인 필요 (혼자 쓰는 방이면 끄기)", 기본 체크; `readRules`가 `need_check` 읽음; `describe`가 `need_check != null`일 때 "친구 확인 필요/바로 인정" 표시; `create_room` 호출에 `p_check`.
- [ ] **Step 3:** `reactBox(w)`: 현재 방 `need_check === false`이고 끝 사진 있으면 확인 버튼 대신 "✓ 바로 인정".
- [ ] **Step 4:** `node --check app.js && node rules.test.js` → 통과
- [ ] **Step 5:** 배포 후 브라우저 확인: 방 설정 화면에 체크박스, 기존 방 규칙에 "친구 확인 필요" 표시, 콘솔 에러 없음.
- [ ] **Step 6:** commit `feat: 친구 확인 끄기 (혼자 방)`
