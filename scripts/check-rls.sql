-- Fails unless every table we made has row-level security on and no policies, so the
-- Supabase Data API can't read or change anything. CI runs this after applying all migrations.
-- Our migrations run as `postgres`. Supabase's own tables belong to other roles.
do $$
declare
  problems text;
begin
  select string_agg(problem, E'\n' order by problem) into problems
  from (
    select format('%s: row-level security is off. Add: alter table %1$s enable row level security;',
                  c.oid::regclass) as problem
    from pg_class c
    where c.relkind in ('r', 'p')
      and c.relowner = 'postgres'::regrole
      and c.relnamespace <> 'supabase_migrations'::regnamespace
      and not c.relrowsecurity
    union all
    select format('%s: remove the policy "%s". Data goes through FastAPI, never the Data API.',
                  p.polrelid::regclass, p.polname)
    from pg_policy p
    join pg_class c on c.oid = p.polrelid
    where c.relowner = 'postgres'::regrole
  ) found;

  if problems is not null then
    raise exception E'\n%', problems;
  end if;
end $$;
