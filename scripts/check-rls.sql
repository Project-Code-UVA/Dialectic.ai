-- Fails if the Supabase Data API could read, change or run anything we made. Every table
-- needs row-level security on and no policies, and nothing may get around that. CI runs this
-- after applying all migrations.
-- Our migrations run as `postgres`. Supabase's own objects belong to other roles or to an
-- extension.
do $$
declare
  problems text;
begin
  with ours as (
    select c.oid, c.oid::regclass as name, c.relkind, c.relrowsecurity, c.reloptions, c.relnamespace
    from pg_class c
    where c.relowner = 'postgres'::regrole
      and c.relnamespace <> 'supabase_migrations'::regnamespace
      and not exists (
        select from pg_depend d
        where d.classid = 'pg_class'::regclass and d.objid = c.oid and d.deptype = 'e'
      )
  ),
  -- The Data API signs in as one of these.
  api as (
    select oid as role from pg_roles where rolname in ('anon', 'authenticated')
  )
  select string_agg(problem, E'\n' order by problem) into problems
  from (
    select format('%s: row-level security is off. Add: alter table %1$s enable row level security;',
                  name) as problem
    from ours
    where relkind in ('r', 'p') and not relrowsecurity
    union all
    select format('%s: remove the policy "%s". Data goes through FastAPI, never the Data API.',
                  ours.name, p.polname)
    from pg_policy p
    join ours on ours.oid = p.polrelid
    union all
    -- A view reads its tables as its owner, who isn't held back by row-level security.
    select format('%s: this view skips row-level security. Add: alter view %1$s set (security_invoker = true);',
                  name)
    from ours
    where relkind = 'v'
      and not exists (
        select from pg_options_to_table(reloptions)
        where option_name = 'security_invoker' and option_value::boolean
      )
    union all
    -- These can't have row-level security at all.
    select format('%s: the Data API can read this. Add: revoke all on %1$s from public, anon, authenticated;',
                  name)
    from ours
    where relkind in ('m', 'f')
      and exists (
        select from api
        where has_schema_privilege(role, relnamespace, 'usage')
          and has_any_column_privilege(role, ours.oid, 'select, insert, update')
      )
    union all
    -- These run as their owner too. Triggers can't be called directly, so they are fine.
    select format('%s: the Data API can call this function, and it skips row-level security. '
                  'Add: revoke execute on %s %1$s from public, anon, authenticated;',
                  p.oid::regprocedure, case p.prokind when 'p' then 'procedure' else 'function' end)
    from pg_proc p
    where p.prosecdef
      and p.proowner = 'postgres'::regrole
      and p.prorettype not in ('trigger'::regtype, 'event_trigger'::regtype)
      and not exists (
        select from pg_depend d
        where d.classid = 'pg_proc'::regclass and d.objid = p.oid and d.deptype = 'e'
      )
      and exists (
        select from api
        where has_schema_privilege(role, p.pronamespace, 'usage')
          and has_function_privilege(role, p.oid, 'execute')
      )
  ) found;

  if problems is not null then
    raise exception E'\n%', problems;
  end if;
end $$;
