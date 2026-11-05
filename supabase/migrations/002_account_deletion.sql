-- Lets a signed-in user delete their own account (App Store guideline 5.1.1).
-- Rows in plans / workout_logs / custom_exercises cascade from auth.users.

create or replace function public.delete_own_account()
returns void
language sql
security definer
set search_path = public
as $$
    delete from auth.users where id = auth.uid();
$$;

revoke all on function public.delete_own_account() from public;
grant execute on function public.delete_own_account() to authenticated;
