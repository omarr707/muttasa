// «مشاركة»: إشعار مثل الواتساب لما ينزل شي يخصّك في مجموعة.
// التطبيق يرسل {item, event} بعد ما يكتب في القاعدة، والدالة تقرر مين يوصله:
//   new       طلعة/تصويت للكل، أو طلب موجّه لشخص واحد
//   confirmed تأكّد موعد طلعة (للكل)
//   changed   تغيّر موعد مؤكد (للي ردّوا عليه)
//   shop_done ملخّص تسوّق (للي مفعّلينه بس، مقفول افتراضيًا)
// وتحترم: الكتم لكل مجموعة، الحجب، و«أخفِ التفاصيل على شاشة القفل».
//
// الأسرار (Supabase › Edge Functions › Secrets):
//   APNS_KEY_ID, APNS_TEAM_ID, APNS_KEY (محتوى ملف .p8 كامل)
// (SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY موجودة تلقائيًا).

import { createClient } from "npm:@supabase/supabase-js@2.86.0";

const BUNDLE = "app.muttasa";
const APNS_HOST = "https://api.push.apple.com";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

const EVENTS = new Set(["new", "confirmed", "changed", "shop_done"]);

// ---------------------------------------------------------------------------
// APNs: توقيع ES256 بمفتاح .p8، ونعيد استخدامه 50 دقيقة.
// ---------------------------------------------------------------------------

let cachedJwt: { token: string; at: number } | null = null;

const b64url = (b: ArrayBuffer | Uint8Array | string) => {
  const bytes = typeof b === "string"
    ? new TextEncoder().encode(b)
    : new Uint8Array(b instanceof Uint8Array ? b : new Uint8Array(b));
  let s = "";
  for (const x of bytes) s += String.fromCharCode(x);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

async function apnsJwt(): Promise<string | null> {
  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  const pem = Deno.env.get("APNS_KEY");
  if (!keyId || !teamId || !pem) return null;
  const now = Math.floor(Date.now() / 1000);
  if (cachedJwt && now - cachedJwt.at < 50 * 60) return cachedJwt.token;
  const der = Uint8Array.from(
    atob(pem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "")),
    (c) => c.charCodeAt(0),
  );
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  const head = b64url(JSON.stringify({ alg: "ES256", kid: keyId }));
  const body = b64url(JSON.stringify({ iss: teamId, iat: now }));
  const sig = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(`${head}.${body}`),
  );
  const token = `${head}.${body}.${b64url(sig)}`;
  cachedJwt = { token, at: now };
  return token;
}

type Push = { title: string; body: string; group: string; item: string };

async function sendApns(jwt: string, token: string, p: Push) {
  const res = await fetch(`${APNS_HOST}/3/device/${token}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${jwt}`,
      "apns-topic": BUNDLE,
      "apns-push-type": "alert",
      "apns-priority": "10",
      "apns-collapse-id": p.item.slice(0, 64),
    },
    body: JSON.stringify({
      aps: {
        alert: { title: p.title, body: p.body },
        sound: "default",
        "thread-id": p.group,
      },
      group: p.group,
      item: p.item,
    }),
  });
  if (res.ok) return "ok";
  const r = await res.json().catch(() => ({}));
  return res.status === 410 || r?.reason === "BadDeviceToken" ||
      r?.reason === "Unregistered"
    ? "gone"
    : `err ${res.status} ${r?.reason ?? ""}`;
}

// ---------------------------------------------------------------------------

