import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Método não permitido." }, 405);

  try {
    const { action, username, password, display_name } = await req.json();
    const cleanUsername = String(username ?? "").trim().toLowerCase();
    const cleanPassword = String(password ?? "");
    if (!/^[a-z0-9_.]{3,24}$/.test(cleanUsername)) {
      return reply({ error: "Use um usuário de 3 a 24 caracteres: letras, números, ponto ou underline." }, 400);
    }
    if (cleanPassword.length < 8 || cleanPassword.length > 72) {
      return reply({ error: "A senha deve ter entre 8 e 72 caracteres." }, 400);
    }

    const url = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
    const publicClient = createClient(url, anonKey, { auth: { persistSession: false } });

    if (action === "register") {
      const displayName = String(display_name ?? cleanUsername).trim().slice(0, 40) || cleanUsername;
      const internalEmail = `${crypto.randomUUID()}@login.kypro.invalid`;
      const { data: created, error: createError } = await admin.auth.admin.createUser({
        email: internalEmail,
        password: cleanPassword,
        email_confirm: true,
        user_metadata: { username: cleanUsername },
      });
      if (createError || !created.user) return reply({ error: createError?.message ?? "Não foi possível criar o acesso." }, 400);

      const { error: profileError } = await admin.from("profiles").insert({
        id: created.user.id, username: cleanUsername, display_name: displayName,
      });
      if (profileError) {
        await admin.auth.admin.deleteUser(created.user.id);
        return reply({ error: profileError.code === "23505" ? "Esse nome de usuário já está em uso." : "Não foi possível criar o perfil." }, 400);
      }
      const { data: session, error: loginError } = await publicClient.auth.signInWithPassword({
        email: internalEmail, password: cleanPassword,
      });
      if (loginError || !session.session) return reply({ error: "Acesso criado. Entre com seu usuário e senha." }, 200);
      return reply({ access_token: session.session.access_token, refresh_token: session.session.refresh_token, username: cleanUsername });
    }

    if (action === "login") {
      const { data: profile, error: profileError } = await admin.from("profiles")
        .select("id,username").eq("username", cleanUsername).maybeSingle();
      if (profileError || !profile) return reply({ error: "Usuário ou senha incorretos." }, 401);
      const { data: authUser, error: userError } = await admin.auth.admin.getUserById(profile.id);
      const internalEmail = authUser.user?.email;
      if (userError || !internalEmail) return reply({ error: "Usuário ou senha incorretos." }, 401);
      const { data: session, error: loginError } = await publicClient.auth.signInWithPassword({
        email: internalEmail, password: cleanPassword,
      });
      if (loginError || !session.session) return reply({ error: "Usuário ou senha incorretos." }, 401);
      return reply({ access_token: session.session.access_token, refresh_token: session.session.refresh_token, username: cleanUsername });
    }
    return reply({ error: "Ação inválida." }, 400);
  } catch {
    return reply({ error: "Não foi possível processar o pedido. Tente novamente." }, 500);
  }
});
