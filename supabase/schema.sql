-- KYPRO: base inicial de perfis, verificação, seguidores e privacidade.
-- Execute no SQL Editor do Supabase. Revise as políticas antes de abrir o app ao público.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique not null check (username ~ '^[a-zA-Z0-9_.]{3,24}$'),
  display_name text not null default 'Novo usuário',
  bio text not null default '' check (char_length(bio) <= 160),
  avatar_url text,
  is_private boolean not null default false,
  is_verified boolean not null default false,
  show_followers boolean not null default true,
  show_following boolean not null default true,
  followers_only_posts boolean not null default false,
  followers_only_stories boolean not null default false,
  messages_from_following_only boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.follows (
  id uuid primary key default gen_random_uuid(),
  follower_id uuid not null references public.profiles(id) on delete cascade,
  followed_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted')),
  created_at timestamptz not null default now(),
  unique (follower_id, followed_id),
  check (follower_id <> followed_id)
);
create index if not exists follows_followed_status_idx on public.follows(followed_id,status);
create index if not exists follows_follower_status_idx on public.follows(follower_id,status);

create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.profiles(id) on delete cascade,
  body text not null default '' check (char_length(body) <= 2200),
  media_url text,
  visibility text not null default 'public' check (visibility in ('public','followers','private')),
  created_at timestamptz not null default now()
);
create index if not exists posts_author_created_idx on public.posts(author_id,created_at desc);

create table if not exists public.post_likes (
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(post_id,user_id)
);
create table if not exists public.comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default now()
);

-- Funções SECURITY DEFINER evitam recursão entre políticas de perfis/seguidores.
create or replace function public.kypro_is_following(target_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.follows f
    where f.follower_id = (select auth.uid())
      and f.followed_id = target_id and f.status = 'accepted'
  );
$$;

create or replace function public.kypro_can_view_profile(target_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select target_id = (select auth.uid())
    or exists (
      select 1 from public.profiles p
      where p.id = target_id
        and (p.is_private = false or exists (
          select 1 from public.follows f
          where f.follower_id = (select auth.uid())
            and f.followed_id = target_id and f.status = 'accepted'
        ))
    );
$$;

create or replace function public.kypro_can_view_follow_list(owner_id uuid, list_kind text)
returns boolean language sql stable security definer set search_path = public
as $$
  select owner_id = (select auth.uid()) or exists (
    select 1 from public.profiles p where p.id = owner_id
    and public.kypro_can_view_profile(owner_id)
    and case when list_kind = 'followers' then p.show_followers else p.show_following end
  );
$$;

alter table public.profiles enable row level security;
alter table public.follows enable row level security;
alter table public.posts enable row level security;
alter table public.post_likes enable row level security;
alter table public.comments enable row level security;

-- Perfil: dados só aparecem conforme privacidade; cada pessoa edita apenas o próprio perfil.
drop policy if exists "profiles_read_visible" on public.profiles;
create policy "profiles_read_visible" on public.profiles for select to anon, authenticated
using (public.kypro_can_view_profile(id));
drop policy if exists "profiles_insert_self" on public.profiles;
create policy "profiles_insert_self" on public.profiles for insert to authenticated
with check (id = (select auth.uid()) and is_verified = false);
drop policy if exists "profiles_update_self" on public.profiles;
create policy "profiles_update_self" on public.profiles for update to authenticated
using (id = (select auth.uid())) with check (
  id = (select auth.uid())
  and is_verified = (select p.is_verified from public.profiles p where p.id = (select auth.uid()))
);

-- Solicitações de seguir: perfil público aceita automaticamente no app; privado exige aprovação.
drop policy if exists "follows_read_related" on public.follows;
create policy "follows_read_related" on public.follows for select to authenticated
using (
  follower_id = (select auth.uid())
  or followed_id = (select auth.uid())
  or (status = 'accepted' and public.kypro_can_view_follow_list(followed_id,'followers'))
  or (status = 'accepted' and public.kypro_can_view_follow_list(follower_id,'following'))
);
drop policy if exists "follows_request_self" on public.follows;
create policy "follows_request_self" on public.follows for insert to authenticated
with check (
  follower_id = (select auth.uid())
  and followed_id <> (select auth.uid())
  and status = 'pending'
);
-- Só quem recebeu a solicitação pode aprovar/recusar. O solicitante cancela com DELETE.
revoke update on public.follows from anon, authenticated;
grant update (status) on public.follows to authenticated;
drop policy if exists "follows_manage_participants" on public.follows;
drop policy if exists "follows_recipient_respond" on public.follows;
create policy "follows_recipient_respond" on public.follows for update to authenticated
using (followed_id = (select auth.uid()) and status = 'pending')
with check (followed_id = (select auth.uid()) and status in ('accepted','pending'));
drop policy if exists "follows_delete_participants" on public.follows;
create policy "follows_delete_participants" on public.follows for delete to authenticated
using (follower_id = (select auth.uid()) or followed_id = (select auth.uid()));

-- Posts: perfil privado + visibilidade do post são aplicados juntos.
drop policy if exists "posts_read_by_visibility" on public.posts;
create policy "posts_read_by_visibility" on public.posts for select to anon, authenticated
using (
  author_id = (select auth.uid())
  or (
    public.kypro_can_view_profile(author_id)
    and (
      visibility = 'public'
      or (visibility = 'followers' and public.kypro_is_following(author_id))
    )
  )
);
drop policy if exists "posts_insert_own" on public.posts;
create policy "posts_insert_own" on public.posts for insert to authenticated
with check (author_id = (select auth.uid()));
drop policy if exists "posts_update_own" on public.posts;
create policy "posts_update_own" on public.posts for update to authenticated
using (author_id = (select auth.uid())) with check (author_id = (select auth.uid()));
drop policy if exists "posts_delete_own" on public.posts;
create policy "posts_delete_own" on public.posts for delete to authenticated
using (author_id = (select auth.uid()));

-- Curtidas e comentários só podem ser feitos em publicações que o usuário consegue visualizar.
drop policy if exists "likes_read_visible_posts" on public.post_likes;
create policy "likes_read_visible_posts" on public.post_likes for select to anon, authenticated
using (exists (select 1 from public.posts p where p.id = post_id));
drop policy if exists "likes_insert_self" on public.post_likes;
create policy "likes_insert_self" on public.post_likes for insert to authenticated
with check (user_id = (select auth.uid()) and exists (select 1 from public.posts p where p.id = post_id));
drop policy if exists "likes_delete_self" on public.post_likes;
create policy "likes_delete_self" on public.post_likes for delete to authenticated
using (user_id = (select auth.uid()));

drop policy if exists "comments_read_visible_posts" on public.comments;
create policy "comments_read_visible_posts" on public.comments for select to anon, authenticated
using (exists (select 1 from public.posts p where p.id = post_id));
drop policy if exists "comments_insert_self" on public.comments;
create policy "comments_insert_self" on public.comments for insert to authenticated
with check (user_id = (select auth.uid()) and exists (select 1 from public.posts p where p.id = post_id));
drop policy if exists "comments_delete_self" on public.comments;
create policy "comments_delete_self" on public.comments for delete to authenticated
using (user_id = (select auth.uid()));

-- O selo de verificação é controlado pela administração no banco, nunca pelo usuário.
revoke update (is_verified) on public.profiles from anon, authenticated;
