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
    const authHeader = req.headers.get("Authorization") || "";
    const token = authHeader.replace(/^Bearer\s+/i, "");
    if (!token) return reply({ error: "Entre com sua conta administrativa." }, 401);

    const url = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const userClient = createClient(url, anonKey, { auth: { persistSession: false } });
    const admin = createClient(url, serviceKey, { auth: { persistSession: false } });

    const { data: authData, error: authError } = await userClient.auth.getUser(token);
    if (authError || !authData.user) return reply({ error: "Sessão inválida. Entre novamente." }, 401);
    const { data: allowed, error: allowError } = await admin.from("admin_users")
      .select("user_id").eq("user_id", authData.user.id).maybeSingle();
    if (allowError || !allowed) return reply({ error: "Esta conta não tem permissão administrativa." }, 403);

    const { action } = await req.json();
    if (action !== "overview") return reply({ error: "Ação não permitida." }, 400);

    const [profiles, follows, posts, messages] = await Promise.all([
      admin.from("profiles").select("id,username,display_name,is_private,is_verified,created_at", { count: "exact" }).order("created_at", { ascending: false }).limit(100),
      admin.from("follows").select("id", { count: "exact", head: true }).eq("status", "accepted"),
      admin.from("posts").select("id", { count: "exact", head: true }),
      admin.from("messages").select("id", { count: "exact", head: true }),
    ]);
    const failure = profiles.error || follows.error || posts.error || messages.error;
    if (failure) return reply({ error: "Não foi possível carregar os dados. Confira se os SQLs da KYPRO foram executados." }, 500);
    return reply({
      stats: { users: profiles.count || 0, followers: follows.count || 0, posts: posts.count || 0, messages: messages.count || 0 },
      users: profiles.data || [],
    });
  } catch {
    return reply({ error: "Falha ao processar o painel administrativo." }, 500);
  }
});