const cut = (s: string, n = 60) => (s.length > n ? s.slice(0, n - 1) + "…" : s);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const admin = createClient(url, service, {
    auth: { persistSession: false },
  });

  const token = (req.headers.get("authorization") ?? "").replace(
    /^Bearer\s+/i,
    "",
  );
  const { data: who, error: authErr } = await admin.auth.getUser(token);
  if (authErr || !who?.user) return json({ error: "auth" }, 401);
  const me = who.user.id;

  let input: { item?: string; event?: string };
  try {
    input = await req.json();
  } catch {
    return json({ error: "body" }, 400);
  }
  const itemId = input.item ?? "";
  const event = input.event ?? "";
  if (!/^[0-9a-f-]{36}$/i.test(itemId) || !EVENTS.has(event)) {
    return json({ error: "input" }, 400);
  }

  const { data: item } = await admin
    .from("shared_items")
    .select("id, group_id, kind, payload, created_by, deleted")
    .eq("id", itemId)
    .maybeSingle();
  if (!item || item.deleted) return json({ error: "item" }, 404);

  const { data: members } = await admin
    .from("group_members")
    .select("user_id, name, muted, shop_summary")
    .eq("group_id", item.group_id);
  const meRow = members?.find((m) => m.user_id === me);
  if (!meRow) return json({ error: "member" }, 403);

  // تأكيد وتغيير الموعد للمنظّم بس.
  if ((event === "confirmed" || event === "changed") && item.created_by !== me) {
    return json({ error: "owner" }, 403);
  }

  const { data: group } = await admin
    .from("groups")
    .select("name")
    .eq("id", item.group_id)
    .maybeSingle();

  const p = (item.payload ?? {}) as Record<string, unknown>;
  const text = cut(String(p.text ?? ""));
  const to = typeof p.to === "string" ? p.to : null;

  // مين يوصله؟
  let targets = (members ?? []).filter((m) => m.user_id !== me && !m.muted);
  let body = "";
  if (event === "new") {
    if (to) {
      targets = targets.filter((m) => m.user_id === to);
      body = `طلب لك من ${meRow.name}: ${text}`;
    } else if (item.kind === "event") {
      body = Array.isArray(p.opts)
        ? `اقتراح طلعة من ${meRow.name}: ${text}. اختر المواعيد اللي تناسبك`
        : `موعد جديد من ${meRow.name}: ${text}`;
    } else if (item.kind === "poll") {
      body = `سؤال من ${meRow.name}: ${text}`;
    } else {
      return json({ sent: 0, reason: "quiet" });
    }
  } else if (event === "confirmed") {
    body = `تأكّد موعد «${text}». افتحه وأكّد حضورك`;
  } else if (event === "changed") {
    const { data: resp } = await admin
      .from("shared_responses")
      .select("user_id")
      .eq("item_id", item.id);
    const answered = new Set((resp ?? []).map((r) => r.user_id));
    targets = targets.filter((m) => answered.has(m.user_id));
    body = `تغيّر موعد «${text}». موعدك القديم انلغى، أكّد الجديد`;
  } else if (event === "shop_done") {
    targets = targets.filter((m) => m.shop_summary);
    const since = new Date(Date.now() - 3 * 3600 * 1000).toISOString();
    const { count } = await admin
      .from("shared_items")
      .select("id", { count: "exact", head: true })
      .eq("group_id", item.group_id)
      .eq("kind", "shop")
      .eq("done_by", me)
      .gte("done_at", since);
    const n = count ?? 0;
    if (n === 0) return json({ sent: 0, reason: "nothing" });
    body = `تسوّق ${meRow.name}: انشطب ${n} ${n === 1 ? "غرض" : "أغراض"} من القائمة`;
  }
  if (targets.length === 0) return json({ sent: 0 });

  // اللي حاجبيني ما يوصلهم شي.
  const { data: blocks } = await admin
    .from("user_blocks")
    .select("blocker")
    .eq("blocked", me)
    .in("blocker", targets.map((t) => t.user_id));
  const blockedMe = new Set((blocks ?? []).map((b) => b.blocker));
  targets = targets.filter((t) => !blockedMe.has(t.user_id));
  if (targets.length === 0) return json({ sent: 0 });

  const { data: tokens } = await admin
    .from("push_tokens")
    .select("token, user_id, platform, hide_details")
    .in("user_id", targets.map((t) => t.user_id));
  const ios = (tokens ?? []).filter((t) => t.platform === "ios");
  if (ios.length === 0) return json({ sent: 0, reason: "no tokens" });

  const jwt = await apnsJwt();
  if (!jwt) return json({ sent: 0, reason: "apns not configured" });

  const title = cut(String(group?.name ?? "مُتَّسَع"), 40);
  let sent = 0;
  const gone: string[] = [];
  const errors: string[] = [];
  await Promise.all(
    ios.map(async (t) => {
      const push: Push = t.hide_details
        ? { title: "مُتَّسَع", body: "وصلك جديد في مجموعة", group: item.group_id, item: item.id }
        : { title, body, group: item.group_id, item: item.id };
      const r = await sendApns(jwt, t.token, push);
      if (r === "ok") sent++;
      else if (r === "gone") gone.push(t.token);
      else errors.push(r);
    }),
  );
  if (gone.length) await admin.from("push_tokens").delete().in("token", gone);
  return json({ sent, gone: gone.length, errors: errors.slice(0, 3) });
});
