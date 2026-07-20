-- Host application requirements: structured applicant details.
--
-- The iOS "Apply to be a Host" flow now collects contact + location (for regional
-- game matching), experience/frequency, and required eligibility + legal
-- agreements — instead of a single free-text pitch. All columns are additive and
-- nullable/defaulted so existing pending applications and the web review portal
-- keep working unchanged. `message` continues to hold the free-text experience pitch.
--
-- No RLS change: the existing "Applicants create their own" INSERT policy
-- (with check `user_id = auth.uid() and status = 'pending'`) is column-agnostic, and
-- the "Admins read all applications" / "Applicants read their own" SELECT policies
-- already cover the new columns.

alter table public.host_applications
    add column if not exists phone              text,
    add column if not exists city               text,
    add column if not exists postal_code        text,
    add column if not exists intended_frequency text,
    add column if not exists is_adult           boolean not null default false,
    add column if not exists agreed_conduct     boolean not null default false,
    add column if not exists agreed_liability   boolean not null default false;

comment on column public.host_applications.phone is 'Host contact phone — how ops/facility managers reach them about a game.';
comment on column public.host_applications.city is 'Host home city — used to route games in their region.';
comment on column public.host_applications.postal_code is 'Host ZIP/postal code — used to route games in their region.';
comment on column public.host_applications.intended_frequency is 'How often the applicant intends to host (e.g. weekly).';
comment on column public.host_applications.is_adult is 'Applicant confirmed they are 18 or older.';
comment on column public.host_applications.agreed_conduct is 'Applicant agreed to the Host Code of Conduct.';
comment on column public.host_applications.agreed_liability is 'Applicant accepted the Host Liability Waiver.';
