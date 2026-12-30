-- KYPRO: contadores de seguidores simulados para testes administrativos.
-- Esses valores NÃO criam relações na tabela follows e devem ser identificados como simulados.
create table if not exists public.simulated_followers (
  profile_id uuid primary key references public.profiles(id) on delete cascade,
  amount integer not null default 0 check (amount between 0 and 1000000),
  updated_at timestamptz not null default now()
);
alter table public.simulated_followers enable row level security;
revoke all on public.simulated_followers from anon, authenticated;
