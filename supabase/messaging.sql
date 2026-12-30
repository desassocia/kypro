-- KYPRO: seguidores e mensagens privadas (migração v1)
-- Execute depois de supabase/schema.sql no SQL Editor do Supabase.

-- Contas públicas aceitam seguidores automaticamente; contas privadas ficam pendentes.
-- A política de INSERT também permite o status 'accepted' gerado pelo trigger para perfis públicos.
drop policy if exists "follows_request_self" on public.follows;
create policy "follows_request_self" on public.follows for insert to authenticated
with check (
  follower_id = (select auth.uid())
  and followed_id <> (select auth.uid())
  and (
    status = 'pending'
    or (status = 'accepted' and exists (
      select 1 from public.profiles p where p.id = followed_id and p.is_private = false
    ))
  )
);
create or replace function public.kypro_set_follow_status()
returns trigger language plpgsql security definer set search_path = public
as $$
declare target_private boolean;
begin
  select is_private into target_private from public.profiles where id = new.followed_id;
  if target_private is null then raise exception 'Perfil não encontrado'; end if;
  if target_private then
    new.status := 'pending';
  else
    new.status := 'accepted';
  end if;
  return new;
end;
$$;
drop trigger if exists kypro_follow_status_before_insert on public.follows;
create trigger kypro_follow_status_before_insert
before insert on public.follows
for each row execute function public.kypro_set_follow_status();

-- Conversas diretas: uma conversa única por par de usuários.
create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  user_low uuid not null references public.profiles(id) on delete cascade,
  user_high uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (user_low < user_high),
  unique (user_low, user_high)
);
create index if not exists conversations_low_updated_idx on public.conversations(user_low,updated_at desc);
create index if not exists conversations_high_updated_idx on public.conversations(user_high,updated_at desc);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 4000),
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index if not exists messages_conversation_created_idx on public.messages(conversation_id,created_at desc);

-- Bloqueios impedem novas conversas e mensagens entre os envolvidos.
create table if not exists public.user_blocks (
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id,blocked_id),
  check (blocker_id <> blocked_id)
);

create or replace function public.kypro_is_blocked(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.user_blocks
    where (blocker_id = a and blocked_id = b)
       or (blocker_id = b and blocked_id = a)
  );
$$;

-- Regras de acesso: apenas participantes enxergam conversas e mensagens.
alter table public.conversations enable row level security;
alter table public.messages enable row level security;
alter table public.user_blocks enable row level security;

drop policy if exists "conversations_read_participant" on public.conversations;
create policy "conversations_read_participant" on public.conversations
for select to authenticated
using ((select auth.uid()) in (user_low,user_high));

drop policy if exists "conversations_create_participant" on public.conversations;
create policy "conversations_create_participant" on public.conversations
for insert to authenticated
with check (
  (select auth.uid()) in (user_low,user_high)
  and not public.kypro_is_blocked(user_low,user_high)
  and (
    exists (
      select 1 from public.profiles p
      where p.id = case when user_low = (select auth.uid()) then user_high else user_low end
        and p.messages_from_following_only = false
    )
    or public.kypro_is_following(
      case when user_low = (select auth.uid()) then user_high else user_low end
    )
  )
);

drop policy if exists "messages_read_participant" on public.messages;
create policy "messages_read_participant" on public.messages
for select to authenticated
using (exists (
  select 1 from public.conversations c
  where c.id = conversation_id
    and (select auth.uid()) in (c.user_low,c.user_high)
));

drop policy if exists "messages_send_participant" on public.messages;
create policy "messages_send_participant" on public.messages
for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and exists (
    select 1 from public.conversations c
    where c.id = conversation_id
      and (select auth.uid()) in (c.user_low,c.user_high)
      and not public.kypro_is_blocked(c.user_low,c.user_high)
  )
);

drop policy if exists "messages_mark_read" on public.messages;
create policy "messages_mark_read" on public.messages
for update to authenticated
using (
  sender_id <> (select auth.uid())
  and exists (
    select 1 from public.conversations c
    where c.id = conversation_id and (select auth.uid()) in (c.user_low,c.user_high)
  )
)
with check (
  sender_id <> (select auth.uid())
  and exists (
    select 1 from public.conversations c
    where c.id = conversation_id and (select auth.uid()) in (c.user_low,c.user_high)
  )
);
grant update (read_at) on public.messages to authenticated;

drop policy if exists "blocks_read_own" on public.user_blocks;
create policy "blocks_read_own" on public.user_blocks
for select to authenticated using (blocker_id = (select auth.uid()));
drop policy if exists "blocks_add_own" on public.user_blocks;
create policy "blocks_add_own" on public.user_blocks
for insert to authenticated with check (blocker_id = (select auth.uid()));
drop policy if exists "blocks_remove_own" on public.user_blocks;
create policy "blocks_remove_own" on public.user_blocks
for delete to authenticated using (blocker_id = (select auth.uid()));

-- Atualiza o horário da conversa quando uma mensagem nova chega.
create or replace function public.kypro_touch_conversation()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  update public.conversations set updated_at = new.created_at where id = new.conversation_id;
  return new;
end;
$$;
drop trigger if exists kypro_message_touch_conversation on public.messages;
create trigger kypro_message_touch_conversation
after insert on public.messages
for each row execute function public.kypro_touch_conversation();

-- Realtime pode ser habilitado no painel Supabase para a tabela messages.
