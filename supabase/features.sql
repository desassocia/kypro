-- KYPRO: stories e notificacoes (migracao v2)
-- Execute depois de schema.sql e messaging.sql.

create table if not exists public.stories (
 id uuid primary key default gen_random_uuid(),
 author_id uuid not null references public.profiles(id) on delete cascade,
 media_url text not null,
 caption text not null default '' check (char_length(caption)<=240),
 created_at timestamptz not null default now(),
 expires_at timestamptz not null default (now()+interval '24 hours'),
 check (expires_at>created_at)
);
create index if not exists stories_author_expiry_idx on public.stories(author_id,expires_at desc);
alter table public.stories enable row level security;
drop policy if exists stories_read_visible on public.stories;
create policy stories_read_visible on public.stories for select to anon,authenticated
using (expires_at>now() and public.kypro_can_view_profile(author_id)
 and (not exists(select 1 from public.profiles p where p.id=author_id and p.followers_only_stories)
 or public.kypro_is_following(author_id) or author_id=(select auth.uid())));
drop policy if exists stories_insert_own on public.stories;
create policy stories_insert_own on public.stories for insert to authenticated
with check (author_id=(select auth.uid()) and expires_at>created_at and expires_at<=created_at+interval '25 hours');
drop policy if exists stories_delete_own on public.stories;
create policy stories_delete_own on public.stories for delete to authenticated using (author_id=(select auth.uid()));

create table if not exists public.notifications (
 id uuid primary key default gen_random_uuid(),
 recipient_id uuid not null references public.profiles(id) on delete cascade,
 actor_id uuid references public.profiles(id) on delete set null,
 kind text not null check (kind in ('follow','follow_request','like','comment','message')),
 post_id uuid references public.posts(id) on delete cascade,
 message_id uuid references public.messages(id) on delete cascade,
 created_at timestamptz not null default now(),
 read_at timestamptz,
 check (actor_id is null or actor_id<>recipient_id)
);
create index if not exists notifications_recipient_created_idx on public.notifications(recipient_id,created_at desc);
alter table public.notifications enable row level security;
drop policy if exists notifications_read_own on public.notifications;
create policy notifications_read_own on public.notifications for select to authenticated using (recipient_id=(select auth.uid()));
drop policy if exists notifications_mark_own_read on public.notifications;
create policy notifications_mark_own_read on public.notifications for update to authenticated using (recipient_id=(select auth.uid())) with check (recipient_id=(select auth.uid()));
revoke update on public.notifications from anon,authenticated;
grant update (read_at) on public.notifications to authenticated;

create or replace function public.kypro_notify_follow()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into public.notifications(recipient_id,actor_id,kind)
 values(new.followed_id,new.follower_id,case when new.status='accepted' then 'follow' else 'follow_request' end);
 return new;
end; $$;
drop trigger if exists kypro_follow_notification on public.follows;
create trigger kypro_follow_notification after insert on public.follows for each row execute function public.kypro_notify_follow();

create or replace function public.kypro_notify_like()
returns trigger language plpgsql security definer set search_path=public as $$
declare owner_id uuid;
begin
 select author_id into owner_id from public.posts where id=new.post_id;
 if owner_id is not null and owner_id<>new.user_id then
  insert into public.notifications(recipient_id,actor_id,kind,post_id) values(owner_id,new.user_id,'like',new.post_id);
 end if;
 return new;
end; $$;
drop trigger if exists kypro_like_notification on public.post_likes;
create trigger kypro_like_notification after insert on public.post_likes for each row execute function public.kypro_notify_like();

create or replace function public.kypro_notify_comment()
returns trigger language plpgsql security definer set search_path=public as $$
declare owner_id uuid;
begin
 select author_id into owner_id from public.posts where id=new.post_id;
 if owner_id is not null and owner_id<>new.user_id then
  insert into public.notifications(recipient_id,actor_id,kind,post_id) values(owner_id,new.user_id,'comment',new.post_id);
 end if;
 return new;
end; $$;
drop trigger if exists kypro_comment_notification on public.comments;
create trigger kypro_comment_notification after insert on public.comments for each row execute function public.kypro_notify_comment();

create or replace function public.kypro_notify_message()
returns trigger language plpgsql security definer set search_path=public as $$
declare recipient uuid;
begin
 select case when c.user_low=new.sender_id then c.user_high else c.user_low end into recipient
 from public.conversations c where c.id=new.conversation_id;
 if recipient is not null then
  insert into public.notifications(recipient_id,actor_id,kind,message_id) values(recipient,new.sender_id,'message',new.id);
 end if;
 return new;
end; $$;
drop trigger if exists kypro_message_notification on public.messages;
create trigger kypro_message_notification after insert on public.messages for each row execute function public.kypro_notify_message();

-- Stories expiradas deixam de ser visiveis pela politica RLS; configure limpeza agendada.
