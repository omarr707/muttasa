// «المحلّل»: يقرأ ملخص أسبوع المستخدم (أرقام مجمّعة فقط) ويرجّع
// 3 ملاحظات واقتراح واحد. بدون نصيحة طبية، والمستخدم يوافق على أي تغيير.
//
// الأسرار (Supabase › Edge Functions › Secrets): ANTHROPIC_API_KEY
// (SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY موجودة تلقائيًا).

import Anthropic from "npm:@anthropic-ai/sdk@1.12.0";
import { createClient } from "npm:@supabase/supabase-js@2.86.0";

const MODEL = "claude-opus-5-5";
const WEEKLY_LIMIT = 3;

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

const SYSTEM = `أنت «المحلّل» في تطبيق مُتَّسَع لتنظيم اليوم. يوصلك ملخص أسبوع شخص بالأرقام فقط (نسب، متوسطات، أوقات).
اكتب بالعربي السعودي البسيط، جمل قصيرة، بدون مبالغة ولا مدح زايد.
- headline: جملة وحدة تلخص أسبوعه.
- observations: 3 ملاحظات بالضبط، كل وحدة مبنية على رقم من الملخص (اذكر الرقم). وحدة على الأقل عن شي ماشي زين. tone = good لو الشي ماشي زين أو تحسّن، وwatch لو يحتاج انتباه.
- دوّر على السبب مو بس الرقم: قارن بالأسبوع اللي قبله (الحقول اللي آخرها last_week)، وشف أي وقت من اليوم أو أي يوم يطيح فيه (by_time وby_day وmissed_on)، واربط بين شيئين لو الأرقام تدعمه. لا تكرر نفس الفكرة مرتين، ولا تعيد app_noticed بالنص.
- last_suggestion لو موجود: applied=true قل بإيجاز هل أثّر من الأرقام، وapplied=false لا تعيد نفس الاقتراح.
- الأوقات اكتبها 12 ساعة مثل 5:30 م، والمدد بالدقائق أو الساعات.
- suggestion: اقتراح واحد صغير وعملي يقدر يطبقه الأسبوع الجاي على نشاط موجود في الملخص (target = اسم النشاط كما هو في الملخص، أو "" لو عام). action واحد من: move_earlier, move_later, shorten, add_reminder, none. مع move_earlier وmove_later اكتب time الوقت الجديد بصيغة HH:MM (24 ساعة)، ومع shorten اكتب minutes المدة الجديدة. غير كذا time = "" وminutes = 0. الوقت المقترح لازم يكون من وقت يلتزم فيه أكثر حسب by_time، وقريب من usual_time.
قواعد: لا تعطي نصيحة طبية ولا تفسّر قراءات صحية (السكر، الضغط…) ولا تقترح أدوية أو جرعات أو حمية؛ لو ذكرت الصحة قل "راجعها مع طبيبك" بس. لا تخترع أرقام مو موجودة. لو البيانات قليلة قل كذا بصراحة.`;

const SCHEMA = {
  type: "object",
  properties: {
    headline: { type: "string" },
    observations: {
      type: "array",
      items: {
        type: "object",
        properties: {
          title: { type: "string" },
          detail: { type: "string" },
          tone: { type: "string", enum: ["good", "watch"] },
        },
        required: ["title", "detail", "tone"],
        additionalProperties: false,
      },
    },
    suggestion: {
      type: "object",
      properties: {
        title: { type: "string" },
        detail: { type: "string" },
        target: { type: "string" },
        action: {
          type: "string",
          enum: ["move_earlier", "move_later", "shorten", "add_reminder", "none"],
        },
        time: { type: "string" },
        minutes: { type: "integer" },
      },
      required: ["title", "detail", "target", "action", "time", "minutes"],
      additionalProperties: false,
    },
  },
  required: ["headline", "observations", "suggestion"],
  additionalProperties: false,
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  if (!Deno.env.get("ANTHROPIC_API_KEY")) {
    return json({ error: "not_configured" }, 503);
  }

  // من المستخدم؟ (رمز الدخول من التطبيق)
  const token = (req.headers.get("Authorization") ?? "").replace(
    /^Bearer\s+/i,
    "",
  );
  const admin = createClient(url, service, {
    auth: { persistSession: false },
  });
  const { data: who, error: authErr } = await admin.auth.getUser(token);
  if (authErr || !who?.user) return json({ error: "auth" }, 401);
  const userId = who.user.id;

  // الحد: 3 تحاليل في آخر 7 أيام.
  const since = new Date(Date.now() - 7 * 24 * 3600 * 1000).toISOString();
  const { count } = await admin
    .from("analyst_runs")
    .select("id", { count: "exact", head: true })
    .eq("user_id", userId)
    .gte("created_at", since);
  const used = count ?? 0;
  if (used >= WEEKLY_LIMIT) {
    return json({ error: "limit", used, limit: WEEKLY_LIMIT }, 429);
  }

  let summary: unknown;
  try {
    summary = (await req.json())?.summary;
  } catch {
    return json({ error: "body" }, 400);
  }
  const text = JSON.stringify(summary ?? null);
  if (!summary || text.length > 20000) return json({ error: "body" }, 400);

  const client = new Anthropic();
  let response;
  try {
    response = await client.beta.messages.create({
      model: MODEL,
      max_tokens: 16000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      output_config: {
        effort: "medium",
        format: { type: "json_schema", schema: SCHEMA },
      },
      system: SYSTEM,
      messages: [
        {
          role: "user",
          content: `ملخص الأسبوع (JSON):\n${text}`,
        },
      ],
    });
  } catch (e) {
    if (e instanceof Anthropic.RateLimitError) return json({ error: "busy" }, 503);
    if (e instanceof Anthropic.APIError) {
      console.error("anthropic", e.status, e.message);
      return json({ error: "upstream" }, 502);
    }
    throw e;
  }

  if (response.stop_reason === "refusal") return json({ error: "refusal" }, 422);
  const out = response.content.find((b) => b.type === "text");
  if (!out || out.type !== "text") return json({ error: "empty" }, 502);
  let result: unknown;
  try {
    result = JSON.parse(out.text);
  } catch {
    return json({ error: "parse" }, 502);
  }

  await admin.from("analyst_runs").insert({
    user_id: userId,
    model: response.model,
    input_tokens: response.usage.input_tokens,
    output_tokens: response.usage.output_tokens,
    result,
  });

  return json({ result, used: used + 1, limit: WEEKLY_LIMIT });
});
