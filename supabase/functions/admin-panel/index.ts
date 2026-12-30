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
    const token = (req.headers.get("Authorization") || "").replace(/^Bearer\\s+/i, "");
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

    const body = await req.json();
    if (body.action === "set_simulated_followers") {
      const username = String(body.username || "").trim().replace(/^@/, "");
      const amount = body.amount;
      if (!/^[a-zA-Z0-9_.]{3,24}$/.test(username)) return reply({ error: "Informe um usuário KYPRO válido." }, 400);
      if (!Number.isInteger(amount) || amount < 0 || amount > 1000000) {
        return reply({ error: "A quantidade deve ser um número inteiro entre 0 e 1.000.000." }, 400);
      }
      const { data: profile, error: profileError } = await admin.from("profiles")
        .select("id,username").eq("username", username).maybeSingle();
      if (profileError) return reply({ error: "Não foi possível localizar a conta." }, 500);
      if (!profile) return reply({ error: "Usuário não encontrado no KYPRO." }, 404);
      const { error: saveError } = await admin.from("simulated_followers").upsert({
        profile_id: profile.id, amount, updated_at: new Date().toISOString(),
      }, { onConflict: "profile_id" });
      if (saveError) return reply({ error: "Falha ao salvar a simulação. Execute supabase/simulated-followers.sql." }, 500);
      return reply({ ok: true, username: profile.username, simulated_followers: amount });
    }

    if (body.action !== "overview") return reply({ error: "Ação não permitida." }, 400);
    const [profiles, follows, posts, messages, simulations] = await Promise.all([
      admin.from("profiles").select("id,username,display_name,is_private,is_verified,created_at", { count: "exact" }).order("created_at", { ascending: false }).limit(100),
      admin.from("follows").select("id", { count: "exact", head: true }).eq("status", "accepted"),
      admin.from("posts").select("id", { count: "exact", head: true }),
      admin.from("messages").select("id", { count: "exact", head: true }),
      admin.from("simulated_followers").select("profile_id,amount"),
    ]);
    const failure = profiles.error || follows.error || posts.error || messages.error || simulations.error;
    if (failure) return reply({ error: "Não foi possível carregar os dados. Confira se os SQLs da KYPRO foram executados." }, 500);
    const simulated = new Map((simulations.data || []).map((row) => [row.profile_id, row.amount]));
    return reply({
      stats: { users: profiles.count || 0, followers: follows.count || 0, posts: posts.count || 0, messages: messages.count || 0 },
      users: (profiles.data || []).map((profile) => ({
        ...profile, simulated_followers: simulated.get(profile.id) || 0,
      })),
    });
  } catch {
    return reply({ error: "Falha ao processar o painel administrativo." }, 500);
  }
});
