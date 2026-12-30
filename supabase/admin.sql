-- KYPRO: allowlist de administradores.
-- Execute depois de schema.sql. Somente o projeto/operador com service_role deve inserir admins.
create table if not exists public.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.admin_users enable row level security;
revoke all on public.admin_users from anon, authenticated;
-- Para promover a conta administrativa, descubra o UUID do perfil e execute:
-- insert into public.admin_users(user_id)
-- select id from public.profiles where username = 'SEU_USUARIO'
-- on conflict do nothing;
