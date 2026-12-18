-- Task priority (0–5, 2 = neutral) and Hit Me pass counter.
--
-- priority:  0–1 "bad", 2 neutral (default), 3–5 "good". Hit Me picks only
--            from the highest-priority tier among suggestible tasks.
-- hit_count: number of Hit Me passes over the task since its priority was last
--            set; after 3 passes on a 3–5 task the app offers to downgrade it.
--
-- Both columns are smallint. Idempotent. Apply via the Supabase dashboard SQL editor BEFORE deploying a
-- client build that selects these columns.

alter table public."Tasks"
  add column if not exists priority smallint not null default 2,
  add column if not exists hit_count smallint not null default 0;

-- priority may already exist (added via the table editor) as a NULLABLE
-- column: backfill and tighten it so it matches the definition above.
update public."Tasks" set priority = 2 where priority is null;
alter table public."Tasks"
  alter column priority set default 2,
  alter column priority set not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'tasks_priority_range'
      and conrelid = 'public."Tasks"'::regclass
  ) then
    alter table public."Tasks"
      add constraint tasks_priority_range check (priority between 0 and 5);
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname = 'tasks_hit_count_nonneg'
      and conrelid = 'public."Tasks"'::regclass
  ) then
    alter table public."Tasks"
      add constraint tasks_hit_count_nonneg check (hit_count between 0 and 32767);
  end if;
end $$;
