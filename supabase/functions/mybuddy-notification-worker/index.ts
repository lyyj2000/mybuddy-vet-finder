import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const RESEND_URL = "https://api.resend.com/emails";
const WA_API_VERSION = Deno.env.get("WHATSAPP_API_VERSION") || "v22.0";

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
}
function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
function render(template: string, vars: Record<string, unknown>) {
  return template.replace(/{{\s*([a-zA-Z0-9_]+)\s*}}/g, (_m, key) =>
    String(vars[key] ?? ""));
}
function escHtml(s: string) {
  return s.replace(/[&<>"']/g, c => ({ "&":"&amp;", "<":"&lt;", ">":"&gt;", '"':"&quot;", "'":"&#39;" }[c]!));
}
function renderHtml(template: string, vars: Record<string, unknown>) {
  return template.replace(/{{\s*([a-zA-Z0-9_]+)\s*}}/g, (_m, key) =>
    escHtml(String(vars[key] ?? "")));
}
function stripHtml(value: string) {
  return value.replace(/<[^>]+>/g, " ").replace(/&nbsp;/g, " ")
    .replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
    .replace(/\s+/g, " ").trim();
}
function retryDelay(attempt: number) {
  return Math.min(60, Math.pow(2, Math.max(0, attempt - 1))) * 60_000;
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) return json({ error: "Worker database credentials are not configured." }, 503);
  const auth = req.headers.get("authorization") ?? "";
  const bearer = auth.startsWith("Bearer ") ? auth.slice(7) : "";
  // The Edge gateway verifies the JWT signature. Restrict this worker to service_role JWTs.
  let tokenRole = "";
  try {
    const payloadPart = bearer.split(".")[1];
    if (payloadPart) {
      const normalized = payloadPart.replace(/-/g, "+").replace(/_/g, "/");
      tokenRole = JSON.parse(atob(normalized.padEnd(Math.ceil(normalized.length / 4) * 4, "="))).role ?? "";
    }
  } catch { tokenRole = ""; }
  if (tokenRole !== "service_role") return json({ error: "Internal service access required." }, 403);

  const db = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: jobs, error: claimError } = await db.rpc("claim_mybuddy_notification_jobs", { p_limit: 10, p_lease_seconds: 180 });
  if (claimError) return json({ error: "Unable to claim notification jobs." }, 500);
  if (!jobs?.length) return json({ processed: 0, message: "No due notification jobs." });

  let processed = 0, delivered = 0, failed = 0, skipped = 0;
  const results: unknown[] = [];
  for (const job of jobs as any[]) {
    let requiredFailed = false;
    const policy = job.channel_policy ?? {};
    const channels = ["in_app", "email", "whatsapp"];
    const { data: profile } = await db.from("profiles").select("full_name,email,phone_number").eq("id", job.user_id).maybeSingle();
    const vars = { ...(job.payload ?? {}), member_name: profile?.full_name ?? "there", message: String(job.payload?.message ?? "") };
    const title = String(job.payload?.title ?? "MyBuddy update");
    const bodyText = String(job.payload?.message ?? job.event_key.replaceAll(".", " "));
    for (const channel of channels) {
      const requirement = policy[channel] ?? "disabled";
      if (requirement === "disabled") continue;
      if (requirement === "optional") {
        const { data: pref } = await db.from("notification_preferences").select("master_channel_preferences,module_preferences").eq("user_id", job.user_id).maybeSingle();
        const master = pref?.master_channel_preferences ?? {};
        const modulePrefs = pref?.module_preferences ?? {};
        if (master[channel] === false || modulePrefs[job.module]?.[channel] === false) {
          await db.from("notification_deliveries").upsert({
            job_id: job.job_id, channel, status: "skipped", attempts: 0, max_attempts: 1,
            last_error: "Member preference disabled optional channel.", updated_at: new Date().toISOString()
          }, { onConflict: "job_id,channel" });
          skipped++;
          continue;
        }
      }
      const { data: existing } = await db.from("notification_deliveries").select("id,status,attempts,max_attempts").eq("job_id", job.job_id).eq("channel", channel).maybeSingle();
      if (existing && ["accepted","delivered"].includes(existing.status)) { delivered++; continue; }
      const attempt = Number(existing?.attempts ?? 0) + 1;
      const maxAttempts = Number(existing?.max_attempts ?? 5);
      // Never exceed a channel's own retry limit, even if another required
      // channel causes the parent job to be claimed again.
      if (existing?.status === "failed" && Number(existing.attempts ?? 0) >= maxAttempts) {
        if (requirement === "required") requiredFailed = true;
        failed++;
        continue;
      }
      let activeDeliveryId = existing?.id ?? null;
      if (activeDeliveryId) {
        await db.from("notification_deliveries").update({ status: "processing", attempts: attempt, claimed_at: new Date().toISOString(), claimed_until: new Date(Date.now()+180000).toISOString(), last_error: null, updated_at: new Date().toISOString() }).eq("id", activeDeliveryId);
      } else {
        const { data: createdDelivery, error: createError } = await db.from("notification_deliveries").insert({ job_id: job.job_id, channel, status: "processing", attempts: 1, max_attempts: 5, claimed_at: new Date().toISOString(), claimed_until: new Date(Date.now()+180000).toISOString() }).select("id").single();
        if (createError || !createdDelivery?.id) { requiredFailed = requiredFailed || requirement === "required"; failed++; continue; }
        activeDeliveryId = createdDelivery.id;
      }
      const { data: template } = await db.from("notification_templates").select("subject_template,body_template").eq("event_key", job.event_key).eq("channel", channel).eq("locale", "en-SG").eq("is_active", true).order("template_version", { ascending: false }).limit(1).maybeSingle();
      let ok = false, providerId: string | null = null, err = "";
      try {
        if (!template) throw new Error("No active template for event/channel.");
        const rendered = render(template.body_template, vars);
        const renderedHtml = renderHtml(template.body_template, vars);
        const renderedText = stripHtml(rendered);
        const messageText = bodyText || renderedText;
        if (channel === "in_app") {
          const { error } = await db.from("notifications").insert({
            user_id: job.user_id, message: messageText, is_read: false, dedupe_key: job.dedupe_key
          });
          // notifications uses a partial unique index for non-null dedupe_key.
          // Treat an existing key as an already-created notification on safe retry.
          if (error && error.code !== "23505") throw new Error("In-app notification could not be stored: " + error.message);
          ok = true;
        } else if (channel === "email") {
          const resendKey = Deno.env.get("RESEND_API_KEY");
          const to = String(profile?.email ?? "");
          if (!resendKey) throw new Error("RESEND_API_KEY is not configured.");
          if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(to)) throw new Error("Member email address is missing or invalid.");
          const subject = render(template.subject_template ?? title, vars).slice(0, 200);
          const html = "<div style=\"font-family:Arial,sans-serif;line-height:1.6\">" + renderedHtml + "<p>MyBuddy</p></div>";
          const response = await fetch(RESEND_URL, { method: "POST", headers: { authorization: "Bearer " + resendKey, "content-type": "application/json", "Idempotency-Key": "mybuddy-notification-" + job.job_id + "-email" }, body: JSON.stringify({ from: "MyBuddy <noreply@notify.mybuddy.sg>", to: [to], subject, html, text: messageText }) });
          const result = await response.json().catch(() => ({}));
          if (!response.ok) throw new Error("Resend rejected the email.");
          providerId = result.id ?? null;
          ok = true;
        } else if (channel === "whatsapp") {
          const token = Deno.env.get("WHATSAPP_ACCESS_TOKEN");
          const phoneId = Deno.env.get("WHATSAPP_PHONE_NUMBER_ID");
          const templateName = Deno.env.get("WHATSAPP_TEMPLATE_NAME");
          const to = String(profile?.phone_number ?? "").replace(/[^0-9]/g, "");
          if (!token || !phoneId || !templateName) throw new Error("WhatsApp Cloud API secrets/template are not configured for the central worker.");
          if (!to) throw new Error("Member WhatsApp phone number is missing.");
          const response = await fetch("https://graph.facebook.com/" + WA_API_VERSION + "/" + phoneId + "/messages", {
            method: "POST", headers: { authorization: "Bearer " + token, "content-type": "application/json" },
            body: JSON.stringify({ messaging_product: "whatsapp", to, type: "template", template: { name: templateName, language: { code: "en" }, components: [{ type: "body", parameters: [{ type: "text", text: messageText.slice(0, 900) }] }] } })
          });
          const result = await response.json().catch(() => ({}));
          if (!response.ok) throw new Error("WhatsApp provider rejected the message.");
          providerId = result.messages?.[0]?.id ?? null;
          ok = true;
        }
      } catch (e) { err = e instanceof Error ? e.message : "Delivery failed."; }

      const now = new Date().toISOString();
      const update = {
        status: ok ? (channel === "in_app" ? "delivered" : "accepted") : (attempt >= maxAttempts ? "failed" : "pending"),
        provider_message_id: providerId,
        provider_status: ok ? (channel === "in_app" ? "stored" : "accepted_by_provider") : "error",
        accepted_at: ok && channel !== "in_app" ? now : null,
        delivered_at: ok && channel === "in_app" ? now : null,
        failed_at: !ok && attempt >= maxAttempts ? now : null,
        last_error: ok ? null : err,
        next_attempt_at: ok || attempt >= maxAttempts ? now : new Date(Date.now()+retryDelay(attempt)).toISOString(),
        claimed_at: null, claimed_until: null, claim_token: null, updated_at: now
      };
      const { error: deliveryUpdateError } = await db.from("notification_deliveries")
        .update(update).eq("job_id", job.job_id).eq("channel", channel);
      if (deliveryUpdateError) {
        console.error("Notification delivery state update failed:", deliveryUpdateError.message);
        if (requirement === "required") requiredFailed = true;
      }
      if (activeDeliveryId) {
        const { error: attemptAuditError } = await db.from("notification_delivery_attempts").insert({
          delivery_id: activeDeliveryId, job_id: job.job_id, attempt_number: attempt, channel,
          outcome: ok ? (channel === "in_app" ? "delivered" : "accepted") : "failed",
          provider_message_id: providerId,
          provider_status: ok ? (channel === "in_app" ? "stored" : "accepted_by_provider") : "error",
          error_message: ok ? null : err,
          response_metadata: {},
          started_at: new Date(Date.now() - 1).toISOString(),
          completed_at: now
        });
        if (attemptAuditError) {
          console.error("Notification attempt audit insert failed:", attemptAuditError.message);
        }
      }
      if (ok) delivered++; else { failed++; if (requirement === "required") requiredFailed = true; }
    }

    const completedAt = new Date().toISOString();
    if (requiredFailed) {
      const terminal = Number(job.attempt_number) >= 5;
      await db.from("notification_jobs").update({
        status: terminal ? "failed" : "pending",
        available_at: terminal ? completedAt : new Date(Date.now()+retryDelay(Number(job.attempt_number))).toISOString(),
        last_error: terminal ? "One or more required channels exhausted retry attempts." : "One or more required channels need retry.",
        claimed_at: null, claimed_until: null, claim_token: null, completed_at: terminal ? completedAt : null
      }).eq("id", job.job_id).eq("claim_token", job.claim_token);
    } else {
      await db.from("notification_jobs").update({ status: "completed", completed_at: completedAt, claimed_at: null, claimed_until: null, claim_token: null, last_error: null }).eq("id", job.job_id).eq("claim_token", job.claim_token);
    }
    processed++;
    results.push({ job_id: job.job_id, event_key: job.event_key, required_failed: requiredFailed });
  }
  return json({ processed, delivered, failed, skipped, results });
});