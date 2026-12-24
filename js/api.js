// Supabase RPC কল — সব ডেটা ফাংশনের মাধ্যমে আসে, সরাসরি টেবিলে নয়।
(function () {
  const cfg = window.APP_CONFIG || {};
  const TIMEOUT_MS = 25000;

  function configured() {
    return Boolean(cfg.SUPABASE_URL && cfg.SUPABASE_ANON_KEY);
  }

  async function rpc(name, args) {
    if (!configured()) {
      throw new Error("ব্যাকএন্ড এখনো সংযোগ করা হয়নি। config.js-এ Supabase-এর তথ্য বসান।");
    }
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), TIMEOUT_MS);
    let res;
    try {
      res = await fetch(cfg.SUPABASE_URL.replace(/\/$/, "") + "/rest/v1/rpc/" + name, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          apikey: cfg.SUPABASE_ANON_KEY,
          Authorization: "Bearer " + cfg.SUPABASE_ANON_KEY,
        },
        body: JSON.stringify(args || {}),
        signal: ctrl.signal,
      });
    } catch (e) {
      if (e.name === "AbortError") throw new Error("সময় বেশি লাগছে। ইন্টারনেট দেখে আবার চেষ্টা করুন।");
      throw new Error("সার্ভারে পৌঁছানো যাচ্ছে না। ইন্টারনেট সংযোগ দেখুন।");
    } finally {
      clearTimeout(timer);
    }
    const text = await res.text();
    let data = null;
    try { data = text ? JSON.parse(text) : null; } catch (_) { /* ignore */ }
    if (!res.ok) {
      const msg = (data && (data.message || data.hint)) || "কিছু একটা ভুল হয়েছে। আবার চেষ্টা করুন।";
      throw new Error(msg);
    }
    return data;
  }

  // ঠিকানা অনুযায়ী প্রতিষ্ঠান চেনা: ?site=slug থাকলে সেটা, না হলে
  // পথের প্রথম অংশ slug হলে সেটা, কোনোটাই না থাকলে config-এর ডিফল্ট।
  function detectSlug() {
    try {
      const q = new URLSearchParams(location.search).get("site");
      if (q && /^[a-z0-9-]+$/i.test(q.trim())) return q.trim().toLowerCase();
      const parts = location.pathname.split("/").filter(Boolean);
      const reserved = ["index.html", "admin", "superadmin", "porichalona",
        "school", "madrasa", "id-card", "api", "css", "js", "images",
        "fonts", "img", "assets"];
      if (parts.length && !reserved.includes(parts[0].toLowerCase()) &&
          /^[a-z0-9]+(-[a-z0-9]+)*$/i.test(parts[0])) {
        return parts[0].toLowerCase();
      }
    } catch (_) { /* ডিফল্টই থাকবে */ }
    return cfg.MADRASA_SLUG || "";
  }

  window.API = { rpc, configured, slug: detectSlug() };
})();
