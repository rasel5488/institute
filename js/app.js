// মাদ্রাসা ম্যানেজমেন্ট — ধাপ ১+২+৩+৪+৫ (শেষ ধাপ): পাবলিক ওয়েবসাইট, লগইন, অ্যাডমিন (ছাত্র, ভর্তি, জামাত, হাজিরা, ফি, দাতা, আয়-ব্যয়, পরীক্ষা, রুটিন, ছুটি, বিকাশ, লাইব্রেরি, গ্যালারি, ফাইল, নোটিশ, শিক্ষক ও বেতন, ID কার্ড, রিপোর্ট/CSV, ব্যাকআপ, গেট SMS, সেটিংস), অভিভাবক, সুপার অ্যাডমিন
(function () {
  "use strict";
  const app = document.getElementById("app");
  const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  // XSS: ব্যবহারকারীর দেওয়া URL-এ scheme যাচাই — javascript:/data:text/html
  // জাতীয় লিংক href/src-তে বসবে না। শুধু http(s)/mailto/tel, নিজের
  // পেজের (#/...) ও আপেক্ষিক পথ চলবে।
  const safeUrl = (u, fallback) => {
    const v = String(u ?? "").replace(/[\u0000-\u0020\u007f]/g, "");
    if (!v) return fallback || "#";
    if (/^(https?:|mailto:|tel:)/i.test(v)) return v;
    if (v.startsWith("#") || (v.startsWith("/") && !v.startsWith("//")))
      return v;
    if (!/^[a-z][a-z0-9+.-]*:/i.test(v) && !v.startsWith("//")) return v;
    return fallback || "#";
  };
  // ছবির src: উপরের নিয়ম + data:image (লোগো/ছবি data URL-এ থাকে)
  const safeImgUrl = (u) => {
    const v = String(u ?? "").trim();
    if (/^data:image\/(png|jpe?g|gif|webp);base64,/i.test(v)) return v;
    const r = safeUrl(v, "");
    return r === "#" ? "" : r;
  };
  // রিনিউ বোতাম: href="#renew-box" দিলে hash বদলে রাউটার হোমে ফেলে দিত;
  // তাই বোতাম + scroll, hash অপরিবর্তিত।
  document.addEventListener("click", (e) => {
    const b = e.target.closest && e.target.closest("[data-renew-scroll]");
    if (!b) return;
    const box = document.getElementById("renew-box");
    if (box) box.scrollIntoView({ behavior: "smooth", block: "start" });
  });
  const bnDate = (d) => d ? new Date(d).toLocaleDateString("bn-BD", { day: "numeric", month: "long", year: "numeric", timeZone: "Asia/Dhaka" }) : "";

  let site = null; // public_site-এর ফলাফল
  let siteLoadError = null; // লোড ব্যর্থ হলে ডিফল্ট নাম/মডিউল নয়, এরর পেজ

  const store = {
    get admin() { try { return JSON.parse(localStorage.getItem("mm_admin")); } catch (_) { return null; } },
    set admin(v) { v ? localStorage.setItem("mm_admin", JSON.stringify(v)) : localStorage.removeItem("mm_admin"); },
    get guardian() { try { return JSON.parse(localStorage.getItem("mm_guardian")); } catch (_) { return null; } },
    set guardian(v) { v ? localStorage.setItem("mm_guardian", JSON.stringify(v)) : localStorage.removeItem("mm_guardian"); },
  };

  function settings() {
    if (!site || !site.settings) return {};
    return Object.assign({}, site.settings,
      { institution_type: site.institution_type || site.settings.institution_type || "" });
  }

  // ---------- প্যানেলের নতুন ডেস্কটপ চেহারা (স্ক্রিনশটের ধাঁচ) ----------
  // 3D আইকন: প্রতিটি কাজের নিজের রঙিন আইকন (প্রথম অক্ষর নয়)
  const PA_ICON_DEF = {
    home:["#fb923c","#ea580c",'<path d="M4 11 12 4l8 7v8a1 1 0 0 1-1 1h-5v-6h-4v6H5a1 1 0 0 1-1-1z" fill="#fff" stroke="none"/>'],
    students:["#22c55e","#15803d",'<circle cx="12" cy="8" r="3.4" fill="#fff" stroke="none"/><path d="M4.5 20c1.2-3.6 4-5.2 7.5-5.2s6.3 1.6 7.5 5.2z" fill="#fff" stroke="none"/>'],
    child:["#22c55e","#15803d",'<circle cx="12" cy="8" r="3.4" fill="#fff" stroke="none"/><path d="M4.5 20c1.2-3.6 4-5.2 7.5-5.2s6.3 1.6 7.5 5.2z" fill="#fff" stroke="none"/>'],
    teachers:["#38bdf8","#2563eb",'<circle cx="12" cy="8" r="3.4" fill="#fff" stroke="none"/><path d="M4.5 20c1.2-3.6 4-5.2 7.5-5.2s6.3 1.6 7.5 5.2z" fill="#fff" stroke="none"/>'],
    applications:["#60a5fa","#1d4ed8",'<path d="M7 3h7l4 4v14H7z"/><path d="M14 3v4h4M10 12h5M10 16h5"/>'],
    classes:["#a78bfa","#7c3aed",'<circle cx="8.5" cy="9" r="3" fill="#fff" stroke="none"/><circle cx="16.5" cy="9.5" r="2.5" fill="#fff" stroke="none" opacity=".85"/><path d="M2.8 19.5c.8-3 2.8-4.4 5.7-4.4s4.9 1.4 5.7 4.4zM15 15.2c2.6-.3 4.7 1.1 5.4 4.3h-4.2c-.2-1.7-.6-3.1-1.2-4.3z" fill="#fff" stroke="none"/>'],
    settings:["#94a3b8","#475569",'<circle cx="12" cy="12" r="3.2"/><path d="M12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.1 2.1M16.3 16.3l2.1 2.1M18.4 5.6l-2.1 2.1M7.7 16.3l-2.1 2.1"/>'],
    sajan:["#34d399","#059669",'<circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.4 2.3 3.6 5.2 3.6 8.5s-1.2 6.2-3.6 8.5c-2.4-2.3-3.6-5.2-3.6-8.5S9.6 5.8 12 3.5z"/>'],
    assistant:["#c084fc","#9333ea",'<path d="M4 5h16v11H9l-5 4z"/><path d="M8 10h8M8 13h5"/>'],
    "ai-calls":["#34d399","#047857",'<path d="M5 4h4l1.5 4.5L8 10a12 12 0 0 0 6 6l1.5-2.5L20 15v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2z"/>'],
    duty:["#fb7185","#e11d48",'<path d="M12 3l7 2.5V11c0 4.8-3 8.3-7 10-4-1.7-7-5.2-7-10V5.5z"/><path d="m9 11.5 2 2 4-4.5"/>'],
    attendance:["#f87171","#dc2626",'<rect x="4" y="5.5" width="16" height="15" rx="2.5"/><path d="M4 10h16M8 3.5v4M16 3.5v4M8.8 15.2l2.2 2.2 4.2-4.6"/>'],
    present:["#4ade80","#16a34a",'<rect x="4" y="5.5" width="16" height="15" rx="2.5"/><path d="M4 10h16M8 3.5v4M16 3.5v4M8.8 15.2l2.2 2.2 4.2-4.6"/>'],
    absent:["#f87171","#b91c1c",'<rect x="4" y="5.5" width="16" height="15" rx="2.5"/><path d="M4 10h16M8 3.5v4M16 3.5v4M9.5 13.5l5 5M14.5 13.5l-5 5"/>'],
    fees:["#2dd4bf","#0d9488",'<circle cx="12" cy="12" r="8.5"/><path d="M9 8h6M9.5 8c2.8 0 4 1.1 4 2.6S12.3 13.2 9.5 13.2H9l4.5 4.8M12 5.5V8"/>'],
    "event-fees":["#fbbf24","#d97706",'<path d="M4 8a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v2.5a2.5 2.5 0 0 0 0 5V18a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-2.5a2.5 2.5 0 0 0 0-5z"/><path d="M13 6v2M13 11v2M13 16v2"/>'],
    donors:["#fb7185","#e11d48",'<path d="M12 20.5S4 15.4 4 9.9A4.4 4.4 0 0 1 12 7a4.4 4.4 0 0 1 8 2.9c0 5.5-8 10.6-8 10.6z" fill="#fff" stroke="none"/>'],
    accounts:["#4ade80","#15803d",'<path d="M4 4v16h16"/><path d="M8 16v-5M12 16V8M16 16v-3M7.5 9.5 11 6l3 2 3.5-3.5"/>'],
    exams:["#fbbf24","#f59e0b",'<circle cx="12" cy="9.5" r="5.5"/><path d="m9.3 9.6 1.9 1.9 3.6-4M8.8 14.2 7 21l5-2.6L17 21l-1.8-6.8"/>'],
    results:["#60a5fa","#2563eb",'<circle cx="12" cy="9.5" r="5.5"/><path d="m9.3 9.6 1.9 1.9 3.6-4M8.8 14.2 7 21l5-2.6L17 21l-1.8-6.8"/>'],
    routine:["#60a5fa","#1d4ed8",'<circle cx="12" cy="12" r="8.5"/><path d="M12 7v5l3.5 2"/>'],
    leave:["#facc15","#ca8a04",'<rect x="4" y="5.5" width="16" height="15" rx="2.5"/><path d="M4 10h16M8 3.5v4M16 3.5v4M8.5 16h7"/>'],
    diary:["#fbbf24","#ea580c",'<path d="M6 3h13v18H6z"/><path d="M6 3v18M10 8h5M10 12h5M10 16h3"/>'],
    complaints:["#f472b6","#db2777",'<path d="M4 5h16v11H9l-5 4z"/><path d="M8.5 10.5h.01M12 10.5h.01M15.5 10.5h.01"/>'],
    group:["#14b8a6","#0f766e",'<circle cx="8" cy="9" r="3" fill="#fff" stroke="none"/><circle cx="16.5" cy="9.5" r="2.5" fill="#fff" stroke="none" opacity=".85"/><path d="M2.8 19.5c.8-3 2.8-4.4 5.7-4.4s4.9 1.4 5.7 4.4zM15 15.2c2.6-.3 4.7 1.1 5.4 4.3h-4.2c-.2-1.7-.6-3.1-1.2-4.3z" fill="#fff" stroke="none"/><path d="M9 3.8h6v4.2H9z" fill="#fff" stroke="none" opacity=".92"/>'],
    "ai-scan":["#fb923c","#ea580c",'<path d="M4 8V5.5A1.5 1.5 0 0 1 5.5 4H8M16 4h2.5A1.5 1.5 0 0 1 20 5.5V8M20 16v2.5a1.5 1.5 0 0 1-1.5 1.5H16M8 20H5.5A1.5 1.5 0 0 1 4 18.5V16"/><path d="M8.5 9.5h7M8.5 13h4.5"/><path d="m17.8 11.2.7 1.8 1.8.7-1.8.7-.7 1.8-.7-1.8-1.8-.7 1.8-.7z" fill="#fff" stroke="none"/>'],
    files:["#2dd4bf","#0f766e",'<path d="M7 3h7l4 4v14H7z"/><path d="M14 3v4h4"/>'],
    notices:["#fb923c","#ea580c",'<path d="M6 16v-5a6 6 0 0 1 12 0v5l1.5 3h-15z"/><path d="M10 21a2.2 2.2 0 0 0 4 0"/>'],
    gallery:["#f472b6","#9333ea",'<rect x="3.5" y="5" width="17" height="14" rx="2.5"/><circle cx="9" cy="10" r="1.8" fill="#fff" stroke="none"/><path d="m5 18 5-5 3.5 3.5L17 13l2 2.5"/>'],
    library:["#a78bfa","#6d28d9",'<path d="M5 4h4v16H5zM11 4h4v16h-4zM16.5 5.2l3.4 1-4.2 14.6-3.4-1z"/>'],
    bkash:["#f472b6","#be185d",'<rect x="7" y="2.5" width="10" height="19" rx="2.5"/><path d="M11 18.5h2"/>'],
    sms:["#38bdf8","#0284c7",'<path d="M4 5h16v11H9l-5 4z"/><path d="M8 9.5h8M8 13h5"/>'],
    reports:["#818cf8","#4f46e5",'<path d="M6 3h12v18H6z"/><path d="M9.5 17v-4M12.5 17V9M15.5 17v-6"/>'],
    backup:["#94a3b8","#334155",'<path d="M4 8a8 8 0 0 1 14-3l2 2M20 16a8 8 0 0 1-14 3l-2-2"/><path d="M20 3v4h-4M4 21v-4h4"/>'],
    subscription:["#c084fc","#7c3aed",'<path d="M4 18h16M4.5 18 3 8l5.5 4L12 5l3.5 7L21 8l-1.5 10z"/>'],
    pin:["#fbbf24","#b45309",'<rect x="5.5" y="10.5" width="13" height="9.5" rx="2"/><path d="M8.5 10.5V8a3.5 3.5 0 0 1 7 0v2.5"/><circle cx="12" cy="15.2" r="1.6" fill="#fff" stroke="none"/>'],
    logout:["#f87171","#991b1b",'<path d="M10 4H6a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h4M14 8l4 4-4 4M18 12H9"/>'],
    search:["#34d399","#047857",'<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4.5 4.5"/>'],
    subjects:["#38bdf8","#0369a1",'<path d="M5 4h13v16H5z"/><path d="M5 4v16M9 8h5M9 12h5"/>'],
    user:["#34d399","#047857",'<circle cx="12" cy="8" r="3.4" fill="#fff" stroke="none"/><path d="M4.5 20c1.2-3.6 4-5.2 7.5-5.2s6.3 1.6 7.5 5.2z" fill="#fff" stroke="none"/>'],
    institutions:["#34d399","#047857",'<path d="M4 21V8l8-5 8 5v13"/><path d="M2.5 21h19M9.5 21v-6h5v6M8 10.5h.01M12 10.5h.01M16 10.5h.01"/>'],
    leads:["#fbbf24","#d97706",'<circle cx="10" cy="8" r="3.4" fill="#fff" stroke="none"/><path d="M3.5 20c1-3.4 3.4-5 6.5-5 1.8 0 3.3.6 4.5 1.8M18 13v6M15 16h6"/>'],
    payment:["#2dd4bf","#0d9488",'<rect x="3" y="6" width="18" height="13" rx="3"/><path d="M3 10.5h18M7 15.5h4"/>'],
    records:["#818cf8","#4f46e5",'<path d="M6 3h12v18H6z"/><path d="M9.5 8h5M9.5 12h5M9.5 16h3"/>'],
    trial:["#fb923c","#ea580c",'<circle cx="12" cy="12" r="8.5"/><path d="M12 7v5l3.5 2"/>'],
  };
  function paIcon(key, cls) {
    const d = PA_ICON_DEF[key] || PA_ICON_DEF.home;
    return `<span class="pa-ic3d ${cls || ""}" aria-hidden="true" style="--g1:${d[0]};--g2:${d[1]}"><svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">${d[2]}</svg></span>`;
  }
  // perf: তালিকার ছবি (data URL) পর্দায় এলেই decode হবে
  function lazyImgs(root) {
    if (!root || !root.querySelectorAll) return;
    root.querySelectorAll("img:not([loading])").forEach((img) => {
      if (img.closest(".pa-logo, .tpl2-logo, .super-login-brand")) return;
      img.loading = "lazy";
      img.decoding = "async";
    });
  }
  // step71 (audit ৪): public_site-এ gallery/teacher ছবি আর
  // photo_data হিসেবে নাও আসতে পারে — আসবে id + has_photo,
  // আসল ছবি আলাদা RPC public_site_photos(p_slug, p_kind,
  // p_ids) থেকে, ছবি পর্দায় এলেই (IntersectionObserver)।
  // RPC/ছবি না এলে পেজ ভাঙবে না: gallery-র ঘর লুকিয়ে যাবে,
  // শিক্ষকের জায়গায় নামের প্রথম অক্ষর বসবে (আগের fallback)।
  // পুরনো payload-এ photo_data থাকলে আগের মতোই সরাসরি চলবে।
  const PHOTO_PLACEHOLDER =
    "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwC" +
    "AAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=";
  // gallery তালিকা এক জায়গা থেকে: ছবিসহ আইটেম আগের মতো,
  // ছবি ছাড়া (id+has_photo) আইটেম placeholder নিয়ে থাকে
  function galleryItems() {
    return ((site && site.gallery) || [])
      .filter((g) => g && ((g.photo_data &&
          !String(g.photo_data).startsWith("data:image/svg")) ||
        (g.id && g.has_photo === true)))
      .map((g) => ({
        src: g.photo_data || PHOTO_PLACEHOLDER,
        caption: cleanText(g.caption), title: "", sub: "",
        lazyId: g.photo_data ? "" : String(g.id),
      }));
  }
  // template-এর <img>-এ বসানোর attribute (lazy না হলে খালি)
  function lazyPhotoAttrs(item) {
    return item && item.lazyId
      ? ` data-lazy-photo="gallery:${esc(item.lazyId)}"` : "";
  }
  function teacherLazyAttrs(t) {
    return t && !t.photo_data && t.id && t.has_photo === true
      ? ` data-lazy-photo="teachers:${esc(String(t.id))}"` +
        ` data-lazy-initial="${esc(String(t.name || "").trim().charAt(0))}"`
      : "";
  }
  const lazyPhotoCache = new Map(); // "kind:id" -> photo_data | null
  const lazyPhotoQueue = { gallery: new Set(), teachers: new Set() };
  let lazyPhotoTimer = null;
  function lazyPhotoFail(img) {
    if (!img.isConnected) return;
    const initial = img.getAttribute("data-lazy-initial");
    if (initial !== null) {
      const span = document.createElement("span");
      span.className = img.className.replace(/\bteacher-photo\b/, "").trim();
      span.setAttribute("aria-hidden", "true");
      span.textContent = initial;
      img.replaceWith(span);
      return;
    }
    const fig = img.closest("figure, button, .hero-arch-slide");
    (fig || img).style.display = "none";
  }
  function lazyPhotoApply(img, data) {
    const url = data && safeImgUrl(data);
    if (url) { img.src = url; img.removeAttribute("data-lazy-photo"); }
    else lazyPhotoFail(img);
  }
  async function flushLazyPhotos() {
    lazyPhotoTimer = null;
    for (const kind of ["gallery", "teachers"]) {
      const ids = [...lazyPhotoQueue[kind]];
      lazyPhotoQueue[kind].clear();
      if (!ids.length) continue;
      let rows = null;
      try {
        const r = await API.rpc("public_site_photos",
          { p_slug: API.slug, p_kind: kind, p_ids: ids });
        rows = Array.isArray(r) ? r
          : (r && (r.photos || r.items || r.rows)) || null;
        if (!rows && r && typeof r === "object")
          rows = Object.entries(r).map(([id, v]) => ({
            id, photo_data: typeof v === "string" ? v : v && v.photo_data }));
      } catch (_) { rows = null; } // RPC না থাকলেও পেজ চলবে
      const got = new Map((rows || [])
        .filter((x) => x && x.id)
        .map((x) => [String(x.id), x.photo_data || null]));
      ids.forEach((id) => lazyPhotoCache.set(kind + ":" + id,
        got.get(id) || null));
      document.querySelectorAll(
        `img[data-lazy-photo^="${kind}:"]`).forEach((img) => {
        const id = img.getAttribute("data-lazy-photo").slice(kind.length + 1);
        if (ids.includes(id))
          lazyPhotoApply(img, lazyPhotoCache.get(kind + ":" + id));
      });
    }
  }
  function queueLazyPhoto(img) {
    const [kind, id] = String(img.getAttribute("data-lazy-photo") || "")
      .split(/:(.+)/).filter(Boolean);
    if (!kind || !id || !lazyPhotoQueue[kind]) { lazyPhotoFail(img); return; }
    const key = kind + ":" + id;
    if (lazyPhotoCache.has(key)) {
      lazyPhotoApply(img, lazyPhotoCache.get(key)); return;
    }
    lazyPhotoQueue[kind].add(id);
    if (!lazyPhotoTimer) lazyPhotoTimer = setTimeout(flushLazyPhotos, 60);
  }
  const lazyPhotoObserver = typeof IntersectionObserver === "function"
    ? new IntersectionObserver((entries) => {
        entries.forEach((en) => {
          if (!en.isIntersecting) return;
          lazyPhotoObserver.unobserve(en.target);
          queueLazyPhoto(en.target);
        });
      }, { rootMargin: "300px" })
    : null;
  function bindLazyPhotos(root) {
    if (!root || !root.querySelectorAll) return;
    root.querySelectorAll("img[data-lazy-photo]:not([data-lazy-bound])")
      .forEach((img) => {
        img.setAttribute("data-lazy-bound", "1");
        if (lazyPhotoObserver) lazyPhotoObserver.observe(img);
        else queueLazyPhoto(img);
      });
  }
  // যেকোনো template-এর render-ই ধরবে — shell-এর প্রতিটা
  // branch-এ আলাদা করে ডাকতে হবে না
  if (typeof MutationObserver === "function" && app) {
    new MutationObserver(() => bindLazyPhotos(app))
      .observe(app, { childList: true, subtree: true });
  }
  function paDateText() {
    try {
      return new Date().toLocaleDateString("bn-BD",
        { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "Asia/Dhaka" });
    } catch (_) { return bnDate(new Date()); }
  }
  function paBrand(pill, sub) {
    const s = settings();
    const instName = String(s.name || "").trim() || "প্রতিষ্ঠান";
    const logo = s.logo_data
      ? `<span class="pa-logo pa-logo-img"><img src="${esc(safeImgUrl(s.logo_data))}" alt=""></span>`
      : `<span class="pa-logo pa-logo-letter" aria-hidden="true">${esc(instName.charAt(0))}</span>`;
    return `<div class="pa-brand">
      ${logo}
      <span class="pa-brand-txt"><strong>${esc(instName)}</strong>${s.slogan ? `<small>${esc(s.slogan)}</small>` : ""}</span>
    </div>
    <span class="pa-pill">${esc(pill)}</span>
    <div class="pa-side-sub">${esc(sub)}</div>`;
  }
  function paBrandSuper() {
    return `<div class="pa-brand">
      <span class="pa-logo pa-logo-img"><img src="/img/pathangon-logo.png" alt="পাঠাঙ্গন লোগো"></span>
      <span class="pa-brand-txt"><strong>পাঠাঙ্গন</strong><small>PathAngon</small></span>
    </div>
    <span class="pa-pill">সুপার অ্যাডমিন</span>
    <div class="pa-side-sub">সব প্রতিষ্ঠানের নিয়ন্ত্রণ</div>`;
  }
  // সুপার অ্যাডমিন লগইন: শুধু পাঠাঙ্গন, কোনো প্রতিষ্ঠানের নাম/লোগো নয়
  function superLoginBrand() {
    return `<div class="super-login-brand">
      <span class="pa-logo pa-logo-img"><img src="/img/pathangon-logo.png" alt="পাঠাঙ্গন লোগো"></span>
      <span class="super-login-brand-txt"><strong>পাঠাঙ্গন</strong>
        <small>PathAngon · সুপার অ্যাডমিন</small></span>
    </div>`;
  }
  function paPowered() {
    return `<div class="pa-powered">পাঠাঙ্গন <span>PathAngon</span></div>`;
  }
  function paTopbar(avatarLetter, actionHtml, subtitle) {
    return `<header class="pa-topbar">
      <div class="pa-greet"><h1>আসসালামু আলাইকুম</h1>
        <p>${esc(subtitle || settings().name || "")} <span aria-hidden="true">•</span> ${esc(paDateText())}</p></div>
      <div class="pa-top-actions">
        <div class="pa-search-wrap">
          <label class="pa-search">${paIcon("search","pa-ic-search")}
            <input id="pa-search" type="search" placeholder="খুঁজুন..." autocomplete="off"
              aria-label="প্যানেলের কাজ খুঁজুন"></label>
          <div class="pa-search-results" id="pa-search-results" hidden></div>
        </div>
        ${paIcon("user","pa-avatar-ic")}
        ${actionHtml || ""}
      </div>
    </header>`;
  }
  // খোঁজা: প্যানেলের কাজের তালিকা থেকে মিলিয়ে সরাসরি সেই পেজে নেয়
  function bindPanelSearch(items) {
    const input = document.getElementById("pa-search");
    const box = document.getElementById("pa-search-results");
    if (!input || !box) return;
    const render = () => {
      const q = input.value.trim();
      if (!q) { box.hidden = true; box.innerHTML = ""; return; }
      const hits = items.filter((x) => x.t.includes(q)).slice(0, 8);
      box.innerHTML = hits.length
        ? hits.map((x) => x.k === "add-student"
          ? `<button type="button" data-pa-add-student="1">${esc(x.t)}</button>`
          : x.superTab
            ? `<button type="button" data-pa-super-tab="${esc(x.superTab)}">${esc(x.t)}</button>`
            : x.superAdd
              ? `<button type="button" data-pa-super-add="1">${esc(x.t)}</button>`
              : `<a href="${esc(safeUrl(x.href))}">${esc(x.t)}</a>`).join("")
        : `<span class="pa-search-none">কিছু পাওয়া যায়নি</span>`;
      box.hidden = false;
      box.querySelectorAll("[data-pa-super-tab]").forEach((b) => {
        b.onclick = () => {
          const nav = document.querySelector(
            `[data-super-tab="${b.dataset.paSuperTab}"]`);
          if (nav) nav.click();
          box.hidden = true;
        };
      });
      const superAdd = box.querySelector("[data-pa-super-add]");
      if (superAdd) superAdd.onclick = () => {
        const btn = document.getElementById("add-institution");
        if (btn) btn.click();
        box.hidden = true;
      };
      const add = box.querySelector("[data-pa-add-student]");
      if (add) add.onclick = () => {
        try { sessionStorage.setItem("pa-add-student", "1"); } catch (_) {}
        if ((location.hash || "") === "#/admin/students") pageAdminStudents();
        else location.hash = "#/admin/students";
      };
    };
    input.addEventListener("input", render);
    input.addEventListener("keydown", (e) => {
      if (e.key === "Enter") {
        const first = box.querySelector("a,button");
        if (first) { e.preventDefault(); first.click(); }
      }
      if (e.key === "Escape") { box.hidden = true; }
    });
    if (!bindPanelSearch._docBound) {
      bindPanelSearch._docBound = true;
      document.addEventListener("click", (e) => {
        const b = document.getElementById("pa-search-results");
        const i = document.getElementById("pa-search");
        if (b && i && !b.contains(e.target) && e.target !== i) b.hidden = true;
      });
    }
  }
  function paStat(icon, color, value, label, sub) {
    return `<div class="pa-stat"><div class="pa-stat-top">
      ${paIcon(icon,"pa-stat-ic")}
      <strong>${value}</strong></div>
      <div class="pa-stat-label">${esc(label)}</div>
      ${sub ? `<div class="pa-stat-sub">${sub}</div>` : ""}</div>`;
  }


  function moduleOn(key) {
    // AI স্ক্যান খরচের মডিউল: স্পষ্ট true না থাকলে বন্ধ (absent মানেও বন্ধ);
    // বাকি মডিউলের পুরনো নিয়ম (absent = চালু) বদলায়নি।
    if (key === "ai_scan")
      return !!(site && site.modules && site.modules.ai_scan === true);
    if (!site) return false; // লোড ব্যর্থ/হয়নি: সব মডিউল চালু ধরা যাবে না
    if (!site.modules) return true; // পুরনো RPC-তে modules না থাকলে আগের আচরণ
    return site.modules[key] !== false;
  }

  // ওয়েবসাইটের টেমপ্লেট (হোমপেজের সাজ) — সুপার অ্যাডমিন প্রতিটি মাদ্রাসার জন্য
  // বেছে দেন, বাছাই থাকে institution_settings.site_template-এ (step6/7/8.sql)।
  // ডিফল্ট টেমপ্লেট ১ (আগের সাজ); অজানা/খালি মান এলেও টেমপ্লেট ১-ই দেখাবে।
  const MADRASA_TEMPLATES = [
    { id: "madrasa-1", name: "মাদ্রাসা টেমপ্লেট ১ — জামিয়া ধাঁচ" },
    { id: "madrasa-2", name: "মাদ্রাসা টেমপ্লেট ২ — আল-নূর ধাঁচ" },
    { id: "madrasa-3", name: "মাদ্রাসা টেমপ্লেট ৩ — দারুল হিকমা ধাঁচ" },
    { id: "madrasa-4", name: "মাদ্রাসা টেমপ্লেট ৪ — ফালাহ ধাঁচ" },
    { id: "madrasa-5", name: "মাদ্রাসা টেমপ্লেট ৫ — রহমানিয়া ধাঁচ" },
  ];
  const SCHOOL_TEMPLATES = [
    { id: "school-1", name: "স্কুল টেমপ্লেট ১ — শহীদ স্মৃতি ধাঁচ" },
    { id: "school-2", name: "স্কুল টেমপ্লেট ২ — নবজীবন ধাঁচ" },
    { id: "school-3", name: "স্কুল টেমপ্লেট ৩ — সবুজ ছায়া ধাঁচ" },
    { id: "school-4", name: "স্কুল টেমপ্লেট ৪ — বিদ্যানিকেতন ধাঁচ" },
    { id: "school-5", name: "স্কুল টেমপ্লেট ৫ — আলোকবর্তিকা ধাঁচ" },
  ];
  const SITE_TEMPLATES = MADRASA_TEMPLATES.concat(SCHOOL_TEMPLATES);
  function templatesFor(type) {
    return type === "school" ? SCHOOL_TEMPLATES : MADRASA_TEMPLATES;
  }
  function isSchool() {
    return (site && site.institution_type === "school") ||
      String(settings().site_template || "").startsWith("school-");
  }
  function siteTemplate() {
    const t = settings().site_template;
    const list = templatesFor(isSchool() ? "school" : "madrasa");
    return list.some((x) => x.id === t) ? t : list[0].id;
  }

  // ---------- ওয়েবসাইট সাজান (অ্যাডমিনের নিজের হাতে, step20.sql) ----------
  // হিরোর শিরোনাম/লেখা সাজান পেজে বসালে সেটাই, না হলে স্লোগান/সম্পর্কে,
  // তাও না থাকলে টেমপ্লেটের নিজের লেখা।
  function heroTitle(fallback) {
    const s = settings();
    return cleanText(s.hero_title || "") || s.slogan || fallback || "";
  }
  function heroText(fallback) {
    const s = settings();
    return cleanText(s.hero_text || "") || cleanText(s.about || "") || fallback || "";
  }
  // হোমপেজের অংশ দেখানো/লুকানো: site_sections-এ false থাকলে লুকানো
  const SITE_SECTIONS = [
    ["notices", "নোটিশ বোর্ড"], ["principal", "মুহতামিম / প্রধান শিক্ষকের বার্তা"],
    ["teachers", "শিক্ষকবৃন্দ"], ["about", "আমাদের সম্পর্কে"],
    ["departments", "বিভাগ ও জামাত / শ্রেণি"], ["gallery", "ছবির গ্যালারি"],
    ["donation", "দান করুন"], ["contact", "যোগাযোগ"],
  ];
  // কোন টেমপ্লেটে কোন অংশ আছে — সাজান পেজে শুধু ওই
  // টেমপ্লেটের অংশগুলোই দেখাবে (রাসেল ভাই, ২০২৬-১২-২৭ রাত)।
  const TEMPLATE_SECTIONS = {
    "madrasa-1": ["notices", "departments", "about", "gallery", "donation", "contact"],
    "school-1": ["notices", "departments", "about", "gallery", "contact"],
  };
  function templateSections() {
    const t = siteTemplate();
    if (TEMPLATE_SECTIONS[t]) return TEMPLATE_SECTIONS[t];
    // বাকি টেমপ্লেটগুলোতে সব অংশ আছে; স্কুলে দান/যাকাত নেই
    return SITE_SECTIONS.map(([k]) => k)
      .filter((k) => !(isSchool() && k === "donation"));
  }
  function secOn(key) {
    const secs = settings().site_sections || {};
    return secs[key] !== false;
  }
  // সব টেমপ্লেটে একইভাবে কাজ করতে অংশ চেনা হয় তার শিরোনাম (h2) দিয়ে;
  // বন্ধ অংশ হোমপেজে দেখানো হয় না।
  function applySectionVisibility() {
    const off = SITE_SECTIONS.map(([k]) => k).filter((k) => !secOn(k));
    if (!off.length) return;
    const match = {
      notices: /নোটিশ|ঘোষণা/, principal: /মুহতামিমের বার্তা|প্রধান শিক্ষকের (বার্তা|বাণী)/,
      teachers: /শিক্ষকবৃন্দ/, about: /আমাদের সম্পর্কে|আমাদের অঙ্গীকার|যে তিনটি ভিত্তি/,
      departments: /বিভাগ|শ্রেণিসমূহ|যেখানে পড়াশোনা চলে/,
      gallery: /গ্যালারি|আঙিনার ঝলক/,
      donation: /দান করুন|সহযোগিতার হাত|যে খাতে ইচ্ছা/, contact: /^যোগাযোগ$/,
    };
    app.querySelectorAll("section, .sch4-box").forEach((sec) => {
      const h = sec.querySelector("h2");
      if (!h) return;
      const title = h.textContent.trim();
      if (off.some((k) => match[k] && match[k].test(title))) sec.style.display = "none";
    });
  }
  // শিক্ষকের ছবি থাকলে ছবি, না হলে নামের প্রথম অক্ষর
  function teacherAva(t, cls) {
    if (t && t.photo_data)
      return `<img class="${cls} teacher-photo" src="${esc(safeImgUrl(t.photo_data))}" alt="" loading="lazy">`;
    const lazy = teacherLazyAttrs(t);
    if (lazy)
      return `<img class="${cls} teacher-photo" src="${PHOTO_PLACEHOLDER}" alt="" loading="lazy"${lazy}>`;
    return `<span class="${cls}" aria-hidden="true">${esc(String((t && t.name) || "").trim().charAt(0))}</span>`;
  }

  // ---------- পাবলিক চেহারা: হেডার/নামাজ widget/থিম ----------
  let pubTimers = [];
  function clearPubTimers() { pubTimers.forEach(clearInterval); pubTimers = []; }
  const bnDigits = (v) => String(v).replace(/[0-9]/g, (d) => "০১২৩৪৫৬৭৮৯"[d]);
  function hijriText() {
    try {
      return new Intl.DateTimeFormat("bn-BD-u-ca-islamic", { day: "numeric", month: "long", year: "numeric" }).format(new Date());
    } catch (_) { return ""; }
  }
  function banglaDateText() {
    // বাংলা সন: ১৪ এপ্রিল থেকে নতুন বছর (সরল হিসাব)
    const now = new Date(), y = now.getFullYear();
    const startThis = new Date(y, 3, 14);
    const bnYear = now >= startThis ? y - 593 : y - 594;
    const months = ["বৈশাখ", "জ্যৈষ্ঠ", "আষাঢ়", "শ্রাবণ", "ভাদ্র", "আশ্বিন", "কার্তিক", "অগ্রহায়ণ", "পৌষ", "মাঘ", "ফাল্গুন", "চৈত্র"];
    const starts = [[3, 14], [4, 15], [5, 15], [6, 16], [7, 16], [8, 16], [9, 17], [10, 16], [11, 15], [0, 14], [1, 13], [2, 15]];
    let mi = 0, day = 1;
    for (let i = 0; i < 12; i++) {
      const yy = starts[i][0] >= 3 ? (now >= startThis ? y : y - 1) : (now >= startThis ? y + 1 : y);
      const st = new Date(yy, starts[i][0], starts[i][1]);
      const nx = i < 11 ? new Date(starts[i + 1][0] >= 3 ? (now >= startThis ? y : y - 1) : (now >= startThis ? y + 1 : y), starts[i + 1][0], starts[i + 1][1])
        : new Date(now >= startThis ? y + 1 : y, 3, 14);
      if (now >= st && now < nx) { mi = i; day = Math.floor((now - st) / 86400000) + 1; break; }
    }
    return bnDigits(day) + " " + months[mi] + " " + bnDigits(bnYear) + " বঙ্গাব্দ";
  }
  // ঢাকার আনুমানিক সূর্যোদয়/সূর্যাস্ত ও ওয়াক্ত (সৌর হিসাব, স্থানীয় মসজিদের সময়ই চূড়ান্ত)
  function sunTimes() {
    const now = new Date();
    const start = new Date(now.getFullYear(), 0, 0);
    const doy = Math.floor((now - start) / 86400000);
    const lat = 23.81 * Math.PI / 180;
    const decl = -23.44 * Math.PI / 180 * Math.cos(2 * Math.PI * (doy + 10) / 365);
    const cosH = Math.max(-1, Math.min(1, -Math.tan(lat) * Math.tan(decl)));
    const halfDay = Math.acos(cosH) * 12 / Math.PI; // ঘণ্টা
    const noon = 12.02; // ঢাকায় আনুমানিক সৌর মধ্যাহ্ন
    const rise = noon - halfDay, set = noon + halfDay;
    const fmt = (h) => {
      let hh = Math.floor(h), mm = Math.round((h - hh) * 60);
      if (mm === 60) { hh++; mm = 0; }
      const ap = hh >= 12 ? "অপরাহ্ন" : "পূর্বাহ্ন";
      const h12 = hh % 12 === 0 ? 12 : hh % 12;
      return bnDigits(h12) + ":" + bnDigits(String(mm).padStart(2, "0")) + " " + ap;
    };
    const waqts = [["ফজর", rise - 1.25], ["যোহর", noon + 0.15], ["আসর", noon + (set - noon) * 0.55],
      ["মাগরিব", set + 0.05], ["ইশা", set + 1.35]];
    const curH = now.getHours() + now.getMinutes() / 60;
    let cur = waqts[waqts.length - 1], next = waqts[0];
    for (let i = 0; i < waqts.length; i++) {
      if (curH >= waqts[i][1]) { cur = waqts[i]; next = waqts[(i + 1) % waqts.length]; }
    }
    const fmtShort = (h) => { let hh = Math.floor(h), mm = Math.round((h - hh) * 60);
      if (mm === 60) { hh++; mm = 0; }
      const h12 = hh % 12 === 0 ? 12 : hh % 12;
      return bnDigits(h12) + ":" + bnDigits(String(mm).padStart(2, "0")); };
    return { rise: fmt(rise), set: fmt(set), cur: cur[0] + " " + fmt(cur[1]), next: next[0] + " " + fmt(next[1]),
      waqts: waqts.map(([n, h]) => [n === "ইশা" ? "এশা" : n, fmtShort(h)]) };
  }
  // নামাজ ও তারিখ: হেডারে ছোট কার্ড (আগে হিরোর নিচে বড় সারি ছিল, রাসেল ভাইয়ের কথায় সরানো)
  function prayerHead() {
    const t = sunTimes();
    const en = new Date().toLocaleDateString("bn-BD", { weekday: "long", day: "numeric", month: "long", year: "numeric" });
    return `<div class="prayer-head" title="ঢাকার আনুমানিক সময়; স্থানীয় মসজিদের সময়ই চূড়ান্ত">
      <div class="ph-dates">
        <strong>${esc(hijriText())}</strong>
        <i aria-hidden="true">◆</i>
        <span>${esc(banglaDateText())}</span>
        <i aria-hidden="true">◆</i>
        <span>${esc(en)}</span>
      </div>
      <div class="ph-times">
        <span>সূর্যোদয় <b>${t.rise}</b></span>
        <span>সূর্যাস্ত <b>${t.set}</b></span>
        <span class="ph-waqt">বর্তমান ওয়াক্ত <b>${t.cur}</b></span>
        <span>পরের ওয়াক্ত <b>${t.next}</b></span>
      </div>
    </div>`;
  }
  function logoHtml(cls) {
    const s = settings();
    if (s.logo_data) return `<img class="${cls}" src="${esc(safeImgUrl(s.logo_data))}" alt="">`;
    if (isSchool()) return `<span class="${cls} logo-emblem" aria-hidden="true"><svg viewBox="0 0 64 64">
      <path d="M32 6 4 20l28 14 28-14z" fill="currentColor"/>
      <path d="M14 27v15c0 6 8 11 18 11s18-5 18-11V27L32 36z" fill="none" stroke="currentColor" stroke-width="3.2"/>
      <path d="M56 22v18" stroke="currentColor" stroke-width="3.2" stroke-linecap="round"/>
    </svg></span>`;
    return `<span class="${cls} logo-emblem" aria-hidden="true"><svg viewBox="0 0 64 64">
      <path d="M32 3c9 7 20 10 20 24v34H12V27C12 13 23 10 32 3z" fill="none" stroke="currentColor" stroke-width="3.2"/>
      <path d="M32 17.5a7.5 7.5 0 1 0 5.4 12.6A9 9 0 0 1 32 17.5z" fill="currentColor"/>
      <path d="M14 47c6-2.6 12-2.6 18 .8 6-3.4 12-3.4 18-.8v9c-6-2.6-12-2.6-18 .8-6-3.4-12-3.4-18-.8z" fill="currentColor"/>
      <path d="M32 47.8v9" stroke="#f7faf7" stroke-width="2"/>
    </svg></span>`;
  }
  const SOCIAL_SVG = {
    facebook: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="#fff" d="M13.6 21.5v-7.2h2.42l.36-2.8H13.6V9.71c0-.81.23-1.36 1.39-1.36h1.48V5.85c-.26-.03-1.14-.11-2.16-.11-2.14 0-3.6 1.3-3.6 3.7v2.06H8.28v2.8h2.43v7.2h2.89z"/></svg>',
    youtube: '<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="2.6" y="5.6" width="18.8" height="12.8" rx="3.6" fill="#fff"/><path fill="#ff0000" d="M10.1 9.3v5.4l4.9-2.7z"/></svg>',
    email: '<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="3.4" y="6" width="17.2" height="12" rx="2.2" fill="#fff"/><path d="M4.2 7.4 12 13.1l7.8-5.7" fill="none" stroke="#d93025" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"/></svg>',
    call: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="#fff" d="M6.62 10.79c1.44 2.83 3.76 5.14 6.59 6.59l2.2-2.2c.27-.27.67-.36 1.02-.24 1.12.37 2.33.57 3.57.57.55 0 1 .45 1 1V20c0 .55-.45 1-1 1-9.39 0-17-7.61-17-17 0-.55.45-1 1-1h3.5c.55 0 1 .45 1 1 0 1.25.2 2.45.57 3.57.11.35.03.74-.25 1.02l-2.2 2.2z"/></svg>',
  };
  function socialIcons() {
    const s = settings();
    const items = [
      ["facebook", s.facebook_url, "Facebook"],
      ["youtube", s.youtube_url, "YouTube"],
      ["email", s.email ? "mailto:" + s.email : "#/contact", "ইমেইল করুন"],
      ["call", s.phone ? "tel:" + String(s.phone).replace(/[^0-9+]/g, "") : "#/contact", "কল করুন"],
    ];
    return items.map(([kind, href, label]) =>
      `<a class="social-dot social-${kind}" href="${esc(safeUrl(href || "#/contact"))}" ${/^https?:/.test(href || "") ? 'target="_blank" rel="noopener"' : ""} aria-label="${label}" title="${label}">${SOCIAL_SVG[kind]}</a>`).join("");
  }
  function applyTheme() {
    document.body.classList.toggle("theme-dark", localStorage.getItem("mm_theme") === "dark");
  }

  // ফোনে মাদ্রাসার নাম ও স্লোগান এক লাইনেই থাকবে: নাম বড় হলে ফন্ট ছোট হবে, ভাঙবে না
  function fitBrandLines() {
    const phone = window.matchMedia("(max-width: 768px)").matches;
    document.querySelectorAll(".brand-name, .brand-slogan").forEach((el) => {
      el.style.fontSize = "";
      if (!phone || !el.textContent.trim()) return;
      const isName = el.classList.contains("brand-name");
      const min = isName ? 13 : 10;
      let size = isName ? 24 : 14;
      el.style.fontSize = size + "px";
      while (size > min && el.scrollWidth > el.clientWidth) {
        size -= 0.5;
        el.style.fontSize = size + "px";
      }
    });
  }
  let brandFitBound = false;
  function bindBrandFit() {
    if (brandFitBound) return;
    brandFitBound = true;
    window.addEventListener("resize", fitBrandLines);
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(fitBrandLines);
  }

  function shell(mainHtml, nav, bare) {
    const s = settings();
    document.title = (mainHtml.includes("pa-super") ||
        mainHtml.includes("super-login-card"))
      ? "পাঠাঙ্গন — সুপার অ্যাডমিন" : (s.name || (isSchool() ? "বিদ্যালয়" : "প্রতিষ্ঠান"));
    clearPubTimers();
    applyTheme();
    // step67 favicon: প্রতিষ্ঠানের logo থাকলে সেটাই, নইলে পাঠাঙ্গন logo
    try {
      let fav = document.querySelector('link[rel="icon"]');
      if (!fav) { fav = document.createElement("link");
        fav.rel = "icon"; document.head.appendChild(fav); }
      const favSrc = (s.logo_data && safeImgUrl(s.logo_data))
        || "/img/pathangon-logo.png";
      if (fav.getAttribute("href") !== favSrc) fav.href = favSrc;
    } catch (_) {}
    // আগের পেজের খোলা মোডাল নতুন পেজে থেকে যাবে না
    document.querySelectorAll(".modal-back").forEach((m) => m.remove());
    // টেমপ্লেট ২–৫ শুধু পাবলিক পেজে; প্যানেলে কখনো নয়
    document.body.classList.toggle("tpl-madrasa-2", !bare && siteTemplate() === "madrasa-2");
    document.body.classList.toggle("tpl-madrasa-3", !bare && siteTemplate() === "madrasa-3");
    document.body.classList.toggle("tpl-madrasa-4", !bare && siteTemplate() === "madrasa-4");
    document.body.classList.toggle("tpl-madrasa-5", !bare && siteTemplate() === "madrasa-5");
    document.body.classList.toggle("inst-school", !bare && isSchool());
    document.body.classList.toggle("tpl-school-2", !bare && siteTemplate() === "school-2");
    document.body.classList.toggle("tpl-school-3", !bare && siteTemplate() === "school-3");
    document.body.classList.toggle("tpl-school-4", !bare && siteTemplate() === "school-4");
    document.body.classList.toggle("tpl-school-5", !bare && siteTemplate() === "school-5");
    if (bare) {
      // অ্যাডমিন/অভিভাবক/সুপার প্যানেল: পাবলিক হেডার, টিকার, মেনু, ফুটার নেই
      app.innerHTML = `<main class="inner-main panel-main${mainHtml.includes("pa-panel") ? " panel-wide" : ""}">${mainHtml}</main>`;
      lazyImgs(app);
      // সাইডবারে মেনু অনেক হলে সক্রিয় মেনুটা দেখা যায় এমন
      // জায়গায় সাইডবারের নিজের স্ক্রল বসিয়ে দাও (পেজ নয়)
      const paSide = app.querySelector(".pa-sidebar");
      const paActive = paSide && paSide.querySelector(".pa-nav a.active");
      if (paSide && paActive &&
          typeof window.matchMedia === "function" &&
          window.matchMedia("(min-width: 901px)").matches) {
        paSide.scrollTop = Math.max(0,
          paActive.offsetTop -
            (paSide.clientHeight - paActive.offsetHeight) / 2);
      }
      window.scrollTo(0, 0);
      return;
    }
    const notices = (site && site.notices) || [];
    const marqueeItems = notices.length
      ? notices.map((n) => n.title)
      : [s.slogan || (isSchool() ? "আমাদের বিদ্যালয়ে স্বাগতম" : "আসসালামু আলাইকুম ওয়া রাহমাতুল্লাহ")];
    // seamless loop: একই অর্ধেক দুইবার, প্রতিটা অর্ধেক পর্দার চেয়ে চওড়া হতে যথেষ্টবার পুনরাবৃত্তি
    const marqueeHalf = (hidden) => {
      const reps = Math.max(2, Math.ceil(6 / marqueeItems.length));
      const items = Array.from({ length: reps }, () => marqueeItems).flat()
        .map((t) => `<span class="marquee-item">${esc(t)}</span>`).join("");
      return `<div class="marquee-half" ${hidden ? 'aria-hidden="true"' : ""}>${items}</div>`;
    };
    const deps = (s.departments || "").split("\n").map((x) => x.trim()).filter(Boolean);
    if (siteTemplate() === "madrasa-2") {
      // আল-নূর প্রিভিউর হুবহু কাঠামো: গভীর সবুজ স্টিকি হেডার (নাম +
      // ইংরেজি নাম + স্লোগান, মেনু, অ্যাকাউন্ট, সোনালি ভর্তি বোতাম),
      // হালকা নামাজের ফালি, "নোটিশ" লেবেলসহ টিকার, এক সারির ফুটার।
      // লিংকগুলো সিস্টেমের আসল পেজেই যায়।
      const t = sunTimes();
      const dateTxt = new Date().toLocaleDateString("bn-BD",
        { weekday: "long", day: "numeric", month: "long", year: "numeric" })
        + (hijriText() ? "  ◆  " + hijriText() : "");
      const activeM = /href="([^"]+)" class="active"/.exec(nav || "");
      const active = activeM ? activeM[1] : "";
      const navLinks = [["#/", "হোম"], ["#/about", "আমাদের সম্পর্কে"],
        ["#/departments", "বিভাগ"], ["#/about", "শিক্ষকবৃন্দ"],
        ["#/notices", "নোটিশ"], ["#/donate", "দান"], ["#/contact", "যোগাযোগ"]]
        .filter(([h]) => h !== "#/notices" || moduleOn("notices"));
      const activeIdx = navLinks.findIndex(([h]) => h === active);
      const tickItems = notices.length ? notices.map((n) => n.title)
        : [s.slogan || "আসসালামু আলাইকুম ওয়া রাহমাতুল্লাহ"];
      const tickHalf = tickItems.map((x) => `<span>${esc(x)}</span>`).join("");
      const bookSvg = `<svg width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>`;
      const enName = cleanText(s.name_en || s.english_name || "");
      app.innerHTML = `
      <header class="tpl2-head"><div class="tpl2-hd">
        <a class="tpl2-brand" href="#/">
          <span class="tpl2-logo">${s.logo_data
            ? `<img src="${esc(safeImgUrl(s.logo_data))}" alt="">` : bookSvg}</span>
          <span><span class="tpl2-bname">${esc(s.name || "মাদ্রাসা")}</span>
          ${enName ? `<span class="tpl2-ben">${esc(enName)}</span>` : ""}
          ${s.slogan ? `<span class="tpl2-bslogan">${esc(s.slogan)}</span>` : ""}</span>
        </a>
        <button class="tpl2-burger" id="nav-burger" type="button" aria-label="মেনু" aria-expanded="false" aria-controls="nav-links"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 6h16M4 12h16M4 18h16"/></svg></button>
        <nav class="tpl2-nav" id="nav-links">${navLinks.map(([h, tx], i) =>
          `<a href="${h}" class="${i === activeIdx ? "active" : ""}">${tx}</a>`).join("")}
          <a class="tpl2-btn-account" href="#/guardian-login"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/></svg> অ্যাকাউন্ট</a>
          <a class="tpl2-btn tpl2-btn-gold" href="#/admission">অনলাইন ভর্তি →</a>
        </nav>
      </div></header>
      <div class="tpl2-prayer" title="ঢাকার আনুমানিক সময়; স্থানীয় মসজিদের সময়ই চূড়ান্ত"><div class="tpl2-prayer-in">
        <span class="tpl2-pdt"><svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="10"/><path d="M12 6v6l4 2"/></svg> ${esc(dateTxt)}</span>
        <span class="tpl2-ptimes">${t.waqts.map(([n, tm]) =>
          `<span>${n} <b>${tm}</b></span>`).join("")}</span>
      </div></div>
      <div class="tpl2-ticker"><div class="tpl2-ticker-in">
        <span class="tpl2-tag">নোটিশ</span>
        <div class="tpl2-tview"><div class="tpl2-track">${tickHalf}${tickHalf}</div></div>
      </div></div>
      <main class="tpl2-main">${mainHtml}</main>
      <footer class="tpl2-foot"><div class="tpl2-foot-in">
        <span>© ${bnDigits(new Date().getFullYear())} ${esc(s.name || "")}। সর্বস্বত্ব সংরক্ষিত।</span>
        <span><a href="#/about">গোপনীয়তা নীতি</a> &nbsp;|&nbsp; <a href="#/about">শর্তাবলী</a> &nbsp;|&nbsp; <a href="#/">সাইট ম্যাপ</a></span>
      </div></footer>
      <button class="to-top" id="to-top" type="button" aria-label="উপরে যান" title="উপরে যান">↑</button>`;
      window.scrollTo(0, 0);
      document.getElementById("to-top").onclick = () => window.scrollTo({ top: 0, behavior: "smooth" });
      const burger2 = document.getElementById("nav-burger");
      if (burger2) burger2.onclick = () => {
        const open = document.getElementById("nav-links").classList.toggle("open");
        burger2.setAttribute("aria-expanded", open ? "true" : "false");
      };
      return;
    }
    if (siteTemplate() === "madrasa-3") {
      // দারুল হিকমা প্রিভিউর হুবহু কাঠামো: উপরে টিল দাগ, মাঝখানে
      // লোগো-নাম-ইংরেজি নাম-স্লোগান, সাদা স্টিকি মেনু বার (টিল লেখা,
      // অ্যাকাউন্ট + বালি রঙের ভর্তি বোতাম), হালকা নামাজের ফালি,
      // "নোটিশ" লেবেলসহ টিকার, মাঝখানে সাজানো এক কলামের ফুটার।
      // লিংকগুলো সিস্টেমের আসল পেজেই যায়।
      const t = sunTimes();
      const dateTxt = new Date().toLocaleDateString("bn-BD",
        { weekday: "long", day: "numeric", month: "long", year: "numeric" })
        + (hijriText() ? "  ◆  " + hijriText() : "");
      const activeM = /href="([^"]+)" class="active"/.exec(nav || "");
      const active = activeM ? activeM[1] : "";
      const navLinks = [["#/", "হোম"], ["#/departments", "বিভাগ"],
        ["#/notices", "নোটিশ"], ["#/about", "শিক্ষকবৃন্দ"],
        ["#/about", "আমাদের সম্পর্কে"], ["#/donate", "দান"],
        ["#/contact", "যোগাযোগ"]]
        .filter(([h]) => h !== "#/notices" || moduleOn("notices"));
      const activeIdx = navLinks.findIndex(([h]) => h === active);
      const tickItems = notices.length ? notices.map((n) => n.title)
        : [s.slogan || "আসসালামু আলাইকুম ওয়া রাহমাতুল্লাহ"];
      const tickHalf = tickItems.map((x) => `<span>${esc(x)}</span>`).join("");
      const bookSvg = `<svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>`;
      const enName = cleanText(s.name_en || s.english_name || "");
      app.innerHTML = `
      <header class="tpl3-head">
        <div class="tpl3-brand">
          <a class="tpl3-logo" href="#/" aria-label="হোম">${s.logo_data
            ? `<img src="${esc(safeImgUrl(s.logo_data))}" alt="">` : bookSvg}</a>
          <div class="tpl3-bname">${esc(s.name || "মাদ্রাসা")}</div>
          ${enName ? `<div class="tpl3-ben">${esc(enName)}</div>` : ""}
          ${s.slogan ? `<div class="tpl3-bslogan">${esc(s.slogan)}</div>` : ""}
        </div>
        <div class="tpl3-menubar"><div class="tpl3-menubar-in">
          <button class="tpl3-burger" id="nav-burger" type="button" aria-label="মেনু" aria-expanded="false" aria-controls="nav-links"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M3 6h18M3 12h18M3 18h18"/></svg></button>
          <nav class="tpl3-nav" id="nav-links">${navLinks.map(([h, tx], i) =>
            `<a href="${h}" class="${i === activeIdx ? "active" : ""}">${tx}</a>`).join("")}</nav>
          <div class="tpl3-head-btns">
            <a class="tpl3-btn tpl3-btn-line" href="#/guardian-login">অ্যাকাউন্ট</a>
            <a class="tpl3-btn" href="#/admission">অনলাইন ভর্তি</a>
          </div>
        </div></div>
      </header>
      <div class="tpl3-prayer" title="ঢাকার আনুমানিক সময়; স্থানীয় মসজিদের সময়ই চূড়ান্ত"><div class="tpl3-prayer-in">
        <span>${esc(dateTxt)}</span>
        ${t.waqts.map(([n, tm]) => `<span>${n} <b>${tm}</b></span>`).join("")}
      </div></div>
      <div class="tpl3-ticker">
        <div class="tpl3-ticker-label">নোটিশ</div>
        <div class="tpl3-tview"><div class="tpl3-track">${tickHalf}${tickHalf}</div></div>
      </div>
      <main class="tpl3-main">${mainHtml}</main>
      <footer class="tpl3-foot">
        <div class="tpl3-fname">${esc(s.name || "")}</div>
        <p>© ${bnDigits(new Date().getFullYear())} ${esc(s.name || "")}। সর্বস্বত্ব সংরক্ষিত।</p>
        <p><a href="#/about">গোপনীয়তা নীতি</a> &nbsp;|&nbsp; <a href="#/about">শর্তাবলী</a> &nbsp;|&nbsp; <a href="#/">সাইট ম্যাপ</a></p>
      </footer>
      <button class="to-top" id="to-top" type="button" aria-label="উপরে যান" title="উপরে যান">↑</button>`;
      window.scrollTo(0, 0);
      document.getElementById("to-top").onclick = () => window.scrollTo({ top: 0, behavior: "smooth" });
      const burger3 = document.getElementById("nav-burger");
      if (burger3) burger3.onclick = () => {
        const open = document.getElementById("nav-links").classList.toggle("open");
        burger3.setAttribute("aria-expanded", open ? "true" : "false");
      };
      return;
    }
    if (siteTemplate() === "madrasa-4") {
      // ফালাহ প্রিভিউর হুবহু কাঠামো: বাঁয়ে একটানা স্থির নেভি সাইডবার
      // (লোগো-নাম-স্লোগান, মেনু, সোনালি ভর্তি + অ্যাকাউন্ট বোতাম,
      // নিচে ঠিকানা/ফোন/অফিসের সাইড নোট), ডানে মূল অংশ — ফোনে
      // উপরে নেভি টপবার (বার্গার + নাম), সাইডবার স্লাইড হয়ে আসে।
      // মূল অংশের শুরুতে হালকা নামাজের ফালি (তারিখ + পাঁচ ওয়াক্ত),
      // "নোটিশ" লেবেলসহ টিকার, শেষে গাঢ় নেভি ফুটার।
      // লিংকগুলো সিস্টেমের আসল পেজেই যায়।
      const t = sunTimes();
      const dateTxt = new Date().toLocaleDateString("bn-BD",
        { weekday: "long", day: "numeric", month: "long", year: "numeric" })
        + (hijriText() ? " · " + hijriText() : "");
      const activeM = /href="([^"]+)" class="active"/.exec(nav || "");
      const active = activeM ? activeM[1] : "";
      const navLinks = [["#/", "হোম"], ["#/departments", "বিভাগসমূহ"],
        ["#/about", "আমাদের সম্পর্কে"], ["#/about", "শিক্ষকবৃন্দ"],
        ["#/gallery", "গ্যালারি"], ["#/donate", "দান করুন"],
        ["#/contact", "যোগাযোগ"]]
        .filter(([h]) => h !== "#/gallery" || moduleOn("gallery"));
      const activeIdx = navLinks.findIndex(([h]) => h === active);
      const tickItems = notices.length ? notices.map((n) => n.title)
        : [s.slogan || "আসসালামু আলাইকুম ওয়া রাহমাতুল্লাহ"];
      const enName = cleanText(s.name_en || s.english_name || "");
      const sideNote = [
        s.address ? `ঠিকানা: ${esc(cleanText(s.address))}` : "",
        s.phone ? `ফোন: <span class="tpl4-kal">${esc(bnDigits(s.phone))}</span>` : "",
        (s.address || s.phone || s.office_hours)
          ? `অফিস: ${esc(s.office_hours || "সকাল ৯টা — বিকেল ৪টা")}` : "",
      ].filter(Boolean).join("<br>");
      app.innerHTML = `
      <aside class="tpl4-sidebar" id="tpl4-sidebar">
        <div class="tpl4-logo">
          <span class="tpl4-logo-mark">${s.logo_data
            ? `<img src="${esc(safeImgUrl(s.logo_data))}" alt="">`
            : `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 20V10l8-6 8 6v10"/><path d="M9 20v-6h6v6"/></svg>`}</span>
          <span>
            <span class="tpl4-logo-name">${esc(s.name || "মাদ্রাসা")}</span>
            ${s.slogan ? `<span class="tpl4-logo-sub">${esc(s.slogan)}</span>` : ""}
            ${enName ? `<span class="tpl4-logo-sub tpl4-logo-en">${esc(enName)}</span>` : ""}
          </span>
        </div>
        <nav class="tpl4-side-menu">${navLinks.map(([h, tx], i) =>
          `<a href="${h}" class="${i === activeIdx ? "active" : ""}">${tx}</a>`).join("")}
        </nav>
        <div class="tpl4-side-actions">
          <a class="tpl4-btn tpl4-btn-gold" href="#/admission">অনলাইন ভর্তি</a>
          <a class="tpl4-btn tpl4-btn-account" href="#/guardian-login">অ্যাকাউন্টে লগইন</a>
        </div>
        ${sideNote ? `<div class="tpl4-side-note">${sideNote}</div>` : ""}
      </aside>
      <div class="tpl4-main">
        <div class="tpl4-topbar">
          <button class="tpl4-burger" id="nav-burger" type="button" aria-label="মেনু" aria-expanded="false" aria-controls="tpl4-sidebar"><span></span><span></span><span></span></button>
          <div class="tpl4-tname">${esc(s.name || "মাদ্রাসা")}</div>
        </div>
        <div class="tpl4-prayer" title="ঢাকার আনুমানিক সময়; স্থানীয় মসজিদের সময়ই চূড়ান্ত"><div class="wrap">
          <span class="tpl4-pdate">${esc(dateTxt)}</span>
          ${t.waqts.map(([n, tm]) => `<span>${n} <b>${tm}</b></span>`).join("")}
        </div></div>
        <div class="tpl4-ticker">
          <div class="tpl4-ticker-label">নোটিশ</div>
          <div class="tpl4-ticker-track"><span class="tpl4-ticker-inner">${tickItems.map((x) => esc(x)).join(" &nbsp;·&nbsp; ")}</span></div>
        </div>
        <main class="tpl4-content">${mainHtml}</main>
        <footer class="tpl4-foot"><div class="wrap">
          <div><div class="tpl4-fname">${esc(s.name || "")}</div>
          ${(s.slogan || enName) ? `<p>${esc(s.slogan || enName)}</p>` : ""}</div>
          <p>© <span class="tpl4-kal">${bnDigits(new Date().getFullYear())}</span> ${esc(s.name || "")}। সর্বস্বত্ব সংরক্ষিত।</p>
        </div></footer>
      </div>`;
      window.scrollTo(0, 0);
      const burger4 = document.getElementById("nav-burger");
      const sidebar4 = document.getElementById("tpl4-sidebar");
      if (burger4 && sidebar4) burger4.onclick = () => {
        const open = sidebar4.classList.toggle("open");
        burger4.setAttribute("aria-expanded", open ? "true" : "false");
      };
      if (sidebar4) sidebar4.querySelectorAll(".tpl4-side-menu a").forEach((a) =>
        a.addEventListener("click", () => {
          sidebar4.classList.remove("open");
          if (burger4) burger4.setAttribute("aria-expanded", "false");
        }));
      return;
    }
    if (siteTemplate() === "madrasa-5") {
      // রহমানিয়া প্রিভিউর হুবহু কাঠামো: ক্রিম স্টিকি হেডার, জলপাই নামাজ-স্ট্রিপ,
      // সাদা টিকার, ৩ কলামের ফুটার। লিংকগুলো সিস্টেমের আসল পেজেই যায়।
      const t = sunTimes();
      const dateTxt = new Date().toLocaleDateString("bn-BD",
        { weekday: "long", day: "numeric", month: "long", year: "numeric" })
        + (hijriText() ? " · " + hijriText() : "");
      const activeM = /href="([^"]+)" class="active"/.exec(nav || "");
      const active = activeM ? activeM[1] : "";
      const navLinks = [["#/notices", "নোটিশ"], ["#/about", "শিক্ষকবৃন্দ"],
        ["#/departments", "বিভাগ"], ["#/gallery", "গ্যালারি"],
        ["#/donate", "দান"], ["#/contact", "যোগাযোগ"]]
        .filter(([h]) => (h !== "#/gallery" || moduleOn("gallery"))
          && (h !== "#/notices" || moduleOn("notices")));
      const tickItems = notices.length ? notices.map((n) => n.title)
        : [s.slogan || "আসসালামু আলাইকুম ওয়া রাহমাতুল্লাহ"];
      const tickHalf = tickItems.map((x) => `<span>${esc(x)}</span>`).join("");
      const bookSvg = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 6c-2-1.5-4.5-2-8-2v14c3.5 0 6 .5 8 2 2-1.5 4.5-2 8-2V4c-3.5 0-6 .5-8 2z"/><path d="M12 6v14"/></svg>`;
      app.innerHTML = `
      <header class="tpl5-head"><div class="tpl5-hd">
        <a class="tpl5-logo" href="#/" aria-label="হোম">${s.logo_data
          ? `<img src="${esc(safeImgUrl(s.logo_data))}" alt="">` : bookSvg}</a>
        <a class="tpl5-brand" href="#/"><b>${esc(s.name || "মাদ্রাসা")}</b>
          ${s.slogan ? `<span>${esc(s.slogan)}</span>` : ""}</a>
        <nav class="tpl5-nav" id="nav-links">${navLinks.map(([h, tx]) =>
          `<a href="${h}" class="${h === active ? "active" : ""}">${tx}</a>`).join("")}</nav>
        <a class="tpl5-btn" href="#/guardian-login">অ্যাকাউন্ট</a>
        <a class="tpl5-btn tpl5-btn-solid" href="#/admission">অনলাইন ভর্তি</a>
        <button class="tpl5-burger" id="nav-burger" type="button" aria-label="মেনু" aria-expanded="false" aria-controls="nav-links"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M4 7h16M4 12h16M4 17h16"/></svg></button>
      </div></header>
      <div class="tpl5-prayer" title="ঢাকার আনুমানিক সময়; স্থানীয় মসজিদের সময়ই চূড়ান্ত"><div class="tpl5-prayer-in">
        <span>${esc(dateTxt)}</span>
        ${t.waqts.map(([n, tm]) => `<span>${n} <b>${tm}</b></span>`).join("")}
      </div></div>
      <div class="tpl5-ticker"><div class="tpl5-ticker-in">${tickHalf}${tickHalf}</div></div>
      <main class="tpl5-main">${mainHtml}</main>
      <footer class="tpl5-foot">
        <div class="tpl5-ft">
          <div><h3>${esc(s.name || "")}</h3>
            <p>${esc(cleanText(s.about) || s.slogan || "").slice(0, 180)}</p></div>
          <div><h3>দ্রুত লিংক</h3>
            <a href="#/notices">নোটিশ বোর্ড</a><a href="#/departments">বিভাগ ও জামাত</a>
            <a href="#/donate">দান করুন</a><a href="#/contact">যোগাযোগ</a></div>
          <div><h3>যোগাযোগ</h3>
            ${s.address ? `<p>${esc(cleanText(s.address))}</p>` : ""}
            ${s.phone ? `<p>ফোন: <a href="tel:${esc(String(s.phone).replace(/[^0-9+]/g, ""))}">${esc(s.phone)}</a></p>` : ""}
            ${s.email ? `<p>ইমেইল: <a href="mailto:${esc(s.email)}">${esc(s.email)}</a></p>` : ""}
          </div>
        </div>
        <div class="tpl5-copy">© ${bnDigits(new Date().getFullYear())} ${esc(s.name || "")} · সর্বস্বত্ব সংরক্ষিত</div>
      </footer>
      <button class="to-top" id="to-top" type="button" aria-label="উপরে যান" title="উপরে যান">↑</button>`;
      window.scrollTo(0, 0);
      document.getElementById("to-top").onclick = () => window.scrollTo({ top: 0, behavior: "smooth" });
      const burger5 = document.getElementById("nav-burger");
      if (burger5) burger5.onclick = () => {
        const open = document.getElementById("nav-links").classList.toggle("open");
        burger5.setAttribute("aria-expanded", open ? "true" : "false");
      };
      return;
    }
    if (siteTemplate() === "school-2") {
      // নবজীবন প্রিভিউর হুবহু কাঠামো: সাদা টপবার (গোল নেভি লোগো,
      // নাম + স্লোগান, অভিভাবক অ্যাকাউন্ট / অনলাইন ভর্তি বোতাম),
      // নেভি মেনু বার, "নোটিশ" লেবেলসহ হালকা নীল টিকার, নেভি-গাঢ়
      // ৩ কলামের ফুটার। নামাজের ফালি প্রিভিউতে নেই, তাই এখানেও নেই।
      // লিংকগুলো সিস্টেমের আসল পেজেই যায়।
      const activeM = /href="([^"]+)" class="active"/.exec(nav || "");
      const active = activeM ? activeM[1] : "";
      const navLinks = [["#/", "হোম"], ["#/notices", "নোটিশ"],
        ["#/departments", "শ্রেণিসমূহ"], ["#/about", "শিক্ষকবৃন্দ"],
        ["#/gallery", "গ্যালারি"], ["#/admission", "ভর্তি"],
        ["#/contact", "যোগাযোগ"]]
        .filter(([h]) => (h !== "#/notices" || moduleOn("notices"))
          && (h !== "#/gallery" || moduleOn("gallery")));
      const activeIdx = navLinks.findIndex(([h]) => h === active);
      const tickItems = notices.length ? notices.map((n) => n.title)
        : [s.slogan || "আমাদের বিদ্যালয়ে স্বাগতম"];
      const tickHalf = Array.from(
        { length: Math.max(1, Math.ceil(3 / tickItems.length)) }, () => tickItems)
        .flat().map((x) => `<span>${esc(x)}</span>`).join("");
      const capSvg = `<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3 2 8l10 5 10-5-10-5Z"/><path d="M6 10.5V16c0 1.7 2.7 3 6 3s6-1.3 6-3v-5.5"/><path d="M22 8v6"/></svg>`;
      const enName = cleanText(s.name_en || s.english_name || "");
      const logo2 = s.logo_data
        ? `<img src="${esc(safeImgUrl(s.logo_data))}" alt="">` : capSvg;
      const phone2 = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
      const email2 = s.email && !/^demo@/i.test(s.email) ? s.email : "";
      app.innerHTML = `
      <header class="sch2x-head">
        <div class="sch2x-topbar"><div class="wrap sch2x-topbar-in">
          <a class="sch2x-brand" href="#/">
            <span class="sch2x-logo">${logo2}</span>
            <span><span class="sch2x-brand-name">${esc(s.name || "বিদ্যালয়")}</span>
            ${enName ? `<span class="sch2x-brand-en">${esc(enName)}</span>` : ""}
            ${s.slogan ? `<span class="sch2x-brand-slogan">${esc(s.slogan)}</span>` : ""}</span>
          </a>
          <div class="sch2x-head-btns">
            <a class="sch2x-btn sch2x-btn-outline" href="#/guardian-login">অ্যাকাউন্টে লগইন</a>
            <a class="sch2x-btn sch2x-btn-navy" href="#/admission">অনলাইন ভর্তি</a>
          </div>
          <button class="sch2x-burger" id="nav-burger" type="button" aria-label="মেনু খুলুন" aria-expanded="false" aria-controls="nav-links">
            <svg viewBox="0 0 24 24" fill="none" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4 7h16M4 12h16M4 17h16"/></svg>
          </button>
        </div></div>
        <nav class="sch2x-menubar"><div class="wrap">
          <ul class="sch2x-menu" id="nav-links">${navLinks.map(([h, tx], i) =>
            `<li><a href="${h}" class="${i === activeIdx ? "active" : ""}">${tx}</a></li>`).join("")}
          </ul>
        </div></nav>
        <div class="sch2x-ticker"><div class="wrap sch2x-ticker-in">
          <span class="sch2x-ticker-label">নোটিশ</span>
          <div class="sch2x-ticker-track"><div class="sch2x-ticker-move">${tickHalf}${tickHalf}</div></div>
        </div></div>
      </header>
      <main class="sch2x-main">${mainHtml}</main>
      <footer class="sch2x-foot"><div class="wrap">
        <div class="sch2x-foot-grid">
          <div>
            <div class="sch2x-foot-brand">
              <span class="sch2x-logo sch2x-foot-logo">${logo2}</span>
              <span class="sch2x-brand-name">${esc(s.name || "")}</span>
            </div>
            ${(cleanText(s.about) || s.slogan)
              ? `<p>${esc((cleanText(s.about) || s.slogan).slice(0, 180))}</p>` : ""}
          </div>
          <div><h3>দ্রুত লিংক</h3><ul>
            <li><a href="#/notices">নোটিশ বোর্ড</a></li>
            <li><a href="#/departments">শ্রেণিসমূহ</a></li>
            <li><a href="#/about">শিক্ষকবৃন্দ</a></li>
            <li><a href="#/admission">অনলাইন ভর্তি</a></li>
            <li><a href="#/guardian-login">অ্যাকাউন্টে লগইন</a></li>
          </ul></div>
          <div><h3>যোগাযোগ</h3><ul>
            ${s.address ? `<li>${esc(cleanText(s.address))}</li>` : ""}
            ${phone2 ? `<li>ফোন: <a href="tel:${esc(phone2)}">${esc(s.phone)}</a></li>` : ""}
            ${email2 ? `<li><a href="mailto:${esc(email2)}">${esc(email2)}</a></li>` : ""}
            ${s.facebook_url ? `<li><a href="${esc(safeUrl(s.facebook_url))}" target="_blank" rel="noopener">Facebook পেজ</a></li>` : ""}
            ${s.youtube_url ? `<li><a href="${esc(safeUrl(s.youtube_url))}" target="_blank" rel="noopener">YouTube চ্যানেল</a></li>` : ""}
          </ul></div>
        </div>
        <div class="sch2x-foot-bottom">© ${bnDigits(new Date().getFullYear())} ${esc(s.name || "")} · সর্বস্বত্ব সংরক্ষিত</div>
      </div></footer>`;
      window.scrollTo(0, 0);
      const burger2 = document.getElementById("nav-burger");
      if (burger2) burger2.onclick = () => {
        const open = document.getElementById("nav-links").classList.toggle("open");
        burger2.setAttribute("aria-expanded", open ? "true" : "false");
        burger2.setAttribute("aria-label", open ? "মেনু বন্ধ করুন" : "মেনু খুলুন");
      };
      return;
    }
    if (siteTemplate() === "school-3") {
      // সবুজ ছায়া প্রিভিউর হুবহু কাঠামো: মাঝখানে গোল লোগো ব্যাজ,
      // নাম, স্লোগান, স্থাপিত/EIIN লাইন; সবুজ স্টিকি মেনু বার
      // (কমলা ভর্তি + আউটলাইন অ্যাকাউন্ট বোতাম); ক্রিম টিকার
      // ("নোটিশ" লেবেলসহ); গাঢ় সবুজ ৩ কলামের ফুটার। নামাজের
      // ফালি প্রিভিউতে নেই, তাই এখানেও নেই। লিংকগুলো সিস্টেমের
      // আসল পেজেই যায়।
      const activeM = /href="([^"]+)" class="active"/.exec(nav || "");
      const active = activeM ? activeM[1] : "";
      const navLinks = [["#/", "হোম"], ["#/about", "প্রধান শিক্ষক"],
        ["#/notices", "নোটিশ"], ["#/departments", "শ্রেণিসমূহ"],
        ["#/about", "শিক্ষকবৃন্দ"], ["#/gallery", "গ্যালারি"],
        ["#/contact", "যোগাযোগ"]]
        .filter(([h]) => (h !== "#/notices" || moduleOn("notices"))
          && (h !== "#/gallery" || moduleOn("gallery")));
      const activeIdx = navLinks.findIndex(([h]) => h === active);
      const tickItems = notices.length ? notices.map((n) => n.title)
        : [s.slogan || "আমাদের বিদ্যালয়ে স্বাগতম"];
      const tickHalf = Array.from(
        { length: Math.max(1, Math.ceil(3 / tickItems.length)) }, () => tickItems)
        .flat().map((x) => `<span>${esc(x)}</span>`).join("");
      const bookSvg = `<svg viewBox="0 0 24 24" fill="none" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>`;
      const enName = cleanText(s.name_en || s.english_name || "");
      const estYear = Number(s.established_year || s.founded_year || s.established || 0);
      const eiin = cleanText(s.eiin || s.EIIN || "");
      const estParts = [
        estYear > 1900 && estYear <= new Date().getFullYear()
          ? "স্থাপিত: " + bnDigits(estYear) + " খ্রি." : "",
        eiin ? "EIIN: " + bnDigits(eiin) : "",
      ].filter(Boolean);
      const phone3 = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
      const email3 = s.email && !/^demo@/i.test(s.email) ? s.email : "";
      app.innerHTML = `
      <header class="sch3x-topbar"><div class="wrap">
        <a class="sch3x-logo-badge" href="#/" aria-label="হোম">${s.logo_data
          ? `<img src="${esc(safeImgUrl(s.logo_data))}" alt="">` : bookSvg}</a>
        <div class="sch3x-school-name">${esc(s.name || "বিদ্যালয়")}</div>
        ${enName ? `<div class="sch3x-school-en">${esc(enName)}</div>` : ""}
        ${s.slogan ? `<div class="sch3x-slogan">${esc(s.slogan)}</div>` : ""}
        ${estParts.length ? `<div class="sch3x-est">${estParts.join(" &nbsp;|&nbsp; ")}</div>` : ""}
      </div></header>
      <nav class="sch3x-menubar"><div class="wrap sch3x-menubar-in">
        <ul class="sch3x-menu" id="nav-links">${navLinks.map(([h, tx], i) =>
          `<li><a href="${h}" class="${i === activeIdx ? "active" : ""}">${tx}</a></li>`).join("")}
        </ul>
        <div class="sch3x-menu-actions">
          <a class="sch3x-btn sch3x-btn-admit" href="#/admission">অনলাইন ভর্তি</a>
          <a class="sch3x-btn sch3x-btn-account" href="#/guardian-login">অ্যাকাউন্ট</a>
        </div>
        <button class="sch3x-burger" id="nav-burger" type="button" aria-label="মেনু খুলুন" aria-expanded="false" aria-controls="nav-links">
          <svg viewBox="0 0 24 24" fill="none" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4 6h16M4 12h16M4 18h16"/></svg>
        </button>
      </div></nav>
      <div class="sch3x-ticker" aria-label="জরুরি নোটিশ">
        <div class="sch3x-ticker-label">
          <svg viewBox="0 0 24 24" fill="none" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m3 11 18-5v12L3 14v-3z"/><path d="M11.6 16.8a3 3 0 1 1-5.8-1.6"/></svg>
          নোটিশ
        </div>
        <div class="sch3x-ticker-track">${tickHalf}${tickHalf}</div>
      </div>
      <main class="sch3x-main">${mainHtml}</main>
      <footer class="sch3x-foot"><div class="wrap">
        <div class="sch3x-foot-grid">
          <div>
            <h3>${esc(s.name || "")}</h3>
            ${(cleanText(s.about) || s.slogan)
              ? `<p>${esc((cleanText(s.about) || s.slogan).slice(0, 180))}</p>` : ""}
          </div>
          <div><h3>দ্রুত লিংক</h3><ul>
            <li><a href="#/notices">নোটিশ বোর্ড</a></li>
            <li><a href="#/academic">ফলাফল ও মেধা তালিকা</a></li>
            <li><a href="#/admission">অনলাইন ভর্তি</a></li>
            <li><a href="#/guardian-login">অ্যাকাউন্টে লগইন</a></li>
          </ul></div>
          <div><h3>যোগাযোগ</h3><ul>
            ${s.address ? `<li>${esc(cleanText(s.address))}</li>` : ""}
            ${phone3 ? `<li>ফোন: <a href="tel:${esc(phone3)}">${esc(s.phone)}</a></li>` : ""}
            ${email3 ? `<li>ইমেইল: <a href="mailto:${esc(email3)}">${esc(email3)}</a></li>` : ""}
            ${s.facebook_url ? `<li><a href="${esc(safeUrl(s.facebook_url))}" target="_blank" rel="noopener">Facebook পেজ</a></li>` : ""}
            ${s.youtube_url ? `<li><a href="${esc(safeUrl(s.youtube_url))}" target="_blank" rel="noopener">YouTube চ্যানেল</a></li>` : ""}
          </ul></div>
        </div>
        <div class="sch3x-copy">© ${bnDigits(new Date().getFullYear())} ${esc(s.name || "")} — সর্বস্বত্ব সংরক্ষিত</div>
      </div></footer>`;
      window.scrollTo(0, 0);
      const burger3 = document.getElementById("nav-burger");
      if (burger3) burger3.onclick = () => {
        const open = document.getElementById("nav-links").classList.toggle("open");
        burger3.setAttribute("aria-expanded", open ? "true" : "false");
        burger3.setAttribute("aria-label", open ? "মেনু বন্ধ করুন" : "মেনু খুলুন");
      };
      return;
    }
    if (siteTemplate() === "school-4") {
      // বিদ্যানিকেতন প্রিভিউর হুবহু কাঠামো: একটাই টিল গ্রেডিয়েন্ট
      // হেডার (গোল ক্রেস্ট, নাম + স্লোগান, মেনু, অভিভাবক লগইন +
      // অ্যাম্বার ভর্তি বোতাম), সাদা টিকার ("নোটিশ" লেবেলসহ),
      // টিল-৯০০ ৩ কলামের ফুটার। নামাজের ফালি প্রিভিউতে নেই,
      // তাই এখানেও নেই। ভর্তি/লগইন মোডাল প্রিভিউর মতোই, তবে
      // আসল RPC-তে যায় (sch4xModalsHtml)। লিংকগুলো সিস্টেমের
      // আসল পেজেই যায়।
      const activeM = /href="([^"]+)" class="active"/.exec(nav || "");
      const active = activeM ? activeM[1] : "";
      const navLinks = [["#/", "হোম"], ["#/about", "আমাদের সম্পর্কে"],
        ["#/departments", "শ্রেণিসমূহ"], ["#/about", "শিক্ষকবৃন্দ"],
        ["#/gallery", "গ্যালারি"], ["#/contact", "যোগাযোগ"]]
        .filter(([h]) => h !== "#/gallery" || moduleOn("gallery"));
      const activeIdx = navLinks.findIndex(([h]) => h === active);
      const tickItems = notices.length
        ? notices.map((n) => `<span><b>${esc(sch4xNoticeCat(n))}:</b> ${esc(n.title)}</span>`)
        : [`<span>${esc(s.slogan || "আমাদের বিদ্যালয়ে স্বাগতম")}</span>`];
      const tickHalf = Array.from(
        { length: Math.max(1, Math.ceil(3 / tickItems.length)) }, () => tickItems)
        .flat().join("");
      const crestSvg = `<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/><path d="M12 6.5c1.2-1 2.6-1.5 4-1.5v6c-1.4 0-2.8.5-4 1.5-1.2-1-2.6-1.5-4-1.5V5c1.4 0 2.8.5 4 1.5z"/></svg>`;
      const enName = cleanText(s.name_en || s.english_name || "");
      const estYear = Number(s.established_year || s.founded_year || s.established || 0);
      const eiin = cleanText(s.eiin || s.EIIN || "");
      const subLine = [s.slogan || "",
        eiin ? "EIIN: " + bnDigits(eiin) : "",
        estYear > 1900 && estYear <= new Date().getFullYear()
          ? "স্থাপিত: " + bnDigits(estYear) : "",
      ].filter(Boolean).join(" · ");
      const phone4 = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
      const email4 = s.email && !/^demo@/i.test(s.email) ? s.email : "";
      const footContact = [
        s.address ? `<li><a href="#/contact">${esc(cleanText(s.address))}</a></li>` : "",
        phone4 ? `<li><a href="tel:${esc(phone4)}">${esc(s.phone)}</a></li>` : "",
        email4 ? `<li><a href="mailto:${esc(email4)}">${esc(email4)}</a></li>` : "",
        s.facebook_url ? `<li><a href="${esc(safeUrl(s.facebook_url))}" target="_blank" rel="noopener">Facebook পেজ</a></li>` : "",
        s.youtube_url ? `<li><a href="${esc(safeUrl(s.youtube_url))}" target="_blank" rel="noopener">YouTube চ্যানেল</a></li>` : "",
      ].filter(Boolean);
      document.body.style.overflow = "";
      const headBtns = `
        <button class="sch4x-btn sch4x-btn-outline" type="button" data-sch4x-open="sch4x-login-modal">লগইন</button>
        <button class="sch4x-btn sch4x-btn-amber" type="button" data-sch4x-open="sch4x-admission-modal">ভর্তি আবেদন</button>`;
      app.innerHTML = `
      <header class="sch4x-head"><div class="wrap sch4x-head-in">
        <a class="sch4x-brand" href="#/" aria-label="${esc(s.name || "বিদ্যালয়")} — হোম">
          <span class="sch4x-crest">${s.logo_data
            ? `<img src="${esc(safeImgUrl(s.logo_data))}" alt="">` : crestSvg}</span>
          <span><span class="sch4x-brand-name">${esc(s.name || "বিদ্যালয়")}</span>
          ${enName ? `<span class="sch4x-brand-en">${esc(enName)}</span>` : ""}
          ${subLine ? `<span class="sch4x-brand-slogan">${esc(subLine)}</span>` : ""}</span>
        </a>
        <nav class="sch4x-nav" id="nav-links" aria-label="প্রধান মেনু">${navLinks.map(([h, tx], i) =>
          `<a href="${h}" class="${i === activeIdx ? "active" : ""}">${tx}</a>`).join("")}
          <span class="sch4x-m-actions">${headBtns}</span>
        </nav>
        <div class="sch4x-head-actions">${headBtns}</div>
        <button class="sch4x-burger" id="nav-burger" type="button" aria-label="মেনু খুলুন" aria-expanded="false" aria-controls="nav-links">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4 7h16M4 12h16M4 17h16"/></svg>
        </button>
      </div></header>
      <div class="sch4x-ticker" aria-label="সর্বশেষ নোটিশ"><div class="wrap sch4x-ticker-in">
        <span class="sch4x-ticker-label">${sch4xIcon(SCH4X_P.mega, 2)} নোটিশ</span>
        <div class="sch4x-ticker-viewport"><div class="sch4x-ticker-track">${tickHalf}${tickHalf}</div></div>
      </div></div>
      <main class="sch4x-main">${mainHtml}</main>
      <footer class="sch4x-foot"><div class="wrap">
        <div class="sch4x-foot-grid${footContact.length ? "" : " sch4x-foot-grid-2"}">
          <div>
            <h3>${esc(s.name || "")}</h3>
            ${(cleanText(s.about) || s.slogan)
              ? `<p>${esc((cleanText(s.about) || s.slogan).slice(0, 180))}</p>` : ""}
          </div>
          <div><h3>দ্রুত লিংক</h3><ul class="sch4x-foot-links">
            <li><a href="#/about">আমাদের সম্পর্কে</a></li>
            <li><a href="#/departments">শ্রেণিসমূহ</a></li>
            <li><a href="#/about">শিক্ষকবৃন্দ</a></li>
            ${moduleOn("gallery") ? `<li><a href="#/gallery">গ্যালারি</a></li>` : ""}
          </ul></div>
          ${footContact.length ? `<div><h3>যোগাযোগ</h3>
            <ul class="sch4x-foot-links">${footContact.join("")}</ul></div>` : ""}
        </div>
        <div class="sch4x-foot-bottom">
          <span>© ${bnDigits(new Date().getFullYear())} ${esc(s.name || "")}। সর্বস্বত্ব সংরক্ষিত।</span>
          ${s.slogan ? `<span>${esc(s.slogan)}</span>`
            : enName ? `<span>${esc(enName)}</span>` : ""}
        </div>
      </div></footer>
      ${sch4xModalsHtml()}
      <div class="sch4x-toast" id="sch4x-toast" role="status" aria-live="polite"></div>`;
      window.scrollTo(0, 0);
      const burger4 = document.getElementById("nav-burger");
      const nav4 = document.getElementById("nav-links");
      if (burger4 && nav4) burger4.onclick = () => {
        const open = nav4.classList.toggle("open");
        burger4.setAttribute("aria-expanded", open ? "true" : "false");
        burger4.setAttribute("aria-label", open ? "মেনু বন্ধ করুন" : "মেনু খুলুন");
      };
      if (nav4) nav4.addEventListener("click", (e) => {
        if (e.target.closest("a")) {
          nav4.classList.remove("open");
          if (burger4) burger4.setAttribute("aria-expanded", "false");
        }
      });
      sch4xWireModals();
      return;
    }
    if (siteTemplate() === "school-5") {
      // আলোকবর্তিকা প্রিভিউর হুবহু কাঠামো: সাদা স্টিকি হেডার এক
      // সারিতে (ইনডিগো লোগো বাক্স, নাম + স্লোগান, মেনু, পিল
      // অ্যাকাউন্ট + গোলাপি অনলাইন ভর্তি বোতাম), গাঢ় ইনডিগো
      // টিকার ("নোটিশ:" লেবেলসহ), ইনডিগো-গাঢ় ৩ কলামের ফুটার।
      // নামাজের ফালি প্রিভিউতে নেই, তাই এখানেও নেই। হোমপেজে
      // মেনু/বোতাম প্রিভিউর মতোই পেজের অংশে স্ক্রল করে, অন্য
      // পেজে সিস্টেমের আসল পেজেই যায়।
      const activeM = /href="([^"]+)" class="active"/.exec(nav || "");
      const active = activeM ? activeM[1] : "";
      const onHome = active === "#/";
      const navLinks = [["#/notices", "নোটিশ", "sch5x-notice"],
        ["#/departments", "শ্রেণিসমূহ", "sch5x-classes"],
        ["#/about", "শিক্ষকবৃন্দ", "sch5x-teachers"],
        ["#/gallery", "গ্যালারি", "sch5x-gallery"],
        ["#/contact", "যোগাযোগ", "sch5x-contact"]]
        .filter(([h]) => (h !== "#/notices" || moduleOn("notices")) &&
          (h !== "#/gallery" || moduleOn("gallery")));
      const tickItems = notices.length ? notices.map((n) => n.title)
        : [s.slogan || "আমাদের বিদ্যালয়ে স্বাগতম"];
      const tickHalfItems = Array.from(
        { length: Math.max(1, Math.ceil(4 / tickItems.length)) },
        () => tickItems).flat();
      const tickHalf = tickHalfItems.map((x, i) =>
        `<span>${i === 0 ? "<b>নোটিশ:</b> " : ""}${esc(x)}</span>`).join("");
      const lampSvg = `<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3v3"/><path d="M12 6c1.8 1.6 2.6 3.1 2.6 4.6a2.6 2.6 0 1 1-5.2 0C9.4 9.1 10.2 7.6 12 6z"/><path d="M5 21h14"/><path d="M7 21c0-2.2 2.2-3.4 5-3.4s5 1.2 5 3.4"/></svg>`;
      const enName = cleanText(s.name_en || s.english_name || "");
      const estYear = Number(s.established_year || s.founded_year || s.established || 0);
      const eiin = cleanText(s.eiin || s.EIIN || "");
      const subLine = [s.slogan || "",
        eiin ? "EIIN: " + bnDigits(eiin) : "",
        estYear > 1900 && estYear <= new Date().getFullYear()
          ? "স্থাপিত: " + bnDigits(estYear) : "",
      ].filter(Boolean).join(" · ");
      const phone5 = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
      const email5 = s.email && !/^demo@/i.test(s.email) ? s.email : "";
      const footContact = [
        s.address ? `<p>${esc(cleanText(s.address))}</p>` : "",
        phone5 ? `<p>ফোন: <a href="tel:${esc(phone5)}">${esc(s.phone)}</a></p>` : "",
        email5 ? `<p><a href="mailto:${esc(email5)}">${esc(email5)}</a></p>` : "",
        s.facebook_url ? `<a href="${esc(safeUrl(s.facebook_url))}" target="_blank" rel="noopener">Facebook পেজ</a>` : "",
        s.youtube_url ? `<a href="${esc(safeUrl(s.youtube_url))}" target="_blank" rel="noopener">YouTube চ্যানেল</a>` : "",
      ].filter(Boolean);
      document.body.style.overflow = "";
      const headBtns = onHome
        ? `<button class="sch5x-btn sch5x-btn-ghost" type="button" data-sch5x-scroll="sch5x-account">অ্যাকাউন্ট</button>
           <button class="sch5x-btn sch5x-btn-rose" type="button" data-sch5x-scroll="sch5x-admission">অনলাইন ভর্তি</button>`
        : `<a class="sch5x-btn sch5x-btn-ghost" href="#/guardian-login">অ্যাকাউন্ট</a>
           <a class="sch5x-btn sch5x-btn-rose" href="#/admission">অনলাইন ভর্তি</a>`;
      app.innerHTML = `
      <header class="sch5x-head"><div class="wrap sch5x-hbar">
        <a class="sch5x-brand" href="#/" aria-label="${esc(s.name || "বিদ্যালয়")} — হোম">
          <span class="sch5x-logo">${s.logo_data
            ? `<img src="${esc(safeImgUrl(s.logo_data))}" alt="">` : lampSvg}</span>
          <span><b>${esc(s.name || "বিদ্যালয়")}</b>
          ${enName ? `<span class="sch5x-brand-en">${esc(enName)}</span>` : ""}
          ${subLine ? `<span>${esc(subLine)}</span>` : ""}</span>
        </a>
        <nav class="sch5x-nav" id="nav-links" aria-label="প্রধান মেনু">${navLinks.map(([h, tx, tid]) =>
          `<a href="${h}"${onHome ? ` data-sch5x-target="${tid}"` : ""}>${tx}</a>`).join("")}
        </nav>
        <div class="sch5x-hbtns">${headBtns}
          <button class="sch5x-burger" id="nav-burger" type="button" aria-label="মেনু" aria-expanded="false" aria-controls="nav-links">
            <svg viewBox="0 0 24 24" fill="none" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4 7h16M4 12h16M4 17h16"/></svg>
          </button>
        </div>
      </div></header>
      <div class="sch5x-ticker" aria-label="সর্বশেষ নোটিশ"><div class="sch5x-ticker-in">${tickHalf}${tickHalf}</div></div>
      <main class="sch5x-main">${mainHtml}</main>
      <footer class="sch5x-foot"><div class="wrap">
        <div class="sch5x-foot-grid${footContact.length ? "" : " sch5x-foot-grid-2"}">
          <div>
            <h3>${esc(s.name || "")}</h3>
            ${(cleanText(s.about) || s.slogan)
              ? `<p>${esc((cleanText(s.about) || s.slogan).slice(0, 180))}</p>` : ""}
          </div>
          <div>
            <h3>দ্রুত লিংক</h3>
            ${moduleOn("notices") ? `<a href="#/notices">নোটিশ বোর্ড</a>` : ""}
            <a href="#/departments">শ্রেণিসমূহ</a>
            <a href="#/about">শিক্ষকবৃন্দ</a>
            <a href="#/admission">অনলাইন ভর্তি</a>
          </div>
          ${footContact.length ? `<div>
            <h3>যোগাযোগ</h3>
            ${footContact.join("")}
          </div>` : ""}
        </div>
        <div class="sch5x-copy">© ${bnDigits(new Date().getFullYear())} ${esc(s.name || "")} · সর্বস্বত্ব সংরক্ষিত</div>
      </div></footer>`;
      window.scrollTo(0, 0);
      const burger5 = document.getElementById("nav-burger");
      const nav5 = document.getElementById("nav-links");
      if (burger5 && nav5) burger5.onclick = () => {
        const open = nav5.classList.toggle("open");
        burger5.setAttribute("aria-expanded", open ? "true" : "false");
      };
      const scrollToId = (id) => {
        const el = document.getElementById(id);
        if (!el) return false;
        el.scrollIntoView({ behavior: "smooth", block: "start" });
        return true;
      };
      if (nav5) nav5.addEventListener("click", (e) => {
        const a = e.target.closest("a");
        if (!a) return;
        nav5.classList.remove("open");
        if (burger5) burger5.setAttribute("aria-expanded", "false");
        const tid = a.getAttribute("data-sch5x-target");
        if (tid && scrollToId(tid)) e.preventDefault();
      });
      document.querySelectorAll("[data-sch5x-scroll]").forEach((b) => {
        b.onclick = () => {
          if (!scrollToId(b.getAttribute("data-sch5x-scroll"))) {
            location.hash = b.getAttribute("data-sch5x-scroll") === "sch5x-account"
              ? "#/guardian-login" : "#/admission";
          }
        };
      });
      return;
    }
    app.innerHTML = `
      <div class="topbar"><div class="marquee"><div class="marquee-track">${marqueeHalf(false)}${marqueeHalf(true)}</div></div></div>
      <header class="site-head"><div class="wrap head-in">
        <a class="brand-lockup" href="#/">
          ${logoHtml("logo")}
          <span class="brand-lines">
            <span class="brand-name">${esc(s.name || (isSchool() ? "বিদ্যালয়" : "প্রতিষ্ঠান"))}</span>
            <span class="brand-slogan">${esc(s.slogan || "")}</span>
          </span>
        </a>
        <button class="nav-burger" id="nav-burger" type="button" aria-label="মেনু" aria-expanded="false" aria-controls="nav-links">☰</button>
        ${isSchool() ? "" : prayerHead()}
        <div class="head-actions">
          <div class="head-btns">
            <button class="theme-btn" id="theme-btn" type="button" aria-label="থিম বদলান" title="থিম বদলান">◐</button>
            <a class="btn btn-orange" href="#/admission">ভর্তি আবেদন</a>
            <a class="btn btn-deep" href="#/guardian-login">অ্যাকাউন্ট</a>
          </div>
          <div class="head-social"><span class="lang-chip">BD&nbsp;বাং</span>${socialIcons()}</div>
        </div>
      </div></header>
      ${nav || publicNav("")}
      <main class="${nav ? "public-main" : "inner-main"}">${mainHtml}</main>
      <footer class="site-foot">
        <div class="wrap foot-cols">
          <div class="foot-col foot-brand">
            <div class="foot-brand-row">${logoHtml("foot-logo")}
              <div><div class="foot-name">${esc(s.name || "")}</div>
              <div class="foot-slogan">${esc(s.slogan || "")}</div></div></div>
            <p>${esc(cleanText(s.about) || "").slice(0, 180)}${(s.about || "").length > 180 ? "…" : ""}</p>
            <div class="foot-social">${socialIcons()}</div>
          </div>
          <div class="foot-col"><h3>দ্রুত লিংক</h3>
            <a href="#/">হোম</a><a href="#/about">আমাদের সম্পর্কে</a><a href="#/admission">ভর্তি আবেদন</a>
            <a href="#/notices">নোটিশ বোর্ড</a><a href="#/academic">একাডেমিক</a><a href="#/gallery">ছবি গ্যালারি</a>
          </div>
          <div class="foot-col"><h3>${isSchool() ? "শ্রেণিসমূহ" : "বিভাগসমূহ"}</h3>
            ${isSchool()
              ? (((site && site.classes) || []).length
                ? (site.classes).map((c) => `<a href="#/departments">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</a>`).join("")
                : `<a href="#/departments">শ্রেণিসমূহ</a>`)
              : (deps.length ? deps : ["নূরানী বিভাগ", "নাজেরা বিভাগ", "হিফজ বিভাগ", "কিতাব বিভাগ"])
                .map((d) => `<a href="#/departments">${esc(d)}</a>`).join("")}
            <a href="#/files">প্রয়োজনীয় ফাইল</a>${isSchool() ? "" : `<a href="#/donate">দান করুন</a>`}
          </div>
          <div class="foot-col"><h3>যোগাযোগ</h3>
            ${s.address ? `<p>${esc(cleanText(s.address))}</p>` : ""}
            ${s.phone ? `<a href="tel:${esc(String(s.phone).replace(/[^0-9+]/g, ""))}">${esc(s.phone)}</a>` : ""}
            ${s.email ? `<a href="mailto:${esc(s.email)}">${esc(s.email)}</a>` : ""}
            <a href="#/contact">যোগাযোগের পেজ →</a>
          </div>
        </div>
        <div class="foot-bottom">© ${bnDigits(new Date().getFullYear())} ${esc(s.name || "")} — সর্বস্বত্ব সংরক্ষিত</div>
      </footer>
      <button class="to-top" id="to-top" type="button" aria-label="উপরে যান" title="উপরে যান">↑</button>`;
    window.scrollTo(0, 0);
    document.getElementById("theme-btn").onclick = () => {
      localStorage.setItem("mm_theme", localStorage.getItem("mm_theme") === "dark" ? "light" : "dark");
      applyTheme();
    };
    document.getElementById("to-top").onclick = () => window.scrollTo({ top: 0, behavior: "smooth" });
    const burger = document.getElementById("nav-burger");
    if (burger) burger.onclick = () => {
      const open = document.getElementById("nav-links").classList.toggle("open");
      burger.setAttribute("aria-expanded", open ? "true" : "false");
    };
    bindBrandFit();
    fitBrandLines();
  }

  function publicNav(active) {
    const links = [["#/", "হোম"], ["#/about", "আমাদের সম্পর্কে"],
      ["#/departments", isSchool() ? "শ্রেণিসমূহ" : "বিভাগসমূহ"],
      ["#/admission", "ভর্তি"], ["#/notices", "নোটিশ বোর্ড"], ["#/academic", "একাডেমিক"],
      ["#/files", "ফাইল"], ["#/gallery", "গ্যালারি"], ["#/donate", "দান"],
      ["#/contact", "যোগাযোগ"]];
    const shown = links.filter(([h]) =>
      (h !== "#/files" || moduleOn("files")) && (h !== "#/gallery" || moduleOn("gallery")) &&
      (h !== "#/notices" || moduleOn("notices")) && (h !== "#/donate" || !isSchool()));
    return `<nav class="site-nav"><div class="wrap nav-bar">
      <div class="nav-in" id="nav-links">${shown
        .map(([h, t]) => `<a href="${h}" class="${h === active ? "active" : ""}">${t}</a>`).join("")}</div>
    </div></nav>`;
  }
  function secHead(eyebrow, title, subtitle) {
    return `<div class="sec-head"><span class="eyebrow">${esc(eyebrow)}</span>
      <h2>${esc(title)}</h2><div class="dash-divider"><i></i><i></i><i></i></div>
      ${subtitle ? `<p>${esc(subtitle)}</p>` : ""}</div>`;
  }

  const taka = (n) => "৳" + Number(n || 0).toLocaleString("bn-BD", { maximumFractionDigits: 2 });
  // step45: বেশি দেওয়া টাকা advance, ইভেন্টের পরিশোধ is_event
  const advanceStat = (v, label) => Number(v) > 0
    ? `<div class="stat"><strong>${taka(v)}</strong><span>${label || "অগ্রিম জমা"}</span></div>` : "";
  const eventBadge = (pay) => pay && pay.is_event
    ? ` <span class="badge warn">ইভেন্ট ফি</span>` : "";
  // step73: মাসভিত্তিক বেতন — কোন মাসের কত বাকি, running মাস আলাদা
  const monthlyFeesHtml = (r) => {
    const rows = (r && r.monthly_fees) || [];
    const run = (r && r.running_month) || null;
    if (!rows.length && !run) return "";
    const st = { paid: "পরিশোধ", partial: "আংশিক বাকি", due: "বাকি" };
    return `${run ? `<p style="margin:10px 0 4px">চলতি মাস (<strong>${esc(run.month_label || "")}</strong>) বেতন: <strong>${taka(run.amount)}</strong>${run.charged ? ` · বাকি <strong>${taka(run.due_amount)}</strong>` : ` · প্রতি মাসের ${bnNum(run.due_day || 1)} তারিখে উঠবে`}</p>` : ""}
      ${rows.length ? `<div class="table-scroll"><table class="list">
        <thead><tr><th>মাস</th><th>বেতন</th><th>পরিশোধ</th><th>বাকি</th><th>অবস্থা</th></tr></thead>
        <tbody>${rows.map((m) => `<tr><td>${esc(m.month_label)}${m.is_running ? ' <span class="badge">চলতি মাস</span>' : ""}</td><td>${taka(m.amount)}</td><td>${taka(m.paid_amount)}</td><td><strong>${taka(m.due_amount)}</strong></td><td>${st[m.status] || esc(m.status || "")}</td></tr>`).join("")}</tbody>
      </table></div>` : ""}`;
  };
  // প্রতিষ্ঠানের তারিখ সবসময় ঢাকার সময়ে (রসিদ/হাজিরা ভোররাতে আগের দিন নয়)
  const todayStr = () => new Date().toLocaleDateString("en-CA",
    { timeZone: "Asia/Dhaka" });
  const monthStr = () => todayStr().slice(0, 7);
  const ATT = { present: "উপস্থিত", absent: "অনুপস্থিত", leave: "ছুটি" };
  // হাজিরার ক্যালেন্ডার (শনিবার থেকে সপ্তাহ শুরু)
  function attCalendarHtml(days, today) {
    if (!days || !days.length) return "";
    const first = new Date(days[0].date + "T00:00:00");
    const lead = (first.getDay() + 1) % 7; // শনি=0
    const head = ["শনি", "রবি", "সোম", "মঙ্গল", "বুধ", "বৃহঃ", "শুক্র"]
      .map((d) => `<div class="pa-cal-head">${d}</div>`).join("");
    const blanks = Array.from({ length: lead },
      () => `<div class="pa-cal-day blank"></div>`).join("");
    const cells = days.map((d) => {
      const day = Number(String(d.date).slice(8, 10));
      const cls = d.status || "none";
      const fri = new Date(d.date + "T00:00:00").getDay() === 5;
      return `<div class="pa-cal-day ${cls}${d.date === today ? " today" : ""}${fri ? " fri" : ""}"
        title="${bnDate(d.date)} — ${ATT[d.status] || "হাজিরা হয়নি"}">${bnNum(day)}</div>`;
    }).join("");
    return `<div class="pa-cal">${head}${blanks}${cells}</div>`;
  }
  const METHOD = { cash: "ক্যাশ", nagad: "নগদ", bkash: "বিকাশ", bank: "ব্যাংক" };
  const FUND = { zakat: "যাকাত", sadaqah: "সদকা", lillah: "লিল্লাহ", general: "সাধারণ" };
  const MONTH_BN = ["জানুয়ারি", "ফেব্রুয়ারি", "মার্চ", "এপ্রিল", "মে", "জুন",
    "জুলাই", "আগস্ট", "সেপ্টেম্বর", "অক্টোবর", "নভেম্বর", "ডিসেম্বর"];
  const classOptions = (classes, sel, allLabel) =>
    (allLabel ? `<option value="">${allLabel}</option>` : "") +
    classes.map((c) => `<option value="${c.id}" ${c.id === sel ? "selected" : ""}>${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</option>`).join("");

  const bnNum = (n) => n == null ? "—" :
    Number(n).toLocaleString("bn-BD", { maximumFractionDigits: 2 });
  const DAYS = ["শনিবার", "রবিবার", "সোমবার", "মঙ্গলবার", "বুধবার", "বৃহস্পতিবার", "শুক্রবার"];
  const GRADE_RULE = "গ্রেডের নিয়ম (শতকরা অনুযায়ী): ৮০% বা বেশি A+, ৭০% বা বেশি A, " +
    "৬০% বা বেশি A-, ৫০% বা বেশি B, ৪০% বা বেশি C, ৩৩% বা বেশি D, ৩৩%-এর নিচে F। " +
    "মেধাক্রম জামাতের মধ্যে মোট নম্বর অনুযায়ী।";
  const LEAVE_STATUS = { pending: "অপেক্ষমাণ", approved: "অনুমোদিত", rejected: "বাতিল" };
  // সপ্তাহের রুটিন টেবিল: দিন অনুযায়ী সারি, ক্রম অনুযায়ী ক্লাস
  function routineTableHtml(entries, withActions) {
    return `<div class="table-scroll"><table class="list routine-table">
      <thead><tr><th>দিন</th><th>ক্লাসসমূহ</th></tr></thead><tbody>
      ${DAYS.map((d, i) => {
        const day = entries.filter((e) => e.day_of_week === i)
          .sort((a, b) => a.period_no - b.period_no);
        return `<tr><td class="name-font" style="white-space:nowrap">${d}</td><td>
          ${day.length ? day.map((e) => `<span class="routine-cell">
            <strong>${bnNum(e.period_no)}. ${esc(e.subject)}</strong>
            ${e.time_text ? `<br><span class="muted">${esc(e.time_text)}</span>` : ""}
            ${e.teacher_name ? `<br><span class="muted">${esc(e.teacher_name)}</span>` : ""}
            ${withActions ? `<br><button class="btn plain small" data-edit-rt="${e.id}">সম্পাদনা</button>
              <button class="btn danger small" data-del-rt="${e.id}">মুছুন</button>` : ""}
          </span>`).join("") : `<span class="muted">—</span>`}
        </td></tr>`;
      }).join("")}
      </tbody></table></div>`;
  }

  function alertBox(kind, msg) { return msg ? `<div class="alert ${kind}">${esc(msg)}</div>` : ""; }

  // ছবি সংকোচন: JPEG data URL (ছাত্রের ছবি ~৫০KB, স্ক্রিনশট/গ্যালারি বড়)
  function compressImage(file, maxDim, maxLen) {
    return new Promise((resolve, reject) => {
      const img = new Image();
      const url = URL.createObjectURL(file);
      img.onload = () => {
        URL.revokeObjectURL(url);
        let w = img.width, h = img.height;
        const max = maxDim || 480;
        if (w > max || h > max) { const r = max / Math.max(w, h); w = Math.round(w * r); h = Math.round(h * r); }
        const cv = document.createElement("canvas"); cv.width = w; cv.height = h;
        cv.getContext("2d").drawImage(img, 0, 0, w, h);
        let q = 0.82, out = cv.toDataURL("image/jpeg", q);
        while (out.length > (maxLen || 70000) && q > 0.3) { q -= 0.1; out = cv.toDataURL("image/jpeg", q); }
        resolve(out);
      };
      img.onerror = () => { URL.revokeObjectURL(url); reject(new Error("ছবিটা পড়া যাচ্ছে না। অন্য ছবি দিন।")); };
      img.src = url;
    });
  }
  const compressPhoto = (file) => compressImage(file, 480, 70000);

  // ---------- পাবলিক পেজ ----------
  const FUNDS = [
    ["যাকাত", "যাকাতের অর্থ শরিয়তসম্মত খাতে আলাদা হিসাব রেখে ব্যয় করা হয়।", "#b7791f"],
    ["সদকা", "সদকার অর্থ অসহায় ছাত্র ও দ্বীনি কাজে ব্যয় হয়।", "#0a7a5c"],
    ["লিল্লাহ", "লিল্লাহর অর্থ মাদ্রাসার যেকোনো কল্যাণমূলক কাজে লাগে।", "#2563eb"],
    ["সাধারণ", "সাধারণ দান মাদ্রাসার দৈনন্দিন পরিচালনায় সহায়তা করে।", "#04543f"],
    ["ভবন নির্মাণ", "নতুন ভবন ও শ্রেণিকক্ষ নির্মাণে আপনার অংশগ্রহণ।", "#c2410c"],
    ["এতিম তহবিল", "এতিম ছাত্রদের খাবার, পোশাক ও পড়াশোনার খরচ।", "#7c3aed"],
    ["মসজিদ", "মসজিদের রক্ষণাবেক্ষণ ও প্রয়োজনীয় কাজে দান।", "#0f766e"],
    ["ছাত্র বৃত্তি", "মেধাবী ও গরিব ছাত্রদের বৃত্তির জন্য সহায়তা।", "#be185d"],
  ];
  const ARTICLES = [
    ["নামাজ", "পাঁচ ওয়াক্ত নামাজের যত্ন", "নামাজ মুমিনের জীবনের কেন্দ্র। সময়মতো জামাতের সঙ্গে নামাজ আদায়ের অভ্যাস ছোটবেলা থেকেই গড়ে তোলা আমাদের চেষ্টা। পরিবারের সবাই মিলে নামাজের পরিবেশ তৈরি করলে সন্তান সহজে অভ্যস্ত হয়।"],
    ["কুরআন", "প্রতিদিন কুরআন তিলাওয়াত", "অল্প হলেও প্রতিদিন নিয়মিত কুরআন তিলাওয়াত করা উত্তম। অর্থ বুঝে পড়লে হৃদয়ে প্রভাব পড়ে বেশি। সন্তানকে প্রতিদিন নির্দিষ্ট সময়ে তিলাওয়াতে বসানোর অভ্যাস করুন।"],
    ["আখলাক", "সুন্দর চরিত্রের গুরুত্ব", "ইলমের সঙ্গে আমল ও আখলাক না থাকলে শিক্ষা পূর্ণ হয় না। সত্যবাদিতা, বড়দের সম্মান আর ছোটদের স্নেহ — এগুলোই একজন ছাত্রের আসল পরিচয়।"],
    ["দোয়া", "সকাল-সন্ধ্যার দোয়া", "সকাল ও সন্ধ্যায় মাসনুন দোয়াগুলো পড়লে সারাদিন আল্লাহর হেফাজতে থাকা যায়। পরিবারের সবাইকে নিয়ে অল্প সময় দোয়ার মজলিস বসানো যেতে পারে।"],
    ["রোজা", "রমজানের প্রস্তুতি", "রমজান আসার আগেই নামাজ, তিলাওয়াত ও দান-সদকার অভ্যাস বাড়িয়ে নিলে মাসটি কাজে লাগানো সহজ হয়। ছোটদের ধীরে ধীরে রোজায় অভ্যস্ত করুন।"],
    ["পরিবার", "সন্তানের দ্বীনি পরিবেশ", "ঘরে দ্বীনি বই, নামাজের জায়গা আর ভালো সঙ্গ থাকলে সন্তান নিজে থেকেই দ্বীনের দিকে ঝুঁকে। বাবা-মায়ের আমলই সন্তানের প্রথম পাঠ।"],
  ];
  // step72: img/ ফোল্ডারের ছবি নমুনা (stock) — প্রতিষ্ঠানের
  // নিজের ছবি বলে দেখানো যাবে না, caption-এ নমুনা লেখা থাকে।
  // আসল ছবি (হিরো/গ্যালারি) সবসময় আগে, নমুনা পরে।
  const SITE_PHOTOS = [
    { src: "/img/building.webp", caption: "নমুনা ছবি — মাদ্রাসা ভবন", sample: true,
      title: "শিক্ষা ও আদর্শের সমন্বয়ে আলোকিত প্রজন্ম",
      sub: "কুরআন-সুন্নাহর আলোকে দ্বীনি শিক্ষার পাশাপাশি সুন্দর চরিত্র গঠনই আমাদের অঙ্গীকার।" },
    { src: "/img/classroom.webp", caption: "নমুনা ছবি — ক্লাসরুম", sample: true,
      title: "যত্নে গড়ে ওঠে প্রতিটি ছাত্র",
      sub: "অভিজ্ঞ শিক্ষকমণ্ডলীর তত্ত্বাবধানে নূরানী থেকে কিতাব বিভাগ পর্যন্ত পাঠদান করা হয়।" },
    { src: "/img/library.webp", caption: "নমুনা ছবি — লাইব্রেরি", sample: true,
      title: "ইলমের ভান্ডার, পাঠের আনন্দ",
      sub: "সমৃদ্ধ লাইব্রেরিতে ছাত্ররা প্রতিদিন বই পড়ে জ্ঞান অর্জন করে।" },
    { src: "/img/courtyard.webp", caption: "নমুনা ছবি — মাদ্রাসা আঙিনা", sample: true,
      title: "আনন্দময় পরিবেশে বেড়ে ওঠা",
      sub: "খেলাধুলা ও বন্ধুত্বের মধ্য দিয়ে সুস্থ-সুন্দর শৈশব গড়ে ওঠে আমাদের আঙিনায়।" },
  ];
  // গ্যালারির placeholder (রঙিন বাক্স) বাদ দিয়ে আসল ছবি; নিজস্ব ছবির সঙ্গে মিলিয়ে ডুপ্লিকেট বাদ
  // পুরনো ডাটায় থাকা বন্ধনীর ডেমো-লেবেল প্রদর্শনে বাদ
  const cleanText = (t) => String(t || "").replace(/\s*\((?:ডেমো|Demo)[^)]*\)/g, "").replace(/^ডেমো ঠিকানা:\s*/, "").trim();
  function sitePhotos() {
    const real = galleryItems(); // step71: ছবি lazy হলেও তালিকায় থাকবে
    const seen = new Set(SITE_PHOTOS.map((x) => x.src));
    // স্কুলে মাদ্রাসার নমুনা ছবি নয় — শুধু আসল গ্যালারির ছবি
    const list = isSchool() ? real
      : real.concat(SITE_PHOTOS.filter(
          (x) => !real.some((y) => y.src === x.src)));
    // সাজান পেজে হিরোর ছবি বসালে সেটাই সবার আগে (হিরোতে দেখাবে)
    const hero = settings().hero_photo_data;
    return hero ? [{ src: hero, caption: "", title: "", sub: "" }]
      .concat(list.filter((x) => x.src !== hero)) : list;
  }
  function donateFormHtml() {
    return `<section class="donate-wrap"><form class="donate-card2" id="donate-form">
      <h2>দান করুন</h2>
      <div class="donate-row">
        <select name="fund" aria-label="দান তহবিল">${FUNDS.map(([f]) => `<option>${f}</option>`).join("")}</select>
        <input name="contact" placeholder="ফোন / ইমেইল" aria-label="ফোন বা ইমেইল">
        <div class="amount-box"><span>৳</span><input name="amount" type="number" min="1" inputmode="decimal" placeholder="পরিমাণ" aria-label="পরিমাণ"></div>
        <button class="btn btn-orange donate-submit" type="submit">দান করুন</button>
      </div>
      <div id="donate-msg"></div>
      <a class="donate-alt" href="#/donate">অন্য মাধ্যমে দান করতে চাইলে এখানে দেখুন</a>
    </form></section>`;
  }
  function wireDonateForm() {
    const form = document.getElementById("donate-form");
    if (!form) return;
    form.addEventListener("submit", (ev) => {
      ev.preventDefault();
      const s = settings();
      const fund = form.querySelector("[name=fund]").value, amount = form.querySelector("[name=amount]").value, contact = form.querySelector("[name=contact]").value.trim();
      const msg = document.getElementById("donate-msg");
      if (!amount || Number(amount) <= 0) {
        msg.innerHTML = alertBox("error", "অনুগ্রহ করে দানের পরিমাণ লিখুন।"); return;
      }
      const phone = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
      if (phone) {
        const wa = phone.startsWith("+") ? phone.slice(1)
          : phone.startsWith("0") ? "880" + phone.slice(1) : phone;
        const text = `আসসালামু আলাইকুম। আমি ${fund} খাতে ${taka(amount)} দান করতে চাই।` +
          (contact ? ` আমার যোগাযোগ: ${contact}।` : "") +
          (s.bkash_number ? ` বিকাশ নম্বর ${s.bkash_number}-এ পাঠাচ্ছি।` : "");
        window.open("https://wa.me/" + wa + "?text=" +
          encodeURIComponent(text), "_blank", "noopener");
      }
      msg.innerHTML = `<div class="alert ok">
        <strong>${esc(fund)} খাতে ${taka(amount)} দানের জন্য ধন্যবাদ।</strong><br>
        ${phone ? "WhatsApp খুলেছে — সেখানে পাঠান বাটন চাপলেই দানের খবর অফিসে পৌঁছে যাবে।<br>" : ""}
        ${s.bkash_number ? `বিকাশ নম্বর <b class="name-font">${esc(s.bkash_number)}</b>-এ টাকা পাঠিয়ে
          ${s.phone ? `<a href="tel:${esc(String(s.phone).replace(/[^0-9+]/g, ""))}">${esc(s.phone)}</a> নম্বরে` : "অফিসে"}
          জানালে রসিদ দেওয়া হবে।` : `দান পাঠানোর নম্বর জানতে <a href="#/contact">যোগাযোগ করুন</a>।`}
        ${contact ? `<br>আপনার যোগাযোগ: ${esc(contact)}` : ""}
      </div>`;
    });
    document.querySelectorAll("[data-fund]").forEach((b) => b.onclick = () => {
      form.querySelector("[name=fund]").value = b.dataset.fund;
      form.scrollIntoView({ behavior: "smooth", block: "center" });
    });
  }
  function autoCarousel(id) {
    const el = document.getElementById(id);
    if (!el) return;
    pubTimers.push(setInterval(() => {
      if (!document.body.contains(el)) return;
      const card = el.querySelector(":scope > *");
      const step = card ? card.offsetWidth + 18 : 300;
      if (el.scrollLeft + el.clientWidth >= el.scrollWidth - 10) el.scrollTo({ left: 0, behavior: "smooth" });
      else el.scrollBy({ left: step, behavior: "smooth" });
    }, 3500));
  }

  const ICON = {
    pin: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M12 2a7 7 0 0 0-7 7c0 5.2 7 13 7 13s7-7.8 7-13a7 7 0 0 0-7-7zm0 9.5A2.5 2.5 0 1 1 12 6.5a2.5 2.5 0 0 1 0 5z"/></svg>',
    phone: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M6.62 10.79c1.44 2.83 3.76 5.14 6.59 6.59l2.2-2.2c.27-.27.67-.36 1.02-.24 1.12.37 2.33.57 3.57.57.55 0 1 .45 1 1V20c0 .55-.45 1-1 1-9.39 0-17-7.61-17-17 0-.55.45-1 1-1h3.5c.55 0 1 .45 1 1 0 1.25.2 2.45.57 3.57.11.35.03.74-.25 1.02l-2.2 2.2z"/></svg>',
    mail: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M20 4H4a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V6a2 2 0 0 0-2-2zm0 4-8 5-8-5V6l8 5 8-5v2z"/></svg>',
    clock: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zm4.2 14.2L11 13V7h1.5v5.2l4.5 2.7-.8 1.3z"/></svg>',
    book: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M18 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V4a2 2 0 0 0-2-2zM6 4h5v8l-2.5-1.5L6 12V4z"/></svg>',
    exam: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M19 3h-4.2C14.4 1.8 13.3 1 12 1S9.6 1.8 9.2 3H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V5a2 2 0 0 0-2-2zm-7 0a1 1 0 1 1 0 2 1 1 0 0 1 0-2zm-1 14-4-4 1.4-1.4L11 14.2l5.6-5.6L18 10l-7 7z"/></svg>',
    cal: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M19 4h-1V2h-2v2H8V2H6v2H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6a2 2 0 0 0-2-2zm0 16H5V10h14v10zM5 8V6h14v2H5z"/></svg>',
    file: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8l-6-6zm2 16H8v-2h8v2zm0-4H8v-2h8v2zm-3-5V3.5L18.5 9H13z"/></svg>',
    dl: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M12 3v10.6l3.6-3.6L17 11.4l-5 5-5-5L8.4 10 12 13.6V3h0zM5 19h14v2H5v-2z" transform="translate(0,-1)"/></svg>',
    check: '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M9 16.2 4.8 12l-1.4 1.4L9 19 21 7l-1.4-1.4z"/></svg>',
  };
  const ADMISSION_NEEDS = [
    "ছাত্রের জন্ম নিবন্ধন সনদের ফটোকপি",
    "পাসপোর্ট সাইজের রঙিন ছবি ২ কপি",
    "পিতা-মাতার জাতীয় পরিচয়পত্রের ফটোকপি",
    "পূর্বের মাদ্রাসা/স্কুলের ছাড়পত্র (প্রযোজ্য ক্ষেত্রে)",
    "অভিভাবকের সচল মোবাইল নম্বর",
  ];
  function noticeCategory(n) {
    if (n.category || n.category_name) return n.category || n.category_name;
    const t = String(n.title || "") + " " + String(n.body || "");
    const rules = [
      [/ভর্তি/, "ভর্তি সংক্রান্ত"], [/পরীক্ষা|ফলাফল|মার্কশিট/, "পরীক্ষা সংক্রান্ত"],
      [/ছুটি|বন্ধ/, "ছুটির ঘোষণা"], [/ফি|বেতন|খোরাকি|টাকা/, "ফি সংক্রান্ত"],
      [/রুটিন|ক্লাস|পাঠ/, "পাঠ সংক্রান্ত"], [/সভা|মিটিং|অভিভাবক/, "সভার ঘোষণা"],
      [/দান|যাকাত|সদকা/, "দান সংক্রান্ত"],
    ];
    const hit = rules.find(([re]) => re.test(t));
    return hit ? hit[1] : "সাধারণ ঘোষণা";
  }
  function noticeCard(n) {
    const d = new Date(n.notice_date || n.created_at || Date.now());
    const isNew = (Date.now() - d.getTime()) < 14 * 86400000;
    return `<article class="notice-card">
      <div class="notice-card-top">
        <span class="notice-cat">${esc(noticeCategory(n))}</span>
        ${isNew ? `<span class="notice-new">নতুন</span>` : ""}
      </div>
      <h3>${esc(n.title)}</h3>
      <p>${esc(cleanText(n.body))}</p>
      <div class="notice-foot"><span class="notice-foot-ic">${ICON.cal}</span>${bnDate(n.notice_date || n.created_at)}</div>
    </article>`;
  }
  function noticeBoard(notices, limit) {
    const list = limit ? notices.slice(0, limit) : notices;
    return `<div class="notice-board"><div class="notice-board-head">
        <span class="nb-title">নোটিশ বোর্ড</span><span class="nb-sub">সর্বশেষ ঘোষণা ও তথ্য</span></div>
      ${list.length ? `<div class="notice-grid">${list.map(noticeCard).join("")}</div>`
        : `<p class="notice-empty">এখন কোনো নোটিশ নেই। নতুন নোটিশ এলে এখানেই দেখা যাবে।</p>`}
    </div>`;
  }
  // ---------- টেমপ্লেট ২: আল-নূর ধাঁচের হোমপেজ ----------
  // আল-নূর প্রিভিউর হুবহু সাজ (মিনিমাল সবুজ-সাদা-ধূসর, Kalpurush
  // শিরোনাম, ৮px কোণা, ছায়া নেই) ও অংশের ক্রম: হিরো, ওভারল্যাপ
  // পরিসংখ্যান বার, নোটিশ + প্রিন্সিপালের বার্তা, শিক্ষকবৃন্দ, সম্পর্কে
  // ৪ পয়েন্ট, বিভাগ, গ্যালারি, দান (বাছাই + কপি), যোগাযোগ ফর্ম।
  // সব তথ্য আসল ডেটা থেকে; খালি অংশ দেখানো হয় না; সাজান পেজের
  // site_sections সুইচ secOn() দিয়ে এখানেই মানা হয়।
  function pageHomeTpl2() {
    const d = tplHomeData(), s = d.s;
    const ic = (path, size) => `<svg width="${size || 22}" height="${size || 22}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${path}</svg>`;
    const P = {
      book: `<path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/>`,
      users: `<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.9"/><path d="M16 3.1a4 4 0 0 1 0 7.8"/>`,
      cap: `<path d="M22 10 12 5 2 10l10 5 10-5z"/><path d="M6 12.5V16c0 1.7 2.7 3 6 3s6-1.3 6-3v-3.5"/><path d="M22 10v6"/>`,
      mega: `<path d="m3 11 18-5v12L3 14v-3z"/><path d="M11.6 16.8a3 3 0 1 1-5.8-1.6"/>`,
      shield: `<path d="M12 22s8-3.6 8-10V5l-8-3-8 3v7c0 6.4 8 10 8 10z"/><path d="m9 12 2 2 4-4"/>`,
      heart: `<path d="M19 14c1.5-1.5 3-3.2 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.8 0-3.4 1-4.5 2.5C10.9 4 9.3 3 7.5 3A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4 3 5.5l7 7z"/>`,
      moon: `<path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z"/>`,
      image: `<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="9" cy="9" r="2"/><path d="m21 15-3.1-3.1a2 2 0 0 0-2.8 0L6 21"/>`,
      phone: `<path d="M22 16.9v3a2 2 0 0 1-2.2 2 19.8 19.8 0 0 1-8.6-3.1 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.1 1 .4 2 .7 2.9a2 2 0 0 1-.5 2.1L8.1 9.9a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-.4c.9.3 1.9.5 2.9.7a2 2 0 0 1 1.6 2z"/>`,
      pin: `<path d="M20 10c0 6-8 12-8 12S4 16 4 10a8 8 0 1 1 16 0Z"/><circle cx="12" cy="10" r="3"/>`,
      mail: `<rect x="2" y="4" width="20" height="16" rx="2"/><path d="m22 7-10 6L2 7"/>`,
      clock: `<circle cx="12" cy="12" r="10"/><path d="M12 6v6l4 2"/>`,
      fb: `<path d="M18 2h-3a5 5 0 0 0-5 5v3H7v4h3v8h4v-8h3l1-4h-4V7a1 1 0 0 1 1-1h3z"/>`,
      yt: `<rect x="2" y="5" width="20" height="14" rx="4"/><path d="m10 9 5 3-5 3z"/>`,
    };
    const secHead = (icon, title, more) => `<div class="tpl2-sec-head">
      <div class="tpl2-sec-title"><span class="tpl2-sec-ic">${ic(icon)}</span><h2>${title}</h2></div>
      ${more || ""}</div>`;
    const principal = d.teachers.find((t) =>
      /মুহতামিম|প্রধান|অধ্যক্ষ|head/i.test(String(t.designation || ""))) || null;
    const principalMsg = cleanText(s.principal_message || "");
    const principalName = cleanText(s.principal_name || "") || (principal && principal.name) || "";
    const principalDesig = cleanText(s.principal_designation || "") ||
      (principal && principal.designation) || "মুহতামিম";
    const principalPhoto = s.principal_photo_data ||
      (principal && principal.photo_data) || "";
    const phone = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
    const email = s.email && !/^demo@/i.test(s.email) ? s.email : "";
    const stats = [
      [d.depList.length, "বিভাগ", "মোট বিভাগ", P.book],
      [d.classes.length, "জামাত", "মোট জামাত", P.users],
      [d.teachers.length, "অভিজ্ঞ শিক্ষক", "শিক্ষক", P.cap],
    ].filter(([n]) => n > 0);
    const noticeRow = (n) => {
      const dt = new Date(n.notice_date || n.created_at || Date.now());
      return `<div class="tpl2-notice">
        <span class="tpl2-ndate">${bnDigits(String(dt.getDate()).padStart(2, "0"))} ${esc(MONTH_BN[dt.getMonth()] || "")} ${bnDigits(dt.getFullYear())}</span>
        <div><h3>${esc(n.title)}</h3>
        ${n.body ? `<p>${esc(cleanText(n.body)).slice(0, 140)}</p>` : ""}</div>
        <a class="tpl2-pdf" href="#/notices">বিস্তারিত</a></div>`;
    };
    const showNotices = secOn("notices") && moduleOn("notices") && d.notices.length;
    const showPrincipal = secOn("principal") && principalName && principalMsg;
    const points = [
      [P.book, "দ্বীনি ও আধুনিক শিক্ষা", "হিফজ ও কিতাব বিভাগের পাশাপাশি সাধারণ বিষয়ে পূর্ণাঙ্গ পাঠদান।"],
      [P.users, "অভিজ্ঞ ওস্তাদমণ্ডলী", "শিক্ষকরা প্রতিটি শিক্ষার্থীর পড়ার খোঁজ রাখেন।"],
      [P.shield, "নিরাপদ পরিবেশ", "পরিচ্ছন্ন ক্যাম্পাস, শৃঙ্খলাবদ্ধ পরিবেশ।"],
      [P.heart, "আখলাক গঠন", "নামাজ ও আদবের নিয়মিত অনুশীলন।"],
    ];
    const deptIcon = (x) => /হিফজ/.test(x) ? P.moon
      : /বালিকা|মহিলা/.test(x) ? P.heart
      : /সাধারণ/.test(x) ? P.users : P.book;
    const contactRows = [
      s.address ? [P.pin, "ঠিকানা", esc(cleanText(s.address))] : null,
      phone ? [P.phone, "ফোন", `<a href="tel:${esc(phone)}">${esc(s.phone)}</a>`] : null,
      email ? [P.mail, "ইমেইল", `<a href="mailto:${esc(email)}">${esc(email)}</a>`] : null,
      [P.clock, "অফিস সময়", esc(s.office_hours || "শনিবার–বৃহস্পতিবার, সকাল ৯টা – বিকাল ৪টা")],
      s.facebook_url ? [P.fb, "Facebook",
        `<a href="${esc(safeUrl(s.facebook_url))}" target="_blank" rel="noopener">Facebook পেজ</a>`] : null,
      s.youtube_url ? [P.yt, "YouTube",
        `<a href="${esc(safeUrl(s.youtube_url))}" target="_blank" rel="noopener">YouTube চ্যানেল</a>`] : null,
      s.map_url ? [P.pin, "মানচিত্র",
        `<a href="${esc(safeUrl(s.map_url))}" target="_blank" rel="noopener">মানচিত্রে দেখুন</a>`] : null,
    ].filter(Boolean);
    const showContact = secOn("contact") &&
      (s.address || phone || email || s.facebook_url || s.youtube_url || s.map_url);
    shell(`
      ${tplAlerts()}
      <div class="tpl2-hero"><div class="tpl2-hero-card">
        <div class="tpl2-hero-text">
          <div class="tpl2-bismillah">بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ</div>
          <h1>${esc(heroTitle("দ্বীনি শিক্ষায় গড়ি আগামীর যোগ্য প্রজন্ম"))}</h1>
          <p>${esc(heroText("কোরআন-হাদিসের পাশাপাশি বাংলা, ইংরেজি ও গণিত পড়ানো হয়।").slice(0, 220))}</p>
          <div class="tpl2-hero-btns">
            <a class="tpl2-btn" href="#/admission">ভর্তি আবেদন করুন →</a>
            <a class="tpl2-btn tpl2-btn-ghost" href="#/about">আমাদের সম্পর্কে জানুন</a>
          </div>
        </div>
        <div class="tpl2-hero-img"><img src="${esc(safeImgUrl(d.photos[0].src))}" alt="${esc(d.photos[0].caption || s.name || "")}"></div>
      </div></div>

      ${stats.length ? `<div class="tpl2-stats"><div class="tpl2-stats-in"
        ${stats.length !== 3 ? `style="grid-template-columns:repeat(${stats.length},1fr)"` : ""}>
        ${stats.map(([n, lbl, sub, icon]) => `<div class="tpl2-stat">
          <span class="tpl2-stat-ic">${ic(icon, 28)}</span>
          <div><div class="tpl2-stat-num">${bnDigits(n)}</div>
          <div class="tpl2-stat-lbl">${lbl}</div>
          <div class="tpl2-stat-sub">${sub}</div></div></div>`).join("")}
      </div></div>` : ""}

      ${(showNotices || showPrincipal) ? `<section class="tpl2-block">
        <div class="tpl2-grid2${showNotices && showPrincipal ? "" : " tpl2-grid1"}">
        ${showNotices ? `<div class="tpl2-card tpl2-card-pad">
          ${secHead(P.mega, "নোটিশ বোর্ড", `<a class="tpl2-more" href="#/notices">সকল নোটিশ দেখুন →</a>`)}
          ${d.notices.slice(0, 4).map(noticeRow).join("")}
        </div>` : ""}
        ${showPrincipal ? `<div class="tpl2-card tpl2-principal">
          ${principalPhoto
            ? `<img src="${esc(safeImgUrl(principalPhoto))}" alt="${esc(principalName)}" loading="lazy">`
            : `<div class="tpl2-principal-ava" aria-hidden="true">${esc(principalName.trim().charAt(0))}</div>`}
          <div class="tpl2-card-pad">
            <h2>প্রিন্সিপালের বার্তা</h2>
            <blockquote>“${esc(principalMsg)}”</blockquote>
            <div class="tpl2-who">${esc(principalName)}</div>
            <div class="tpl2-role">${esc(principalDesig)}${s.name ? ", " + esc(s.name) : ""}</div>
            <p class="tpl2-readmore"><a class="tpl2-more" href="#/about">আরও পড়ুন →</a></p>
          </div>
        </div>` : ""}
        </div></section>` : ""}

      ${secOn("teachers") && d.teachers.length ? `<section class="tpl2-block">
        <div class="tpl2-teachers-head"><h2>শিক্ষকবৃন্দ</h2></div>
        <div class="tpl2-teachers">${d.teachers.slice(0, 8).map((t) => `
          <div class="tpl2-teacher">${teacherAva(t, "tpl2-tava")}
            <h3>${esc(t.name)}</h3>
            ${t.designation ? `<span class="tpl2-ttag">${esc(t.designation)}</span>` : ""}
          </div>`).join("")}
        </div></section>` : ""}

      ${secOn("about") ? `<section class="tpl2-block">
        ${secHead(P.book, "আমাদের সম্পর্কে")}
        <p class="tpl2-sec-intro">${esc(cleanText(s.about) ||
          "এখানে কোরআন-হাদিসের পাশাপাশি বাংলা, ইংরেজি ও গণিত পড়ানো হয়। নিয়মিত পরীক্ষা ও হাজিরার হিসাব রাখা হয়।").slice(0, 220)}</p>
        <div class="tpl2-about-points">${points.map(([icon, h, tx]) => `
          <div class="tpl2-point"><span class="tpl2-point-ic">${ic(icon)}</span>
            <h3>${h}</h3><p>${tx}</p></div>`).join("")}
        </div></section>` : ""}

      ${secOn("departments") ? `<section class="tpl2-block">
        ${secHead(P.users, "বিভাগ ও জামাত")}
        <p class="tpl2-sec-intro">বয়স ও যোগ্যতা অনুযায়ী শিক্ষার্থীদের বিভিন্ন বিভাগে ভাগ করে পাঠদান করা হয়।</p>
        <div class="tpl2-dept-grid">${d.depList.map((x) => {
          const own = d.ownClasses(x);
          return `<div class="tpl2-dept"><span class="tpl2-dept-ic">${ic(deptIcon(x))}</span>
            <h3>${esc(x)}</h3><p>${esc(d.depText(x))}</p>
            ${own.length ? `<div class="tpl2-dept-meta">${own.map((c) =>
              esc(c.name) + (c.section ? " (" + esc(c.section) + ")" : "")).join(", ")}</div>` : ""}
          </div>`; }).join("")}
        </div></section>` : ""}

      ${secOn("gallery") && moduleOn("gallery") && d.photos.length > 1 ? `<section class="tpl2-block">
        ${secHead(P.image, "ছবির গ্যালারি")}
        <p class="tpl2-sec-intro">মাদ্রাসার কিছু ছবি।</p>
        <div class="tpl2-gallery">${d.photos.slice(0, 6).map((ph) => `
          <figure><img src="${esc(safeImgUrl(ph.src))}" alt="${esc(ph.caption || "")}" loading="lazy"${lazyPhotoAttrs(ph)}>
          ${ph.caption ? `<figcaption>${esc(ph.caption)}</figcaption>` : ""}</figure>`).join("")}
        </div></section>` : ""}

      ${secOn("donation") ? `<section class="tpl2-block">
        ${secHead(P.heart, "দান করুন")}
        <p class="tpl2-sec-intro">আপনার যাকাত ও সদকা এতিম ও অসহায় শিক্ষার্থীদের শিক্ষায় ব্যয় করা হয়। যাকাত ও সদকার হিসাব আলাদাভাবে রাখা হয়।</p>
        <div class="tpl2-donate-grid">
          <button type="button" class="tpl2-donate-card sel" data-fund="যাকাত"><h3>যাকাত</h3>
            <p>যাকাতের অর্থ শরীয়তসম্মত খাতে, এতিম ও গরিব শিক্ষার্থীদের জন্য ব্যয় করা হয়।</p>
            <span class="tpl2-sel-tag">নির্বাচিত — নিচের নম্বরে পাঠান</span></button>
          <button type="button" class="tpl2-donate-card" data-fund="সদকা / লিল্লাহ"><h3>সদকা / লিল্লাহ</h3>
            <p>সদকার অর্থ মাদ্রাসার উন্নয়ন, শিক্ষা উপকরণ ও সাধারণ খাতে ব্যয় করা হয়।</p>
            <span class="tpl2-sel-tag">নির্বাচিত — নিচের নম্বরে পাঠান</span></button>
        </div>
        <div class="tpl2-bkash">
          ${s.bkash_number ? `<div><small><span id="tpl2-donate-kind">যাকাত</span> পাঠান বিকাশে (পার্সোনাল)</small>
            <span class="tpl2-bkash-num">${esc(bnDigits(s.bkash_number))}</span></div>
            <button type="button" class="tpl2-copy-btn" id="tpl2-copy">নম্বর কপি করুন</button>`
          : `<div><small>দান পাঠানোর নম্বর জানতে <a href="#/contact">যোগাযোগ করুন</a>।</small></div>`}
        </div></section>` : ""}

      ${showContact ? `<section class="tpl2-block">
        ${secHead(P.phone, "যোগাযোগ")}
        <div class="tpl2-contact-grid${phone ? "" : " tpl2-grid1"}">
          <div class="tpl2-card tpl2-card-pad tpl2-contact-info">
            ${contactRows.map(([icon, label, val]) => `<div>
              <span class="tpl2-cic">${ic(icon, 18)}</span>
              <span><b>${label}</b><span>${val}</span></span></div>`).join("")}
          </div>
          ${phone ? `<div class="tpl2-card tpl2-card-pad">
            <form class="tpl2-form" id="tpl2-contact-form">
              <div class="tpl2-frow">
                <div class="tpl2-field"><label for="tpl2-c-name">আপনার নাম</label>
                  <input id="tpl2-c-name" name="name" required placeholder="নাম লিখুন" autocomplete="name"></div>
                <div class="tpl2-field"><label for="tpl2-c-phone">মোবাইল নম্বর</label>
                  <input id="tpl2-c-phone" name="phone" required inputmode="tel" placeholder="01XXXXXXXXX" autocomplete="tel"></div>
              </div>
              <div class="tpl2-field"><label for="tpl2-c-msg">বার্তা</label>
                <textarea id="tpl2-c-msg" name="message" rows="4" required placeholder="আপনার বার্তা লিখুন"></textarea></div>
              <button class="tpl2-submit" type="submit">বার্তা পাঠান</button>
              <div class="tpl2-form-msg" id="tpl2-contact-msg" role="status"></div>
            </form></div>` : ""}
        </div></section>` : ""}`, publicNav("#/"));
    // দান: তহবিল বাছাই + নম্বর কপি (প্রিভিউর মতো)
    document.querySelectorAll(".tpl2-donate-card").forEach((b) => b.onclick = () => {
      document.querySelectorAll(".tpl2-donate-card").forEach((x) => x.classList.remove("sel"));
      b.classList.add("sel");
      const kind = document.getElementById("tpl2-donate-kind");
      if (kind) kind.textContent = b.dataset.fund;
    });
    const copyBtn = document.getElementById("tpl2-copy");
    if (copyBtn) copyBtn.onclick = async () => {
      try { await navigator.clipboard.writeText(String(s.bkash_number || "").replace(/[^0-9+]/g, ""));
        copyBtn.textContent = "কপি হয়েছে"; }
      catch (_) { copyBtn.textContent = bnDigits(s.bkash_number || ""); }
      setTimeout(() => copyBtn.textContent = "নম্বর কপি করুন", 2000);
    };
    // যোগাযোগ ফর্ম: WhatsApp-এ আসল বার্তা (নকল সাফল্য নয়, রহমানিয়ার মতো)
    const cform = document.getElementById("tpl2-contact-form");
    if (cform) cform.onsubmit = (e) => {
      e.preventDefault();
      const f = new FormData(cform);
      const msg = document.getElementById("tpl2-contact-msg");
      if (!/^01[0-9]{9}$/.test(String(f.get("phone") || "").replace(/[\s-]/g, ""))) {
        msg.textContent = "সঠিক ১১ সংখ্যার মোবাইল নম্বর দিন (01 দিয়ে শুরু)।";
        msg.classList.add("show"); return;
      }
      const wa = phone.startsWith("+") ? phone.slice(1)
        : phone.startsWith("0") ? "880" + phone.slice(1) : phone;
      const text = `আসসালামু আলাইকুম। আমি ${f.get("name")} (মোবাইল: ${f.get("phone")})।\n${f.get("message")}`;
      msg.textContent = "WhatsApp খুলছে — সেখানে পাঠান বাটন চাপলেই বার্তা পৌঁছে যাবে।";
      msg.classList.add("show");
      window.open("https://wa.me/" + wa + "?text=" + encodeURIComponent(text), "_blank", "noopener");
    };
  }
  // ---------- টেমপ্লেট ৩: দারুল হিকমা ধাঁচের হোমপেজ ----------
  // দারুল হিকমা প্রিভিউর হুবহু সাজ ও অংশের ক্রম: পুরো ছবির হিরো,
  // এক লাইনের পরিসংখ্যান, বিভাগ সারি-তালিকা, নোটিশ + প্রিন্সিপালের
  // বার্তা পাশাপাশি, শিক্ষক সারি, সম্পর্কে ৪ আইটেম, গ্যালারি,
  // দান (বাছাই + কপি), যোগাযোগ ফর্ম। সব তথ্য আসল ডেটা থেকে;
  // খালি অংশ দেখানো হয় না; সাজান পেজের site_sections সুইচ
  // secOn() দিয়ে এখানেই মানা হয়।
  function pageHomeTpl3() {
    const d = tplHomeData(), s = d.s;
    const principal = d.teachers.find((t) =>
      /মুহতামিম|প্রধান|অধ্যক্ষ|head/i.test(String(t.designation || ""))) || null;
    const principalMsg = cleanText(s.principal_message || "");
    const principalName = cleanText(s.principal_name || "") || (principal && principal.name) || "";
    const principalDesig = cleanText(s.principal_designation || "") ||
      (principal && principal.designation) || "মুহতামিম";
    const principalPhoto = s.principal_photo_data ||
      (principal && principal.photo_data) || "";
    const phone = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
    const email = s.email && !/^demo@/i.test(s.email) ? s.email : "";
    const stats = [
      [d.depList.length, "বিভাগ"],
      [d.classes.length, "জামাত"],
      [d.teachers.length, "অভিজ্ঞ শিক্ষক"],
    ].filter(([n]) => n > 0);
    const depMeta = {
      "নূরানী": "বয়স ৫–৭ বছর", "নাজেরা": "নূরানী শেষে ভর্তি",
      "হিফজ": "নাজেরা শেষে ভর্তি", "কিতাব": "জামাতভিত্তিক পাঠদান",
      "সাধারণ": "সব বিভাগের সঙ্গে", "বালিকা": "পৃথক ভবনে ক্লাস",
    };
    const depDesc3 = {
      "নূরানী": "শিশুদের জন্য কোরআন শিক্ষার ভিত্তি, আরবি হরফ ও মাসনূন দোয়া।",
      "নাজেরা": "সহীহ-শুদ্ধভাবে কোরআন তিলাওয়াত ও তাজবীদ শিক্ষা।",
      "হিফজ": "হাফেজ ওস্তাদদের তত্ত্বাবধানে পূর্ণ কোরআন মুখস্থ।",
      "কিতাব": "মিজান থেকে দাওরায়ে হাদিস পর্যন্ত ধাপে ধাপে কিতাবি শিক্ষা।",
      "সাধারণ": "বাংলা, ইংরেজি, গণিত ও সাধারণ জ্ঞানে নিয়মিত ক্লাস।",
      "বালিকা": "মহিলা ওস্তাদদের তত্ত্বাবধানে পৃথক পরিবেশে শিক্ষা।",
    };
    const depKey = (x) => Object.keys(depDesc3).find((k) => x.includes(k));
    const noticeRow = (n) => {
      const dt = new Date(n.notice_date || n.created_at || Date.now());
      return `<div class="tpl3-notice-row">
        <div class="tpl3-ndate">${bnDigits(String(dt.getDate()).padStart(2, "0"))} ${esc(MONTH_BN[dt.getMonth()] || "")} ${bnDigits(dt.getFullYear())}</div>
        <div><h3>${esc(n.title)}</h3>
        ${n.body ? `<p>${esc(cleanText(n.body)).slice(0, 140)}</p>` : ""}</div>
        <a class="tpl3-pdf" href="#/notices">বিস্তারিত</a></div>`;
    };
    const showNotices = secOn("notices") && moduleOn("notices") && d.notices.length;
    const showPrincipal = secOn("principal") && principalName && principalMsg;
    const points = [
      ["দ্বীনি ও আধুনিক শিক্ষা", "হিফজ ও কিতাব বিভাগের পাশাপাশি সাধারণ বিষয়ে পূর্ণাঙ্গ পাঠদান।"],
      ["অভিজ্ঞ ওস্তাদমণ্ডলী", "শিক্ষকরা প্রতিটি শিক্ষার্থীর পড়ার খোঁজ রাখেন।"],
      ["নিরাপদ পরিবেশ", "পরিচ্ছন্ন ক্যাম্পাস, শৃঙ্খলাবদ্ধ পরিবেশ।"],
      ["আখলাক গঠন", "নামাজ ও আদবের নিয়মিত অনুশীলন।"],
    ];
    const contactRows = [
      s.address ? ["ঠিকানা", esc(cleanText(s.address))] : null,
      phone ? ["ফোন", `<a href="tel:${esc(phone)}">${esc(s.phone)}</a>`] : null,
      email ? ["ইমেইল", `<a href="mailto:${esc(email)}">${esc(email)}</a>`] : null,
      ["অফিস সময়", esc(s.office_hours || "শনিবার–বৃহস্পতিবার, সকাল ৯টা – বিকাল ৪টা")],
      s.facebook_url ? ["Facebook",
        `<a href="${esc(safeUrl(s.facebook_url))}" target="_blank" rel="noopener">Facebook পেজ</a>`] : null,
      s.youtube_url ? ["YouTube",
        `<a href="${esc(safeUrl(s.youtube_url))}" target="_blank" rel="noopener">YouTube চ্যানেল</a>`] : null,
      s.map_url ? ["মানচিত্র",
        `<a href="${esc(safeUrl(s.map_url))}" target="_blank" rel="noopener">মানচিত্রে দেখুন</a>`] : null,
    ].filter(Boolean);
    const showContact = secOn("contact") &&
      (s.address || phone || email || s.facebook_url || s.youtube_url || s.map_url);
    shell(`
      ${tplAlerts()}
      <div class="tpl3-hero">
        <img src="${esc(safeImgUrl(d.photos[0].src))}" alt="${esc(d.photos[0].caption || s.name || "")}">
        <div class="tpl3-hero-shade"></div>
        <div class="tpl3-hero-text"><div class="tpl3-hero-in">
          <div class="tpl3-bismillah">بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ</div>
          <h1>${esc(heroTitle("কিতাবের আলোয় গড়ে উঠুক আগামী প্রজন্ম"))}</h1>
          <p>${esc(heroText("কোরআন-হাদিসের পাশাপাশি বাংলা, ইংরেজি ও গণিত পড়ানো হয়।").slice(0, 220))}</p>
          <div class="tpl3-hero-btns">
            <a class="tpl3-btn" href="#/admission">ভর্তি আবেদন করুন</a>
            <a class="tpl3-btn tpl3-btn-ghost" href="#/about">আমাদের সম্পর্কে জানুন</a>
          </div>
        </div></div>
      </div>

      ${stats.length ? `<div class="tpl3-stats"><div class="tpl3-stats-in">
        ${stats.map(([n, lbl]) => `<b>${bnDigits(n)}</b> ${lbl}`)
          .join('<span class="tpl3-dot">·</span>')}
      </div></div>` : ""}

      ${secOn("departments") ? `<section class="tpl3-sec"><div class="wrap">
        <div class="tpl3-sec-head"><h2>বিভাগ ও জামাত</h2></div>
        <p class="tpl3-sec-sub">বয়স ও যোগ্যতা অনুযায়ী শিক্ষার্থীদের বিভিন্ন বিভাগে ভাগ করে পাঠদান করা হয়।</p>
        <div class="tpl3-dept-list">${d.depList.map((x) => {
          const own = d.ownClasses(x), k = depKey(x);
          return `<div class="tpl3-dept-row"><h3>${esc(x)}</h3>
            <div class="tpl3-dept-meta">${own.length
              ? own.map((c) => esc(c.name) + (c.section ? " (" + esc(c.section) + ")" : "")).join(", ")
              : esc(k ? depMeta[k] : "")}</div>
            <p>${esc(k ? depDesc3[k] : d.depText(x))}</p></div>`; }).join("")}
        </div>
      </div></section>` : ""}

      ${(showNotices || showPrincipal) ? `<section class="tpl3-sec tpl3-band">
        <div class="wrap tpl3-two-col${showNotices && showPrincipal ? "" : " tpl3-grid1"}">
        ${showNotices ? `<div>
          <div class="tpl3-sec-head"><h2>নোটিশ বোর্ড</h2></div>
          <p class="tpl3-sec-sub">সাম্প্রতিক নোটিশসমূহ।</p>
          <div class="tpl3-notice-list">${d.notices.slice(0, 4).map(noticeRow).join("")}</div>
        </div>` : ""}
        ${showPrincipal ? `<div class="tpl3-principal">
          <div class="tpl3-sec-head"><h2>প্রিন্সিপালের বার্তা</h2></div>
          <p class="tpl3-sec-sub">&nbsp;</p>
          ${principalPhoto
            ? `<img src="${esc(safeImgUrl(principalPhoto))}" alt="${esc(principalName)}" loading="lazy">`
            : `<div class="tpl3-principal-ava" aria-hidden="true">${esc(principalName.trim().charAt(0))}</div>`}
          <blockquote>“${esc(principalMsg)}”</blockquote>
          <div class="tpl3-who"><b>${esc(principalName)}</b>
          <span>${esc(principalDesig)}${s.name ? ", " + esc(s.name) : ""}</span></div>
        </div>` : ""}
        </div></section>` : ""}

      ${secOn("teachers") && d.teachers.length ? `<section class="tpl3-sec"><div class="wrap">
        <div class="tpl3-sec-head"><h2>শিক্ষকবৃন্দ</h2></div>
        <p class="tpl3-sec-sub">মাদ্রাসার ওস্তাদগণ।</p>
        <div class="tpl3-teacher-list">${d.teachers.slice(0, 8).map((t) => `
          <div class="tpl3-teacher-row">${teacherAva(t, "tpl3-tava")}
            <div><h3>${esc(t.name)}</h3>
            ${t.designation ? `<div class="tpl3-trole">${esc(t.designation)}</div>` : ""}</div>
          </div>`).join("")}
        </div>
      </div></section>` : ""}

      ${secOn("about") ? `<section class="tpl3-sec tpl3-band"><div class="wrap">
        <div class="tpl3-sec-head"><h2>আমাদের সম্পর্কে</h2></div>
        <p class="tpl3-sec-sub">${esc(cleanText(s.about) ||
          "এখানে কোরআন-হাদিসের পাশাপাশি বাংলা, ইংরেজি ও গণিত পড়ানো হয়। নিয়মিত পরীক্ষা ও হাজিরার হিসাব রাখা হয়।").slice(0, 220)}</p>
        <div class="tpl3-about-grid">${points.map(([h, tx]) => `
          <div class="tpl3-about-item"><h3>${h}</h3><p>${tx}</p></div>`).join("")}
        </div>
      </div></section>` : ""}

      ${secOn("gallery") && moduleOn("gallery") && d.photos.length > 1 ? `<section class="tpl3-sec"><div class="wrap">
        <div class="tpl3-sec-head"><h2>ছবির গ্যালারি</h2></div>
        <p class="tpl3-sec-sub">মাদ্রাসার কিছু ছবি।</p>
        <div class="tpl3-gallery">${d.photos.slice(0, 6).map((ph) => `
          <figure><img src="${esc(safeImgUrl(ph.src))}" alt="${esc(ph.caption || "")}" loading="lazy"${lazyPhotoAttrs(ph)}>
          ${ph.caption ? `<figcaption>${esc(ph.caption)}</figcaption>` : ""}</figure>`).join("")}
        </div>
      </div></section>` : ""}

      ${secOn("donation") ? `<section class="tpl3-sec tpl3-band"><div class="wrap">
        <div class="tpl3-sec-head"><h2>দান করুন</h2></div>
        <p class="tpl3-sec-sub">আপনার যাকাত ও সদকা এতিম ও অসহায় শিক্ষার্থীদের শিক্ষায় ব্যয় করা হয়। যাকাত ও সদকার হিসাব আলাদাভাবে রাখা হয়।</p>
        <div class="tpl3-donate-rows">
          <button type="button" class="tpl3-donate-row sel" data-fund="যাকাত"><h3>যাকাত</h3>
            <span><span class="tpl3-donate-p">যাকাতের অর্থ শরীয়তসম্মত খাতে, এতিম ও গরিব শিক্ষার্থীদের জন্য ব্যয় করা হয়।</span>
            <span class="tpl3-sel-note">নির্বাচিত — নিচের নম্বরে পাঠান</span></span></button>
          <button type="button" class="tpl3-donate-row" data-fund="সদকা / লিল্লাহ"><h3>সদকা / লিল্লাহ</h3>
            <span><span class="tpl3-donate-p">সদকার অর্থ মাদ্রাসার উন্নয়ন, শিক্ষা উপকরণ ও সাধারণ খাতে ব্যয় করা হয়।</span>
            <span class="tpl3-sel-note">নির্বাচিত — নিচের নম্বরে পাঠান</span></span></button>
        </div>
        <div class="tpl3-bkash">
          ${s.bkash_number ? `<div><div class="tpl3-bkash-lbl"><span id="tpl3-donate-kind">যাকাত</span> পাঠান বিকাশে (পার্সোনাল)</div>
            <div class="tpl3-bkash-num">${esc(bnDigits(s.bkash_number))}</div></div>
            <button type="button" class="tpl3-btn" id="tpl3-copy">নম্বর কপি করুন</button>`
          : `<div><div class="tpl3-bkash-lbl">দান পাঠানোর নম্বর জানতে <a href="#/contact">যোগাযোগ করুন</a>।</div></div>`}
        </div>
      </div></section>` : ""}

      ${showContact ? `<section class="tpl3-sec"><div class="wrap">
        <div class="tpl3-sec-head"><h2>যোগাযোগ</h2></div>
        <p class="tpl3-sec-sub">মাদ্রাসা অফিসে যোগাযোগ করুন।</p>
        <div class="tpl3-contact-grid${phone ? "" : " tpl3-grid1"}">
          <div class="tpl3-contact-list">
            ${contactRows.map(([label, val]) => `<div class="tpl3-contact-row">
              <b>${label}</b><span>${val}</span></div>`).join("")}
          </div>
          ${phone ? `<form class="tpl3-form" id="tpl3-contact-form">
            <div class="tpl3-field"><label for="tpl3-c-name">আপনার নাম</label>
              <input id="tpl3-c-name" name="name" required autocomplete="name"></div>
            <div class="tpl3-field"><label for="tpl3-c-phone">মোবাইল নম্বর</label>
              <input id="tpl3-c-phone" name="phone" required inputmode="tel" autocomplete="tel"></div>
            <div class="tpl3-field"><label for="tpl3-c-msg">বার্তা</label>
              <textarea id="tpl3-c-msg" name="message" rows="4" required></textarea></div>
            <button class="tpl3-btn tpl3-btn-teal" type="submit">বার্তা পাঠান</button>
            <div class="tpl3-form-msg" id="tpl3-contact-msg" role="status"></div>
          </form>` : ""}
        </div>
      </div></section>` : ""}`, publicNav("#/"));
    // দান: তহবিল বাছাই + নম্বর কপি (প্রিভিউর মতো)
    document.querySelectorAll(".tpl3-donate-row").forEach((b) => b.onclick = () => {
      document.querySelectorAll(".tpl3-donate-row").forEach((x) => x.classList.remove("sel"));
      b.classList.add("sel");
      const kind = document.getElementById("tpl3-donate-kind");
      if (kind) kind.textContent = b.dataset.fund;
    });
    const copyBtn = document.getElementById("tpl3-copy");
    if (copyBtn) copyBtn.onclick = async () => {
      try { await navigator.clipboard.writeText(String(s.bkash_number || "").replace(/[^0-9+]/g, ""));
        copyBtn.textContent = "কপি হয়েছে"; }
      catch (_) { copyBtn.textContent = bnDigits(s.bkash_number || ""); }
      setTimeout(() => copyBtn.textContent = "নম্বর কপি করুন", 2000);
    };
    // যোগাযোগ ফর্ম: WhatsApp-এ আসল বার্তা (নকল সাফল্য নয়, রহমানিয়ার মতো)
    const cform = document.getElementById("tpl3-contact-form");
    if (cform) cform.onsubmit = (e) => {
      e.preventDefault();
      const f = new FormData(cform);
      const msg = document.getElementById("tpl3-contact-msg");
      if (!/^01[0-9]{9}$/.test(String(f.get("phone") || "").replace(/[\s-]/g, ""))) {
        msg.textContent = "সঠিক ১১ সংখ্যার মোবাইল নম্বর দিন (01 দিয়ে শুরু)।";
        msg.classList.add("show"); return;
      }
      const wa = phone.startsWith("+") ? phone.slice(1)
        : phone.startsWith("0") ? "880" + phone.slice(1) : phone;
      const text = `আসসালামু আলাইকুম। আমি ${f.get("name")} (মোবাইল: ${f.get("phone")})।\n${f.get("message")}`;
      msg.textContent = "WhatsApp খুলছে — সেখানে পাঠান বাটন চাপলেই বার্তা পৌঁছে যাবে।";
      msg.classList.add("show");
      window.open("https://wa.me/" + wa + "?text=" + encodeURIComponent(text), "_blank", "noopener");
    };
  }
  // টেমপ্লেট ৪/৫-এর অভিন্ন আসল ডেটা (নমুনা নাম/সংখ্যা নয়)
  function tplHomeData() {
    const s = settings();
    const classes = (site && site.classes) || [];
    const teachers = ((site && site.teachers) || []).filter((t) => t && t.name);
    const deps = (s.departments || "").split("\n").map((x) => x.trim()).filter(Boolean);
    const depList = deps.length ? deps : ["নূরানী বিভাগ", "নাজেরা বিভাগ", "হিফজ বিভাগ", "কিতাব বিভাগ"];
    const depDesc = {
      "নূরানী": "কায়দা, আমপারা ও প্রাথমিক দ্বীনি শিক্ষার ভিত্তি।",
      "নাজেরা": "শুদ্ধ উচ্চারণে দেখে দেখে কুরআন তিলাওয়াত।",
      "হিফজ": "অভিজ্ঞ হাফেজ শিক্ষকের তত্ত্বাবধানে কুরআন মুখস্থ।",
      "কিতাব": "আরবি, ফিকহ ও হাদিসসহ উচ্চতর কিতাবি শিক্ষা।",
    };
    return {
      s, photos: sitePhotos(), classes, teachers,
      notices: (site && site.notices) || [], depList, depDesc,
      stats: [[depList.length, "বিভাগ"], [classes.length, "জামাত / শ্রেণি"], [teachers.length, "শিক্ষক"]]
        .filter(([n]) => n > 0),
      ownClasses: (d) => classes.filter((c) => d.includes(c.name.replace(/ বিভাগ$/, ""))),
      depText: (d) => { const k = Object.keys(depDesc).find((x) => d.includes(x));
        return k ? depDesc[k] : "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।"; },
    };
  }
  function tplAlerts() {
    return `${!API.configured() ? `<div class="wrap">${alertBox("info", "ব্যাকএন্ড এখনো সংযোগ করা হয়নি। README দেখে Supabase সেটআপ করে config.js-এ তথ্য বসান।")}</div>` : ""}
      ${site && site.active === false ? `<div class="wrap">${alertBox("error", (site && site.message_bn) || "এই মাদ্রাসার সাইট এখন বন্ধ আছে।")}</div>` : ""}`;
  }
  function tplDonateText(s) {
    return s.bkash_number
      ? `বিকাশ নম্বর <strong class="name-font">${esc(s.bkash_number)}</strong>-এ টাকা পাঠিয়ে
         ${s.phone ? `<a href="tel:${esc(String(s.phone).replace(/[^0-9+]/g, ""))}">${esc(s.phone)}</a> নম্বরে` : "অফিসে"}
         জানালে রসিদ দেওয়া হবে।`
      : `দান পাঠানোর নম্বর জানতে <a href="#/contact">যোগাযোগ করুন</a>।`;
  }
  function tplContactRows(s, p) {
    if (!(s.address || s.phone || s.email)) return "";
    return `<section class="${p}-sec"><div class="wrap">
      <div class="${p}-sec-head"><h2>যোগাযোগ</h2><a href="#/contact">যোগাযোগের পেজ →</a></div>
      <div class="${p}-contact">
        ${s.address ? `<p><span class="${p}-c-ic">${ICON.pin}</span>${esc(cleanText(s.address))}</p>` : ""}
        ${s.phone ? `<p><span class="${p}-c-ic">${ICON.phone}</span><a href="tel:${esc(String(s.phone).replace(/[^0-9+]/g, ""))}">${esc(s.phone)}</a></p>` : ""}
        ${s.email ? `<p><span class="${p}-c-ic">${ICON.mail}</span><a href="mailto:${esc(s.email)}">${esc(s.email)}</a></p>` : ""}
      </div></div></section>`;
  }
  // ---------- টেমপ্লেট ৪: ফালাহ ধাঁচের হোমপেজ ----------
  // ফালাহ প্রিভিউর হুবহু সাজ ও অংশের ক্রম: পুরো প্রস্থের হিরো ছবি,
  // নিচে শিরোনাম/লেখা/বোতাম/পরিসংখ্যান + ডানে নোটিশ বোর্ড, বিভাগ
  // কার্ড, হালকা ব্যান্ডে প্রিন্সিপালের বার্তা + ৪ বৈশিষ্ট্য, শিক্ষকবৃন্দ,
  // হালকা ব্যান্ডে গ্যালারি, দান (যাকাত/সদকা বাছাই + বিকাশ বাক্স),
  // হালকা ব্যান্ডে যোগাযোগ তথ্য + ফর্ম। সব তথ্য আসল ডেটা থেকে;
  // খালি অংশ দেখানো হয় না; সাজান পেজের site_sections সুইচ
  // secOn() দিয়ে এখানেই মানা হয়।
  function pageHomeTpl4() {
    const d = tplHomeData(), s = d.s;
    const ic = (path) => `<svg viewBox="0 0 24 24" aria-hidden="true">${path}</svg>`;
    const P = {
      book: `<path d="M4 19V6a2 2 0 0 1 2-2h13v13H6a2 2 0 0 0-2 2z"/><path d="M4 19a2 2 0 0 0 2 2h13"/>`,
      open: `<path d="M12 3v18"/><path d="M5 7c2-1.5 5-1.5 7 0 2-1.5 5-1.5 7 0v12c-2-1.5-5-1.5-7 0-2-1.5-5-1.5-7 0z"/>`,
      clock: `<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 3"/>`,
      building: `<path d="M3 21h18"/><path d="M5 21V8l7-5 7 5v13"/><path d="M10 21v-5h4v5"/>`,
      users: `<circle cx="9" cy="8" r="3.5"/><path d="M3 20c0-3.3 2.7-5.5 6-5.5s6 2.2 6 5.5"/><path d="M16 5.5a3.5 3.5 0 0 1 0 6M18.5 14.8c1.6.8 2.5 2.4 2.5 5.2"/>`,
      heart: `<path d="M12 21s-7-4.6-9.3-9A5.4 5.4 0 0 1 12 6.5 5.4 5.4 0 0 1 21.3 12C19 16.4 12 21 12 21z"/>`,
    };
    const secHead = (title, sub) => `<div class="tpl4-sec-head"><h2>${title}</h2>${sub ? `<p>${sub}</p>` : ""}</div>`;
    const principal = d.teachers.find((t) =>
      /মুহতামিম|প্রধান|অধ্যক্ষ|head/i.test(String(t.designation || ""))) || null;
    const principalMsg = cleanText(s.principal_message || "");
    const principalName = cleanText(s.principal_name || "") || (principal && principal.name) || "";
    const principalDesig = cleanText(s.principal_designation || "") ||
      (principal && principal.designation) || "মুহতামিম";
    const principalPhoto = s.principal_photo_data ||
      (principal && principal.photo_data) || "";
    const phone = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
    const email = s.email && !/^demo@/i.test(s.email) ? s.email : "";
    // আসল ছবি শুধু: সাজান পেজের হিরো ছবি + গ্যালারির ছবি (নমুনা ছবি নয়)
    const realPhotos = galleryItems();
    const heroPhoto = s.hero_photo_data
      ? { src: s.hero_photo_data, caption: "" } : (realPhotos[0] || null);
    const depList = (s.departments || "").split("\n").map((x) => x.trim()).filter(Boolean);
    const stats = [
      [depList.length, "বিভাগ"],
      [d.classes.length, "জামাত"],
      [d.teachers.length, "অভিজ্ঞ শিক্ষক"],
    ].filter(([n]) => n > 0);
    const depMeta = {
      "নূরানী": "বয়স ৪–৭ বছর", "নাজেরা": "বয়স ৭–১০ বছর",
      "হিফজ": "বয়স ৮–১৪ বছর", "কিতাব": "মিজান — দাওরায়ে হাদীস",
      "বালিকা": "আলাদা ভবন", "এতিম": "বিনা খরচে",
    };
    const depDesc4 = {
      "নূরানী": "কায়দা, আমপারা ও প্রাথমিক বাংলা-গণিত-ইংরেজি।",
      "নাজেরা": "সহীহ-শুদ্ধভাবে কুরআন তিলাওয়াত ও মাসআলা শিক্ষা।",
      "হিফজ": "অভিজ্ঞ হাফেজ শিক্ষকের তত্ত্বাবধানে পূর্ণ কুরআন মুখস্থ।",
      "কিতাব": "আরবি সাহিত্য, ফিকহ, হাদীস ও তাফসীরের উচ্চতর পাঠ।",
      "বালিকা": "মহিলা শিক্ষিকাদের তত্ত্বাবধানে বালিকাদের জন্য পৃথক ব্যবস্থা।",
      "এতিম": "এতিম ও অসহায় শিক্ষার্থীদের থাকা-খাওয়া ও পড়াশোনা ফ্রি।",
    };
    const depKey = (x) => Object.keys(depDesc4).find((k) => x.includes(k));
    const depIcon = (x) => /নাজেরা/.test(x) ? P.open
      : /হিফজ/.test(x) ? P.clock
      : /কিতাব/.test(x) ? P.building
      : /বালিকা|মহিলা/.test(x) ? P.users
      : /এতিম/.test(x) ? P.heart : P.book;
    const noticeRow = (n) => {
      const dt = new Date(n.notice_date || n.created_at || Date.now());
      return `<div class="tpl4-notice-item">
        <div class="tpl4-date-box"><b>${bnDigits(String(dt.getDate()).padStart(2, "0"))}</b><span>${esc(MONTH_BN[dt.getMonth()] || "")}</span></div>
        <div><h4>${esc(n.title)}</h4>
        ${n.body ? `<p>${esc(cleanText(n.body)).slice(0, 130)}</p>` : ""}</div></div>`;
    };
    const showNotices = secOn("notices") && moduleOn("notices") && d.notices.length;
    const showPrincipal = secOn("principal") && principalName && principalMsg;
    const aboutText = cleanText(s.about || "");
    const showAbout = secOn("about");
    const feats = [
      ["নিয়মিত মূল্যায়ন", "মাসিক পরীক্ষা ও অভিভাবককে ফলাফল জানানো হয়।"],
      ["আবাসিক ব্যবস্থা", "দূরের শিক্ষার্থীদের জন্য থাকা-খাওয়ার সুব্যবস্থা।"],
      ["লাইব্রেরি", "কিতাব ও সাধারণ বইয়ের সমৃদ্ধ সংগ্রহ।"],
      ["নিরাপদ পরিবেশ", "সার্বক্ষণিক তত্ত্বাবধানে শৃঙ্খলাপূর্ণ ক্যাম্পাস।"],
    ];
    const splitPhoto = showPrincipal ? principalPhoto
      : ((realPhotos[1] || realPhotos[0] || {}).src || "");
    const paras = (txt) => txt.split(/\n+/).map((x) => x.trim()).filter(Boolean)
      .map((x) => `<p>${esc(x)}</p>`).join("");
    const contactRows = [
      s.address ? ["ঠিকানা", esc(cleanText(s.address))] : null,
      phone ? ["ফোন", `<a class="tpl4-kal" href="tel:${esc(phone)}">${esc(bnDigits(s.phone))}</a>`] : null,
      email ? ["ইমেইল", `<a href="mailto:${esc(email)}">${esc(email)}</a>`] : null,
      ["অফিস সময়", esc(s.office_hours || "শনিবার — বৃহস্পতিবার, সকাল ৯টা — বিকেল ৪টা")],
      s.facebook_url ? ["Facebook",
        `<a href="${esc(safeUrl(s.facebook_url))}" target="_blank" rel="noopener">Facebook পেজ</a>`] : null,
      s.youtube_url ? ["YouTube",
        `<a href="${esc(safeUrl(s.youtube_url))}" target="_blank" rel="noopener">YouTube চ্যানেল</a>`] : null,
      s.map_url ? ["মানচিত্র",
        `<a href="${esc(safeUrl(s.map_url))}" target="_blank" rel="noopener">মানচিত্রে দেখুন</a>`] : null,
    ].filter(Boolean);
    const showContact = secOn("contact") &&
      (s.address || phone || email || s.facebook_url || s.youtube_url || s.map_url);
    shell(`
      ${tplAlerts()}
      <section class="tpl4-hero">
        ${heroPhoto ? `<img class="tpl4-hero-img" src="${esc(safeImgUrl(heroPhoto.src))}" alt="${esc(heroPhoto.caption || s.name || "")}"${lazyPhotoAttrs(heroPhoto)}>` : ""}
        <div class="wrap">
          <div class="tpl4-hero-grid${showNotices ? "" : " tpl4-grid1"}">
            <div>
              <h1>${esc(heroTitle("দ্বীনি শিক্ষার পাশাপাশি আধুনিক শিক্ষায় এগিয়ে"))}</h1>
              <p class="tpl4-lead">${esc(heroText("নূরানী থেকে কিতাব বিভাগ পর্যন্ত সুশৃঙ্খল পরিবেশে পাঠদান করা হয়। অভিজ্ঞ শিক্ষকমণ্ডলী ও নিয়মিত মূল্যায়নের মাধ্যমে প্রতিটি শিক্ষার্থীর যত্ন নেওয়া হয়।").slice(0, 220))}</p>
              <div class="tpl4-hero-btns">
                <a class="tpl4-btn tpl4-btn-gold" href="#/admission">ভর্তি আবেদন করুন</a>
                <a class="tpl4-btn" href="#/about">আমাদের সম্পর্কে</a>
              </div>
              ${stats.length ? `<div class="tpl4-stats">${stats.map(([n, l]) =>
                `<div><b>${bnDigits(n)}</b><span>${l}</span></div>`).join("")}</div>` : ""}
            </div>
            ${showNotices ? `<div class="tpl4-notice-box">
              <h3>নোটিশ বোর্ড</h3>
              ${d.notices.slice(0, 4).map(noticeRow).join("")}
            </div>` : ""}
          </div>
        </div>
      </section>

      ${secOn("departments") && depList.length ? `<section class="tpl4-sec"><div class="wrap">
        ${secHead("বিভাগসমূহ", "বয়স ও যোগ্যতা অনুযায়ী বিভাগ বেছে নিন")}
        <div class="tpl4-dept-grid">${depList.map((x) => {
          const own = d.ownClasses(x), k = depKey(x);
          const meta = own.length
            ? own.map((c) => esc(c.name) + (c.section ? " (" + esc(c.section) + ")" : "")).join(", ")
            : esc(k ? depMeta[k] : "");
          return `<div class="tpl4-dept-card">${ic(depIcon(x))}
            <h3>${esc(x)}</h3>
            ${meta ? `<div class="tpl4-dept-meta">${meta}</div>` : ""}
            <p>${esc(k ? depDesc4[k] : d.depText(x))}</p></div>`; }).join("")}
        </div>
      </div></section>` : ""}

      ${(showPrincipal || showAbout) ? `<section class="tpl4-sec tpl4-band"><div class="wrap">
        ${(showPrincipal || aboutText) ? `<div class="tpl4-split${splitPhoto ? "" : " tpl4-grid1"}">
          ${splitPhoto ? `<img src="${esc(safeImgUrl(splitPhoto))}" alt="${esc(showPrincipal ? principalName : (s.name || ""))}" loading="lazy">` : ""}
          <div>
            ${showPrincipal ? `<h2>প্রিন্সিপালের বার্তা</h2>
            ${paras(principalMsg)}
            <div class="tpl4-sign">${esc(principalName)}<br><span>${esc(principalDesig)}</span></div>`
            : `<h2>আমাদের সম্পর্কে</h2>${paras(aboutText)}`}
          </div>
        </div>` : ""}
        ${showAbout ? `${(showPrincipal || aboutText) ? `<div class="tpl4-feat-gap"></div>` : ""}
        <div class="tpl4-feat-grid">${feats.map(([h, tx]) => `
          <div class="tpl4-feat"><h3>${h}</h3><p>${tx}</p></div>`).join("")}
        </div>` : ""}
      </div></section>` : ""}

      ${secOn("teachers") && d.teachers.length ? `<section class="tpl4-sec"><div class="wrap">
        ${secHead("শিক্ষকবৃন্দ", "অভিজ্ঞ ও যত্নশীল শিক্ষকমণ্ডলী")}
        <div class="tpl4-teacher-row">${d.teachers.slice(0, 8).map((t) => `
          <div class="tpl4-teacher">${teacherAva(t, "tpl4-tava")}
            <h3>${esc(t.name)}</h3>
            ${t.designation ? `<div class="tpl4-trole">${esc(t.designation)}</div>` : ""}
          </div>`).join("")}
        </div>
      </div></section>` : ""}

      ${secOn("gallery") && moduleOn("gallery") && realPhotos.length ? `<section class="tpl4-sec tpl4-band"><div class="wrap">
        ${secHead("গ্যালারি", "মাদ্রাসার কিছু মুহূর্ত")}
        <div class="tpl4-gal-grid">${realPhotos.slice(0, 6).map((ph) => `
          <img src="${esc(safeImgUrl(ph.src))}" alt="${esc(ph.caption || "")}" loading="lazy"${lazyPhotoAttrs(ph)}>`).join("")}
        </div>
      </div></section>` : ""}

      ${secOn("donation") ? `<section class="tpl4-sec"><div class="wrap">
        ${secHead("দান করুন", "আপনার যাকাত ও সদকা এতিম ও অসহায় শিক্ষার্থীদের পড়াশোনায় ব্যয় হয়")}
        <div class="tpl4-donate">
          <div>
            <div class="tpl4-donate-opt">
              <button type="button" class="sel" data-fund="যাকাত">যাকাত</button>
              <button type="button" data-fund="সদকা / লিল্লাহ">সদকা / লিল্লাহ</button>
            </div>
            <p class="tpl4-donate-note">যাকাতের অর্থ আলাদা হিসাবে রাখা হয় এবং শুধু যাকাতের হকদার শিক্ষার্থীদের জন্য ব্যয় করা হয়। দান পাঠানোর পর রসিদের জন্য অফিসে ফোন করুন।</p>
          </div>
          <div class="tpl4-bkash-box">
            <div class="tpl4-bkash-lbl"><span id="tpl4-donate-kind">যাকাত</span> — বিকাশ (পার্সোনাল)</div>
            ${s.bkash_number ? `<div class="tpl4-bkash-num">${esc(bnDigits(s.bkash_number))}</div>
            <button type="button" id="tpl4-copy">নম্বর কপি করুন</button>`
            : `<p class="tpl4-bkash-none">দান পাঠানোর নম্বর জানতে <a href="#/contact">যোগাযোগ করুন</a>।</p>`}
          </div>
        </div>
      </div></section>` : ""}

      ${showContact ? `<section class="tpl4-sec tpl4-band"><div class="wrap">
        ${secHead("যোগাযোগ", "যেকোনো তথ্যের জন্য যোগাযোগ করুন")}
        <div class="tpl4-contact-grid${phone ? "" : " tpl4-grid1"}">
          <div class="tpl4-contact-info">
            ${contactRows.map(([label, val]) => `<div><b>${label}</b><span>${val}</span></div>`).join("")}
          </div>
          ${phone ? `<form class="tpl4-form" id="tpl4-contact-form">
            <div class="tpl4-frow">
              <div><label for="tpl4-c-name">আপনার নাম</label>
                <input id="tpl4-c-name" name="name" required placeholder="নাম লিখুন" autocomplete="name"></div>
              <div><label for="tpl4-c-phone">মোবাইল নম্বর</label>
                <input id="tpl4-c-phone" name="phone" required inputmode="tel" placeholder="01XXXXXXXXX" autocomplete="tel"></div>
            </div>
            <label for="tpl4-c-msg">বার্তা</label>
            <textarea id="tpl4-c-msg" name="message" required placeholder="আপনার বার্তা লিখুন"></textarea>
            <button class="tpl4-btn tpl4-btn-navy" type="submit">বার্তা পাঠান</button>
            <div class="tpl4-form-msg" id="tpl4-contact-msg" role="status"></div>
          </form>` : ""}
        </div>
      </div></section>` : ""}`, publicNav("#/"));
    // দান: তহবিল বাছাই + নম্বর কপি (প্রিভিউর মতো)
    document.querySelectorAll(".tpl4-donate-opt button").forEach((b) => b.onclick = () => {
      document.querySelectorAll(".tpl4-donate-opt button").forEach((x) => x.classList.remove("sel"));
      b.classList.add("sel");
      const kind = document.getElementById("tpl4-donate-kind");
      if (kind) kind.textContent = b.dataset.fund;
    });
    const copyBtn = document.getElementById("tpl4-copy");
    if (copyBtn) copyBtn.onclick = async () => {
      try { await navigator.clipboard.writeText(String(s.bkash_number || "").replace(/[^0-9+]/g, ""));
        copyBtn.textContent = "কপি হয়েছে"; }
      catch (_) { copyBtn.textContent = bnDigits(s.bkash_number || ""); }
      setTimeout(() => copyBtn.textContent = "নম্বর কপি করুন", 1800);
    };
    // যোগাযোগ ফর্ম: WhatsApp-এ আসল বার্তা (নকল সাফল্য নয়, আগের টেমপ্লেটগুলোর মতো)
    const cform = document.getElementById("tpl4-contact-form");
    if (cform) cform.onsubmit = (e) => {
      e.preventDefault();
      const f = new FormData(cform);
      const msg = document.getElementById("tpl4-contact-msg");
      if (!/^01[0-9]{9}$/.test(String(f.get("phone") || "").replace(/[\s-]/g, ""))) {
        msg.textContent = "সঠিক ১১ সংখ্যার মোবাইল নম্বর দিন (01 দিয়ে শুরু)।";
        msg.classList.add("show"); return;
      }
      const wa = phone.startsWith("+") ? phone.slice(1)
        : phone.startsWith("0") ? "880" + phone.slice(1) : phone;
      const text = `আসসালামু আলাইকুম। আমি ${f.get("name")} (মোবাইল: ${f.get("phone")})।\n${f.get("message")}`;
      msg.textContent = "WhatsApp খুলছে — সেখানে পাঠান বাটন চাপলেই বার্তা পৌঁছে যাবে।";
      msg.classList.add("show");
      window.open("https://wa.me/" + wa + "?text=" + encodeURIComponent(text), "_blank", "noopener");
    };
  }
  // ---------- টেমপ্লেট ৫: রহমানিয়া ধাঁচ ----------
  // জামিয়া রহমানিয়া প্রিভিউর হুবহু কাঠামো/ক্রম/রঙ (same to same);
  // শুধু আসল ডেটা বসে, যে অংশের ডেটা নেই সেটা দেখানো হয় না।
  function pageHomeTpl5() {
    const d = tplHomeData(), s = d.s;
    const ic = (path) => `<svg class="tpl5-ic" viewBox="0 0 24 24" aria-hidden="true">${path}</svg>`;
    const secHead = (title, sub) => `<div class="tpl5-sec-h"><h2>${title}</h2>${sub ? `<p>${sub}</p>` : ""}</div>`;
    const noticeRow = (n) => {
      const dt = new Date(n.notice_date || n.created_at || Date.now());
      return `<div class="tpl5-notice">
        <div class="tpl5-ndate"><b>${bnDigits(String(dt.getDate()).padStart(2, "0"))}</b><span>${esc(MONTH_BN[dt.getMonth()] || "")}</span></div>
        <div><h3>${esc(n.title)}</h3>
        ${n.body ? `<p>${esc(cleanText(n.body)).slice(0, 150)}</p>` : ""}</div>
        <a class="tpl5-pdf" href="#/notices">বিস্তারিত</a></div>`;
    };
    const principal = d.teachers.find((t) =>
      /মুহতামিম|প্রধান|অধ্যক্ষ|head/i.test(String(t.designation || ""))) || null;
    const principalMsg = cleanText(s.principal_message || "");
    const principalName = cleanText(s.principal_name || "") || (principal && principal.name) || "";
    const principalDesig = cleanText(s.principal_designation || "") ||
      (principal && principal.designation) || "মুহতামিম";
    const principalPhoto = s.principal_photo_data ||
      (principal && principal.photo_data) || "";
    const phone = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
    const email = s.email && !/^demo@/i.test(s.email) ? s.email : "";
    const feats = [
      [`<path d="M12 6c-2-1.5-4.5-2-8-2v14c3.5 0 6 .5 8 2 2-1.5 4.5-2 8-2V4c-3.5 0-6 .5-8 2z"/><path d="M12 6v14"/>`,
        "দ্বীনি শিক্ষা", "নূরানী, নাজেরা, হিফজ ও কিতাব বিভাগে অভিজ্ঞ ওস্তাদদের তত্ত্বাবধান।"],
      [`<path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20V4H6.5A2.5 2.5 0 0 0 4 6.5z"/><path d="M4 19.5A2.5 2.5 0 0 0 6.5 22H20v-5"/>`,
        "আধুনিক বিষয়", "বাংলা, ইংরেজি, গণিত ও কম্পিউটার শিক্ষা প্রতিটি জামাতে।"],
      [`<path d="M3 21h18M5 21V8l7-5 7 5v13"/><path d="M9 21v-6h6v6"/>`,
        "আবাসিক ব্যবস্থা", "ছাত্রদের জন্য নিরাপদ আবাসন, মানসম্মত খাবার ও নিয়মিত তদারকি।"],
    ];
    shell(`
      ${tplAlerts()}
      <div class="tpl5-wrap">
      <div class="tpl5-hero">
        <div class="tpl5-hero-grid">
          <div>
            <p class="tpl5-bis">বিসমিল্লাহির রাহমানির রাহিম</p>
            <h1>${esc(heroTitle("কুরআনের আলোয় গড়ি সুন্দর জীবন"))}</h1>
            <p>${esc(heroText("নূরানী থেকে দাওরায়ে হাদীস পর্যন্ত দ্বীনি শিক্ষার পাশাপাশি বাংলা, ইংরেজি ও গণিতের যত্নশীল পাঠদান। আবাসিক ও অনাবাসিক দুই ব্যবস্থাই আছে।").slice(0, 220))}</p>
            <div class="tpl5-hero-btns">
              <a class="tpl5-btn tpl5-btn-solid" href="#/admission">ভর্তি আবেদন করুন</a>
              <a class="tpl5-btn" href="#/about">আমাদের সম্পর্কে</a>
            </div>
          </div>
          <div class="tpl5-hero-img"><img src="${esc(safeImgUrl(d.photos[0].src))}" alt="${esc(d.photos[0].caption || s.name || "")}"></div>
        </div>
        ${d.stats.length ? `<div class="tpl5-stats">${d.stats.map(([n, l]) =>
          `<div class="tpl5-stat"><b>${bnDigits(n)}</b><span>${l}</span></div>`).join("")}</div>` : ""}
      </div>

      ${secOn("notices") && moduleOn("notices") && d.notices.length ? `<section class="tpl5-sec">
        ${secHead("নোটিশ বোর্ড")}
        ${d.notices.slice(0, 4).map(noticeRow).join("")}
      </section>` : ""}

      ${secOn("principal") && principalName && principalMsg ? `<section class="tpl5-sec">
        ${secHead("মুহতামিমের বার্তা")}
        <div class="tpl5-principal">
          ${principalPhoto
            ? `<img src="${esc(safeImgUrl(principalPhoto))}" alt="${esc(principalName)}" loading="lazy">`
            : `<div class="tpl5-principal-ava" aria-hidden="true">${esc(principalName.trim().charAt(0))}</div>`}
          <div>
            <blockquote>${esc(principalMsg)}</blockquote>
            <div class="tpl5-who"><b>${esc(principalName)}</b>
            <span>${esc(principalDesig)}${s.name ? ", " + esc(s.name) : ""}</span></div>
          </div>
        </div>
      </section>` : ""}

      ${secOn("teachers") && d.teachers.length ? `<section class="tpl5-sec">
        ${secHead("শিক্ষকবৃন্দ")}
        <div class="tpl5-teachers">${d.teachers.slice(0, 8).map((t) => `
          <div class="tpl5-teacher">${teacherAva(t, "tpl5-ava")}
          <div><h3>${esc(t.name)}</h3>${t.designation ? `<p>${esc(t.designation)}</p>` : ""}</div></div>`).join("")}
        </div>
      </section>` : ""}

      ${secOn("about") ? `<section class="tpl5-sec">
        ${secHead("আমাদের সম্পর্কে", s.about ? esc(cleanText(s.about)).slice(0, 160) : "")}
        <div class="tpl5-feats">${feats.map(([path, h, tx]) => `
          <div class="tpl5-feat">${ic(path)}<h3>${h}</h3><p>${tx}</p></div>`).join("")}
        </div>
      </section>` : ""}

      ${secOn("departments") ? `<section class="tpl5-sec">
        ${secHead("বিভাগ ও জামাত")}
        <div class="tpl5-divs">${d.depList.map((x) => {
          const own = d.ownClasses(x);
          return `<div class="tpl5-div"><h3>${esc(x)}</h3>
            <span class="tpl5-age">${own.length ? own.map((c) =>
              esc(c.name) + (c.section ? " (" + esc(c.section) + ")" : "")).join(", ") : ""}</span>
            <p>${esc(d.depText(x))}</p></div>`; }).join("")}
        </div>
      </section>` : ""}

      ${secOn("gallery") && moduleOn("gallery") && d.photos.length > 1 ? `<section class="tpl5-sec">
        ${secHead("ছবির গ্যালারি")}
        <div class="tpl5-gal">${d.photos.map((ph) => `
          <figure><img src="${esc(safeImgUrl(ph.src))}" alt="${esc(ph.caption || "")}" loading="lazy"${lazyPhotoAttrs(ph)}>
          ${ph.caption ? `<figcaption>${esc(ph.caption)}</figcaption>` : ""}</figure>`).join("")}
        </div>
      </section>` : ""}

      ${secOn("donation") ? `<section class="tpl5-sec">
        ${secHead("দান করুন", "আপনার যাকাত ও সদকা গরিব ছাত্রদের পড়াশোনায় ব্যয় হয়।")}
        <div class="tpl5-donate">
          <button type="button" class="tpl5-dopt sel" data-fund="যাকাত"><h3>যাকাত</h3>
            <p>যাকাতের অর্থ আলাদা হিসাবে রেখে শুধু হকদার ছাত্রদের দেওয়া হয়।</p></button>
          <button type="button" class="tpl5-dopt" data-fund="সদকা / লিল্লাহ"><h3>সদকা / লিল্লাহ</h3>
            <p>মাদ্রাসার উন্নয়ন, খাবার ও সাধারণ খাতে ব্যয় হয়।</p></button>
          <div class="tpl5-bkash">
            <span id="tpl5-fund-name">যাকাতের জন্য বিকাশ (পার্সোনাল)</span>
            ${s.bkash_number ? `<span class="tpl5-num">${esc(bnDigits(s.bkash_number))}</span>
            <button type="button" class="tpl5-btn tpl5-copy" id="tpl5-copy">নম্বর কপি করুন</button>
            <p>টাকা পাঠিয়ে অফিসে ফোন করে রসিদ সংগ্রহ করুন।</p>`
            : `<p>দান পাঠানোর নম্বর জানতে <a href="#/contact">যোগাযোগ করুন</a>।</p>`}
          </div>
        </div>
      </section>` : ""}

      ${secOn("contact") && (s.address || phone || email) ? `<section class="tpl5-sec">
        ${secHead("যোগাযোগ")}
        <div class="tpl5-contact">
          <div class="tpl5-cinfo">
            ${s.address ? `<p>${ic(`<path d="M12 21s-7-5.5-7-11a7 7 0 0 1 14 0c0 5.5-7 11-7 11z"/><circle cx="12" cy="10" r="3"/>`)}<span><b>ঠিকানা</b><br>${esc(cleanText(s.address))}</span></p>` : ""}
            ${phone ? `<p>${ic(`<path d="M22 16.9v3a2 2 0 0 1-2.2 2A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.13.96.36 1.9.7 2.8a2 2 0 0 1-.45 2.1L8.1 9.9a16 16 0 0 0 6 6l1.3-1.25a2 2 0 0 1 2.1-.45c.9.34 1.84.57 2.8.7A2 2 0 0 1 22 16.9z"/>`)}<span><b>ফোন</b><br><a href="tel:${esc(phone)}">${esc(s.phone)}</a></span></p>` : ""}
            ${email ? `<p>${ic(`<rect x="2" y="4" width="20" height="16" rx="2"/><path d="m22 7-10 6L2 7"/>`)}<span><b>ইমেইল</b><br><a href="mailto:${esc(email)}">${esc(email)}</a></span></p>` : ""}
            <p>${ic(`<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>`)}<span><b>অফিস সময়</b><br>${esc(s.office_hours || "শনি–বৃহস্পতি, সকাল ৯টা – বিকাল ৪টা")}</span></p>
          </div>
          ${phone ? `<form class="tpl5-form" id="tpl5-contact-form">
            <div class="tpl5-frow">
              <label>আপনার নাম<input required name="name" placeholder="নাম লিখুন" autocomplete="name"></label>
              <label>মোবাইল নম্বর<input required name="phone" inputmode="numeric" placeholder="01XXXXXXXXX" autocomplete="tel"></label>
            </div>
            <label>বার্তা<textarea required name="message" rows="4" placeholder="আপনার বার্তা লিখুন"></textarea></label>
            <div class="tpl5-msg" id="tpl5-contact-msg"></div>
            <button class="tpl5-btn tpl5-btn-olive" type="submit">বার্তা পাঠান</button>
          </form>` : ""}
        </div>
      </section>` : ""}
      </div>`, publicNav("#/"));
    // দান: তহবিল বাছাই + নম্বর কপি (প্রিভিউর মতো)
    document.querySelectorAll(".tpl5-dopt").forEach((b) => b.onclick = () => {
      document.querySelectorAll(".tpl5-dopt").forEach((x) => x.classList.remove("sel"));
      b.classList.add("sel");
      const fn = document.getElementById("tpl5-fund-name");
      if (fn) fn.textContent = b.dataset.fund + "-এর জন্য বিকাশ (পার্সোনাল)";
    });
    const copyBtn = document.getElementById("tpl5-copy");
    if (copyBtn) copyBtn.onclick = async () => {
      try { await navigator.clipboard.writeText(String(s.bkash_number || "").replace(/[^0-9+]/g, ""));
        copyBtn.textContent = "কপি হয়েছে"; }
      catch (_) { copyBtn.textContent = bnDigits(s.bkash_number || ""); }
      setTimeout(() => copyBtn.textContent = "নম্বর কপি করুন", 2200);
    };
    const cform = document.getElementById("tpl5-contact-form");
    if (cform) cform.onsubmit = (e) => {
      e.preventDefault();
      const f = new FormData(cform);
      const msg = document.getElementById("tpl5-contact-msg");
      if (!/^01[0-9]{9}$/.test(String(f.get("phone") || "").replace(/[\s-]/g, ""))) {
        msg.textContent = "সঠিক ১১ সংখ্যার মোবাইল নম্বর দিন।"; msg.classList.add("show"); return;
      }
      const wa = phone.startsWith("+") ? phone.slice(1)
        : phone.startsWith("0") ? "880" + phone.slice(1) : phone;
      const text = `আসসালামু আলাইকুম। আমি ${f.get("name")} (মোবাইল: ${f.get("phone")})।\n${f.get("message")}`;
      msg.textContent = "WhatsApp খুলছে — সেখানে পাঠান বাটন চাপলেই বার্তা পৌঁছে যাবে।";
      msg.classList.add("show");
      window.open("https://wa.me/" + wa + "?text=" + encodeURIComponent(text), "_blank", "noopener");
    };
  }
  // ---------- স্কুল টেমপ্লেট ২–৫: হোমপেজ ----------
  // সাজ স্কুল প্রিভিউগুলোর মতো, তথ্য আসল ডেটা থেকে। ছবি শুধু আসল
  // গ্যালারি থেকে (মাদ্রাসার নমুনা ছবি নয়); ছবি না থাকলে ছবি ছাড়া সাজ।
  // নমুনা নাম/সংখ্যা নেই; যে অংশের ডেটা নেই সেটা দেখানো হয় না।
  function schoolHomeData() {
    const s = settings();
    const galleryPhotos = galleryItems();
    const photos = s.hero_photo_data
      ? [{ src: s.hero_photo_data, caption: "" }]
        .concat(galleryPhotos.filter((x) => x.src !== s.hero_photo_data))
      : galleryPhotos;
    const classes = (site && site.classes) || [];
    const teachers = ((site && site.teachers) || []).filter((t) => t && t.name);
    const deps = (s.departments || "").split("\n").map((x) => x.trim()).filter(Boolean);
    const principal = teachers.find((t) =>
      /প্রধান শিক্ষক|অধ্যক্ষ|head/i.test(String(t.designation || ""))) || null;
    return {
      s, photos, classes, teachers, deps, principal,
      notices: (site && site.notices) || [],
      stats: [[classes.length, "শ্রেণি"], [teachers.length, "শিক্ষক"],
        [deps.length, "বিভাগ"]].filter(([n]) => n > 0),
      principalName: cleanText(s.principal_name || (principal && principal.name) || ""),
      principalText: cleanText(s.principal_message || ""),
      principalDesignation: cleanText(s.principal_designation || "") ||
        (principal && principal.designation) || "প্রধান শিক্ষক",
      principalPhoto: s.principal_photo_data || (principal && principal.photo_data) || "",
    };
  }
  function schAlerts() {
    return `${!API.configured() ? `<div class="wrap">${alertBox("info", "ব্যাকএন্ড এখনো সংযোগ করা হয়নি। README দেখে Supabase সেটআপ করে config.js-এ তথ্য বসান।")}</div>` : ""}
      ${site && site.active === false ? `<div class="wrap">${alertBox("error", (site && site.message_bn) || "এই প্রতিষ্ঠানের সাইট এখন বন্ধ আছে।")}</div>` : ""}`;
  }
  function schNoticeRow(n, p) {
    const dt = new Date(n.notice_date || n.created_at || Date.now());
    return `<article class="${p}-notice">
      <div class="${p}-date"><strong>${bnDigits(dt.getDate())}</strong><span>${esc(MONTH_BN[dt.getMonth()] || "")}</span></div>
      <div><h3>${esc(n.title)}</h3>
      ${n.body ? `<p>${esc(cleanText(n.body)).slice(0, 140)}</p>` : ""}
      <span class="${p}-cat">${esc(noticeCategory(n))}</span></div></article>`;
  }
  function schClasses(d, p, mode) {
    if (!d.classes.length && !d.deps.length) return "";
    const items = d.classes.length
      ? d.classes.map((c) => [c.name + (c.section ? " (" + c.section + ")" : ""),
          "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।"])
      : d.deps.map((x) => [x, "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।"]);
    const head = `<div class="${p}-sec-head"><h2>${d.classes.length ? "শ্রেণিসমূহ" : "বিভাগসমূহ"}</h2><a href="#/departments">বিস্তারিত →</a></div>`;
    if (mode === "cards") return `<section class="${p}-sec ${p}-band"><div class="wrap">${head}
      <div class="${p}-cards">${items.map(([t, x]) => `<div class="${p}-card">
        <span class="${p}-card-ic">${ICON.book}</span><h3>${esc(t)}</h3><p>${esc(x)}</p>
        <a href="#/admission">ভর্তি আবেদন →</a></div>`).join("")}</div></div></section>`;
    return `<section class="${p}-sec"><div class="wrap">${head}
      <div class="${p}-list">${items.map(([t, x]) => `<div class="${p}-row">
        <span class="${p}-row-ic">${ICON.book}</span>
        <div><h3>${esc(t)}</h3><p>${esc(x)}</p></div></div>`).join("")}</div></div></section>`;
  }
  function schTeachers(d, p, mode) {
    if (!d.teachers.length) return "";
    const head = `<div class="${p}-sec-head"><h2>শিক্ষকবৃন্দ</h2></div>`;
    if (mode === "grid") return `<section class="${p}-sec"><div class="wrap">${head}
      <div class="${p}-teachers">${d.teachers.slice(0, 8).map((t) => `
        <div class="${p}-teacher">${teacherAva(t, p + "-ava")}
        <h3>${esc(t.name)}</h3>${t.designation ? `<p>${esc(t.designation)}</p>` : ""}</div>`).join("")}</div></div></section>`;
    return `<section class="${p}-sec ${p}-band"><div class="wrap">${head}
      <div class="${p}-teachers">${d.teachers.slice(0, 8).map((t) => `
        <div class="${p}-teacher">${teacherAva(t, p + "-ava")}
        <div><h3>${esc(t.name)}</h3>${t.designation ? `<p>${esc(t.designation)}</p>` : ""}</div></div>`).join("")}</div></div></section>`;
  }
  function schGallery(d, p, mode) {
    if (!moduleOn("gallery") || d.photos.length < 2) return "";
    return `<section class="${p}-sec ${mode === "scroll" ? "" : p + "-band"}"><div class="wrap">
      <div class="${p}-sec-head"><h2>ছবির গ্যালারি</h2><a href="#/gallery">সব ছবি →</a></div>
      <div class="${p}-gallery">${d.photos.slice(0, mode === "scroll" ? 8 : 4).map((ph) => `
        <figure><img src="${esc(safeImgUrl(ph.src))}" alt="${esc(ph.caption || "")}" loading="lazy"${lazyPhotoAttrs(ph)}>
        ${ph.caption ? `<figcaption>${esc(ph.caption)}</figcaption>` : ""}</figure>`).join("")}</div>
    </div></section>`;
  }
  function schPrincipal(d, p) {
    if (!d.principalName && !d.principalText) return "";
    return `<section class="${p}-sec"><div class="wrap ${p}-principal">
      ${d.principalPhoto
        ? `<img class="${p}-ava ${p}-ava-lg teacher-photo" src="${esc(safeImgUrl(d.principalPhoto))}" alt="" loading="lazy">`
        : `<span class="${p}-ava ${p}-ava-lg" aria-hidden="true">${esc((d.principalName || "প").charAt(0))}</span>`}
      <div><div class="${p}-sec-head"><h2>প্রধান শিক্ষকের বাণী</h2></div>
      ${d.principalText ? `<p>${esc(d.principalText)}</p>` : ""}
      ${d.principalName ? `<h3>${esc(d.principalName)}</h3><p class="${p}-muted">${esc(d.principalDesignation)}</p>` : ""}
      </div></div></section>`;
  }
  function schCta(d, p) {
    return `<section class="${p}-cta"><div class="wrap ${p}-cta-in">
      <div><h2>ভর্তি চলছে</h2>
      <p>${esc(cleanText(d.s.admission_info) || "অনলাইনে ভর্তি আবেদন করুন, অফিস থেকে যোগাযোগ করা হবে।").slice(0, 160)}</p></div>
      <span class="${p}-btns"><a class="btn ${p}-btn-accent" href="#/admission">ভর্তি আবেদন করুন</a>
      <a class="btn ${p}-btn-ghost" href="#/guardian-login">অ্যাকাউন্টে লগইন</a></span>
    </div></section>${tplContactRows(d.s, p)}`;
  }
  function schHeroBtns(p) {
    return `<div class="${p}-btns">
      <a class="btn ${p}-btn-accent" href="#/admission">ভর্তি আবেদন করুন</a>
      <a class="btn ${p}-btn-ghost" href="#/guardian-login">অ্যাকাউন্টে লগইন</a></div>`;
  }
  // টেমপ্লেট ২: নবজীবন ধাঁচ — প্রিভিউর হুবহু সাজ ও অংশের ক্রম:
  // পুরো প্রস্থের হিরো ছবি, নেভি পরিসংখ্যান বার, এক-কলাম নোটিশ
  // তালিকা, ধূসর ব্যান্ডে শ্রেণি কার্ড, প্রধান শিক্ষকের বাণী (ছবিসহ),
  // ধূসর ব্যান্ডে শিক্ষক কার্ড, গ্যালারি, ভর্তি + অভিভাবক লগইন ফর্ম,
  // যোগাযোগ তথ্য + বার্তা ফর্ম। সব তথ্য আসল ডেটা থেকে; খালি অংশ
  // দেখানো হয় না; সাজান পেজের site_sections সুইচ secOn() দিয়ে
  // এখানেই মানা হয়। স্কুলের লেবেলই শুধু (শ্রেণি/প্রধান শিক্ষক)।
  function pageHomeSchool2() {
    const d = schoolHomeData(), s = d.s;
    const phone = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
    const email = s.email && !/^demo@/i.test(s.email) ? s.email : "";
    const galleryPhotos = galleryItems();
    const heroPhoto = d.photos.length ? d.photos[0] : null;
    const secHead = (title, sub) => `<div class="sch2x-sec-head"><h2>${title}</h2>${sub ? `<p>${sub}</p>` : ""}</div>`;
    const bookIcon = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20V4H6.5A2.5 2.5 0 0 0 4 6.5v13Z"/><path d="M4 19.5A2.5 2.5 0 0 0 6.5 22H20v-5"/></svg>`;
    // পরিসংখ্যান: শুধু আসল সংখ্যা; যে ঘর ডেটায় নেই সেটা বসে না
    const stuCount = Number(s.student_count || s.total_students || s.students_count || 0);
    const passRate = s.pass_rate || s.ssc_pass_rate || "";
    const estYear = Number(s.established_year || s.founded_year || 0);
    const stats = [
      stuCount > 0 ? [bnDigits(stuCount.toLocaleString("en-US")), "শিক্ষার্থী"] : null,
      d.teachers.length ? [bnDigits(d.teachers.length), "শিক্ষক"] : null,
      passRate ? [bnDigits(String(passRate).replace(/%$/, "")) + "%", "এসএসসি পাসের হার"] : null,
      estYear > 1900 && estYear <= new Date().getFullYear()
        ? [bnDigits(new Date().getFullYear() - estYear) + " বছর", "সেবার অভিজ্ঞতা"] : null,
      d.classes.length ? [bnDigits(d.classes.length), "শ্রেণি"] : null,
      d.deps.length ? [bnDigits(d.deps.length), "বিভাগ"] : null,
    ].filter(Boolean).slice(0, 4);
    const noticeTag = (n) => {
      if (n.category || n.category_name) return n.category || n.category_name;
      const t = String(n.title || "") + " " + String(n.body || "");
      const rules = [[/ভর্তি/, "ভর্তি"], [/ফলাফল/, "ফলাফল"],
        [/পরীক্ষা/, "পরীক্ষা"], [/ছুটি|বন্ধ/, "ছুটি"],
        [/ক্রীড়া|খেলা|অনুষ্ঠান|প্রতিযোগিতা/, "অনুষ্ঠান"],
        [/ফি|বেতন/, "ফি"], [/রুটিন|ক্লাস|পাঠ/, "পাঠ"],
        [/সভা|মিটিং|অভিভাবক/, "সভা"]];
      const hit = rules.find(([re]) => re.test(t));
      return hit ? hit[1] : "সাধারণ";
    };
    const noticeRow = (n) => {
      const dt = new Date(n.notice_date || n.created_at || Date.now());
      return `<a class="sch2x-notice" href="#/notices">
        <span class="sch2x-notice-date"><b>${bnDigits(String(dt.getDate()).padStart(2, "0"))}</b><span>${esc(MONTH_BN[dt.getMonth()] || "")}</span></span>
        <span><h3>${esc(n.title)}</h3>
        ${n.body ? `<p>${esc(cleanText(n.body)).slice(0, 140)}</p>` : ""}</span>
        <span class="sch2x-tag">${esc(noticeTag(n))}</span></a>`;
    };
    // শ্রেণি কার্ড: একই শ্রেণির শাখাগুলো এক কার্ডে
    const classGroups = [];
    d.classes.forEach((c) => {
      let g = classGroups.find((x) => x.name === c.name);
      if (!g) { g = { name: c.name, sections: [] }; classGroups.push(g); }
      if (c.section) g.sections.push(c.section);
    });
    const classCards = classGroups.length
      ? classGroups.map((g) => [g.name,
          "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে যত্নসহকারে পাঠদান করা হয়।",
          g.sections.length
            ? `<span>শাখা <b>${g.sections.length > 1
                ? bnDigits(g.sections.length) + "টি" : esc(g.sections[0])}</b></span>` : ""])
      : d.deps.map((x) => [x,
          "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে যত্নসহকারে পাঠদান করা হয়।", ""]);
    const showClasses = secOn("departments") && classCards.length;
    const showNotices = secOn("notices") && moduleOn("notices") && d.notices.length;
    const showPrincipal = secOn("principal") && d.principalName && d.principalText;
    const principalParas = String(d.principalText || "").split(/\n+/)
      .map((x) => x.trim()).filter(Boolean);
    const teacherCard = (t) => {
      const qual = cleanText(t.qualification || t.education || "");
      const initial = String(t.name || "").trim().replace(/^মোঃ\s*/, "").charAt(0);
      return `<div class="sch2x-teacher">
        ${t.photo_data
          ? `<img class="sch2x-avatar teacher-photo" src="${esc(safeImgUrl(t.photo_data))}" alt="" loading="lazy">`
          : teacherLazyAttrs(t)
          ? `<img class="sch2x-avatar teacher-photo" src="${PHOTO_PLACEHOLDER}" alt="" loading="lazy"${teacherLazyAttrs(t)}>`
          : `<div class="sch2x-avatar" aria-hidden="true">${esc(initial)}</div>`}
        <h3>${esc(t.name)}</h3>
        ${t.designation ? `<div class="sch2x-role">${esc(t.designation)}</div>` : ""}
        ${qual ? `<div class="sch2x-qual">${esc(qual)}</div>` : ""}
      </div>`;
    };
    const classOptions2 = d.classes.length
      ? d.classes.map((c) => `<option value="${esc(c.id)}">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</option>`).join("")
      : d.deps.map((x) => `<option value="${esc(x)}">${esc(x)}</option>`).join("");
    const cinfo = [
      s.address ? [`<path d="M12 21s-7-5.5-7-11a7 7 0 0 1 14 0c0 5.5-7 11-7 11Z"/><circle cx="12" cy="10" r="2.6"/>`,
        "ঠিকানা", esc(cleanText(s.address))] : null,
      phone ? [`<path d="M5 4h4l2 5-2.5 1.5a12 12 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2Z"/>`,
        "ফোন", `অফিস: <a href="tel:${esc(phone)}">${esc(s.phone)}</a><br>${esc(s.office_hours || "শনি–বৃহস্পতি, সকাল ৯টা – বিকাল ৪টা")}`] : null,
      !phone && s.office_hours ? [`<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>`,
        "অফিস সময়", esc(s.office_hours)] : null,
      email ? [`<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3 7 9 6 9-6"/>`,
        "ইমেইল", `<a href="mailto:${esc(email)}">${esc(email)}</a>`] : null,
      s.facebook_url ? [`<path d="M18 2h-3a5 5 0 0 0-5 5v3H7v4h3v8h4v-8h3l1-4h-4V7a1 1 0 0 1 1-1h3z"/>`,
        "Facebook", `<a href="${esc(safeUrl(s.facebook_url))}" target="_blank" rel="noopener">Facebook পেজ</a>`] : null,
      s.youtube_url ? [`<rect x="2" y="5" width="20" height="14" rx="4"/><path d="m10 9 5 3-5 3z"/>`,
        "YouTube", `<a href="${esc(safeUrl(s.youtube_url))}" target="_blank" rel="noopener">YouTube চ্যানেল</a>`] : null,
      s.map_url ? [`<path d="M12 21s-7-5.5-7-11a7 7 0 0 1 14 0c0 5.5-7 11-7 11Z"/><circle cx="12" cy="10" r="2.6"/>`,
        "মানচিত্র", `<a href="${esc(safeUrl(s.map_url))}" target="_blank" rel="noopener">মানচিত্রে দেখুন</a>`] : null,
    ].filter(Boolean);
    const showContact = secOn("contact") && cinfo.length;
    shell(`${schAlerts()}
      <div class="sch2x-hero${heroPhoto ? "" : " sch2x-hero-plain"}">
        ${heroPhoto ? `<img src="${esc(safeImgUrl(heroPhoto.src))}" alt="${esc(heroPhoto.caption || s.name || "")}"${lazyPhotoAttrs(heroPhoto)}>` : ""}
        <div class="sch2x-hero-shade"></div>
        <div class="sch2x-hero-text"><div class="wrap">
          <h1>${esc(heroTitle("আলোকিত মানুষ গড়ার প্রত্যয়ে এগিয়ে চলা"))}</h1>
          <p>${esc(heroText("মানসম্মত শিক্ষা, শৃঙ্খলা ও নৈতিক মূল্যবোধে শিক্ষার্থীদের গড়ে তোলাই আমাদের অঙ্গীকার।").slice(0, 220))}</p>
          <div class="sch2x-hero-btns">
            <a class="sch2x-btn sch2x-btn-white" href="#/admission">ভর্তির আবেদন করুন</a>
            <a class="sch2x-btn sch2x-btn-ghostw" href="#/departments">শ্রেণিসমূহ দেখুন</a>
          </div>
        </div></div>
      </div>

      ${stats.length ? `<div class="sch2x-stats"><div class="wrap sch2x-stats-in"
        ${stats.length !== 4 ? `style="grid-template-columns:repeat(${stats.length},1fr)"` : ""}>
        ${stats.map(([n, l]) => `<div class="sch2x-stat">
          <div class="sch2x-stat-num">${esc(n)}</div>
          <div class="sch2x-stat-label">${esc(l)}</div></div>`).join("")}
      </div></div>` : ""}

      ${showNotices ? `<section class="sch2x-sec"><div class="wrap">
        ${secHead("নোটিশ বোর্ড", "বিদ্যালয়ের সর্বশেষ ঘোষণা ও গুরুত্বপূর্ণ তারিখসমূহ")}
        <div class="sch2x-notice-list">${d.notices.slice(0, 4).map(noticeRow).join("")}</div>
      </div></section>` : ""}

      ${showClasses ? `<section class="sch2x-sec sch2x-band"><div class="wrap">
        ${secHead(classGroups.length ? "শ্রেণিসমূহ" : "বিভাগসমূহ",
          classGroups.length
            ? "প্রতিটি শ্রেণিতে যত্নসহকারে পাঠদান করা হয়"
            : "প্রতিটি বিভাগে যত্নসহকারে পাঠদান করা হয়")}
        <div class="sch2x-class-grid"
          ${classCards.length < 3 ? `style="grid-template-columns:repeat(${classCards.length},1fr)"` : ""}>
          ${classCards.map(([t, x, meta]) => `<div class="sch2x-class-card">
            <div class="sch2x-cicon">${bookIcon}</div>
            <h3>${esc(t)}</h3><p>${esc(x)}</p>
            ${meta ? `<div class="sch2x-class-meta">${meta}</div>` : ""}
          </div>`).join("")}
        </div>
      </div></section>` : ""}

      ${showPrincipal ? `<section class="sch2x-sec"><div class="wrap">
        <div class="sch2x-headmaster">
          ${d.principalPhoto
            ? `<img src="${esc(safeImgUrl(d.principalPhoto))}" alt="${esc(d.principalName)}" loading="lazy">`
            : `<div class="sch2x-hm-ava" aria-hidden="true">${esc(String(d.principalName).trim().replace(/^মোঃ\s*/, "").charAt(0))}</div>`}
          <div class="sch2x-hm-text">
            <h2>প্রধান শিক্ষকের বাণী</h2>
            <div class="sch2x-hm-role">${esc(d.principalDesignation)}${s.name ? ", " + esc(s.name) : ""}</div>
            ${principalParas.map((x) => `<p>${esc(x)}</p>`).join("")}
            <div class="sch2x-hm-name">${esc(d.principalName)}</div>
          </div>
        </div>
      </div></section>` : ""}

      ${secOn("teachers") && d.teachers.length ? `<section class="sch2x-sec sch2x-band"><div class="wrap">
        ${secHead("শিক্ষকবৃন্দ", "অভিজ্ঞ ও নিবেদিতপ্রাণ শিক্ষকমণ্ডলী")}
        <div class="sch2x-teacher-grid"
          ${d.teachers.length < 4 ? `style="grid-template-columns:repeat(${d.teachers.length},1fr)"` : ""}>
          ${d.teachers.slice(0, 8).map(teacherCard).join("")}
        </div>
      </div></section>` : ""}

      ${secOn("gallery") && moduleOn("gallery") && galleryPhotos.length ? `<section class="sch2x-sec"><div class="wrap">
        ${secHead("গ্যালারি", "বিদ্যালয় জীবনের কিছু মুহূর্ত")}
        <div class="sch2x-gallery-grid"
          ${galleryPhotos.length < 4 ? `style="grid-template-columns:repeat(${galleryPhotos.length},1fr)"` : ""}>
          ${galleryPhotos.slice(0, 4).map((ph) => `<figure>
            <img src="${esc(safeImgUrl(ph.src))}" alt="${esc(ph.caption || "")}" loading="lazy"${lazyPhotoAttrs(ph)}>
            ${ph.caption ? `<figcaption>${esc(ph.caption)}</figcaption>` : ""}
          </figure>`).join("")}
        </div>
      </div></section>` : ""}

      <section class="sch2x-sec sch2x-band"><div class="wrap">
        <div class="sch2x-forms-grid">
          <div class="sch2x-panel">
            <h2>অনলাইন ভর্তি আবেদন</h2>
            <p class="sch2x-sub">${esc(cleanText(s.admission_info)
              || "নিচের তথ্য দিয়ে আবেদন করুন, বিদ্যালয় থেকে ফোনে যোগাযোগ করা হবে।").slice(0, 160)}</p>
            <form id="sch2x-admission-form" novalidate>
              <div class="sch2x-frow">
                <div class="sch2x-field"><label for="sch2x-stu-name">শিক্ষার্থীর নাম</label>
                  <input id="sch2x-stu-name" name="student_name" type="text" placeholder="পুরো নাম লিখুন" required autocomplete="name"></div>
                <div class="sch2x-field"><label for="sch2x-stu-class">ভর্তিচ্ছু শ্রেণি</label>
                  <select id="sch2x-stu-class" name="class_id" required>
                    <option value="">শ্রেণি বেছে নিন</option>${classOptions2}
                  </select></div>
              </div>
              <div class="sch2x-frow">
                <div class="sch2x-field"><label for="sch2x-guardian-name">অভিভাবকের নাম</label>
                  <input id="sch2x-guardian-name" name="guardian_name" type="text" placeholder="পিতা/মাতার নাম" required></div>
                <div class="sch2x-field"><label for="sch2x-guardian-mobile">অভিভাবকের মোবাইল</label>
                  <input id="sch2x-guardian-mobile" name="guardian_mobile" type="tel" inputmode="numeric" placeholder="01XXXXXXXXX" maxlength="11" required autocomplete="tel"></div>
              </div>
              <div class="sch2x-field"><label for="sch2x-prev-school">পূর্ববর্তী বিদ্যালয় (যদি থাকে)</label>
                <input id="sch2x-prev-school" name="prev_school" type="text" placeholder="আগের স্কুলের নাম"></div>
              <button class="sch2x-btn sch2x-btn-navy" type="submit">আবেদন জমা দিন</button>
              <div class="sch2x-form-msg" id="sch2x-admission-msg" role="status"></div>
            </form>
          </div>
          <div class="sch2x-panel sch2x-login-panel">
            <h2>অ্যাকাউন্টে লগইন</h2>
            <p class="sch2x-sub">ব্যবহারকারীর নাম অথবা মোবাইল নম্বর ও পিন দিয়ে লগইন করুন।</p>
            <form id="sch2x-login-form" novalidate>
              <div class="sch2x-field"><label for="sch2x-login-mobile">ব্যবহারকারীর নাম অথবা মোবাইল নম্বর</label>
                <input id="sch2x-login-mobile" name="mobile" type="text" placeholder="ব্যবহারকারীর নাম অথবা মোবাইল নম্বর" required autocomplete="username"></div>
              <div class="sch2x-field"><label for="sch2x-login-pin">পিন নম্বর</label>
                <input id="sch2x-login-pin" name="pin" type="password" inputmode="numeric" placeholder="৪ সংখ্যার পিন" required autocomplete="current-password"></div>
              <button class="sch2x-btn sch2x-btn-white" type="submit">লগইন করুন</button>
              <div class="sch2x-form-msg" id="sch2x-login-msg" role="status"></div>
            </form>
            <p class="sch2x-login-help">পিন ভুলে গেলে বিদ্যালয় অফিসে যোগাযোগ করুন।</p>
          </div>
        </div>
      </div></section>

      ${showContact ? `<section class="sch2x-sec"><div class="wrap">
        ${secHead("যোগাযোগ", "যেকোনো তথ্যের জন্য আমাদের সঙ্গে যোগাযোগ করুন")}
        <div class="sch2x-contact-grid">
          <div class="sch2x-contact-info">
            ${cinfo.map(([path, h, x]) => `<div class="sch2x-cinfo">
              <svg viewBox="0 0 24 24" aria-hidden="true">${path}</svg>
              <div><h3>${h}</h3><p>${x}</p></div></div>`).join("")}
          </div>
          <div class="sch2x-panel">
            <h2>বার্তা পাঠান</h2>
            <p class="sch2x-sub">আপনার প্রশ্ন বা মতামত লিখে পাঠান।</p>
            <form id="sch2x-contact-form" novalidate>
              <div class="sch2x-frow">
                <div class="sch2x-field"><label for="sch2x-c-name">আপনার নাম</label>
                  <input id="sch2x-c-name" name="name" type="text" placeholder="নাম লিখুন" required autocomplete="name"></div>
                <div class="sch2x-field"><label for="sch2x-c-mobile">মোবাইল নম্বর</label>
                  <input id="sch2x-c-mobile" name="phone" type="tel" inputmode="numeric" placeholder="01XXXXXXXXX" maxlength="11" required autocomplete="tel"></div>
              </div>
              <div class="sch2x-field"><label for="sch2x-c-msg">বার্তা</label>
                <textarea id="sch2x-c-msg" name="message" rows="4" placeholder="আপনার বার্তা লিখুন" required></textarea></div>
              <button class="sch2x-btn sch2x-btn-navy" type="submit">বার্তা পাঠান</button>
              <div class="sch2x-form-msg" id="sch2x-contact-msg" role="status"></div>
            </form>
          </div>
        </div>
      </div></section>` : ""}`, publicNav("#/"));
    // ফর্মগুলো আসল কাজের: ভর্তি submit_admission-এ, লগইন
    // এক ঘরে app_login-এ, বার্তা WhatsApp/ইমেইলে (নকল সাফল্য নয়)
    const validMobile = (v) => /^01[3-9][0-9]{8}$/.test(String(v || "").trim());
    const showMsg = (id, ok, text) => {
      const el = document.getElementById(id);
      if (!el) return;
      el.className = "sch2x-form-msg " + (ok ? "ok" : "err");
      el.textContent = text;
    };
    const admForm = document.getElementById("sch2x-admission-form");
    if (admForm) admForm.onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(admForm);
      const name = String(f.get("student_name") || "").trim();
      const sel = document.getElementById("sch2x-stu-class");
      const clsVal = String(f.get("class_id") || "");
      const guardian = String(f.get("guardian_name") || "").trim();
      const mobile = String(f.get("guardian_mobile") || "");
      if (!name || !guardian || (classOptions2 && !clsVal)) {
        showMsg("sch2x-admission-msg", false,
          "অনুগ্রহ করে শিক্ষার্থীর নাম, শ্রেণি ও অভিভাবকের নাম দিন।"); return;
      }
      if (!validMobile(mobile)) {
        showMsg("sch2x-admission-msg", false,
          "সঠিক ১১ সংখ্যার মোবাইল নম্বর দিন (01 দিয়ে শুরু)।"); return;
      }
      const btn = admForm.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "জমা হচ্ছে…";
      const prev = String(f.get("prev_school") || "").trim();
      try {
        await API.rpc("submit_admission", {
          p_slug: API.slug,
          p: {
            student_name: name,
            class_id: d.classes.some((c) => String(c.id) === clsVal) ? clsVal : null,
            class_name: sel && sel.selectedIndex > 0
              ? sel.options[sel.selectedIndex].text : clsVal,
            guardian_name: guardian, guardian_mobile: mobile.trim(),
            address: prev ? "পূর্ববর্তী বিদ্যালয়: " + prev : "",
          },
        });
        admForm.reset();
        showMsg("sch2x-admission-msg", true,
          "ধন্যবাদ! " + name + "-এর ভর্তির আবেদন গৃহীত হয়েছে। বিদ্যালয় থেকে শীঘ্রই ফোনে যোগাযোগ করা হবে।");
      } catch (err) {
        showMsg("sch2x-admission-msg", false, err.message || "আবেদন জমা হয়নি। আবার চেষ্টা করুন।");
      } finally { btn.disabled = false; btn.textContent = "আবেদন জমা দিন"; }
    };
    const loginForm = document.getElementById("sch2x-login-form");
    if (loginForm) loginForm.onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(loginForm);
      const mobile = String(f.get("mobile") || "");
      const pin = String(f.get("pin") || "").trim();
      if (!String(mobile).trim()) {
        showMsg("sch2x-login-msg", false,
          "ব্যবহারকারীর নাম অথবা মোবাইল নম্বর দিন।"); return;
      }
      if (!/^[0-9]{4,}$/.test(pin)) {
        showMsg("sch2x-login-msg", false, "পিন নম্বর দিন।"); return;
      }
      const btn = loginForm.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "লগইন হচ্ছে…";
      try {
        await templateFormLogin(mobile.trim(), pin);
      } catch (err) {
        showMsg("sch2x-login-msg", false, err.message || "লগইন হয়নি। আবার চেষ্টা করুন।");
      } finally { btn.disabled = false; btn.textContent = "লগইন করুন"; }
    };
    const cform = document.getElementById("sch2x-contact-form");
    if (cform) cform.onsubmit = (e) => {
      e.preventDefault();
      const f = new FormData(cform);
      const name = String(f.get("name") || "").trim();
      const mobile = String(f.get("phone") || "");
      const message = String(f.get("message") || "").trim();
      if (!name || !message) {
        showMsg("sch2x-contact-msg", false,
          "অনুগ্রহ করে নাম ও বার্তা লিখুন।"); return;
      }
      if (!validMobile(mobile)) {
        showMsg("sch2x-contact-msg", false,
          "সঠিক ১১ সংখ্যার মোবাইল নম্বর দিন (01 দিয়ে শুরু)।"); return;
      }
      const text = `আসসালামু আলাইকুম। আমি ${name} (মোবাইল: ${mobile.trim()})।\n${message}`;
      if (phone) {
        const wa = phone.startsWith("+") ? phone.slice(1)
          : phone.startsWith("0") ? "880" + phone.slice(1) : phone;
        showMsg("sch2x-contact-msg", true,
          "WhatsApp খুলছে — সেখানে পাঠান বাটন চাপলেই বার্তা পৌঁছে যাবে।");
        window.open("https://wa.me/" + wa + "?text=" + encodeURIComponent(text),
          "_blank", "noopener");
      } else if (email) {
        showMsg("sch2x-contact-msg", true,
          "ইমেইল খুলছে — সেখানে পাঠান বাটন চাপলেই বার্তা পৌঁছে যাবে।");
        location.href = "mailto:" + email + "?subject="
          + encodeURIComponent("ওয়েবসাইট থেকে বার্তা")
          + "&body=" + encodeURIComponent(text);
      } else {
        showMsg("sch2x-contact-msg", false,
          "বার্তা পাঠানোর নম্বর এখনো দেওয়া নেই। সরাসরি অফিসে যোগাযোগ করুন।");
      }
    };
  }
  // টেমপ্লেট ৩: সবুজ ছায়া ধাঁচ — প্রিভিউর হুবহু সাজ ও অংশের ক্রম:
  // ক্রিম হিরো (বাঁয়ে লেখা + পরিসংখ্যান, ডানে ছবি), প্রধান
  // শিক্ষকের বাণী, হালকা সবুজ ব্যান্ডে নোটিশ + এসএসসি মেধা
  // তালিকা পাশাপাশি, শ্রেণি সারি-তালিকা, ক্রিম ব্যান্ডে শিক্ষক
  // সারি-তালিকা, গ্যালারি, হালকা সবুজ ব্যান্ডে ভর্তি + অভিভাবক
  // লগইন ফর্ম, যোগাযোগ তথ্য + বার্তা ফর্ম। সব তথ্য আসল ডেটা
  // থেকে; খালি অংশ দেখানো হয় না (মেধা তালিকা ও EIIN-ও তাই);
  // সাজান পেজের site_sections সুইচ secOn() দিয়ে এখানেই মানা
  // হয়। স্কুলের লেবেলই শুধু (শ্রেণি/প্রধান শিক্ষক)।
  function pageHomeSchool3() {
    const d = schoolHomeData(), s = d.s;
    const phone = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
    const email = s.email && !/^demo@/i.test(s.email) ? s.email : "";
    const galleryPhotos = galleryItems();
    const heroPhoto = d.photos.length ? d.photos[0] : null;
    const secHead = (title, sub) => `<div class="sch3x-sec-head"><h2>${title}</h2>${sub ? `<p>${sub}</p>` : ""}<div class="sch3x-rule"></div></div>`;
    const ic = (path) => `<svg viewBox="0 0 24 24" fill="none" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${path}</svg>`;
    const P = {
      book: `<path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/>`,
      flask: `<path d="M9 3h6"/><path d="M10 3v6L4.5 19a2 2 0 0 0 1.8 3h11.4a2 2 0 0 0 1.8-3L14 9V3"/>`,
      medal: `<circle cx="12" cy="8" r="6"/><path d="M15.5 13 17 22l-5-3-5 3 1.5-9"/>`,
      mega: `<path d="m3 11 18-5v12L3 14v-3z"/><path d="M11.6 16.8a3 3 0 1 1-5.8-1.6"/>`,
      pin: `<path d="M20 10c0 6-8 12-8 12S4 16 4 10a8 8 0 0 1 16 0z"/><circle cx="12" cy="10" r="3"/>`,
      phone: `<path d="M22 16.9v3a2 2 0 0 1-2.2 2 19.8 19.8 0 0 1-8.6-3.1 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.13.96.36 1.9.7 2.8a2 2 0 0 1-.45 2.1L8.1 9.9a16 16 0 0 0 6 6l1.3-1.25a2 2 0 0 1 2.1-.45c.9.34 1.84.57 2.8.7A2 2 0 0 1 22 16.9z"/>`,
      mail: `<rect x="2" y="4" width="20" height="16" rx="2"/><path d="m22 7-10 6L2 7"/>`,
      clock: `<circle cx="12" cy="12" r="10"/><path d="M12 6v6l4 2"/>`,
      fb: `<path d="M18 2h-3a5 5 0 0 0-5 5v3H7v4h3v8h4v-8h3l1-4h-4V7a1 1 0 0 1 1-1h3z"/>`,
      yt: `<rect x="2" y="5" width="20" height="14" rx="4"/><path d="m10 9 5 3-5 3z"/>`,
      info: `<circle cx="12" cy="12" r="10"/><path d="M12 16v-4M12 8h.01"/>`,
    };
    // পরিসংখ্যান: শুধু আসল সংখ্যা; যে ঘর ডেটায় নেই সেটা বসে না
    const stuCount = Number(s.student_count || s.total_students ||
      s.students_count || (site && site.student_count) || 0);
    const passRate = s.pass_rate || s.ssc_pass_rate || "";
    const estYear = Number(s.established_year || s.founded_year || s.established || 0);
    const stats = [
      stuCount > 0 ? [bnDigits(stuCount.toLocaleString("en-US")), "শিক্ষার্থী"] : null,
      d.teachers.length ? [bnDigits(d.teachers.length) + " জন", "শিক্ষক"] : null,
      passRate ? [bnDigits(String(passRate).replace(/%$/, "")) + "%", "এসএসসি পাসের হার"] : null,
      estYear > 1900 && estYear <= new Date().getFullYear()
        ? [bnDigits(new Date().getFullYear() - estYear) + " বছর", "সেবার ঐতিহ্য"] : null,
      d.classes.length ? [bnDigits(d.classes.length), "শ্রেণি"] : null,
      d.deps.length ? [bnDigits(d.deps.length), "বিভাগ"] : null,
    ].filter(Boolean).slice(0, 4);
    const MONTH_SHORT = ["জানু.", "ফেব্রু.", "মার্চ", "এপ্রিল", "মে", "জুন",
      "জুলাই", "আগস্ট", "সেপ্টে.", "অক্টো.", "নভে.", "ডিসে."];
    const noticeItem = (n) => {
      const dt = new Date(n.notice_date || n.created_at || Date.now());
      return `<div class="sch3x-notice-item">
        <div class="sch3x-notice-date"><b>${bnDigits(dt.getDate())}</b><span>${esc(MONTH_SHORT[dt.getMonth()] || "")}</span></div>
        <div><h4>${esc(n.title)}</h4>
        ${n.body ? `<p>${esc(cleanText(n.body)).slice(0, 140)}</p>` : ""}</div></div>`;
    };
    // এসএসসি মেধা তালিকা: পাবলিক ডেটায় আসল ফল থাকলেই দেখাবে;
    // না থাকলে অংশটাই লুকানো (নমুনা নাম/নম্বর বসে না)
    const meritRaw = (site && (site.merit_list || site.ssc_results || site.results)) ||
      s.merit_list || s.ssc_results || [];
    const merit = (Array.isArray(meritRaw) ? meritRaw : [])
      .filter((x) => x && (x.name || x.student_name)).slice(0, 5);
    const meritYear = (site && site.merit_year) || s.merit_year ||
      (merit[0] && merit[0].year) || "";
    const meritRow = (x, i) => {
      const gpa = x.gpa != null && x.gpa !== "" ? "জিপিএ " + bnDigits(Number(x.gpa).toFixed(2))
        : cleanText(x.grade || x.result || "");
      const sub = cleanText(x.group || x.department || x.class_name || x.section || "");
      return `<div class="sch3x-merit-row"><div class="sch3x-rank">${bnDigits(i + 1)}</div>
        <div class="sch3x-who"><b>${esc(x.name || x.student_name)}</b>${sub ? `<span>${esc(sub)}</span>` : ""}</div>
        ${gpa ? `<div class="sch3x-gpa">${esc(gpa)}</div>` : ""}</div>`;
    };
    // শ্রেণি সারি: একই শ্রেণির শাখাগুলো এক সারিতে
    const classGroups = [];
    d.classes.forEach((c) => {
      let g = classGroups.find((x) => x.name === c.name);
      if (!g) { g = { name: c.name, sections: [] }; classGroups.push(g); }
      if (c.section) g.sections.push(c.section);
    });
    const classIcon = (name) => /দশম|SSC|এসএসসি/i.test(name) ? P.medal
      : /নবম/.test(name) ? P.flask : P.book;
    const classRows = classGroups.length
      ? classGroups.map((g) => `<div class="sch3x-list-row">
          <div class="sch3x-row-ico">${ic(classIcon(g.name))}</div>
          <div class="sch3x-main"><b>${esc(g.name)}</b><span>অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।</span></div>
          ${g.sections.length ? `<div class="sch3x-side"><b>${g.sections.length > 1
            ? bnDigits(g.sections.length) + " শাখা" : esc(g.sections[0]) + " শাখা"}</b></div>` : ""}
        </div>`)
      : d.deps.map((x) => `<div class="sch3x-list-row">
          <div class="sch3x-row-ico">${ic(classIcon(x))}</div>
          <div class="sch3x-main"><b>${esc(x)}</b><span>অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।</span></div>
        </div>`);
    const showClasses = secOn("departments") && classRows.length;
    const showNotices = secOn("notices") && moduleOn("notices") && d.notices.length;
    const showMerit = secOn("notices") && merit.length;
    const showPrincipal = secOn("principal") && d.principalName && d.principalText;
    const principalParas = String(d.principalText || "").split(/\n+/)
      .map((x) => x.trim()).filter(Boolean);
    const initial = (name) => String(name || "").trim().replace(/^মোঃ\s*/, "").charAt(0);
    const teacherRow = (t) => {
      const qual = cleanText(t.qualification || t.education || "");
      const exp = cleanText(t.experience || "");
      return `<div class="sch3x-list-row">
        ${t.photo_data
          ? `<img class="sch3x-avatar teacher-photo" src="${esc(safeImgUrl(t.photo_data))}" alt="" loading="lazy">`
          : teacherLazyAttrs(t)
          ? `<img class="sch3x-avatar teacher-photo" src="${PHOTO_PLACEHOLDER}" alt="" loading="lazy"${teacherLazyAttrs(t)}>`
          : `<div class="sch3x-avatar" aria-hidden="true">${esc(initial(t.name))}</div>`}
        <div class="sch3x-main"><b>${esc(t.name)}</b>${t.designation ? `<span>${esc(t.designation)}</span>` : ""}</div>
        ${(qual || exp) ? `<div class="sch3x-side">${qual ? `<b>${esc(qual)}</b>` : ""}${exp ? esc(exp) : ""}</div>` : ""}
      </div>`;
    };
    const classOptions3 = d.classes.length
      ? d.classes.map((c) => `<option value="${esc(c.id)}">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</option>`).join("")
      : d.deps.map((x) => `<option value="${esc(x)}">${esc(x)}</option>`).join("");
    const cinfo = [
      s.address ? [P.pin, "ঠিকানা", esc(cleanText(s.address))] : null,
      phone ? [P.phone, "ফোন", `<a href="tel:${esc(phone)}">${esc(s.phone)}</a>`] : null,
      email ? [P.mail, "ইমেইল", `<a href="mailto:${esc(email)}">${esc(email)}</a>`] : null,
      s.office_hours ? [P.clock, "অফিস সময়", esc(s.office_hours)] : null,
      s.facebook_url ? [P.fb, "Facebook",
        `<a href="${esc(safeUrl(s.facebook_url))}" target="_blank" rel="noopener">Facebook পেজ</a>`] : null,
      s.youtube_url ? [P.yt, "YouTube",
        `<a href="${esc(safeUrl(s.youtube_url))}" target="_blank" rel="noopener">YouTube চ্যানেল</a>`] : null,
      s.map_url ? [P.pin, "মানচিত্র",
        `<a href="${esc(safeUrl(s.map_url))}" target="_blank" rel="noopener">মানচিত্রে দেখুন</a>`] : null,
    ].filter(Boolean);
    const showContact = secOn("contact") && cinfo.length;
    shell(`${schAlerts()}
      <section class="sch3x-hero"><div class="wrap sch3x-hero-grid${heroPhoto ? "" : " sch3x-hero-single"}">
        <div>
          <h1>${esc(heroTitle("মানসম্মত শিক্ষা প্রতিটি শিক্ষার্থীর জন্য"))}</h1>
          <p>${esc(heroText("অভিজ্ঞ শিক্ষকমণ্ডলীর যত্নে জ্ঞান, শৃঙ্খলা ও নৈতিকতায় শিক্ষার্থীদের গড়ে তোলাই আমাদের অঙ্গীকার।").slice(0, 220))}</p>
          <div class="sch3x-hero-btns">
            <a class="sch3x-btn sch3x-btn-admit" href="#/admission">ভর্তির আবেদন করুন</a>
            <a class="sch3x-btn sch3x-btn-outline" href="#/departments">শ্রেণিসমূহ দেখুন</a>
          </div>
          ${stats.length ? `<div class="sch3x-hero-stats">
            ${stats.map(([n, l]) => `<div><b>${esc(n)}</b><span>${esc(l)}</span></div>`).join("")}
          </div>` : ""}
        </div>
        ${heroPhoto ? `<div class="sch3x-hero-img"><img src="${esc(safeImgUrl(heroPhoto.src))}" alt="${esc(heroPhoto.caption || s.name || "")}"${lazyPhotoAttrs(heroPhoto)}></div>` : ""}
      </div></section>

      ${showPrincipal ? `<section class="sch3x-sec"><div class="wrap sch3x-head-grid">
        ${d.principalPhoto
          ? `<div class="sch3x-head-photo"><img src="${esc(safeImgUrl(d.principalPhoto))}" alt="${esc(d.principalName)}" loading="lazy"></div>`
          : `<div class="sch3x-head-photo sch3x-head-ava" aria-hidden="true">${esc(initial(d.principalName))}</div>`}
        <div class="sch3x-head-text">
          <h2>প্রধান শিক্ষকের বাণী</h2>
          <div class="sch3x-role">${esc(d.principalName)} &nbsp;|&nbsp; ${esc(d.principalDesignation)}</div>
          ${principalParas.map((x) => `<p>${esc(x)}</p>`).join("")}
          <div class="sch3x-head-sign">— ${esc(d.principalName)}</div>
        </div>
      </div></section>` : ""}

      ${(showNotices || showMerit) ? `<section class="sch3x-sec sch3x-two-col"><div class="wrap">
        ${secHead("নোটিশ ও ফলাফল", showMerit
          ? "সর্বশেষ ঘোষণা এবং এসএসসি পরীক্ষায় আমাদের কৃতী শিক্ষার্থীরা"
          : "বিদ্যালয়ের সর্বশেষ ঘোষণা ও গুরুত্বপূর্ণ তারিখসমূহ")}
        <div class="sch3x-cols${showNotices && showMerit ? "" : " sch3x-cols-single"}">
          ${showNotices ? `<div class="sch3x-panel">
            <h3>${ic(P.mega)} নোটিশ বোর্ড</h3>
            ${d.notices.slice(0, 4).map(noticeItem).join("")}
            <a class="sch3x-more" href="#/notices">সব নোটিশ দেখুন →</a>
          </div>` : ""}
          ${showMerit ? `<div class="sch3x-panel">
            <h3>${ic(P.medal)} এসএসসি মেধা তালিকা${meritYear ? " " + bnDigits(meritYear) : ""}</h3>
            ${merit.map(meritRow).join("")}
            <a class="sch3x-more" href="#/academic">পূর্ণ ফলাফল দেখুন →</a>
          </div>` : ""}
        </div>
      </div></section>` : ""}

      ${showClasses ? `<section class="sch3x-sec"><div class="wrap">
        ${secHead(classGroups.length ? "শ্রেণিসমূহ" : "বিভাগসমূহ",
          classGroups.length
            ? "প্রতিটি শ্রেণিতে যত্নসহকারে পাঠদান করা হয়"
            : "প্রতিটি বিভাগে যত্নসহকারে পাঠদান করা হয়")}
        <div class="sch3x-row-list">${classRows.join("")}</div>
      </div></section>` : ""}

      ${secOn("teachers") && d.teachers.length ? `<section class="sch3x-sec sch3x-teachers-bg"><div class="wrap">
        ${secHead("শিক্ষকবৃন্দ", "অভিজ্ঞ ও যত্নশীল শিক্ষকমণ্ডলীর একাংশ")}
        <div class="sch3x-row-list">${d.teachers.slice(0, 8).map(teacherRow).join("")}</div>
      </div></section>` : ""}

      ${secOn("gallery") && moduleOn("gallery") && galleryPhotos.length ? `<section class="sch3x-sec"><div class="wrap">
        ${secHead("ক্যাম্পাস গ্যালারি", "আমাদের বিদ্যালয়ের প্রতিদিনের কিছু মুহূর্ত")}
        <div class="sch3x-gallery"
          ${galleryPhotos.length < 3 ? `style="grid-template-columns:repeat(${galleryPhotos.length},1fr)"` : ""}>
          ${galleryPhotos.slice(0, 6).map((ph) => `<figure>
            <img src="${esc(safeImgUrl(ph.src))}" alt="${esc(ph.caption || "")}" loading="lazy"${lazyPhotoAttrs(ph)}>
            ${ph.caption ? `<figcaption>${esc(ph.caption)}</figcaption>` : ""}
          </figure>`).join("")}
        </div>
      </div></section>` : ""}

      <section class="sch3x-sec sch3x-forms-bg"><div class="wrap">
        ${secHead("ভর্তি ও অ্যাকাউন্ট", "ঘরে বসেই ভর্তির আবেদন করুন, অ্যাকাউন্টে লগইন করে তথ্য দেখুন")}
        <div class="sch3x-forms-grid">
          <div class="sch3x-form-card">
            <h3>অনলাইন ভর্তির আবেদন</h3>
            <p>${esc(cleanText(s.admission_info)
              || "আবেদনের পর বিদ্যালয় থেকে ফোনে জানানো হবে।").slice(0, 160)}</p>
            <form id="sch3x-admission-form" novalidate>
              <div class="sch3x-field-row">
                <div class="sch3x-field"><label for="sch3x-stu-name">শিক্ষার্থীর নাম *</label>
                  <input id="sch3x-stu-name" name="student_name" type="text" placeholder="যেমন: আয়েশা রহমান" required autocomplete="name"></div>
                <div class="sch3x-field"><label for="sch3x-stu-class">ভর্তিচ্ছু শ্রেণি *</label>
                  <select id="sch3x-stu-class" name="class_id" required>
                    <option value="">শ্রেণি বাছুন</option>${classOptions3}
                  </select></div>
              </div>
              <div class="sch3x-field-row">
                <div class="sch3x-field"><label for="sch3x-guardian-name">অভিভাবকের নাম *</label>
                  <input id="sch3x-guardian-name" name="guardian_name" type="text" placeholder="অভিভাবকের পূর্ণ নাম" required></div>
                <div class="sch3x-field"><label for="sch3x-guardian-mobile">অভিভাবকের মোবাইল *</label>
                  <input id="sch3x-guardian-mobile" name="guardian_mobile" type="tel" inputmode="numeric" placeholder="01XXXXXXXXX" maxlength="11" required autocomplete="tel"></div>
              </div>
              <div class="sch3x-field"><label for="sch3x-prev-school">পূর্ববর্তী বিদ্যালয়</label>
                <input id="sch3x-prev-school" name="prev_school" type="text" placeholder="আগের স্কুলের নাম (যদি থাকে)"></div>
              <button class="sch3x-btn sch3x-btn-admit sch3x-btn-full" type="submit">আবেদন জমা দিন</button>
              <div class="sch3x-form-msg" id="sch3x-admission-msg" role="status"></div>
            </form>
          </div>
          <div class="sch3x-form-card">
            <h3>অ্যাকাউন্টে লগইন</h3>
            <p>ব্যবহারকারীর নাম অথবা মোবাইল নম্বর ও পিন দিয়ে লগইন করুন।</p>
            <form id="sch3x-login-form" novalidate>
              <div class="sch3x-field"><label for="sch3x-login-mobile">ব্যবহারকারীর নাম অথবা মোবাইল নম্বর *</label>
                <input id="sch3x-login-mobile" name="mobile" type="text" placeholder="ব্যবহারকারীর নাম অথবা মোবাইল নম্বর" required autocomplete="username"></div>
              <div class="sch3x-field"><label for="sch3x-login-pin">পিন নম্বর *</label>
                <input id="sch3x-login-pin" name="pin" type="password" inputmode="numeric" placeholder="৪ সংখ্যার পিন" required autocomplete="current-password"></div>
              <button class="sch3x-btn sch3x-btn-green sch3x-btn-full" type="submit">লগইন করুন</button>
              <div class="sch3x-form-msg" id="sch3x-login-msg" role="status"></div>
            </form>
            <div class="sch3x-login-note">${ic(P.info)}
              <span>পিন ভুলে গেলে বিদ্যালয় অফিসে যোগাযোগ করুন।</span>
            </div>
          </div>
        </div>
      </div></section>

      ${showContact ? `<section class="sch3x-sec"><div class="wrap">
        ${secHead("যোগাযোগ", "যেকোনো তথ্যের জন্য আমাদের লিখুন বা সরাসরি যোগাযোগ করুন")}
        <div class="sch3x-contact-grid">
          <div class="sch3x-contact-info">
            ${cinfo.map(([path, h, x]) => `<div class="sch3x-info-item">${ic(path)}
              <div><b>${h}</b><span>${x}</span></div></div>`).join("")}
          </div>
          <div class="sch3x-form-card">
            <h3>বার্তা পাঠান</h3>
            <p>আপনার প্রশ্ন লিখুন, আমরা ফোনে বা ইমেইলে উত্তর দেব।</p>
            <form id="sch3x-contact-form" novalidate>
              <div class="sch3x-field-row">
                <div class="sch3x-field"><label for="sch3x-c-name">আপনার নাম *</label>
                  <input id="sch3x-c-name" name="name" type="text" placeholder="পূর্ণ নাম" required autocomplete="name"></div>
                <div class="sch3x-field"><label for="sch3x-c-mobile">মোবাইল নম্বর *</label>
                  <input id="sch3x-c-mobile" name="phone" type="tel" inputmode="numeric" placeholder="01XXXXXXXXX" maxlength="11" required autocomplete="tel"></div>
              </div>
              <div class="sch3x-field"><label for="sch3x-c-msg">বার্তা *</label>
                <textarea id="sch3x-c-msg" name="message" rows="4" placeholder="আপনার প্রশ্ন বা মতামত লিখুন" required></textarea></div>
              <button class="sch3x-btn sch3x-btn-green sch3x-btn-pad" type="submit">বার্তা পাঠান</button>
              <div class="sch3x-form-msg" id="sch3x-contact-msg" role="status"></div>
            </form>
          </div>
        </div>
      </div></section>` : ""}`, publicNav("#/"));
    // ফর্মগুলো আসল কাজের: ভর্তি submit_admission-এ, লগইন
    // এক ঘরে app_login-এ, বার্তা WhatsApp/ইমেইলে (নকল সাফল্য নয়)
    const validMobile = (v) => /^01[3-9][0-9]{8}$/.test(String(v || "").trim());
    const showMsg = (id, ok, text) => {
      const el = document.getElementById(id);
      if (!el) return;
      el.className = "sch3x-form-msg " + (ok ? "ok" : "err");
      el.textContent = text;
    };
    const admForm = document.getElementById("sch3x-admission-form");
    if (admForm) admForm.onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(admForm);
      const name = String(f.get("student_name") || "").trim();
      const sel = document.getElementById("sch3x-stu-class");
      const clsVal = String(f.get("class_id") || "");
      const guardian = String(f.get("guardian_name") || "").trim();
      const mobile = String(f.get("guardian_mobile") || "");
      if (!name || !guardian || (classOptions3 && !clsVal)) {
        showMsg("sch3x-admission-msg", false,
          "অনুগ্রহ করে শিক্ষার্থীর নাম, শ্রেণি ও অভিভাবকের নাম দিন।"); return;
      }
      if (!validMobile(mobile)) {
        showMsg("sch3x-admission-msg", false,
          "সঠিক ১১ সংখ্যার মোবাইল নম্বর দিন (01 দিয়ে শুরু)।"); return;
      }
      const btn = admForm.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "জমা হচ্ছে…";
      const prev = String(f.get("prev_school") || "").trim();
      try {
        await API.rpc("submit_admission", {
          p_slug: API.slug,
          p: {
            student_name: name,
            class_id: d.classes.some((c) => String(c.id) === clsVal) ? clsVal : null,
            class_name: sel && sel.selectedIndex > 0
              ? sel.options[sel.selectedIndex].text : clsVal,
            guardian_name: guardian, guardian_mobile: mobile.trim(),
            address: prev ? "পূর্ববর্তী বিদ্যালয়: " + prev : "",
          },
        });
        admForm.reset();
        showMsg("sch3x-admission-msg", true,
          "ধন্যবাদ! " + name + "-এর ভর্তির আবেদন গৃহীত হয়েছে। বিদ্যালয় থেকে শীঘ্রই ফোনে যোগাযোগ করা হবে।");
      } catch (err) {
        showMsg("sch3x-admission-msg", false, err.message || "আবেদন জমা হয়নি। আবার চেষ্টা করুন।");
      } finally { btn.disabled = false; btn.textContent = "আবেদন জমা দিন"; }
    };
    const loginForm = document.getElementById("sch3x-login-form");
    if (loginForm) loginForm.onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(loginForm);
      const mobile = String(f.get("mobile") || "");
      const pin = String(f.get("pin") || "").trim();
      if (!String(mobile).trim()) {
        showMsg("sch3x-login-msg", false,
          "ব্যবহারকারীর নাম অথবা মোবাইল নম্বর দিন।"); return;
      }
      if (!/^[0-9]{4,}$/.test(pin)) {
        showMsg("sch3x-login-msg", false, "পিন নম্বর দিন।"); return;
      }
      const btn = loginForm.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "লগইন হচ্ছে…";
      try {
        await templateFormLogin(mobile.trim(), pin);
      } catch (err) {
        showMsg("sch3x-login-msg", false, err.message || "লগইন হয়নি। আবার চেষ্টা করুন।");
      } finally { btn.disabled = false; btn.textContent = "লগইন করুন"; }
    };
    const cform = document.getElementById("sch3x-contact-form");
    if (cform) cform.onsubmit = (e) => {
      e.preventDefault();
      const f = new FormData(cform);
      const name = String(f.get("name") || "").trim();
      const mobile = String(f.get("phone") || "");
      const message = String(f.get("message") || "").trim();
      if (!name || !message) {
        showMsg("sch3x-contact-msg", false,
          "অনুগ্রহ করে নাম ও বার্তা লিখুন।"); return;
      }
      if (!validMobile(mobile)) {
        showMsg("sch3x-contact-msg", false,
          "সঠিক ১১ সংখ্যার মোবাইল নম্বর দিন (01 দিয়ে শুরু)।"); return;
      }
      const text = `আসসালামু আলাইকুম। আমি ${name} (মোবাইল: ${mobile.trim()})।\n${message}`;
      if (phone) {
        const wa = phone.startsWith("+") ? phone.slice(1)
          : phone.startsWith("0") ? "880" + phone.slice(1) : phone;
        showMsg("sch3x-contact-msg", true,
          "WhatsApp খুলছে — সেখানে পাঠান বাটন চাপলেই বার্তা পৌঁছে যাবে।");
        window.open("https://wa.me/" + wa + "?text=" + encodeURIComponent(text),
          "_blank", "noopener");
      } else if (email) {
        showMsg("sch3x-contact-msg", true,
          "ইমেইল খুলছে — সেখানে পাঠান বাটন চাপলেই বার্তা পৌঁছে যাবে।");
        location.href = "mailto:" + email + "?subject="
          + encodeURIComponent("ওয়েবসাইট থেকে বার্তা")
          + "&body=" + encodeURIComponent(text);
      } else {
        showMsg("sch3x-contact-msg", false,
          "বার্তা পাঠানোর নম্বর এখনো দেওয়া নেই। সরাসরি অফিসে যোগাযোগ করুন।");
      }
    };
  }
  // ---------- স্কুল টেমপ্লেট ৪: বিদ্যানিকেতন ধাঁচ (প্রিভিউর হুবহু) ----------
  // preview-school-biddyaniketan.html-এর সাজ ও অংশের ক্রম: বাঁয়ে
  // মূল কলাম (হিরো ছবির উপরে শিরোনাম + পরিসংখ্যান, স্বাগতম কার্ড,
  // শ্রেণি কার্ড, শিক্ষক কার্ড, গ্যালারি, ভর্তি CTA), ডানে সাইডবার
  // (নোটিশ বোর্ড, প্রধান শিক্ষকের বাণী, গুরুত্বপূর্ণ লিংক, যোগাযোগ)।
  // সব তথ্য আসল ডেটা থেকে; খালি অংশ দেখানো হয় না; সাজান পেজের
  // site_sections সুইচ secOn() দিয়ে এখানেই মানা হয়। স্কুলের
  // লেবেলই শুধু (শ্রেণি/প্রধান শিক্ষক); জামাত/মুহতামিম/যাকাত/দান/
  // নামাজের কথা নেই। ভর্তি/লগইন মোডাল প্রিভিউর মতোই, তবে ফর্ম
  // আসল কাজের: ভর্তি submit_admission-এ, লগইন এক ঘরে app_login-এ।
  const SCH4X_P = {
    mega: `<path d="m3 11 18-5v12L3 14v-3z"/><path d="M11.6 16.8a3 3 0 1 1-5.8-1.6"/>`,
    check: `<path d="M20 6 9 17l-5-5"/>`,
    book: `<path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/>`,
    pencil: `<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4Z"/>`,
    globe: `<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a15 15 0 0 1 0 18M12 3a15 15 0 0 0 0 18"/>`,
    flask: `<path d="M9 3h6M10 3v6L4.5 19a2 2 0 0 0 1.8 3h11.4a2 2 0 0 0 1.8-3L14 9V3"/><path d="M7 15h10"/>`,
    bank: `<path d="M3 21h18M5 21V8l7-5 7 5v13"/><path d="M9 21v-6h6v6"/>`,
    medal: `<circle cx="12" cy="9" r="6"/><path d="m8.5 14-2 7 5.5-3 5.5 3-2-7"/>`,
    chat: `<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>`,
    link: `<path d="M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7"/><path d="M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7"/>`,
    pin: `<path d="M20 10c0 6-8 12-8 12S4 16 4 10a8 8 0 0 1 16 0z"/><circle cx="12" cy="10" r="3"/>`,
    mobile: `<rect x="7" y="2" width="10" height="20" rx="2"/><path d="M12 18h.01"/>`,
    mail: `<rect x="2" y="4" width="20" height="16" rx="2"/><path d="m22 7-10 6L2 7"/>`,
    clock: `<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 3"/>`,
    phone: `<path d="M22 16.9v3a2 2 0 0 1-2.2 2 19.8 19.8 0 0 1-8.6-3.1 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.13.96.36 1.9.7 2.8a2 2 0 0 1-.45 2.1L8.1 9.9a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-.45c.9.34 1.84.57 2.8.7A2 2 0 0 1 22 16.9z"/>`,
    fb: `<path d="M18 2h-3a5 5 0 0 0-5 5v3H7v4h3v8h4v-8h3l1-4h-4V7a1 1 0 0 1 1-1h3z"/>`,
    yt: `<rect x="2" y="5" width="20" height="14" rx="4"/><path d="m10 9 5 3-5 3z"/>`,
    user: `<path d="M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/>`,
    cal: `<rect x="3" y="4" width="18" height="18" rx="2"/><path d="M16 2v4M8 2v4M3 10h18"/>`,
    chev: `<path d="m9 6 6 6-6 6"/>`,
    arrow: `<path d="M5 12h14M13 6l6 6-6 6"/>`,
    x: `<path d="M18 6 6 18M6 6l12 12"/>`,
  };
  function sch4xIcon(path, sw) {
    return `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${sw || 1.9}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${path}</svg>`;
  }
  // নোটিশের ধরন (স্কুলের ভাষায়; দান/যাকাতের লেবেল কখনো নয়)
  function sch4xNoticeCat(n) {
    const given = cleanText(n.category || n.category_name || "");
    if (given && !/জামাত|মুহতামিম|যাকাত|দান|নামাজ/.test(given)) return given;
    const t = String(n.title || "") + " " + String(n.body || "");
    const rules = [
      [/ভর্তি/, "ভর্তি সংক্রান্ত"], [/বৃত্তি/, "বৃত্তি সংক্রান্ত"],
      [/পরীক্ষা|ফলাফল/, "পরীক্ষা সংক্রান্ত"], [/ছুটি|বন্ধ/, "ছুটি সংক্রান্ত"],
      [/ফি|বেতন/, "ফি সংক্রান্ত"], [/রুটিন|ক্লাস|পাঠ/, "পাঠ সংক্রান্ত"],
      [/ক্রীড়া|খেলা|অনুষ্ঠান|প্রতিযোগিতা/, "অনুষ্ঠান সংক্রান্ত"],
      [/সভা|মিটিং|অভিভাবক/, "সভা সংক্রান্ত"],
    ];
    const hit = rules.find(([re]) => re.test(t));
    return hit ? hit[1] : "সাধারণ নোটিশ";
  }
  function sch4xToast(msg) {
    const t = document.getElementById("sch4x-toast");
    if (!t) return;
    t.textContent = msg;
    t.classList.add("show");
    clearTimeout(t._timer);
    t._timer = setTimeout(() => t.classList.remove("show"), 3200);
  }
  // ভর্তি + অভিভাবক লগইন + গ্যালারি লাইটবক্স মোডাল (প্রিভিউর হুবহু)
  function sch4xModalsHtml() {
    const s = settings();
    const classes = (site && site.classes) || [];
    const deps = (s.departments || "").split("\n").map((x) => x.trim()).filter(Boolean);
    const classOptions = classes.length
      ? classes.map((c) => `<option value="${esc(c.id)}">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</option>`).join("")
      : deps.map((x) => `<option value="${esc(x)}">${esc(x)}</option>`).join("");
    const closeBtn = `<button class="sch4x-close-x" type="button" data-sch4x-close aria-label="বন্ধ করুন">${sch4xIcon(SCH4X_P.x, 2.2)}</button>`;
    return `
    <div class="sch4x-overlay" id="sch4x-admission-modal" role="dialog" aria-modal="true" aria-labelledby="sch4x-admission-title">
      <div class="sch4x-modal">
        <div class="sch4x-modal-head"><h3 id="sch4x-admission-title">অনলাইন ভর্তি আবেদন</h3>${closeBtn}</div>
        <div class="sch4x-modal-body">
          <form id="sch4x-admission-form" novalidate>
            <p class="sch4x-hint">${esc(cleanText(s.admission_info)
              || "নিচের তথ্যগুলো পূরণ করে আবেদন জমা দিন।").slice(0, 160)}</p>
            <div class="sch4x-field">
              <label for="sch4x-stu-name">শিক্ষার্থীর নাম *</label>
              <input id="sch4x-stu-name" name="student_name" type="text" autocomplete="name" placeholder="যেমন: মো. আরিফুল ইসলাম">
              <div class="sch4x-err">শিক্ষার্থীর নাম লিখুন।</div>
            </div>
            <div class="sch4x-field">
              <label for="sch4x-stu-class">যে শ্রেণিতে ভর্তি হতে চান *</label>
              <select id="sch4x-stu-class" name="class_id">
                <option value="">শ্রেণি নির্বাচন করুন</option>${classOptions}
              </select>
              <div class="sch4x-err">একটি শ্রেণি নির্বাচন করুন।</div>
            </div>
            <div class="sch4x-field">
              <label for="sch4x-guard-name">অভিভাবকের নাম *</label>
              <input id="sch4x-guard-name" name="guardian_name" type="text" placeholder="পিতা/মাতা/অভিভাবকের নাম">
              <div class="sch4x-err">অভিভাবকের নাম লিখুন।</div>
            </div>
            <div class="sch4x-field">
              <label for="sch4x-guard-mobile">অভিভাবকের মোবাইল নম্বর *</label>
              <input id="sch4x-guard-mobile" name="guardian_mobile" type="tel" inputmode="tel" autocomplete="tel" placeholder="01XXXXXXXXX">
              <div class="sch4x-err">সঠিক ১১ ডিজিটের মোবাইল নম্বর দিন (01 দিয়ে শুরু)।</div>
            </div>
            <div class="sch4x-field">
              <label for="sch4x-stu-addr">বর্তমান ঠিকানা</label>
              <textarea id="sch4x-stu-addr" name="address" rows="2" placeholder="গ্রাম/মহল্লা, উপজেলা, জেলা"></textarea>
            </div>
            <button class="sch4x-btn sch4x-btn-amber" type="submit">আবেদন জমা দিন</button>
          </form>
          <div class="sch4x-success" id="sch4x-admission-success" hidden>
            <div class="sch4x-success-ic">${sch4xIcon(SCH4X_P.check, 2.4)}</div>
            <h4>আবেদন সফলভাবে জমা হয়েছে</h4>
            <p id="sch4x-admission-success-text">ধন্যবাদ! বিদ্যালয় অফিস থেকে শীঘ্রই আপনার মোবাইলে যোগাযোগ করা হবে।</p>
            <div id="sch4x-app-no-wrap" hidden><span class="sch4x-app-no" id="sch4x-app-no"></span></div>
            <button class="sch4x-btn sch4x-btn-teal" type="button" data-sch4x-close>ঠিক আছে</button>
          </div>
        </div>
      </div>
    </div>
    <div class="sch4x-overlay" id="sch4x-login-modal" role="dialog" aria-modal="true" aria-labelledby="sch4x-login-title">
      <div class="sch4x-modal">
        <div class="sch4x-modal-head"><h3 id="sch4x-login-title">লগইন</h3>${closeBtn}</div>
        <div class="sch4x-modal-body">
          <form id="sch4x-login-form" novalidate>
            <p class="sch4x-hint">ব্যবহারকারীর নাম অথবা মোবাইল নম্বর ও পাসওয়ার্ড দিয়ে লগইন করুন।</p>
            <div class="sch4x-field">
              <label for="sch4x-login-mobile">ব্যবহারকারীর নাম অথবা মোবাইল নম্বর *</label>
              <input id="sch4x-login-mobile" name="mobile" type="text" autocomplete="username" placeholder="ব্যবহারকারীর নাম অথবা মোবাইল নম্বর">
              <div class="sch4x-err">ব্যবহারকারীর নাম অথবা মোবাইল নম্বর দিন।</div>
            </div>
            <div class="sch4x-field">
              <label for="sch4x-login-pass">পাসওয়ার্ড *</label>
              <input id="sch4x-login-pass" name="pin" type="password" autocomplete="current-password" placeholder="আপনার পাসওয়ার্ড">
              <div class="sch4x-err">কমপক্ষে ৪ অক্ষরের পাসওয়ার্ড দিন।</div>
            </div>
            <button class="sch4x-btn sch4x-btn-teal" type="submit">লগইন করুন</button>
          </form>
        </div>
      </div>
    </div>
    <div class="sch4x-overlay" id="sch4x-lightbox" role="dialog" aria-modal="true" aria-label="ছবি বড় করে দেখুন">
      <div class="sch4x-modal sch4x-lightbox-modal">
        <div class="sch4x-modal-head"><h3 id="sch4x-lightbox-caption"></h3>${closeBtn}</div>
        <div class="sch4x-lightbox-gap"></div>
        <img id="sch4x-lightbox-img" alt="">
      </div>
    </div>`;
  }
  function sch4xWireModals() {
    let lastFocus = null;
    const open = (id) => {
      const m = document.getElementById(id);
      if (!m) return;
      // আবার খুললে ফর্ম নতুন করে (আগের সাফল্যের পর্দা থাকবে না)
      const form = m.querySelector("form");
      if (form) {
        form.reset();
        form.hidden = false;
        m.querySelectorAll(".sch4x-field.invalid")
          .forEach((f) => f.classList.remove("invalid"));
      }
      const success = m.querySelector(".sch4x-success");
      if (success) success.hidden = true;
      lastFocus = document.activeElement;
      m.classList.add("open");
      document.body.style.overflow = "hidden";
      const first = m.querySelector("input, select, textarea, button:not(.sch4x-close-x)");
      if (first) setTimeout(() => first.focus(), 60);
    };
    const close = (m) => {
      m.classList.remove("open");
      document.body.style.overflow = "";
      if (lastFocus && lastFocus.focus) lastFocus.focus();
    };
    document.querySelectorAll("[data-sch4x-open]").forEach((b) => {
      b.onclick = () => {
        const nav = document.getElementById("nav-links");
        if (nav) nav.classList.remove("open");
        const burger = document.getElementById("nav-burger");
        if (burger) burger.setAttribute("aria-expanded", "false");
        open(b.dataset.sch4xOpen);
      };
    });
    document.querySelectorAll(".sch4x-overlay").forEach((ov) => {
      ov.onclick = (e) => {
        if (e.target === ov || e.target.closest("[data-sch4x-close]")) close(ov);
      };
    });
    document.onkeydown = (e) => {
      if (e.key === "Escape") {
        document.querySelectorAll(".sch4x-overlay.open").forEach(close);
      }
    };
    document.querySelectorAll("[data-sch4x-lightbox]").forEach((item) => {
      item.onclick = () => {
        const img = document.getElementById("sch4x-lightbox-img");
        const cap = document.getElementById("sch4x-lightbox-caption");
        if (img) {
          const thumb = item.querySelector("img");
          img.src = item.dataset.sch4xLightbox || (thumb ? thumb.src : "");
          img.alt = item.dataset.sch4xCaption || "";
        }
        if (cap) cap.textContent = item.dataset.sch4xCaption || "";
        open("sch4x-lightbox");
      };
    });
    // যাচাই: বাংলা সংখ্যাও চলবে (প্রিভিউর মতো)
    const toEn = (v) => String(v || "")
      .replace(/[০-৯]/g, (d) => "০১২৩৪৫৬৭৮৯".indexOf(d))
      .replace(/[\s-]/g, "");
    const validMobile = (v) => /^01[3-9]\d{8}$/.test(toEn(v));
    const setValid = (input, ok) => {
      const f = input.closest(".sch4x-field");
      if (f) f.classList.toggle("invalid", !ok);
      return ok;
    };
    document.querySelectorAll(".sch4x-field input, .sch4x-field select")
      .forEach((el) => {
        el.addEventListener("input", () => {
          const f = el.closest(".sch4x-field");
          if (f) f.classList.remove("invalid");
        });
        el.addEventListener("change", () => {
          const f = el.closest(".sch4x-field");
          if (f) f.classList.remove("invalid");
        });
      });
    const admForm = document.getElementById("sch4x-admission-form");
    if (admForm) admForm.onsubmit = async (e) => {
      e.preventDefault();
      const nameEl = document.getElementById("sch4x-stu-name");
      const clsEl = document.getElementById("sch4x-stu-class");
      const guardEl = document.getElementById("sch4x-guard-name");
      const mobEl = document.getElementById("sch4x-guard-mobile");
      const hasClassOptions = clsEl.options.length > 1;
      let ok = true;
      ok = setValid(nameEl, nameEl.value.trim().length >= 3) && ok;
      ok = setValid(clsEl, !hasClassOptions || clsEl.value !== "") && ok;
      ok = setValid(guardEl, guardEl.value.trim().length >= 3) && ok;
      ok = setValid(mobEl, validMobile(mobEl.value)) && ok;
      if (!ok) {
        sch4xToast("অনুগ্রহ করে লাল চিহ্নিত ঘরগুলো ঠিক করে পূরণ করুন।");
        return;
      }
      const name = nameEl.value.trim();
      const clsVal = clsEl.value;
      const clsText = clsEl.selectedIndex > 0
        ? clsEl.options[clsEl.selectedIndex].text : "";
      const mobile = toEn(mobEl.value);
      const btn = admForm.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "জমা হচ্ছে…";
      try {
        const classes = (site && site.classes) || [];
        const r = await API.rpc("submit_admission", {
          p_slug: API.slug,
          p: {
            student_name: name,
            class_id: classes.some((c) => String(c.id) === clsVal) ? clsVal : null,
            class_name: clsText || clsVal,
            guardian_name: guardEl.value.trim(),
            guardian_mobile: mobile,
            address: document.getElementById("sch4x-stu-addr").value.trim(),
          },
        });
        document.getElementById("sch4x-admission-success-text").textContent =
          name + (clsText ? " (" + clsText + ")" : "") +
          "-এর আবেদন গ্রহণ করা হয়েছে। বিদ্যালয় অফিস থেকে শীঘ্রই " +
          bnDigits(mobile) + " নম্বরে যোগাযোগ করা হবে।";
        const noWrap = document.getElementById("sch4x-app-no-wrap");
        if (r && r.id) {
          document.getElementById("sch4x-app-no").textContent =
            "আবেদন নম্বর: " + String(r.id).slice(0, 8).toUpperCase();
          noWrap.hidden = false;
        } else {
          noWrap.hidden = true;
        }
        admForm.hidden = true;
        document.getElementById("sch4x-admission-success").hidden = false;
      } catch (err) {
        sch4xToast(err.message || "আবেদন জমা হয়নি। আবার চেষ্টা করুন।");
      } finally {
        btn.disabled = false; btn.textContent = "আবেদন জমা দিন";
      }
    };
    const loginForm = document.getElementById("sch4x-login-form");
    if (loginForm) loginForm.onsubmit = async (e) => {
      e.preventDefault();
      const mobEl = document.getElementById("sch4x-login-mobile");
      const passEl = document.getElementById("sch4x-login-pass");
      let ok = true;
      ok = setValid(mobEl, mobEl.value.trim().length >= 3) && ok;
      ok = setValid(passEl, passEl.value.length >= 4) && ok;
      if (!ok) {
        sch4xToast("ব্যবহারকারীর নাম/মোবাইল নম্বর ও পাসওয়ার্ড ঠিক করে দিন।");
        return;
      }
      const btn = loginForm.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "লগইন হচ্ছে…";
      try {
        const ov = document.getElementById("sch4x-login-modal");
        if (ov) close(ov);
        await templateFormLogin(mobEl.value.trim().replace(/[০-৯]/g, (d) => "০১২৩৪৫৬৭৮৯".indexOf(d)), passEl.value.trim());
      } catch (err) {
        sch4xToast(err.message || "লগইন হয়নি। আবার চেষ্টা করুন।");
      } finally {
        btn.disabled = false; btn.textContent = "লগইন করুন";
      }
    };
  }
  function pageHomeSchool4() {
    const d = schoolHomeData(), s = d.s;
    const phone = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
    const email = s.email && !/^demo@/i.test(s.email) ? s.email : "";
    const galleryPhotos = galleryItems();
    const heroPhoto = d.photos.length ? d.photos[0] : null;
    const secHead = (title) => `<div class="sch4x-sec-head"><span class="sch4x-dot"></span><h2>${title}</h2></div>`;
    const initial = (name) => String(name || "").trim()
      .replace(/^(মো\.|মোঃ|মোহাম্মদ|মুহাম্মদ)\s*/, "").charAt(0);
    // পরিসংখ্যান: প্রিভিউর ক্রমে, শুধু আসল সংখ্যা; ঘর না থাকলে বসে না
    const stuCount = Number(s.student_count || s.total_students ||
      s.students_count || (site && site.student_count) || 0);
    const passRate = s.pass_rate || s.ssc_pass_rate || "";
    const estYear = Number(s.established_year || s.founded_year || s.established || 0);
    const stats = [
      estYear > 1900 && estYear <= new Date().getFullYear()
        ? [bnDigits(new Date().getFullYear() - estYear), "বছরের ঐতিহ্য"] : null,
      stuCount > 0 ? [bnDigits(stuCount.toLocaleString("en-US")), "শিক্ষার্থী"] : null,
      d.teachers.length ? [bnDigits(d.teachers.length) + " জন", "অভিজ্ঞ শিক্ষক"] : null,
      passRate ? [bnDigits(String(passRate).replace(/%$/, "")) + "%", "এসএসসি পাসের হার"] : null,
      d.classes.length ? [bnDigits(d.classes.length), "শ্রেণি"] : null,
      d.deps.length ? [bnDigits(d.deps.length), "বিভাগ"] : null,
    ].filter(Boolean).slice(0, 4);
    // স্বাগতম কার্ড: সম্পর্কে লেখা + সুবিধার তালিকা (ডেটা থাকলে) + ছবি
    const aboutParas = cleanText(s.about).split(/\n+/)
      .map((x) => x.trim()).filter(Boolean).slice(0, 3);
    const featRaw = s.facilities || s.features || s.about_features || "";
    const features = (Array.isArray(featRaw) ? featRaw
      : String(featRaw).split(/\n|,/))
      .map((x) => cleanText(x)).filter(Boolean).slice(0, 6);
    const welcomePhoto = d.photos.length > 1 ? d.photos[1] : null;
    const showWelcome = secOn("about") && (aboutParas.length || features.length);
    // শ্রেণি কার্ড: একই শ্রেণির শাখাগুলো এক কার্ডে
    const classGroups = [];
    d.classes.forEach((c) => {
      let g = classGroups.find((x) => x.name === c.name);
      if (!g) { g = { name: c.name, sections: [] }; classGroups.push(g); }
      if (c.section) g.sections.push(c.section);
    });
    const classIcons = [SCH4X_P.book, SCH4X_P.pencil, SCH4X_P.globe,
      SCH4X_P.flask, SCH4X_P.bank, SCH4X_P.medal];
    const classIcon = (name, i) => /দশম|SSC|এসএসসি/i.test(name) ? SCH4X_P.medal
      : /নবম/.test(name) ? SCH4X_P.flask : classIcons[i % classIcons.length];
    const classCards = classGroups.length
      ? classGroups.map((g, i) => [g.name, classIcon(g.name, i),
          "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে যত্নসহকারে পাঠদান করা হয়।" +
          (g.sections.length > 1
            ? " " + bnDigits(g.sections.length) + "টি শাখা রয়েছে।"
            : g.sections.length ? " শাখা: " + g.sections[0] + "।" : "")])
      : d.deps.map((x, i) => [x, classIcon(x, i),
          "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে যত্নসহকারে পাঠদান করা হয়।"]);
    const showClasses = secOn("departments") && classCards.length;
    const teacherCard = (t) => {
      const qual = cleanText(t.qualification || t.education || "");
      const exp = cleanText(t.experience || "");
      const meta = [qual, exp].filter(Boolean).join(" · ");
      return `<article class="sch4x-card sch4x-teacher">
        ${t.photo_data
          ? `<img class="sch4x-avatar teacher-photo" src="${esc(safeImgUrl(t.photo_data))}" alt="" loading="lazy">`
          : teacherLazyAttrs(t)
          ? `<img class="sch4x-avatar teacher-photo" src="${PHOTO_PLACEHOLDER}" alt="" loading="lazy"${teacherLazyAttrs(t)}>`
          : `<div class="sch4x-avatar" aria-hidden="true">${esc(initial(t.name))}</div>`}
        <h3>${esc(t.name)}</h3>
        ${t.designation ? `<div class="sch4x-teacher-sub">${esc(t.designation)}</div>` : ""}
        ${meta ? `<p>${esc(meta)}</p>` : ""}
      </article>`;
    };
    const showNotices = secOn("notices") && moduleOn("notices") && d.notices.length;
    const noticeItem = (n) => {
      const dt = new Date(n.notice_date || n.created_at || Date.now());
      return `<li>
        <div class="sch4x-date-badge"><b>${bnDigits(String(dt.getDate()).padStart(2, "0"))}</b><span>${esc(MONTH_BN[dt.getMonth()] || "")}</span></div>
        <div><a href="#/notices">${esc(n.title)}</a><small>${esc(sch4xNoticeCat(n))}</small></div>
      </li>`;
    };
    const showPrincipal = secOn("principal") && d.principalName && d.principalText;
    const principalMsg = d.principalText.length > 320
      ? d.principalText.slice(0, 320).trim() + "…" : d.principalText;
    const quickLinks = [
      [SCH4X_P.pencil, "অনলাইন ভর্তি আবেদন", null, "sch4x-admission-modal"],
      [SCH4X_P.medal, "পরীক্ষার ফলাফল", "#/academic", null],
      [SCH4X_P.cal, "ক্লাস রুটিন", "#/academic", null],
      [SCH4X_P.user, "লগইন", null, "sch4x-login-modal"],
      [SCH4X_P.clock, "ছুটির তালিকা", "#/notices", null],
    ];
    const cinfo = [
      s.address ? [SCH4X_P.pin, "ঠিকানা", esc(cleanText(s.address))] : null,
      phone ? [SCH4X_P.mobile, "মোবাইল",
        `<a href="tel:${esc(phone)}">${esc(s.phone)}</a>`] : null,
      email ? [SCH4X_P.mail, "ইমেইল",
        `<a href="mailto:${esc(email)}">${esc(email)}</a>`] : null,
      s.office_hours ? [SCH4X_P.clock, "অফিস সময়", esc(s.office_hours)] : null,
      s.facebook_url ? [SCH4X_P.fb, "Facebook",
        `<a href="${esc(safeUrl(s.facebook_url))}" target="_blank" rel="noopener">Facebook পেজ</a>`] : null,
      s.youtube_url ? [SCH4X_P.yt, "YouTube",
        `<a href="${esc(safeUrl(s.youtube_url))}" target="_blank" rel="noopener">YouTube চ্যানেল</a>`] : null,
      s.map_url ? [SCH4X_P.pin, "মানচিত্র",
        `<a href="${esc(safeUrl(s.map_url))}" target="_blank" rel="noopener">মানচিত্রে দেখুন</a>`] : null,
    ].filter(Boolean);
    const showContact = secOn("contact") && cinfo.length;
    shell(`${schAlerts()}
    <div class="wrap sch4x-layout">
      <div class="sch4x-main-col">
        <div class="sch4x-card sch4x-hero">
          <div class="sch4x-hero-fig${heroPhoto ? "" : " sch4x-hero-plain"}">
            ${heroPhoto ? `<img src="${esc(safeImgUrl(heroPhoto.src))}" alt="${esc(heroPhoto.caption || s.name || "")}"${lazyPhotoAttrs(heroPhoto)}>` : ""}
            <div class="sch4x-hero-cap">
              <h1>${esc(heroTitle("জ্ঞান, শৃঙ্খলা ও মানবিকতায় গড়ে উঠুক প্রতিটি শিক্ষার্থী"))}</h1>
              <p>${esc(heroText("মানসম্মত শিক্ষা, শৃঙ্খলা ও নৈতিক মূল্যবোধে শিক্ষার্থীদের গড়ে তোলাই আমাদের অঙ্গীকার।").slice(0, 220))}</p>
              <div class="sch4x-hero-btns">
                <button class="sch4x-btn sch4x-btn-amber" type="button" data-sch4x-open="sch4x-admission-modal">অনলাইনে ভর্তি আবেদন করুন</button>
                <a class="sch4x-btn sch4x-btn-outline" href="#/about">আমাদের সম্পর্কে জানুন</a>
              </div>
            </div>
          </div>
          ${stats.length ? `<div class="sch4x-stats sch4x-stats-${stats.length}">
            ${stats.map(([n, l]) => `<div class="sch4x-stat"><b>${esc(n)}</b><span>${esc(l)}</span></div>`).join("")}
          </div>` : ""}
        </div>

        ${showWelcome ? `<section class="sch4x-block">
          ${secHead(esc(s.name || "আমাদের বিদ্যালয়") + "-এ স্বাগতম")}
          <div class="sch4x-card sch4x-welcome">
            <div class="sch4x-welcome-grid${welcomePhoto ? "" : " sch4x-welcome-single"}">
              <div>
                ${aboutParas.map((x) => `<p>${esc(x)}</p>`).join("")}
                ${features.length ? `<ul class="sch4x-features">${features.map((f) =>
                  `<li>${sch4xIcon(SCH4X_P.check, 2.2)}${esc(f)}</li>`).join("")}</ul>` : ""}
              </div>
              ${welcomePhoto ? `<img src="${esc(safeImgUrl(welcomePhoto.src))}" alt="${esc(welcomePhoto.caption || s.name || "")}" loading="lazy">` : ""}
            </div>
          </div>
        </section>` : ""}

        ${showClasses ? `<section class="sch4x-block">
          ${secHead(classGroups.length ? "শ্রেণিসমূহ" : "বিভাগসমূহ")}
          <div class="sch4x-class-grid">
            ${classCards.map(([t, icon, x]) => `<article class="sch4x-card sch4x-class-card">
              <div class="sch4x-class-ic">${sch4xIcon(icon, 1.8)}</div>
              <h3>${esc(t)}</h3><p>${esc(x)}</p>
            </article>`).join("")}
          </div>
        </section>` : ""}

        ${secOn("teachers") && d.teachers.length ? `<section class="sch4x-block">
          ${secHead("শিক্ষকবৃন্দ")}
          <div class="sch4x-teacher-grid">${d.teachers.slice(0, 8).map(teacherCard).join("")}</div>
        </section>` : ""}

        ${secOn("gallery") && moduleOn("gallery") && galleryPhotos.length ? `<section class="sch4x-block">
          ${secHead("গ্যালারি")}
          <div class="sch4x-gallery">
            ${galleryPhotos.slice(0, 4).map((ph) => `<button class="sch4x-g-item" type="button" data-sch4x-lightbox="" data-sch4x-caption="${esc(ph.caption || "")}">
              <img src="${esc(safeImgUrl(ph.src))}" alt="${esc(ph.caption || "")}" loading="lazy"${lazyPhotoAttrs(ph)}>
              ${ph.caption ? `<figcaption>${esc(ph.caption)}</figcaption>` : ""}
            </button>`).join("")}
          </div>
        </section>` : ""}

        <div class="sch4x-cta">
          <div>
            <h2>ভর্তি চলছে</h2>
            <p>${esc(cleanText(s.admission_info)
              || "অনলাইনে ভর্তি আবেদন করুন, অফিস থেকে যোগাযোগ করা হবে।").slice(0, 160)}</p>
          </div>
          <button class="sch4x-btn sch4x-btn-amber" type="button" data-sch4x-open="sch4x-admission-modal">ভর্তি আবেদন করুন</button>
        </div>
      </div>

      <aside class="sch4x-aside">
        ${showNotices ? `<div class="sch4x-card sch4x-side-card">
          <div class="sch4x-side-head">${sch4xIcon(SCH4X_P.mega)}<h3>নোটিশ বোর্ড</h3></div>
          <div class="sch4x-side-body">
            <ul class="sch4x-notice-list">${d.notices.slice(0, 4).map(noticeItem).join("")}</ul>
            <a class="sch4x-all-link" href="#/notices">সব নোটিশ দেখুন ${sch4xIcon(SCH4X_P.arrow, 2.2)}</a>
          </div>
        </div>` : ""}

        ${showPrincipal ? `<div class="sch4x-card sch4x-side-card">
          <div class="sch4x-side-head">${sch4xIcon(SCH4X_P.chat)}<h3>প্রধান শিক্ষকের বাণী</h3></div>
          <div class="sch4x-side-body sch4x-principal">
            ${d.principalPhoto
              ? `<img class="sch4x-avatar sch4x-avatar-lg teacher-photo" src="${esc(safeImgUrl(d.principalPhoto))}" alt="${esc(d.principalName)}" loading="lazy">`
              : `<div class="sch4x-avatar sch4x-avatar-lg" aria-hidden="true">${esc(initial(d.principalName))}</div>`}
            <h4>${esc(d.principalName)}</h4>
            <div class="sch4x-principal-role">${esc(d.principalDesignation)}</div>
            <blockquote>“${esc(principalMsg)}”</blockquote>
          </div>
        </div>` : ""}

        <div class="sch4x-card sch4x-side-card">
          <div class="sch4x-side-head">${sch4xIcon(SCH4X_P.link)}<h3>গুরুত্বপূর্ণ লিংক</h3></div>
          <ul class="sch4x-quick-links">${quickLinks.map(([icon, label, href, openId]) => `
            <li>${openId
              ? `<button type="button" data-sch4x-open="${openId}">${sch4xIcon(icon)}${label}<span class="sch4x-chev">${sch4xIcon(SCH4X_P.chev, 2.2)}</span></button>`
              : `<a href="${href}">${sch4xIcon(icon)}${label}<span class="sch4x-chev">${sch4xIcon(SCH4X_P.chev, 2.2)}</span></a>`}</li>`).join("")}
          </ul>
        </div>

        ${showContact ? `<div class="sch4x-card sch4x-side-card">
          <div class="sch4x-side-head">${sch4xIcon(SCH4X_P.phone)}<h3>যোগাযোগ</h3></div>
          <div class="sch4x-side-body">
            <ul class="sch4x-contact-list">${cinfo.map(([icon, h, x]) => `
              <li>${sch4xIcon(icon)}<div><b>${h}</b><span>${x}</span></div></li>`).join("")}
            </ul>
          </div>
        </div>` : ""}
      </aside>
    </div>`, publicNav("#/"));
  }
  // টেমপ্লেট ৫: আলোকবর্তিকা ধাঁচ — প্রিভিউর হুবহু সাজ ও অংশের
  // ক্রম (সরু ১০০০px কলাম, গাঢ় ইনডিগো + গোলাপি, পিল বোতাম):
  // eyebrow পিলসহ হিরো (৫২px শিরোনাম, আন্ডারলাইন) + ছবি,
  // পরিসংখ্যান সারি, নোটিশ তালিকা, শ্রেণি সারি-তালিকা, প্রধান
  // শিক্ষকের প্যানেল (ছবিসহ), শিক্ষক সারি-তালিকা, গ্যালারি
  // স্ক্রল, ভর্তি + অভিভাবক অ্যাকাউন্ট ফর্ম, যোগাযোগ তথ্য +
  // বার্তা ফর্ম। সব তথ্য আসল ডেটা থেকে; খালি অংশ দেখানো হয়
  // না; সাজান পেজের site_sections সুইচ secOn() দিয়ে এখানেই
  // মানা হয়। স্কুলের লেবেলই শুধু (শ্রেণি/প্রধান শিক্ষক);
  // জামাত/মুহতামিম/যাকাত/দান/নামাজের কথা নেই। ফর্ম আসল
  // কাজের: ভর্তি submit_admission-এ, লগইন এক ঘরে app_login-এ,
  // বার্তা WhatsApp/ইমেইলে (নকল সাফল্য নয়)।
  function pageHomeSchool5() {
    const d = schoolHomeData(), s = d.s;
    const phone = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
    const email = s.email && !/^demo@/i.test(s.email) ? s.email : "";
    const heroPhoto = d.photos.length ? d.photos[0] : null;
    let galleryPhotos = galleryItems();
    if (heroPhoto && galleryPhotos.length > 1) {
      // step71: lazy ছবির src সব placeholder — id দিয়ে মেলাতে হবে
      galleryPhotos = galleryPhotos.filter((x) => heroPhoto.lazyId
        ? x.lazyId !== heroPhoto.lazyId : x.src !== heroPhoto.src);
    }
    const ic = (path) => `<svg viewBox="0 0 24 24" fill="none" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${path}</svg>`;
    const P = {
      spark: `<path d="M12 3l1.9 4.6L18.5 9l-4.6 1.4L12 15l-1.9-4.6L5.5 9l4.6-1.4z"/>`,
      book: `<path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20V4H6.5A2.5 2.5 0 0 0 4 6.5z"/><path d="M4 19.5A2.5 2.5 0 0 0 6.5 22H20v-5"/>`,
      globe: `<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18"/>`,
      flask: `<path d="M9 3h6M10 3v6L4.5 19a2 2 0 0 0 1.8 3h11.4a2 2 0 0 0 1.8-3L14 9V3"/>`,
      chart: `<path d="M12 20V10M18 20V4M6 20v-4"/>`,
      medal: `<circle cx="12" cy="9" r="6"/><path d="M8.5 14 7 22l5-3 5 3-1.5-8"/>`,
      monitor: `<rect x="3" y="4" width="18" height="13" rx="2"/><path d="M8 21h8M12 17v4"/>`,
      pin: `<path d="M12 21s-7-5.5-7-11a7 7 0 0 1 14 0c0 5.5-7 11-7 11z"/><circle cx="12" cy="10" r="2.6"/>`,
      phone: `<path d="M5 4h4l2 5-2.5 1.5a12 12 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2z"/>`,
      mail: `<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3 7 9 6 9-6"/>`,
      clock: `<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>`,
      fb: `<path d="M18 2h-3a5 5 0 0 0-5 5v3H7v4h3v8h4v-8h3l1-4h-4V7a1 1 0 0 1 1-1h3z"/>`,
      yt: `<rect x="2" y="5" width="20" height="14" rx="4"/><path d="m10 9 5 3-5 3z"/>`,
    };
    const secHead = (small, title, sub) => `<div class="sch5x-sec-head">
      <small>${small}</small><h2>${title}</h2>${sub ? `<p>${sub}</p>` : ""}</div>`;
    const initial = (name) => String(name || "").trim()
      .replace(/^(মো\.|মোঃ|মোহাম্মদ|মুহাম্মদ)\s*/, "").charAt(0);
    // হিরো শিরোনাম: প্রিভিউর লেখা হলে "আলো" আন্ডারলাইন, নিজের
    // শিরোনাম হলে শেষ শব্দে একই আন্ডারলাইন
    const heroTitleText = heroTitle(
      "প্রতিটি শিক্ষার্থীর ভেতরের আলো জ্বালিয়ে দেওয়াই আমাদের কাজ");
    const heroTitleHtml = (() => {
      const words = heroTitleText.split(/\s+/).filter(Boolean);
      if (words.length < 2) return esc(heroTitleText);
      const idx = words.includes("আলো") ? words.indexOf("আলো") : words.length - 1;
      return words.map((w, i) => i === idx ? `<em>${esc(w)}</em>` : esc(w)).join(" ");
    })();
    // পরিসংখ্যান: প্রিভিউর ক্রমে, শুধু আসল সংখ্যা; ঘর না থাকলে বসে না
    const stuCount = Number(s.student_count || s.total_students ||
      s.students_count || (site && site.student_count) || 0);
    const passRate = s.pass_rate || s.ssc_pass_rate || "";
    const estYear = Number(s.established_year || s.founded_year || s.established || 0);
    const stats = [
      stuCount > 0 ? [bnDigits(stuCount.toLocaleString("en-US")), "শিক্ষার্থী"] : null,
      d.teachers.length ? [bnDigits(d.teachers.length), "অভিজ্ঞ শিক্ষক"] : null,
      passRate ? [bnDigits(String(passRate).replace(/%$/, "")) + "%", "এসএসসি পাসের হার"] : null,
      estYear > 1900 && estYear <= new Date().getFullYear()
        ? [bnDigits(new Date().getFullYear() - estYear) + " বছর", "সেবার ঐতিহ্য"] : null,
      d.classes.length ? [bnDigits(d.classes.length), "শ্রেণি"] : null,
      d.deps.length ? [bnDigits(d.deps.length), "বিভাগ"] : null,
    ].filter(Boolean).slice(0, 4);
    const showNotices = secOn("notices") && moduleOn("notices") && d.notices.length;
    const noticeRow = (n) => {
      const dt = new Date(n.notice_date || n.created_at || Date.now());
      return `<div class="sch5x-notice">
        <div class="sch5x-ndate"><b>${bnDigits(String(dt.getDate()).padStart(2, "0"))}</b><span>${esc(MONTH_BN[dt.getMonth()] || "")}</span></div>
        <div><h3>${esc(n.title)}</h3>
        ${n.body ? `<p>${esc(cleanText(n.body)).slice(0, 180)}</p>` : ""}</div>
      </div>`;
    };
    // শ্রেণি সারি: একই শ্রেণির শাখাগুলো এক সারিতে, ট্যাগে শাখার সংখ্যা
    const classGroups = [];
    d.classes.forEach((c) => {
      let g = classGroups.find((x) => x.name === c.name);
      if (!g) { g = { name: c.name, sections: [] }; classGroups.push(g); }
      if (c.section) g.sections.push(c.section);
    });
    const classDesc = (name) => {
      const rules = [
        [/ষষ্ঠ/, "ভিত্তি গঠনের বছর — বাংলা, ইংরেজি ও গণিতে বিশেষ যত্ন"],
        [/সপ্তম/, "বিজ্ঞান ও তথ্যপ্রযুক্তিতে হাতে-কলমে শেখা শুরু"],
        [/অষ্টম/, "পরবর্তী ধাপের প্রস্তুতি ও বিভাগ বাছাইয়ের দিকনির্দেশনা"],
        [/নবম/, "বিজ্ঞান, মানবিক ও ব্যবসায় শিক্ষা বিভাগে পাঠদান"],
        [/দশম/, "এসএসসি প্রস্তুতি, মডেল টেস্ট ও বিশেষ কোচিং ক্লাস"],
      ];
      const hit = rules.find(([re]) => re.test(name));
      return hit ? hit[1] : "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে যত্নসহকারে পাঠদান করা হয়।";
    };
    const classIcons = [P.book, P.globe, P.flask, P.chart, P.medal, P.monitor];
    const classRows = classGroups.length
      ? classGroups.map((g, i) => [g.name, classDesc(g.name),
          g.sections.length > 1 ? bnDigits(g.sections.length) + " শাখা"
            : g.sections.length ? g.sections[0] : "",
          classIcons[i % classIcons.length]])
      : d.deps.map((x, i) => [x,
          "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে যত্নসহকারে পাঠদান করা হয়।", "",
          classIcons[i % classIcons.length]]);
    const showClasses = secOn("departments") && classRows.length;
    const classesTitle = classGroups.length > 1
      ? esc(classGroups[0].name) + " থেকে " + esc(classGroups[classGroups.length - 1].name)
      : classGroups.length ? esc(classGroups[0].name) : "বিভাগসমূহ";
    const classesSub = d.deps.length && classGroups.length
      ? esc(d.deps.join(", ")) + " — বিভাগগুলোতে পাঠদান করা হয়।"
      : "প্রতিটি শ্রেণিতে যত্নসহকারে পাঠদান করা হয়।";
    const showPrincipal = secOn("principal") && d.principalName && d.principalText;
    const teacherRow = (t) => {
      const sub = [t.designation, cleanText(t.subject || t.qualification || t.education || "")]
        .filter(Boolean).join(" · ");
      return `<div class="sch5x-row">
        ${t.photo_data
          ? `<img class="sch5x-avatar teacher-photo" src="${esc(safeImgUrl(t.photo_data))}" alt="" loading="lazy">`
          : teacherLazyAttrs(t)
          ? `<img class="sch5x-avatar teacher-photo" src="${PHOTO_PLACEHOLDER}" alt="" loading="lazy"${teacherLazyAttrs(t)}>`
          : `<span class="sch5x-avatar" aria-hidden="true">${esc(initial(t.name))}</span>`}
        <div><h3>${esc(t.name)}</h3>${sub ? `<p>${esc(sub)}</p>` : ""}</div>
      </div>`;
    };
    const classOptions5 = d.classes.length
      ? d.classes.map((c) => `<option value="${esc(c.id)}">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</option>`).join("")
      : d.deps.map((x) => `<option value="${esc(x)}">${esc(x)}</option>`).join("");
    const cinfo = [
      s.address ? [P.pin, "ঠিকানা", esc(cleanText(s.address))] : null,
      phone ? [P.phone, "ফোন",
        `<a href="tel:${esc(phone)}">${esc(s.phone)}</a>`] : null,
      email ? [P.mail, "ইমেইল",
        `<a href="mailto:${esc(email)}">${esc(email)}</a>`] : null,
      s.office_hours ? [P.clock, "অফিস সময়", esc(s.office_hours)] : null,
      s.facebook_url ? [P.fb, "Facebook",
        `<a href="${esc(safeUrl(s.facebook_url))}" target="_blank" rel="noopener">Facebook পেজ</a>`] : null,
      s.youtube_url ? [P.yt, "YouTube",
        `<a href="${esc(safeUrl(s.youtube_url))}" target="_blank" rel="noopener">YouTube চ্যানেল</a>`] : null,
      s.map_url ? [P.pin, "মানচিত্র",
        `<a href="${esc(safeUrl(s.map_url))}" target="_blank" rel="noopener">মানচিত্রে দেখুন</a>`] : null,
    ].filter(Boolean);
    const showContact = secOn("contact") && cinfo.length;
    shell(`${schAlerts()}
    <div class="wrap sch5x-wrap">
      <div class="sch5x-hero">
        <span class="sch5x-eyebrow">${ic(P.spark)}${bnDigits(new Date().getFullYear())} শিক্ষাবর্ষে ভর্তি চলছে</span>
        <h1>${heroTitleHtml}</h1>
        <p>${esc(heroText("যত্নশীল শিক্ষক, আধুনিক ল্যাব ও লাইব্রেরি, আর নিয়মিত অভিভাবক যোগাযোগ — মানসম্মত শিক্ষার নির্ভরযোগ্য ঠিকানা।").slice(0, 220))}</p>
        <div class="sch5x-hero-btns">
          <button class="sch5x-btn sch5x-btn-rose" type="button" data-sch5x-scroll="sch5x-admission">ভর্তির আবেদন করুন</button>
          ${showClasses
            ? `<button class="sch5x-btn" type="button" data-sch5x-scroll="sch5x-classes">শ্রেণিসমূহ দেখুন</button>`
            : `<a class="sch5x-btn" href="#/departments">শ্রেণিসমূহ দেখুন</a>`}
        </div>
        ${heroPhoto ? `<img src="${esc(safeImgUrl(heroPhoto.src))}" alt="${esc(heroPhoto.caption || s.name || "")}"${lazyPhotoAttrs(heroPhoto)}>` : ""}
      </div>

      ${stats.length ? `<div class="sch5x-stats sch5x-stats-${stats.length}">
        ${stats.map(([n, l]) => `<div class="sch5x-stat"><b>${esc(n)}</b><span>${esc(l)}</span></div>`).join("")}
      </div>` : ""}

      ${showNotices ? `<section class="sch5x-sec" id="sch5x-notice">
        ${secHead("নোটিশ বোর্ড", "সাম্প্রতিক নোটিশ")}
        <div>${d.notices.slice(0, 4).map(noticeRow).join("")}</div>
      </section>` : ""}

      ${showClasses ? `<section class="sch5x-sec" id="sch5x-classes">
        ${secHead(classGroups.length ? "শ্রেণিসমূহ" : "বিভাগসমূহ", classesTitle, classesSub)}
        <div class="sch5x-two">
          ${classRows.map(([t, x, tag, icon]) => `<div class="sch5x-row">
            <span class="sch5x-ic">${ic(icon)}</span>
            <div><h3>${esc(t)}</h3><p>${esc(x)}</p></div>
            ${tag ? `<span class="sch5x-tag">${esc(tag)}</span>` : ""}
          </div>`).join("")}
        </div>
      </section>` : ""}

      ${showPrincipal ? `<section class="sch5x-sec" id="sch5x-principal">
        <div class="sch5x-principal">
          ${d.principalPhoto
            ? `<img src="${esc(safeImgUrl(d.principalPhoto))}" alt="${esc(d.principalName)}" loading="lazy">`
            : `<div class="sch5x-principal-ava" aria-hidden="true">${esc(initial(d.principalName))}</div>`}
          <div>
            <div class="sch5x-sec-head sch5x-sec-head-tight"><small>প্রধান শিক্ষকের বাণী</small></div>
            <blockquote>“${esc(d.principalText)}”</blockquote>
            <div class="sch5x-who"><b>${esc(d.principalName)}</b>
              <span>${esc(d.principalDesignation)}${s.name ? ", " + esc(s.name) : ""}</span></div>
          </div>
        </div>
      </section>` : ""}

      ${secOn("teachers") && d.teachers.length ? `<section class="sch5x-sec" id="sch5x-teachers">
        ${secHead("শিক্ষকবৃন্দ", "আমাদের শিক্ষকমণ্ডলী",
          "বিষয়ভিত্তিক অভিজ্ঞ শিক্ষকদের তত্ত্বাবধানে প্রতিটি শ্রেণির পাঠদান পরিচালিত হয়।")}
        <div class="sch5x-two">${d.teachers.slice(0, 8).map(teacherRow).join("")}</div>
      </section>` : ""}

      ${secOn("gallery") && moduleOn("gallery") && galleryPhotos.length ? `<section class="sch5x-sec" id="sch5x-gallery">
        ${secHead("গ্যালারি", "বিদ্যালয় জীবনের ঝলক")}
        <div class="sch5x-gal">
          ${galleryPhotos.slice(0, 8).map((ph) => `<figure>
            <img src="${esc(safeImgUrl(ph.src))}" alt="${esc(ph.caption || "")}" loading="lazy"${lazyPhotoAttrs(ph)}>
            ${ph.caption ? `<figcaption>${esc(ph.caption)}</figcaption>` : ""}
          </figure>`).join("")}
        </div>
      </section>` : ""}

      <section class="sch5x-sec" id="sch5x-admission">
        ${secHead("ভর্তি ও অ্যাকাউন্ট", "অনলাইনে আবেদন করুন",
          esc(cleanText(s.admission_info)
            || "ফর্মটি পূরণ করলেই বিদ্যালয় অফিস থেকে ফোনে যোগাযোগ করা হবে। অভিভাবকরা নিজের অ্যাকাউন্টে সন্তানের হাজিরা, ফি ও ফলাফল দেখতে পারবেন।").slice(0, 220))}
        <div class="sch5x-forms">
          <form class="sch5x-card" id="sch5x-admission-form" novalidate>
            <h3>ভর্তির আবেদন ফর্ম</h3>
            <p>শিক্ষার্থীর তথ্য দিয়ে আবেদন জমা দিন।</p>
            <label for="sch5x-stu-name">শিক্ষার্থীর নাম</label>
            <input id="sch5x-stu-name" name="student_name" type="text" placeholder="যেমন: মোঃ আরিফ হোসেন" required autocomplete="name">
            ${classOptions5 ? `<label for="sch5x-stu-class">যে শ্রেণিতে ভর্তি হতে চায়</label>
            <select id="sch5x-stu-class" name="class_id">${classOptions5}</select>` : ""}
            <label for="sch5x-guard-name">অভিভাবকের নাম</label>
            <input id="sch5x-guard-name" name="guardian_name" type="text" placeholder="অভিভাবকের পূর্ণ নাম" required>
            <label for="sch5x-guard-mobile">অভিভাবকের মোবাইল নম্বর</label>
            <input id="sch5x-guard-mobile" name="guardian_mobile" type="tel" inputmode="tel" placeholder="01XXXXXXXXX" required autocomplete="tel">
            <button class="sch5x-btn sch5x-btn-rose" type="submit">আবেদন জমা দিন</button>
            <div class="sch5x-msg" id="sch5x-admission-msg" role="status"></div>
          </form>

          <form class="sch5x-card sch5x-card-soft" id="sch5x-account" novalidate>
            <h3>অ্যাকাউন্টে লগইন</h3>
            <p>ব্যবহারকারীর নাম অথবা মোবাইল নম্বর ও পিন দিয়ে লগইন করুন।</p>
            <label for="sch5x-login-mobile">ব্যবহারকারীর নাম অথবা মোবাইল নম্বর</label>
            <input id="sch5x-login-mobile" name="mobile" type="text" placeholder="ব্যবহারকারীর নাম অথবা মোবাইল নম্বর" required autocomplete="username">
            <label for="sch5x-login-pin">পিন নম্বর</label>
            <input id="sch5x-login-pin" name="pin" type="password" placeholder="••••" required autocomplete="current-password">
            <button class="sch5x-btn" type="submit">লগইন করুন</button>
            <div class="sch5x-msg" id="sch5x-login-msg" role="status"></div>
          </form>
        </div>
      </section>

      ${showContact ? `<section class="sch5x-sec" id="sch5x-contact">
        ${secHead("যোগাযোগ", "আমাদের সঙ্গে যোগাযোগ করুন")}
        <div class="sch5x-contact">
          <div class="sch5x-cinfo">
            ${cinfo.map(([icon, h, x]) => `<div>${ic(icon)}<div><b>${h}</b><span>${x}</span></div></div>`).join("")}
          </div>
          <form class="sch5x-card" id="sch5x-contact-form" novalidate>
            <h3>বার্তা পাঠান</h3>
            <p>যেকোনো জিজ্ঞাসা লিখে পাঠান, আমরা উত্তর দেব।</p>
            <label for="sch5x-c-name">আপনার নাম</label>
            <input id="sch5x-c-name" name="name" type="text" placeholder="পূর্ণ নাম" required autocomplete="name">
            <label for="sch5x-c-mobile">মোবাইল নম্বর</label>
            <input id="sch5x-c-mobile" name="phone" type="tel" inputmode="tel" placeholder="01XXXXXXXXX" required autocomplete="tel">
            <label for="sch5x-c-msg">বার্তা</label>
            <textarea id="sch5x-c-msg" name="message" rows="4" placeholder="আপনার বার্তা লিখুন..." required></textarea>
            <button class="sch5x-btn" type="submit">বার্তা পাঠান</button>
            <div class="sch5x-msg" id="sch5x-contact-msg" role="status"></div>
          </form>
        </div>
      </section>` : ""}
    </div>`, publicNav("#/"));
    // ফর্মগুলো আসল কাজের: ভর্তি submit_admission-এ, লগইন
    // এক ঘরে app_login-এ, বার্তা WhatsApp/ইমেইলে (নকল সাফল্য নয়)
    const validMobile = (v) =>
      /^01[3-9][0-9]{8}$/.test(String(v || "").replace(/[\s-]/g, ""));
    const showMsg = (id, ok, text) => {
      const el = document.getElementById(id);
      if (!el) return;
      el.className = "sch5x-msg " + (ok ? "ok" : "err");
      el.textContent = text;
    };
    const admForm = document.getElementById("sch5x-admission-form");
    if (admForm) admForm.onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(admForm);
      const name = String(f.get("student_name") || "").trim();
      const sel = document.getElementById("sch5x-stu-class");
      const clsVal = String(f.get("class_id") || "");
      const guardian = String(f.get("guardian_name") || "").trim();
      const mobile = String(f.get("guardian_mobile") || "").trim();
      if (!name || !guardian) {
        showMsg("sch5x-admission-msg", false,
          "অনুগ্রহ করে শিক্ষার্থী ও অভিভাবকের নাম লিখুন।"); return;
      }
      if (!validMobile(mobile)) {
        showMsg("sch5x-admission-msg", false,
          "সঠিক ১১ অঙ্কের মোবাইল নম্বর দিন (01 দিয়ে শুরু)।"); return;
      }
      const btn = admForm.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "জমা হচ্ছে…";
      try {
        await API.rpc("submit_admission", {
          p_slug: API.slug,
          p: {
            student_name: name,
            class_id: d.classes.some((c) => String(c.id) === clsVal) ? clsVal : null,
            class_name: sel && sel.selectedIndex >= 0
              ? sel.options[sel.selectedIndex].text : clsVal,
            guardian_name: guardian,
            guardian_mobile: mobile.replace(/[\s-]/g, ""),
            address: "",
          },
        });
        admForm.reset();
        showMsg("sch5x-admission-msg", true,
          "ধন্যবাদ! " + name + "-এর ভর্তির আবেদন জমা হয়েছে। বিদ্যালয় অফিস থেকে শীঘ্রই ফোনে যোগাযোগ করা হবে।");
      } catch (err) {
        showMsg("sch5x-admission-msg", false, err.message || "আবেদন জমা হয়নি। আবার চেষ্টা করুন।");
      } finally { btn.disabled = false; btn.textContent = "আবেদন জমা দিন"; }
    };
    const loginForm = document.getElementById("sch5x-account");
    if (loginForm) loginForm.onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(loginForm);
      const mobile = String(f.get("mobile") || "").trim();
      const pin = String(f.get("pin") || "").trim();
      if (!String(mobile).trim()) {
        showMsg("sch5x-login-msg", false,
          "ব্যবহারকারীর নাম অথবা মোবাইল নম্বর দিন।"); return;
      }
      if (pin.length < 4) {
        showMsg("sch5x-login-msg", false, "পিন নম্বর কমপক্ষে ৪ অঙ্কের হতে হবে।"); return;
      }
      const btn = loginForm.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "লগইন হচ্ছে…";
      try {
        await templateFormLogin(mobile.trim(), pin);
      } catch (err) {
        showMsg("sch5x-login-msg", false, err.message || "লগইন হয়নি। আবার চেষ্টা করুন।");
      } finally { btn.disabled = false; btn.textContent = "লগইন করুন"; }
    };
    const cform = document.getElementById("sch5x-contact-form");
    if (cform) cform.onsubmit = (e) => {
      e.preventDefault();
      const f = new FormData(cform);
      const name = String(f.get("name") || "").trim();
      const mobile = String(f.get("phone") || "").trim();
      const message = String(f.get("message") || "").trim();
      if (!name || !message) {
        showMsg("sch5x-contact-msg", false,
          "অনুগ্রহ করে নাম ও বার্তা লিখুন।"); return;
      }
      if (!validMobile(mobile)) {
        showMsg("sch5x-contact-msg", false,
          "সঠিক ১১ অঙ্কের মোবাইল নম্বর দিন (01 দিয়ে শুরু)।"); return;
      }
      const text = `আসসালামু আলাইকুম। আমি ${name} (মোবাইল: ${mobile})।\n${message}`;
      if (phone) {
        const wa = phone.startsWith("+") ? phone.slice(1)
          : phone.startsWith("0") ? "880" + phone.slice(1) : phone;
        showMsg("sch5x-contact-msg", true,
          "WhatsApp খুলছে — সেখানে পাঠান বাটন চাপলেই বার্তা পৌঁছে যাবে।");
        window.open("https://wa.me/" + wa + "?text=" + encodeURIComponent(text),
          "_blank", "noopener");
      } else if (email) {
        showMsg("sch5x-contact-msg", true,
          "ইমেইল খুলছে — সেখানে পাঠান বাটন চাপলেই বার্তা পৌঁছে যাবে।");
        location.href = "mailto:" + email + "?subject="
          + encodeURIComponent("ওয়েবসাইট থেকে বার্তা")
          + "&body=" + encodeURIComponent(text);
      } else {
        showMsg("sch5x-contact-msg", false,
          "বার্তা পাঠানোর নম্বর এখনো দেওয়া নেই। সরাসরি অফিসে যোগাযোগ করুন।");
      }
    };
  }
  function pageHome() {
    if (siteTemplate() === "school-2") { pageHomeSchool2(); return; }
    if (siteTemplate() === "school-3") { pageHomeSchool3(); return; }
    if (siteTemplate() === "school-4") { pageHomeSchool4(); return; }
    if (siteTemplate() === "school-5") { pageHomeSchool5(); return; }
    if (siteTemplate() === "madrasa-2") { pageHomeTpl2(); return; }
    if (siteTemplate() === "madrasa-3") { pageHomeTpl3(); return; }
    if (siteTemplate() === "madrasa-4") { pageHomeTpl4(); return; }
    if (siteTemplate() === "madrasa-5") { pageHomeTpl5(); return; }
    const s = settings();
    const slides = (isSchool() ? schoolHomeData().photos : sitePhotos()).slice(0, 7);
    const classes = (site && site.classes) || [];
    const deps = (s.departments || "").split("\n").map((x) => x.trim()).filter(Boolean);
    const school = isSchool();
    const depList = school
      ? (deps.length ? deps : classes.map((c) => c.name + (c.section ? " (" + c.section + ")" : "")))
      : (deps.length ? deps : ["নূরানী বিভাগ", "নাজেরা বিভাগ", "হিফজ বিভাগ", "কিতাব বিভাগ"]);
    const depDesc = {
      "নূরানী": "কায়দা, আমপারা ও প্রাথমিক দ্বীনি শিক্ষার ভিত্তি।",
      "নাজেরা": "শুদ্ধ উচ্চারণে দেখে দেখে কুরআন তিলাওয়াত।",
      "হিফজ": "অভিজ্ঞ হাফেজ শিক্ষকের তত্ত্বাবধানে কুরআন মুখস্থ।",
      "কিতাব": "আরবি, ফিকহ ও হাদিসসহ উচ্চতর কিতাবি শিক্ষা।",
    };
    shell(`
      ${!API.configured() ? `<div class="wrap">${alertBox("info", "ব্যাকএন্ড এখনো সংযোগ করা হয়নি। README দেখে Supabase সেটআপ করে config.js-এ তথ্য বসান।")}</div>` : ""}
      ${site && site.active === false ? `<div class="wrap">${alertBox("error", (site && site.message_bn) || (school ? "এই প্রতিষ্ঠানের সাইট এখন বন্ধ আছে।" : "এই মাদ্রাসার সাইট এখন বন্ধ আছে।"))}</div>` : ""}
      <section class="hero3">
        <div class="wrap hero3-in">
          <div class="hero3-text">
            <p class="hero-kicker3">${school ? "আমাদের বিদ্যালয়ে স্বাগতম" : "আসসালামু আলাইকুম ওয়া রাহমাতুল্লাহ"}</p>
            <h1>${esc(s.name || (school ? "বিদ্যালয়" : "মাদ্রাসা"))}</h1>
            <p class="hero3-slogan">${esc(heroTitle(school ? "শিক্ষায় গড়ি আগামীর প্রজন্ম" : "ইলম ও আমলের সমন্বয়ে আলোকিত প্রজন্ম গড়ি"))}</p>
            <p class="hero3-sub">${esc(heroText(school ? "মানসম্মত শিক্ষা ও সুন্দর চরিত্র গঠনই আমাদের অঙ্গীকার।" : "কুরআন-সুন্নাহর আলোকে দ্বীনি শিক্ষার পাশাপাশি সুন্দর চরিত্র গঠনই আমাদের অঙ্গীকার।").slice(0, 220))}</p>
            <div class="hero3-btns">
              <a class="btn btn-orange hero3-cta" href="#/admission">ভর্তি আবেদন করুন</a>
              <a class="btn btn-outline" href="#/about">আমাদের সম্পর্কে</a>
            </div>
            <ul class="hero3-points">
              <li>${ICON.check}<span>${school ? "শ্রেণিভিত্তিক পাঠদান" : "নূরানী থেকে কিতাব বিভাগ"}</span></li>
              <li>${ICON.check}<span>অনলাইনে ভর্তি আবেদন</span></li>
              <li>${ICON.check}<span>অভিভাবকের জন্য অ্যাকাউন্ট</span></li>
            </ul>
          </div>
          ${slides.length ? `<div class="hero3-photo">
            <div class="hero-arch">
              ${slides.map((p, i) => `<div class="hero-arch-slide ${i === 0 ? "on" : ""}">
                <img src="${esc(safeImgUrl(p.src))}" alt="${esc(p.caption || "")}" ${i ? 'loading="lazy"' : ""}${lazyPhotoAttrs(p)}>
              </div>`).join("")}
              <span class="hero-arch-caption" id="hero-caption">${esc(slides[0].caption || "")}</span>
            </div>
            ${slides.length > 1 ? `<div class="hero-dots3">${slides.map((_, i) =>
              `<button type="button" data-slide="${i}" class="${i === 0 ? "on" : ""}" aria-label="ছবি ${bnDigits(i + 1)}"></button>`).join("")}</div>` : ""}
          </div>` : ""}
        </div>
      </section>
      ${secOn("notices") && moduleOn("notices") ? `<section class="home-sec notice-sec"><div class="wrap">
        ${secHead("ঘোষণা", "সর্বশেষ নোটিশ")}
        ${noticeBoard((site && site.notices) || [], 6)}
        <div class="btn-row" style="justify-content:center"><a class="btn btn-deep" href="#/notices">সব নোটিশ দেখুন</a></div>
      </div></section>` : ""}
      ${secOn("departments") && depList.length ? `<section class="home-sec band"><div class="wrap">
        ${secHead(school ? "শ্রেণিসমূহ" : "বিভাগসমূহ", "যেখানে পড়াশোনা চলে", school ? "প্রতিটি শ্রেণিতে অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।" : "প্রতিটি বিভাগে অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।")}
        <div class="dept-grid home-depts">${depList.map((d) => {
          const key = Object.keys(depDesc).find((k) => d.includes(k));
          const own = classes.filter((c) => d.includes(c.name.replace(/ বিভাগ$/, "")));
          return `<div class="dept-card home-dept">
            <span class="acad-icon">${ICON.book}</span>
            <h3>${esc(d)}</h3>
            <p>${esc(key ? depDesc[key] : "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।")}</p>
            ${own.length ? `<div class="class-chips">${own.map((c) =>
              `<span class="class-chip">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</span>`).join("")}</div>` : ""}
            <a href="#/admission">ভর্তি আবেদন →</a></div>`; }).join("")}
        </div>
      </div></section>` : ""}
      ${school ? "" : `<section class="home-sec"><div class="wrap">
        ${secHead("আমাদের অঙ্গীকার", "যে তিনটি ভিত্তির ওপর আমাদের পথচলা")}
        <div class="goal-grid">
          ${[["শিক্ষা", "কুরআন-সুন্নাহর আলোকে মানসম্মত দ্বীনি শিক্ষা পৌঁছে দেওয়া।", '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="#fff" d="M12 5.2C10.6 3.9 8.6 3.2 5.8 3.2c-.7 0-1.4.1-2 .2v15.4c.6-.1 1.3-.2 2-.2 2.8 0 4.8.7 6.2 2 1.4-1.3 3.4-2 6.2-2 .7 0 1.4.1 2 .2V3.4c-.6-.1-1.3-.2-2-.2-2.8 0-4.8.7-6.2 2zm0 13.1c-1.2-1-3-1.6-5.2-1.6-.3 0-.6 0-.9.1V5.4c.3 0 .6-.1.9-.1 2.2 0 4 .6 5.2 1.6v11.4zm6.1-1.6c-2.2 0-4 .6-5.2 1.6V6.9c1.2-1 3-1.6 5.2-1.6.3 0 .6 0 .9.1v11.4c-.3-.1-.6-.1-.9-.1z"/></svg>'],
             ["সেবা", "ছাত্র ও সমাজের সেবায় নিজেকে নিয়োজিত রাখা।", '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="#fff" d="M12 21s-7.5-4.7-10-9.3C.4 8.6 2.2 5 5.7 5c2 0 3.4 1.1 4.3 2.4h4C15 6.1 16.4 5 18.3 5c3.5 0 5.3 3.6 3.7 6.7C19.5 16.3 12 21 12 21z" transform="scale(.92) translate(1,0)"/></svg>'],
             ["শুদ্ধি", "আত্মশুদ্ধি ও সুন্দর চরিত্র গঠনে যত্ন নেওয়া।", '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="#fff" d="M20 4C10 4 4 10 4 18c0 .7.1 1.4.3 2H6c0-6 4.5-10.5 11-11.5C12.6 10.6 8.6 15 7.4 20H10c5.5-.6 10-6.4 10-16z"/></svg>']]
            .map(([t, d, icon]) => `<div class="goal-card"><span class="goal-tab">${icon}</span>
              <h3>${t}</h3><p>${d}</p></div>`).join("")}
        </div>
      </div></section>
      ${secOn("donation") ? `<section class="home-sec band"><div class="wrap">
        ${secHead("সহযোগিতার হাত", "যে খাতে ইচ্ছা, সেখানেই আপনার দান", "প্রতিটি খাতের হিসাব আলাদাভাবে সংরক্ষণ করা হয়, যাতে আপনার আমানত সঠিক জায়গায় পৌঁছায়।")}
        <div class="carousel" id="fund-carousel">
          ${FUNDS.map(([f, d], i) => `<article class="fund-card">
            <div class="fund-img">
              <img src="${SITE_PHOTOS[i % SITE_PHOTOS.length].src}" alt="নমুনা ছবি — ${esc(f)}" loading="lazy">
              <span class="fund-chip">${esc(f)}</span></div>
            <div class="fund-body"><h3>${esc(f)}</h3><p>${esc(d)}</p>
            <button class="btn btn-deep fund-btn" type="button" data-fund="${esc(f)}">এখনই দান করুন</button></div>
          </article>`).join("")}
        </div>
        ${donateFormHtml()}
      </div></section>` : ""}
      <section class="home-sec"><div class="wrap">
        ${secHead("প্রতিদিনের আমল", "ছোট লেখা, বড় উপকার", "দৈনন্দিন জীবনে কাজে লাগার মতো ছোট ছোট উপকারী লেখা।")}
        <div class="carousel" id="article-carousel">
          ${ARTICLES.map(([cat, title, body], i) => `<article class="article-card">
            <div class="article-img"><img src="${SITE_PHOTOS[i % SITE_PHOTOS.length].src}" alt="নমুনা ছবি — ${esc(title)}" loading="lazy">
              <span class="article-chip">${esc(cat)}</span></div>
            <div class="article-body"><h3>${esc(title)}</h3>
              <p>${esc(body.slice(0, 90))}…</p>
              <button class="article-link" type="button" data-article="${i}">দেখুন →</button></div>
          </article>`).join("")}
        </div>
      </div></section>`}
      ${secOn("about") ? `<section class="home-sec band-soft"><div class="wrap about-cols">
        ${slides.length ? `<div class="about-photo-wrap">
          <img class="about-photo" src="${esc(safeImgUrl(slides[0].src))}" alt="${esc(slides[0].caption || s.name || "")}"${lazyPhotoAttrs(slides[0])}>
          <div class="about-badge">${esc(slides[0].sample ? "নমুনা ছবি" : (s.name || ""))}</div>
        </div>` : ""}
        <div class="about-text">
          ${secHead("আমাদের সম্পর্কে", s.name || "আমাদের সম্পর্কে")}
          <p>${esc(cleanText(s.about) || (school ? "আমাদের বিদ্যালয়ে আপনাকে স্বাগতম।" : "আমাদের মাদ্রাসায় আপনাকে স্বাগতম।"))}</p>
          <a class="btn btn-deep" href="#/about">আরও পড়ুন →</a>
        </div>
      </div></section>` : ""}
      ${secOn("gallery") && moduleOn("gallery") && slides.length ? `<section class="home-sec"><div class="wrap">
        ${secHead("ছবি গ্যালারি", "আমাদের আঙিনার ঝলক")}
        <div class="home-gallery">${slides.slice(0, 4).map((p) => `
          <figure><img src="${esc(safeImgUrl(p.src))}" alt="${esc(p.caption || "")}" loading="lazy"${lazyPhotoAttrs(p)}>
          <figcaption>${esc(p.caption || "")}</figcaption></figure>`).join("")}
        </div>
        <div class="btn-row" style="justify-content:center"><a class="btn btn-outline" href="#/gallery">সব ছবি দেখুন</a></div>
      </div></section>` : ""}
      <div id="article-modal"></div>`, publicNav("#/"));
    // হিরো খিলান-ছবি বদল
    let cur = 0;
    const slideEls = document.querySelectorAll(".hero-arch-slide");
    const dotEls = document.querySelectorAll(".hero-dots3 button");
    const heroCaption = document.getElementById("hero-caption");
    const show = (i) => {
      cur = i;
      slideEls.forEach((el, j) => el.classList.toggle("on", j === i));
      dotEls.forEach((el, j) => el.classList.toggle("on", j === i));
      if (heroCaption) heroCaption.textContent = slides[i].caption || "";
    };
    dotEls.forEach((b) => b.onclick = () => show(Number(b.dataset.slide)));
    if (slideEls.length > 1) pubTimers.push(setInterval(() => show((cur + 1) % slideEls.length), 4500));
    wireDonateForm();
    autoCarousel("fund-carousel");
    autoCarousel("article-carousel");
    document.querySelectorAll("[data-article]").forEach((b) => b.onclick = () => {
      const [cat, title, body] = ARTICLES[Number(b.dataset.article)];
      const box = document.getElementById("article-modal");
      box.innerHTML = `<div class="modal-back"><div class="modal">
        <span class="eyebrow">${esc(cat)}</span><h2>${esc(title)}</h2><p>${esc(body)}</p>
        <div class="btn-row"><button class="btn plain" id="article-close" type="button">বন্ধ করুন</button></div>
      </div></div>`;
      document.getElementById("article-close").onclick = () => box.innerHTML = "";
      box.querySelector(".modal-back").onclick = (e) => { if (e.target === e.currentTarget) box.innerHTML = ""; };
    });
  }
  function noticeHtml(n) {
    return `<div class="notice-item"><h3>${esc(n.title)}</h3>
      <div class="muted">${bnDate(n.notice_date || n.created_at)}</div><p>${esc(cleanText(n.body))}</p></div>`;
  }
  function pageWrap(eyebrow, title, inner, active, subtitle) {
    shell(`<section class="home-sec page-sec"><div class="wrap">
      ${secHead(eyebrow, title, subtitle)}${inner}</div></section>`, publicNav(active));
  }
  function pageAbout() {
    const s = settings();
    const deps = (s.departments || "").split("\n").map((x) => x.trim()).filter(Boolean);
    const school = isSchool();
    const classNames = school && !deps.length
      ? ((site && site.classes) || []).map((c) => c.name + (c.section ? " (" + c.section + ")" : "")) : deps;
    pageWrap("আমাদের সম্পর্কে", s.name || "আমাদের সম্পর্কে", `
      <div class="card page-card"><p>${esc(cleanText(s.about))}</p>
      ${s.slogan ? `<p><strong>${esc(s.slogan)}</strong></p>` : ""}
      <p><strong>ঠিকানা:</strong> ${esc(cleanText(s.address) || "—")}</p></div>
      <div class="card page-card"><h2>${school ? "শ্রেণিসমূহ" : "বিভাগসমূহ"}</h2>
      ${classNames.length ? `<ul>${classNames.map((d) => `<li>${esc(d)}</li>`).join("")}</ul>` : `<p class="muted">তথ্য শীঘ্রই দেওয়া হবে।</p>`}
      <div class="btn-row"><a class="btn btn-deep" href="#/departments">${school ? "শ্রেণিসমূহ" : "বিভাগসমূহ"} দেখুন</a>
      <a class="btn btn-orange" href="#/admission">ভর্তি আবেদন</a></div></div>`, "#/about");
  }
  function pageDepartments() {
    const s = settings();
    const classes = (site && site.classes) || [];
    const deps = (s.departments || "").split("\n").map((x) => x.trim()).filter(Boolean);
    const school = isSchool();
    const list = school
      ? (deps.length ? deps : classes.map((c) => c.name + (c.section ? " (" + c.section + ")" : "")))
      : (deps.length ? deps : ["নূরানী বিভাগ", "নাজেরা বিভাগ", "হিফজ বিভাগ", "কিতাব বিভাগ"]);
    pageWrap(school ? "শ্রেণিসমূহ" : "বিভাগসমূহ", school ? "আমাদের শ্রেণিসমূহ" : "আমাদের বিভাগসমূহ", `
      ${list.length ? `<div class="dept-grid">${list
        .map((d) => `<div class="dept-card"><h3>${esc(d)}</h3>
          <p class="muted">${classes.filter((c) => d.includes(c.name.replace(/ বিভাগ$/, ""))).length
            ? classes.filter((c) => d.includes(c.name.replace(/ বিভাগ$/, "")))
                .map((c) => esc(c.name) + (c.section ? " (" + esc(c.section) + ")" : "")).join(", ")
            : "ভর্তি চলছে"}</p>
          <a href="#/admission">ভর্তি আবেদন →</a></div>`).join("")}</div>`
      : `<div class="card page-card"><p class="muted">তথ্য শীঘ্রই দেওয়া হবে।</p></div>`}
      ${classes.length ? `<div class="card page-card"><h2>${school ? "শ্রেণিসমূহ" : "জামাতসমূহ"}</h2>
        <div class="class-chips">${classes.map((c) =>
          `<span class="class-chip">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</span>`).join("")}</div></div>` : ""}`,
      "#/departments", school ? "প্রতিটি শ্রেণিতে অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।" : "প্রতিটি বিভাগে অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।");
  }
  function pageAcademic() {
    const s = settings();
    const classes = (site && site.classes) || [];
    const deps = (s.departments || "").split("\n").map((x) => x.trim()).filter(Boolean);
    const school = isSchool();
    const depList = school
      ? (deps.length ? deps : classes.map((c) => c.name + (c.section ? " (" + c.section + ")" : "")))
      : (deps.length ? deps : ["নূরানী বিভাগ", "নাজেরা বিভাগ", "হিফজ বিভাগ", "কিতাব বিভাগ"]);
    const depDesc = {
      "নূরানী": "কায়দা, আমপারা ও প্রাথমিক দ্বীনি শিক্ষার ভিত্তি গড়ে ওঠে এখানে।",
      "নাজেরা": "শুদ্ধ উচ্চারণে দেখে দেখে কুরআন তিলাওয়াত শেখানো হয়।",
      "হিফজ": "অভিজ্ঞ হাফেজ শিক্ষকের তত্ত্বাবধানে পুরো কুরআন মুখস্থ করানো হয়।",
      "কিতাব": "আরবি ভাষা, ফিকহ, হাদিসসহ উচ্চতর কিতাবি শিক্ষা।",
    };
    const routine = [
      ["ফজরের পর", "সবক ও তিলাওয়াত"], ["সকাল ৮টা", "প্রথম ঘণ্টা — মূল কিতাব"],
      ["সকাল ৯টা", "দ্বিতীয় ঘণ্টা — আরবি/বাংলা"], ["সকাল ১০টা", "তৃতীয় ঘণ্টা — গণিত/ইংরেজি"],
      ["বেলা ১১টা", "চতুর্থ ঘণ্টা — ফিকহ/আকাইদ"], ["যোহরের পর", "বিশ্রাম ও খাবার"],
      ["বিকাল", "মুতালাআ, খেলাধুলা ও আমলি মশক"], ["মাগরিবের পর", "সবক শোনানো ও দোয়া"],
    ];
    pageWrap("একাডেমিক", "পড়াশোনা যেভাবে চলে", `
      <div class="dept-grid acad-depts">${depList.map((d, i) => {
        const key = Object.keys(depDesc).find((k) => d.includes(k));
        const own = classes.filter((c) => d.includes(c.name.replace(/ বিভাগ$/, "")));
        return `<div class="dept-card acad-card">
          <span class="acad-icon">${ICON.book}</span>
          <h3>${esc(d)}</h3><p>${esc(key ? depDesc[key] : "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।")}</p>
          ${own.length ? `<div class="class-chips">${own.map((c) =>
            `<span class="class-chip">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</span>`).join("")}</div>` : ""}
        </div>`; }).join("")}</div>
      ${classes.length ? `<div class="card page-card"><h2>${school ? "আমাদের শ্রেণিসমূহ" : "আমাদের জামাতসমূহ"}</h2>
        <div class="class-chips">${classes.map((c) =>
          `<span class="class-chip">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</span>`).join("")}</div></div>` : ""}
      <div class="acad-cols">
        <div class="card page-card acad-panel">
          <span class="acad-icon">${ICON.cal}</span><h2>${school ? "সাপ্তাহিক রুটিন" : "দৈনিক রুটিন (নমুনা)"}</h2>
          ${school ? `<p class="muted">প্রতিটি শ্রেণির নিজস্ব সাপ্তাহিক রুটিন অভিভাবক অ্যাকাউন্টে লগইন করে দেখা যায়।</p>` : `
          <div class="table-scroll"><table class="list routine-sample"><tbody>
            ${routine.map(([t, w]) => `<tr><td class="name-font">${t}</td><td>${w}</td></tr>`).join("")}
          </tbody></table></div>
          <p class="muted">প্রতিটি জামাতের নিজস্ব সাপ্তাহিক রুটিন অভিভাবক অ্যাকাউন্টে লগইন করে দেখা যায়।</p>`}
          <div class="btn-row"><a class="btn btn-deep" href="#/guardian-login">অ্যাকাউন্টে লগইন করুন</a></div>
        </div>
        <div class="card page-card acad-panel">
          <span class="acad-icon">${ICON.exam}</span><h2>পরীক্ষা পদ্ধতি</h2>
          <div class="exam-steps">
            ${[["প্রথম সাময়িক", "শিক্ষাবর্ষের প্রথম ভাগের পড়া যাচাই।"],
               ["দ্বিতীয় সাময়িক", "মাঝামাঝি সময়ে অগ্রগতি মূল্যায়ন।"],
               ["বার্ষিক পরীক্ষা", "পুরো বছরের পড়ার ওপর চূড়ান্ত মূল্যায়ন ও মেধাক্রম।"]]
              .map(([t, d]) => `<div class="exam-step"><strong>${t}</strong><span>${d}</span></div>`).join("")}
          </div>
          <p>${esc(GRADE_RULE)}</p>
          <p class="muted">ফলাফল ও মার্কশিট অভিভাবক অ্যাকাউন্টেই পাওয়া যায়।</p>
        </div>
      </div>
      <div class="card page-card acad-admission">
        <h2>ভর্তি হতে চান?</h2>
        <p>${esc(cleanText(s.admission_info) || "ভর্তির তথ্য জানতে অফিসে যোগাযোগ করুন।")}</p>
        <ul class="needs-mini">${ADMISSION_NEEDS.map((x) => `<li>${ICON.check}<span>${x}</span></li>`).join("")}</ul>
        <div class="btn-row"><a class="btn btn-orange" href="#/admission">অনলাইনে আবেদন করুন</a>
        <a class="btn btn-deep" href="#/files">প্রয়োজনীয় কাগজপত্র ডাউনলোড</a></div>
      </div>`,
      "#/academic", school ? "শ্রেণি, রুটিন ও পরীক্ষা — পড়াশোনার পুরো চিত্র এক জায়গায়।" : "বিভাগ, রুটিন ও পরীক্ষা — পড়াশোনার পুরো চিত্র এক জায়গায়।");
  }
  function pageDonate() {
    if (isSchool()) { pageHome(); return; }
    const s = settings();
    shell(`<section class="home-sec page-sec"><div class="wrap">
      ${secHead("দান-সদকা", "দান করুন", "যাকাত, সদকা ও লিল্লাহ — প্রতিটি খাতের হিসাব আলাদাভাবে সংরক্ষণ করা হয়।")}
      </div></section>${donateFormHtml()}
      <section class="home-sec"><div class="wrap">
      <div class="card page-card"><h2>বিকাশে দান</h2>
        ${s.bkash_number ? `<p>বিকাশ নম্বর: <strong class="name-font">${esc(s.bkash_number)}</strong></p>
        <p class="muted">টাকা পাঠিয়ে ${s.phone ? esc(s.phone) + " নম্বরে" : "অফিসে"} জানালে রসিদ দেওয়া হবে।</p>`
        : `<p class="muted">দান পাঠানোর নম্বর জানতে যোগাযোগ করুন।</p>`}
        <div class="btn-row"><a class="btn btn-deep" href="#/contact">যোগাযোগ করুন</a></div></div>
      </div></section>`, publicNav("#/donate"));
    wireDonateForm();
  }
  function pageNotices() {
    const notices = (site && site.notices) || [];
    pageWrap("ঘোষণা", "নোটিশ বোর্ড",
      noticeBoard(notices),
      "#/notices", isSchool() ? "বিদ্যালয়ের সব গুরুত্বপূর্ণ ঘোষণা এখানে পিন করা থাকে।" : "মাদ্রাসার সব গুরুত্বপূর্ণ ঘোষণা এখানে পিন করা থাকে।");
  }
  async function loadCanvasFonts() {
    try { await document.fonts.load('700 64px Kalpurush'); await document.fonts.load('40px "Hind Siliguri"'); } catch (_) {}
  }
  function canvasBlob(cv) {
    return new Promise((resolve, reject) =>
      cv.toBlob((b) => b ? resolve(b) : reject(new Error("ছবি তৈরি হয়নি")), "image/jpeg", 0.92));
  }
  function drawNeedsCanvas() {
    const s = settings();
    const cv = document.createElement("canvas"); cv.width = 1240; cv.height = 1600;
    const x = cv.getContext("2d");
    x.fillStyle = "#ffffff"; x.fillRect(0, 0, 1240, 1600);
    x.fillStyle = "#000000"; x.fillRect(0, 0, 1240, 300);
    x.fillStyle = "#000000"; x.fillRect(0, 300, 1240, 14);
    x.textAlign = "center";
    x.fillStyle = "#ffffff"; x.font = "700 44px Kalpurush, sans-serif";
    x.fillText("বিসমিল্লাহির রাহমানির রাহিম", 620, 92);
    x.fillStyle = "#ffffff"; x.font = "700 66px Kalpurush, sans-serif";
    x.fillText(s.name || (isSchool() ? "বিদ্যালয়" : "মাদ্রাসা"), 620, 190);
    x.fillStyle = "#ffffff"; x.font = "38px 'Hind Siliguri', sans-serif";
    x.fillText(cleanText(s.address || ""), 620, 252);
    x.fillStyle = "#000000"; x.font = "700 58px Kalpurush, sans-serif";
    x.fillText("ভর্তির জন্য প্রয়োজনীয় কাগজপত্র", 620, 440);
    x.fillStyle = "#000000"; x.fillRect(470, 478, 300, 8);
    x.textAlign = "left";
    let y = 610;
    ADMISSION_NEEDS.forEach((item, i) => {
      x.beginPath(); x.arc(150, y - 16, 34, 0, Math.PI * 2);
      x.fillStyle = "#000000"; x.fill();
      x.fillStyle = "#ffffff"; x.font = "700 40px Kalpurush, sans-serif"; x.textAlign = "center";
      x.fillText(bnDigits(i + 1), 150, y - 2);
      x.textAlign = "left"; x.fillStyle = "#000000";
      x.font = "44px 'Hind Siliguri', sans-serif";
      x.fillText(item, 220, y);
      y += 128;
    });
    y += 30;
    x.fillStyle = "#ffffff"; x.beginPath();
    if (x.roundRect) x.roundRect(90, y, 1060, 210, 24); else x.rect(90, y, 1060, 210);
    x.fill(); x.strokeStyle = "#000000"; x.lineWidth = 3; x.stroke();
    x.fillStyle = "#000000"; x.font = "700 42px Kalpurush, sans-serif"; x.textAlign = "center";
    x.fillText("যোগাযোগ: " + (s.phone || "অফিসে যোগাযোগ করুন"), 620, y + 88);
    x.fillStyle = "#000000"; x.font = "36px 'Hind Siliguri', sans-serif";
    x.fillText("অনলাইনে আবেদন করলেও মূল কাগজপত্র অফিসে জমা দিতে হবে।", 620, y + 152);
    return cv;
  }
  // হাতে পূরণ করে অফিসে জমা দেওয়ার ভর্তি ফরম (A4 অনুপাত, ছাপানোর মতো)
  function drawAdmissionFormCanvas() {
    const s = settings();
    const cv = document.createElement("canvas"); cv.width = 1240; cv.height = 1754;
    const x = cv.getContext("2d");
    x.fillStyle = "#ffffff"; x.fillRect(0, 0, 1240, 1754);
    x.strokeStyle = "#000000"; x.lineWidth = 6; x.strokeRect(36, 36, 1168, 1682);
    x.strokeStyle = "#000000"; x.lineWidth = 2; x.strokeRect(52, 52, 1136, 1650);
    x.textAlign = "center";
    x.fillStyle = "#000000"; x.font = "700 40px Kalpurush, sans-serif";
    x.fillText("বিসমিল্লাহির রাহমানির রাহিম", 620, 128);
    x.fillStyle = "#000000"; x.font = "700 62px Kalpurush, sans-serif";
    x.fillText(s.name || (isSchool() ? "বিদ্যালয়" : "মাদ্রাসা"), 620, 208);
    x.fillStyle = "#000000"; x.font = "34px 'Hind Siliguri', sans-serif";
    x.fillText(cleanText(s.address || "") + (s.phone ? "  ·  মোবাইল: " + s.phone : ""), 620, 262);
    // শিরোনাম ব্যান্ড
    x.strokeStyle = "#000000"; x.lineWidth = 3; x.strokeRect(320, 300, 600, 76);
    x.fillStyle = "#000000"; x.font = "700 46px Kalpurush, sans-serif";
    x.fillText("ভর্তি আবেদন ফরম", 620, 354);
    x.fillStyle = "#000000"; x.font = "30px 'Hind Siliguri', sans-serif";
    x.fillText(isSchool() ? "ফরমটি হাতে পূরণ করে প্রয়োজনীয় কাগজপত্রসহ বিদ্যালয় অফিসে জমা দিন।" : "ফরমটি হাতে পূরণ করে প্রয়োজনীয় কাগজপত্রসহ মাদ্রাসা অফিসে জমা দিন।", 620, 428);
    // ছবির ঘর
    x.strokeStyle = "#000000"; x.lineWidth = 2; x.setLineDash([8, 6]);
    x.strokeRect(972, 462, 180, 220); x.setLineDash([]);
    x.fillStyle = "#000000"; x.font = "28px 'Hind Siliguri', sans-serif";
    x.fillText("ছাত্রের ছবি", 1062, 562);
    x.fillText("(পাসপোর্ট সাইজ)", 1062, 602);
    const fields = [
      "ছাত্রের নাম", "পিতার নাম", "মাতার নাম", "জন্ম তারিখ",
      isSchool() ? "যে শ্রেণিতে ভর্তি হতে চায়" : "যে জামাতে ভর্তি হতে চায়", "রক্তের গ্রুপ",
      "পূর্বের মাদ্রাসা/স্কুলের নাম (যদি থাকে)", "স্থায়ী ঠিকানা",
      "বর্তমান ঠিকানা", "অভিভাবকের নাম", "অভিভাবকের মোবাইল নম্বর",
    ];
    x.textAlign = "left";
    let y = 490;
    fields.forEach((label, i) => {
      const wide = i >= 3; // প্রথম ৩টি ছবির ঘরের পাশে ছোট, বাকিগুলো পুরো প্রস্থ
      const lineX = 470, lineEnd = wide ? 1152 : 940;
      x.fillStyle = "#000000"; x.font = "700 33px 'Hind Siliguri', sans-serif";
      x.fillText(label, 96, y);
      x.strokeStyle = "#000000"; x.lineWidth = 2;
      x.beginPath(); x.moveTo(lineX, y + 10); x.lineTo(lineEnd, y + 10); x.stroke();
      y += i === 2 ? 96 : 72;
    });
    y += 6;
    x.fillStyle = "#000000"; x.font = "32px 'Hind Siliguri', sans-serif";
    x.fillText(isSchool() ? "আমি অঙ্গীকার করছি, উপরের তথ্য সঠিক এবং বিদ্যালয়ের নিয়মকানুন মেনে চলব।" : "আমি অঙ্গীকার করছি, উপরের তথ্য সঠিক এবং মাদ্রাসার নিয়মকানুন মেনে চলব ইনশাআল্লাহ।", 96, y);
    y += 130;
    [["অভিভাবকের স্বাক্ষর", 96], ["ছাত্রের স্বাক্ষর", 500], ["তারিখ", 880]].forEach(([label, lx]) => {
      x.strokeStyle = "#000000"; x.beginPath(); x.moveTo(lx, y); x.lineTo(lx + 260, y); x.stroke();
      x.fillStyle = "#000000"; x.font = "700 30px 'Hind Siliguri', sans-serif";
      x.fillText(label, lx, y + 46);
    });
    // অফিসের জন্য
    y += 100;
    x.fillStyle = "#ffffff"; x.fillRect(84, y, 1072, 140);
    x.strokeStyle = "#000000"; x.strokeRect(84, y, 1072, 140);
    x.fillStyle = "#000000"; x.font = "700 32px Kalpurush, sans-serif";
    x.fillText("অফিসের জন্য (পূরণ করবেন না)", 110, y + 52);
    x.fillStyle = "#000000"; x.font = "30px 'Hind Siliguri', sans-serif";
    x.fillText("আইডি নম্বর: ……………………    " + (isSchool() ? "শ্রেণি" : "জামাত") + ": ……………………    ভর্তির তারিখ: ……………………", 110, y + 112);
    return cv;
  }
  // JPG ছবি ডাউনলোড (ভর্তি ফরম / কাগজপত্রের তালিকা)
  async function downloadJpg(btn, draw, filename) {
    const old = btn.innerHTML;
    btn.disabled = true; btn.textContent = "তৈরি হচ্ছে…";
    try {
      await loadCanvasFonts();
      const blob = await canvasBlob(draw());
      const a = document.createElement("a");
      a.href = URL.createObjectURL(blob);
      a.download = filename;
      document.body.appendChild(a); a.click(); a.remove();
      setTimeout(() => URL.revokeObjectURL(a.href), 4000);
    } catch (e) {
      alert("ছবি তৈরি করা যায়নি। আবার চেষ্টা করুন।");
    } finally { btn.disabled = false; btn.innerHTML = old; }
  }
  function pageFiles() {
    const files = (site && site.files) || [];
    pageWrap("ডাউনলোড", "ফাইল ও ডাউনলোড", `
      <div class="files-panel">
        <div class="files-block">
          <h2>ভর্তির ফরম ও কাগজপত্র</h2>
          <p class="muted files-note">ফরমটি JPG ছবি আকারে ডাউনলোড করে ছাপিয়ে হাতে পূরণ করে অফিসে জমা দিন।</p>
          <div class="dl-row">
            <span class="dl-ic">${ICON.file}</span>
            <span class="dl-meta"><strong>ভর্তি আবেদন ফরম</strong><small>JPG ছবি · ছাপানোর উপযোগী</small></span>
            <button class="btn btn-orange small" id="form-dl" type="button">${ICON.dl} JPG ডাউনলোড</button>
          </div>
          <div class="dl-row">
            <span class="dl-ic">${ICON.check}</span>
            <span class="dl-meta"><strong>প্রয়োজনীয় কাগজপত্রের তালিকা</strong><small>JPG ছবি</small></span>
            <button class="btn plain small" id="needs-dl" type="button">${ICON.dl} JPG ডাউনলোড</button>
          </div>
          <h3 class="files-sub">ভর্তির সময় যা যা সঙ্গে আনবেন</h3>
          <ul class="needs-rows">${ADMISSION_NEEDS.map((x, i) =>
            `<li><span class="needs-no">${bnDigits(i + 1)}</span><span>${x}</span></li>`).join("")}</ul>
          <p class="files-note muted">অনলাইনেও আবেদন করা যায় — <a href="#/admission">ভর্তি আবেদন করুন</a></p>
        </div>
        <div class="files-block">
          <h2>${isSchool() ? "বিদ্যালয়ের ফাইলসমূহ" : "মাদ্রাসার ফাইলসমূহ"}</h2>
          ${files.length ? files.map((f) => `<div class="dl-row">
              <span class="dl-ic">${ICON.file}</span>
              <span class="dl-meta"><strong>${esc(cleanText(f.title))}</strong>
              ${f.category_name ? `<small>${esc(f.category_name)}</small>` : ""}</span>
              <a class="btn plain small" href="${esc(safeUrl(f.file_url))}" download="${esc(f.file_name || f.title)}">${ICON.dl} ডাউনলোড</a>
            </div>`).join("")
          : `<p class="muted files-note">এখন আর কোনো ফাইল দেওয়া নেই। নতুন ফাইল এলে এখান থেকে ডাউনলোড করা যাবে।</p>`}
        </div>
      </div>`, "#/files", "প্রয়োজনীয় ফরম ও তালিকা JPG ছবি আকারে ডাউনলোড করুন।");
    document.getElementById("form-dl").onclick = (e) =>
      downloadJpg(e.currentTarget, drawAdmissionFormCanvas, "bhorti-form.jpg");
    document.getElementById("needs-dl").onclick = (e) =>
      downloadJpg(e.currentTarget, drawNeedsCanvas, "proyojoniyo-kagojpotro.jpg");
  }
  function pageGallery() {
    const g = sitePhotos();
    pageWrap("গ্যালারি", "ছবি গ্যালারি",
      g.length
        ? `<div class="card page-card"><div class="gallery-grid gallery-big">${g.map((p) =>
          `<figure><img src="${esc(safeImgUrl(p.src))}" alt="${esc(p.caption || "")}" loading="lazy"${lazyPhotoAttrs(p)}><figcaption>${esc(p.caption || "")}</figcaption></figure>`).join("")}</div></div>`
        : `<div class="card page-card"><p class="muted">এখনো কোনো ছবি দেওয়া হয়নি।</p></div>`,
      "#/gallery");
  }
  function pageContact() {
    const s = settings();
    const phone = s.phone ? String(s.phone).replace(/[^0-9+]/g, "") : "";
    const email = s.email && !/^demo@/i.test(s.email) ? s.email : "";
    const address = cleanText(s.address || "");
    const waNumber = phone ? (phone.startsWith("+") ? phone.slice(1)
      : phone.startsWith("0") ? "880" + phone.slice(1) : phone) : "";
    pageWrap("যোগাযোগ", "আমাদের সঙ্গে যোগাযোগ করুন", `
      <div class="contact-grid">
        <div class="contact-card"><span class="acad-icon">${ICON.pin}</span>
          <h3>ঠিকানা</h3><p>${esc(address || "—")}</p></div>
        <div class="contact-card"><span class="acad-icon">${ICON.phone}</span>
          <h3>মোবাইল</h3><p>${phone ? `<a href="tel:${esc(phone)}">${esc(s.phone)}</a>` : "—"}</p>
          ${waNumber ? `<a class="contact-wa" target="_blank" rel="noopener"
            href="https://wa.me/${esc(waNumber)}">WhatsApp-এ বার্তা পাঠান</a>` : ""}</div>
        <div class="contact-card"><span class="acad-icon">${ICON.mail}</span>
          <h3>ইমেইল</h3><p>${email ? `<a href="mailto:${esc(email)}">${esc(email)}</a>` : "—"}</p></div>
        <div class="contact-card"><span class="acad-icon">${ICON.clock}</span>
          <h3>অফিস সময়</h3><p>${esc(s.office_hours || "শনি–বৃহস্পতি, সকাল ৯টা – বিকাল ৫টা")}</p></div>
      </div>
      <div class="contact-cols">
        <div class="card page-card contact-form-card">
          <h2>বার্তা পাঠান</h2>
          <p class="muted">নিচের ঘরগুলো পূরণ করে পাঠান চাপলে WhatsApp-এ আমাদের নম্বরে বার্তাটি পাঠানোর জন্য খুলবে।</p>
          <form id="contact-form">
            <label>আপনার নাম *</label><input name="name" required autocomplete="name">
            <label>মোবাইল নম্বর *</label><input name="phone" required inputmode="tel" autocomplete="tel">
            <label>বার্তা *</label><textarea name="message" rows="4" required
              placeholder="ভর্তি, ফি বা অন্য যেকোনো বিষয়ে লিখুন"></textarea>
            <div id="contact-msg"></div>
            <div class="btn-row"><button class="btn btn-deep" type="submit">WhatsApp-এ পাঠান</button>
            ${email ? `<button class="btn plain" type="button" id="contact-mail">ইমেইলে পাঠান</button>` : ""}</div>
          </form>
          <div class="head-social contact-social">${socialIcons()}</div>
        </div>
        <div class="contact-map">
          ${s.map_url ? `<iframe title="মানচিত্র" src="${esc(safeImgUrl(s.map_url))}" loading="lazy"
              referrerpolicy="no-referrer-when-downgrade"></iframe>`
          : `${isSchool()
              ? (sitePhotos().length
                ? `<img src="${esc(safeImgUrl(sitePhotos()[0].src))}" alt="${esc(sitePhotos()[0].caption || s.name || "")}"${lazyPhotoAttrs(sitePhotos()[0])}>`
                : "")
              : `<img src="/img/building.webp" alt="নমুনা ছবি — মাদ্রাসা ভবন">`}
             <div class="contact-map-info"><h3>${esc(s.name || "")}</h3>
               <p>${esc(address)}</p>
               ${address ? `<a class="btn btn-deep" target="_blank" rel="noopener"
                 href="https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(address)}">মানচিত্রে দেখুন</a>` : ""}
             </div>`}
        </div>
      </div>`, "#/contact", "ভর্তি বা যেকোনো তথ্যের জন্য অফিসে যোগাযোগ করুন।");
    const form = document.getElementById("contact-form");
    const buildText = () => {
      const name = form.name.value.trim(), ph = form.phone.value.trim(), msg = form.message.value.trim();
      if (!name || !ph || !msg) return null;
      return `আসসালামু আলাইকুম। আমি ${name} (মোবাইল: ${ph})।\n${msg}`;
    };
    form.addEventListener("submit", (ev) => {
      ev.preventDefault();
      const text = buildText();
      const box = document.getElementById("contact-msg");
      if (!text) { box.innerHTML = alertBox("error", "নাম, মোবাইল নম্বর ও বার্তা — সবগুলো লিখুন।"); return; }
      if (waNumber) {
        box.innerHTML = alertBox("info", "WhatsApp খুলছে — সেখানে পাঠান বাটন চাপলেই বার্তা পৌঁছে যাবে।");
        window.open("https://wa.me/" + waNumber + "?text=" + encodeURIComponent(text), "_blank", "noopener");
      } else if (email) {
        location.href = "mailto:" + email + "?subject=" + encodeURIComponent("ওয়েবসাইট থেকে বার্তা") +
          "&body=" + encodeURIComponent(text);
      } else {
        box.innerHTML = alertBox("error", "বার্তা পাঠানোর নম্বর এখনো দেওয়া নেই। সরাসরি অফিসে যোগাযোগ করুন।");
      }
    });
    const mailBtn = document.getElementById("contact-mail");
    if (mailBtn) mailBtn.onclick = () => {
      const text = buildText();
      if (!text) {
        document.getElementById("contact-msg").innerHTML =
          alertBox("error", "নাম, মোবাইল নম্বর ও বার্তা — সবগুলো লিখুন।"); return;
      }
      location.href = "mailto:" + email + "?subject=" + encodeURIComponent("ওয়েবসাইট থেকে বার্তা") +
        "&body=" + encodeURIComponent(text);
    };
  }

  function pageAdmission() {
    const s = settings();
    const classes = (site && site.classes) || [];
    shell(`<section class="card"><h2>ভর্তির আবেদন</h2>
      ${s.admission_info ? `<p>${esc(cleanText(s.admission_info))}</p>` : ""}
      <div id="adm-msg"></div>
      <form id="adm-form">
        <div class="grid2">
          <div><label>ছাত্রের নাম *</label><input name="student_name" required></div>
          <div><label>পিতার নাম</label><input name="father_name"></div>
          <div><label>মাতার নাম</label><input name="mother_name"></div>
          <div><label>${isSchool() ? "শ্রেণি" : "জামাত / ক্লাস"}</label>
            <select name="class_id"><option value="">— বেছে নিন —</option>
            ${classes.map((c) => `<option value="${c.id}">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</option>`).join("")}
            </select></div>
          <div><label>জন্ম তারিখ</label><input name="date_of_birth" type="date"></div>
          <div><label>রক্তের গ্রুপ</label>
            <select name="blood_group"><option value="">—</option>
            ${["A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"].map((b) => `<option>${b}</option>`).join("")}</select></div>
          <div><label>অভিভাবকের নাম</label><input name="guardian_name"></div>
          <div><label>অভিভাবকের মোবাইল *</label><input name="guardian_mobile" inputmode="tel" required placeholder="01XXXXXXXXX"></div>
        </div>
        <label>ঠিকানা</label><textarea name="address" rows="2"></textarea>
        <label>ছাত্রের ছবি</label><input name="photo" type="file" accept="image/*">
        <div id="adm-photo"></div>
        <div class="btn-row"><button class="btn" type="submit">আবেদন জমা দিন</button></div>
      </form></section>`, publicNav("#/admission"));

    let photoData = "";
    const form = document.getElementById("adm-form");
    const msg = document.getElementById("adm-msg");
    form.photo.addEventListener("change", async () => {
      if (!form.photo.files[0]) return;
      try {
        photoData = await compressPhoto(form.photo.files[0]);
        document.getElementById("adm-photo").innerHTML = `<img class="photo-preview" src="${photoData}" alt="">`;
      } catch (e) { msg.innerHTML = alertBox("error", e.message); }
    });
    form.addEventListener("submit", async (ev) => {
      ev.preventDefault();
      const btn = form.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "জমা হচ্ছে…"; msg.innerHTML = "";
      const fd = new FormData(form);
      const sel = form.class_id;
      try {
        await API.rpc("submit_admission", {
          p_slug: API.slug,
          p: {
            student_name: fd.get("student_name"), father_name: fd.get("father_name"),
            mother_name: fd.get("mother_name"), class_id: fd.get("class_id") || null,
            class_name: sel.selectedIndex > 0 ? sel.options[sel.selectedIndex].text : "",
            date_of_birth: fd.get("date_of_birth") || null, blood_group: fd.get("blood_group"),
            guardian_name: fd.get("guardian_name"), guardian_mobile: fd.get("guardian_mobile"),
            address: fd.get("address"), photo_data: photoData || null,
          },
        });
        form.reset(); photoData = ""; document.getElementById("adm-photo").innerHTML = "";
        msg.innerHTML = alertBox("ok", isSchool() ? "আবেদন জমা হয়েছে। বিদ্যালয় থেকে যোগাযোগ করা হবে।" : "আলহামদুলিল্লাহ, আবেদন জমা হয়েছে। মাদ্রাসা থেকে যোগাযোগ করা হবে ইনশাআল্লাহ।");
      } catch (e) {
        msg.innerHTML = alertBox("error", e.message) +
          `<div class="btn-row"><button class="btn plain" onclick="document.querySelector('#adm-form button').click()">আবার চেষ্টা করুন</button></div>`;
      } finally { btn.disabled = false; btn.textContent = "আবেদন জমা দিন"; }
    });
  }

  // ---------- লগইন ----------
  // ---------- এক ঘরে লগইন (ওয়েবেও app_login) ----------
  // অ্যাডমিন/শিক্ষক/হিসাবরক্ষক/অভিভাবক/সুপার — সবাই একই ঘরে
  // username অথবা মোবাইল + পিন; সিস্টেম ভূমিকা চিনে প্যানেল খুলবে।
  async function oneBoxLogin(identifier, pin, choice) {
    return API.rpc("app_login", {
      p_identifier: String(identifier || "").trim(),
      p_pin: String(pin || ""), p_choice: choice || null,
    });
  }
  function finishOneBoxLogin(r) {
    const role = r.role === "super" ? "super_admin" : r.role;
    const slug = r.slug || (r.institution && r.institution.slug) || "";
    let hash;
    if (role === "guardian") {
      store.guardian = { token: r.token,
        must_change_pin: r.must_change_pin === true };
      hash = "#/guardian";
    } else {
      // ধাপ৩: activation অবস্থা (payment pending কিনা) প্যানেলের
      // ধূসর/খোলা ঠিক করে — login response থেকেই store-এ রাখা।
      const actSrc = (r.activation_status !== undefined ||
        r.payment_pending !== undefined) ? r : (r.institution || {});
      store.admin = { token: r.token, role,
        display_name: r.display_name || (r.user && r.user.display_name) || "",
        duties: Array.isArray(r.duties) ? r.duties : [],
        activation_status: actSrc.activation_status || "",
        payment_pending: actSrc.payment_pending === true,
        student_count: (actSrc.student_count === undefined ||
          actSrc.student_count === null) ? null : Number(actSrc.student_count),
        suggested_package: actSrc.suggested_package || "" };
      hash = role === "super_admin" ? "#/super" : "#/admin";
    }
    if (slug && slug !== API.slug) {
      const onPathangon = /(^|\.)pathangon\.com$/.test(location.hostname);
      location.href = onPathangon
        ? location.origin + "/" + slug + "/" + hash
        : location.origin + location.pathname + "?site=" + slug + hash;
      return;
    }
    site = null;
    if ((location.hash || "") === hash) route();
    else location.hash = hash;
  }
  async function templateFormLogin(identifier, pin) {
    let r = await oneBoxLogin(identifier, pin);
    if (r && r.code === "choose_institution") {
      const mine = (r.choices || []).find((c) => c.slug === API.slug);
      if (!mine) throw new Error(
        "একাধিক প্রতিষ্ঠানে আপনার অ্যাকাউন্ট আছে। লগইন পেজ থেকে প্রতিষ্ঠান বেছে লগইন করুন।");
      r = await oneBoxLogin(identifier, pin, mine.choice_id);
    }
    if (r && r.code === "super_2fa") {
      super2faLoginPage(r, identifier, "admin");
      return;
    }
    if (!r || r.ok !== true)
      throw new Error((r && r.error) || "লগইন হয়নি। আবার চেষ্টা করুন।");
    finishOneBoxLogin(r);
  }

  // step44: সব অ্যাডমিনের ইমেইল কোড (2FA) — সুপার, মুহতামিম,
  // হিসাবরক্ষক, শিক্ষক; প্রত্যেকে নিজের ইমেইলে কোড পাবেন।
  // কোড পাঠায় দোকানের endpoint; কোড বানায় DB, শুধু
  // service_role-এর ডাকে — ব্রাউজার কোড দেখতে পায় না।
  async function super2faSend(challengeId, email) {
    const url = /(^|\.)pathangon\.com$/.test(location.hostname)
      ? "/api/super-2fa" : "https://pathangon.com/api/super-2fa";
    const r = await fetch(url, {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ challenge_id: challengeId, email }),
    });
    const data = await r.json().catch(() => null);
    if (!r.ok || !data || data.ok !== true)
      throw new Error((data && data.error) ||
        "কোড পাঠানো যায়নি। আবার চেষ্টা করুন।");
    return data;
  }

  // নম্বর + পাসওয়ার্ড মিলেছে, এবার ইমেইল, তারপর কোড
  function super2faLoginPage(challenge, identifier, kind) {
    const isSuper = challenge.role === "super" || kind === "super";
    const page = (title, inner) => {
      shell(`<section class="card${isSuper ? " super-login-card" : ""}" style="max-width:440px;margin:0 auto">
        ${isSuper ? superLoginBrand() : ""}
        <h2>${title}</h2><div id="s2-msg"></div>${inner}
        <p class="muted" style="margin-top:14px">
          <a href="#" id="s2-back">← লগইনে ফিরে যান</a></p>
        </section>`, isSuper ? null : publicNav(""), isSuper);
      document.querySelector("main").classList.add("login-main");
      document.getElementById("s2-back").onclick = (ev) => {
        ev.preventDefault();
        loginPage(isSuper ? "super" : (kind || "admin"), "", identifier);
      };
      return document.getElementById("s2-msg");
    };
    const busy = (btn, text, msg, fn) => async () => {
      btn.disabled = true; const old = btn.textContent; btn.textContent = text;
      try { await fn(); }
      catch (e) { msg.innerHTML = alertBox("error", e.message); }
      finally { btn.disabled = false; btn.textContent = old; }
    };
    const pageEmail = () => {
      const msg = page("ইমেইল দিন", `
        <p class="muted">নম্বর ও পাসওয়ার্ড ঠিক আছে। এবার নিজের
          ইমেইলটি দিন${challenge.masked_email
            ? ` (${esc(challenge.masked_email)})` : ""} —
          ওই ইমেইলে লগইনের কোড যাবে।</p>
        <label>ইমেইল</label>
        <input id="s2-email" type="email" autocomplete="email" dir="ltr">
        <div class="btn-row"><button class="btn" id="s2-send"
          type="button" style="flex:1">কোড পাঠান</button></div>`);
      document.getElementById("s2-email").focus();
      const btn = document.getElementById("s2-send");
      btn.onclick = busy(btn, "পাঠানো হচ্ছে…", msg, async () => {
        const email = document.getElementById("s2-email").value.trim();
        if (!email) throw new Error("ইমেইল ঠিকানা দিন।");
        await super2faSend(challenge.challenge_id, email);
        pageCode(email);
      });
    };
    const pageCode = (email) => {
      const msg = page("কোড দিন", `
        <p class="muted">কোড পাঠানো হয়েছে এই ইমেইলে:
          <strong dir="ltr">${esc(email)}</strong></p>
        <label>ইমেইলে পাওয়া ৬ সংখ্যার কোড</label>
        <input id="s2-code" inputmode="numeric"
          autocomplete="one-time-code" dir="ltr">
        <div class="btn-row"><button class="btn" id="s2-verify"
          type="button" style="flex:1">কোড দিয়ে লগইন করুন</button></div>
        <p class="muted" style="margin-top:14px">কোড আসেনি?
          <a href="#" id="s2-resend">আবার কোড পাঠান</a></p>`);
      msg.innerHTML = alertBox("ok",
        "ইমেইল পেতে একটু সময় লাগতে পারে, কোডের মেয়াদ ১০ মিনিট।");
      document.getElementById("s2-code").focus();
      const btn = document.getElementById("s2-verify");
      btn.onclick = busy(btn, "মেলানো হচ্ছে…", msg, async () => {
        const r = await API.rpc("super_2fa_verify", {
          p_challenge_id: challenge.challenge_id,
          p_code: document.getElementById("s2-code").value.trim(),
        });
        if (!r || r.ok !== true)
          throw new Error((r && r.error) || "কোড মেলেনি। আবার চেষ্টা করুন।");
        finishOneBoxLogin(r);
      });
      document.getElementById("s2-resend").onclick = async (ev) => {
        ev.preventDefault();
        try {
          await super2faSend(challenge.challenge_id, email);
          msg.innerHTML = alertBox("ok",
            "আবার কোড পাঠানো হয়েছে। মেয়াদ ১০ মিনিট।");
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      };
    };
    pageEmail();
  }

  // নিজের প্যানেল থেকে ইমেইল কোড চালু/বন্ধ — সব অ্যাডমিনের
  // জন্য একই কার্ড (সুপার, মুহতামিম, হিসাবরক্ষক, শিক্ষক)।
  // চালু শুধু নিজে, নিজের ইমেইল বসিয়ে কোড মিলিয়ে।
  let twoFaStatusCache = null; // { token, at, st } — হোমে বারবার RPC নয়
  async function renderTwoFaPanel(box, prefix, force) {
    if (!box) return;
    const id = (x) => prefix + "-" + x;
    const msg = (kind, text) => {
      const m = document.getElementById(id("msg"));
      if (m) m.innerHTML = alertBox(kind, text);
    };
    let st;
    try {
      const tok = store.admin && store.admin.token;
      if (!force && twoFaStatusCache && twoFaStatusCache.token === tok &&
          Date.now() - twoFaStatusCache.at < 300000) {
        st = twoFaStatusCache.st;
      } else {
        st = await API.rpc("super_2fa_status", { p_token: tok });
        twoFaStatusCache = { token: tok, at: Date.now(), st };
      }
    } catch (e) { box.innerHTML = alertBox("error", e.message); return; }
    if (st.enabled) {
      box.innerHTML = `<div id="${id("msg")}"></div>
        <p>চালু আছে — লগইনে নম্বর ও পাসওয়ার্ডের পর
          <strong dir="ltr">${esc(st.masked_email)}</strong>
          ইমেইলে কোড যাবে। কোড শুধু এই ইমেইলেই যাবে।</p>
        <div class="grid2"><div><label>বন্ধ করতে নিজের PIN দিন</label>
          <input id="${id("off-pin")}" type="password"
            inputmode="numeric" dir="ltr"></div></div>
        <div class="btn-row"><button class="btn plain" id="${id("off")}">
          ইমেইল কোড বন্ধ করুন</button></div>`;
      document.getElementById(id("off")).onclick = async () => {
        if (!confirm("ইমেইল কোড বন্ধ করবেন? তারপর শুধু নম্বর ও পাসওয়ার্ডেই লগইন হবে।")) return;
        try {
          const r = await API.rpc("super_2fa_disable", {
            p_token: store.admin.token,
            p_pin: document.getElementById(id("off-pin")).value });
          if (!r || r.ok !== true)
            throw new Error((r && r.error) || "বন্ধ হয়নি।");
          await renderTwoFaPanel(box, prefix, true);
          msg("ok", "ইমেইল কোড বন্ধ হয়েছে।");
        } catch (e) { msg("error", e.message); }
      };
      return;
    }
    box.innerHTML = `<div id="${id("msg")}"></div>
      <p class="muted">চালু করলে লগইনে নম্বর ও পাসওয়ার্ডের পর
        নিজের ইমেইল দিতে হবে, কোড শুধু ওই ইমেইলেই যাবে, কোড
        মিললেই প্যানেল খুলবে। নিজের ইমেইল বসিয়ে কোড মিলিয়ে
        চালু করুন।</p>
      <div class="grid2"><div><label>আমার ইমেইল</label>
        <input id="${id("on-email")}" type="email" dir="ltr"
          value="${esc(st.email || "")}"></div>
      <div id="${id("on-code-wrap")}" hidden><label>ইমেইলে পাওয়া কোড</label>
        <input id="${id("on-code")}" inputmode="numeric"
          autocomplete="one-time-code" dir="ltr"></div></div>
      <div class="btn-row">
        <button class="btn" id="${id("on-send")}">কোড পাঠান</button>
        <button class="btn" id="${id("on-verify")}" hidden>কোড মিলিয়ে চালু করুন</button>
      </div>`;
    let challengeId = null;
    const sendBtn = document.getElementById(id("on-send"));
    sendBtn.onclick = async () => {
      const email = document.getElementById(id("on-email")).value.trim();
      if (!email) { msg("error", "ইমেইল ঠিকানা দিন।"); return; }
      sendBtn.disabled = true; sendBtn.textContent = "পাঠানো হচ্ছে…";
      try {
        const r = await API.rpc("super_2fa_enroll_start",
          { p_token: store.admin.token, p_email: email });
        if (!r || r.ok !== true)
          throw new Error((r && r.error) || "শুরু হয়নি।");
        challengeId = r.challenge_id;
        await super2faSend(challengeId, email);
        document.getElementById(id("on-code-wrap")).hidden = false;
        document.getElementById(id("on-verify")).hidden = false;
        document.getElementById(id("on-code")).focus();
        msg("ok", "কোড পাঠানো হয়েছে। ইমেইল দেখে কোডটি বসান।");
      } catch (e) { msg("error", e.message); }
      finally { sendBtn.disabled = false;
        sendBtn.textContent = "আবার কোড পাঠান"; }
    };
    document.getElementById(id("on-verify")).onclick = async () => {
      try {
        const r = await API.rpc("super_2fa_verify", {
          p_challenge_id: challengeId,
          p_code: document.getElementById(id("on-code")).value.trim() });
        if (!r || r.ok !== true)
          throw new Error((r && r.error) || "কোড মেলেনি।");
        await renderTwoFaPanel(box, prefix, true);
        msg("ok", "ইমেইল কোড চালু হয়েছে। পরের লগইন থেকে কোড লাগবে।");
      } catch (e) { msg("error", e.message); }
    };
  }

  function loginPage(kind, notice, prefillId) {
    const isSuper = kind === "super";
    shell(`<section class="card${isSuper ? " super-login-card" : ""}" style="max-width:440px;margin:0 auto">
      ${isSuper ? superLoginBrand() : ""}
      <h2>${isSuper ? "সুপার অ্যাডমিন লগইন" : "লগইন"}</h2><div id="login-msg">${notice ? alertBox("ok", notice) : ""}</div>
      <form id="login-form">
        <label>ব্যবহারকারীর নাম অথবা মোবাইল নম্বর</label>
        <input name="id" required autocomplete="username" value="${esc(prefillId || "")}"
               placeholder="ব্যবহারকারীর নাম অথবা মোবাইল নম্বর">
        <label>পিন</label>
        <input name="pin" type="password" required inputmode="numeric" autocomplete="current-password">
        <div class="btn-row"><button class="btn" type="submit" style="flex:1">লগইন করুন</button></div>
      </form>
      <p class="muted" style="margin-top:14px">
        <a href="#" id="forgot-pin">পাসওয়ার্ড ভুলে গেছেন?</a></p>
      <p class="muted" style="margin-top:14px">${isSuper
        ? `<a href="https://pathangon.com/">← পাঠাঙ্গনে ফিরে যান</a>`
        : `<a href="#/">← ওয়েবসাইটে ফিরে যান</a>`}</p>
      </section>`, isSuper ? null : publicNav(""), isSuper);
    document.querySelector("main").classList.add("login-main");
    const form = document.getElementById("login-form");
    const msg = document.getElementById("login-msg");
    const doLogin = async (choice) => {
      const r = await oneBoxLogin(
        form.querySelector("[name=id]").value,
        form.querySelector("[name=pin]").value, choice);
      if (r && r.code === "choose_institution") {
        const mine = (r.choices || []).find((c) => c.slug === API.slug);
        if (mine && !choice) return doLogin(mine.choice_id);
        msg.innerHTML = `<div class="alert info">একাধিক প্রতিষ্ঠানে আপনার
          অ্যাকাউন্ট আছে। কোনটায় ঢুকবেন বেছে নিন:</div>
          <div class="btn-row" style="flex-direction:column;align-items:stretch">
          ${(r.choices || []).map((c) => `<button type="button" class="btn plain"
            data-login-choice="${esc(c.choice_id)}">${esc(c.institution_name || "সুপার অ্যাডমিন")}
            (${{ muhtamim: "অ্যাডমিন", accountant: "হিসাবরক্ষক", teacher: "শিক্ষক",
                 guardian: "অভিভাবক", super: "সুপার অ্যাডমিন" }[c.role] || esc(c.role)})</button>`).join("")}
          </div>`;
        msg.querySelectorAll("[data-login-choice]").forEach((b) =>
          b.onclick = async () => {
            msg.innerHTML = "";
            try { await doLogin(b.dataset.loginChoice); }
            catch (e) { msg.innerHTML = loginErrorBox(e.message); }
          });
        return;
      }
      if (r && r.code === "super_2fa") {
        super2faLoginPage(r, form.querySelector("[name=id]").value, kind);
        return;
      }
      if (!r || r.ok !== true) {
        const err = new Error((r && r.error) || "লগইন হয়নি। আবার চেষ্টা করুন।");
        if (!(r && r.code === "trial_expired" && r.show_payment_button === false))
          err.paymentUrl = r && r.payment_url;
        throw err;
      }
      finishOneBoxLogin(r);
    };
    form.addEventListener("submit", async (ev) => {
      ev.preventDefault();
      const btn = form.querySelector("button");
      btn.disabled = true; btn.textContent = "লগইন হচ্ছে…"; msg.innerHTML = "";
      try { await doLogin(null); }
      catch (e) { msg.innerHTML = loginErrorBox(e.message, e.paymentUrl); }
      finally { btn.disabled = false; btn.textContent = "লগইন করুন"; }
    });
    const forgot = document.getElementById("forgot-pin");
    if (forgot) forgot.onclick = (ev) => {
      ev.preventDefault();
      passwordResetBox(msg, kind);
    };
  }

  // ট্রায়াল শেষের বার্তায় প্যাকেজ কেনার লিংকও থাকবে
  function loginErrorBox(message, paymentUrl) {
    if (/ফ্রি ট্রায়ালের মেয়াদ পূর্ণ/.test(message || "")) {
      return `<div class="alert error">${esc(message)}
        <div class="btn-row" style="margin-top:10px">
          <a class="btn" href="${esc(safeUrl(paymentUrl || "https://pathangon.com/payment"))}"
            target="_blank" rel="noopener">প্যাকেজ কিনুন</a></div></div>`;
    }
    return alertBox("error", message);
  }

  // পাসওয়ার্ড ভুলে গেলে প্রতিটা ধাপ আলাদা পূর্ণ পেজ:
  // ১) নম্বর/ইউজারনেম ২) কোডের পেজ (উপরে নম্বর, নিচে আবার পাঠান)
  // ৩) নতুন পাসওয়ার্ডের পেজ ৪) নাম বসানো লগইন পেজ
  function passwordResetBox(msg, kind) {
    // সুপার অ্যাডমিনের প্রতিষ্ঠান (slug) নেই, তাই slug-ওয়ালা
    // password_reset_lookup তাঁর জন্য কাজ করে না। সুপারের ক্ষেত্রে
    // slug-ছাড়া app_password_reset_* পথ: মোবাইল → কোড → সুপার
    // অ্যাকাউন্ট বেছে নতুন PIN।
    const isSuperReset = kind === "super";
    let resetId = null, verifyToken = null, identifier = "", masked = "";
    let superChoice = null;
    // step72: মোবাইল নম্বর দিয়ে reset হলে slug-ছাড়া
    // app_password_reset_* পথ — admin ও guardian দুটোই
    // মিলতে পারে। আগে মোবাইল মানেই guardian ধরা হতো, তাই
    // মোবাইল দিয়ে লগইন করা অ্যাডমিনের কাছে কোড যেত না।
    let useAppReset = false, appChoice = null;
    const page = (title, inner) => {
      const isSuper = kind === "super";
      shell(`<section class="card${isSuper ? " super-login-card" : ""}" style="max-width:440px;margin:0 auto">
        ${isSuper ? superLoginBrand() : ""}
        <h2>${title}</h2><div id="pr-msg"></div>${inner}
        <p class="muted" style="margin-top:14px"><a href="#" id="pr-back">← লগইনে ফিরে যান</a></p>
        </section>`, isSuper ? null : publicNav(""), isSuper);
      document.querySelector("main").classList.add("login-main");
      document.getElementById("pr-back").onclick = (ev) => {
        ev.preventDefault(); loginPage(kind, "", identifier);
      };
      return document.getElementById("pr-msg");
    };
    const busy = (btn, text, prMsg, fn) => async () => {
      btn.disabled = true; const old = btn.textContent; btn.textContent = text;
      try { await fn(); } catch (e) { prMsg.innerHTML = loginErrorBox(e.message); }
      finally { btn.disabled = false; btn.textContent = old; }
    };
    // পেজ ১: নম্বর বা ইউজারনেম
    const pageId = () => {
      const prMsg = page("পাসওয়ার্ড ভুলে গেছেন?", `
        <label>${isSuperReset ? "সুপার অ্যাডমিনের মোবাইল নম্বর"
          : "ব্যবহারকারীর নাম অথবা মোবাইল নম্বর"}</label>
        <input id="pr-id" autocomplete="username" value="${esc(identifier)}"
          ${isSuperReset ? 'inputmode="tel" placeholder="01XXXXXXXXX"' : ""}>
        <div class="btn-row"><button class="btn" id="pr-lookup" type="button" style="flex:1">কোড পাঠান</button></div>`);
      const btn = document.getElementById("pr-lookup");
      document.getElementById("pr-id").focus();
      btn.onclick = busy(btn, "পাঠানো হচ্ছে…", prMsg, async () => {
        const ident = document.getElementById("pr-id").value.trim();
        if (!ident) throw new Error(isSuperReset
          ? "সুপার অ্যাডমিনের মোবাইল নম্বর দিন।"
          : "ব্যবহারকারীর নাম অথবা মোবাইল নম্বর দিন।");
        identifier = ident;
        const mobileLike = /^\+?8801[0-9]{9}$/.test(ident.replace(/[\s-]/g, ""))
          || /^01[0-9]{9}$/.test(ident.replace(/[\s-]/g, ""));
        if (isSuperReset) {
          if (!mobileLike) throw new Error(
            "সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।");
          // এই RPC নিজেই কোড পাঠায় — আলাদা password_reset_send নয়
          const r = await API.rpc("app_password_reset_start",
            { p_mobile: ident });
          if (!r || r.ok !== true)
            throw new Error((r && r.error) || "কোড পাঠানো যায়নি।");
          resetId = r.reset_id; masked = r.masked_mobile || "";
          pageCode();
          return;
        }
        if (mobileLike) {
          const r = await API.rpc("app_password_reset_start",
            { p_mobile: ident });
          if (!r || r.ok !== true)
            throw new Error((r && r.error) || "কোড পাঠানো যায়নি।");
          resetId = r.reset_id; masked = r.masked_mobile || "";
          useAppReset = true; appChoice = null;
          pageCode();
          return;
        }
        const r = await API.rpc("password_reset_lookup", {
          p_slug: API.slug, p_kind: "admin", p_identifier: ident,
        });
        resetId = r.reset_id; masked = r.masked_mobile || "";
        useAppReset = false; appChoice = null;
        await API.rpc("password_reset_send", { p_reset_id: resetId });
        pageCode();
      });
    };
    // পেজ ২: কোডের পেজ, উপরে নম্বর, নিচে আবার কোড পাঠান
    const pageCode = () => {
      const prMsg = page("কোড দিন", `
        <p class="muted">কোড পাঠানো হয়েছে এই নম্বরে: <strong>${esc(masked)}</strong></p>
        <label>SMS-এ পাওয়া ৬ সংখ্যার কোড</label>
        <input id="pr-code" inputmode="numeric" autocomplete="one-time-code">
        <div class="btn-row"><button class="btn" id="pr-verify" type="button" style="flex:1">কোড জমা দিন</button></div>
        <p class="muted" style="margin-top:14px">কোড আসেনি?
          <a href="#" id="pr-resend">আবার কোড পাঠান</a></p>`);
      prMsg.innerHTML = alertBox("ok",
        "SMS পেতে একটু সময় লাগতে পারে, কোডের মেয়াদ ১০ মিনিট।");
      document.getElementById("pr-code").focus();
      const btn = document.getElementById("pr-verify");
      btn.onclick = busy(btn, "মেলানো হচ্ছে…", prMsg, async () => {
        const r = await API.rpc("password_reset_verify_code", {
          p_reset_id: resetId,
          p_code: document.getElementById("pr-code").value.trim(),
        });
        if (!r || r.ok !== true)
          throw new Error((r && r.error) || "কোড মেলেনি। আবার চেষ্টা করুন।");
        verifyToken = r.verify_token;
        if (useAppReset && !isSuperReset) {
          const ch = await API.rpc("app_password_reset_choices", {
            p_reset_id: resetId, p_verify_token: verifyToken });
          if (!ch || ch.ok !== true)
            throw new Error((ch && ch.error) || "আবার শুরু করুন।");
          const mine = (ch.choices || []).filter(
            (c) => c.slug === API.slug);
          if (!mine.length) throw new Error(
            "এই নম্বরে এই প্রতিষ্ঠানে কোনো অ্যাকাউন্ট পাওয়া যায়নি।");
          if (mine.length === 1) {
            appChoice = mine[0].choice_id;
            pageNewPin();
          } else {
            pageChoice(mine);
          }
          return;
        }
        if (isSuperReset) {
          const ch = await API.rpc("app_password_reset_choices", {
            p_reset_id: resetId, p_verify_token: verifyToken });
          if (!ch || ch.ok !== true)
            throw new Error((ch && ch.error) || "আবার শুরু করুন।");
          const mine = (ch.choices || []).find((c) => c.role === "super");
          if (!mine) throw new Error(
            "এই নম্বরে সুপার অ্যাডমিন অ্যাকাউন্ট পাওয়া যায়নি।");
          superChoice = mine.choice_id;
        }
        pageNewPin();
      });
      document.getElementById("pr-resend").onclick = async (ev) => {
        ev.preventDefault();
        try {
          await API.rpc("password_reset_send", { p_reset_id: resetId });
          verifyToken = null;
          prMsg.innerHTML = alertBox("ok", "আবার কোড পাঠানো হয়েছে। মেয়াদ ১০ মিনিট।");
        } catch (e) { prMsg.innerHTML = loginErrorBox(e.message); }
      };
    };
    // একই নম্বরে এই প্রতিষ্ঠানে admin ও guardian দুটোই থাকলে বাছাই
    const pageChoice = (choices) => {
      const roles = { muhtamim: "অ্যাডমিন", accountant: "হিসাবরক্ষক",
        teacher: "শিক্ষক", guardian: "অভিভাবক" };
      const prMsg = page("কোন অ্যাকাউন্টের PIN বদলাবেন?", `
        <div class="btn-row" style="flex-direction:column;align-items:stretch">
        ${choices.map((c) => `<button type="button" class="btn plain"
          data-reset-choice="${esc(c.choice_id)}">${esc(c.institution_name || "")}
          (${esc(roles[c.role] || c.role || "")})</button>`).join("")}
        </div>`);
      prMsg.querySelectorAll("[data-reset-choice]").forEach((b) => {
        b.onclick = () => { appChoice = b.dataset.resetChoice; pageNewPin(); };
      });
    };
    // পেজ ৩: নতুন পাসওয়ার্ড
    const pageNewPin = () => {
      const prMsg = page("নতুন পাসওয়ার্ড দিন", `
        <p class="muted">কোড ঠিক আছে। এবার নতুন পাসওয়ার্ড দিন।</p>
        <label>নতুন PIN (কমপক্ষে ৪ সংখ্যা)</label>
        <input id="pr-pin" type="password" inputmode="numeric" autocomplete="new-password">
        <div class="btn-row"><button class="btn" id="pr-confirm" type="button" style="flex:1">পাসওয়ার্ড বদলে দিন</button></div>`);
      document.getElementById("pr-pin").focus();
      const btn = document.getElementById("pr-confirm");
      btn.onclick = busy(btn, "বদলানো হচ্ছে…", prMsg, async () => {
        const r = (isSuperReset || useAppReset)
          ? await API.rpc("app_password_reset_set_pin", {
              p_reset_id: resetId, p_verify_token: verifyToken,
              p_new_pin: document.getElementById("pr-pin").value,
              p_choice: isSuperReset ? superChoice : appChoice })
          : await API.rpc("password_reset_set_pin", {
              p_reset_id: resetId, p_verify_token: verifyToken,
              p_new_pin: document.getElementById("pr-pin").value,
            });
        if (!r || r.ok !== true)
          throw new Error((r && r.error) || "PIN বদল হয়নি। আবার চেষ্টা করুন।");
        // পেজ ৪: লগইন, উপরে ইউজারনেম/নম্বর বসানো, নিচে পাসওয়ার্ড
        loginPage(kind,
          "PIN বদলে গেছে। এবার নতুন PIN দিয়ে লগইন করুন।", identifier);
        const pinInput = document.querySelector('#login-form [name="pin"]');
        if (pinInput) pinInput.focus();
      });
    };
    pageId();
  }

  async function logout(kind) {
    // চলমান কল/incoming poll আগে বন্ধ (token থাকতেই end/reject
    // signal + call_end পাঠানো হয়), তারপর logout RPC।
    paCallLeaveCleanup(kind === "guardian" ? "guardian" : "admin");
    const s = kind === "guardian" ? store.guardian : store.admin;
    if (s && s.token) { try { await API.rpc("logout", { p_token: s.token }); } catch (_) {} }
    if (kind === "guardian") store.guardian = null;
    else { store.admin = null; subStatusCache = null;
      try { sessionStorage.removeItem("pa_admin_renew_order"); } catch (_) {} }
    location.hash = "#/";
  }



  // ---------- অভিভাবক কল (step60): অনলাইন WebRTC + অফলাইন tel ----------
  // অনলাইন কল: অ্যাডমিন ওয়েবসাইট থেকে অভিভাবকের অ্যাপ/ওয়েবসাইটে
  // বাজবে। সিগন্যাল (offer/answer/ice/accept/reject/end) Supabase
  // RPC দিয়ে যায় — App v1.71-এর হুবহু আকার: সব ডাকে p:{...}
  // wrapper, call_signals ১ সেকেন্ড poll, আসা কল call_pending।
  // শব্দ সরাসরি WebRTC-তে।
  // ICE সার্ভার আসে একই origin-এর /api/call-ice থেকে (প্রতিষ্ঠানের
  // প্যানেল pathangon.com/<slug>-এ থাকে বলে absolute পথ)।
  // অনুমতির আসল যাচাই সার্ভারে: muhtamim সবাইকে, teacher নিজের
  // জামাতের ছাত্রের অভিভাবককে, accountant শুধু guardian_call
  // duty থাকলে — UI শুধু বোতাম দেখানো/লুকানোর কাজ করে।
  const PA_CALL_STUN = [
    { urls: "stun:stun.cloudflare.com:3478" },
    { urls: "stun:stun.l.google.com:19302" },
    { urls: "stun:stun1.l.google.com:19302" },
    { urls: "stun:stun2.l.google.com:19302" },
  ];
  // Ringtone/ringback: WebAudio-তে বানানো, আলাদা file লাগে না।
  // Caller-এর click থেকে AudioContext খুললে শব্দ বাজবে; guardian
  // পর্দায় আগে click না থাকলে browser শব্দ আটকাতে পারে, তখন
  // vibration চলবে আর পর্দায় ছুঁলেই শব্দ শুরু হবে।
  let paCallAudioCtx = null;
  function paCallToneCtx() {
    try {
      if (!paCallAudioCtx)
        paCallAudioCtx = new (window.AudioContext ||
          window.webkitAudioContext)(
          { latencyHint: "interactive", sampleRate: 48000 });
      if (paCallAudioCtx.state === "suspended")
        paCallAudioCtx.resume().catch(() => {});
      return paCallAudioCtx;
    } catch (_) { return null; }
  }
  function paCallBeep(freqs, dur, vol) {
    const ctx = paCallToneCtx();
    if (!ctx || ctx.state !== "running") return;
    const gain = ctx.createGain();
    gain.gain.setValueAtTime(0.0001, ctx.currentTime);
    gain.gain.exponentialRampToValueAtTime(vol || 0.12,
      ctx.currentTime + 0.03);
    gain.gain.exponentialRampToValueAtTime(0.0001,
      ctx.currentTime + dur);
    gain.connect(ctx.destination);
    freqs.forEach((f) => {
      const o = ctx.createOscillator();
      o.type = "sine"; o.frequency.value = f;
      o.connect(gain); o.start(); o.stop(ctx.currentTime + dur);
    });
  }
  function paCallStartRing(session, incoming) {
    paCallStopRing(session);
    const ring = () => {
      if (session.done || session.answered) return;
      if (incoming) {
        paCallBeep([880], 0.35, 0.14);
        setTimeout(() => paCallBeep([660], 0.35, 0.14), 400);
        if (navigator.vibrate) navigator.vibrate([400, 200, 400]);
      } else {
        paCallBeep([440, 480], 1.4, 0.07);
      }
    };
    ring();
    session.ringInt = setInterval(ring, incoming ? 2400 : 4000);
  }
  function paCallStopRing(session) {
    if (session && session.ringInt) clearInterval(session.ringInt);
    if (session) session.ringInt = null;
    if (navigator.vibrate) navigator.vibrate(0);
  }
  let paCall = null; // চলমান কলের session (একবারে একটাই)
  let paGuardianCallTimer = null;
  let paGuardianCallToken = "";
  let paGuardianCallPolling = false;
  let paGuardianIncomingId = ""; // পর্দায় দেখানো incoming কলের id
  let paGuardianDismissedId = ""; // কেটে দেওয়া id — আবার দেখাবে না

  function canGuardianCall() {
    const a = store.admin;
    if (!a) return false;
    if (a.role === "muhtamim" || a.role === "teacher") return true;
    if (a.role === "accountant") return hasDuty("guardian_call");
    return false;
  }
  function paPhoneIcon(cls) {
    return `<svg class="pa-call-ic ${cls || ""}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M22 16.9v3a2 2 0 0 1-2.2 2 19.8 19.8 0 0 1-8.6-3.1 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.13.96.36 1.9.7 2.8a2 2 0 0 1-.45 2.1L8.1 9.9a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-.45c.9.34 1.84.57 2.8.7A2 2 0 0 1 22 16.9z"/></svg>`;
  }
  // অফলাইন কল: tel:+88<11 সংখ্যার মোবাইল>; নম্বর ভুল হলে খালি।
  function paTelHref(mobile) {
    let d = String(mobile || "").replace(/[^0-9]/g, "");
    if (d.startsWith("880")) d = d.slice(2);
    if (!/^01[0-9]{9}$/.test(d)) return "";
    return "tel:+88" + d;
  }
  function paCallRpcError(r, fallback) {
    const e = new Error((r && r.error) || fallback);
    e.code = (r && r.code) || "";
    return e;
  }
  async function paCallRpc(name, args, fallback) {
    const r = await API.rpc(name, args);
    if (r && r.ok === false) throw paCallRpcError(r, fallback);
    return r;
  }
  // অবস্থার নাম backend-এ যাই হোক, এখানে এক আকারে আনা হয়।
  function paCallStatusOf(obj) {
    const s = String((obj && (obj.status || obj.state)) || "")
      .trim().toLowerCase();
    if (["ringing", "pending", "calling", "created", "initiated",
      "waiting"].includes(s)) return "ringing";
    if (["answered", "connected", "active", "in_call", "ongoing",
      "accepted"].includes(s)) return "answered";
    if (["declined", "rejected"].includes(s)) return "declined";
    if (["missed", "expired", "no_answer", "timeout"].includes(s))
      return "missed";
    if (["cancelled", "canceled"].includes(s)) return "cancelled";
    if (["ended", "completed", "finished", "hung_up"].includes(s))
      return "ended";
    if (["failed", "error"].includes(s)) return "failed";
    return s;
  }
  function paCallIdOf(obj) {
    return String((obj && (obj.call_id || obj.id)) || "");
  }
  function paCallTerminalText(session, status) {
    if (status === "declined")
      return session.kind === "guardian"
        ? "কল কেটে দেওয়া হয়েছে।"
        : "অভিভাবক কল কেটে দিয়েছেন।";
    if (status === "missed")
      return session.kind === "guardian"
        ? "কলটি ধরা হয়নি।"
        : "অভিভাবক কল ধরেননি।";
    if (status === "cancelled")
      return session.kind === "guardian"
        ? "প্রতিষ্ঠান থেকে কল বাতিল করা হয়েছে।"
        : "কল বাতিল করা হয়েছে।";
    if (status === "failed")
      return "কল সংযোগ করা যায়নি। আবার চেষ্টা করুন।";
    return "কল শেষ হয়েছে।";
  }
  function paCallClock(sec) {
    const m = Math.floor(sec / 60), s = sec % 60;
    const two = (n) => bnNum(String(n).padStart(2, "0"));
    return two(m) + ":" + two(s);
  }

  // কল পর্দা (menu / বাজছে / সংযুক্ত / আসা কল — সব একই খোলসে)
  function paCallModal(html) {
    paCallCloseModal();
    const back = document.createElement("div");
    back.className = "modal-back pa-call-back";
    back.id = "pa-call-back";
    back.innerHTML = `<div class="modal pa-call-modal" role="dialog"
      aria-modal="true">${html}</div>`;
    document.body.appendChild(back);
    return back;
  }
  function paCallCloseModal() {
    const old = document.getElementById("pa-call-back");
    if (old) old.remove();
  }
  function paCallScreenHtml(session, statusText) {
    const title = session.kind === "guardian"
      ? (session.callerName || session.institutionName || "প্রতিষ্ঠান")
      : (session.guardianName || "অভিভাবক");
    const sub = [
      session.studentName ? "শিক্ষার্থী: " + session.studentName : "",
      session.kind === "guardian" && session.institutionName
        ? session.institutionName : "",
      session.kind === "caller" && session.institutionName
        ? session.institutionName : "",
    ].filter(Boolean).join(" · ");
    return `<div class="pa-call-avatar${session.ringing ? " is-ringing" : ""}"
        aria-hidden="true">${paPhoneIcon("pa-call-ic-lg")}</div>
      <h2 class="pa-call-title">${esc(title)}</h2>
      ${sub ? `<p class="muted pa-call-sub">${esc(sub)}</p>` : ""}
      <p class="pa-call-status" id="pa-call-status" aria-live="polite">
        ${esc(statusText || "")}</p>
      <p class="pa-call-timer" id="pa-call-timer" hidden>০০:০০</p>
      <div class="pa-call-controls" id="pa-call-controls"></div>`;
  }
  function paCallPaint(session, statusText) {
    if (!session.back || !document.body.contains(session.back)) return;
    const st = session.back.querySelector("#pa-call-status");
    if (st && statusText) st.textContent = statusText;
    const av = session.back.querySelector(".pa-call-avatar");
    if (av) av.classList.toggle("is-ringing", !!session.ringing);
    paCallPaintControls(session);
  }
  function paCallPaintControls(session) {
    if (!session.back) return;
    const box = session.back.querySelector("#pa-call-controls");
    if (!box) return;
    if (session.done) {
      box.innerHTML = `<button type="button" class="btn plain"
        id="pa-call-close">বন্ধ করুন</button>`;
      box.querySelector("#pa-call-close").onclick = () => {
        if (paCall === session) paCall = null;
        paCallCloseModal();
      };
      return;
    }
    if (session.incoming && !session.answered) {
      box.innerHTML = `
        <button type="button" class="btn pa-call-answer" id="pa-call-answer">
          ${paPhoneIcon()} ধরুন</button>
        <button type="button" class="btn danger pa-call-end" id="pa-call-decline">
          ${paPhoneIcon("is-down")} কাটুন</button>`;
      box.querySelector("#pa-call-answer").onclick = () =>
        paGuardianAnswer(session);
      box.querySelector("#pa-call-decline").onclick = () =>
        paCallHangup(session);
      return;
    }
    box.innerHTML = `
      <button type="button" class="btn plain pa-call-mute" id="pa-call-mute"
        aria-pressed="${session.muted ? "true" : "false"}"
        ${session.stream ? "" : "disabled"}>
        ${session.muted ? "মাইক চালু করুন" : "মাইক বন্ধ করুন"}</button>
      <button type="button" class="btn plain pa-call-speaker"
        id="pa-call-speaker"
        aria-pressed="${session.speaker ? "true" : "false"}">
        ${session.speaker ? "লাউডস্পিকার বন্ধ" : "লাউডস্পিকার"}</button>
      <button type="button" class="btn danger pa-call-end" id="pa-call-end">
        ${paPhoneIcon("is-down")} শেষ করুন</button>
      ${session.speakerNote ? `<p class="muted pa-call-note">${
        esc(session.speakerNote)}</p>` : ""}`;
    box.querySelector("#pa-call-speaker").onclick = () =>
      paCallToggleSpeaker(session);
    box.querySelector("#pa-call-mute").onclick = () => {
      session.muted = !session.muted;
      (session.stream ? session.stream.getAudioTracks() : [])
        .forEach((t) => { t.enabled = !session.muted; });
      paCallPaintControls(session);
    };
    box.querySelector("#pa-call-end").onclick = () =>
      paCallHangup(session);
  }
  async function paCallToggleSpeaker(session) {
    session.speaker = !session.speaker;
    session.speakerNote = "";
    const audio = session.remoteAudio;
    try {
      if (!audio || typeof audio.setSinkId !== "function")
        throw new Error("unsupported");
      let sink = "";
      if (session.speaker && navigator.mediaDevices &&
          navigator.mediaDevices.enumerateDevices) {
        const devs = await navigator.mediaDevices.enumerateDevices();
        const outs = devs.filter((d) => d.kind === "audiooutput");
        const spk = outs.find((d) =>
          /speaker|লাউড/i.test(d.label || "")) ||
          outs.find((d) => d.deviceId &&
            d.deviceId !== "default" &&
            d.deviceId !== "communications");
        sink = spk ? spk.deviceId : "";
        if (!sink) throw new Error("no_speaker");
      }
      await audio.setSinkId(sink);
      if (audio.paused) audio.play().catch(() => {});
    } catch (_) {
      session.speakerNote = session.speaker
        ? "এই ব্রাউজারে লাউডস্পিকার বদলানো যায় না; ফোনের " +
          "volume বোতামে শব্দ বাড়ান।"
        : "";
      if (session.speaker) session.speaker = false;
    }
    paCallPaintControls(session);
  }
  function paCallStartTimer(session) {
    if (session.timerInt) return;
    session.connectedAt = Date.now();
    const el = session.back &&
      session.back.querySelector("#pa-call-timer");
    if (el) { el.hidden = false; el.textContent = paCallClock(0); }
    session.timerInt = setInterval(() => {
      const t = session.back &&
        session.back.querySelector("#pa-call-timer");
      if (t) t.textContent = paCallClock(
        Math.floor((Date.now() - session.connectedAt) / 1000));
    }, 1000);
  }
  // সব বন্ধ: poll, timer, মাইক, peer connection, দূরের শব্দ।
  function paCallCleanup(session) {
    if (!session) return;
    paCallStopRing(session);
    [session.signalInt, session.statusInt, session.timerInt,
      session.ringTimer]
      .forEach((t) => { if (t) clearInterval(t); });
    if (session.feedbackRaf) clearTimeout(session.feedbackRaf);
    session.signalInt = session.statusInt = session.timerInt =
      session.ringTimer = null;
    if (session.pc) {
      try { session.pc.onicecandidate = null; } catch (_) {}
      try { session.pc.ontrack = null; } catch (_) {}
      try { session.pc.onconnectionstatechange = null; } catch (_) {}
      try { session.pc.close(); } catch (_) {}
      session.pc = null;
    }
    if (session.stream) {
      session.stream.getTracks().forEach((t) => {
        try { t.stop(); } catch (_) {}
      });
      session.stream = null;
    }
    if (session.remoteAudio) {
      try { session.remoteAudio.pause(); } catch (_) {}
      session.remoteAudio.srcObject = null;
      session.remoteAudio.remove();
      session.remoteAudio = null;
    }
    if (session.remoteStream) {
      session.remoteStream.getTracks().forEach((t) => {
        try { t.stop(); } catch (_) {}
      });
      session.remoteStream = null;
    }
    // দ্বিতীয় কলের জন্য পুরনো অবস্থা কিছুই থাকবে না
    session.iceQueue = [];
    session.processedSignals.clear();
    session.seenSdp.clear();
    session.sentIce.clear();
    session.lastSignalId = 0;
    session.remoteSet = false;
    session.answering = false;
    session.feedbackGuardOn = false;
  }
  // শেষ অবস্থা দেখিয়ে পরিষ্কার করা; পর্দা ব্যবহারকারী বন্ধ করবেন।
  function paCallFinish(session, text) {
    if (session.done) return;
    session.done = true;
    session.ringing = false;
    paCallCleanup(session);
    if (session.kind === "guardian") {
      paGuardianIncomingId = "";
      if (session.callId) paGuardianDismissedId = session.callId;
    }
    if (paCall === session) paCall = null;
    if (!session.back || !document.body.contains(session.back)) {
      session.back = paCallModal(paCallScreenHtml(session, text));
    }
    paCallPaint(session, text);
  }
  // দূরে শেষের খবর: আগে signal (reject/end), তারপর call_end RPC।
  // পর্দা সঙ্গে সঙ্গে বন্ধ হয়; এই পাঠানো পেছনে চলতে থাকে। signal
  // আটকে গেলে ২.৫ সেকেন্ড পরে call_end এমনিতেই যাবে।
  function paCallEndRemote(session, signalKind) {
    if (!session.callId || !session.token) return;
    const callId = session.callId, token = session.token;
    const send = signalKind
      ? API.rpc("call_signal_send", { p_token: token,
          p: { call_id: callId, kind: signalKind, payload: {} } })
          .catch(() => {})
      : Promise.resolve();
    Promise.race([send,
      new Promise((r) => setTimeout(r, 2500))]).then(() =>
      API.rpc("call_end", { p_token: token,
        p: { call_id: callId } }).catch(() => {}));
  }
  // নিজে কাটা: অভিভাবক না ধরেই কাটলে reject, বাকি সব ক্ষেত্রে
  // (admin বাজতে থাকা অবস্থায় বাতিল, দুই দিকেরই সংযুক্ত কল
  // শেষ) end signal; দুটোতেই শেষে call_end।
  function paCallHangup(session) {
    if (!session || session.done) return;
    paCallEndRemote(session,
      session.kind === "guardian" && !session.answered
        ? "reject" : "end");
    paCallFinish(session, session.answered
      ? "কল শেষ হয়েছে।"
      : session.kind === "guardian"
        ? "কল কেটে দেওয়া হয়েছে।" : "কল বাতিল করা হয়েছে।");
  }
  async function paCallFetchIce(session) {
    try {
      const r = await fetch("/api/call-ice", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ token: session.token,
          call_id: session.callId }),
      });
      const data = await r.json().catch(() => null);
      if (!r.ok || !data || data.ok === false || !data.iceServers)
        throw new Error((data && data.message_bn) || "ice_failed");
      // Cloudflare object আকারে দিতে পারে; RTCPeerConnection-এ
      // array লাগে বলে object হলে মুড়ে দেওয়া হয়।
      return Array.isArray(data.iceServers)
        ? data.iceServers : [data.iceServers];
    } catch (_) {
      // ICE API না পেলেও public STUN দিয়ে চেষ্টা চলুক।
      return PA_CALL_STUN;
    }
  }
  async function paCallMic(session) {
    if (!navigator.mediaDevices ||
        !navigator.mediaDevices.getUserMedia ||
        typeof RTCPeerConnection === "undefined") {
      throw new Error("এই ব্রাউজারে অনলাইন কল চলবে না। " +
        "অফলাইন কলে মোবাইল নম্বরে কল করুন।");
    }
    const micConstraints = (exact) => ({
        audio: {
          echoCancellation: exact ? { exact: true } : true,
          noiseSuppression: exact ? { exact: true } : true,
          autoGainControl: exact ? { exact: false } : false,
          channelCount: { ideal: 1 },
          sampleRate: { ideal: 48000 },
          sampleSize: { ideal: 16 },
          latency: { ideal: 0.01 },
        },
        video: false,
      });
    try {
      try {
        return await navigator.mediaDevices.getUserMedia(
          micConstraints(true));
      } catch (_) {
        return await navigator.mediaDevices.getUserMedia(
          micConstraints(false));
      }
    } catch (_) {
      throw new Error("মাইকের অনুমতি পাওয়া যায়নি। ব্রাউজারের " +
        "ঠিকানার পাশের তালা/সেটিংস থেকে মাইক চালু করে আবার চেষ্টা করুন।");
    }
  }
  // Opus mono + FEC + ptime 20ms: কথা দ্রুত (latency কম),
  // noise কম, bitrate সীমিত।
  function paCallTuneSdp(sdp) {
    let out = String(sdp || "").replace(/a=ptime:\d+\r?\n/g, "");
    out = out.replace(
      /a=fmtp:(\d+) ([^\r\n]*)/g, (m, pt, params) => {
        if (!/opus/i.test(m) && !/minptime/i.test(params)) return m;
        const clean = params.split(";").map((s) => s.trim())
          .filter((s) => s && !/^(stereo|sprop-stereo|useinbandfec|usedtx|minptime|maxaveragebitrate|maxplaybackrate)=/i.test(s));
        clean.push("stereo=0", "sprop-stereo=0", "useinbandfec=1",
          "usedtx=0", "minptime=10",
          "maxaveragebitrate=32000", "maxplaybackrate=48000");
        return "a=fmtp:" + pt + " " + clean.join(";") +
          "\r\na=ptime:20";
      });
    return out;
  }
  // Receiver jitter buffer ছোট: কথা জমিয়ে না রেখে সঙ্গে সঙ্গে
  // বাজবে (support থাকলে)। Sender priority high।
  function paCallLowLatency(pc) {
    try {
      pc.getReceivers().forEach((r) => {
        try { r.jitterBufferTarget = 30; } catch (_) {}
        try { r.playoutDelayHint = 0; } catch (_) {}
      });
      pc.getSenders().forEach((sd) => {
        try {
          const params = sd.getParameters();
          (params.encodings || []).forEach((e) => {
            e.priority = "high"; e.networkPriority = "high";
          });
          sd.setParameters(params).catch(() => {});
        } catch (_) {}
      });
    } catch (_) {}
  }
  function paCallMakePeer(session, iceServers) {
    if (session.pc) return session.pc; // একটাই peer, একটাই stream
    const pc = new RTCPeerConnection({ iceServers,
      iceCandidatePoolSize: 4, bundlePolicy: "max-bundle",
      rtcpMuxPolicy: "require" });
    session.pc = pc;
    const seen = new Set();
    session.stream.getAudioTracks().forEach((t) => {
      if (seen.has(t.id)) return;
      seen.add(t.id);
      pc.addTrack(t, session.stream);
    });
    document.querySelectorAll("audio.pa-remote-audio")
      .forEach((el) => { try { el.pause(); } catch (_) {}
        el.srcObject = null; el.remove(); });
    const audio = document.createElement("audio");
    audio.className = "pa-remote-audio";
    audio.autoplay = true;
    audio.playsInline = true;
    audio.setAttribute("playsinline", "");
    audio.volume = 0.7;
    // display:none হলে কিছু mobile browser শব্দ আটকে দেয়;
    // তাই ১px করে পর্দায় রাখা হয়।
    audio.style.cssText = "position:fixed;width:1px;height:1px;" +
      "opacity:0;pointer-events:none;bottom:0;left:0";
    document.body.appendChild(audio);
    session.remoteAudio = audio;
    pc.ontrack = (ev) => {
      paCallStopRing(session); // কথা এলেই ringback/ringtone বন্ধ
      if (ev.track.kind !== "audio") return;
      // একটাই remote stream, একটাই track — duplicate হলে echo।
      let stream = session.remoteStream;
      if (!stream) {
        stream = (ev.streams && ev.streams[0]) || new MediaStream();
        session.remoteStream = stream;
      }
      stream.getAudioTracks().forEach((t) => {
        if (t.id !== ev.track.id) stream.removeTrack(t);
      });
      if (!stream.getTracks().some((t) => t.id === ev.track.id))
        stream.addTrack(ev.track);
      if (audio.srcObject !== stream) audio.srcObject = stream;
      paCallLowLatency(pc);
      paCallFeedbackGuard(session, stream);
      audio.muted = false;
      audio.play().catch(() => {
        // autoplay আটকালে প্রথম ছোঁয়াতেই শব্দ চালু হবে।
        const kick = () => { audio.play().catch(() => {}); };
        document.addEventListener("pointerdown", kick,
          { once: true });
      });
    };
    pc.onicecandidate = (ev) => {
      if (!ev.candidate || session.done) return;
      const payload = ev.candidate.toJSON
        ? ev.candidate.toJSON() : ev.candidate;
      session.sentIce.add(JSON.stringify(payload));
      paCallSendSignal(session, "ice", payload);
    };
    const onConnected = () => {
      if (session.done || session.connectedOnce) return;
      session.connectedOnce = true;
      session.ringing = false;
      session.answered = true;
      paCallStopRing(session);
      paCallPaint(session, "সংযুক্ত");
      paCallStartTimer(session);
    };
    pc.onconnectionstatechange = () => {
      if (session.done) return;
      const st = pc.connectionState;
      if (st === "connected") onConnected();
      else if (st === "disconnected") {
        paCallPaint(session, "সংযোগ দুর্বল হচ্ছে…");
        paCallMaybeRestart(session, 8000);
      } else if (st === "failed") {
        if (!paCallMaybeRestart(session, 0)) {
          paCallEndRemote(session, "end");
          paCallFinish(session,
            "কল সংযোগ করা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন, " +
            "অথবা অফলাইন কলে মোবাইল নম্বরে কল করুন।");
        }
      }
    };
    pc.oniceconnectionstatechange = () => {
      if (session.done) return;
      const st = pc.iceConnectionState;
      if (st === "connected" || st === "completed") onConnected();
      else if (st === "failed") paCallMaybeRestart(session, 0);
    };
    return pc;
  }

  // Feedback loop রোধ: দূরের শব্দ জোরে এলে নিজের মাইক সাময়িক
  // নামিয়ে দেওয়া হয়, যাতে speaker-এর শব্দ mic ধরে আবার
  // ফিরে না যায় (২ সেকেন্ড পরপর repeat + noise-এর মূল কারণ)।
  function paCallFeedbackGuard(session, stream) {
    if (session.feedbackGuardOn) return;
    session.feedbackGuardOn = true;
    try {
      const ctx = paCallToneCtx();
      if (!ctx) return;
      const src = ctx.createMediaStreamSource(stream);
      const an = ctx.createAnalyser();
      an.fftSize = 256;
      src.connect(an);
      const buf = new Uint8Array(an.frequencyBinCount);
      let ducked = false, quietSince = 0;
      const tick = () => {
        if (session.done) return;
        an.getByteTimeDomainData(buf);
        let peak = 0;
        for (const v of buf) peak = Math.max(peak, Math.abs(v - 128));
        const loud = peak > 20;
        if (loud && !ducked && !session.muted && session.stream) {
          ducked = true;
          session.stream.getAudioTracks()
            .forEach((t) => { t.enabled = false; });
        } else if (!loud && ducked) {
          if (!quietSince) quietSince = Date.now();
          if (Date.now() - quietSince > 180) {
            ducked = false; quietSince = 0;
            if (!session.muted && session.stream)
              session.stream.getAudioTracks()
                .forEach((t) => { t.enabled = true; });
          }
        } else if (loud) quietSince = 0;
        session.feedbackRaf = setTimeout(tick, 40);
      };
      tick();
    } catch (_) {}
  }
  // ICE আটকালে caller একবার ICE restart offer পাঠায়; guardian
  // নতুন offer পেয়ে আবার answer দেয় (নিচে renegotiation)।
  function paCallMaybeRestart(session, delay) {
    if (session.done || session.kind !== "caller" ||
        session.restarted || session.connectedOnce || !session.pc) return false;
    session.restarted = true;
    const go = async () => {
      if (session.done || !session.pc) return;
      try {
        paCallPaint(session, "আবার সংযোগের চেষ্টা হচ্ছে…");
        const offer = await session.pc.createOffer(
          { iceRestart: true });
        await session.pc.setLocalDescription(offer);
        session.remoteSet = false;
        await paCallSendSignalRetry(session, "offer",
          { type: offer.type, sdp: paCallTuneSdp(offer.sdp) });
      } catch (_) {}
    };
    if (delay) setTimeout(go, delay); else go();
    return true;
  }
  // App নানা আকারে পাঠাতে পারে: {type,sdp}, {sdp:{type,sdp}},
  // {description:{...}}, ICE-তে {candidate:{...}} ইত্যাদি।
  function paCallSdpOf(payload, kind) {
    let d = payload;
    if (d && typeof d.sdp === "object") d = d.sdp;
    if (d && d.description) d = d.description;
    if (!d || typeof d.sdp !== "string") return null;
    return { type: d.type || kind, sdp: d.sdp };
  }
  function paCallIceOf(payload) {
    let c = payload;
    if (c && c.candidate && typeof c.candidate === "object")
      c = c.candidate;
    if (!c || typeof c.candidate !== "string") return null;
    return { candidate: c.candidate,
      sdpMid: c.sdpMid !== undefined ? c.sdpMid : null,
      sdpMLineIndex: c.sdpMLineIndex !== undefined
        ? c.sdpMLineIndex : null,
      usernameFragment: c.usernameFragment || undefined };
  }
  function paCallSendSignal(session, kind, payload) {
    if (!session.callId || session.done) return Promise.resolve(null);
    return API.rpc("call_signal_send", {
      p_token: session.token,
      p: { call_id: session.callId, kind, payload: payload || {} },
    }).catch(() => null);
  }
  // offer/answer পাঠানো ব্যর্থ হলে নীরবে আটকে না থেকে আবার পাঠানো:
  // server ok না বলা পর্যন্ত প্রতি ২ সেকেন্ডে, সর্বোচ্চ ১০ বার।
  async function paCallSendSignalRetry(session, kind, payload) {
    for (let i = 0; i < 10; i++) {
      if (session.done) return false;
      const r = await paCallSendSignal(session, kind, payload);
      if (r && r.ok !== false) return true;
      await new Promise((res) => setTimeout(res, 2000));
    }
    return false;
  }
  async function paCallApplySignal(session, sig) {
    if (!sig || session.done) return;
    const sigId = Number(sig.id);
    if (Number.isFinite(sigId)) {
      if (session.processedSignals.has(sigId)) return;
      session.processedSignals.add(sigId);
    }
    const kind = String(sig.kind || "").toLowerCase();
    // অবস্থার signal: payload লাগে না ({} বা খালি আসতে পারে)।
    // নিজের পাঠানো ফিরে এলেও ক্ষতি নেই — নিজে কাটলে done আগেই
    // true, আর নিজের accept-এ অবস্থা একই থাকে।
    if (kind === "accept") {
      if (session.kind === "caller" && !session.answered) {
        session.answered = true;
        session.ringing = false;
        paCallStopRing(session);
        if (session.ringTimer) clearTimeout(session.ringTimer);
        paCallPaint(session, "সংযুক্ত হচ্ছে…");
      }
      return;
    }
    if (kind === "reject") {
      if (session.kind === "caller")
        paCallFinish(session, paCallTerminalText(session, "declined"));
      return;
    }
    if (kind === "end") {
      paCallFinish(session, paCallTerminalText(session,
        session.kind === "guardian" && !session.answered
          ? "cancelled" : "ended"));
      return;
    }
    if (!session.pc) return;
    let payload = sig.payload;
    if (typeof payload === "string") {
      try { payload = JSON.parse(payload); } catch (_) { return; }
    }
    if (!payload || typeof payload !== "object") return;
    // নিজের পাঠানো signal ফিরে এলে বাদ (poll দুই দিকেরই দিতে পারে)
    if ((kind === "offer" && session.kind === "caller") ||
        (kind === "answer" && session.kind === "guardian")) return;
    try {
      if (kind === "offer" && session.kind === "guardian") {
        const desc = paCallSdpOf(payload, "offer");
        if (!desc || session.seenSdp.has(desc.sdp)) return;
        session.seenSdp.add(desc.sdp);
        await session.pc.setRemoteDescription(desc);
        session.remoteSet = true;
        await paCallFlushIce(session);
        const answer = await session.pc.createAnswer();
        await session.pc.setLocalDescription(answer);
        // ধরার খবর accept আগেই গেছে; এখানে WebRTC answer।
        await paCallSendSignalRetry(session, "answer",
          { type: answer.type, sdp: paCallTuneSdp(answer.sdp) });
      } else if (kind === "answer" && session.kind === "caller") {
        const desc = paCallSdpOf(payload, "answer");
        if (!desc || session.seenSdp.has(desc.sdp)) return;
        session.seenSdp.add(desc.sdp);
        await session.pc.setRemoteDescription(desc);
        session.remoteSet = true;
        session.ringing = false;
        session.answered = true;
        if (session.ringTimer) clearTimeout(session.ringTimer);
        paCallPaint(session, "সংযুক্ত হচ্ছে…");
        await paCallFlushIce(session);
      } else if (kind === "ice" || kind === "candidate") {
        const cand = paCallIceOf(payload);
        if (!cand) return;
        if (session.sentIce.has(JSON.stringify(payload))) return;
        if (!session.remoteSet) { session.iceQueue.push(cand); return; }
        await session.pc.addIceCandidate(cand);
      }
    } catch (_) { /* একটা signal ব্যর্থ হলে বাকিগুলো চলবে */ }
  }
  async function paCallFlushIce(session) {
    const queued = session.iceQueue.splice(0);
    for (const c of queued) {
      try { await session.pc.addIceCandidate(c); } catch (_) {}
    }
  }
  function paCallHandleStatus(session, raw) {
    const status = paCallStatusOf(raw);
    if (!status || session.done) return;
    if (["declined", "missed", "cancelled", "ended", "failed"]
        .includes(status)) {
      // নিজে শেষ করে থাকলে done আগেই true; এখানে অন্য দিকের খবর।
      paCallFinish(session, paCallTerminalText(session, status));
      return;
    }
    if (status === "answered" && !session.answered) {
      session.answered = true;
      session.ringing = false;
      paCallPaint(session, "সংযুক্ত হচ্ছে…");
    }
  }
  function paCallStartPolls(session) {
    if (session.signalInt || session.done) return;
    const pollSignals = async () => {
      if (session.done || session.signalPolling) return;
      session.signalPolling = true;
      try {
        const r = await API.rpc("call_signals", {
          p_token: session.token,
          p: { call_id: session.callId,
            after_id: session.lastSignalId || 0 },
        });
        if (r && r.ok === false) throw paCallRpcError(r, "");
        const signals = (r && Array.isArray(r.signals))
          ? r.signals : [];
        for (const sig of signals) {
          const id = Number(sig && sig.id);
          if (Number.isFinite(id) &&
              Number.isFinite(Number(session.lastSignalId)) &&
              id > Number(session.lastSignalId || 0))
            session.lastSignalId = id;
          await paCallApplySignal(session, sig);
          if (session.done) break;
        }
        if (r && r.last_id !== undefined && r.last_id !== null) {
          // last_id সংখ্যা হোক বা অন্য আকারের, backend যা দিল
          // পরের poll-এ হুবহু সেটাই ফেরত যাবে।
          const lid = Number(r.last_id);
          if (Number.isFinite(lid) &&
              Number.isFinite(Number(session.lastSignalId)))
            session.lastSignalId = Math.max(lid,
              Number(session.lastSignalId) || 0);
          else session.lastSignalId = r.last_id;
        }
        // status এলে সেটাও মানা হয় (missed/ended ইত্যাদি);
        // না এলেও accept/reject/end signal-এই অবস্থা বদলায়।
        if (r && r.status) paCallHandleStatus(session, r);
      } catch (_) { /* পরের poll-এ আবার চেষ্টা */ }
      finally { session.signalPolling = false; }
    };
    pollSignals();
    session.signalInt = setInterval(pollSignals, 1000);
  }
  function paCallNewSession(kind, token) {
    return {
      kind, token, callId: "", pc: null, stream: null,
      remoteAudio: null, back: null, ringing: true, answered: false,
      incoming: false, done: false, muted: false, remoteSet: false,
      iceQueue: [], sentIce: new Set(), lastSignalId: 0,
      processedSignals: new Set(), seenSdp: new Set(),
      signalInt: null, statusInt: null, timerInt: null,
      signalPolling: false, statusPolling: false, connectedAt: 0,
      ringTimer: null, answering: false, ringInt: null,
      speaker: false, speakerNote: "", restarted: false,
      connectedOnce: false, remoteStream: null,
      studentName: "", guardianName: "", callerName: "",
      institutionName: "",
    };
  }

  // ছাত্রের সারি/বিস্তারি থেকে: অনলাইন না অফলাইন — ছোট menu।
  function openGuardianCallMenu(st) {
    if (!st || !canGuardianCall()) return;
    if (paCall && !paCall.done) {
      paCallModal(`<h2 class="pa-call-title">কল চলছে</h2>
        <p class="pa-call-status">একটি কল ইতিমধ্যে চলছে। সেটি শেষ
          করে আবার চেষ্টা করুন।</p>
        <div class="pa-call-controls">
          <button type="button" class="btn plain" id="pa-call-menu-close">
            বন্ধ করুন</button></div>`);
      document.getElementById("pa-call-menu-close").onclick = () => {
        paCallCloseModal();
        if (paCall && paCall.back) document.body.appendChild(paCall.back);
      };
      return;
    }
    const tel = paTelHref(st.guardian_mobile);
    const back = paCallModal(`
      <div class="pa-call-avatar" aria-hidden="true">
        ${paPhoneIcon("pa-call-ic-lg")}</div>
      <h2 class="pa-call-title">অভিভাবককে কল করুন</h2>
      <p class="muted pa-call-sub">${esc(st.guardian_name || "অভিভাবক")}
        ${st.name ? " · শিক্ষার্থী: " + esc(st.name) : ""}</p>
      <div class="pa-call-options">
        <button type="button" class="btn pa-call-option"
          id="pa-call-online">${paPhoneIcon()}
          <span><strong>অনলাইন কল</strong>
          <small>অভিভাবকের অ্যাপে বাজবে</small></span></button>
        ${tel ? `<a class="btn plain pa-call-option" href="${esc(tel)}">
          ${paPhoneIcon()}
          <span><strong>অফলাইন কল</strong>
          <small>${esc(st.guardian_mobile)} নম্বরে সরাসরি কল</small></span></a>`
        : `<button type="button" class="btn plain pa-call-option" disabled>
          ${paPhoneIcon()}
          <span><strong>অফলাইন কল</strong>
          <small>অভিভাবকের মোবাইল নম্বর ঠিক নেই</small></span></button>`}
      </div>
      <div class="pa-call-controls">
        <button type="button" class="btn plain" id="pa-call-menu-close">
          বাতিল</button></div>`);
    back.querySelector("#pa-call-menu-close").onclick =
      () => paCallCloseModal();
    back.querySelector("#pa-call-online").onclick = () => {
      paCallToneCtx();
      startGuardianOnlineCall(st);
    };
  }

  async function startGuardianOnlineCall(st) {
    const a = store.admin;
    if (!a || !a.token) return;
    if (paCall && paCall.done) { paCallCleanup(paCall); paCall = null; }
    document.querySelectorAll("audio.pa-remote-audio")
      .forEach((el) => { try { el.pause(); } catch (_) {}
        el.srcObject = null; el.remove(); });
    const session = paCallNewSession("caller", a.token);
    session.studentName = st.name || "";
    session.guardianName = st.guardian_name || "";
    session.institutionName = settings().name || "";
    paCall = session;
    session.back = paCallModal(
      paCallScreenHtml(session, "মাইক চালু হচ্ছে…"));
    paCallPaintControls(session);
    try {
      session.stream = await paCallMic(session);
      if (session.done) { paCallCleanup(session); return; }
      paCallPaint(session, "কল করা হচ্ছে…");
      const r = await paCallRpc("call_start",
        { p_token: session.token,
          p: { student_id: st.id,
            guardian_mobile: st.guardian_mobile } },
        "কল শুরু করা যায়নি। আবার চেষ্টা করুন।");
      session.callId = paCallIdOf(r);
      if (!session.callId)
        throw new Error("কল শুরু করা যায়নি। আবার চেষ্টা করুন।");
      if (r.student_name) session.studentName = r.student_name;
      if (r.guardian_name) session.guardianName = r.guardian_name;
      if (r.institution_name)
        session.institutionName = r.institution_name;
      if (session.done) { // মাইক/call_start চলাকালে কেটে দিয়েছেন
        paCallEndRemote(session, "end");
        paCallCleanup(session);
        return;
      }
      session.back.innerHTML = `<div class="modal pa-call-modal"
        role="dialog" aria-modal="true">${
        paCallScreenHtml(session, "বাজছে… অভিভাবকের অ্যাপে কল যাচ্ছে")}</div>`;
      paCallPaintControls(session);
      const iceServers = await paCallFetchIce(session);
      if (session.done) { paCallCleanup(session); return; }
      const pc = paCallMakePeer(session, iceServers);
      const offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      await paCallSendSignalRetry(session, "offer",
        { type: offer.type, sdp: paCallTuneSdp(offer.sdp) });
      paCallStartPolls(session);
      paCallStartRing(session, false);
      session.ringTimer = setTimeout(() => {
        if (session.done || session.answered) return;
        paCallEndRemote(session, "end");
        paCallFinish(session,
          paCallTerminalText(session, "missed"));
      }, 50000);
    } catch (e) {
      // কল তৈরি হয়ে গিয়ে থাকলে বাতিল করে দেওয়া হয়, যাতে
      // অভিভাবকের ফোনে অযথা বাজতে না থাকে।
      if (session.callId && !session.done)
        paCallEndRemote(session, "end");
      if (!session.done)
        paCallFinish(session, e.message ||
          "কল শুরু করা যায়নি। আবার চেষ্টা করুন।");
      else paCallCleanup(session);
    }
  }

  // ---------- অভিভাবক ওয়েবসাইটে আসা কল ----------
  function stopGuardianCallPoll() {
    if (paGuardianCallTimer) clearInterval(paGuardianCallTimer);
    paGuardianCallTimer = null;
    paGuardianCallToken = "";
  }
  function startGuardianCallPoll() {
    const g = store.guardian;
    if (!g || !g.token) { stopGuardianCallPoll(); return; }
    if (paGuardianCallTimer && paGuardianCallToken === g.token) return;
    stopGuardianCallPoll();
    paGuardianCallToken = g.token;
    paGuardianCallPollOnce();
    paGuardianCallTimer = setInterval(paGuardianCallPollOnce, 3000);
  }
  async function paGuardianCallPollOnce() {
    const g = store.guardian;
    if (!g || !g.token || paGuardianCallPolling) return;
    const ringing = paCall && !paCall.done &&
      paCall.kind === "guardian" && paCall.incoming &&
      !paCall.answered;
    if (paCall && !paCall.done && !ringing) return;
    paGuardianCallPolling = true;
    try {
      paAiCallPollOnce();
      const r = await API.rpc("call_pending", { p_token: g.token });
      if (r && r.ok === false) return;
      const call = r && r.call && typeof r.call === "object"
        ? r.call : null;
      if (ringing) {
        // caller বাতিল করেছেন বা মেয়াদ শেষ — call_pending-এ
        // আর নেই মানেই বাজা শেষ, পর্দা সরিয়ে দেওয়া হয়।
        if (!call || paCallIdOf(call) !== paCall.callId)
          paCallFinish(paCall,
            "প্রতিষ্ঠান থেকে কল বাতিল করা হয়েছে।");
        return;
      }
      // call_pending-এ call থাকা মানেই বাজছে (status নাও থাকতে
      // পারে); status থাকলে শেষ-অবস্থারটা দেখানো হবে না।
      const st = call ? paCallStatusOf(call) : "";
      if (!call || !paCallIdOf(call) ||
          ["declined", "missed", "cancelled", "ended", "failed",
            "answered"].includes(st)) {
        if (!call) paGuardianDismissedId = "";
        return;
      }
      const id = paCallIdOf(call);
      if (id === paGuardianIncomingId) return;
      if (id === paGuardianDismissedId) return;
      paGuardianDismissedId = ""; // নতুন কল — পুরনো বাতিলের ছাপ নয়
      paGuardianIncomingId = id;
      const session = paCallNewSession("guardian", g.token);
      session.callId = id;
      session.incoming = true;
      session.callerName = call.caller_name || "";
      session.institutionName = call.institution_name ||
        settings().name || "";
      session.studentName = call.student_name || "";
      session.guardianName = call.guardian_name || "";
      paCall = session;
      session.back = paCallModal(paCallScreenHtml(session,
        "প্রতিষ্ঠান থেকে কল আসছে"));
      paCallPaintControls(session);
      paCallStartRing(session, true);
    } catch (_) { /* পরের poll-এ আবার চেষ্টা */ }
    finally { paGuardianCallPolling = false; }
  }
  async function paGuardianAnswer(session) {
    if (!session || session.done || session.answering) return;
    session.answering = true;
    paCallStopRing(session);
    paCallToneCtx();
    paCallPaint(session, "মাইক চালু হচ্ছে…");
    try {
      session.stream = await paCallMic(session);
      if (session.done) { paCallCleanup(session); return; }
      const iceServers = await paCallFetchIce(session);
      if (session.done) { paCallCleanup(session); return; }
      paCallMakePeer(session, iceServers);
      // ধরার খবর: accept signal আগে, WebRTC answer signal
      // offer পেলেই poll থেকে যাবে — দুটোই পাঠানো হয়।
      await paCallSendSignal(session, "accept", {});
      if (session.done) { paCallCleanup(session); return; }
      session.answered = true;
      session.ringing = false;
      paCallPaint(session, "সংযুক্ত হচ্ছে…");
      // offer আগেই এসে থাকতে পারে; poll সেটা তুলে answer পাঠাবে।
      paCallStartPolls(session);
    } catch (e) {
      // মাইক না পেলে কল বাজতেই থাকে — অনুমতি দিয়ে আবার
      // "ধরুন" চাপা যাবে, অথবা "কাটুন" দিয়ে কেটে দেওয়া যাবে।
      session.answering = false;
      if (session.pc) {
        try { session.pc.close(); } catch (_) {}
        session.pc = null;
      }
      if (session.remoteAudio) {
        session.remoteAudio.remove();
        session.remoteAudio = null;
      }
      if (session.stream) {
        session.stream.getTracks().forEach((t) => t.stop());
        session.stream = null;
      }
      if (!session.done) paCallPaint(session, e.message ||
        "কল ধরা যায়নি। আবার চেষ্টা করুন।");
    }
  }
  // লগআউট/রুট বদল: প্যানেল ছাড়লে চলমান কল ও incoming poll বন্ধ।
  function paCallLeaveCleanup(kind) {
    if (kind === "guardian") stopGuardianCallPoll();
    if (paCall && !paCall.done &&
        (kind === "all" || paCall.kind === kind ||
          (kind === "admin" && paCall.kind === "caller"))) {
      paCallHangup(paCall);
      paCallCloseModal();
      paCall = null;
    }
  }
  window.addEventListener("hashchange", () => {
    const h = location.hash || "";
    if (!h.startsWith("#/guardian")) {
      stopGuardianCallPoll();
      if (paCall && !paCall.done && paCall.kind === "guardian")
        paCallLeaveCleanup("guardian");
    }
    if (!h.startsWith("#/admin") && paCall && !paCall.done &&
        paCall.kind === "caller") {
      paCallLeaveCleanup("admin");
    }
  });
  // page reload/বন্ধ হলে server-এও কল শেষ: keepalive fetch,
  // নইলে connected কল আটকে থেকে পরের কল আটকে দিত।
  function paCallEndBeacon(session) {
    if (!session || session.done || !session.callId ||
        !session.token || session.beaconSent) return;
    session.beaconSent = true;
    try {
      const cfg = window.APP_CONFIG || {};
      if (!cfg.SUPABASE_URL || !cfg.SUPABASE_ANON_KEY) return;
      fetch(cfg.SUPABASE_URL.replace(/\/$/, "") +
          "/rest/v1/rpc/call_end", {
        method: "POST", keepalive: true,
        headers: { "Content-Type": "application/json",
          apikey: cfg.SUPABASE_ANON_KEY,
          Authorization: "Bearer " + cfg.SUPABASE_ANON_KEY },
        body: JSON.stringify({ p_token: session.token,
          p: { call_id: session.callId } }),
      }).catch(() => {});
    } catch (_) {}
  }
  window.addEventListener("pagehide", () => {
    if (paCall && !paCall.done) {
      paCallEndBeacon(paCall);
      paCallCleanup(paCall);
    }
    stopGuardianCallPoll();
  });
  window.addEventListener("beforeunload", () => {
    if (paCall && !paCall.done) paCallEndBeacon(paCall);
  });


  // ---------- জামাত/শ্রেণি গ্রুপ (website; step51 RPC) ----------
  const groupLabel = () => isSchool() ? "শ্রেণি গ্রুপ" : "জামাত গ্রুপ";
  const groupClassWord = () => isSchool() ? "শ্রেণি" : "জামাত";
  let groupUnreadCache = { token: "", at: 0, count: 0, promise: null };
  function paintGroupBadges(count) {
    document.querySelectorAll("[data-group-badge]").forEach((el) => {
      el.textContent = count > 0 ? bnNum(count) : "";
      el.hidden = !(count > 0);
      el.setAttribute("aria-label", count > 0
        ? bnNum(count) + "টি না-পড়া গ্রুপ বার্তা" : "");
    });
  }
  async function refreshGroupBadge(token, force) {
    if (!token || !moduleOn("jamaat_group")) { paintGroupBadges(0); return 0; }
    const now = Date.now();
    if (!force && groupUnreadCache.token === token &&
        now - groupUnreadCache.at < 90000) {
      paintGroupBadges(groupUnreadCache.count);
      return groupUnreadCache.count;
    }
    if (!force && groupUnreadCache.token === token &&
        groupUnreadCache.promise) return groupUnreadCache.promise;
    const promise = API.rpc("app_jamaat_groups", { p_token: token })
      .then((groups) => {
        const count = (Array.isArray(groups) ? groups : [])
          .reduce((sum, g) => sum + Number(g.unread_count || 0), 0);
        groupUnreadCache = { token, at: Date.now(), count, promise: null };
        paintGroupBadges(count);
        return count;
      })
      .catch(() => {
        if (groupUnreadCache.token === token) groupUnreadCache.promise = null;
        return groupUnreadCache.count || 0;
      });
    groupUnreadCache = { token, at: groupUnreadCache.at,
      count: groupUnreadCache.count || 0, promise };
    return promise;
  }
  function bindGroupBadge(token) {
    if (document.querySelector("[data-group-badge]"))
      refreshGroupBadge(token, false);
  }

  async function mountJamaatGroup(root, token, opts) {
    if (!root) return;
    opts = opts || {};
    const role = opts.role || "";
    const canManage = !!opts.canManage;
    const canModerate = !!opts.canModerate || canManage;
    let groups = [], selectedId = "", messages = [], members = null;
    let replyTo = null, sending = false, loadingOlder = false;
    let hasOlder = false, pollTimer = null, destroyed = false;
    const drafts = {};
    root.innerHTML = `
      <div class="pa-group" data-pa-group>
        <div class="pa-group-msg" aria-live="polite"></div>
        <div class="pa-group-layout">
          <aside class="pa-group-list" aria-label="${esc(groupLabel())} তালিকা">
            <div class="spinner">গ্রুপ লোড হচ্ছে…</div>
          </aside>
          <section class="pa-group-chat" aria-label="${esc(groupLabel())} বার্তা">
            <div class="pa-group-empty">একটি ${esc(groupClassWord())} বেছে নিন।</div>
          </section>
        </div>
      </div>`;
    const msgEl = root.querySelector(".pa-group-msg");
    const listEl = root.querySelector(".pa-group-list");
    const chatEl = root.querySelector(".pa-group-chat");
    const alive = () => !destroyed && root.isConnected;
    const selected = () => groups.find((g) => g.class_id === selectedId) || null;
    const groupName = (g) => String((g && g.name) || groupClassWord())
      + (g && g.section ? " (" + g.section + ")" : "");
    const roleName = (kind) => ({
      muhtamim: isSchool() ? "প্রধান শিক্ষক" : "মুহতামিম",
      teacher: "শিক্ষক", accountant: "হিসাবরক্ষক", guardian: "অভিভাবক",
    }[kind] || "সদস্য");
    const msgTime = (v) => {
      if (!v) return "";
      try {
        return new Date(v).toLocaleString("bn-BD", {
          day: "numeric", month: "short", hour: "numeric",
          minute: "2-digit", timeZone: "Asia/Dhaka" });
      } catch (_) { return bnDate(v); }
    };
    const showError = (e) => {
      if (alive()) msgEl.innerHTML = alertBox("error",
        (e && e.message) || "কিছু একটা সমস্যা হয়েছে। আবার চেষ্টা করুন।");
    };
    const clearError = () => { if (alive()) msgEl.innerHTML = ""; };

    function renderList() {
      if (!alive()) return;
      if (!groups.length) {
        listEl.innerHTML = `<div class="pa-group-empty">
          আপনার জন্য এখনো কোনো ${esc(groupLabel())} নেই।</div>`;
        return;
      }
      listEl.innerHTML = groups.map((g) => {
        const last = g.last_message;
        const unread = Number(g.unread_count || 0);
        return `<button type="button" class="pa-group-item${
          g.class_id === selectedId ? " active" : ""}"
          data-group-open="${esc(g.class_id)}"
          aria-current="${g.class_id === selectedId ? "true" : "false"}">
          <span class="pa-group-item-top">
            <strong>${esc(groupName(g))}</strong>
            ${unread ? `<span class="pa-group-unread">${esc(bnNum(unread))}</span>` : ""}
          </span>
          <span class="pa-group-item-meta">${esc(bnNum(g.member_count || 0))} জন সদস্য${
            g.is_enabled === false ? " · বন্ধ" :
            g.guardians_can_post === false ? " · অভিভাবক শুধু পড়বেন" : ""}</span>
          ${last ? `<span class="pa-group-last">${esc(last.sender_name || "")}${
            last.sender_name ? ": " : ""}${esc(last.body || "")}</span>` : ""}
        </button>`;
      }).join("");
      listEl.querySelectorAll("[data-group-open]").forEach((b) => {
        b.onclick = () => selectGroup(b.dataset.groupOpen, true);
      });
    }

    function messageHtml(m) {
      const parent = m.reply_to_id
        ? messages.find((x) => x.id === m.reply_to_id) : null;
      const canDelete = !m.is_deleted && (m.is_mine || canModerate);
      return `<article class="pa-group-message${m.is_mine ? " mine" : ""}${
        m.is_deleted ? " deleted" : ""}" data-group-message="${esc(m.id)}">
        <div class="pa-group-bubble">
          <div class="pa-group-sender">
            <strong>${esc(m.sender_name || roleName(m.sender_kind))}</strong>
            <span>${esc(roleName(m.sender_kind))} · ${esc(msgTime(m.created_at))}</span>
          </div>
          ${m.reply_to_id ? `<div class="pa-group-reply-preview">
            <strong>${esc(parent ? (parent.sender_name || roleName(parent.sender_kind)) : "আগের বার্তা")}</strong>
            <span>${esc(parent ? (parent.body || "") : "আগের বার্তার উত্তর")}</span>
          </div>` : ""}
          <div class="pa-group-body">${esc(m.body || "")}</div>
          ${!m.is_deleted ? `<div class="pa-group-actions">
            <button type="button" data-group-reply="${esc(m.id)}">উত্তর</button>
            ${canDelete ? `<button type="button" class="danger"
              data-group-delete="${esc(m.id)}">মুছুন</button>` : ""}
          </div>` : ""}
        </div>
      </article>`;
    }

    function renderMessages(keepScroll) {
      const box = chatEl.querySelector(".pa-group-messages");
      if (!box) return;
      const nearBottom = box.scrollHeight - box.scrollTop - box.clientHeight < 120;
      const oldTop = box.scrollTop, oldHeight = box.scrollHeight;
      box.innerHTML = `
        ${hasOlder ? `<div class="pa-group-older">
          <button type="button" class="btn plain small" data-group-older
            ${loadingOlder ? "disabled" : ""}>${loadingOlder
              ? "লোড হচ্ছে…" : "আগের বার্তা দেখুন"}</button></div>` : ""}
        ${messages.length ? messages.map(messageHtml).join("")
          : `<div class="pa-group-empty">এখনো কোনো বার্তা নেই।</div>`}`;
      box.querySelectorAll("[data-group-reply]").forEach((b) => {
        b.onclick = () => {
          replyTo = messages.find((m) => m.id === b.dataset.groupReply) || null;
          renderComposer();
          const input = chatEl.querySelector("[data-group-input]");
          if (input) input.focus();
        };
      });
      box.querySelectorAll("[data-group-delete]").forEach((b) => {
        b.onclick = async () => {
          if (!confirm("বার্তাটা মুছে ফেলবেন?")) return;
          b.disabled = true; clearError();
          try {
            const updated = await API.rpc("app_jamaat_delete", {
              p_token: token, p_message_id: b.dataset.groupDelete });
            const i = messages.findIndex((m) => m.id === updated.id);
            if (i >= 0) messages[i] = updated;
            renderMessages(true);
          } catch (e) { showError(e); b.disabled = false; }
        };
      });
      const older = box.querySelector("[data-group-older]");
      if (older) older.onclick = loadOlder;
      if (keepScroll === "older") box.scrollTop = oldTop + (box.scrollHeight - oldHeight);
      else if (!keepScroll || nearBottom) box.scrollTop = box.scrollHeight;
    }

    function composerState(g) {
      if (!g) return { disabled: true, reason: "আগে একটি গ্রুপ বেছে নিন।" };
      if (g.is_enabled === false) return { disabled: true,
        reason: "এই গ্রুপ এখন বন্ধ আছে।" + (canManage
          ? " উপরের সেটিং থেকে চালু করুন।" : "") };
      if (g.can_post === false) return { disabled: true,
        reason: role === "guardian" && g.guardians_can_post === false
          ? "এই গ্রুপে অভিভাবক শুধু বার্তা পড়তে পারবেন।"
          : "এই গ্রুপে বার্তা পাঠানোর অনুমতি আপনার নেই।" };
      return { disabled: false, reason: "" };
    }

    function renderComposer() {
      const slot = chatEl.querySelector(".pa-group-composer-slot");
      if (!slot) return;
      const g = selected(), st = composerState(g);
      slot.innerHTML = `
        ${replyTo ? `<div class="pa-group-replying">
          <span><strong>${esc(replyTo.sender_name || roleName(replyTo.sender_kind))}</strong>
          ${esc(replyTo.body || "")}</span>
          <button type="button" data-group-reply-cancel aria-label="উত্তর বাতিল">×</button>
        </div>` : ""}
        ${st.reason ? `<div class="pa-group-readonly">${esc(st.reason)}</div>` : ""}
        <form class="pa-group-composer">
          <label class="sr-only" for="pa-group-input-${esc(selectedId || "none")}">বার্তা লিখুন</label>
          <textarea id="pa-group-input-${esc(selectedId || "none")}"
            data-group-input rows="2" maxlength="2000"
            placeholder="${st.disabled ? "বার্তা পাঠানো যাচ্ছে না" : "বার্তা লিখুন…"}"
            ${st.disabled || sending ? "disabled" : ""}>${esc(drafts[selectedId] || "")}</textarea>
          <button class="btn" type="submit" ${st.disabled || sending ? "disabled" : ""}>
            ${sending ? "পাঠানো হচ্ছে…" : "পাঠান"}</button>
        </form>`;
      const input = slot.querySelector("[data-group-input]");
      if (input) input.oninput = () => { drafts[selectedId] = input.value; };
      const cancel = slot.querySelector("[data-group-reply-cancel]");
      if (cancel) cancel.onclick = () => { replyTo = null; renderComposer(); };
      const form = slot.querySelector(".pa-group-composer");
      form.onsubmit = async (ev) => {
        ev.preventDefault();
        if (sending || !g || composerState(g).disabled) return;
        const body = String(input.value || "").trim();
        if (!body) { showError(new Error("বার্তা লিখুন।")); return; }
        if (body.length > 2000) {
          showError(new Error("বার্তা ১ থেকে ২০০০ অক্ষরের মধ্যে হতে হবে।"));
          return;
        }
        sending = true; clearError(); renderComposer();
        const clientId = (window.crypto && crypto.randomUUID)
          ? crypto.randomUUID()
          : "web-" + Date.now() + "-" + Math.random().toString(36).slice(2);
        try {
          const sent = await API.rpc("app_jamaat_send", {
            p_token: token, p_class_id: g.class_id,
            p: { body, client_id: clientId,
              reply_to_id: replyTo ? replyTo.id : null } });
          if (sent && !messages.some((m) => m.id === sent.id))
            messages.push(sent);
          drafts[g.class_id] = ""; replyTo = null;
          g.last_message = sent; g.unread_count = 0;
          renderList(); renderMessages(false);
          API.rpc("app_jamaat_mark_read", {
            p_token: token, p_class_id: g.class_id }).catch(() => {});
          refreshGroupBadge(token, true);
        } catch (e) {
          drafts[g.class_id] = body;
          showError(e);
        } finally {
          sending = false;
          if (alive()) renderComposer();
        }
      };
    }

    function renderMembers() {
      const slot = chatEl.querySelector(".pa-group-members");
      if (!slot) return;
      if (members === null) { slot.hidden = true; slot.innerHTML = ""; return; }
      slot.hidden = false;
      slot.innerHTML = `<h3>সদস্য (${esc(bnNum(members.length))} জন)</h3>
        ${members.length ? `<div class="pa-group-member-list">${members.map((m) => `
          <span><strong>${esc(m.name || roleName(m.kind))}</strong>
          <small>${esc(roleName(m.kind))}</small></span>`).join("")}</div>`
          : `<p class="muted">সদস্য পাওয়া যায়নি।</p>`}`;
    }

    function renderChat() {
      const g = selected();
      if (!g) {
        chatEl.innerHTML = `<div class="pa-group-empty">
          আপনার জন্য এখনো কোনো ${esc(groupLabel())} নেই।</div>`;
        return;
      }
      chatEl.innerHTML = `
        <header class="pa-group-head">
          <div>
            <h3>${esc(groupName(g))} গ্রুপ</h3>
            <p>${esc(bnNum(g.member_count || 0))} জন সদস্য${
              g.is_enabled === false ? " · গ্রুপ বন্ধ" :
              g.guardians_can_post === false
                ? " · অভিভাবক শুধু পড়বেন" : ""}</p>
          </div>
          <button type="button" class="btn plain small" data-group-members>
            সদস্য দেখুন</button>
        </header>
        ${canManage ? `<div class="pa-group-settings">
          <label><input type="checkbox" data-group-setting="is_enabled"
            ${g.is_enabled !== false ? "checked" : ""}> গ্রুপ চালু</label>
          <label><input type="checkbox" data-group-setting="guardians_can_post"
            ${g.guardians_can_post !== false ? "checked" : ""}>
            অভিভাবক লিখতে পারবেন</label>
          <button type="button" class="btn small" data-group-setting-save>
            সেটিং সংরক্ষণ করুন</button>
          <span class="pa-group-setting-msg" aria-live="polite"></span>
        </div>` : ""}
        <div class="pa-group-members" hidden></div>
        <div class="pa-group-messages" aria-live="polite">
          <div class="spinner">বার্তা লোড হচ্ছে…</div>
        </div>
        <div class="pa-group-composer-slot"></div>`;
      renderMembers(); renderComposer();
      const membersBtn = chatEl.querySelector("[data-group-members]");
      membersBtn.onclick = async () => {
        if (members !== null) {
          members = null; renderMembers();
          membersBtn.textContent = "সদস্য দেখুন"; return;
        }
        membersBtn.disabled = true; membersBtn.textContent = "লোড হচ্ছে…";
        try {
          const list = await API.rpc("app_jamaat_members", {
            p_token: token, p_class_id: g.class_id });
          members = Array.isArray(list) ? list : [];
          renderMembers(); membersBtn.textContent = "সদস্য লুকান";
        } catch (e) {
          showError(e); membersBtn.textContent = "সদস্য দেখুন";
        } finally { membersBtn.disabled = false; }
      };
      const saveBtn = chatEl.querySelector("[data-group-setting-save]");
      if (saveBtn) saveBtn.onclick = async () => {
        const enabled = chatEl.querySelector(
          '[data-group-setting="is_enabled"]').checked;
        const guardiansCanPost = chatEl.querySelector(
          '[data-group-setting="guardians_can_post"]').checked;
        const note = chatEl.querySelector(".pa-group-setting-msg");
        saveBtn.disabled = true; note.textContent = "সংরক্ষণ হচ্ছে…";
        clearError();
        try {
          // আংশিক setting নয়: দুটো মানই সবসময় একসঙ্গে পাঠানো হয়,
          // যাতে বন্ধ setting ভুল করে চালু না হয়ে যায়।
          const saved = await API.rpc("admin_jamaat_group_save", {
            p_token: token, p_class_id: g.class_id,
            p: { is_enabled: enabled,
              guardians_can_post: guardiansCanPost } });
          g.is_enabled = saved && saved.is_enabled !== undefined
            ? !!saved.is_enabled : enabled;
          g.guardians_can_post = saved &&
            saved.guardians_can_post !== undefined
            ? !!saved.guardians_can_post : guardiansCanPost;
          g.can_post = g.is_enabled;
          renderList(); renderChat(); renderMessages(false);
          const done = chatEl.querySelector(".pa-group-setting-msg");
          if (done) done.textContent = "সংরক্ষণ হয়েছে।";
        } catch (e) {
          showError(e); note.textContent = "";
        } finally {
          const btn = chatEl.querySelector("[data-group-setting-save]");
          if (btn) btn.disabled = false;
        }
      };
    }

    async function loadOlder() {
      const g = selected();
      if (!g || loadingOlder || !messages.length) return;
      loadingOlder = true; renderMessages(true); clearError();
      try {
        const older = await API.rpc("app_jamaat_messages", {
          p_token: token, p_class_id: g.class_id,
          p_before_id: messages[0].id, p_limit: 50 });
        const list = Array.isArray(older) ? older : [];
        const known = new Set(messages.map((m) => m.id));
        messages = list.filter((m) => !known.has(m.id)).concat(messages);
        hasOlder = list.length >= 50;
      } catch (e) { showError(e); }
      finally {
        loadingOlder = false;
        if (alive()) renderMessages("older");
      }
    }

    async function selectGroup(classId, focusChat) {
      const g = groups.find((x) => x.class_id === classId);
      if (!g) return;
      selectedId = classId; messages = []; members = null;
      replyTo = null; hasOlder = false;
      try { sessionStorage.setItem("pa-group-class", classId); } catch (_) {}
      renderList(); renderChat(); clearError();
      try {
        const list = await API.rpc("app_jamaat_messages", {
          p_token: token, p_class_id: classId, p_limit: 50 });
        if (!alive() || selectedId !== classId) return;
        messages = Array.isArray(list) ? list : [];
        hasOlder = messages.length >= 50;
        renderMessages(false);
        await API.rpc("app_jamaat_mark_read", {
          p_token: token, p_class_id: classId }).catch(() => {});
        g.unread_count = 0; renderList();
        refreshGroupBadge(token, true);
        if (focusChat && window.innerWidth <= 900)
          chatEl.scrollIntoView({ behavior: "smooth", block: "start" });
      } catch (e) {
        if (!alive() || selectedId !== classId) return;
        showError(e);
        const box = chatEl.querySelector(".pa-group-messages");
        if (box) box.innerHTML = `<div class="pa-group-empty">
          বার্তা আনা যায়নি। <button type="button" class="btn plain small"
            data-group-retry>আবার চেষ্টা করুন</button></div>`;
        const retry = chatEl.querySelector("[data-group-retry]");
        if (retry) retry.onclick = () => selectGroup(classId, false);
      }
    }

    async function refreshGroups(keepSelection) {
      const list = await API.rpc("app_jamaat_groups", { p_token: token });
      groups = Array.isArray(list) ? list : [];
      const count = groups.reduce(
        (sum, g) => sum + Number(g.unread_count || 0), 0);
      groupUnreadCache = { token, at: Date.now(), count, promise: null };
      paintGroupBadges(count);
      if (!keepSelection || !groups.some((g) => g.class_id === selectedId)) {
        let saved = "";
        try { saved = sessionStorage.getItem("pa-group-class") || ""; }
        catch (_) {}
        selectedId = (groups.find((g) => g.class_id === saved) ||
          groups.find((g) => Number(g.unread_count || 0) > 0) ||
          groups[0] || {}).class_id || "";
      }
      renderList();
      return groups;
    }

    try {
      await refreshGroups(false);
      if (!alive()) return;
      if (selectedId) await selectGroup(selectedId, false);
      else renderChat();
    } catch (e) {
      if (!alive()) return;
      listEl.innerHTML = "";
      chatEl.innerHTML = `<div class="pa-group-empty">
        ${esc(groupLabel())} আনা যায়নি।
        <button type="button" class="btn plain small" data-group-reload>
          আবার চেষ্টা করুন</button></div>`;
      showError(e);
      const retry = chatEl.querySelector("[data-group-reload]");
      if (retry) retry.onclick = () => mountJamaatGroup(root, token, opts);
      return;
    }

    pollTimer = setInterval(async () => {
      if (!alive()) {
        destroyed = true;
        if (pollTimer) clearInterval(pollTimer);
        return;
      }
      if (document.hidden || sending || loadingOlder) return;
      const g = selected();
      if (!g) return;
      try {
        const list = await API.rpc("app_jamaat_messages", {
          p_token: token, p_class_id: g.class_id, p_limit: 50 });
        if (!alive() || selectedId !== g.class_id) return;
        const fresh = Array.isArray(list) ? list : [];
        const byId = new Map(messages.map((m) => [m.id, m]));
        let changed = false, hasNew = false;
        fresh.forEach((m) => {
          const old = byId.get(m.id);
          if (!old) { byId.set(m.id, m); changed = true; hasNew = true; }
          else if (JSON.stringify(old) !== JSON.stringify(m)) {
            byId.set(m.id, m); changed = true;
          }
        });
        if (changed) {
          messages = Array.from(byId.values()).sort((a, b) =>
            String(a.created_at).localeCompare(String(b.created_at)) ||
            String(a.id).localeCompare(String(b.id)));
          renderMessages(true);
        }
        if (hasNew) {
          await API.rpc("app_jamaat_mark_read", {
            p_token: token, p_class_id: g.class_id }).catch(() => {});
          g.unread_count = 0;
        }
        await refreshGroups(true);
      } catch (_) {
        // polling ব্যর্থ হলে পর্দা ভাঙবে না; পরের বার আবার চেষ্টা হবে
      }
    }, 15000);
  }


  function guardianShell(body, active) {
    active = active || "home";
    const items = [
      ["home", "home", "হোম"],
      ["child", "child", "সন্তানের তথ্য"],
      ...(moduleOn("attendance") ? [["attendance", "attendance", "হাজিরা"]] : []),
      ...(moduleOn("diary") ? [["diary", "diary", "ডায়েরি"]] : []),
      ...(moduleOn("complaints") ? [["complaints", "complaints", "অভিযোগ বাক্স"]] : []),
      ...(moduleOn("jamaat_group") ? [["group", "group", groupLabel()]] : []),
      ...(moduleOn("exams") ? [["exams", "exams", "পরীক্ষা"], ["results", "results", "ফলাফল"]] : []),
      ...(moduleOn("fees") ? [["fees", "fees", "ফি ও বকেয়া"]] : []),
      ...(moduleOn("routine") ? [["routine", "routine", "রুটিন"]] : []),
      ...(moduleOn("notices") || moduleOn("files") ? [["notices", "notices", "নোটিশ"]] : []),
      ...(moduleOn("leave") ? [["leave", "leave", "ছুটির আবেদন"]] : []),
      ["pin", "pin", "পিন বদলান"],
    ];
    shell(`<div class="pa-panel pa-guardian" id="g-top">
      <aside class="pa-sidebar">
        ${paBrand("অভিভাবক প্যানেল", "অভিভাবকের নিজের প্যানেল")}
        <nav class="pa-nav" aria-label="অভিভাবক মেনু">
          ${items.map(([k, ic, t]) =>
            `<a href="#/guardian/${k}" class="${k === active ? "active" : ""}">
               ${paIcon(ic,"pa-nav-ic")}${t}${k === "group"
                 ? `<span class="pa-nav-badge pa-group-nav-badge"
                      data-group-badge hidden></span>` : ""}</a>`).join("")}
          <a href="#" id="g-logout">${paIcon("logout","pa-nav-ic")}লগআউট</a>
        </nav>
        <div class="pa-side-card">
          <strong>সহকারী</strong>
          <span>${esc(settings().name || "")} · কিছু জানতে চাইলে সহকারীকে কল করুন, তিনি আপনার সন্তানের হিসাব জেনে কথা বলবেন</span>
          ${window.PA_DEMO === true ? "" :
            `<button type="button" class="btn small" id="g-assistant-call"
               style="margin-top:8px">কল করুন</button>`}
        </div>
        ${paPowered()}
      </aside>
      <div class="pa-main">
        ${paTopbar("অ", "")}
        <div class="pa-body">${body}</div>
      </div>
    </div>`, null, true);
    window.scrollTo(0, 0);
    bindPanelSearch(items.map(([k, ic, t]) =>
      ({ k, t, href: "#/guardian/" + k })));
    const lo = document.getElementById("g-logout");
    if (lo) lo.onclick = (e) => { e.preventDefault(); logout("guardian"); };
    const ac = document.getElementById("g-assistant-call");
    if (ac) ac.onclick = () => paGuardianAssistantCall();
    if (store.guardian) bindGroupBadge(store.guardian.token);
    // আসা কলের খোঁজ: guardianShell যতবারই আঁকা হোক, একটাই
    // ৩ সেকেন্ডের timer থাকে (একই token হলে নতুন বসে না)।
    startGuardianCallPoll();
  }
  // ---------- অভিভাবক পোর্টাল (সন্তান + হাজিরা + ফি) ----------

  // অস্থায়ী PIN-এ প্রথম লগইন: নতুন PIN না বসালে প্যানেলের অন্য
  // কোনো পর্দা খুলবে না (লগআউট চলবে)। পুরনো অভিভাবকের flag নেই,
  // তাঁদের আগের মতোই সরাসরি হোম খুলবে।
  function guardianMustChangePinPage() {
    guardianShell(`
      <section class="card" id="g-must-pin">
        <h2 class="pa-h-icon">${paIcon("pin","pa-h-ic")}নতুন PIN বসান</h2>
        <p>আপনি অস্থায়ী PIN দিয়ে প্রথমবার লগইন করেছেন। নিরাপত্তার
          জন্য এখন নিজের নতুন PIN বসাতে হবে — নতুন PIN না বসালে
          প্যানেল খুলবে না।</p>
        <div id="g-must-pin-msg"></div>
        <form id="g-must-pin-form">
          <label>আগের (অস্থায়ী) PIN</label>
          <input name="old_pin" type="password" inputmode="numeric"
            required autocomplete="current-password">
          <label>নতুন PIN (কমপক্ষে ৪ সংখ্যা)</label>
          <input name="new_pin" type="password" inputmode="numeric"
            required autocomplete="new-password">
          <label>আবার নতুন PIN</label>
          <input name="new_pin2" type="password" inputmode="numeric"
            required autocomplete="new-password">
          <div class="btn-row"><button class="btn" type="submit">
            নতুন PIN বসান</button></div>
        </form>
        <p class="muted">অস্থায়ী PIN মনে না থাকলে প্রতিষ্ঠানে
          যোগাযোগ করুন। বের হতে চাইলে মেনু থেকে লগআউট চাপুন।</p>
      </section>`, "pin");
    const form = document.getElementById("g-must-pin-form");
    const msg = document.getElementById("g-must-pin-msg");
    form.onsubmit = async (ev) => {
      ev.preventDefault();
      const fd = new FormData(ev.target);
      const oldPin = String(fd.get("old_pin") || "");
      const newPin = String(fd.get("new_pin") || "");
      const newPin2 = String(fd.get("new_pin2") || "");
      if (newPin !== newPin2) {
        msg.innerHTML = alertBox("error",
          "দুইবার লেখা নতুন PIN মেলেনি। আবার লিখুন।");
        return;
      }
      if (newPin === oldPin) {
        msg.innerHTML = alertBox("error",
          "নতুন PIN আগের PIN-এর মতো হলে চলবে না। অন্য PIN দিন।");
        return;
      }
      if (!/^[0-9]{4,}$/.test(newPin)) {
        msg.innerHTML = alertBox("error",
          "নতুন PIN কমপক্ষে ৪ সংখ্যার হতে হবে।");
        return;
      }
      const btn = ev.target.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "বদলানো হচ্ছে…";
      try {
        const r = await API.rpc("guardian_change_pin", {
          p_token: store.guardian.token,
          p_old_pin: oldPin, p_new_pin: newPin });
        if (r && r.ok === false)
          throw new Error(r.error || "PIN বদলানো যায়নি। আবার চেষ্টা করুন।");
        store.guardian = { token: store.guardian.token,
          must_change_pin: false };
        if ((location.hash || "") === "#/guardian/home")
          pageGuardian("home");
        else location.hash = "#/guardian/home";
      } catch (e) {
        msg.innerHTML = alertBox("error", e.message);
        btn.disabled = false; btn.textContent = "নতুন PIN বসান";
      }
    };
  }

  // অভিভাবক নিজের সন্তানের ছবি বদলাবেন (ক্যামেরা/গ্যালারি)।
  // ছবি compressPhoto ধাঁচে ছোট হয়ে সার্ভারে যায়; কার সন্তান,
  // সার্ভার token দিয়ে যাচাই করে।
  function bindGuardianPhoto(children, view) {
    if (view !== "home" && view !== "child") return;
    (children || []).forEach((c) => {
      const inputs = document.querySelectorAll(
        `[data-g-photo-input="${c.id}"]`);
      const msg = document.getElementById("g-photo-msg-" + c.id);
      inputs.forEach((inp) => {
        inp.onchange = async () => {
          const file = inp.files && inp.files[0];
          if (!file || inp.dataset.busy) return;
          inputs.forEach((x) => { x.dataset.busy = "1"; });
          const holder = document.querySelector(
            `[data-g-photo-ava="${c.id}"]`);
          const oldHtml = holder ? holder.outerHTML : "";
          if (msg) msg.innerHTML =
            `<span class="muted">ছবি পাঠানো হচ্ছে…</span>`;
          try {
            const data = await compressPhoto(file);
            const show = (src) => {
              const cur = document.querySelector(
                `[data-g-photo-ava="${c.id}"]`);
              if (!cur) return;
              if (cur.tagName === "IMG") cur.src = src;
              else cur.outerHTML = `<img class="pa-child-photo"
                data-g-photo-ava="${c.id}" src="${esc(safeImgUrl(src))}" alt="">`;
            };
            show(data); // preview সঙ্গে সঙ্গে
            const r = await API.rpc("guardian_update_student_photo", {
              p_token: store.guardian.token,
              p_student_id: c.id, p_photo_data: data,
              p: { student_id: c.id, photo_data: data } });
            if (r && r.ok === false)
              throw new Error(r.error || "ছবি বদলানো যায়নি। আবার চেষ্টা করুন।");
            if (r && r.photo_data) show(r.photo_data);
            if (msg) msg.innerHTML =
              `<span class="g-photo-ok">ছবি বদলে গেছে।</span>`;
          } catch (e) {
            const cur = document.querySelector(
              `[data-g-photo-ava="${c.id}"]`);
            if (cur && oldHtml) cur.outerHTML = oldHtml;
            if (msg) msg.innerHTML =
              `<span class="g-photo-err">${esc(e.message)}</span>`;
          } finally {
            inputs.forEach((x) => { delete x.dataset.busy; x.value = ""; });
          }
        };
      });
    });
  }

  async function pageGuardian(view) {
    if (!["home","child","attendance","diary","complaints","group","exams","results","fees","routine","notices","leave","pin"].includes(view)) view = "home";
    if (!store.guardian) { location.hash = "#/guardian-login"; return; }
    if (store.guardian.must_change_pin) {
      guardianMustChangePinPage(); return;
    }
    guardianShell(`<div class="spinner">লোড হচ্ছে…</div>`, view);
    try {
      const children = view === "group" ? []
        : await API.rpc("guardian_children", { p_token: store.guardian.token });
      const viewTitle = { home: "আমার সন্তান", child: "সন্তানের তথ্য",
        attendance: "হাজিরা", diary: "ডায়েরি ও হোমওয়ার্ক",
        complaints: "অভিযোগ বাক্স", group: groupLabel(),
        exams: "পরীক্ষার রুটিন", results: "পরীক্ষার ফলাফল", fees: "ফি ও বকেয়া",
        routine: "ক্লাস রুটিন", notices: "নোটিশ",
        leave: "ছুটির আবেদন", pin: "পিন বদলান" }[view] || "আমার সন্তান";
      guardianShell(((view === "pin" || view === "notices" || view === "group") ? "" : `
        <section class="card pa-child-card" id="g-children"><h2>${viewTitle}</h2>
        ${children.length ? children.map((c) => `
          <div class="pa-child-hero">
            ${c.photo_data ? `<img class="pa-child-photo" data-g-photo-ava="${c.id}" src="${esc(safeImgUrl(c.photo_data))}" alt="">`
              : `<span class="pa-child-ava" data-g-photo-ava="${c.id}" aria-hidden="true">${esc(String(c.name || "").trim().charAt(0))}</span>`}
            <div><div class="pa-child-name name-font">${esc(c.name)}</div>
            <div class="pa-child-meta">${esc(c.class_name || "জামাত বসানো হয়নি")}${c.roll_no ? " · রোল " + esc(c.roll_no) : ""} · ${esc(settings().name || "")}</div>
            <div class="pa-child-meta">আইডি: ${esc(c.student_code)}</div></div>
            ${(view === "home" || view === "child") ? `
            <div class="g-photo-actions">
              <span class="g-photo-title">সন্তানের ছবি বদলান</span>
              <label class="btn btn-orange small g-photo-btn">ছবি তুলুন
                <input type="file" accept="image/*" capture="environment"
                  data-g-photo-input="${c.id}" hidden></label>
              <label class="btn plain small g-photo-btn">গ্যালারি থেকে দিন
                <input type="file" accept="image/*"
                  data-g-photo-input="${c.id}" hidden></label>
              <span id="g-photo-msg-${c.id}" aria-live="polite"></span>
            </div>` : ""}
          </div>
          <div id="g-child-${c.id}"></div>`).join("")
          : `<p class="muted">কোনো ছাত্র পাওয়া যায়নি। প্রতিষ্ঠানে যোগাযোগ করুন।</p>`}
        </section>`) + (view === "group" ? `
        <section class="card pa-group-card"><h2 class="pa-h-icon">${paIcon("group","pa-h-ic")}${esc(groupLabel())}</h2>
          <div id="g-group"></div>
        </section>` : "") + (view === "pin" ? `
        <section class="card" id="g-pin"><h2>পিন বদলান</h2>
          <div id="g-pin-msg"></div>
          <form id="g-pin-form"><div class="grid2">
            <div><label>আগের পিন</label>
              <input name="old_pin" type="password" inputmode="numeric" required autocomplete="current-password"></div>
            <div><label>নতুন পিন (কমপক্ষে ৪ সংখ্যা)</label>
              <input name="new_pin" type="password" inputmode="numeric" required autocomplete="new-password"></div>
          </div>
          <div class="btn-row"><button class="btn" type="submit">পিন বদলে দিন</button></div>
          </form></section>` : "") + `
        <div id="g-extra"></div>`, view);
      const pinForm = document.getElementById("g-pin-form");
      if (pinForm) pinForm.onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = ev.target.querySelector("button[type=submit]");
        btn.disabled = true; btn.textContent = "বদলানো হচ্ছে…";
        try {
          await API.rpc("guardian_change_pin", {
            p_token: store.guardian.token,
            p_old_pin: fd.get("old_pin"), p_new_pin: fd.get("new_pin") });
          ev.target.reset();
          if (store.guardian && store.guardian.must_change_pin)
            store.guardian = { token: store.guardian.token,
              must_change_pin: false };
          document.getElementById("g-pin-msg").innerHTML =
            alertBox("ok", "পিন বদলে গেছে। পরের বার নতুন পিন দিয়ে লগইন করবেন।");
        } catch (e) {
          document.getElementById("g-pin-msg").innerHTML =
            alertBox("error", e.message);
        } finally { btn.disabled = false; btn.textContent = "পিন বদলে দিন"; }
      };
      bindGuardianPhoto(children, view);
      if (view === "group") mountJamaatGroup(
        document.getElementById("g-group"), store.guardian.token,
        { role: "guardian" });
      if (view !== "pin" && view !== "notices" && view !== "group")
        for (const c of children) guardianChildSections(c, view);
      if (view === "notices") guardianExtraSections();
    } catch (e) {
      // শুধু লগইনের মেয়াদ শেষ হলেই টোকেন মোছা; নেটওয়ার্ক/সার্ভার
      // এররে লগআউট নয় — আবার চেষ্টার বোতাম থাকবে।
      const expired = /লগইন মেয়াদ/.test(e.message || "");
      if (expired) store.guardian = null;
      guardianShell(`<section class="card">${alertBox("error", e.message)}
        <div class="btn-row">${expired
          ? `<a class="btn" href="#/guardian-login">আবার লগইন করুন</a>`
          : `<button class="btn" type="button" onclick="location.reload()">আবার চেষ্টা করুন</button>`}</div></section>`, view);
    }
  }

  async function guardianChildSections(c, view) {
    view = view || "home";
    const box = document.getElementById("g-child-" + c.id);
    if (!box) return;
    let html = (view === "home" || view === "child")
      ? `<div id="g-summary-${c.id}"><div class="spinner">সারসংক্ষেপ লোড হচ্ছে…</div></div>` : "";
    if (view === "attendance" && moduleOn("attendance")) {
      html += `<div class="sub-box"><h3>হাজিরা</h3>
        <label>মাস</label><input type="month" id="g-att-month-${c.id}" value="${monthStr()}">
        <div id="g-att-${c.id}"><button class="btn plain small" type="button" data-g-load="g-att">হাজিরা দেখুন</button></div></div>`;
    }
    if (view === "fees" && moduleOn("fees")) {
      html += `<div class="sub-box"><h3>ফি ও বকেয়া</h3>
        <div id="g-fees-${c.id}"><button class="btn plain small" type="button" data-g-load="g-fees">ফি ও বকেয়া দেখুন</button></div></div>`;
    }
    if (view === "fees" && moduleOn("fees")) {
      html += `<div class="sub-box"><h3>ইভেন্ট ফি</h3>
        <div id="g-event-msg-${c.id}"></div>
        <div id="g-event-${c.id}"><button class="btn plain small" type="button" id="g-event-load-${c.id}">ইভেন্ট ফি দেখুন</button></div></div>`;
    }
    if (view === "exams" && moduleOn("exams")) {
      html += `<div class="sub-box"><h3>পরীক্ষার রুটিন</h3>
        <div id="g-exams-${c.id}"><button class="btn plain small" type="button" data-g-load="g-exams">রুটিন দেখুন</button></div></div>`;
    }
    if (view === "results" && moduleOn("exams")) {
      html += `<div class="sub-box"><h3>পরীক্ষার ফলাফল</h3>
        <div id="g-results-${c.id}"><button class="btn plain small" type="button" data-g-load="g-results">ফলাফল দেখুন</button></div></div>`;
    }
    if (view === "routine" && moduleOn("routine")) {
      html += `<div class="sub-box"><h3>ক্লাস রুটিন</h3>
        <div id="g-routine-${c.id}"><button class="btn plain small" type="button" data-g-load="g-routine">রুটিন দেখুন</button></div></div>`;
    }
    if (view === "diary" && moduleOn("diary")) html += `<div id="g-diary-${c.id}"><div class="spinner">ডায়েরি লোড হচ্ছে…</div></div>`;
    if (view === "complaints" && moduleOn("complaints")) {
      html += `<div class="sub-box"><h3>অভিযোগ বাক্স</h3>
        <p class="muted" style="margin:0 0 8px">সন্তানের বিষয়ে কোনো অভিযোগ বা মতামত থাকলে এখানে লিখুন। প্রতিষ্ঠানের উত্তর এখানেই দেখতে পাবেন।</p>
        <div id="g-comp-msg-${c.id}"></div>
        <form id="g-comp-form-${c.id}">
          <label>বিষয়</label>
          <input name="subject" maxlength="200" placeholder="যেমন: হাজিরা নিয়ে কথা">
          <label>অভিযোগ / মতামত *</label>
          <textarea name="body" rows="3" required maxlength="2000" placeholder="আপনার কথা লিখুন"></textarea>
          <div class="btn-row"><button class="btn" type="submit">জমা দিন</button></div>
        </form>
        <div id="g-comp-${c.id}" style="margin-top:12px"><button class="btn plain small" type="button" id="g-comp-load-${c.id}">আগের অভিযোগ দেখুন</button></div></div>`;
    }
    if (view === "fees" && moduleOn("bkash")) {
      const bk = settings().bkash_number;
      html += `<div class="sub-box"><h3>বিকাশে ফি দিন</h3>
        ${bk ? `<p class="muted" style="margin:0 0 8px"><strong>${esc(bk)}</strong> নম্বরে বিকাশে টাকা পাঠিয়ে
          Transaction ID ও স্ক্রিনশট এখানে জমা দিন। প্রতিষ্ঠান যাচাই করে অনুমোদন করলে ফি পরিশোধ ধরা হবে।</p>`
          : `<p class="muted" style="margin:0 0 8px">প্রতিষ্ঠানের বিকাশ নম্বর এখনো দেওয়া হয়নি। অফিসে যোগাযোগ করুন।</p>`}
        <div id="g-bk-msg-${c.id}"></div>
        <form id="g-bk-form-${c.id}">
          <div class="grid2">
            <div><label>কোন খাতের ফি *</label><input name="fee_title" required placeholder="যেমন: মাসিক বেতন"></div>
            <div><label>পরিমাণ (টাকা) *</label><input name="amount" type="number" min="1" step="any" required inputmode="decimal"></div>
            <div><label>Transaction ID *</label><input name="trx_id" required placeholder="যেমন: ABC123XYZ"></div>
            <div><label>স্ক্রিনশট *</label><input name="screenshot" type="file" accept="image/*" required></div>
          </div>
          <div id="g-bk-shot-${c.id}"></div>
          <div class="btn-row"><button class="btn" type="submit">জমা দিন</button></div>
        </form>
        <div id="g-bk-${c.id}" style="margin-top:12px"><button class="btn plain small" type="button" id="g-bk-load-${c.id}">আগের জমা দেখুন</button></div></div>`;
    }
    if (view === "leave" && moduleOn("leave")) {
      html += `<div class="sub-box"><h3>ছুটির আবেদন</h3>
        <div id="g-leave-msg-${c.id}"></div>
        <form id="g-leave-form-${c.id}">
          <div class="grid2">
            <div><label>কোন তারিখ থেকে</label><input name="from_date" type="date" required></div>
            <div><label>কোন তারিখ পর্যন্ত</label><input name="to_date" type="date" required></div>
          </div>
          <label>ছুটির কারণ</label>
          <textarea name="reason" rows="2" required placeholder="যেমন: গ্রামের বাড়িতে যাব"></textarea>
          <div class="btn-row"><button class="btn" type="submit">আবেদন জমা দিন</button></div>
        </form>
        <div id="g-leave-${c.id}" style="margin-top:12px"><button class="btn plain small" type="button" id="g-leave-load-${c.id}">আগের আবেদন দেখুন</button></div></div>`;
    }
    box.innerHTML = html;
    // সারসংক্ষেপ: শুধু হোম/সন্তানের তথ্য ভিউতে
    if (view === "home" || view === "child") (async () => {
      const el = document.getElementById("g-summary-" + c.id);
      try {
        const d = await API.rpc("guardian_summary", {
          p_token: store.guardian.token, p_student_id: c.id });
        const at = d.attendance, fe = d.fees, ex = d.latest_exam;
        const td = d.today;
        const attTotal = at ? Number(at.present) + Number(at.absent) + Number(at.leave) : 0;
        const attPct = attTotal ? Math.round(Number(at.present) * 100 / attTotal) : 0;
        el.innerHTML = `${td ? `<p style="margin:14px 0 0"><span class="badge pa-today-badge ${td.status === "present" ? "" : td.status === "absent" ? "off" : "warn"}">${esc(td.label)}</span></p>` : ""}
        <div class="pa-stat-grid pa-guardian-stats">
          ${at ? paStat("attendance", "c-green", bnNum(attPct) + "%", "মাসের উপস্থিতি", "এই মাসে")
            + paStat("present", "c-orange", bnNum(at.present) + " দিন", "উপস্থিত", "এই মাসে")
            + paStat("absent", "c-red", bnNum(at.absent) + " দিন", "অনুপস্থিত",
              Number(at.leave) ? "ছুটি " + bnNum(at.leave) + " দিন" : "এই মাসে") : ""}
          ${fe ? (Number(fe.balance) > 0
            ? paStat("fees", "c-purple", taka(fe.balance), "বকেয়া ফি", "ফি বকেয়া আছে")
            : Number(fe.advance) > 0
            ? paStat("fees", "c-purple", taka(fe.advance), "অগ্রিম জমা", "বকেয়া নেই")
            : paStat("fees", "c-purple", "বকেয়া নেই", "ফি", "সব পরিশোধ")) : ""}
          ${moduleOn("exams") ? (ex
            ? paStat("results", "c-blue", bnNum(ex.obtained) + " / " + bnNum(ex.full_total),
              "সর্বশেষ ফল", esc(ex.name))
            : paStat("results", "c-blue", "এখনো নেই", "পরীক্ষার ফলাফল", "দেওয়া হয়নি")) : ""}
        </div>`;
      } catch (e) { el.innerHTML = ""; }
    })();
    const loadAtt = async () => {
      const el = document.getElementById("g-att-" + c.id);
      if (!el) return;
      el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
      try {
        const r = await API.rpc("guardian_attendance_calendar", {
          p_token: store.guardian.token, p_student_id: c.id,
          p_month: document.getElementById("g-att-month-" + c.id).value || monthStr() });
        el.innerHTML = `
          <div class="stat-grid">
            <div class="stat"><strong>${bnNum(r.present)}</strong><span>উপস্থিত</span></div>
            <div class="stat"><strong>${bnNum(r.absent)}</strong><span>অনুপস্থিত</span></div>
            <div class="stat"><strong>${bnNum(r.leave)}</strong><span>ছুটি</span></div>
            <div class="stat"><strong>${r.percent == null ? "—" : bnNum(r.percent) + "%"}</strong><span>উপস্থিতির হার</span></div>
          </div>
          ${r.class_rank ? `<p class="muted" style="margin:10px 0 0">জামাতে উপস্থিতির হিসাবে অবস্থান: <strong>${bnNum(r.class_rank)}</strong>${r.class_total ? " / " + bnNum(r.class_total) + " জন" : ""}</p>` : ""}
          ${attCalendarHtml(r.days, r.today)}
          <p class="pa-cal-legend">
            <span class="pa-cal-dot present"></span>উপস্থিত
            <span class="pa-cal-dot absent"></span>অনুপস্থিত
            <span class="pa-cal-dot leave"></span>ছুটি
            <span class="pa-cal-dot none"></span>হাজিরা হয়নি
          </p>`;
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    };
    if (view === "attendance" && moduleOn("attendance")) {
      document.getElementById("g-att-month-" + c.id).onchange = () => {
        if (box.querySelector("[data-g-load='g-att']")) return;
        loadAtt();
      };
    }
    const loadFees = async () => {
    if (view === "fees" && moduleOn("fees")) {
      const el = document.getElementById("g-fees-" + c.id);
      try {
        const r = await API.rpc("guardian_fees", { p_token: store.guardian.token, p_student_id: c.id });
        el.innerHTML = `
          ${r.fee_items.length ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>খাত</th><th>পরিমাণ</th></tr></thead>
            <tbody>${r.fee_items.map((f) => `<tr><td>${esc(f.title)}</td><td>${taka(f.amount)}</td></tr>`).join("")}</tbody>
          </table></div>` : `<p class="muted">ফি খাত এখনো নির্ধারণ করা হয়নি।</p>`}
          <div class="stat-grid" style="margin-top:10px">
            <div class="stat"><strong>${taka(r.total_due)}</strong><span>মোট নির্ধারিত</span></div>
            <div class="stat"><strong>${taka(r.total_paid)}</strong><span>পরিশোধ হয়েছে</span></div>
            <div class="stat"><strong>${taka(r.balance)}</strong><span>বকেয়া</span></div>
            ${advanceStat(r.advance)}
          </div>
          ${Number(r.advance) > 0 ? `<p class="muted">নির্ধারিত ফির বেশি ${taka(r.advance)} অগ্রিম জমা আছে — পরের মাসের বেতনে সমন্বয় হবে। ইভেন্ট ফির টাকা এই হিসাবে ধরা হয়নি।</p>` : ""}
          ${monthlyFeesHtml(r)}
          ${r.payments.length ? `<p class="muted" style="margin:12px 0 4px">পরিশোধের ইতিহাস ও ডিজিটাল রসিদ:</p>
          <div class="table-scroll"><table class="list">
            <thead><tr><th>তারিখ</th><th>খাত</th><th>পরিমাণ</th><th>রসিদ</th><th></th></tr></thead>
            <tbody>${r.payments.map((p, i) => `<tr><td>${bnDate(p.paid_on)}</td><td>${esc(p.title)}${eventBadge(p)}<br><span class="muted">${METHOD[p.method] || p.method}</span></td><td>${taka(p.amount)}</td><td>${esc(p.receipt_no || "—")}</td><td><button class="btn plain small" type="button" data-g-receipt="${i}">রসিদ দেখুন</button></td></tr>`).join("")}</tbody>
          </table></div>` : `<p class="muted">এখনো কোনো পরিশোধ হয়নি।</p>`}`;
        el.querySelectorAll("[data-g-receipt]").forEach((b) => b.onclick = () => {
          const pay = r.payments[Number(b.dataset.gReceipt)];
          if (!pay) return;
          const st = r.student || c;
          receiptModal({ receipt_no: pay.receipt_no, paid_on: pay.paid_on,
            student_name: st.name, student_code: st.student_code,
            photo_data: st.photo_data, class_name: st.class_name,
            title: pay.title, amount: pay.amount, method: pay.method,
            is_event: pay.is_event,
            total_due: r.total_due, total_paid: r.total_paid,
            balance: r.balance, advance: r.advance });
        });
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    }
    };
    const loadExams = async () => {
    if (view === "exams" && moduleOn("exams")) {
      const el = document.getElementById("g-exams-" + c.id);
      try {
        const list = await API.rpc("guardian_exam_routine",
          { p_token: store.guardian.token, p_student_id: c.id });
        el.innerHTML = list.length ? list.map((r) => `
          <div style="padding:10px 0;border-bottom:1px dashed var(--line)">
            <div style="display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px">
              <span class="name-font">${esc(r.exam.name)}</span>
              <span class="muted">${r.exam.exam_date ? bnDate(r.exam.exam_date) : ""}</span>
            </div>
            ${r.subjects.length ? `<div class="table-scroll"><table class="list">
              <thead><tr><th>বিষয়</th><th>তারিখ</th><th>সময়</th><th>পূর্ণমান</th></tr></thead>
              <tbody>${r.subjects.map((x) => `<tr><td>${esc(x.subject)}</td>
                <td>${x.exam_date ? bnDate(x.exam_date) : "—"}</td>
                <td>${x.start_time ? esc(String(x.start_time).slice(0,5)) : "—"}${x.end_time ? " – " + esc(String(x.end_time).slice(0,5)) : ""}</td>
                <td>${bnNum(x.full_marks)}</td></tr>`).join("")}
              </tbody></table></div>` : `<p class="muted">বিষয় এখনো যোগ হয়নি।</p>`}
          </div>`).join("")
          : `<p class="muted">এখনো কোনো পরীক্ষা নেই।</p>`;
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    }
    };
    const loadResults = async () => {
    if (view === "results" && moduleOn("exams")) {
      const el = document.getElementById("g-results-" + c.id);
      try {
        const list = await API.rpc("guardian_results",
          { p_token: store.guardian.token, p_student_id: c.id });
        el.innerHTML = list.length ? list.map((r) => `
          <div style="padding:10px 0;border-bottom:1px dashed var(--line)">
            <div style="display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px">
              <span class="name-font">${esc(r.exam.name)}</span>
              <span class="muted">${r.exam.exam_date ? bnDate(r.exam.exam_date) : ""}</span>
            </div>
            ${r.subjects.length ? `<div class="table-scroll"><table class="list">
              <thead><tr><th>বিষয়</th><th>পূর্ণমান</th><th>প্রাপ্ত নম্বর</th></tr></thead>
              <tbody>${r.subjects.map((s) => `<tr><td>${esc(s.subject)}</td>
                <td>${bnNum(s.full_marks)}</td><td>${s.obtained == null ? "—" : bnNum(s.obtained)}</td></tr>`).join("")}
              <tr class="total-row"><td>মোট</td><td>${bnNum(r.full_total)}</td><td>${bnNum(r.total)}</td></tr>
              </tbody></table></div>` : `<p class="muted">বিষয় এখনো যোগ হয়নি।</p>`}
            <div class="stat-grid" style="margin-top:10px">
              <div class="stat"><strong>${r.percent == null ? "—" : bnNum(r.percent) + "%"}</strong><span>শতকরা</span></div>
              <div class="stat"><strong>${esc(r.grade || "—")}</strong><span>গ্রেড</span></div>
              <div class="stat"><strong>${r.merit == null ? "—" : bnNum(r.merit)}</strong><span>মেধাক্রম (জামাতে)</span></div>
            </div>
            ${r.entered ? `<div class="btn-row">
              <button class="btn plain small" data-g-sheet="${r.exam.id}">মার্কশিট দেখুন</button></div>`
              : `<p class="muted">নম্বর এখনো বসানো হয়নি।</p>`}
          </div>`).join("") + `<p class="muted" style="margin-top:8px">${GRADE_RULE}</p>`
          : `<p class="muted">এখনো কোনো পরীক্ষার ফলাফল নেই।</p>`;
        el.querySelectorAll("[data-g-sheet]").forEach((b) => b.onclick = async () => {
          try {
            const d = await API.rpc("guardian_marksheet", {
              p_token: store.guardian.token, p_exam_id: b.dataset.gSheet, p_student_id: c.id });
            sheetModal(d, "marksheet");
          } catch (e) { el.innerHTML = alertBox("error", e.message); }
        });
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    }
    };
    const loadRoutine = async () => {
    if (view === "routine" && moduleOn("routine")) {
      const el = document.getElementById("g-routine-" + c.id);
      try {
        const r = await API.rpc("guardian_routine",
          { p_token: store.guardian.token, p_student_id: c.id });
        el.innerHTML = (r.class_name ? `<p class="muted" style="margin:0 0 8px">জামাত: ${esc(r.class_name)}</p>` : "") +
          (r.entries.length ? routineTableHtml(r.entries, false)
            : `<p class="muted">রুটিন এখনো বানানো হয়নি।</p>`);
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    }
    };
    const loadDiary = async () => {
      const el = document.getElementById("g-diary-" + c.id);
      if (!el) return;
      el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
      try {
        const list = await API.rpc("guardian_diary",
          { p_token: store.guardian.token, p_student_id: c.id });
        if (!list.length) {
          el.innerHTML = `<p class="muted">এখনো কোনো ডায়েরি দেওয়া হয়নি।</p>`;
          return;
        }
        // এক দিনের সব বিষয় এক frame-এ (HM-এর app sample অনুযায়ী)
        const byDate = new Map();
        list.forEach((d) => {
          if (!byDate.has(d.diary_date)) byDate.set(d.diary_date, []);
          byDate.get(d.diary_date).push(d);
        });
        el.innerHTML = [...byDate.entries()].map(([date, day]) => {
          const rows = day.slice().sort((a, b) =>
            String(a.created_at).localeCompare(b.created_at));
          const hol = rows.find((d) => d.holiday_closed || d.holiday_open);
          const anchor = rows[0];
          return `<section class="diary-frame diary-frame-guardian">
            ${diaryFrameHead(date)}
            ${rows.map((d, i) => {
              const [fg, bg] = diaryColor(i);
              const initial = String(d.subject || "ড").trim().charAt(0) || "ড";
              return `<div class="diary-row" style="--df-fg:${fg};--df-bg:${bg}">
                <div class="diary-row-subject">
                  <span class="diary-row-ava" aria-hidden="true">${esc(initial)}</span>
                  <span class="diary-subject-name">${esc(d.subject || "ডায়েরি")}${
                    d.is_personal
                      ? ` <span class="badge warn">আপনার সন্তানের জন্য</span>` : ""}</span>
                </div>
                <div class="diary-row-homework">
                  <div class="diary-homework-text">${esc(d.homework || "")}</div>
                  ${d.note ? `<div class="diary-note-text">${esc(d.note)}</div>` : ""}
                </div>
                <div class="diary-row-sign">
                  <span class="diary-sign-check" aria-hidden="true">✓</span>
                  <span class="diary-sign-name">${esc(d.teacher_name || "")}</span>
                </div>
              </div>`;
            }).join("")}
            <div class="diary-guardian-comment">
              <div class="diary-guardian-comment-title">অভিভাবকের মন্তব্য ও স্বাক্ষর</div>
              <button class="btn plain small" type="button"
                data-g-diary-comments="${anchor.id}" aria-expanded="false">মন্তব্য${
                  rows.reduce((n, d) => n + Number(d.my_comment_count || 0), 0) > 0
                    ? " (" + bnNum(rows.reduce((n, d) => n + Number(d.my_comment_count || 0), 0)) + ")" : ""
                } — দেখুন / লিখুন</button>
              <div class="diary-comments" id="g-dc-${c.id}-${anchor.id}" hidden></div>
            </div>
            <div class="diary-frame-foot diary-frame-foot-guardian">
              <span class="diary-guardian-sign">অভিভাবকের স্বাক্ষর: ....................</span>
              <span class="diary-holiday-view">
                <span>বন্ধের তারিখ: <strong>${hol && hol.holiday_closed
                  ? esc(bnDate(hol.holiday_closed)) : "—"}</strong></span>
                <span>খোলার তারিখ: <strong>${hol && hol.holiday_open
                  ? esc(bnDate(hol.holiday_open)) : "—"}</strong></span>
              </span>
            </div>
          </section>`;
        }).join("");
        el.querySelectorAll("[data-g-diary-comments]").forEach((btn) => {
          btn.onclick = () => toggleGuardianDiaryComments(btn, c.id);
        });
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    };
    // অভিভাবকের ডায়েরি মন্তব্য (step41 RPC): দেখা, লেখা, বদলানো, মোছা
    const toggleGuardianDiaryComments = async (btn, studentId) => {
      const entryId = btn.dataset.gDiaryComments;
      const box = document.getElementById("g-dc-" + studentId + "-" + entryId);
      if (!box) return;
      if (!box.hidden) { box.hidden = true;
        btn.setAttribute("aria-expanded", "false"); return; }
      box.hidden = false; btn.setAttribute("aria-expanded", "true");
      box.innerHTML = `<div class="spinner">মন্তব্য লোড হচ্ছে…</div>`;
      const render = (list) => {
        box.innerHTML = `
          <div class="diary-comment-list">${list.length ? list.map((x) => `
            <div class="diary-comment">
              <div>${esc(x.body)}</div>
              <div class="muted">${bnDate(x.created_at)}${x.updated_at
                && x.updated_at !== x.created_at ? " · বদলানো হয়েছে" : ""}</div>
              <div class="btn-row" style="margin-top:4px">
                <button class="btn plain small" type="button"
                  data-g-dc-edit="${x.id}">বদলান</button>
                <button class="btn danger small" type="button"
                  data-g-dc-del="${x.id}">মুছুন</button>
              </div>
            </div>`).join("")
            : `<p class="muted">এখনো কোনো মন্তব্য দেননি।</p>`}</div>
          <div class="g-dc-msg"></div>
          <form class="g-dc-form">
            <input type="hidden" name="comment_id">
            <label>আপনার মন্তব্য</label>
            <textarea name="body" rows="2" required maxlength="2000"
              placeholder="শিক্ষকের জন্য কিছু লিখুন"></textarea>
            <div class="btn-row">
              <button class="btn small" type="submit">মন্তব্য পাঠান</button>
              <button class="btn plain small" type="button"
                data-g-dc-cancel hidden>বদলানো বাতিল</button>
            </div>
          </form>`;
        const form = box.querySelector(".g-dc-form");
        const msgEl = box.querySelector(".g-dc-msg");
        const cancel = box.querySelector("[data-g-dc-cancel]");
        const resetForm = () => { form.reset();
          form.querySelector("[name=comment_id]").value = "";
          form.querySelector("[type=submit]").textContent = "মন্তব্য পাঠান";
          cancel.hidden = true; };
        cancel.onclick = resetForm;
        box.querySelectorAll("[data-g-dc-edit]").forEach((b) =>
          b.onclick = () => {
            const x = list.find((y) => y.id === b.dataset.gDcEdit);
            if (!x) return;
            form.querySelector("[name=comment_id]").value = x.id;
            form.querySelector("[name=body]").value = x.body;
            form.querySelector("[type=submit]").textContent = "মন্তব্য বদলে দিন";
            cancel.hidden = false;
            form.querySelector("[name=body]").focus();
          });
        box.querySelectorAll("[data-g-dc-del]").forEach((b) =>
          b.onclick = async () => {
            if (!confirm("মন্তব্যটা মুছে ফেলবেন?")) return;
            b.disabled = true;
            try {
              await API.rpc("guardian_diary_comment_delete", {
                p_token: store.guardian.token,
                p_student_id: studentId, p_id: b.dataset.gDcDel });
              load();
            } catch (e) { msgEl.innerHTML = alertBox("error", e.message);
              b.disabled = false; }
          });
        form.onsubmit = async (ev) => {
          ev.preventDefault();
          const fd = new FormData(form);
          const body = String(fd.get("body") || "").trim();
          if (!body) { msgEl.innerHTML =
            alertBox("error", "মন্তব্য লিখুন।"); return; }
          const submit = form.querySelector("[type=submit]");
          submit.disabled = true; msgEl.innerHTML = "";
          try {
            await API.rpc("guardian_diary_comment_save", {
              p_token: store.guardian.token,
              p: { student_id: studentId, diary_entry_id: entryId,
                id: fd.get("comment_id") || null, body } });
            load();
          } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
          finally { submit.disabled = false; }
        };
      };
      const load = async () => {
        try {
          const list = await API.rpc("guardian_diary_comments", {
            p_token: store.guardian.token,
            p_student_id: studentId, p_diary_entry_id: entryId });
          render(Array.isArray(list) ? list : []);
        } catch (e) { box.innerHTML = alertBox("error", e.message); }
      };
      load();
    };
    box.querySelectorAll("[data-g-load]").forEach((b) => b.onclick = () => {
      const k = b.dataset.gLoad;
      b.disabled = true; b.textContent = "লোড হচ্ছে…";
      if (k === "g-att") loadAtt();
      else if (k === "g-fees") loadFees();
      else if (k === "g-exams") loadExams();
      else if (k === "g-results") loadResults();
      else if (k === "g-routine") loadRoutine();
      else if (k === "g-diary") loadDiary();
    });
    if (view === "diary" && moduleOn("diary")) loadDiary();
    if (view === "complaints" && moduleOn("complaints")) {
      const el = document.getElementById("g-comp-" + c.id);
      const msg = document.getElementById("g-comp-msg-" + c.id);
      const COMP = { new: "নতুন", seen: "দেখা হয়েছে", resolved: "সমাধান হয়েছে" };
      const loadComp = async () => {
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const list = await API.rpc("guardian_complaints",
            { p_token: store.guardian.token, p_student_id: c.id });
          el.innerHTML = list.length ? list.map((x) => `
            <div style="padding:8px 0;border-bottom:1px dashed var(--line)">
              <span class="badge ${x.status === "resolved" ? "" : x.status === "seen" ? "warn" : "off"}">${COMP[x.status] || x.status}</span>
              <span class="name-font">${esc(x.subject || "অভিযোগ")}</span>
              <span class="muted">· ${bnDate(x.created_at)}</span>
              <div style="margin-top:4px">${esc(x.body)}</div>
              ${x.reply ? `<div class="pa-comp-reply"><strong>প্রতিষ্ঠানের উত্তর:</strong> ${esc(x.reply)}</div>` : ""}
            </div>`).join("")
            : `<p class="muted">এখনো কোনো অভিযোগ জমা দেননি।</p>`;
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("g-comp-form-" + c.id).onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = ev.target.querySelector("button[type=submit]");
        btn.disabled = true; btn.textContent = "জমা হচ্ছে…"; msg.innerHTML = "";
        try {
          await API.rpc("guardian_complaint_submit", {
            p_token: store.guardian.token, p: { student_id: c.id,
              subject: fd.get("subject"), body: fd.get("body") } });
          ev.target.reset();
          msg.innerHTML = alertBox("ok", "অভিযোগ জমা হয়েছে। প্রতিষ্ঠানের উত্তর এখানেই দেখতে পাবেন।");
          loadComp();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "জমা দিন"; }
      };
      document.getElementById("g-comp-load-" + c.id).onclick = loadComp;
    }
    if (view === "fees" && moduleOn("bkash")) {
      const el = document.getElementById("g-bk-" + c.id);
      const msg = document.getElementById("g-bk-msg-" + c.id);
      const form = document.getElementById("g-bk-form-" + c.id);
      let shotData = "";
      const shotInput = form.querySelector("[name=screenshot]");
      shotInput.onchange = async () => {
        if (!shotInput.files[0]) return;
        try {
          shotData = await compressImage(shotInput.files[0], 900, 300000);
          document.getElementById("g-bk-shot-" + c.id).innerHTML =
            `<img class="bkash-shot" style="margin-top:8px" src="${shotData}" alt="স্ক্রিনশট">`;
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      };
      const loadBkash = async () => {
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const list = await API.rpc("guardian_bkash_list",
            { p_token: store.guardian.token, p_student_id: c.id });
          el.innerHTML = list.length ? `<p class="muted" style="margin:0 0 4px">আমার জমাসমূহ:</p>` +
            list.map((b) => `<div style="padding:8px 0;border-bottom:1px dashed var(--line)">
              <span class="badge ${b.status === "approved" ? "" : b.status === "rejected" ? "off" : "warn"}">${{ pending: "অপেক্ষমাণ", approved: "অনুমোদিত", rejected: "বাতিল" }[b.status] || b.status}</span>
              <span>${esc(b.fee_title || "ফি")} — ${taka(b.amount)}</span>
              <div class="muted">Transaction ID: ${esc(b.trx_id)} · ${bnDate(b.created_at)}
              ${b.receipt_no ? `<br>রসিদ নম্বর: ${esc(b.receipt_no)}` : ""}
              ${b.decision_note ? `<br>প্রতিষ্ঠানের মন্তব্য: ${esc(b.decision_note)}` : ""}</div>
            </div>`).join("")
            : `<p class="muted">এখনো বিকাশে কোনো ফি জমা দেননি।</p>`;
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      form.onsubmit = async (ev) => {
        ev.preventDefault();
        if (!shotData) { msg.innerHTML = alertBox("error", "স্ক্রিনশটের ছবি দিন।"); return; }
        const fd = new FormData(form);
        const btn = form.querySelector("button[type=submit]");
        btn.disabled = true; btn.textContent = "জমা হচ্ছে…"; msg.innerHTML = "";
        try {
          await API.rpc("guardian_submit_bkash", { p_token: store.guardian.token, p: {
            student_id: c.id, fee_title: fd.get("fee_title"), amount: fd.get("amount"),
            trx_id: fd.get("trx_id"), screenshot_data: shotData } });
          form.reset(); shotData = "";
          document.getElementById("g-bk-shot-" + c.id).innerHTML = "";
          msg.innerHTML = alertBox("ok", "জমা হয়েছে। প্রতিষ্ঠান যাচাই করে অনুমোদন করলে এখানেই দেখতে পাবেন।");
          loadBkash();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "জমা দিন"; }
      };
      document.getElementById("g-bk-load-" + c.id).onclick = loadBkash;
    }
    if (view === "fees" && moduleOn("fees")) {
      const el = document.getElementById("g-event-" + c.id);
      const msg = document.getElementById("g-event-msg-" + c.id);
      const EV_STATUS = { due: "বাকি আছে", pending: "যাচাই হচ্ছে",
        paid: "পরিশোধ হয়েছে", waived: "মওকুফ" };
      const loadEvents = async () => {
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const list = await API.rpc("guardian_event_fees",
            { p_token: store.guardian.token, p_student_id: c.id });
          el.innerHTML = list.length ? list.map((e) => `
            <div style="padding:8px 0;border-bottom:1px dashed var(--line)">
              <span class="badge ${e.status === "paid" ? "" : e.status === "due" ? "off" : "warn"}">${EV_STATUS[e.status] || e.status}</span>
              <span class="name-font">${esc(e.title)}</span> — <strong>${taka(e.amount)}</strong>
              <div class="muted">${e.due_date ? `শেষ তারিখ: ${bnDate(e.due_date)}` : ""}
              ${e.note ? `<br>${esc(e.note)}` : ""}
              ${e.receipt_no ? `<br>রসিদ নম্বর: ${esc(e.receipt_no)}${e.method ? " · মাধ্যম: " + esc(METHOD[e.method] || e.method) : ""}` : ""}</div>
              ${e.status === "due" && e.is_open && moduleOn("bkash") ? `
              <form data-ev-form="${e.claim_id}" style="margin-top:8px">
                <div class="grid2">
                  <div><label>Transaction ID *</label><input name="trx_id" required placeholder="যেমন: ABC123XYZ"></div>
                  <div><label>স্ক্রিনশট *</label><input name="screenshot" type="file" accept="image/*" required></div>
                </div>
                <div class="btn-row"><button class="btn small" type="submit">বিকাশে জমা দিন</button></div>
              </form>` : ""}
            </div>`).join("")
            : `<p class="muted">এখন কোনো ইভেন্ট ফি নেই।</p>`;
          el.querySelectorAll("[data-ev-form]").forEach((form) => {
            form.onsubmit = async (ev) => {
              ev.preventDefault();
              const fd = new FormData(form);
              const file = form.querySelector("[name=screenshot]").files[0];
              const btn = form.querySelector("button[type=submit]");
              btn.disabled = true; btn.textContent = "জমা হচ্ছে…";
              try {
                const shot = await compressImage(file, 900, 300000);
                await API.rpc("guardian_submit_event_bkash",
                  { p_token: store.guardian.token, p: {
                    student_id: c.id, claim_id: form.dataset.evForm,
                    trx_id: fd.get("trx_id"), screenshot_data: shot } });
                msg.innerHTML = alertBox("ok",
                  "জমা হয়েছে। প্রতিষ্ঠান যাচাই করে অনুমোদন করলে রসিদ এখানেই দেখতে পাবেন।");
                loadEvents();
              } catch (e) {
                msg.innerHTML = alertBox("error", e.message);
                btn.disabled = false; btn.textContent = "বিকাশে জমা দিন";
              }
            };
          });
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("g-event-load-" + c.id).onclick = loadEvents;
    }
    if (view === "leave" && moduleOn("leave")) {
      const el = document.getElementById("g-leave-" + c.id);
      const msg = document.getElementById("g-leave-msg-" + c.id);
      const loadLeave = async () => {
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const list = await API.rpc("guardian_leave_list",
            { p_token: store.guardian.token, p_student_id: c.id });
          el.innerHTML = list.length ? `<p class="muted" style="margin:0 0 4px">আমার আবেদনসমূহ:</p>` +
            list.map((l) => `<div style="padding:8px 0;border-bottom:1px dashed var(--line)">
              <span class="badge ${l.status === "approved" ? "" : l.status === "rejected" ? "off" : "warn"}">${LEAVE_STATUS[l.status] || l.status}</span>
              <span>${bnDate(l.from_date)} — ${bnDate(l.to_date)}</span>
              <div class="muted">কারণ: ${esc(l.reason || "—")}
              ${l.decision_note ? `<br>প্রতিষ্ঠান প্রধানের মন্তব্য: ${esc(l.decision_note)}` : ""}</div>
            </div>`).join("")
            : `<p class="muted">এখনো কোনো ছুটির আবেদন করেননি।</p>`;
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("g-leave-form-" + c.id).onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = ev.target.querySelector("button[type=submit]");
        btn.disabled = true; btn.textContent = "জমা হচ্ছে…"; msg.innerHTML = "";
        try {
          await API.rpc("guardian_apply_leave", { p_token: store.guardian.token, p: {
            student_id: c.id, from_date: fd.get("from_date"),
            to_date: fd.get("to_date"), reason: fd.get("reason") } });
          ev.target.reset();
          msg.innerHTML = alertBox("ok", "ছুটির আবেদন জমা হয়েছে। প্রতিষ্ঠান প্রধানের সিদ্ধান্ত এখানেই দেখতে পাবেন।");
          loadLeave();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "আবেদন জমা দিন"; }
      };
      document.getElementById("g-leave-load-" + c.id).onclick = loadLeave;
    }
  }

  // অভিভাবক: নোটিশ ও ফাইল ডাউনলোড (সবার জন্য একবার)
  async function guardianExtraSections() {
    const box = document.getElementById("g-extra");
    if (!box) return;
    let html = "";
    if (moduleOn("notices")) {
      html += `<section class="card"><h2>নোটিশ</h2>
        <div id="g-notices"><button class="btn plain small" type="button" id="g-notices-load">নোটিশ দেখুন</button></div></section>`;
    }
    if (moduleOn("files")) {
      html += `<section class="card"><h2>ফাইল ও পিডিএফ</h2>
        <div id="g-files"><button class="btn plain small" type="button" id="g-files-load">ফাইল দেখুন</button></div></section>`;
    }
    box.innerHTML = html;
    const loadNotices = async () => {
      const el = document.getElementById("g-notices");
      try {
        const list = await API.rpc("guardian_notices", { p_token: store.guardian.token });
        el.innerHTML = list.length ? list.map((n) => `<div class="notice-item">
          <h3>${esc(n.title)}</h3><div class="muted">${bnDate(n.notice_date)}</div>
          <p>${esc(n.body || "")}</p></div>`).join("")
          : `<p class="muted">এখন কোনো নোটিশ নেই।</p>`;
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    };
    const loadFiles = async () => {
      const el = document.getElementById("g-files");
      try {
        const list = await API.rpc("guardian_files", { p_token: store.guardian.token });
        el.innerHTML = list.length ? list.map((f) => `<div class="notice-item file-row">
          <span><span class="name-font">${esc(f.title)}</span>
          ${f.category_name ? `<br><span class="muted">${esc(f.category_name)}</span>` : ""}</span>
          <a class="btn plain small" href="${esc(safeUrl(f.file_url))}" download="${esc(f.file_name || f.title)}">ডাউনলোড</a>
          </div>`).join("")
          : `<p class="muted">এখন কোনো ফাইল নেই।</p>`;
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    };
    const nb = document.getElementById("g-notices-load");
    if (nb) nb.onclick = () => { nb.disabled = true; nb.textContent = "লোড হচ্ছে…"; loadNotices(); };
    const fb = document.getElementById("g-files-load");
    if (fb) fb.onclick = () => { fb.disabled = true; fb.textContent = "লোড হচ্ছে…"; loadFiles(); };
  }

  // ---------- অ্যাডমিন ----------
  // 'দায়িত্ব দিন' (step29): মোহতামিমের দেওয়া বাড়তি অনুমতি।
  // মেনু শুধু সুবিধা — আসল আটকানো সার্ভারে require_user_module।
  function hasDuty(key) {
    const a = store.admin;
    return !!(a && (a.role === "muhtamim"
      || (Array.isArray(a.duties) && a.duties.includes(key))));
  }
  // AI স্ক্যান: মোহতামিমের duty লাগে না; teacher/accountant শুধু
  // ai_scan duty থাকলে। (hasDuty-র ভেতরেও muhtamim আছে, তবু
  // নিয়মটা এখানে স্পষ্ট রাখা হলো যাতে ভুল বার্তা না আসে।)
  function canAiScan() {
    const a = store.admin;
    return !!(a && (a.role === "muhtamim"
      || (Array.isArray(a.duties) && a.duties.includes("ai_scan"))));
  }
  const DUTY_MENU_KEYS = { students: ["students", "applications", "classes"],
    attendance: ["attendance"], fees: ["fees", "event-fees"],
    donors: ["donors"],
    accounts: ["accounts"], bkash: ["bkash"], exams: ["exams", "results"],
    routine: ["routine"], leave: ["leave"], library: ["library"],
    gallery: ["gallery"], files: ["files"], notices: ["notices"],
    diary: ["diary"], complaints: ["complaints"],
    jamaat_group: ["group"], ai_scan: ["ai-scan"] };
  // step71 (audit ১৪): হিসাবরক্ষকের menu duty অনুযায়ী — duty
  // ছাড়া exams/results/routine/library/gallery/files/notices/
  // leave/diary মেনুতে নয় (ঢুকলেই backend আটকায়/মৃত মেনু);
  // sms/backup/settings মুহতামিম-শুধু, duty-ও নেই। বাকি
  // (ছাত্র/ফি/দাতা/আয়-ব্যয়/বিকাশ/শিক্ষক/রিপোর্ট/হাজিরা-দেখা)
  // হিসাবরক্ষকের নিজের কাজ, duty ছাড়াই থাকবে।
  const ACCOUNTANT_DUTY_MENU = { exams: "exams", results: "exams",
    routine: "routine", library: "library", gallery: "gallery",
    files: "files", notices: "notices", leave: "leave",
    diary: "diary" };
  function accountantMenuOk(k) {
    const a = store.admin;
    if (!a || a.role !== "accountant") return true;
    if (["sms", "backup", "settings", "ai-calls"].includes(k)) return false;
    const duty = ACCOUNTANT_DUTY_MENU[k];
    return !duty || hasDuty(duty);
  }
  // সরাসরি URL-এ এলেও একই নিয়ম — RPC error-এর বদলে স্পষ্ট বার্তা
  function accountantDutyBlock(active, dutyKey, label) {
    const a = store.admin;
    if (!a || a.role !== "accountant" || hasDuty(dutyKey)) return false;
    adminShell(active, `<section class="card">${alertBox("error",
      label + "-এর দায়িত্ব আপনার দেওয়া হয়নি। " +
      "মুহতামিমের কাছ থেকে দায়িত্ব নিলে এই পেজ খুলবে।")}</section>`);
    return true;
  }
  function teacherMenuKeys() {
    const keys = ["home", "students", "attendance", "diary", "group", "exams", "results", "routine", "leave", "notices"]; // step67: শিক্ষক নিজের জামাতের ছাত্র তালিকা+call
    const a = store.admin;
    (Array.isArray(a && a.duties) ? a.duties : []).forEach((d) => {
      (DUTY_MENU_KEYS[d] || []).forEach((k) => {
        if (!keys.includes(k)) keys.push(k);
      });
    });
    return keys;
  }
  const ADMIN_MENU = [
    ["home", "হোম", true],
    ["students", "ছাত্র", true], ["applications", "ভর্তি আবেদন", true],
    ["classes", "জামাত / ক্লাস", true],
    ["ai-scan", "AI স্ক্যান", true, "ai_scan"],
    ["settings", "সেটিংস", true],
    ["sajan", "ওয়েবসাইট সাজান", true],
    ["assistant", "সহকারী শেখান", true],
    ["ai-calls", "অভিভাবক AI কল", true],
    ["duty", "দায়িত্ব দিন", true],
    ["attendance", "হাজিরা", true], ["fees", "ফি ও বকেয়া", true],
    ["event-fees", "ইভেন্ট ফি", true, "fees"],
    ["donors", "দাতা ও যাকাত", true], ["accounts", "আয়-ব্যয়", true],
    ["exams", "পরীক্ষা", true], ["results", "ফলাফল", true, "exams"], ["routine", "রুটিন", true],
    ["leave", "ছুটি", true], ["diary", "ডায়েরি", true],
    ["complaints", "অভিযোগ বাক্স", true],
    ["group", "জামাত গ্রুপ", true, "jamaat_group"],
    ["files", "ফাইল / পিডিএফ", true],
    ["notices", "নোটিশ", true], ["gallery", "ছবি গ্যালারি", true],
    ["library", "লাইব্রেরি", true], ["teachers", "শিক্ষক ও বেতন", true],
    ["bkash", "বিকাশ পেমেন্ট", true], ["sms", "SMS", true],
    ["reports", "রিপোর্ট", true], ["backup", "ব্যাকআপ", true, "reports"],
    ["subscription", "সাবস্ক্রিপশন", true],
  ];

  // ---------- সাবস্ক্রিপশন (শুধু প্রতিষ্ঠান অ্যাডমিন = muhtamim) ----------
  // কঠোর শর্ত: মেয়াদ/সতর্কবার্তা/রিনিউ শিক্ষক, হিসাবরক্ষক বা অভিভাবক
  // দেখতে পাবে না। তাই UI-তে শুধু muhtamim ভূমিকায় কার্ড/মেনু/ব্যানার
  // বসে, আর অন্য ভূমিকায় admin_subscription_status RPC ডাকাই হয় না
  // (সার্ভারেও RPC-টি অ্যাডমিন-শুধু)। অভিভাবক প্যানেল adminShell ব্যবহারই করে না।
  const SUB_PACKAGES = {
    small:  { name: "Basic", limit: "২০০ শিক্ষার্থী পর্যন্ত", monthly: 550, half_yearly: 3135, yearly: 5940 },
    medium: { name: "Standard", limit: "৫০০ শিক্ষার্থী পর্যন্ত", monthly: 780, half_yearly: 4446, yearly: 8424 },
    large:  { name: "Pro", limit: "৫০০-এর বেশি শিক্ষার্থী", monthly: 1390, half_yearly: 7923, yearly: 15012 },
  };
  const SUB_PRODUCTS = {
    website: "শুধু ওয়েবসাইট",
    app: "শুধু অ্যাপ",
    both: "ওয়েবসাইট + অ্যাপ (দুটোই)",
  };
  function isInstitutionAdmin() {
    return !!(store.admin && store.admin.role === "muhtamim");
  }
  // ---------- ধাপ৩: payment pending (অনুমোদনের পর পেমেন্ট বাকি) ----------
  // login ও admin_subscription_status — দুই জায়গা থেকেই আসতে পারে।
  function activationPendingOf(d) {
    if (!d) return false;
    if (d.payment_pending === true) return true;
    const st = String(d.activation_status || "").toLowerCase();
    return st === "payment_pending" || st === "pending_payment" ||
      st === "awaiting_payment";
  }
  function isPaymentPending() {
    return isInstitutionAdmin() && activationPendingOf(store.admin);
  }
  // ছাত্রসংখ্যা থেকে উপযুক্ত প্যাকেজ (backend suggested না দিলে)
  function suggestedPackageOf(d) {
    d = d || {};
    const raw = String((typeof d.suggested_package === "string"
      ? d.suggested_package
      : (d.suggested_package && (d.suggested_package.key ||
          d.suggested_package.package))) || "").toLowerCase();
    if (SUB_PACKAGES[raw]) return raw;
    const byName = { "ছোট": "small", "মাঝারি": "medium", "বড়": "large" };
    if (byName[raw]) return byName[raw];
    const n = Number(d.student_count);
    if (Number.isFinite(n) && n > 0)
      return n <= 200 ? "small" : n <= 700 ? "medium" : "large";
    return "";
  }
  // subscription status এলে activation অবস্থা store-এ মিলিয়ে রাখা —
  // পেমেন্ট হয়ে গেলে ধূসর প্যানেল নিজে থেকেই খুলে যাবে।
  function syncActivationFromStatus(d) {
    if (!d || !isInstitutionAdmin()) return;
    if (d.activation_status === undefined && d.payment_pending === undefined &&
        d.student_count === undefined && d.suggested_package === undefined &&
        d.website_enabled === undefined && d.site_template === undefined)
      return;
    const a = Object.assign({}, store.admin);
    if (d.activation_status !== undefined)
      a.activation_status = d.activation_status || "";
    if (d.payment_pending !== undefined)
      a.payment_pending = d.payment_pending === true;
    if (d.student_count !== undefined && d.student_count !== null)
      a.student_count = Number(d.student_count);
    if (d.suggested_package !== undefined)
      a.suggested_package = d.suggested_package || "";
    if (d.website_enabled !== undefined)
      a.website_enabled = d.website_enabled === true;
    if (d.site_template !== undefined)
      a.site_template = d.site_template || "";
    if (d.slug) a.slug = d.slug;
    store.admin = a;
  }
  // পেমেন্ট নম্বর: config.js-এর paymentBkashNumber এক জায়গা থেকে
  // আসে; বিকাশ ও নগদ — দুটোতেই একই নম্বর।
  // খালি/ভুল থাকলে ভুয়া নম্বর নয় — সৎ বার্তা, অর্ডার বন্ধ।
  function paymentBkash() {
    let n = String(((window.APP_CONFIG || {}).paymentBkashNumber) || "")
      .replace(/[\s-]/g, "");
    if (n.startsWith("+880")) n = "0" + n.slice(4);
    return { number: n, ready: /^01[0-9]{9}$/.test(n) };
  }
  let subStatusCache = null; // { token, at, promise }
  function fetchSubscriptionStatus(force) {
    if (!isInstitutionAdmin()) return Promise.resolve(null); // অন্য ভূমিকায় RPC নয়
    const tok = store.admin.token;
    const now = Date.now();
    if (!force && subStatusCache && subStatusCache.token === tok &&
        now - subStatusCache.at < 300000) return subStatusCache.promise;
    const promise = API.rpc("admin_subscription_status", { p_token: tok })
      .then((d) => { syncActivationFromStatus(d); return d; })
      .catch((e) => { if (subStatusCache && subStatusCache.promise === promise)
        subStatusCache = null; throw e; });
    subStatusCache = { token: tok, at: now, promise };
    return promise;
  }
  // অবস্থা বোঝা: status/days_left/তারিখ — যেটাই আসুক, সৎভাবে
  function subState(d) {
    d = d || {};
    const status = String(d.status || "").toLowerCase();
    let days = (d.days_left === null || d.days_left === undefined || d.days_left === "")
      ? null : Number(d.days_left);
    if (days !== null && !Number.isFinite(days)) days = null;
    const exp = d.subscription_expires_at || d.subscription_until || "";
    if (days === null && exp) {
      const t = new Date(exp).getTime();
      if (Number.isFinite(t)) days = Math.ceil((t - Date.now()) / 86400000);
    }
    const expired = status === "expired" || (days !== null && days < 0) ||
      (status === "" && days === null && !!exp && new Date(exp).getTime() < Date.now());
    const warn = !expired && (status === "expiring" || status === "expiring_soon" ||
      (days !== null && days <= 7));
    return { days, exp, expired, warn, status };
  }
  function subDaysText(st) {
    if (st.expired) return st.days !== null && st.days < 0
      ? bnDigits(Math.abs(st.days)) + " দিন আগে মেয়াদ শেষ হয়েছে"
      : "মেয়াদ শেষ হয়ে গেছে";
    if (st.days === null) return "—";
    if (st.days === 0) return "আজই শেষ দিন";
    return "আর " + bnDigits(st.days) + " দিন বাকি";
  }
  function subscriptionCardHtml(d, onPage) {
    const st = subState(d);
    const cls = st.expired ? " is-expired" : st.warn ? " is-warn" : "";
    const pkg = SUB_PACKAGES[d.package];
    const hasPackage = d.has_package === true || !!pkg;
    const payPending = activationPendingOf(d);
    const badge = payPending
      ? `<span class="badge warn">পেমেন্ট বাকি</span>`
      : d.is_trial && !hasPackage
      ? `<span class="badge warn">ফ্রি ট্রায়াল</span>`
      : !hasPackage ? `<span class="badge off">প্যাকেজ নেওয়া হয়নি</span>`
      : st.expired ? `<span class="badge off">মেয়াদ শেষ</span>`
      : st.warn ? `<span class="badge warn">মেয়াদ শেষের কাছাকাছি</span>`
      : `<span class="badge">সাবস্ক্রিপশন চালু</span>`;
    const alert = payPending
      ? alertBox("info", "পেমেন্ট সম্পন্ন হলে সব চালু হবে। " +
          "নিচ থেকে প্যাকেজ বেছে নিন।")
      : st.expired
      ? alertBox("error", "আপনার প্রতিষ্ঠানের সাবস্ক্রিপশনের মেয়াদ শেষ হয়ে গেছে। " +
          "সেবা চালু রাখতে এখনই রিনিউ করুন।")
      : st.warn
      ? alertBox("info", "সতর্কবার্তা: সাবস্ক্রিপশনের মেয়াদ শেষ হতে " +
          (st.days === 0 ? "আজই শেষ দিন" : "আর মাত্র " + bnDigits(st.days) + " দিন বাকি") +
          "। মেয়াদ শেষ হওয়ার আগেই রিনিউ করে নিন।")
      : "";
    return `<section class="card sub-card${cls}">
      <div class="sub-head"><h2>সাবস্ক্রিপশন</h2>${badge}</div>
      ${alert}
      <div class="sub-grid">
        <div class="sub-stat"><span>প্রতিষ্ঠান</span>
          <strong>${esc(d.institution_name || settings().name || "—")}</strong></div>
        <div class="sub-stat"><span>প্রতিষ্ঠানের নির্দিষ্ট আইডি</span>
          <strong dir="ltr">${esc(d.public_code || "—")}</strong></div>
        <div class="sub-stat"><span>মেয়াদ শেষের তারিখ</span>
          <strong>${st.exp ? esc(bnDate(st.exp)) : "এখনো বসানো হয়নি"}</strong></div>
        <div class="sub-stat"><span>বাকি সময়</span>
          <strong>${esc(subDaysText(st))}</strong></div>
        <div class="sub-stat"><span>প্যাকেজ</span>
          <strong>${hasPackage
            ? esc((pkg ? pkg.name + " প্যাকেজ" : d.package)
                + (d.billing === "yearly" ? " · বার্ষিক" : d.billing === "monthly" ? " · মাসিক" : "")
                + (SUB_PRODUCTS[d.product] ? " · " + SUB_PRODUCTS[d.product] : ""))
            : d.is_trial ? "ফ্রি ট্রায়াল — প্যাকেজ নেওয়া হয়নি" : "এখনো প্যাকেজ নেওয়া হয়নি"}</strong></div>
        <div class="sub-stat"><span>পরিমাণ</span>
          <strong>${hasPackage && d.amount != null
            ? taka(d.amount) + (d.billing === "yearly" ? " / বছর" : d.billing === "monthly" ? " / মাস" : "")
            : "—"}</strong></div>
        <div class="sub-stat"><span>ওয়েবসাইট</span>
          <strong>${d.website_enabled === false ? "বন্ধ আছে" : "চালু আছে"}</strong>
          ${d.website_url || d.slug ? `<a href="${esc(safeUrl(d.website_url ||
            ("https://pathangon.com/" + d.slug)))}" target="_blank"
            rel="noopener" dir="ltr">${esc(String(d.website_url ||
            ("https://pathangon.com/" + d.slug)).replace(/^https?:\/\//, ""))}</a>` : ""}</div>
      </div>
      ${!hasPackage ? alertBox("info",
        "এখনো কোনো প্যাকেজ নেওয়া হয়নি। নিচ থেকে প্যাকেজ বেছে এখান থেকেই নিতে পারবেন।") : ""}
      <div class="btn-row">
        ${onPage
          ? `<button type="button" class="btn" data-renew-scroll>${hasPackage ? "রিনিউ করুন" : "প্যাকেজ নিন"}</button>`
          : `<a class="btn" href="#/admin/subscription">${hasPackage ? "রিনিউ করুন" : "প্যাকেজ নিন"}</a>`}
      </div>
    </section>`;
  }
  // অন্য অ্যাডমিন পেজের উপরে শুধু সতর্ক ব্যানার (৭ দিন বা কম / মেয়াদ শেষ)
  async function loadSubscriptionBanner() {
    if (!isInstitutionAdmin() || isPaymentPending()) return;
    const slot = document.getElementById("sub-banner-slot");
    if (!slot) return;
    try {
      const d = await fetchSubscriptionStatus(false);
      if (!d || !document.body.contains(slot)) return;
      const st = subState(d);
      if (!st.expired && !st.warn) { slot.innerHTML = ""; return; }
      slot.innerHTML = `<div class="sub-banner ${st.expired ? "is-expired" : "is-warn"}"
          role="alert">
        <span>${st.expired
          ? "সাবস্ক্রিপশনের মেয়াদ শেষ হয়ে গেছে।"
          : "সাবস্ক্রিপশনের মেয়াদ শেষ হতে " +
            (st.days === 0 ? "আজই শেষ দিন" : "আর মাত্র " + bnDigits(st.days) + " দিন বাকি") + "।"}
        </span>
        <a class="btn ${st.expired ? "" : "gold"} small" href="#/admin/subscription">রিনিউ করুন</a>
      </div>`;
    } catch (_) { slot.innerHTML = ""; } // RPC না এলে প্যানেল ভাঙবে না
  }

  function adminShell(active, body) {
    const a = store.admin;
    // ধাপ৩: payment pending মোহতামিম — প্যানেল সব দেখা যাবে ও
    // scroll হবে, কিন্তু subscription/payment পেজ ছাড়া সব ধূসর
    // ও pointer-events বন্ধ। নিচে tab bar-এ শুধু 'পেমেন্ট করুন'।
    const payPending = isPaymentPending();
    const payLocked = payPending && active !== "subscription";
    // perf: একই প্যানেলে page বদলালে sidebar/topbar আবার না এঁকে
    // শুধু body বদলানো হয় — পুরো shell render-এর ঝাঁকি ও খরচ বাঁচে।
    // payment-pending অবস্থায় আগের মতোই পুরো render (ধূসর নিয়ম)।
    if (!payPending) {
      const existing = document.querySelector(
        ".pa-panel.pa-admin, .pa-panel.pa-teacher");
      const bodyEl = existing && existing.querySelector(".pa-body");
      if (existing && bodyEl &&
          existing.dataset.paRole === a.role &&
          existing.dataset.paPayPending === "false") {
        document.querySelectorAll(".modal-back")
          .forEach((m) => m.remove());
        const searchBox = document.getElementById("pa-search-results");
        if (searchBox) { searchBox.hidden = true; searchBox.innerHTML = ""; }
        const searchIn = document.getElementById("pa-search");
        if (searchIn) searchIn.value = "";
        const plusMenuEl = document.getElementById("a-plus-menu");
        if (plusMenuEl) plusMenuEl.hidden = true;
        existing.querySelectorAll(".pa-nav a").forEach((el) => {
          el.classList.toggle("active",
            (el.getAttribute("href") || "") === "#/admin/" + active);
        });
        const slot = document.getElementById("sub-banner-slot");
        if (slot) slot.style.display =
          active === "subscription" ? "none" : "";
        bodyEl.innerHTML = body;
        lazyImgs(bodyEl);
        window.scrollTo(0, 0);
        if (active !== "subscription" && isInstitutionAdmin())
          loadSubscriptionBanner();
        bindGroupBadge(a.token);
        return;
      }
    }
    const payBanner = payPending ? `<div class="pay-pending-banner" role="alert">
        <span><strong>পেমেন্ট সম্পন্ন হলে সব চালু হবে</strong>
          <small>আপনার প্রতিষ্ঠান অনুমোদিত হয়েছে। পেমেন্ট বাকি থাকায়
            প্যানেল এখন শুধু দেখা যাবে, কাজ করা যাবে না।</small></span>
        ${active === "subscription" ? "" :
          `<a class="btn" href="#/admin/subscription">পেমেন্ট করুন</a>`}
      </div>` : "";
    const payTabBar = payPending ? `<nav class="pay-tabbar"
        aria-label="পেমেন্ট">
        <a href="#/admin/subscription" class="${active === "subscription" ? "active" : ""}">
          ${paIcon("payment", "pa-nav-ic")}<span>পেমেন্ট করুন</span></a>
      </nav>` : "";
    const isTeacher = a.role === "teacher";
    const roleName = { muhtamim: isSchool() ? "প্রধান শিক্ষক" : "মুহতামিম", accountant: "হিসাবরক্ষক", teacher: "শিক্ষক" }[a.role] || a.role;
    // হিসাবরক্ষকের মেনু duty অনুযায়ী (accountantMenuOk, step71)
    const menu = ADMIN_MENU.filter(([k, t, ready, mod]) => moduleOn(mod || k) &&
      (!isTeacher || teacherMenuKeys().includes(k)) &&
      accountantMenuOk(k) &&
      ((k !== "subscription" && k !== "sajan" && k !== "assistant"
        && k !== "ai-calls" && k !== "duty") || isInstitutionAdmin()) &&
      (k !== "complaints" || isInstitutionAdmin() || hasDuty("complaints")) &&
      (k !== "group" || a.role === "muhtamim" || a.role === "teacher"
        || hasDuty("jamaat_group")) &&
      // AI স্ক্যান: শুধু মুহতামিম অথবা ai_scan দায়িত্বপ্রাপ্ত
      // (শিক্ষক/হিসাবরক্ষক — দায়িত্ব ছাড়া কারো মেনুতে নয়)
      (k !== "ai-scan" || canAiScan()));
    const plusLinks = [
      ["add-student", "নতুন ছাত্র"],
      ["applications", "ভর্তি আবেদন"],
      ["classes", "জামাত / ক্লাস"],
      ...(moduleOn("teachers") ? [["teachers", "শিক্ষক ও বেতন"]] : []),
      ...(moduleOn("donors") && (a.role !== "teacher" || hasDuty("donors"))
        ? [["donors", "দাতা ও যাকাত"]] : []),
      ...(moduleOn("accounts") && (["muhtamim", "accountant"].includes(a.role)
          || hasDuty("accounts"))
        ? [["accounts", "আয়-ব্যয়"]] : []),
      ...(moduleOn("fees") && (["muhtamim", "accountant"].includes(a.role)
          || hasDuty("fees"))
        ? [["event-fees", "ইভেন্ট ফি"]] : []),
      ...(moduleOn("routine") && accountantMenuOk("routine")
        ? [["routine", "রুটিন"]] : []),
    ];
    const action = isTeacher
      ? `<a class="pa-action" href="#/admin/diary">ডায়েরি দিন</a>`
      : `<span class="admin-plus-wrap">
          <button type="button" class="pa-action" id="a-plus"
            aria-haspopup="true" aria-expanded="false">+ নতুন কাজ</button>
          <span class="admin-plus-menu" id="a-plus-menu" hidden>
            ${plusLinks.map(([k, t]) => k === "add-student"
              ? `<button type="button" id="a-plus-student">${paIcon("students","pa-nav-ic")}${t}</button>`
              : `<a href="#/admin/${k}">${paIcon(k,"pa-nav-ic")}${t}</a>`).join("")}
          </span>
        </span>`;
    shell(`<div class="pa-panel ${isTeacher ? "pa-teacher" : "pa-admin"}${payPending ? " pa-pay-pending" : ""}${payLocked ? " pa-pay-locked" : ""}" data-pa-role="${esc(a.role)}" data-pa-pay-pending="${payPending}">
      <aside class="pa-sidebar">
        ${paBrand(isTeacher ? "শিক্ষক প্যানেল" : "অ্যাডমিন প্যানেল",
          isTeacher ? "শিক্ষকের নিজের প্যানেল" : roleName + "র প্যানেল")}
        <nav class="pa-nav" aria-label="${isTeacher ? "শিক্ষক" : "অ্যাডমিন"} মেনু">
          ${menu.map(([k, t, ready]) => ready
            ? `<a href="#/admin/${k}" class="${k === active ? "active" : ""}">
                 ${paIcon(k,"pa-nav-ic")}${k === "group" ? groupLabel() : t}${k === "group"
                   ? `<span class="pa-nav-badge pa-group-nav-badge"
                        data-group-badge hidden></span>` : ""}</a>`
            : `<span class="soon">${paIcon(k,"pa-nav-ic")}${t}<span class="soon-tag">পরের ধাপে</span></span>`).join("")}
          <a href="#" id="a-logout">${paIcon("logout","pa-nav-ic")}লগআউট</a>
        </nav>
        <div class="pa-side-card">
          <strong class="name-font">${esc(a.display_name || roleName)}</strong>
          <span>${esc(roleName)} · ${esc(settings().name || "")}</span>
          ${isInstitutionAdmin()
            ? `<a href="#/admin/assistant">সহকারী শেখান</a>` : ""}
        </div>
        ${paPowered()}
      </aside>
      <div class="pa-main">
        ${paTopbar(String(a.display_name || roleName).trim().charAt(0), action)}
        ${payBanner}
        ${active !== "subscription" && isInstitutionAdmin() && !payPending
          ? `<div id="sub-banner-slot"></div>` : ""}
        <div class="pa-body">${body}</div>
      </div>
      ${payTabBar}
    </div>`, null, true);
    if (payLocked) {
      // ধূসর অংশে ক্লিক/কীবোর্ড — কোনোটাই কাজ করবে না
      // (plus ও search-সহ); scroll শুধু পেজের।
      document.querySelectorAll(
        ".pa-pay-locked .pa-sidebar a, .pa-pay-locked .pa-sidebar button," +
        ".pa-pay-locked .pa-topbar a, .pa-pay-locked .pa-topbar button," +
        ".pa-pay-locked .pa-topbar input, .pa-pay-locked .pa-body a," +
        ".pa-pay-locked .pa-body button, .pa-pay-locked .pa-body input," +
        ".pa-pay-locked .pa-body select, .pa-pay-locked .pa-body textarea")
        .forEach((el) => {
          el.setAttribute("tabindex", "-1");
          el.setAttribute("aria-disabled", "true");
          if ("disabled" in el) el.disabled = true;
        });
      const searchIn = document.getElementById("pa-search");
      if (searchIn) { searchIn.disabled = true;
        searchIn.placeholder = "পেমেন্টের পর চালু হবে"; }
    }
    window.scrollTo(0, 0);
    document.getElementById("a-logout").onclick = (e) => { e.preventDefault(); logout("admin"); };
    if (!payLocked) bindPanelSearch([
      ...menu.filter((x) => x[2]).map(([k, t]) => ({
        k, t: k === "group" ? groupLabel() : t, href: "#/admin/" + k })),
      ...(isTeacher ? [] : plusLinks.map(([k, t]) => ({ k, t, href: "#/admin/" + k }))),
    ]);
    const plusBtn = document.getElementById("a-plus");
    const plusMenu = document.getElementById("a-plus-menu");
    if (plusBtn && payLocked) plusBtn.disabled = true;
    if (plusBtn && plusMenu && !payLocked) {
      plusBtn.onclick = (e) => {
        e.stopPropagation();
        const open = plusMenu.hidden;
        plusMenu.hidden = !open;
        plusBtn.setAttribute("aria-expanded", String(open));
      };
      if (!adminShell._plusBound) {
        adminShell._plusBound = true;
        document.addEventListener("click", () => {
          const m = document.getElementById("a-plus-menu");
          if (m) m.hidden = true;
        });
      }
      const addBtn = document.getElementById("a-plus-student");
      if (addBtn) addBtn.onclick = () => {
        try { sessionStorage.setItem("pa-add-student", "1"); } catch (_) {}
        if ((location.hash || "") === "#/admin/students") pageAdminStudents();
        else location.hash = "#/admin/students";
      };
    }
    if (active !== "subscription" && isInstitutionAdmin() && !payPending)
      loadSubscriptionBanner();
    bindGroupBadge(a.token);
  }
  function adminGuard() {
    if (!store.admin || store.admin.role === "super_admin") { location.hash = "#/admin-login"; return false; }
    return true;
  }
  function adminError(e) {
    if (/লগইন মেয়াদ/.test(e.message)) { store.admin = null; location.hash = "#/admin-login"; return; }
    adminShell("", `<section class="card">${alertBox("error", e.message)}
      <div class="btn-row"><button class="btn plain" onclick="location.reload()">আবার চেষ্টা করুন</button></div></section>`);
  }


  // ---------- অ্যাডমিন: সাবস্ক্রিপশন ও রিনিউ (শুধু প্রতিষ্ঠান অ্যাডমিন) ----------
  // Rasel-এর নির্দেশ (2026-12-30): homepage-এর payment page
  // (pathangon.com/payment) হুবহু এখানে — package, মাসিক/বার্ষিক,
  // website/app/both, দাম, অর্ডার তৈরি, payment modal (বিকাশ/নগদ/
  // রকেট), নম্বর, TrxID, polling, success সব same same।
  // পার্থক্য শুধু: প্রতিষ্ঠান ID/নাম/যোগাযোগের নম্বর চাওয়া হয় না —
  // login করা প্রতিষ্ঠান token থেকেই চেনা হয়।
  async function pageAdminSubscription() {
    if (!adminGuard()) return;
    if (!isInstitutionAdmin()) { location.hash = "#/admin/students"; return; }
    adminShell("subscription", `<div class="spinner">লোড হচ্ছে…</div>`);
    let status = null, statusErr = null;
    try { status = await fetchSubscriptionStatus(true); }
    catch (e) { statusErr = e; }
    if (!isInstitutionAdmin()) return;
    const bk = paymentBkash();
    const payPendingSub = activationPendingOf(status) || isPaymentPending();
    const suggestedPkg = suggestedPackageOf(status) ||
      suggestedPackageOf(store.admin);
    const hasPkg = !!(status && (status.has_package || SUB_PACKAGES[status.package]));
    const instName = (status && status.institution_name) || settings().name || "";
    const instCode = (status && status.public_code) || "";
    const pkgBtns = Object.entries(SUB_PACKAGES).map(([k, p]) => `
      <button type="button" class="pay-pkg-btn${k === suggestedPkg && payPendingSub ? " is-suggested" : ""}" data-sub-package="${k}" aria-pressed="false">
        <strong>${p.name} প্যাকেজ${k === suggestedPkg && payPendingSub
          ? ` <span class="badge warn">আপনার জন্য উপযুক্ত</span>` : ""}</strong>
        <span>${p.limit}</span>
        <span class="pay-pkg-price">মাসে ${taka(p.monthly)} · coupon-এ ছাড়</span>
      </button>`).join("");
    const prodBtns = [
      ["website", "শুধু ওয়েবসাইট", "প্রতিষ্ঠানের ওয়েবসাইট"],
      ["app", "শুধু অ্যাপ", "ম্যানেজমেন্ট অ্যাপ"],
      ["both", "দুটোই", "ওয়েবসাইট ও অ্যাপ"],
    ].map(([k, t, s]) => `
      <button type="button" class="pay-pkg-btn" data-sub-product="${k}" aria-pressed="false">
        <strong>${t}</strong><span>${s}</span>
      </button>`).join("");
    const instType = (status && status.institution_type) ||
      settings().institution_type || (isSchool() ? "school" : "madrasa");
    const tplPrefix = instType === "school" ? "school" : "madrasa";
    const websiteState = {
      enabled: !(status && status.website_enabled === false) &&
        !(store.admin && store.admin.website_enabled === false &&
          (!status || status.website_enabled === undefined)),
      template: (status && (status.site_template || status.template)) ||
        (store.admin && store.admin.site_template) ||
        settings().site_template || (tplPrefix + "-1"),
    };
    if (!new RegExp("^" + tplPrefix + "-[1-5]$").test(websiteState.template))
      websiteState.template = tplPrefix + "-1";
    const websiteUrl = (status && status.website_url) ||
      ((status && status.slug) || (store.admin && store.admin.slug)
        ? "https://pathangon.com/" +
          ((status && status.slug) || store.admin.slug) : "");
    const tplBtns = [1, 2, 3, 4, 5].map((n) => `
      <button type="button" class="renew-opt" data-website-template="${tplPrefix}-${n}"
        aria-pressed="false"><strong>টেমপ্লেট ${bnDigits(n)}</strong></button>`).join("");
    const methodBtn = (key, label, logo) => `
      <button type="button" class="pay-method-btn method-${key}" data-pay-method="${key}" aria-pressed="false">
        <span class="pay-method-logo"><img src="/images/${logo}" alt="${label}" loading="lazy"></span>
        <span class="pay-method-name">${label}${key === "rocket" ? " (শীঘ্রই আসছে)" : ""}</span>
        <span class="pay-method-check"><svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M20 6 9 17l-5-5"/></svg></span>
      </button>`;
    adminShell("subscription", `
      <div id="sub-card-slot">${status
        ? subscriptionCardHtml(status, true)
        : `<section class="card sub-card"><h2>সাবস্ক্রিপশন</h2>
           ${alertBox("error", "সাবস্ক্রিপশনের তথ্য এখন আসছে না" +
             (statusErr ? " — " + statusErr.message : "") +
             "। কিছুক্ষণ পরে আবার চেষ্টা করুন।")}
           <div class="btn-row"><button class="btn plain" id="sub-retry">আবার চেষ্টা করুন</button></div>
           </section>`}</div>
      <div class="pa-paypage" id="renew-box">
      ${bk.ready ? "" : `<p class="pay-notice"><strong>বিকাশ নম্বর শীঘ্রই জানানো হবে।</strong> অনলাইন পেমেন্ট এখনো চালু হয়নি, তাই এখন অর্ডার নেওয়া হচ্ছে না।</p>`}
      <div class="pay-card">
        <h2 class="pay-card-title">প্যাকেজ বেছে নিন</h2>
        ${payPendingSub ? `<p>আপনার ছাত্রসংখ্যা অনুযায়ী উপযুক্ত প্যাকেজটি আগে বেছে রাখা হয়েছে — চাইলে যেকোনো প্যাকেজ বেছে নিতে পারবেন। পেমেন্ট মিললেই সব চালু হবে।</p>` : ""}
        <div class="pay-pkg-grid" role="group" aria-label="প্যাকেজ বেছে নিন">${pkgBtns}</div>
        <div class="billing-switch pay-billing" role="group" aria-label="মাসিক বা বার্ষিক বেছে নিন">
          <button type="button" class="billing-opt" data-sub-billing="monthly" aria-pressed="false">১ মাস</button>
          <button type="button" class="billing-opt" data-sub-billing="half_yearly" aria-pressed="false">৬ মাস · ৫% ছাড়</button>
          <button type="button" class="billing-opt" data-sub-billing="yearly" aria-pressed="false">১ বছর · ১০% ছাড়</button>
        </div>
        <h3 class="pay-subtitle">কী নিতে চান?</h3>
        <div class="pay-pkg-grid pay-product-grid" role="group" aria-label="ওয়েবসাইট, অ্যাপ বা দুটোই বেছে নিন">${prodBtns}</div>
        <p class="pay-product-note">যেটাই বেছে নিন, প্যাকেজের দাম একই থাকবে।</p>
        <div id="renew-product-note"></div>
        <div style="display:flex;gap:8px;margin:14px 0"><input id="sub-coupon" placeholder="Coupon code থাকলে লিখুন" style="flex:1;text-transform:uppercase"><button type="button" class="btn" id="sub-coupon-apply">Coupon বসান</button></div><p id="sub-coupon-msg"></p><div class="pay-summary"><div><span>আপনার পছন্দ</span>
          <strong id="sum-package">—</strong><span id="sum-billing">—</span><span id="sum-product">—</span></div>
          <div class="pay-summary-amount"><span>মোট দিতে হবে</span><strong id="sum-amount">—</strong></div></div>
        ${bk.ready ? `<p class="pay-number-preview">টাকা পাঠাতে পারবেন বিকাশ, নগদ-এ। অর্ডার তৈরি হলে পেমেন্ট উইন্ডোতে নম্বর দেখাবে।</p>` : ""}
        <p class="pay-lock-note" id="renew-lock-note" hidden>অর্ডার তৈরি হয়ে গেছে, তাই প্যাকেজ এখন বদলানো যাবে না। বদলাতে চাইলে নিচে “নতুন অর্ডার শুরু করুন” চাপুন।</p>
      </div>
      <div class="pay-card">
        <div class="pay-step-head"><span class="step-no num">১</span>
          <h2>${hasPkg ? "রিনিউ অর্ডার তৈরি করুন" : "অর্ডার তৈরি করুন"}</h2></div>
        <div class="pay-renew-done" style="margin-top:0">পেমেন্ট হবে এই প্রতিষ্ঠানের জন্য:
          <strong>${esc(instName || "আপনার প্রতিষ্ঠান")}</strong>${instCode
            ? ` (আইডি: <span dir="ltr">${esc(instCode)}</span>)` : ""}।
          লগইন থাকায় প্রতিষ্ঠান নিজে থেকেই চেনা হবে — আইডি, নাম বা
          যোগাযোগের নম্বর দিতে হবে না।</div>
        <div id="renew-msg"></div>
        <p style="margin-top:16px"><button type="button" id="renew-create"
          class="btn btn-teal btn-block" ${bk.ready ? "" : "disabled"}>অর্ডার তৈরি করুন</button></p>
      </div>
      <div class="pay-card" id="pay-order-card" hidden>
        <div class="pay-step-head"><span class="step-no num">২</span><h2>অর্ডার তৈরি হয়েছে</h2></div>
        <p class="pay-order-line">আপনার অর্ডার নম্বর: <strong id="renew-order-code" dir="ltr">—</strong>
          <span>(নিজের কাছে রেখে দিন)</span></p>
        <p>এবার পেমেন্ট উইন্ডোতে বিকাশ বা নগদ বেছে টাকা পাঠিয়ে (রকেট শীঘ্রই আসছে) ট্রানজেকশন আইডি জমা দিন।</p>
        <button type="button" id="pay-open-btn" class="btn btn-primary btn-block">পেমেন্ট করুন</button>
        <p class="pay-alt"><button type="button" id="renew-reset" class="pay-reset-btn">নতুন অর্ডার শুরু করুন</button></p>
      </div>
      <div class="pay-card pay-help-card">
        <h2 class="pay-card-title">পেমেন্টে সমস্যা বা দেরি হলে যোগাযোগ করুন</h2>
        <p>টাকা পাঠানোর পর যাচাই হতে দেরি হলে বা কোনো সমস্যা হলে এখান থেকেই সরাসরি যোগাযোগ করুন। অর্ডার নম্বর ও ট্রানজেকশন আইডি (TrxID) জানালে আমরা যাচাই করে চালু করে দেব।</p>
        <div class="pay-help-actions">
          <a class="btn btn-teal pay-help-btn" href="https://wa.me/8801606446847" target="_blank" rel="noopener">WhatsApp-এ মেসেজ করুন: <span dir="ltr">01606446847</span></a>
          <a class="btn btn-ghost pay-help-btn" href="mailto:pathangon26@gmail.com">ইমেইল করুন: <span dir="ltr">pathangon26@gmail.com</span></a>
        </div>
      </div>
      <div id="pay-modal" class="pay-modal" hidden>
        <div class="pay-modal-overlay" id="pay-modal-overlay"></div>
        <div class="pay-modal-box" role="dialog" aria-modal="true" aria-labelledby="pay-modal-title">
          <button type="button" id="pay-modal-close" class="pay-modal-close" aria-label="পেমেন্ট উইন্ডো বন্ধ করুন"><svg class="ic" viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M18 6 6 18M6 6l12 12"/></svg></button>
          <h2 id="pay-modal-title" class="pay-modal-title">পেমেন্ট করুন</h2>
          <div class="pay-steps" aria-label="পেমেন্টের ধাপ">
            <span class="pay-step done"><span class="pay-step-dot"><svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M20 6 9 17l-5-5"/></svg></span>অর্ডার</span>
            <span class="pay-step-line"></span>
            <span class="pay-step now" id="pay-step-pay"><span class="pay-step-dot num">২</span>পেমেন্ট</span>
            <span class="pay-step-line"></span>
            <span class="pay-step" id="pay-step-confirm"><span class="pay-step-dot num">৩</span>কনফার্ম</span>
          </div>
          <div class="pay-renew-confirm pay-step2-renew">
            <span class="pay-renew-label">পেমেন্ট হচ্ছে এই প্রতিষ্ঠানের জন্য</span>
            <strong class="pay-renew-name">${esc(instName || "আপনার প্রতিষ্ঠান")}</strong>
            ${instCode ? `<span class="pay-renew-meta">আইডি: <span dir="ltr">${esc(instCode)}</span></span>` : ""}
            <p class="pay-renew-question">টাকা পাঠানোর আগে নামটি আরেকবার মিলিয়ে নিন — এই প্রতিষ্ঠানের জন্যই টাকা পাঠাচ্ছেন তো?</p>
          </div>
          <p class="pay-order-line pay-modal-order">অর্ডার নম্বর: <strong id="pay-order-code" dir="ltr">—</strong></p>
          <div class="pay-methods" role="group" aria-label="পেমেন্ট মাধ্যম বেছে নিন">
            ${methodBtn("bkash", "বিকাশ", "bkash-logo.svg")}
            ${methodBtn("nagad", "নগদ", "nagad-logo.svg")}
            ${methodBtn("rocket", "রকেট", "rocket-logo.svg")}
          </div>
          <div class="pay-boxes">
            <div class="pay-big-box pay-method-box">
              <span id="pay-method-label">এই বিকাশ নম্বরে পাঠান</span>
              <div class="pay-big-row"><strong id="pay-method-number" class="pay-big-number" dir="ltr">${esc(bk.number || "—")}</strong>
              <button type="button" id="pay-copy-number" class="btn btn-ghost pay-copy-btn">নম্বর কপি করুন</button></div>
              <p id="pay-method-note" class="pay-method-note" hidden></p>
            </div>
            <div class="pay-big-box pay-amount-box"><span>পাঠাতে হবে ঠিক</span>
              <div class="pay-big-row"><strong id="pay-amount" class="pay-big-amount">—</strong>
              <button type="button" id="pay-copy-amount" class="btn btn-ghost pay-copy-btn">পরিমাণ কপি করুন</button></div>
              <p class="pay-method-note">কম বা বেশি পাঠালে যাচাই মিলবে না — ঠিক এই পরিমাণটাই পাঠান।</p>
            </div>
          </div>
          <form id="pay-trx-form" class="pay-form" novalidate>
            <label>আপনার মোবাইল নম্বর <span class="pay-label-note">(যে নম্বর থেকে টাকা পাঠিয়েছেন)</span>
              <input id="renew-sender" type="tel" inputmode="numeric" required autocomplete="tel" dir="ltr" placeholder="01XXXXXXXXX"></label>
            <label>ট্রানজেকশন আইডি (TrxID)
              <input id="renew-trx" required autocomplete="off" autocapitalize="characters" dir="ltr" placeholder="যেমন: 9HX7K2LMNP"></label>
            <button type="submit" id="renew-trx-btn" class="btn btn-primary btn-block pay-submit-btn">পেমেন্ট জমা দিন</button>
            <p id="renew-trx-msg" class="lead-msg" role="status"></p>
          </form>
          <div id="renew-status" class="pay-status" hidden role="status">
            <div id="pay-status-icon" class="pay-status-icon" hidden></div>
            <h3 id="pay-status-title"></h3>
            <p id="pay-status-text"></p>
            <div id="pay-support" class="pay-support" hidden>
              <p class="pay-support-title">পেমেন্টে সমস্যা বা দেরি হলে যোগাযোগ করুন</p>
              <p><a href="https://wa.me/8801606446847" target="_blank" rel="noopener">WhatsApp-এ মেসেজ করুন: <span dir="ltr">01606446847</span></a></p>
              <p><a href="mailto:pathangon26@gmail.com">ইমেইল করুন: <span dir="ltr">pathangon26@gmail.com</span></a></p>
            </div>
            <button type="button" id="renew-recheck" class="btn btn-teal" hidden>আবার চেক করুন</button>
          </div>
          <p class="pay-modal-safe">নম্বর, TrxID ও পরিমাণ — তিনটাই মিললেই পেমেন্ট যাচাই হবে।</p>
        </div>
      </div>
      </div>
      <section class="card" id="website-box">
        <h2>ওয়েবসাইট</h2>
        <p class="muted">ওয়েবসাইট চালু বা বন্ধ রাখুন, আর পছন্দের টেমপ্লেট
          বেছে নিন। পেমেন্টের আগেও এখানে বেছে রাখা যাবে। মনে রাখবেন —
          পণ্য হিসেবে <strong>শুধু অ্যাপ</strong> বেছে পেমেন্ট করলে
          ওয়েবসাইট বন্ধ হয়ে যাবে; পরে এখান থেকে আবার চালু করা যাবে।</p>
        <div id="website-msg"></div>
        <h3>ওয়েবসাইট চালু / বন্ধ</h3>
        <div class="seg sub-seg" role="group" aria-label="ওয়েবসাইট চালু বা বন্ধ">
          <button type="button" data-website-enabled="1">ওয়েবসাইট চালু</button>
          <button type="button" data-website-enabled="0">ওয়েবসাইট বন্ধ</button>
        </div>
        <h3>টেমপ্লেট বেছে নিন</h3>
        <div class="renew-options">${tplBtns}</div>
        ${websiteUrl ? `<p>আপনার ওয়েবসাইটের ঠিকানা:
          <a href="${esc(safeUrl(websiteUrl))}" target="_blank" rel="noopener"
            dir="ltr">${esc(websiteUrl.replace(/^https?:\/\//, ""))}</a>
          <span class="muted" id="website-link-note"></span></p>` : ""}
        <div class="btn-row">
          <button class="btn" type="button" id="website-save">ওয়েবসাইটের পছন্দ সেভ করুন</button>
        </div>
      </section>`);
    const retry = document.getElementById("sub-retry");
    if (retry) retry.onclick = () => pageAdminSubscription();

    // ----- পেমেন্ট ফ্লোর অবস্থা (homepage payment.js-এর মতোই) -----
    const selected = { package: (payPendingSub && suggestedPkg) || "medium",
      billing: "yearly", product: "both", coupon:"", couponOk:false, couponAmount:null };
    let order = null, trxSubmitted = false;
    let pollTimer = null, pollCount = 0;
    let payMethod = "bkash";
    const $ = (id) => document.getElementById(id);
    const expectedAmount = () => (selected.couponOk && selected.couponAmount!=null) ? selected.couponAmount : SUB_PACKAGES[selected.package][selected.billing];
    const PROD_LABEL = { website: "শুধু ওয়েবসাইট", app: "শুধু অ্যাপ",
      both: "ওয়েবসাইট ও অ্যাপ দুটোই" };
    function renderSelection() {
      document.querySelectorAll("[data-sub-package]").forEach((b) => {
        const on = b.dataset.subPackage === selected.package;
        b.classList.toggle("on", on); b.setAttribute("aria-pressed", String(on));
      });
      document.querySelectorAll("[data-sub-product]").forEach((b) => {
        const on = b.dataset.subProduct === selected.product;
        b.classList.toggle("on", on); b.setAttribute("aria-pressed", String(on));
      });
      document.querySelectorAll("[data-sub-billing]").forEach((b) => {
        const on = b.dataset.subBilling === selected.billing;
        b.classList.toggle("on", on); b.setAttribute("aria-pressed", String(on));
      });
      const p = SUB_PACKAGES[selected.package];
      $("sum-package").textContent = p.name + " প্যাকেজ (" + p.limit + ")";
      $("sum-billing").textContent = selected.billing === "yearly" ? "১ বছর (১০% ছাড়)" : selected.billing === "half_yearly" ? "৬ মাস (৫% ছাড়)" : "১ মাস";
      $("sum-product").textContent = PROD_LABEL[selected.product];
      $("sum-amount").textContent = taka(expectedAmount());
      const pNote = $("renew-product-note");
      if (pNote) pNote.innerHTML = selected.product === "app"
        ? alertBox("info", "শুধু অ্যাপ নিলে পেমেন্টের পর ওয়েবসাইট বন্ধ " +
            "থাকবে। পরে নিচের ওয়েবসাইট অংশ থেকে চালু করা যাবে।")
        : selected.product === "website"
        ? alertBox("info", "শুধু ওয়েবসাইট নিলে ওয়েবসাইট চালু থাকবে।")
        : "";
    }
    document.querySelectorAll("[data-sub-package]").forEach((b) => b.onclick = () => {
      if (order) return; selected.package = b.dataset.subPackage; renderSelection();
    });
    document.querySelectorAll("[data-sub-product]").forEach((b) => b.onclick = () => {
      if (order) return; selected.product = b.dataset.subProduct; renderSelection();
    });
    document.querySelectorAll("[data-sub-billing]").forEach((b) => b.onclick = () => {
      if (order) return; selected.billing = b.dataset.subBilling; renderSelection();
    });
    const couponBtn = $("sub-coupon-apply");
    if (couponBtn) couponBtn.onclick = async () => { const code = $("sub-coupon").value.trim().toUpperCase(); if (!code) return;
      try { const d = await API.rpc("payment_coupon_check", { p_code: code, p_package: selected.package, p_billing: selected.billing });
        selected.coupon = code; selected.couponOk = !!(d && d.ok); selected.couponAmount = (d && d.ok) ? d.amount : null; $("sub-coupon-msg").textContent = (d && d.message_bn) || ""; }
      catch (e) { selected.couponOk = false; $("sub-coupon-msg").textContent = e.message; } renderSelection(); };
    function lockSelection(lock) {
      document.querySelectorAll("[data-sub-package],[data-sub-product],[data-sub-billing]")
        .forEach((b) => { b.disabled = lock; });
      $("renew-create").disabled = lock || !bk.ready;
      $("renew-lock-note").hidden = !lock;
    }
    function saveOrder() {
      try { sessionStorage.setItem("pa_admin_renew_order", JSON.stringify({
        order, selected, trxSubmitted, method: payMethod,
        public_code: instCode,
      })); } catch (_) {}
    }
    function copyText(text, btn) {
      const done = () => { const old = btn.textContent;
        btn.textContent = "কপি হয়েছে";
        setTimeout(() => { btn.textContent = old; }, 1800); };
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(done).catch(() => fallback());
      } else fallback();
      function fallback() {
        const ta = document.createElement("textarea");
        ta.value = text; document.body.appendChild(ta); ta.select();
        try { document.execCommand("copy"); done(); } catch (_) {}
        ta.remove();
      }
    }
    $("pay-copy-number").onclick = (e) => { if (bk.number) copyText(bk.number, e.currentTarget); };
    $("pay-copy-amount").onclick = (e) => { if (order) copyText(String(order.amount), e.currentTarget); };

    // মাধ্যম: বিকাশ/নগদ একই নম্বর; রকেট শীঘ্রই আসছে (homepage-এর মতো)
    const METHOD_NAME = { bkash: "বিকাশ", nagad: "নগদ", rocket: "রকেট" };
    function renderMethod() {
      document.querySelectorAll("[data-pay-method]").forEach((b) => {
        const on = b.dataset.payMethod === payMethod;
        b.classList.toggle("on", on);
        b.setAttribute("aria-pressed", String(on));
      });
      $("pay-method-label").textContent = "এই " + METHOD_NAME[payMethod] + " নম্বরে পাঠান";
      const note = $("pay-method-note");
      if (payMethod === "rocket") {
        $("pay-method-number").textContent = "শীঘ্রই আসছে";
        $("pay-copy-number").disabled = true;
        note.textContent = "রকেট মাধ্যমে পেমেন্ট শীঘ্রই আসছে। এখন অন্য মাধ্যম বেছে নিন।";
        note.hidden = false;
        $("renew-trx-btn").disabled = true;
      } else {
        $("pay-method-number").textContent = bk.number || "—";
        $("pay-copy-number").disabled = !bk.number;
        note.hidden = true;
        if (!$("renew-status").classList.contains("ok"))
          $("renew-trx-btn").disabled = false;
      }
    }
    document.querySelectorAll("[data-pay-method]").forEach((b) =>
      b.onclick = () => { payMethod = b.dataset.payMethod; renderMethod(); saveOrder(); });

    function openModal() {
      if (!order) return;
      renderMethod();
      $("pay-modal").hidden = false;
      document.body.classList.add("pay-modal-open");
    }
    function closeModal() {
      const m = $("pay-modal"); if (m) m.hidden = true;
      document.body.classList.remove("pay-modal-open");
    }
    $("pay-open-btn").onclick = openModal;
    $("pay-modal-close").onclick = closeModal;
    $("pay-modal-overlay").onclick = closeModal;
    function showOrderSteps(openNow) {
      $("pay-order-card").hidden = false;
      $("renew-order-code").textContent = order.order_code || "—";
      $("pay-order-code").textContent = order.order_code || "—";
      $("pay-amount").textContent = taka(order.amount);
      renderMethod();
      if (openNow) openModal();
    }

    // ধাপ ১: অর্ডার তৈরি (token-এই প্রতিষ্ঠান — ID/নাম/নম্বর নয়)
    $("renew-create").onclick = async (e) => {
      if (!bk.ready || order || !isInstitutionAdmin()) return;
      const btn = e.currentTarget, msg = $("renew-msg");
      btn.disabled = true; btn.textContent = "অর্ডার তৈরি হচ্ছে…"; msg.innerHTML = "";
      try {
        const r = await API.rpc("admin_payment_create_order", {
          p_token: store.admin.token,
          p_package: selected.package,
          p_billing: selected.billing,
          p_product: selected.product, p_coupon: selected.couponOk ? selected.coupon : null,
        });
        const oid = r && (r.order_id ?? r.id);
        if (oid === null || oid === undefined || oid === "")
          throw new Error("অর্ডার তৈরি হয়নি। আবার চেষ্টা করুন।");
        pollCount = 0;
        order = { order_id: oid, order_code: (r && r.order_code) || "",
          amount: (r && r.amount != null) ? Number(r.amount) : expectedAmount() };
        trxSubmitted = false;
        saveOrder(); lockSelection(true);
        btn.textContent = "অর্ডার তৈরি হয়েছে";
        showOrderSteps(true);
      } catch (err) {
        msg.innerHTML = alertBox("error", err.message);
        btn.disabled = false; btn.textContent = "অর্ডার তৈরি করুন";
      }
    };

    // অবস্থা (homepage payment.js-এর status ব্যবস্থা হুবহু)
    const PAY_OK = ["matched", "approved"];
    const PAY_BAD = ["amount_mismatch", "sender_mismatch", "rejected", "expired"];
    const FAIL_TITLES = {
      sender_mismatch: "পাঠানো নম্বর মেলেনি",
      amount_mismatch: "পরিমাণ মেলেনি",
      rejected: "অর্ডার বাতিল হয়েছে",
      expired: "অর্ডারের মেয়াদ শেষ",
    };
    const ICON_TICK = '<svg viewBox="0 0 24 24" width="34" height="34" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M20 6 9 17l-5-5"/></svg>';
    const ICON_CROSS = '<svg viewBox="0 0 24 24" width="30" height="30" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" aria-hidden="true"><path d="M18 6 6 18M6 6l12 12"/></svg>';
    function stopPoll() { if (pollTimer) { clearInterval(pollTimer); pollTimer = null; } }
    function startPoll() {
      stopPoll();
      if (pollCount >= 15) { pollTimedOut(); return; }
      pollTimer = setInterval(() => {
        pollCount++;
        if (pollCount > 15 || !order || !$("renew-status")) {
          stopPoll(); if (order && $("renew-status")) pollTimedOut(); return;
        }
        checkStatus(true);
      }, 20000);
    }
    window.addEventListener("hashchange", () => { stopPoll(); closeModal(); }, { once: true });
    function setStepDone() {
      ["pay-step-pay", "pay-step-confirm"].forEach((id) => {
        const el = $(id); if (!el) return;
        el.className = "pay-step done";
        el.querySelector(".pay-step-dot").innerHTML =
          '<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M20 6 9 17l-5-5"/></svg>';
      });
    }
    async function refreshCard() {
      try {
        const d = await fetchSubscriptionStatus(true);
        const slot = $("sub-card-slot");
        if (d && slot) slot.innerHTML = subscriptionCardHtml(d, true);
      } catch (_) {}
    }
    let paySuccessShown = false;
    function showPaySuccess(message, extra) {
      extra = extra || {};
      const until = extra.subscription_until ||
        extra.subscription_extended_until || "";
      const webOff = extra.website_enabled === false;
      const old = document.getElementById("pay-success-modal");
      if (old) old.remove();
      const back = document.createElement("div");
      back.className = "modal-back pay-success-back";
      back.id = "pay-success-modal";
      back.innerHTML = `<div class="modal pay-success" role="dialog"
          aria-modal="true" aria-label="পেমেন্ট সফল">
        <div class="pay-success-tick" aria-hidden="true">✓</div>
        <h2>পেমেন্ট সফল হয়েছে</h2>
        <p>${esc(message || "আপনার প্রতিষ্ঠান চালু হয়ে গেছে।")}</p>
        ${until ? `<p class="pay-success-until">সাবস্ক্রিপশনের মেয়াদ:
          <strong>${esc(bnDate(until))}</strong> পর্যন্ত</p>` : ""}
        ${webOff ? `<p class="muted">ওয়েবসাইট বন্ধ আছে — শুধু অ্যাপ চালু।
          ওয়েবসাইট চালু করতে সাবস্ক্রিপশন পেজের ওয়েবসাইট অংশ থেকে
          চালু করুন।</p>` : ""}
        <div class="btn-row pay-success-btns">
          <button class="btn" type="button" id="pay-success-home">প্যানেলে যান</button>
          <button class="btn plain" type="button" id="pay-success-stay">এখানেই থাকুন</button>
        </div></div>`;
      document.body.appendChild(back);
      back.querySelector("#pay-success-home").onclick = () => {
        back.remove(); closeModal();
        if ((location.hash || "") === "#/admin/home") pageAdminHome();
        else location.hash = "#/admin/home";
      };
      back.querySelector("#pay-success-stay").onclick = () => {
        back.remove(); closeModal();
        pageAdminSubscription();
      };
    }
    function pollTimedOut() {
      const box = $("renew-status");
      box.hidden = false;
      box.className = "pay-status wait";
      $("pay-status-icon").hidden = true;
      $("pay-status-title").textContent = "যাচাইয়ে সময় লাগছে";
      $("pay-status-text").textContent =
        "অনেকক্ষণ ধরে পেমেন্টের SMS-এর সঙ্গে মেলেনি, তাই নিজে থেকে চেক করা বন্ধ করা হয়েছে। " +
        "কিছুক্ষণ পরে নিচের বোতামে আবার চেক করুন, অথবা সাপোর্টে যোগাযোগ করুন। " +
        "টাকা পাঠিয়ে থাকলে অর্ডার নম্বর ও ট্রানজেকশন আইডি নিজের কাছে রাখুন।";
      $("renew-recheck").hidden = false;
      $("pay-support").hidden = false;
    }
    function showProcessing() {
      const box = $("renew-status");
      box.hidden = false;
      box.className = "pay-status wait processing";
      const icon = $("pay-status-icon");
      icon.hidden = false;
      icon.innerHTML = '<span class="pay-spinner" aria-hidden="true"></span>';
      $("pay-status-title").textContent = "পেমেন্ট যাচাই হচ্ছে";
      $("pay-status-text").textContent =
        "একটু অপেক্ষা করুন — নম্বর, TrxID ও পরিমাণ মিলিয়ে দেখা হচ্ছে।";
      $("renew-recheck").hidden = true;
      $("pay-support").hidden = true;
    }
    function showStatus(rawStatus, message, extra) {
      const s = String(rawStatus || "").toLowerCase();
      const box = $("renew-status");
      if (!box) return;
      box.hidden = false;
      $("renew-recheck").hidden = true;
      $("pay-support").hidden = true;
      const icon = $("pay-status-icon");
      if (PAY_OK.includes(s)) {
        stopPoll();
        syncActivationFromStatus(Object.assign({}, extra || {}, {
          activation_status: (extra && extra.activation_status) || "live",
          payment_pending: false,
        }));
        try { sessionStorage.removeItem("pa_admin_renew_order"); } catch (_) {}
        document.querySelectorAll(".pay-tabbar,.pay-pending-banner")
          .forEach((el) => el.remove());
        document.querySelectorAll(".pa-pay-pending,.pa-pay-locked")
          .forEach((el) => el.classList.remove(
            "pa-pay-pending", "pa-pay-locked"));
        box.className = "pay-status ok";
        icon.hidden = false; icon.innerHTML = ICON_TICK;
        setStepDone();
        $("pay-status-title").textContent = "পেমেন্ট সফল হয়েছে";
        $("pay-status-text").textContent = message ||
          "পেমেন্ট সফল হয়েছে। আপনার প্রতিষ্ঠান চালু হয়ে গেছে। অর্ডার কোডটি নিজের কাছে রেখে দিন।";
        $("renew-trx").disabled = true;
        $("renew-sender").disabled = true;
        $("renew-trx-btn").disabled = true;
        document.querySelectorAll("[data-pay-method]")
          .forEach((b) => { b.disabled = true; });
        refreshCard();
        if (!paySuccessShown) {
          paySuccessShown = true;
          showPaySuccess(message, extra);
        }
      } else if (PAY_BAD.includes(s)) {
        stopPoll();
        box.className = "pay-status err";
        icon.hidden = false; icon.innerHTML = ICON_CROSS;
        $("pay-status-title").textContent = FAIL_TITLES[s] || "পেমেন্ট মেলেনি";
        $("pay-status-text").textContent = message ||
          "দুঃখিত, পেমেন্ট মেলানো যায়নি। ঠিক করে আবার জমা দিন, অথবা সাপোর্টে যোগাযোগ করুন।";
        $("pay-support").hidden = false;
        if (s === "sender_mismatch" || s === "amount_mismatch") {
          $("renew-trx").disabled = false;
          $("renew-sender").disabled = false;
          $("renew-trx-btn").disabled = payMethod === "rocket";
          $("renew-trx-btn").textContent = "ঠিক করে আবার জমা দিন";
        }
      } else {
        box.className = "pay-status wait processing";
        icon.hidden = false;
        icon.innerHTML = '<span class="pay-spinner" aria-hidden="true"></span>';
        $("pay-status-title").textContent = "পেমেন্ট যাচাই হচ্ছে";
        $("pay-status-text").textContent = message ||
          "আপনার নম্বর ও ট্রানজেকশন আইডি পেয়েছি, কিন্তু পেমেন্টের SMS-এর সঙ্গে এখনো মেলেনি। কিছুক্ষণ অপেক্ষা করুন — সাধারণত অল্প সময়েই মিলে যায়। নম্বর বা TrxID ভুল থাকলে ঠিক করে আবার জমা দিতে পারবেন।";
        $("renew-recheck").hidden = false;
        $("pay-support").hidden = false;
        $("renew-trx-btn").disabled = payMethod === "rocket";
        $("renew-trx-btn").textContent = "আবার জমা দিন";
        startPoll();
      }
    }
    async function checkStatus(silent) {
      if (!order) return;
      const btn = $("renew-recheck");
      if (!silent && btn) { btn.disabled = true; btn.textContent = "চেক করা হচ্ছে…"; }
      try {
        const r = await API.rpc("payment_order_status", { p_order_id: order.order_id });
        showStatus(typeof r === "string" ? r : (r && r.status),
          r && (r.message_bn || r.message), r);
      } catch (_) {
        if (!silent) {
          const box = $("renew-status");
          if (box) {
            box.hidden = false;
            box.className = "pay-status wait";
            $("pay-status-icon").hidden = true;
            $("pay-status-title").textContent = "অবস্থা জানা যায়নি";
            $("pay-status-text").textContent =
              "এই মুহূর্তে অর্ডারের অবস্থা জানা যাচ্ছে না। কিছুক্ষণ পরে আবার চেক করুন। টাকা পাঠিয়ে থাকলে চিন্তা নেই — অর্ডার নম্বর ও ট্রানজেকশন আইডি নিজের কাছে রাখুন।";
            $("renew-recheck").hidden = false;
            $("pay-support").hidden = false;
          }
        }
      } finally {
        if (!silent && btn) { btn.disabled = false; btn.textContent = "আবার চেক করুন"; }
      }
    }
    $("renew-recheck").onclick = () => { pollCount = 0; checkStatus(false); };

    // ধাপ ৩: TrxID জমা (homepage-এর মতো মাধ্যমসহ)
    $("pay-trx-form").onsubmit = async (ev) => {
      ev.preventDefault();
      if (!order || payMethod === "rocket") return;
      let sender = $("renew-sender").value
        .replace(/[০-৯]/g, (d) => "০১২৩৪৫৬৭৮৯".indexOf(d))
        .replace(/[\s-]/g, "");
      if (sender.indexOf("+880") === 0) sender = "0" + sender.slice(4);
      else if (sender.indexOf("880") === 0 && sender.length === 13)
        sender = "0" + sender.slice(3);
      const trx = $("renew-trx").value.replace(/\s/g, "").toUpperCase();
      const msg = $("renew-trx-msg");
      if (!/^01[3-9][0-9]{8}$/.test(sender)) {
        msg.textContent = "যে নম্বর থেকে টাকা পাঠিয়েছেন সেই সঠিক মোবাইল নম্বর দিন — 01 দিয়ে শুরু, ১১ সংখ্যা।";
        msg.className = "lead-msg err";
        return;
      }
      if (!/^[A-Z0-9]{6,20}$/.test(trx)) {
        msg.textContent = "ট্রানজেকশন আইডি ঠিকমতো লিখুন — বিকাশের SMS-এ থাকা আইডিটি হুবহু বসান।";
        msg.className = "lead-msg err";
        return;
      }
      msg.textContent = ""; msg.className = "lead-msg";
      const btn = $("renew-trx-btn");
      pollCount = 0;
      btn.disabled = true; btn.textContent = "যাচাই হচ্ছে…";
      showProcessing();
      try {
        const r = await API.rpc("payment_submit_trx",
          { p_order_id: order.order_id, p_trx_id: trx,
            p_sender_number: sender, p_method: payMethod });
        trxSubmitted = true; saveOrder();
        btn.disabled = false; btn.textContent = "পেমেন্ট জমা দিন";
        const st = typeof r === "string" ? r : (r && r.status);
        if (st) showStatus(st, r && (r.message_bn || r.message), r);
        else checkStatus(true);
      } catch (err) {
        $("renew-status").hidden = true;
        msg.textContent = err.message;
        msg.className = "lead-msg err";
        btn.disabled = false; btn.textContent = "পেমেন্ট জমা দিন";
      }
    };

    $("renew-reset").onclick = () => {
      stopPoll(); order = null; trxSubmitted = false; pollCount = 0;
      paySuccessShown = false;
      document.querySelectorAll("[data-pay-method]")
        .forEach((b) => { b.disabled = false; });
      try { sessionStorage.removeItem("pa_admin_renew_order"); } catch (_) {}
      lockSelection(false);
      closeModal();
      $("pay-order-card").hidden = true;
      $("renew-status").hidden = true;
      $("renew-trx").value = ""; $("renew-trx").disabled = false;
      $("renew-sender").value = ""; $("renew-sender").disabled = false;
      $("renew-trx-btn").disabled = false;
      $("renew-trx-btn").textContent = "পেমেন্ট জমা দিন";
      $("renew-create").textContent = "অর্ডার তৈরি করুন";
      renderSelection();
      $("renew-box").scrollIntoView({ behavior: "smooth", block: "start" });
    };

    // ----- ওয়েবসাইট পছন্দ সেভ (admin_set_website) -----
    function renderWebsite() {
      document.querySelectorAll("[data-website-enabled]").forEach((b) => {
        const on = (b.dataset.websiteEnabled === "1") === websiteState.enabled;
        b.classList.toggle("on", on);
        b.setAttribute("aria-pressed", String(on));
      });
      document.querySelectorAll("[data-website-template]").forEach((b) => {
        const on = b.dataset.websiteTemplate === websiteState.template;
        b.classList.toggle("on", on);
        b.setAttribute("aria-pressed", String(on));
      });
      const note = $("website-link-note");
      if (note) note.textContent = websiteState.enabled
        ? "" : "(ওয়েবসাইট বন্ধ থাকলে এই ঠিকানায় বন্ধ বার্তা দেখাবে)";
    }
    document.querySelectorAll("[data-website-enabled]").forEach((b) =>
      b.onclick = () => {
        websiteState.enabled = b.dataset.websiteEnabled === "1";
        renderWebsite();
      });
    document.querySelectorAll("[data-website-template]").forEach((b) =>
      b.onclick = () => {
        websiteState.template = b.dataset.websiteTemplate;
        renderWebsite();
      });
    $("website-save").onclick = async (e) => {
      const btn = e.currentTarget, msg = $("website-msg");
      btn.disabled = true; btn.textContent = "সেভ হচ্ছে…"; msg.innerHTML = "";
      try {
        const r = await API.rpc("admin_set_website", {
          p_token: store.admin.token,
          p_enabled: websiteState.enabled,
          p_template: websiteState.template,
        });
        if (r && r.website_enabled !== undefined)
          websiteState.enabled = r.website_enabled === true;
        if (r && (r.site_template || r.template))
          websiteState.template = r.site_template || r.template;
        syncActivationFromStatus(r || {});
        renderWebsite();
        msg.innerHTML = alertBox("ok", (r && r.message_bn) ||
          "ওয়েবসাইটের পছন্দ সেভ হয়েছে।");
        refreshCard();
      } catch (err) {
        msg.innerHTML = alertBox("error", err.message);
      } finally {
        btn.disabled = false;
        btn.textContent = "ওয়েবসাইটের পছন্দ সেভ করুন";
      }
    };
    renderWebsite();
    renderSelection();
    renderMethod();
    // পেজ রিফ্রেশ হলেও একই প্রতিষ্ঠানের আগের অর্ডার ফিরিয়ে আনা
    try {
      const saved = JSON.parse(sessionStorage.getItem("pa_admin_renew_order") || "null");
      if (saved && saved.order && saved.order.order_id != null && bk.ready &&
          (!saved.public_code || !instCode || saved.public_code === instCode)) {
        if (SUB_PACKAGES[saved.selected.package]) selected.package = saved.selected.package;
        if (["monthly", "yearly"].includes(saved.selected.billing))
          selected.billing = saved.selected.billing;
        if (PROD_LABEL[saved.selected.product]) selected.product = saved.selected.product;
        if (METHOD_NAME[saved.method]) payMethod = saved.method;
        order = saved.order;
        trxSubmitted = !!saved.trxSubmitted;
        renderSelection(); lockSelection(true);
        $("renew-create").textContent = "অর্ডার তৈরি হয়েছে";
        showOrderSteps(false);
        if (trxSubmitted) { showStatus("submitted", ""); checkStatus(true); }
      }
    } catch (_) {}
  }
  // ---------- অ্যাডমিন: হোম (ড্যাশবোর্ড) ----------
  // ---------- শিক্ষক প্যানেলের হোম ----------
  async function pageTeacherHome() {
    adminShell("home", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const d = await API.rpc("teacher_home", { p_token: store.admin.token });
      const cls = d.classes || [];
      const presentToday = cls.reduce((n, c) => n + Number(c.present_today || 0), 0);
      const studentsToday = cls.reduce((n, c) => n + Number(c.students || 0), 0);
      const absentToday = cls.reduce((n, c) => n + Number(c.absent_today || 0), 0);
      adminShell("home", `
        <h2 class="pa-page-title">আজকের ক্লাস ও কাজ</h2>
        <p class="pa-page-sub">আসসালামু আলাইকুম, ${esc(d.display_name || "")}। আজ ${bnDate(d.today)}।</p>
        <div class="pa-stat-grid">
          ${paStat("classes", "c-green", cls.length ? esc(cls.map((c) => c.name).join(", ")) : "—",
            "আমার জামাত", cls.length ? bnNum(studentsToday) + " জন শিক্ষার্থী" : "এখনো জামাত দেওয়া হয়নি")}
          ${paStat("attendance", "c-orange", bnNum(presentToday) + "/" + bnNum(studentsToday),
            "আজ উপস্থিত", "অনুপস্থিত " + bnNum(absentToday) + " জন")}
          ${paStat("subjects", "c-blue", bnNum((d.my_subjects || []).length) + "টি",
            "আমার বিষয়", esc((d.my_subjects || []).map((x) => x.subject).join(", ") || "রুটিন থেকে আসবে"))}
          ${paStat("exams", "c-purple", bnNum(d.exams_unpublished),
            "ফলাফল প্রকাশ বাকি", "ছুটির আবেদন অপেক্ষমাণ " + bnNum(d.leave_pending) + "টি")}
        </div>
        <section class="card"><h2>আমার জামাত</h2>
          ${cls.length ? `<div class="stat-grid">
            ${cls.map((c) => `<div class="stat">
              <strong>${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</strong>
              <span>ছাত্র ${bnNum(c.students)} জন · আজ উপস্থিত ${bnNum(c.present_today)},
              অনুপস্থিত ${bnNum(c.absent_today)}${Number(c.marked_today) < Number(c.students)
                ? ` · হাজিরা বাকি ${bnNum(Number(c.students) - Number(c.marked_today))} জন` : ""}</span>
            </div>`).join("")}
          </div>` : `<p class="muted">এখনো কোনো ক্লাস/জামাত আপনার দায়িত্বে দেওয়া হয়নি।
            প্রতিষ্ঠান প্রধানকে বলুন শিক্ষক তালিকা থেকে আপনার ক্লাস বসিয়ে দিতে।</p>`}
          ${(d.my_subjects || []).length ? `<h3 style="margin:16px 0 6px">আমার বিষয় (রুটিন থেকে)</h3>
          <p class="muted">${d.my_subjects.map((x) =>
            `${esc(x.class_name)} — ${esc(x.subject)}`).join(" · ")}</p>` : ""}
        </section>
        <section class="card"><h2>পাসওয়ার্ড বদলান</h2>
          <div id="t-pin-msg"></div>
          <form id="t-pin-form"><div class="grid2">
            <div><label>আগের পাসওয়ার্ড</label>
              <input name="old_pin" type="password" inputmode="numeric" required autocomplete="current-password"></div>
            <div><label>নতুন পাসওয়ার্ড (কমপক্ষে ৪ সংখ্যা)</label>
              <input name="new_pin" type="password" inputmode="numeric" required autocomplete="new-password"></div>
          </div>
          <div class="btn-row"><button class="btn" type="submit">পাসওয়ার্ড বদলে দিন</button></div>
          </form></section>
        <section class="card"><h2>আমার লগইনে ইমেইল কোড (2FA)</h2>
          <div id="t2-panel"><p class="muted">লোড হচ্ছে…</p></div>
        </section>`);
      renderTwoFaPanel(document.getElementById("t2-panel"), "t2");
      document.getElementById("t-pin-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = ev.target.querySelector("button[type=submit]");
        btn.disabled = true; btn.textContent = "বদলানো হচ্ছে…";
        try {
          await API.rpc("admin_change_own_pin", {
            p_token: store.admin.token,
            p_old_pin: fd.get("old_pin"), p_new_pin: fd.get("new_pin") });
          ev.target.reset();
          document.getElementById("t-pin-msg").innerHTML =
            alertBox("ok", "পাসওয়ার্ড বদলে গেছে। পরের বার নতুন পাসওয়ার্ড দিয়ে লগইন করবেন।");
        } catch (e) {
          document.getElementById("t-pin-msg").innerHTML =
            alertBox("error", e.message);
        } finally { btn.disabled = false; btn.textContent = "পাসওয়ার্ড বদলে দিন"; }
      };
    } catch (e) { adminError(e); }
  }

  async function pageAdminHome() {
    if (!adminGuard()) return;
    if (store.admin.role === "teacher") { pageTeacherHome(); return; }
    adminShell("home", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const d = await API.rpc("admin_dashboard", { p_token: store.admin.token });
      const f = d.fees;
      const attPct = Number(d.total_students)
        ? Math.round(Number(d.today_present) * 100 / Number(d.total_students)) : 0;
      const feePct = f && Number(f.month_expected)
        ? Math.min(100, Math.round(Number(f.month_collected) * 100 / Number(f.month_expected))) : 0;
      adminShell("home", `
        <h2 class="pa-page-title">প্রতিষ্ঠানের আজকের চিত্র</h2>
        <div class="pa-stat-grid">
          ${paStat("students", "c-green", bnNum(d.total_students), "মোট শিক্ষার্থী",
            "শিক্ষক " + bnNum(d.total_teachers) + " জন")}
          ${paStat("attendance", "c-orange", bnNum(d.today_present), "আজ উপস্থিত",
            bnNum(attPct) + "% হাজিরা")}
          ${paStat("teachers", "c-blue", bnNum(d.total_teachers), "শিক্ষক",
            "অনুপস্থিত শিক্ষার্থী " + bnNum(d.today_absent) + " জন")}
          ${f ? paStat("fees", "c-purple", taka(f.month_collected), "মাসের আদায়",
            "বকেয়া " + taka(f.balance)) : paStat("attendance", "c-purple",
            bnNum(d.today_not_marked), "আজ হাজিরা বাকি", "")}
        </div>
        <section class="card pa-home-wide"><h2>আজকের হাজিরা ও আদায়</h2>
            <div class="pa-bar-row"><div class="pa-bar-head">
              <span>আজকের উপস্থিতি</span><strong class="c-green-t">${bnNum(attPct)}%</strong></div>
              <div class="pa-bar"><i class="c-green" style="width:${attPct}%"></i></div>
              <p class="muted">উপস্থিত ${bnNum(d.today_present)} · অনুপস্থিত ${bnNum(d.today_absent)} · হাজিরা বাকি ${bnNum(d.today_not_marked)}</p></div>
            ${f ? `<div class="pa-bar-row"><div class="pa-bar-head">
              <span>এই মাসের ফি আদায়</span><strong class="c-orange-t">${bnNum(feePct)}%</strong></div>
              <div class="pa-bar"><i class="c-orange" style="width:${feePct}%"></i></div>
              <p class="muted">আদায় ${taka(f.month_collected)} · মাসের মাসিক ফি মোট ${taka(f.month_expected)} · বাকি ${taka(f.month_remaining)}</p></div>` : ""}
            <div class="stat-grid" style="margin-top:14px">
              <div class="stat"><strong>${bnNum(d.today_absent)}</strong><span>আজ অনুপস্থিত</span></div>
              <div class="stat"><strong>${bnNum(d.today_not_marked)}</strong><span>আজ হাজিরা বাকি</span></div>
              ${d.pending_applications == null ? "" :
                `<div class="stat"><strong>${bnNum(d.pending_applications)}</strong><span>ভর্তি আবেদন অপেক্ষমাণ</span></div>`}
            </div>
            ${f ? `<h3 style="margin:18px 0 8px">ফি আদায়</h3>
            <div class="stat-grid">
              <div class="stat"><strong>${taka(f.total_due)}</strong><span>মোট নির্ধারিত</span></div>
              <div class="stat"><strong>${taka(f.today_collected)}</strong><span>আজ আদায়</span></div>
              <div class="stat"><strong>${taka(f.month_collected)}</strong><span>এই মাসে আদায়</span></div>
              <div class="stat"><strong>${taka(f.month_expected)}</strong><span>মাসের মাসিক ফি মোট</span></div>
              <div class="stat"><strong>${taka(f.month_remaining)}</strong><span>এই মাসে বাকি</span></div>
              <div class="stat"><strong>${taka(f.balance)}</strong><span>মোট বকেয়া</span></div>
              ${advanceStat(f.advance, "মোট অগ্রিম জমা")}
            </div>` : ""}
          </section>
          <section class="card"><h2>আমার লগইনে ইমেইল কোড (2FA)</h2>
            <div id="a2-panel"><p class="muted">লোড হচ্ছে…</p></div>
          </section>
        `);
      renderTwoFaPanel(document.getElementById("a2-panel"), "a2");
    } catch (e) { adminError(e); }
  }

  // step65: ছাত্র তালিকা cache + pagination। প্রথম অংশ cache থেকে
  // সঙ্গে সঙ্গে, নতুন তথ্য পেছনে; নিচে scroll করলে পরের অংশ আসে।
  // photo তালিকায় আসে না; সম্পাদনা/ID-তে একজন করে detail আসে।
  function studentsCacheKey() {
    return "pa-students-cache-" + (API.slug || "") + "-" +
      ((store.admin && store.admin.role) || "");
  }
  function clearStudentsCache() {
    try { sessionStorage.removeItem(studentsCacheKey()); } catch (_) {}
  }
  async function pageAdminStudents() {
    if (!adminGuard()) return;
    const PAGE = 50;
    let classes = [], current = [], total = 0, search = "",
      loading = false, seq = 0, observer = null;
    const canFee = moduleOn("fees")
      && (["muhtamim", "accountant"].includes(store.admin.role)
        || hasDuty("fees"));
    const canCall = canGuardianCall();
    // step67: শিক্ষক (students দায়িত্ব ছাড়া) শুধু তালিকা দেখবেন+call;
    // যোগ/সম্পাদনা মুহতামিম/হিসাবরক্ষক/দায়িত্বপ্রাপ্তের।
    const canEditStudents = ["muhtamim", "accountant"].includes(store.admin.role)
      || hasDuty("students");
    adminShell("students", `<section class="card">
        <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:10px">
          <h2 style="margin:0" id="stu-title">ছাত্র</h2>
          ${canEditStudents ? `<button class="btn" id="add-student">+ নতুন ছাত্র</button>` : ""}
        </div>
        <label>খুঁজুন (নাম / আইডি / মোবাইল)</label>
        <input id="stu-search" placeholder="লিখুন…">
        <div class="table-scroll" style="margin-top:12px"><table class="list">
          <thead><tr><th>ছবি</th><th>নাম</th><th>জামাত</th><th>অভিভাবকের মোবাইল</th><th>পিন</th><th></th></tr></thead>
          <tbody id="stu-body"><tr><td colspan="6" class="muted">লোড হচ্ছে…</td></tr></tbody></table></div>
        <div id="stu-more" style="text-align:center;margin-top:12px"></div>
        <div id="stu-msg"></div></section>`);
    const body = document.getElementById("stu-body");
    const moreBox = document.getElementById("stu-more");
    const msg = document.getElementById("stu-msg");
    const rowHtml = (st) => `<tr>
          <td>${st.photo_data ? `<img class="avatar" src="${esc(safeImgUrl(st.photo_data))}" alt="">` : `<div class="avatar"></div>`}</td>
          <td><span class="name-font">${esc(st.name)}</span><br><span class="muted">আইডি: ${esc(st.student_code)}${st.roll_no ? " · রোল: " + esc(st.roll_no) : ""}</span></td>
          <td>${esc(st.class_name || "—")}</td><td>${esc(st.guardian_mobile)}</td>
          <td>${st.has_pin ? `<span class="badge">আছে</span>` : `<span class="badge warn">নেই</span>`}</td>
          <td style="white-space:nowrap">${canCall ? `<button class="btn plain small pa-call-row-btn" data-call="${st.id}" aria-label="${esc(st.name)}-এর অভিভাবককে কল করুন" title="অভিভাবককে কল করুন">${paPhoneIcon()}কল</button>` : ""}
          <button class="btn plain small" data-idcard="${st.id}">আইডি</button>
          ${canFee ? `<button class="btn plain small" data-fee="${st.id}">ফি ও রসিদ</button>` : ""}
          ${canEditStudents ? `<button class="btn plain small" data-edit="${st.id}">সম্পাদনা</button>` : ""}</td></tr>`;
    const detail = async (st) => {
      try {
        const r = await API.rpc("admin_student_detail",
          { p_token: store.admin.token, p: { student_id: st.id } });
        return (r && r.student) || st;
      } catch (_) { return st; }
    };
    const render = () => {
      document.getElementById("stu-title").textContent =
        "ছাত্র (" + bnNum(total) + ")";
      if (!current.length) {
        body.innerHTML = `<tr><td colspan="6" class="muted">কোনো ছাত্র নেই।</td></tr>`;
      } else {
        const groups = new Map();
        for (const st of current) {
          const key = st.class_name || "জামাত বসানো হয়নি";
          if (!groups.has(key)) groups.set(key, []);
          groups.get(key).push(st);
        }
        body.innerHTML = [...groups.entries()].map(([name, rows]) =>
          `<tr class="group-row"><td colspan="6"><strong>${esc(name)}</strong>
             <span class="muted">(${bnNum(rows.length)} জন)</span></td></tr>`
          + rows.map(rowHtml).join("")).join("");
        lazyImgs(body);
        body.querySelectorAll("[data-edit]").forEach((b) => b.onclick =
          async () => studentModal(
            await detail(current.find((x) => x.id === b.dataset.edit)),
            classes));
        body.querySelectorAll("[data-idcard]").forEach((b) => b.onclick =
          async () => idCardModal(
            await detail(current.find((x) => x.id === b.dataset.idcard))));
        body.querySelectorAll("[data-fee]").forEach((b) => b.onclick = () =>
          studentFeeModal(current.find((x) => x.id === b.dataset.fee)));
        body.querySelectorAll("[data-call]").forEach((b) => b.onclick = () =>
          openGuardianCallMenu(current.find((x) => x.id === b.dataset.call)));
      }
      const hasMore = current.length < total;
      moreBox.innerHTML = hasMore
        ? `<button class="btn plain" id="stu-load-more" ${loading ? "disabled" : ""}>${loading ? "লোড হচ্ছে…" : "আরো দেখুন (" + bnNum(total - current.length) + " জন বাকি)"}</button><div id="stu-sentinel"></div>`
        : "";
      const btn = document.getElementById("stu-load-more");
      if (btn) btn.onclick = () => loadPage(false);
      if (observer) observer.disconnect();
      const sentinel = document.getElementById("stu-sentinel");
      if (sentinel && "IntersectionObserver" in window) {
        observer = new IntersectionObserver((es) => {
          if (es.some((e) => e.isIntersecting)) loadPage(false);
        }, { rootMargin: "300px" });
        observer.observe(sentinel);
      }
    };
    async function loadPage(reset) {
      if (loading) return;
      loading = true;
      const mySeq = reset ? ++seq : seq;
      if (!reset) render();
      try {
        let rows, tot;
        try {
          const r = await API.rpc("admin_students_page",
            { p_token: store.admin.token, p: {
              search, limit: PAGE,
              offset: reset ? 0 : current.length,
              include_photo: false } });
          rows = (r && r.students) || [];
          tot = (r && r.total != null) ? r.total : rows.length;
        } catch (e) {
          // step65 SQL না চললে পুরনো RPC-তে ফিরে যাওয়া (নিরাপদ)
          if (!/admin_students_page|function|schema cache/i.test(e.message || ""))
            throw e;
          const all = await API.rpc("admin_list_students",
            { p_token: store.admin.token, p_search: search });
          tot = all.length;
          rows = all.slice(reset ? 0 : current.length,
            (reset ? 0 : current.length) + PAGE);
        }
        if (mySeq !== seq) return;
        total = tot;
        current = reset ? rows : current.concat(rows);
        if (reset && !search) {
          try {
            sessionStorage.setItem(studentsCacheKey(), JSON.stringify(
              { at: Date.now(), total, students: current }));
          } catch (_) {}
        }
        msg.innerHTML = "";
      } catch (e) {
        if (mySeq === seq && !current.length) { adminError(e); return; }
        if (mySeq === seq) msg.innerHTML = alertBox("error", e.message);
      } finally {
        loading = false;
        if (mySeq === seq && document.getElementById("stu-body")) render();
      }
    }
    // cache থাকলে সঙ্গে সঙ্গে দেখানো, তারপর পেছনে নতুন তথ্য
    try {
      const c = JSON.parse(sessionStorage.getItem(studentsCacheKey()) || "null");
      if (c && Date.now() - c.at < 600000 && c.students) {
        current = c.students; total = c.total || current.length;
        render();
      }
    } catch (_) {}
    const addBtn = document.getElementById("add-student");
    if (addBtn) addBtn.onclick = () => studentModal(null, classes);
    try {
      if (sessionStorage.getItem("pa-add-student") === "1") {
        sessionStorage.removeItem("pa-add-student");
        studentModal(null, classes);
      }
    } catch (_) {}
    let t;
    document.getElementById("stu-search").oninput = (e) => {
      clearTimeout(t);
      t = setTimeout(() => {
        search = e.target.value.trim();
        current = []; total = 0;
        loadPage(true);
      }, 350);
    };
    try {
      classes = await API.rpc("admin_list_classes",
        { p_token: store.admin.token });
    } catch (_) { classes = []; }
    loadPage(true);
  }

  function studentModal(st, classes) {
    const isNew = !st; st = st || {};
    const back = document.createElement("div");
    back.className = "modal-back";
    back.innerHTML = `<div class="modal"><h2>${isNew ? "নতুন ছাত্র" : "ছাত্র সম্পাদনা"}</h2>
      <div id="sm-msg"></div><form id="sm-form">
      <div style="display:flex;gap:14px;align-items:flex-start">
        <img class="photo-preview" id="sm-photo-img" src="${esc(safeImgUrl(st.photo_data || ""))}" alt="">
        <div style="flex:1"><label>ছবি (নিজে থেকে ছোট হয়ে যাবে)</label>
        <input type="file" id="sm-photo" accept="image/*"></div>
      </div>
      <div class="grid2">
        <div><label>ছাত্রের নাম *</label><input name="name" required value="${esc(st.name || "")}"></div>
        <div><label>আইডি নম্বর (খালি রাখলে নিজে হবে)</label><input name="student_code" value="${esc(st.student_code || "")}"></div>
        <div><label>পিতার নাম</label><input name="father_name" value="${esc(st.father_name || "")}"></div>
        <div><label>মাতার নাম</label><input name="mother_name" value="${esc(st.mother_name || "")}"></div>
        <div><label>জামাত / ক্লাস</label><select name="class_id"><option value="">— বেছে নিন —</option>
          ${classes.map((c) => `<option value="${c.id}" ${c.id === st.class_id ? "selected" : ""}>${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</option>`).join("")}</select></div>
        <div><label>রোল</label><input name="roll_no" value="${esc(st.roll_no || "")}"></div>
        <div><label>জন্ম তারিখ</label><input name="date_of_birth" type="date" value="${esc(st.date_of_birth || "")}"></div>
        <div><label>রক্তের গ্রুপ</label><select name="blood_group"><option value="">—</option>
          ${["A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"].map((b) => `<option ${b === st.blood_group ? "selected" : ""}>${b}</option>`).join("")}</select></div>
        <div><label>অভিভাবকের নাম</label><input name="guardian_name" value="${esc(st.guardian_name || "")}"></div>
        <div><label>অভিভাবকের মোবাইল *</label><input name="guardian_mobile" required inputmode="tel" value="${esc(st.guardian_mobile || "")}"></div>
        <div><label>অভিভাবকের পিন ${isNew ? "*" : "(বদলাতে চাইলে লিখুন)"}</label>
          <input name="guardian_pin" inputmode="numeric" ${isNew ? "required" : ""}
                 placeholder="${st.has_pin ? "পিন বসানো আছে" : "আপনি বসিয়ে দিন"}">
          <p class="muted" style="margin:4px 0 0">মোবাইল নম্বরটাই অভিভাবকের
            username; এই পিন দিয়েই তিনি লগইন করবেন।</p></div>
        <div><label>কার্ডের মেয়াদ</label><input name="card_expiry" type="date" value="${esc(st.card_expiry || "")}"></div>
        <div><label>ভর্তি ফি (টাকা)</label><input name="admission_fee" type="number" min="0" step="any" inputmode="decimal" value="${esc(st.admission_fee ?? "")}" placeholder="যেমন: 1000"></div>
        <div><label>মাসিক ফি (টাকা)</label><input name="monthly_fee" type="number" min="0" step="any" inputmode="decimal" value="${esc(st.monthly_fee ?? "")}" placeholder="যেমন: 500"></div>
      </div>
      <p class="muted" style="margin:4px 0 0">ভর্তি ফি ও মাসিক ফি ছাত্রের মোট
        নির্ধারিত ফিতে যোগ হবে; বকেয়া ও আদায়ের হিসাব সেখান থেকেই আসবে।</p>
      <label>ঠিকানা</label><textarea name="address" rows="2">${esc(st.address || "")}</textarea>
      ${`<div class="sub-box"><h3>ID কার্ড প্রিভিউ</h3>
        <label>টেমপ্লেট</label>
        <select id="sm-idc-template" style="max-width:280px">
          ${window.IDCard.templates.map(([k, t]) =>
            `<option value="${k}" ${k === (settings().id_card_template || "green-wave") ? "selected" : ""}>${t}</option>`).join("")}
        </select>
        <div class="idc-preview-wrap" id="sm-idc-preview" style="margin-top:12px"></div>
        <p class="muted">তথ্য বদলালে কার্ডও বদলে যাবে। ছাপাতে ছাত্র তালিকা থেকে "ID কার্ড" বাটন ব্যবহার করুন।</p>
      </div>`}
      <div class="btn-row"><button class="btn" type="submit">সংরক্ষণ করুন</button>
      ${!isNew && canGuardianCall()
        ? `<button class="btn plain pa-call-row-btn" type="button" id="sm-call">${paPhoneIcon()}অভিভাবককে কল করুন</button>` : ""}
      <button class="btn plain" type="button" id="sm-cancel">বাতিল</button>
      ${!isNew && store.admin.role === "muhtamim"
        ? `<button class="btn danger" type="button" id="sm-delete" style="margin-left:auto">মুছুন</button>` : ""}</div>
      </form></div>`;
    document.body.appendChild(back);
    let photoData = st.photo_data || "";
    back.querySelector("#sm-photo").onchange = async (e) => {
      if (!e.target.files[0]) return;
      try {
        photoData = await compressPhoto(e.target.files[0]);
        back.querySelector("#sm-photo-img").src = photoData;
      } catch (err) { back.querySelector("#sm-msg").innerHTML = alertBox("error", err.message); }
    };
    back.querySelector("#sm-cancel").onclick = () => back.remove();
    const smCallBtn = back.querySelector("#sm-call");
    if (smCallBtn) smCallBtn.onclick = () => {
      // ফর্মে নম্বর বদলে থাকলে অফলাইন কলে সেটাই যাবে।
      const fd = new FormData(back.querySelector("#sm-form"));
      openGuardianCallMenu(Object.assign({}, st, {
        name: fd.get("name") || st.name,
        guardian_name: fd.get("guardian_name") || st.guardian_name,
        guardian_mobile: fd.get("guardian_mobile") || st.guardian_mobile,
      }));
    };
    const delBtn = back.querySelector("#sm-delete");
    if (delBtn) delBtn.onclick = async () => {
      if (!confirm(`"${st.name}"-কে মুছে ফেলবেন? এটা ফেরত আনা যাবে না।`)) return;
      delBtn.disabled = true; delBtn.textContent = "মোছা হচ্ছে…";
      try {
        await API.rpc("admin_delete_student",
          { p_token: store.admin.token, p_id: st.id });
        back.remove(); clearStudentsCache(); pageAdminStudents();
      } catch (e) {
        back.querySelector("#sm-msg").innerHTML = alertBox("error", e.message);
        delBtn.disabled = false; delBtn.textContent = "মুছুন";
      }
    };
    {
      const formEl = back.querySelector("#sm-form");
      const renderCard = () => {
        const fd = new FormData(formEl);
        back.querySelector("#sm-idc-preview").innerHTML = window.IDCard.render({
          name: fd.get("name"), father_name: fd.get("father_name"),
          student_code: fd.get("student_code") || st.student_code || "—",
          blood_group: fd.get("blood_group"),
          guardian_mobile: fd.get("guardian_mobile"),
          photo_data: photoData, card_expiry: fd.get("card_expiry"),
        }, settings(), back.querySelector("#sm-idc-template").value);
      };
      formEl.addEventListener("input", renderCard);
      back.querySelector("#sm-idc-template").onchange = renderCard;
      back.querySelector("#sm-photo").addEventListener("change", () =>
        setTimeout(renderCard, 300));
      renderCard();
    }
    back.querySelector("#sm-form").onsubmit = async (ev) => {
      ev.preventDefault();
      const btn = ev.target.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
      const fd = new FormData(ev.target);
      try {
        await API.rpc("admin_save_student", { p_token: store.admin.token, p: {
          id: st.id || null, name: fd.get("name"), student_code: fd.get("student_code"),
          father_name: fd.get("father_name"), mother_name: fd.get("mother_name"),
          class_id: fd.get("class_id") || null, roll_no: fd.get("roll_no"),
          date_of_birth: fd.get("date_of_birth") || null, blood_group: fd.get("blood_group"),
          guardian_name: fd.get("guardian_name"), guardian_mobile: fd.get("guardian_mobile"),
          guardian_pin: fd.get("guardian_pin") || "", address: fd.get("address"),
          admission_fee: fd.get("admission_fee") || 0,
          monthly_fee: fd.get("monthly_fee") || 0,
          photo_data: photoData || null, card_expiry: fd.get("card_expiry") || null,
        }});
        back.remove(); clearStudentsCache(); pageAdminStudents();
      } catch (e) {
        back.querySelector("#sm-msg").innerHTML = alertBox("error", e.message);
        btn.disabled = false; btn.textContent = "সংরক্ষণ করুন";
      }
    };
  }

  async function pageAdminApplications() {
    if (!adminGuard()) return;
    adminShell("applications", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const apps = await API.rpc("admin_list_applications", { p_token: store.admin.token, p_status: "pending" });
      adminShell("applications", `<section class="card"><h2>ভর্তি আবেদন (অপেক্ষমাণ: ${apps.length})</h2>
        <div id="app-msg"></div>
        ${apps.length ? apps.map((a) => `<div style="display:flex;gap:14px;padding:12px 0;border-bottom:1px dashed var(--line);flex-wrap:wrap">
          ${a.photo_data ? `<img class="avatar" src="${esc(safeImgUrl(a.photo_data))}" alt="">` : `<div class="avatar"></div>`}
          <div style="flex:1;min-width:220px">
            <div class="name-font" style="font-size:1.1rem">${esc(a.student_name)}</div>
            <div class="muted">পিতা: ${esc(a.father_name || "—")} · জামাত: ${esc(a.class_label || a.class_name || "—")}<br>
            অভিভাবক: ${esc(a.guardian_name || "—")} · ${esc(a.guardian_mobile)} · ${bnDate(a.created_at)}</div>
          </div>
          <div class="btn-row" style="margin:0">
            <button class="btn plain small" data-app-idcard="${a.id}">আইডি</button>
            <button class="btn small" data-approve="${a.id}">অনুমোদন করুন</button>
            <button class="btn danger small" data-reject="${a.id}">বাতিল করুন</button>
          </div></div>`).join("") : `<p class="muted">অপেক্ষমাণ কোনো আবেদন নেই।</p>`}
        </section>`);
      const decide = async (id, approve) => {
        let pin = null, admFee = 0, monFee = 0;
        if (approve) {
          pin = prompt("অভিভাবকের পিন বসিয়ে দিন (কমপক্ষে ৪ সংখ্যা)।\n" +
            "মোবাইল নম্বরটাই অভিভাবকের username, এই পিন দিয়ে তিনি লগইন করবেন।\n" +
            "একই মোবাইলের আরেক সন্তান থাকলে খালি রাখলেও আগের পিনই চলবে।");
          if (pin === null) return;
          pin = pin.trim() || null;
          const adm = prompt("ভর্তি ফি কত টাকা? (না থাকলে খালি রাখুন)", "");
          if (adm === null) return;
          admFee = Number(adm.trim()) || 0;
          const mon = prompt("মাসিক ফি কত টাকা? (না থাকলে খালি রাখুন)", "");
          if (mon === null) return;
          monFee = Number(mon.trim()) || 0;
          if (admFee < 0 || monFee < 0) {
            document.getElementById("app-msg").innerHTML =
              alertBox("error", "ভর্তি ফি ও মাসিক ফি ঋণাত্মক হতে পারে না।");
            return;
          }
        }
        try {
          const r = await API.rpc("admin_decide_application",
            { p_token: store.admin.token, p_id: id, p_approve: approve,
              p_guardian_pin: pin,
              p_admission_fee: admFee, p_monthly_fee: monFee });
          if (approve) alert(`অনুমোদন হয়েছে। ছাত্রের আইডি নম্বর: ${r.student_code}\nঅভিভাবক মোবাইল নম্বর ও পিন দিয়ে লগইন করতে পারবেন।`);
          pageAdminApplications();
        } catch (e) { document.getElementById("app-msg").innerHTML = alertBox("error", e.message); }
      };
      document.querySelectorAll("[data-approve]").forEach((b) => b.onclick = () => decide(b.dataset.approve, true));
      document.querySelectorAll("[data-app-idcard]").forEach((b) => b.onclick = () => {
        const a = apps.find((x) => x.id === b.dataset.appIdcard);
        idCardModal({ name: a.student_name, father_name: a.father_name,
          student_code: "—", blood_group: a.blood_group,
          guardian_mobile: a.guardian_mobile, photo_data: a.photo_data });
      });
      document.querySelectorAll("[data-reject]").forEach((b) => b.onclick = () => {
        if (confirm("আবেদনটা বাতিল করবেন?")) decide(b.dataset.reject, false);
      });
    } catch (e) { adminError(e); }
  }

  async function pageAdminClasses() {
    if (!adminGuard()) return;
    adminShell("classes", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const classes = await API.rpc("admin_list_classes", { p_token: store.admin.token });
      adminShell("classes", `<section class="card"><h2>জামাত / ক্লাস</h2>
        <p class="muted">নিজের মতো করে জামাত বানান — যেভাবে বানাবেন, সেই ক্রমেই থাকবে।</p>
        <div id="cls-msg"></div>
        ${classes.map((c) => `<div class="switch-row"><span class="name-font">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</span>
          <span><button class="btn plain small" data-edit="${c.id}">সম্পাদনা</button>
          <button class="btn danger small" data-del="${c.id}">মুছুন</button></span></div>`).join("") || `<p class="muted">এখনো কোনো জামাত বানানো হয়নি।</p>`}
        <form id="cls-form"><div class="grid2">
          <div><label>নতুন জামাতের নাম</label><input name="name" required placeholder="যেমন: হিফজ বিভাগ"></div>
          <div><label>শাখা (থাকলে)</label><input name="section" placeholder="যেমন: ক"></div>
        </div><div class="btn-row"><button class="btn" type="submit">যোগ করুন</button></div></form>
        </section>`);
      const msg = document.getElementById("cls-msg");
      document.getElementById("cls-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        try {
          await API.rpc("admin_save_class", { p_token: store.admin.token,
            p: { name: fd.get("name"), section: fd.get("section") } });
          pageAdminClasses();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      };
      document.querySelectorAll("[data-edit]").forEach((b) => b.onclick = async () => {
        const c = classes.find((x) => x.id === b.dataset.edit);
        const name = prompt("জামাতের নাম:", c.name); if (name === null) return;
        const section = prompt("শাখা (খালি রাখা যাবে):", c.section || ""); if (section === null) return;
        try {
          await API.rpc("admin_save_class", { p_token: store.admin.token, p: { id: c.id, name, section } });
          pageAdminClasses();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      });
      document.querySelectorAll("[data-del]").forEach((b) => b.onclick = async () => {
        if (!confirm("জামাতটা মুছে ফেলবেন? ওই জামাতের ছাত্রদের জামাত খালি হয়ে যাবে।")) return;
        try {
          await API.rpc("admin_delete_class", { p_token: store.admin.token, p_id: b.dataset.del });
          pageAdminClasses();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      });
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: হাজিরা ----------
  // ---------- QR হাজিরা (step40) ----------
  function qrSvg(text, size) {
    if (typeof qrcode !== "function") return "";
    const qr = qrcode(0, "M");
    qr.addData(text);
    qr.make();
    return qr.createSvgTag({ cellSize: 6, margin: 12, scalable: true });
  }
  function initQrAttendance(refreshDay, refreshMonth) {
    const msg = document.getElementById("qr-msg");
    const result = document.getElementById("qr-result");
    if (!msg || !result) return;
    let stream = null, scanning = false, lastCode = "", lastAt = 0, camGen = 0;
    const stopCam = () => {
      camGen++; // চলমান getUserMedia ফিরলে যেন ক্যামেরা আবার না খোলে
      scanning = false;
      if (stream) { stream.getTracks().forEach((t) => t.stop()); stream = null; }
      const v = document.getElementById("qr-video");
      if (v) v.style.display = "none";
      const sb = document.getElementById("qr-stop");
      if (sb) sb.style.display = "none";
    };
    const submitCode = async (code) => {
      code = String(code || "").trim();
      if (!code) return;
      const now = Date.now();
      if (code === lastCode && now - lastAt < 3000) return;
      lastCode = code; lastAt = now;
      msg.innerHTML = "";
      try {
        const r = await API.rpc("admin_qr_attendance", {
          p_token: store.admin.token, p_code: code, p_date: null });
        result.innerHTML = `<div class="pa-qr-result">
          ${r.photo_data ? `<img class="avatar" src="${esc(safeImgUrl(r.photo_data))}" alt="">` : `<div class="avatar"></div>`}
          <div><span class="name-font">${esc(r.name)}</span>
            <span class="badge">${r.already ? "আগেই উপস্থিত" : "উপস্থিত হয়েছে"}</span>
            <div class="muted">আইডি: ${esc(r.student_code)}${r.roll_no ? " · রোল: " + esc(r.roll_no) : ""}${r.class_name ? " · " + esc(r.class_name) : ""} · ${bnDate(r.date)}</div>
          </div></div>` + result.innerHTML;
        refreshDay(); refreshMonth();
      } catch (e) { msg.innerHTML = alertBox("error", e.message); }
    };
    document.getElementById("qr-form").onsubmit = (ev) => {
      ev.preventDefault();
      const input = ev.target.querySelector("[name=code]");
      submitCode(input.value);
      input.value = "";
    };
    document.getElementById("qr-stop").onclick = stopCam;
    window.addEventListener("hashchange", stopCam, { once: true });
    document.getElementById("qr-scan").onclick = async () => {
      if (!("BarcodeDetector" in window) || !navigator.mediaDevices) {
        msg.innerHTML = alertBox("error",
          "এই ব্রাউজারে ক্যামেরা স্ক্যান চলবে না। কোড লিখে হাজিরা দিন, অথবা Chrome-এ খুলুন।");
        return;
      }
      const gen = ++camGen;
      try {
        const detector = new BarcodeDetector({ formats: ["qr_code"] });
        const got = await navigator.mediaDevices.getUserMedia(
          { video: { facingMode: "environment" } });
        const video = document.getElementById("qr-video");
        if (gen !== camGen || !video || !document.contains(video)) {
          got.getTracks().forEach((t) => t.stop()); return;
        }
        stream = got;
        video.srcObject = stream;
        video.style.display = "";
        document.getElementById("qr-stop").style.display = "";
        await video.play();
        if (gen !== camGen || !document.contains(video)) { stopCam(); return; }
        scanning = true;
        const tick = async () => {
          if (!scanning || gen !== camGen || !document.contains(video)) return;
          try {
            const codes = await detector.detect(video);
            if (codes.length) submitCode(codes[0].rawValue);
          } catch (_) {}
          if (scanning && gen === camGen) setTimeout(tick, 400);
        };
        tick();
      } catch (e) {
        msg.innerHTML = alertBox("error",
          "ক্যামেরা খোলা যায়নি। অনুমতি দিন, অথবা কোড লিখে হাজিরা দিন।");
      }
    };
    // ছাত্রের QR কার্ড (একবারই বাঁধা)
    if (window.__paQrBound) return;
    window.__paQrBound = true;
    document.addEventListener("click", async (ev) => {
      const btn = ev.target.closest && ev.target.closest("[data-qr-student]");
      if (!btn) return;
      btn.disabled = true;
      try {
        const r = await API.rpc("admin_student_qr", {
          p_token: store.admin.token, p_student_id: btn.dataset.qrStudent });
        const back = document.createElement("div");
        back.className = "modal-back";
        back.innerHTML = `<div class="modal" style="max-width:380px;text-align:center">
          <h2 style="margin:0 0 4px">${esc(r.name)}</h2>
          <div class="muted">আইডি: ${esc(r.student_code)}${r.roll_no ? " · রোল: " + esc(r.roll_no) : ""}${r.class_name ? " · " + esc(r.class_name) : ""}</div>
          <div class="pa-qr-card" id="qr-card-svg">${qrSvg(r.qr_text)}</div>
          <div class="muted" style="word-break:break-all;font-size:.8rem">${esc(r.qr_text)}</div>
          <div id="qr-card-msg" style="margin-top:8px"></div>
          <div class="btn-row" style="justify-content:center">
            <button class="btn" type="button" id="qr-print">ছাপুন</button>
            ${isInstitutionAdmin()
              ? `<button class="btn danger" type="button" id="qr-reset">নতুন কোড বানান</button>` : ""}
            <button class="btn plain" type="button" id="qr-close">বন্ধ করুন</button>
          </div>
          <p class="muted" style="font-size:.85rem">নতুন কোড বানালে পুরনো কার্ড আর চলবে না।</p>
        </div>`;
        document.body.appendChild(back);
        back.querySelector("#qr-close").onclick = () => back.remove();
        back.querySelector("#qr-print").onclick = () => {
          const w = window.open("", "_blank");
          w.document.write(`<html><head><title>QR কার্ড</title></head>
            <body style="text-align:center;font-family:sans-serif">
            <h2>${esc(r.name)}</h2>
            <div>আইডি: ${esc(r.student_code)}${r.class_name ? " · " + esc(r.class_name) : ""}</div>
            <div style="width:260px;margin:12px auto">${qrSvg(r.qr_text)}</div>
            <div>${esc(settings().name || "")}</div>
            </body></html>`);
          w.document.close();
          w.focus(); w.print();
        };
        const resetBtn = back.querySelector("#qr-reset");
        if (resetBtn) resetBtn.onclick = async () => {
          if (!confirm("নতুন QR কোড বানাবেন? পুরনো কার্ড আর চলবে না।")) return;
          resetBtn.disabled = true;
          try {
            const nr = await API.rpc("admin_qr_reset", {
              p_token: store.admin.token,
              p_student_id: btn.dataset.qrStudent });
            r.qr_text = nr.qr_text;
            back.querySelector("#qr-card-svg").innerHTML = qrSvg(nr.qr_text);
            back.querySelector("#qr-card-msg").innerHTML =
              alertBox("ok", "নতুন কোড হয়েছে। নতুন কার্ড ছাপুন।");
          } catch (e) {
            back.querySelector("#qr-card-msg").innerHTML =
              alertBox("error", e.message);
          } finally { resetBtn.disabled = false; }
        };
      } catch (e) {
        const m = document.getElementById("qr-msg");
        if (m) m.innerHTML = alertBox("error", e.message);
      }
      finally { btn.disabled = false; }
    });
  }

  async function pageAdminAttendance() {
    if (!adminGuard()) return;
    if (!moduleOn("attendance")) { location.hash = "#/admin/students"; return; }
    adminShell("attendance", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const classes = await API.rpc("admin_list_classes", { p_token: store.admin.token });
      const canMark = ["muhtamim", "teacher"].includes(store.admin.role)
        || hasDuty("attendance");
      adminShell("attendance", `
        <section class="card"><h2>হাজিরা</h2>
          <div id="att-msg"></div>
          ${classes.length ? `
          <div class="grid2">
            <div><label>জামাত</label><select id="att-class">${classOptions(classes, "", "সব জামাত")}</select></div>
            <div><label>তারিখ</label><input type="date" id="att-date" value="${todayStr()}" max="${todayStr()}"></div>
          </div>
          <div class="btn-row">
            ${canMark ? `<button class="btn plain" id="att-all">সবাই উপস্থিত</button>
            <button class="btn" id="att-save">হাজিরা সংরক্ষণ করুন</button>` :
            `<span class="muted">আপনার ভূমিকায় শুধু হাজিরা দেখা যাবে।</span>`}
          </div>
          <div id="att-list" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div>`
          : `<p class="muted">আগে জামাত বানান, তারপর ছাত্র যোগ করুন।</p>`}
        </section>
        ${classes.length && canMark ? `<section class="card"><h2>QR হাজিরা</h2>
          <p class="muted" style="margin:0 0 8px">ছাত্রের কার্ডের QR স্ক্যান করলেই আজ উপস্থিত হয়ে যাবে। ছাত্রের নামের পাশের QR বোতামে কার্ডের কোড পাবেন।</p>
          <div id="qr-msg"></div>
          <div class="btn-row">
            <button class="btn" type="button" id="qr-scan">ক্যামেরা দিয়ে স্ক্যান করুন</button>
            <button class="btn plain" type="button" id="qr-stop" style="display:none">ক্যামেরা বন্ধ করুন</button>
          </div>
          <video id="qr-video" playsinline muted style="display:none;width:100%;max-width:420px;border-radius:12px;margin-top:10px"></video>
          <form id="qr-form" style="margin-top:10px">
            <label>অথবা কোড লিখুন</label>
            <div style="display:flex;gap:8px;flex-wrap:wrap">
              <input name="code" placeholder="PAQR:…" style="flex:1;min-width:200px" autocomplete="off">
              <button class="btn plain" type="submit">হাজিরা দিন</button>
            </div>
          </form>
          <div id="qr-result" style="margin-top:10px"></div>
        </section>` : ""}
        ${classes.length ? `<section class="card"><h2>মাসিক হাজিরা রিপোর্ট</h2>
          <div class="grid2">
            <div><label>জামাত</label><select id="att-m-class">${classOptions(classes, "", "সব জামাত")}</select></div>
            <div><label>মাস</label><input type="month" id="att-month" value="${monthStr()}"></div>
          </div>
          <div id="att-month-list" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div>
        </section>
        <section class="card"><h2>হাজিরার ক্যালেন্ডার</h2>
          <div id="att-cal" style="margin-top:4px"><div class="spinner">লোড হচ্ছে…</div></div>
          <p class="pa-cal-legend">
            <span class="pa-cal-dot present"></span>বেশিরভাগ উপস্থিত
            <span class="pa-cal-dot leave"></span>আংশিক
            <span class="pa-cal-dot absent"></span>কম উপস্থিত
            <span class="pa-cal-dot none"></span>হাজিরা হয়নি
          </p>
        </section>` : ""}`);
      if (!classes.length) return;
      const msg = document.getElementById("att-msg");
      const marks = {}; // student_id -> status
      const loadDay = async () => {
        const el = document.getElementById("att-list");
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`; msg.innerHTML = "";
        try {
          const r = await API.rpc("admin_attendance_day", {
            p_token: store.admin.token,
            p_class_id: document.getElementById("att-class").value || null,
            p_date: document.getElementById("att-date").value || todayStr() });
          Object.keys(marks).forEach((k) => delete marks[k]);
          r.students.forEach((s) => { if (s.status) marks[s.id] = s.status; });
          const showAll = !document.getElementById("att-class").value;
          let lastClass = null;
          el.innerHTML = r.students.length ? r.students.map((s) => {
            const head = showAll && s.class_name !== lastClass
              ? `<div class="att-group">${esc(s.class_name || "জামাত বসানো হয়নি")}</div>` : "";
            lastClass = s.class_name;
            return head + `
            <div class="att-row" data-student="${s.id}">
              ${s.photo_data ? `<img class="avatar" src="${esc(safeImgUrl(s.photo_data))}" alt="">` : `<div class="avatar"></div>`}
              <div style="flex:1;min-width:130px"><span class="name-font">${esc(s.name)}</span>
              <div class="muted" style="font-size:.85rem">আইডি: ${esc(s.student_code)}${s.roll_no ? " · রোল: " + esc(s.roll_no) : ""}${s.class_name ? " · " + esc(s.class_name) : ""}</div></div>
              ${canMark ? `<button type="button" class="btn plain small" data-qr-student="${s.id}">QR</button>` : ""}
              <div class="seg" role="group">
                ${["present", "absent", "leave"].map((st) =>
                  `<button type="button" data-status="${st}" class="${marks[s.id] === st ? "on " + st : ""}" ${canMark ? "" : "disabled"}>${ATT[st]}</button>`).join("")}
              </div>
            </div>`; }).join("")
            : `<p class="muted">এই জামাতে কোনো ছাত্র নেই।</p>`;
          el.querySelectorAll(".att-row").forEach((row) => {
            row.querySelectorAll("[data-status]").forEach((b) => b.onclick = () => {
              const id = row.dataset.student, st = b.dataset.status;
              if (marks[id] === st) delete marks[id]; else marks[id] = st;
              row.querySelectorAll("[data-status]").forEach((x) =>
                x.className = marks[id] === x.dataset.status ? "on " + x.dataset.status : "");
            });
          });
          el.dataset.students = JSON.stringify(r.students.map((s) => s.id));
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      const loadMonth = async () => {
        const el = document.getElementById("att-month-list");
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const r = await API.rpc("admin_attendance_month", {
            p_token: store.admin.token,
            p_class_id: document.getElementById("att-m-class").value || null,
            p_month: document.getElementById("att-month").value || monthStr() });
          el.innerHTML = `
            <p class="muted">এই মাসে হাজিরা দেওয়া হয়েছে ${r.days_marked} দিন।</p>
            ${r.students.length ? `<div class="table-scroll"><table class="list">
              <thead><tr><th>নাম</th><th>উপস্থিত</th><th>অনুপস্থিত</th><th>ছুটি</th></tr></thead>
              <tbody>${r.students.map((s) => `<tr>
                <td><span style="display:flex;gap:10px;align-items:center">${s.photo_data ? `<img class="avatar" src="${esc(safeImgUrl(s.photo_data))}" alt="">` : `<div class="avatar"></div>`}<span><span class="name-font">${esc(s.name)}</span><br><span class="muted">আইডি: ${esc(s.student_code)}${s.roll_no ? " · রোল: " + esc(s.roll_no) : ""}</span></span></span></td>
                <td>${s.present}</td><td>${s.absent}</td><td>${s.leave}</td></tr>`).join("")}</tbody>
            </table></div>` : `<p class="muted">এই জামাতে কোনো ছাত্র নেই।</p>`}`;
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("att-class").onchange = loadDay;
      document.getElementById("att-date").onchange = loadDay;
      document.getElementById("att-m-class").onchange = loadMonth;
      document.getElementById("att-month").onchange = loadMonth;
      if (canMark) {
        document.getElementById("att-all").onclick = () => {
          document.querySelectorAll(".att-row").forEach((row) => {
            marks[row.dataset.student] = "present";
            row.querySelectorAll("[data-status]").forEach((x) =>
              x.className = x.dataset.status === "present" ? "on present" : "");
          });
        };
        document.getElementById("att-save").onclick = async (ev) => {
          const btn = ev.target; btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…"; msg.innerHTML = "";
          try {
            const ids = JSON.parse(document.getElementById("att-list").dataset.students || "[]");
            const r = await API.rpc("admin_save_attendance", {
              p_token: store.admin.token,
              p_class_id: document.getElementById("att-class").value || null,
              p_date: document.getElementById("att-date").value || todayStr(),
              p_marks: ids.map((id) => ({ student_id: id, status: marks[id] || "none" })) });
            msg.innerHTML = alertBox("ok", `হাজিরা সংরক্ষণ হয়েছে (${r.saved} জনের)।`);
            loadMonth();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          finally { btn.disabled = false; btn.textContent = "হাজিরা সংরক্ষণ করুন"; }
        };
      }
      const loadCal = async () => {
        const el = document.getElementById("att-cal");
        if (!el) return;
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const r = await API.rpc("admin_attendance_calendar", {
            p_token: store.admin.token,
            p_class_id: document.getElementById("att-m-class").value || null,
            p_month: document.getElementById("att-month").value || monthStr() });
          const days = (r.days || []).map((d) => ({
            date: d.date,
            status: !d.marked ? null
              : d.present >= Math.max(1, r.students * 0.8) ? "present"
              : d.present >= Math.max(1, r.students * 0.4) ? "leave"
              : "absent",
            _d: d }));
          el.innerHTML = `<p class="muted" style="margin:0 0 6px">মোট ছাত্র ${bnNum(r.students)} জন · দিনে চাপ দিলে হিসাব দেখা যাবে</p>`
            + attCalendarHtml(days, r.today)
            + `<div id="att-cal-detail" class="muted" style="margin-top:8px"></div>`;
          el.querySelectorAll(".pa-cal-day:not(.blank)").forEach((cell, i) => {
            cell.style.cursor = "pointer";
            cell.onclick = () => {
              const d = days[i]._d;
              document.getElementById("att-cal-detail").textContent =
                bnDate(d.date) + " — উপস্থিত " + bnNum(d.present)
                + ", অনুপস্থিত " + bnNum(d.absent)
                + ", ছুটি " + bnNum(d.leave)
                + (d.marked ? "" : " (হাজিরা হয়নি)");
            };
          });
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      const loadMonthCal = () => { loadMonth(); loadCal(); };
      document.getElementById("att-m-class").onchange = loadMonthCal;
      document.getElementById("att-month").onchange = loadMonthCal;
      if (canMark) initQrAttendance(loadDay, loadMonthCal);
      loadDay(); loadMonthCal();
    } catch (e) { adminError(e); }
  }

  // ---------- ফি ও রসিদ: প্রত্যেক ছাত্রের ওখানেই ----------
  async function studentFeeModal(st) {
    if (!st) return;
    const back = document.createElement("div");
    back.className = "modal-back";
    back.innerHTML = `<div class="modal" style="max-width:720px">
      <div style="display:flex;gap:14px;align-items:center">
        ${st.photo_data ? `<img class="avatar" src="${esc(safeImgUrl(st.photo_data))}" alt="">` : `<div class="avatar"></div>`}
        <div><h2 style="margin:0">ফি ও রসিদ — ${esc(st.name)}</h2>
        <div class="muted">আইডি: ${esc(st.student_code)}${st.class_name ? " · " + esc(st.class_name) : ""}</div></div>
      </div>
      <div id="sf-msg" style="margin-top:10px"></div>
      <div id="sf-body"><div class="spinner">লোড হচ্ছে…</div></div>
      <div class="btn-row"><button class="btn plain" type="button" id="sf-close">বন্ধ করুন</button></div>
      </div>`;
    document.body.appendChild(back);
    back.querySelector("#sf-close").onclick = () => back.remove();
    const body = back.querySelector("#sf-body");
    const msg = back.querySelector("#sf-msg");
    const load = async () => {
      body.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
      try {
        const r = await API.rpc("admin_student_fees",
          { p_token: store.admin.token, p_student_id: st.id });
        body.innerHTML = `
          <div class="stat-grid">
            <div class="stat"><strong>${taka(r.total_due)}</strong><span>মোট নির্ধারিত</span></div>
            <div class="stat"><strong>${taka(r.total_paid)}</strong><span>পরিশোধ হয়েছে</span></div>
            <div class="stat"><strong>${taka(r.balance)}</strong><span>বকেয়া</span></div>
            ${advanceStat(r.advance)}
          </div>
          ${r.fee_items && r.fee_items.length ? `<p class="muted" style="margin:10px 0 4px">নির্ধারিত খাত:
            ${r.fee_items.map((f) => `${esc(f.title)} ${taka(f.amount)}`).join(" · ")}</p>` : ""}
          <form id="sf-pay-form" style="margin-top:12px">
            <h3 style="margin:0 0 6px">টাকা গ্রহণ করুন</h3>
            <div class="grid2">
              <div><label>খাত *</label><input name="title" required placeholder="যেমন: মাসিক বেতন"
                list="sf-titles"><datalist id="sf-titles">
                ${(r.fee_items || []).map((f) => `<option value="${esc(f.title)}">`).join("")}
                </datalist></div>
              <div><label>পরিমাণ (টাকা) *</label><input name="amount" type="number" min="1" step="any" required inputmode="decimal"></div>
              <div><label>তারিখ</label><input name="paid_on" type="date" value="${todayStr()}"></div>
              <div><label>মাধ্যম</label><select name="method">
                <option value="cash">ক্যাশ</option><option value="nagad">নগদ</option><option value="bkash">বিকাশ</option><option value="bank">ব্যাংক</option>
              </select></div>
            </div>
            <div class="btn-row"><button class="btn" type="submit">টাকা গ্রহণ করে রসিদ দিন</button></div>
          </form>
          <h3 style="margin:16px 0 6px">পরিশোধের ইতিহাস ও রসিদ</h3>
          ${r.payments.length ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>তারিখ</th><th>খাত</th><th>পরিমাণ</th><th>রসিদ</th><th></th></tr></thead>
            <tbody>${r.payments.map((pay) => `<tr><td>${bnDate(pay.paid_on)}</td>
              <td>${esc(pay.title)}${eventBadge(pay)}<br><span class="muted">${METHOD[pay.method] || pay.method}</span></td>
              <td>${taka(pay.amount)}</td><td>${esc(pay.receipt_no || "—")}</td>
              <td style="white-space:nowrap"><button class="btn plain small" data-sf-receipt="${pay.id}">রসিদ</button>
              ${store.admin.role === "muhtamim" ? `<button class="btn danger small" data-sf-del="${pay.id}">মুছুন</button>` : ""}</td></tr>`).join("")}</tbody>
          </table></div>` : `<p class="muted">এখনো কোনো পরিশোধ হয়নি।</p>`}`;
        body.querySelector("#sf-pay-form").onsubmit = async (ev) => {
          ev.preventDefault();
          const fd = new FormData(ev.target);
          const btn = ev.target.querySelector("button[type=submit]");
          btn.disabled = true; btn.textContent = "গ্রহণ হচ্ছে…"; msg.innerHTML = "";
          try {
            const res = await API.rpc("admin_record_fee_payment",
              { p_token: store.admin.token, p: {
                student_id: st.id, title: fd.get("title"),
                amount: fd.get("amount"), paid_on: fd.get("paid_on") || null,
                method: fd.get("method") } });
            msg.innerHTML = alertBox("ok",
              `টাকা গ্রহণ হয়েছে। রসিদ নম্বর: ${res.receipt_no} · বকেয়া এখন ${taka(res.balance)}${Number(res.advance) > 0 ? " · অগ্রিম জমা " + taka(res.advance) : ""}।`);
            receiptModal(res);
            load();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          finally { btn.disabled = false; btn.textContent = "টাকা গ্রহণ করে রসিদ দিন"; }
        };
        body.querySelectorAll("[data-sf-receipt]").forEach((b) => b.onclick = () => {
          const pay = r.payments.find((x) => x.id === b.dataset.sfReceipt);
          receiptModal({ receipt_no: pay.receipt_no, paid_on: pay.paid_on,
            student_name: st.name, student_code: st.student_code,
            photo_data: st.photo_data, class_name: st.class_name,
            title: pay.title, amount: pay.amount, method: pay.method,
            is_event: pay.is_event,
            total_due: r.total_due, total_paid: r.total_paid,
            balance: r.balance, advance: r.advance });
        });
        body.querySelectorAll("[data-sf-del]").forEach((b) => b.onclick = async () => {
          if (!confirm("এই পরিশোধটা মুছে ফেলবেন? বকেয়া আবার বেড়ে যাবে।")) return;
          try {
            await API.rpc("admin_delete_fee_payment",
              { p_token: store.admin.token, p_id: b.dataset.sfDel });
            load();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        });
      } catch (e) { body.innerHTML = alertBox("error", e.message); }
    };
    load();
  }

  // ---------- অ্যাডমিন: ফি ও রসিদ ----------
  function receiptModal(r) {
    const s = settings();
    const back = document.createElement("div");
    back.className = "modal-back";
    back.innerHTML = `<div class="modal">
      <div class="receipt" id="receipt-box">
        <h2 style="text-align:center;margin:0">${esc(s.name || (isSchool() ? "বিদ্যালয়" : "মাদ্রাসা"))}</h2>
        ${s.address ? `<p class="muted" style="text-align:center;margin:2px 0">${esc(s.address)}</p>` : ""}
        <h3 style="text-align:center;margin:10px 0">টাকা গ্রহণের রসিদ</h3>
        ${r.photo_data ? `<div style="text-align:center"><img class="avatar" src="${esc(safeImgUrl(r.photo_data))}" alt=""></div>` : ""}
        <table class="list">
          <tr><td>রসিদ নম্বর</td><td><strong>${esc(r.receipt_no)}</strong></td></tr>
          <tr><td>তারিখ</td><td>${bnDate(r.paid_on)}</td></tr>
          <tr><td>ছাত্রের নাম</td><td><span class="name-font">${esc(r.student_name)}</span></td></tr>
          <tr><td>আইডি নম্বর</td><td>${esc(r.student_code)}</td></tr>
          ${r.class_name ? `<tr><td>জামাত</td><td>${esc(r.class_name)}</td></tr>` : ""}
          <tr><td>খাত</td><td>${esc(r.title)}${eventBadge(r)}</td></tr>
          <tr><td>পরিমাণ</td><td><strong>${taka(r.amount)}</strong> (${METHOD[r.method] || r.method})</td></tr>
          <tr><td>মোট নির্ধারিত</td><td>${taka(r.total_due)}</td></tr>
          <tr><td>মোট পরিশোধ</td><td>${taka(r.total_paid)}</td></tr>
          <tr><td>বকেয়া</td><td><strong>${taka(r.balance)}</strong></td></tr>
          ${Number(r.advance) > 0 ? `<tr><td>অগ্রিম জমা</td><td><strong>${taka(r.advance)}</strong></td></tr>` : ""}
        </table>
        <p class="muted" style="margin-top:14px">গ্রহণকারী: __________________</p>
      </div>
      <div class="btn-row">
        <button class="btn" id="rc-print">রসিদ ছাপুন</button>
        <button class="btn plain" id="rc-close">বন্ধ করুন</button>
      </div></div>`;
    document.body.appendChild(back);
    back.querySelector("#rc-close").onclick = () => back.remove();
    back.querySelector("#rc-print").onclick = () => {
      const w = window.open("", "_blank");
      if (!w) { alert("ছাপার জানালা খুলছে না। ব্রাউজারে পপ-আপ অনুমতি দিন।"); return; }
      w.document.write(`<!DOCTYPE html><html lang="bn"><head><meta charset="utf-8">
        <title>রসিদ ${esc(r.receipt_no)}</title>
        <style>body{font-family:sans-serif;max-width:480px;margin:24px auto;padding:0 16px;color:#1c2420}
        table{width:100%;border-collapse:collapse}td{padding:8px;border-bottom:1px solid #ddd;text-align:left}
        h2,h3{text-align:center}.muted{color:#5c6a62;text-align:center}</style></head>
        <body>${back.querySelector("#receipt-box").innerHTML}
        <script>window.onload=function(){window.print()}<\/script></body></html>`);
      w.document.close();
    };
  }

  async function pageAdminFees() {
    if (!adminGuard()) return;
    if (!moduleOn("fees")) { location.hash = "#/admin/students"; return; }
    if (!["muhtamim", "accountant"].includes(store.admin.role) && !hasDuty("fees")) {
      adminShell("fees", `<section class="card">${alertBox("error", "ফি দেখার অনুমতি শুধু মুহতামিম ও হিসাবরক্ষকের আছে।")}</section>`);
      return;
    }
    adminShell("fees", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const [classes, students] = await Promise.all([
        API.rpc("admin_list_classes", { p_token: store.admin.token }),
        API.rpc("admin_list_students", { p_token: store.admin.token, p_search: "", p_light: true }),
      ]);
      const activeStudents = students.filter((s) => s.is_active !== false);
      const studentOptions = (sel) => `<option value="">— ছাত্র বেছে নিন —</option>` +
        activeStudents.map((s) => `<option value="${s.id}" ${s.id === sel ? "selected" : ""}>${esc(s.name)} (${esc(s.student_code)}${s.roll_no ? " · রোল: " + esc(s.roll_no) : ""}${s.class_name ? " · " + esc(s.class_name) : ""})</option>`).join("");
      adminShell("fees", `
        <section class="card"><h2>ফি আদায়ের হিসাব</h2>
          <div id="fee-summary"><div class="spinner">লোড হচ্ছে…</div></div>
          ${["muhtamim", "accountant"].includes(store.admin.role) ? `
          <div id="fee-day-msg" style="margin-top:10px"></div>
          <form id="fee-day-form" style="margin-top:6px">
            <label>মাসিক বেতন প্রতি মাসের কোন তারিখে উঠবে</label>
            <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">
              <input name="day" type="number" min="1" max="28" step="1" inputmode="numeric" style="max-width:110px" required>
              <span class="muted">তারিখে (১–২৮)</span>
              <button class="btn small" type="submit">তারিখ ঠিক করুন</button>
            </div>
            <p class="muted" style="margin:6px 0 0">ওই তারিখে প্রত্যেক ছাত্রের হিসাবে ওই মাসের বেতন যোগ হবে। আগে দেওয়া টাকা (অগ্রিম) পরের মাসে সমন্বয় হবে।</p>
          </form>` : ""}
        </section>
        <section class="card"><h2>ফি পরিশোধ নিন</h2>
          <div id="pay-msg"></div>
          <form id="pay-form">
            <label>ছাত্র</label>
            <input id="pay-search" placeholder="নাম / আইডি / রোল লিখে খুঁজুন…">
            <select name="student_id" id="pay-student" required style="margin-top:8px">${studentOptions()}</select>
            <div class="grid2">
              <div><label>খাত</label><input name="title" id="pay-title" required placeholder="যেমন: মাসিক বেতন" list="fee-titles">
                <datalist id="fee-titles"></datalist></div>
              <div><label>পরিমাণ (টাকা)</label><input name="amount" type="number" min="1" step="any" required inputmode="decimal"></div>
              <div><label>তারিখ</label><input name="paid_on" type="date" value="${todayStr()}"></div>
              <div><label>মাধ্যম</label><select name="method">
                <option value="cash">ক্যাশ</option><option value="nagad">নগদ</option><option value="bkash">বিকাশ</option><option value="bank">ব্যাংক</option>
              </select></div>
            </div>
            <div id="pay-due" class="muted" style="margin-top:8px"></div>
            <div class="btn-row"><button class="btn" type="submit">টাকা গ্রহণ করে রসিদ দিন</button></div>
          </form>
        </section>

        <section class="card"><h2>বকেয়া তালিকা</h2>
          <div id="dues-msg"></div>
          <label>জামাত</label>
          <select id="dues-class">${classOptions(classes, "", "সব জামাত")}</select>
          <div id="dues-list" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div>
        </section>

        <section class="card"><h2>ছাত্রের ফি হিসাব</h2>
          <label>ছাত্র</label>
          <select id="hist-student">${studentOptions()}</select>
          <div id="hist-box" style="margin-top:12px"><p class="muted">ছাত্র বেছে নিলে তার হিসাব দেখাবে।</p></div>
        </section>

        <section class="card"><h2>ফি খাত (জামাতভিত্তিক)</h2>
          <p class="muted">প্রতিটা জামাতের জন্য খাত বানান। "সব জামাত" খাত সবার হিসাবে যোগ হবে।
          বকেয়া = মোট নির্ধারিত − মোট পরিশোধ। মাসিক বেতন প্রতি মাসে আলাদা করে
          যোগ হয় — "মাসিক বেতন" নামে খাত বানালে double-count হবে।</p>
          <div id="fee-msg"></div>
          <div id="fee-list"><div class="spinner">লোড হচ্ছে…</div></div>
          <form id="fee-form"><div class="grid2">
            <div><label>জামাত</label><select name="class_id">${classOptions(classes, "", "সব জামাত")}</select></div>
            <div><label>খাতের নাম</label><input name="title" required placeholder="যেমন: পরীক্ষার ফি"></div>
            <div><label>পরিমাণ (টাকা)</label><input name="amount" type="number" min="0" step="any" required inputmode="decimal"></div>
          </div><div class="btn-row"><button class="btn" type="submit">খাত যোগ করুন</button></div></form>
        </section>`);

      // --- আদায়ের সারসংক্ষেপ ---
      const loadSummary = async () => {
        const el = document.getElementById("fee-summary");
        if (!el) return;
        try {
          const f = await API.rpc("admin_fee_summary",
            { p_token: store.admin.token });
          el.innerHTML = `<div class="stat-grid">
            <div class="stat"><strong>${bnNum(f.total_students)}</strong><span>মোট ছাত্র</span></div>
            <div class="stat"><strong>${taka(f.total_due)}</strong><span>মোট নির্ধারিত টাকা</span></div>
            <div class="stat"><strong>${taka(f.today_collected)}</strong><span>আজ আদায়</span></div>
            <div class="stat"><strong>${taka(f.month_collected)}</strong><span>এই মাসে আদায়</span></div>
            <div class="stat"><strong>${taka(f.month_expected)}</strong><span>চলতি মাসের (${esc((f.running_month || {}).month_label || "")}) বেতন মোট</span></div>
            <div class="stat"><strong>${taka(f.month_remaining)}</strong><span>চলতি মাসে বাকি</span></div>
            <div class="stat"><strong>${taka(f.total_paid)}</strong><span>মোট পরিশোধ</span></div>
            <div class="stat"><strong>${taka(f.balance)}</strong><span>মোট বকেয়া</span></div>
            ${advanceStat(f.advance, "মোট অগ্রিম জমা")}
          </div>`;
          const dayInput = document.querySelector("#fee-day-form [name=day]");
          if (dayInput && document.activeElement !== dayInput)
            dayInput.value = f.monthly_fee_due_day || 1;
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };

      const feeDayForm = document.getElementById("fee-day-form");
      if (feeDayForm) feeDayForm.onsubmit = async (ev) => {
        ev.preventDefault();
        const msg = document.getElementById("fee-day-msg");
        try {
          const r = await API.rpc("admin_set_monthly_fee_day",
            { p_token: store.admin.token,
              p_day: Number(new FormData(ev.target).get("day")) });
          msg.innerHTML = alertBox("ok", r.message_bn || "তারিখ ঠিক হয়েছে।");
          loadSummary(); loadDues();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      };

      // "মাসিক বেতন" খাতে double-count সতর্কতা এলে confirm নিয়ে
      // আবার পাঠানো হয় (backend confirm_double_count চায়)
      const saveClassFee = async (payload) => {
        try {
          return await API.rpc("admin_save_class_fee",
            { p_token: store.admin.token, p: payload });
        } catch (e) {
          if (/double-count/.test(e.message || "")
              && confirm(e.message + "\n\nতবু খাতটা বানাবেন?")) {
            return API.rpc("admin_save_class_fee",
              { p_token: store.admin.token,
                p: { ...payload, confirm_double_count: true } });
          }
          throw e;
        }
      };

      // --- ফি খাত ---
      const feeMsg = document.getElementById("fee-msg");
      const loadFees = async () => {
        const el = document.getElementById("fee-list");
        try {
          const fees = await API.rpc("admin_list_class_fees", { p_token: store.admin.token, p_class_id: null });
          document.getElementById("fee-titles").innerHTML =
            [...new Set(fees.map((f) => f.title))].map((t) => `<option value="${esc(t)}">`).join("");
          el.innerHTML = fees.length ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>জামাত</th><th>খাত</th><th>পরিমাণ</th><th></th></tr></thead>
            <tbody>${fees.map((f) => `<tr><td>${esc(f.class_name)}</td><td>${esc(f.title)}</td>
              <td>${taka(f.amount)}</td>
              <td style="white-space:nowrap"><button class="btn plain small" data-fee-edit="${f.id}">সম্পাদনা</button>
              <button class="btn danger small" data-fee-del="${f.id}">মুছুন</button></td></tr>`).join("")}</tbody>
            </table></div>` : `<p class="muted">এখনো কোনো ফি খাত বানানো হয়নি।</p>`;
          el.querySelectorAll("[data-fee-edit]").forEach((b) => b.onclick = async () => {
            const f = fees.find((x) => x.id === b.dataset.feeEdit);
            const title = prompt("খাতের নাম:", f.title); if (title === null) return;
            const amount = prompt("পরিমাণ (টাকা):", f.amount); if (amount === null) return;
            try {
              await saveClassFee({ id: f.id, class_id: f.class_id, title, amount });
              feeMsg.innerHTML = alertBox("ok", "খাত হালনাগাদ হয়েছে।");
              loadFees(); loadDues(); loadSummary();
            } catch (e) { feeMsg.innerHTML = alertBox("error", e.message); }
          });
          el.querySelectorAll("[data-fee-del]").forEach((b) => b.onclick = async () => {
            if (!confirm("খাতটা মুছে ফেলবেন? সবার বকেয়া হিসাব বদলে যাবে।")) return;
            try {
              await API.rpc("admin_delete_class_fee", { p_token: store.admin.token, p_id: b.dataset.feeDel });
              loadFees(); loadDues(); loadSummary(); loadSummary();
            } catch (e) { feeMsg.innerHTML = alertBox("error", e.message); }
          });
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("fee-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = ev.target.querySelector("button[type=submit]");
        btn.disabled = true;
        try {
          await saveClassFee({ class_id: fd.get("class_id") || null, title: fd.get("title"), amount: fd.get("amount") });
          ev.target.reset();
          feeMsg.innerHTML = alertBox("ok", "খাত যোগ হয়েছে।");
          loadFees(); loadDues(); loadSummary();
        } catch (e) { feeMsg.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; }
      };

      // --- বকেয়া ---
      const loadDues = async () => {
        const el = document.getElementById("dues-list");
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const rows = await API.rpc("admin_fee_dues", {
            p_token: store.admin.token,
            p_class_id: document.getElementById("dues-class").value || null });
          const due = rows.filter((r) => Number(r.balance) > 0);
          const totalBalance = due.reduce((a, r) => a + Number(r.balance), 0);
          el.innerHTML = `
            <div class="stat-grid">
              <div class="stat"><strong>${rows.length}</strong><span>মোট ছাত্র</span></div>
              <div class="stat"><strong>${due.length}</strong><span>বকেয়া আছে</span></div>
              <div class="stat"><strong>${taka(totalBalance)}</strong><span>মোট বকেয়া</span></div>
            </div>
            ${due.length ? `<div class="table-scroll" style="margin-top:10px"><table class="list">
              <thead><tr><th>নাম</th><th>জামাত</th><th>নির্ধারিত</th><th>পরিশোধ</th><th>চলতি মাসে বাকি</th><th>মোট বকেয়া</th></tr></thead>
              <tbody>${due.map((r) => `<tr>
                <td><span style="display:flex;gap:10px;align-items:center">${r.photo_data ? `<img class="avatar" src="${esc(safeImgUrl(r.photo_data))}" alt="">` : `<div class="avatar"></div>`}<span><span class="name-font">${esc(r.name)}</span><br><span class="muted">${esc(r.student_code)} · ${esc(r.guardian_mobile)}</span></span></span></td>
                <td>${esc(r.class_name || "—")}</td><td>${taka(r.total_due)}</td>
                <td>${taka(r.total_paid)}</td><td>${taka((r.running_month || {}).due_amount || 0)}</td><td><strong>${taka(r.balance)}</strong></td></tr>`).join("")}</tbody>
            </table></div>` : `<p class="muted" style="margin-top:10px">কারো বকেয়া নেই। আলহামদুলিল্লাহ।</p>`}`;
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("dues-class").onchange = loadDues;

      // --- ছাত্রের হিসাব ---
      const loadHistory = async () => {
        const id = document.getElementById("hist-student").value;
        const el = document.getElementById("hist-box");
        if (!id) { el.innerHTML = `<p class="muted">ছাত্র বেছে নিলে তার হিসাব দেখাবে।</p>`; return; }
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const r = await API.rpc("admin_student_fees", { p_token: store.admin.token, p_student_id: id });
          el.innerHTML = `
            <div class="stat-grid">
              <div class="stat"><strong>${taka(r.total_due)}</strong><span>মোট নির্ধারিত</span></div>
              <div class="stat"><strong>${taka(r.total_paid)}</strong><span>পরিশোধ হয়েছে</span></div>
              <div class="stat"><strong>${taka(r.balance)}</strong><span>বকেয়া</span></div>
              ${advanceStat(r.advance)}
            </div>
            ${monthlyFeesHtml(r)}
            ${r.payments.length ? `<div class="table-scroll" style="margin-top:10px"><table class="list">
              <thead><tr><th>তারিখ</th><th>খাত</th><th>পরিমাণ</th><th>রসিদ</th><th></th></tr></thead>
              <tbody>${r.payments.map((p) => `<tr><td>${bnDate(p.paid_on)}</td>
                <td>${esc(p.title)}${eventBadge(p)}<br><span class="muted">${METHOD[p.method] || p.method}</span></td>
                <td>${taka(p.amount)}</td><td>${esc(p.receipt_no || "—")}</td>
                <td>${store.admin.role === "muhtamim" ? `<button class="btn danger small" data-pay-del="${p.id}">মুছুন</button>` : ""}</td></tr>`).join("")}</tbody>
            </table></div>` : `<p class="muted" style="margin-top:10px">এখনো কোনো পরিশোধ হয়নি।</p>`}`;
          el.querySelectorAll("[data-pay-del]").forEach((b) => b.onclick = async () => {
            if (!confirm("এই পরিশোধটা মুছে ফেলবেন? বকেয়া আবার বেড়ে যাবে।")) return;
            try {
              await API.rpc("admin_delete_fee_payment", { p_token: store.admin.token, p_id: b.dataset.payDel });
              loadHistory(); loadDues();
            } catch (e) { el.innerHTML = alertBox("error", e.message); }
          });
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("hist-student").onchange = loadHistory;

      // --- পরিশোধ নেওয়া ---
      const payStudent = document.getElementById("pay-student");
      document.getElementById("pay-search").oninput = (e) => {
        const q = e.target.value.trim().toLowerCase();
        [...payStudent.options].forEach((o) => {
          o.hidden = q !== "" && o.value !== "" && !o.text.toLowerCase().includes(q);
        });
      };
      payStudent.onchange = async () => {
        const el = document.getElementById("pay-due");
        if (!payStudent.value) { el.textContent = ""; return; }
        el.textContent = "হিসাব দেখা হচ্ছে…";
        try {
          const r = await API.rpc("admin_student_fees", { p_token: store.admin.token, p_student_id: payStudent.value });
          el.innerHTML = `মোট নির্ধারিত: <strong>${taka(r.total_due)}</strong> · পরিশোধ: <strong>${taka(r.total_paid)}</strong> · বকেয়া: <strong>${taka(r.balance)}</strong>${Number(r.advance) > 0 ? " · অগ্রিম জমা: <strong>" + taka(r.advance) + "</strong>" : ""}`;
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("pay-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = ev.target.querySelector("button[type=submit]");
        const msg = document.getElementById("pay-msg");
        btn.disabled = true; btn.textContent = "গ্রহণ হচ্ছে…"; msg.innerHTML = "";
        try {
          const r = await API.rpc("admin_record_fee_payment", { p_token: store.admin.token, p: {
            student_id: fd.get("student_id"), title: fd.get("title"),
            amount: fd.get("amount"), paid_on: fd.get("paid_on") || null,
            method: fd.get("method") } });
          msg.innerHTML = alertBox("ok", `টাকা গ্রহণ হয়েছে। রসিদ নম্বর: ${r.receipt_no} · বকেয়া এখন ${taka(r.balance)}${Number(r.advance) > 0 ? " · অগ্রিম জমা " + taka(r.advance) : ""}।`);
          receiptModal(r);
          ev.target.querySelector("[name=amount]").value = "";
          payStudent.onchange(); loadDues(); loadSummary();
          if (document.getElementById("hist-student").value === fd.get("student_id")) loadHistory();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "টাকা গ্রহণ করে রসিদ দিন"; }
      };

      loadSummary(); loadFees(); loadDues();
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: দাতা ও অনুদান ----------
  function donationReceiptModal(r) {
    const s = settings();
    const back = document.createElement("div");
    back.className = "modal-back";
    back.innerHTML = `<div class="modal">
      <div class="receipt" id="don-receipt-box">
        <h2 style="text-align:center;margin:0">${esc(s.name || (isSchool() ? "বিদ্যালয়" : "মাদ্রাসা"))}</h2>
        ${s.address ? `<p class="muted" style="text-align:center;margin:2px 0">${esc(s.address)}</p>` : ""}
        <h3 style="text-align:center;margin:10px 0">অনুদান গ্রহণের রসিদ</h3>
        <table class="list">
          <tr><td>রসিদ নম্বর</td><td><strong>${esc(r.receipt_no)}</strong></td></tr>
          <tr><td>তারিখ</td><td>${bnDate(r.donated_on)}</td></tr>
          <tr><td>দাতার নাম</td><td><span class="name-font">${esc(r.donor_name)}</span></td></tr>
          ${r.donor_mobile ? `<tr><td>মোবাইল</td><td>${esc(r.donor_mobile)}</td></tr>` : ""}
          <tr><td>খাত</td><td><strong>${FUND[r.fund] || r.fund}</strong></td></tr>
          <tr><td>পরিমাণ</td><td><strong>${taka(r.amount)}</strong> (${METHOD[r.method] || r.method})</td></tr>
          ${r.note ? `<tr><td>নোট</td><td>${esc(r.note)}</td></tr>` : ""}
        </table>
        <p class="muted" style="margin-top:14px">আল্লাহ আপনার দান কবুল করুন। আমীন।</p>
        <p class="muted">গ্রহণকারী: __________________</p>
      </div>
      <div class="btn-row">
        <button class="btn" id="drc-print">রসিদ ছাপুন</button>
        <button class="btn plain" id="drc-close">বন্ধ করুন</button>
      </div></div>`;
    document.body.appendChild(back);
    back.querySelector("#drc-close").onclick = () => back.remove();
    back.querySelector("#drc-print").onclick = () => {
      const w = window.open("", "_blank");
      if (!w) { alert("ছাপার জানালা খুলছে না। ব্রাউজারে পপ-আপ অনুমতি দিন।"); return; }
      w.document.write(`<!DOCTYPE html><html lang="bn"><head><meta charset="utf-8">
        <title>রসিদ ${esc(r.receipt_no)}</title>
        <style>body{font-family:sans-serif;max-width:480px;margin:24px auto;padding:0 16px;color:#1c2420}
        table{width:100%;border-collapse:collapse}td{padding:8px;border-bottom:1px solid #ddd;text-align:left}
        h2,h3{text-align:center}.muted{color:#5c6a62;text-align:center}</style></head>
        <body>${back.querySelector("#don-receipt-box").innerHTML}
        <script>window.onload=function(){window.print()}<\/script></body></html>`);
      w.document.close();
    };
  }

  function donorModal(donor, onDone) {
    const isNew = !donor; donor = donor || {};
    const back = document.createElement("div");
    back.className = "modal-back";
    back.innerHTML = `<div class="modal"><h2>${isNew ? "নতুন দাতা / শুভাকাঙ্ক্ষী" : "দাতার তথ্য সম্পাদনা"}</h2>
      <div id="dm-msg"></div><form id="dm-form">
      <label>নাম *</label><input name="name" required value="${esc(donor.name || "")}">
      <div class="grid2">
        <div><label>মোবাইল</label><input name="mobile" inputmode="tel" value="${esc(donor.mobile || "")}" placeholder="01XXXXXXXXX"></div>
        <div><label>ঠিকানা</label><input name="address" value="${esc(donor.address || "")}"></div>
      </div>
      <div class="btn-row"><button class="btn" type="submit">সংরক্ষণ করুন</button>
      <button class="btn plain" type="button" id="dm-cancel">বাতিল</button></div>
      </form></div>`;
    document.body.appendChild(back);
    back.querySelector("#dm-cancel").onclick = () => back.remove();
    back.querySelector("#dm-form").onsubmit = async (ev) => {
      ev.preventDefault();
      const btn = ev.target.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
      const fd = new FormData(ev.target);
      try {
        await API.rpc("admin_save_donor", { p_token: store.admin.token, p: {
          id: donor.id || null, name: fd.get("name"),
          mobile: fd.get("mobile"), address: fd.get("address") } });
        back.remove(); onDone();
      } catch (e) {
        back.querySelector("#dm-msg").innerHTML = alertBox("error", e.message);
        btn.disabled = false; btn.textContent = "সংরক্ষণ করুন";
      }
    };
  }

  async function pageAdminDonors() {
    if (!adminGuard()) return;
    if (!moduleOn("donors")) { location.hash = "#/admin/students"; return; }
    if (!["muhtamim", "accountant"].includes(store.admin.role) && !hasDuty("donors")) {
      adminShell("donors", `<section class="card">${alertBox("error", "দাতা ও অনুদানের হিসাব দেখার অনুমতি শুধু মুহতামিম ও হিসাবরক্ষকের আছে।")}</section>`);
      return;
    }
    adminShell("donors", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      let donors = await API.rpc("admin_list_donors", { p_token: store.admin.token, p_search: "" });
      const donorOptions = () => `<option value="">— তালিকার বাইরে / সরাসরি নাম লিখুন —</option>` +
        donors.map((d) => `<option value="${d.id}">${esc(d.name)}${d.mobile ? " (" + esc(d.mobile) + ")" : ""}</option>`).join("");
      adminShell("donors", `
        <section class="card"><h2>অনুদান গ্রহণ করুন</h2>
          <p class="muted">যাকাতের টাকা আলাদা হিসাবে থাকে — সাধারণ হিসাবের সঙ্গে কখনো মেশে না।
          খাত ঠিকমতো বেছে নিন।</p>
          <div id="don-msg"></div>
          <form id="don-form">
            <label>দাতা (তালিকা থেকে)</label>
            <select name="donor_id" id="don-donor">${donorOptions()}</select>
            <label>অথবা সরাসরি নাম (তালিকায় না থাকলে; খালি রাখলে নাম প্রকাশে অনিচ্ছুক)</label>
            <input name="donor_name" id="don-name" placeholder="দাতার নাম">
            <div class="grid2">
              <div><label>খাত *</label><select name="fund" required>
                <option value="general">সাধারণ অনুদান</option>
                <option value="zakat">যাকাত</option>
                <option value="sadaqah">সদকা</option>
                <option value="lillah">লিল্লাহ</option>
              </select></div>
              <div><label>পরিমাণ (টাকা) *</label><input name="amount" type="number" min="1" step="any" required inputmode="decimal"></div>
              <div><label>তারিখ</label><input name="donated_on" type="date" value="${todayStr()}"></div>
              <div><label>মাধ্যম</label><select name="method">
                <option value="cash">ক্যাশ</option><option value="nagad">নগদ</option><option value="bkash">বিকাশ</option><option value="bank">ব্যাংক</option>
              </select></div>
            </div>
            <label>নোট (থাকলে)</label><input name="note">
            <div class="btn-row"><button class="btn" type="submit">অনুদান গ্রহণ করে রসিদ দিন</button></div>
          </form>
        </section>

        <section class="card">
          <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:10px">
            <h2 style="margin:0">দাতা / শুভাকাঙ্ক্ষী (<span id="donor-count">${donors.length}</span>)</h2>
            <button class="btn" id="add-donor">+ নতুন দাতা</button>
          </div>
          <label>খুঁজুন (নাম / মোবাইল)</label>
          <input id="donor-search" placeholder="লিখুন…">
          <div id="donor-msg"></div>
          <div class="table-scroll" style="margin-top:12px"><table class="list">
            <thead><tr><th>নাম</th><th>মোট অনুদান</th><th>এর মধ্যে যাকাত</th><th>শেষ অনুদান</th><th></th></tr></thead>
            <tbody id="donor-body"></tbody></table></div>
        </section>

        <section class="card"><h2>অনুদানের তালিকা</h2>
          <div class="grid2">
            <div><label>মাস</label><input type="month" id="don-month" value="${monthStr()}"></div>
            <div><label>খাত</label><select id="don-fund">
              <option value="">সব খাত</option><option value="zakat">যাকাত</option>
              <option value="sadaqah">সদকা</option><option value="lillah">লিল্লাহ</option>
              <option value="general">সাধারণ</option></select></div>
          </div>
          <div class="btn-row"><button class="btn plain small" id="don-all">সব সময়ের অনুদান দেখুন</button></div>
          <div id="don-list" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div>
        </section>

        ${moduleOn("reports") ? `<section class="card"><h2>অনুদান রিপোর্ট (খাত অনুযায়ী আলাদা)</h2>
          <label>বছর</label>
          <input type="number" id="don-year" value="${new Date().getFullYear()}" min="2000" max="2100" style="max-width:160px">
          <div id="don-report" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div>
        </section>` : ""}`);

      const renderDonors = (list) => {
        document.getElementById("donor-count").textContent = list.length;
        const body = document.getElementById("donor-body");
        body.innerHTML = list.length ? list.map((d) => `<tr>
          <td><span class="name-font">${esc(d.name)}</span>
            <br><span class="muted">${esc(d.mobile || "")}${d.address ? " · " + esc(d.address) : ""}</span></td>
          <td>${taka(d.total)}<br><span class="muted">${d.donation_count} বার</span></td>
          <td>${Number(d.zakat_total) > 0 ? taka(d.zakat_total) : "—"}</td>
          <td>${d.last_on ? bnDate(d.last_on) : "—"}</td>
          <td style="white-space:nowrap"><button class="btn plain small" data-donor-edit="${d.id}">সম্পাদনা</button>
          ${store.admin.role === "muhtamim" ? `<button class="btn danger small" data-donor-del="${d.id}">মুছুন</button>` : ""}</td></tr>`).join("")
          : `<tr><td colspan="5" class="muted">কোনো দাতা নেই।</td></tr>`;
        body.querySelectorAll("[data-donor-edit]").forEach((b) => b.onclick = () =>
          donorModal(donors.find((x) => x.id === b.dataset.donorEdit), reloadDonors));
        body.querySelectorAll("[data-donor-del]").forEach((b) => b.onclick = async () => {
          const d = donors.find((x) => x.id === b.dataset.donorDel);
          if (!confirm(`"${d.name}"-কে দাতা তালিকা থেকে মুছে ফেলবেন? আগের অনুদানের রেকর্ড মুছবে না।`)) return;
          try {
            await API.rpc("admin_delete_donor", { p_token: store.admin.token, p_id: d.id });
            reloadDonors();
          } catch (e) { document.getElementById("donor-msg").innerHTML = alertBox("error", e.message); }
        });
      };
      const reloadDonors = async () => {
        donors = await API.rpc("admin_list_donors", { p_token: store.admin.token, p_search: "" });
        document.getElementById("don-donor").innerHTML = donorOptions();
        renderDonors(donors);
      };
      renderDonors(donors);
      document.getElementById("add-donor").onclick = () => donorModal(null, reloadDonors);
      let searchTimer, donorSeq = 0;
      document.getElementById("donor-search").oninput = (e) => {
        clearTimeout(searchTimer);
        const seq = ++donorSeq;
        searchTimer = setTimeout(async () => {
          try {
            const rows = await API.rpc("admin_list_donors",
              { p_token: store.admin.token, p_search: e.target.value.trim() });
            if (seq === donorSeq) renderDonors(rows);
          } catch (err) { if (seq === donorSeq) document.getElementById("donor-msg").innerHTML = alertBox("error", err.message); }
        }, 350);
      };
      document.getElementById("don-donor").onchange = (e) => {
        document.getElementById("don-name").disabled = Boolean(e.target.value);
      };

      const loadDonations = async () => {
        const el = document.getElementById("don-list");
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const rows = await API.rpc("admin_list_donations", {
            p_token: store.admin.token,
            p_month: document.getElementById("don-month").value || "",
            p_fund: document.getElementById("don-fund").value });
          const byFund = {};
          rows.forEach((r) => { byFund[r.fund] = (byFund[r.fund] || 0) + Number(r.amount); });
          el.innerHTML = `
            ${rows.length ? `<p class="muted">${rows.length}টি অনুদান ·
              ${Object.keys(FUND).filter((f) => byFund[f]).map((f) =>
                `${FUND[f]}: <strong>${taka(byFund[f])}</strong>`).join(" · ")}</p>
            <div class="table-scroll"><table class="list">
              <thead><tr><th>তারিখ</th><th>দাতা</th><th>খাত</th><th>পরিমাণ</th><th>রসিদ</th><th></th></tr></thead>
              <tbody>${rows.map((r) => `<tr>
                <td>${bnDate(r.donated_on)}</td>
                <td><span class="name-font">${esc(r.donor_name)}</span>
                  ${r.note ? `<br><span class="muted">${esc(r.note)}</span>` : ""}</td>
                <td><span class="badge fund-${r.fund}">${FUND[r.fund] || r.fund}</span></td>
                <td>${taka(r.amount)}<br><span class="muted">${METHOD[r.method] || r.method}</span></td>
                <td>${esc(r.receipt_no || "—")}</td>
                <td>${store.admin.role === "muhtamim" ? `<button class="btn danger small" data-don-del="${r.id}">মুছুন</button>` : ""}</td>
              </tr>`).join("")}</tbody></table></div>`
            : `<p class="muted">এই সময়ে কোনো অনুদান নেই।</p>`}`;
          el.querySelectorAll("[data-don-del]").forEach((b) => b.onclick = async () => {
            if (!confirm("এই অনুদানটা মুছে ফেলবেন? হিসাব থেকে বাদ যাবে।")) return;
            try {
              await API.rpc("admin_delete_donation", { p_token: store.admin.token, p_id: b.dataset.donDel });
              loadDonations(); reloadDonors(); loadReport();
            } catch (e) { el.innerHTML = alertBox("error", e.message); }
          });
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("don-month").onchange = loadDonations;
      document.getElementById("don-fund").onchange = loadDonations;
      document.getElementById("don-all").onclick = () => {
        document.getElementById("don-month").value = ""; loadDonations();
      };

      const loadReport = async () => {
        const el = document.getElementById("don-report");
        if (!el) return;
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const year = Number(document.getElementById("don-year").value) || new Date().getFullYear();
          const r = await API.rpc("admin_donation_report", { p_token: store.admin.token, p_year: year });
          el.innerHTML = `<div class="table-scroll"><table class="list">
            <thead><tr><th>মাস</th><th>যাকাত</th><th>সদকা</th><th>লিল্লাহ</th><th>সাধারণ</th></tr></thead>
            <tbody>
            ${r.months.map((m) => `<tr><td>${MONTH_BN[m.month - 1]}</td>
              <td>${Number(m.zakat) ? taka(m.zakat) : "—"}</td>
              <td>${Number(m.sadaqah) ? taka(m.sadaqah) : "—"}</td>
              <td>${Number(m.lillah) ? taka(m.lillah) : "—"}</td>
              <td>${Number(m.general) ? taka(m.general) : "—"}</td></tr>`).join("")}
            <tr class="total-row"><td>বছরের মোট (${r.totals.count}টি)</td>
              <td>${taka(r.totals.zakat)}</td><td>${taka(r.totals.sadaqah)}</td>
              <td>${taka(r.totals.lillah)}</td><td>${taka(r.totals.general)}</td></tr>
            </tbody></table></div>
            <p class="muted">যাকাত আলাদা কলামে রাখা হয়েছে — অন্য খাতের সঙ্গে যোগ করা হয়নি।</p>`;
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      if (moduleOn("reports")) {
        document.getElementById("don-year").onchange = loadReport;
        loadReport();
      }

      document.getElementById("don-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = ev.target.querySelector("button[type=submit]");
        const msg = document.getElementById("don-msg");
        btn.disabled = true; btn.textContent = "গ্রহণ হচ্ছে…"; msg.innerHTML = "";
        try {
          const r = await API.rpc("admin_record_donation", { p_token: store.admin.token, p: {
            donor_id: fd.get("donor_id") || null, donor_name: fd.get("donor_name") || "",
            fund: fd.get("fund"), amount: fd.get("amount"),
            donated_on: fd.get("donated_on") || null, method: fd.get("method"),
            note: fd.get("note") || "" } });
          msg.innerHTML = alertBox("ok",
            `অনুদান গ্রহণ হয়েছে। রসিদ নম্বর: ${r.receipt_no} · খাত: ${FUND[r.fund]} · ${taka(r.amount)}।`);
          donationReceiptModal(r);
          ev.target.querySelector("[name=amount]").value = "";
          ev.target.querySelector("[name=note]").value = "";
          loadDonations(); reloadDonors(); loadReport();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "অনুদান গ্রহণ করে রসিদ দিন"; }
      };

      loadDonations();
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: আয়-ব্যয় ----------
  async function pageAdminAccounts() {
    if (!adminGuard()) return;
    if (!moduleOn("accounts")) { location.hash = "#/admin/students"; return; }
    if (!["muhtamim", "accountant"].includes(store.admin.role) && !hasDuty("accounts")) {
      adminShell("accounts", `<section class="card">${alertBox("error", "আয়-ব্যয়ের হিসাব দেখার অনুমতি শুধু মুহতামিম ও হিসাবরক্ষকের আছে।")}</section>`);
      return;
    }
    adminShell("accounts", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      let cats = { income: [], expense: [] };
      const loadCats = async () => {
        const [inc, exp] = await Promise.all([
          API.rpc("admin_list_categories", { p_token: store.admin.token, p_kind: "income" }),
          API.rpc("admin_list_categories", { p_token: store.admin.token, p_kind: "expense" }),
        ]);
        cats = { income: inc, expense: exp };
      };
      await loadCats();
      adminShell("accounts", `
        <section class="card"><h2>নগদ ব্যালান্স</h2>
          <div id="acc-summary"><div class="spinner">লোড হচ্ছে…</div></div>
          <p class="muted">সাধারণ ব্যালান্স = শুরুর ব্যালান্স + ফি + যাকাত ছাড়া অনুদান + ম্যানুয়াল আয় − সাধারণ ব্যয়।
          যাকাতের ব্যালান্স সম্পূর্ণ আলাদা।
          ${store.admin.role === "muhtamim" ? `শুরুর ব্যালান্স বদলাতে <a href="#/admin/settings">সেটিংসে যান</a>।` : ""}</p>
        </section>

        <section class="card"><h2 id="led-form-title">আয় / ব্যয় লিখুন</h2>
          <p class="muted">এখানে শুধু হাতে লেখা আয়-ব্যয় লিখুন। ফি পরিশোধ, অনুদান ও শিক্ষক বেতন এখানে আবার লিখবেন না —
          রিপোর্টে সেগুলো আলাদা লাইনে নিজে থেকে যোগ হয়, নইলে দ্বিগুণ গণনা হবে।</p>
          <div id="led-msg"></div>
          <form id="led-form">
            <input type="hidden" name="id">
            <div class="grid2">
              <div><label>ধরন *</label><select name="kind" id="led-kind">
                <option value="expense">ব্যয়</option><option value="income">আয়</option>
              </select></div>
              <div><label>ক্যাটাগরি</label><select name="category_id" id="led-cat"></select></div>
              <div><label>বিবরণ *</label><input name="title" required placeholder="যেমন: বাজার খরচ"></div>
              <div><label>পরিমাণ (টাকা) *</label><input name="amount" type="number" min="1" step="any" required inputmode="decimal"></div>
              <div><label>তারিখ</label><input name="entry_date" type="date" value="${todayStr()}"></div>
              <div id="led-fund-wrap"><label>তহবিল</label><select name="fund" id="led-fund">
                <option value="general">সাধারণ তহবিল</option>
                <option value="zakat">যাকাত তহবিল থেকে</option>
              </select></div>
            </div>
            <label>নোট (থাকলে)</label><input name="note">
            <div class="btn-row"><button class="btn" type="submit" id="led-submit">সংরক্ষণ করুন</button>
            <button class="btn plain" type="button" id="led-cancel" style="display:none">সম্পাদনা বাতিল</button></div>
          </form>
        </section>

        <section class="card"><h2>মাসের এন্ট্রি</h2>
          <label>মাস</label>
          <input type="month" id="acc-month" value="${monthStr()}" style="max-width:220px">
          <div id="led-list" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div>
        </section>

        ${moduleOn("reports") ? `<section class="card"><h2>মাসিক আয়-ব্যয় রিপোর্ট</h2>
          <div id="acc-report"><div class="spinner">লোড হচ্ছে…</div></div>
        </section>` : ""}

        <section class="card"><h2>ক্যাটাগরি</h2>
          <p class="muted">নিজের মতো করে ক্যাটাগরি বানান — যেভাবে বানাবেন, সেই ক্রমেই থাকবে।</p>
          <div id="cat-msg"></div>
          <div class="grid2">
            <div><h3>আয়ের ক্যাটাগরি</h3><div id="cat-income"></div>
              <form class="cat-form" data-kind="income">
                <label>নতুন আয়ের ক্যাটাগরি</label>
                <input name="name" required placeholder="যেমন: দোকান ভাড়া">
                <div class="btn-row"><button class="btn small" type="submit">যোগ করুন</button></div>
              </form></div>
            <div><h3>ব্যয়ের ক্যাটাগরি</h3><div id="cat-expense"></div>
              <form class="cat-form" data-kind="expense">
                <label>নতুন ব্যয়ের ক্যাটাগরি</label>
                <input name="name" required placeholder="যেমন: বেতন">
                <div class="btn-row"><button class="btn small" type="submit">যোগ করুন</button></div>
              </form></div>
          </div>
        </section>`);

      const month = () => document.getElementById("acc-month").value || monthStr();
      const catOptions = (kind, sel) => `<option value="">— ক্যাটাগরি ছাড়া —</option>` +
        cats[kind].map((c) => `<option value="${c.id}" ${c.id === sel ? "selected" : ""}>${esc(c.name)}</option>`).join("");
      const refreshCatSelect = (sel) => {
        const kind = document.getElementById("led-kind").value;
        document.getElementById("led-cat").innerHTML = catOptions(kind, sel);
        document.getElementById("led-fund-wrap").style.display = kind === "expense" ? "" : "none";
      };
      document.getElementById("led-kind").onchange = () => refreshCatSelect();
      refreshCatSelect();

      const renderCats = () => {
        for (const kind of ["income", "expense"]) {
          const el = document.getElementById("cat-" + kind);
          el.innerHTML = cats[kind].length ? cats[kind].map((c) => `
            <div class="switch-row"><span class="name-font">${esc(c.name)}</span>
            <span><button class="btn plain small" data-cat-edit="${c.id}" data-kind="${kind}">সম্পাদনা</button>
            <button class="btn danger small" data-cat-del="${c.id}">মুছুন</button></span></div>`).join("")
            : `<p class="muted">এখনো কোনো ক্যাটাগরি বানানো হয়নি।</p>`;
        }
        document.querySelectorAll("[data-cat-edit]").forEach((b) => b.onclick = async () => {
          const c = cats[b.dataset.kind].find((x) => x.id === b.dataset.catEdit);
          const name = prompt("ক্যাটাগরির নাম:", c.name); if (name === null) return;
          try {
            await API.rpc("admin_save_category", { p_token: store.admin.token,
              p: { id: c.id, kind: b.dataset.kind, name } });
            await loadCats(); renderCats(); refreshCatSelect(); loadEntries();
          } catch (e) { document.getElementById("cat-msg").innerHTML = alertBox("error", e.message); }
        });
        document.querySelectorAll("[data-cat-del]").forEach((b) => b.onclick = async () => {
          if (!confirm("ক্যাটাগরিটা মুছে ফেলবেন? আগের এন্ট্রি মুছবে না, নামটা এন্ট্রিতে থেকে যাবে।")) return;
          try {
            await API.rpc("admin_delete_category", { p_token: store.admin.token, p_id: b.dataset.catDel });
            await loadCats(); renderCats(); refreshCatSelect();
          } catch (e) { document.getElementById("cat-msg").innerHTML = alertBox("error", e.message); }
        });
      };
      renderCats();
      document.querySelectorAll(".cat-form").forEach((form) => form.onsubmit = async (ev) => {
        ev.preventDefault();
        const btn = form.querySelector("button[type=submit]");
        btn.disabled = true;
        try {
          await API.rpc("admin_save_category", { p_token: store.admin.token,
            p: { kind: form.dataset.kind, name: new FormData(form).get("name") } });
          form.reset();
          document.getElementById("cat-msg").innerHTML = alertBox("ok", "ক্যাটাগরি যোগ হয়েছে।");
          await loadCats(); renderCats(); refreshCatSelect();
        } catch (e) { document.getElementById("cat-msg").innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; }
      });

      const loadSummary = async () => {
        const el = document.getElementById("acc-summary");
        try {
          const r = await API.rpc("admin_accounts_summary",
            { p_token: store.admin.token, p_month: month() });
          el.innerHTML = `
            <div class="stat-grid">
              <div class="stat"><strong>${taka(r.cash_balance)}</strong><span>সাধারণ নগদ ব্যালান্স</span></div>
              <div class="stat zakat-stat"><strong>${taka(r.zakat_balance)}</strong><span>যাকাত ব্যালান্স (আলাদা)</span></div>
              <div class="stat"><strong>${taka(r.month_general_net)}</strong><span>এই মাসের সাধারণ আয় − ব্যয়</span></div>
            </div>
            <p class="muted" style="margin-top:10px">শুরুর ব্যালান্স: সাধারণ ${taka(r.opening_balance)} ·
            যাকাত ${taka(r.opening_zakat_balance)} ·
            এই মাসে আয় ${taka(r.month_general_income)} (ফি ${taka(r.month_fee_income)},
            অনুদান ${taka(r.month_donation_other)}, ম্যানুয়াল ${taka(r.month_manual_income)}),
            ব্যয় ${taka(r.month_expense)} (ম্যানুয়াল ${taka(r.month_manual_expense ?? r.month_expense)},
            শিক্ষক বেতন ${taka(r.month_salary_expense || 0)}) ·
            যাকাত এসেছে ${taka(r.month_zakat_donation)}, যাকাত থেকে ব্যয় ${taka(r.month_zakat_expense)}।</p>`;
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };

      const loadEntries = async () => {
        const el = document.getElementById("led-list");
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const rows = await API.rpc("admin_list_ledger",
            { p_token: store.admin.token, p_month: month() });
          el.innerHTML = rows.length ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>তারিখ</th><th>বিবরণ</th><th>ধরন</th><th>পরিমাণ</th><th></th></tr></thead>
            <tbody>${rows.map((r) => `<tr>
              <td>${bnDate(r.entry_date)}</td>
              <td><span class="name-font">${esc(r.title)}</span>
                ${r.category_name ? `<br><span class="muted">${esc(r.category_name)}</span>` : ""}
                ${r.note ? `<br><span class="muted">${esc(r.note)}</span>` : ""}</td>
              <td>${r.kind === "income" ? `<span class="badge">আয়</span>`
                    : r.fund === "zakat" ? `<span class="badge fund-zakat">ব্যয় (যাকাত)</span>`
                    : `<span class="badge off">ব্যয়</span>`}</td>
              <td>${taka(r.amount)}</td>
              <td style="white-space:nowrap"><button class="btn plain small" data-led-edit="${r.id}">সম্পাদনা</button>
              ${store.admin.role === "muhtamim" ? `<button class="btn danger small" data-led-del="${r.id}">মুছুন</button>` : ""}</td>
            </tr>`).join("")}</tbody></table></div>`
            : `<p class="muted">এই মাসে কোনো ম্যানুয়াল এন্ট্রি নেই।</p>`;
          el.querySelectorAll("[data-led-edit]").forEach((b) => b.onclick = () => {
            const r = rows.find((x) => x.id === b.dataset.ledEdit);
            const form = document.getElementById("led-form");
            form.querySelector("[name=id]").value = r.id;
            document.getElementById("led-kind").value = r.kind;
            refreshCatSelect(r.category_id);
            form.querySelector("[name=title]").value = r.title;
            form.amount.value = r.amount;
            form.entry_date.value = r.entry_date;
            document.getElementById("led-fund").value = r.fund || "general";
            form.note.value = r.note || "";
            document.getElementById("led-form-title").textContent = "এন্ট্রি সম্পাদনা";
            document.getElementById("led-submit").textContent = "হালনাগাদ করুন";
            document.getElementById("led-cancel").style.display = "";
            form.scrollIntoView({ behavior: "smooth" });
          });
          el.querySelectorAll("[data-led-del]").forEach((b) => b.onclick = async () => {
            if (!confirm("এই এন্ট্রিটা মুছে ফেলবেন? ব্যালান্স বদলে যাবে।")) return;
            try {
              await API.rpc("admin_delete_ledger", { p_token: store.admin.token, p_id: b.dataset.ledDel });
              loadEntries(); loadSummary(); loadReport();
            } catch (e) { el.innerHTML = alertBox("error", e.message); }
          });
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };

      const loadReport = async () => {
        const el = document.getElementById("acc-report");
        if (!el) return;
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const r = await API.rpc("admin_accounts_report",
            { p_token: store.admin.token, p_month: month() });
          const donOther = Number(r.donations.sadaqah) + Number(r.donations.lillah) +
            Number(r.donations.general);
          const totalIncome = Number(r.fee_income) + donOther + Number(r.manual_income);
          const net = totalIncome - Number(r.expense);
          const zakatNet = Number(r.donations.zakat) - Number(r.zakat_expense);
          const catRows = (list) => list.map((c) =>
            `<tr><td style="padding-left:24px">${esc(c.category_name)} <span class="muted">(${c.count}টি)</span></td><td>${taka(c.total)}</td></tr>`).join("");
          el.innerHTML = `
            <div class="table-scroll"><table class="list">
              <tbody>
              <tr class="total-row"><td>সাধারণ আয়</td><td></td></tr>
              <tr><td style="padding-left:24px">ফি পরিশোধ থেকে</td><td>${taka(r.fee_income)}</td></tr>
              <tr><td style="padding-left:24px">সদকা অনুদান</td><td>${taka(r.donations.sadaqah)}</td></tr>
              <tr><td style="padding-left:24px">লিল্লাহ অনুদান</td><td>${taka(r.donations.lillah)}</td></tr>
              <tr><td style="padding-left:24px">সাধারণ অনুদান</td><td>${taka(r.donations.general)}</td></tr>
              <tr><td style="padding-left:24px">ম্যানুয়াল আয়</td><td>${taka(r.manual_income)}</td></tr>
              ${catRows(r.income_categories)}
              <tr class="total-row"><td>মোট সাধারণ আয়</td><td>${taka(totalIncome)}</td></tr>
              <tr class="total-row"><td>সাধারণ ব্যয়</td><td>${taka(r.expense)}</td></tr>
              <tr><td style="padding-left:24px">শিক্ষক বেতন</td><td>${taka(r.salary_expense || 0)}</td></tr>
              <tr><td style="padding-left:24px">ম্যানুয়াল ব্যয়</td><td>${taka(r.manual_expense ?? r.expense)}</td></tr>
              ${catRows(r.expense_categories)}
              <tr class="total-row"><td>এই মাসের সাধারণ আয় − ব্যয়</td><td>${taka(net)}</td></tr>
              </tbody></table></div>
            <div class="sub-box zakat-box" style="margin-top:14px">
              <h3>যাকাত তহবিল (সম্পূর্ণ আলাদা হিসাব)</h3>
              <div class="table-scroll"><table class="list"><tbody>
                <tr><td>যাকাত অনুদান এসেছে</td><td>${taka(r.donations.zakat)}</td></tr>
                <tr><td>যাকাত তহবিল থেকে ব্যয়</td><td>${taka(r.zakat_expense)}</td></tr>
                ${catRows(r.zakat_expense_categories)}
                <tr class="total-row"><td>এই মাসের যাকাত আয় − ব্যয়</td><td>${taka(zakatNet)}</td></tr>
              </tbody></table></div>
              <p class="muted">যাকাতের টাকা সাধারণ আয়ের সঙ্গে যোগ করা হয়নি।</p>
            </div>`;
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };

      const resetLedForm = () => {
        const form = document.getElementById("led-form");
        form.reset();
        form.querySelector("[name=id]").value = "";
        form.entry_date.value = todayStr();
        refreshCatSelect();
        document.getElementById("led-form-title").textContent = "আয় / ব্যয় লিখুন";
        document.getElementById("led-submit").textContent = "সংরক্ষণ করুন";
        document.getElementById("led-cancel").style.display = "none";
      };
      document.getElementById("led-cancel").onclick = resetLedForm;
      document.getElementById("led-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = document.getElementById("led-submit");
        const msg = document.getElementById("led-msg");
        const editing = Boolean(fd.get("id"));
        btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…"; msg.innerHTML = "";
        try {
          await API.rpc("admin_save_ledger", { p_token: store.admin.token, p: {
            id: fd.get("id") || null, kind: fd.get("kind"),
            category_id: fd.get("category_id") || null, title: fd.get("title"),
            amount: fd.get("amount"), entry_date: fd.get("entry_date") || null,
            fund: fd.get("kind") === "expense" ? fd.get("fund") : "general",
            note: fd.get("note") || "" } });
          msg.innerHTML = alertBox("ok", editing ? "এন্ট্রি হালনাগাদ হয়েছে।" : "এন্ট্রি সংরক্ষণ হয়েছে।");
          resetLedForm();
          loadEntries(); loadSummary(); loadReport();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; }
      };
      document.getElementById("acc-month").onchange = () => {
        loadSummary(); loadEntries(); loadReport();
      };

      loadSummary(); loadEntries(); loadReport();
    } catch (e) { adminError(e); }
  }

  // ---------- ধাপ ৪: মার্কশিট ও সার্টিফিকেট ----------
  function printDoc(title, innerHtml) {
    const w = window.open("", "_blank");
    if (!w) { alert("ছাপার জানালা খুলছে না। ব্রাউজারে পপ-আপ অনুমতি দিন।"); return; }
    const base = location.origin + "/";
    w.document.write(`<!DOCTYPE html><html lang="bn"><head><meta charset="utf-8">
      <title>${esc(title)}</title>
      <style>
      @font-face{font-family:"Kalpurush";src:url("${base}fonts/kalpurush.ttf")}
      @font-face{font-family:"Hind Siliguri";src:url("${base}fonts/HindSiliguri-Regular.ttf")}
      @font-face{font-family:"Hind Siliguri";src:url("${base}fonts/HindSiliguri-Bold.ttf");font-weight:700}
      body{font-family:"Hind Siliguri",sans-serif;max-width:760px;margin:24px auto;padding:0 16px;color:#1c2420;line-height:1.6}
      h1,h2,h3,.name-font{font-family:"Kalpurush","Hind Siliguri",sans-serif}
      table{width:100%;border-collapse:collapse}th,td{padding:8px;border:1px solid #cfd8d1;text-align:left}
      .muted{color:#5c6a62}.sheet-head{text-align:center;border-bottom:3px double #0b5d3b;padding-bottom:10px}
      .sheet-head img{width:72px;height:72px;object-fit:contain}
      .cert{border:3px double #0b5d3b;border-radius:12px;padding:28px;text-align:center}
      .sign-row{display:flex;justify-content:space-between;gap:20px;margin-top:56px}
      .sign-row div{border-top:1px solid #1c2420;padding-top:6px;min-width:160px;text-align:center}
      @media print{body{margin:0}}
      </style></head><body>${innerHtml}
      <script>window.onload=function(){window.print()}<\/script></body></html>`);
    w.document.close();
  }

  function sheetHeadHtml(s) {
    return `<div class="sheet-head">
      ${s.logo_data ? `<img src="${esc(safeImgUrl(s.logo_data))}" alt="" style="width:72px;height:72px;object-fit:contain">` : ""}
      <h1 style="margin:4px 0">${esc(s.name || (isSchool() ? "বিদ্যালয়" : "মাদ্রাসা"))}</h1>
      ${s.slogan ? `<p style="margin:0">${esc(s.slogan)}</p>` : ""}
      ${(s.address || s.phone) ? `<p class="muted" style="margin:2px 0">${esc(s.address || "")}${s.address && s.phone ? " · " : ""}${esc(s.phone || "")}</p>` : ""}
    </div>`;
  }
  const signRowHtml = `<div class="sign-row" style="display:flex;justify-content:space-between;gap:20px;margin-top:56px">
      <div style="border-top:1px solid #1c2420;padding-top:6px;min-width:150px;text-align:center">শ্রেণি শিক্ষক</div>
      <div style="border-top:1px solid #1c2420;padding-top:6px;min-width:150px;text-align:center">${isSchool() ? "প্রধান শিক্ষক" : "মুহতামিম"}</div></div>`;

  function marksheetHtml(d) {
    const st = d.student, ex = d.exam;
    return `${sheetHeadHtml(d.settings)}
      <h2 style="text-align:center">নম্বরপত্র (মার্কশিট)</h2>
      <p style="text-align:center;margin:0"><strong>${esc(ex.name)}</strong>${ex.exam_date ? " · " + bnDate(ex.exam_date) : ""}</p>
      <table class="list" style="margin-top:14px"><tbody>
        <tr><td>ছাত্রের নাম</td><td><span class="name-font" style="font-size:1.1rem">${esc(st.name)}</span></td>
            <td>জামাত</td><td>${esc(st.class_name || ex.class_name || "—")}</td></tr>
        <tr><td>রোল</td><td>${esc(st.roll_no || "—")}</td>
            <td>আইডি নম্বর</td><td>${esc(st.student_code || "—")}</td></tr>
        ${st.father_name ? `<tr><td>পিতার নাম</td><td colspan="3">${esc(st.father_name)}</td></tr>` : ""}
      </tbody></table>
      <div class="table-scroll" style="margin-top:14px"><table class="list">
        <thead><tr><th>বিষয়</th><th>পূর্ণমান</th><th>প্রাপ্ত নম্বর</th></tr></thead>
        <tbody>
        ${d.subjects.map((s) => `<tr><td>${esc(s.subject)}</td><td>${bnNum(s.full_marks)}</td>
          <td>${s.obtained == null ? "—" : bnNum(s.obtained)}</td></tr>`).join("")}
        <tr class="total-row"><td>মোট</td><td>${bnNum(d.full_total)}</td><td>${bnNum(d.total)}</td></tr>
        </tbody></table></div>
      <div class="stat-grid" style="margin-top:14px">
        <div class="stat"><strong>${d.percent == null ? "—" : bnNum(d.percent) + "%"}</strong><span>শতকরা</span></div>
        <div class="stat"><strong>${esc(d.grade || "—")}</strong><span>গ্রেড</span></div>
        <div class="stat"><strong>${d.merit == null ? "—" : bnNum(d.merit)}</strong><span>মেধাক্রম (জামাতে ${bnNum(d.class_students)} জনের মধ্যে)</span></div>
      </div>
      <p class="muted" style="margin-top:10px">${GRADE_RULE}</p>
      ${signRowHtml}`;
  }

  function certificateHtml(d) {
    const st = d.student, ex = d.exam;
    return `<div class="cert" style="border:3px double #0b5d3b;border-radius:12px;padding:28px;text-align:center">
      ${sheetHeadHtml(d.settings)}
      <h2 style="font-size:1.8rem;margin:18px 0 6px">সার্টিফিকেট</h2>
      <p>এই মর্মে প্রত্যয়ন করা যাচ্ছে যে,</p>
      <p class="name-font" style="font-size:1.6rem;margin:8px 0">${esc(st.name)}</p>
      <p>${esc(st.class_name || ex.class_name || "")} জামাতের ছাত্র${st.roll_no ? " (রোল: " + esc(st.roll_no) + ")" : ""}
      ${ex.exam_date ? bnDate(ex.exam_date) + " তারিখে অনুষ্ঠিত " : ""}<strong>${esc(ex.name)}</strong>-এ অংশগ্রহণ করেছে
      ${d.grade ? `এবং <strong>${esc(d.grade)}</strong> গ্রেড${d.merit ? `সহ জামাতে <strong>${bnNum(d.merit)}</strong>তম মেধাক্রম` : ""} অর্জন করেছে` : ""}।</p>
      <p>আমরা তার উজ্জ্বল ভবিষ্যৎ ও দীনের খেদমতে কবুলিয়াতের জন্য দোয়া করি।</p>
      <p class="muted" style="text-align:left;margin-top:24px">তারিখ: ${bnDate(todayStr())}</p>
      ${signRowHtml}
    </div>`;
  }

  function sheetModal(d, kind) {
    const isCert = kind === "certificate";
    const back = document.createElement("div");
    back.className = "modal-back";
    back.innerHTML = `<div class="modal" style="max-width:780px">
      <div id="sheet-box">${isCert ? certificateHtml(d) : marksheetHtml(d)}</div>
      <div class="btn-row">
        <button class="btn" id="sheet-print">${isCert ? "সার্টিফিকেট ছাপুন" : "মার্কশিট ছাপুন"}</button>
        <button class="btn plain" id="sheet-close">বন্ধ করুন</button>
      </div></div>`;
    document.body.appendChild(back);
    back.querySelector("#sheet-close").onclick = () => back.remove();
    back.querySelector("#sheet-print").onclick = () =>
      printDoc((isCert ? "সার্টিফিকেট — " : "মার্কশিট — ") + d.student.name,
               back.querySelector("#sheet-box").innerHTML);
  }

  // ---------- অ্যাডমিন: পরীক্ষা ও ফলাফল ----------
  async function pageAdminExams(mode) {
    mode = mode === "results" ? "results" : "exams"; // step69: পরীক্ষা/ফলাফল আলাদা point
    const isResults = mode === "results";
    if (!adminGuard()) return;
    if (!moduleOn("exams")) { location.hash = "#/admin/students"; return; }
    if (accountantDutyBlock(mode, "exams", "পরীক্ষা ও ফলাফল")) return;
    adminShell(mode, `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const classes = await API.rpc("admin_list_classes", { p_token: store.admin.token });
      const canWrite = ["muhtamim", "teacher"].includes(store.admin.role)
        || hasDuty("exams");
      const isMuhtamim = store.admin.role === "muhtamim";
      adminShell(mode, `
        <section class="card"><h2>${isResults ? "ফলাফল" : "পরীক্ষা"}</h2>
          <p class="muted">${isResults ? GRADE_RULE + "<br>" : ""}${isResults
            ? (canWrite ? "নম্বর বসানো, ফলাফল প্রকাশ, মেধাক্রম ও মার্কশিট এখানে। পরীক্ষা ও রুটিন বানাতে ‘পরীক্ষা’ point-এ যান।"
              : "আপনার ভূমিকায় (হিসাবরক্ষক) শুধু ফলাফল দেখা যাবে।")
            : (canWrite ? "পরীক্ষা তৈরি, বিষয় ও পরীক্ষার রুটিন (তারিখ/সময়) এখানে। নম্বর ও ফলাফল ‘ফলাফল’ point-এ।"
              : "পরীক্ষা ও রুটিন দেখা যাবে; বানান মুহতামিম ও শিক্ষক।")}</p>
          <div id="exam-msg"></div>
          ${canWrite && !isResults ? `<form id="exam-form"><input type="hidden" name="id">
            <div class="grid2">
              <div><label>পরীক্ষার নাম</label><input name="name" required placeholder="যেমন: প্রথম সাময়িক পরীক্ষা"></div>
              <div><label>জামাত</label><select name="class_id" required>${classOptions(classes)}</select></div>
              <div><label>পরীক্ষার তারিখ</label><input name="exam_date" type="date"></div>
            </div>
            <div class="btn-row"><button class="btn" type="submit" id="exam-submit">পরীক্ষা তৈরি করুন</button>
            <button class="btn plain" type="button" id="exam-cancel" style="display:none">বাতিল</button></div>
          </form>` : ""}
          <label>জামাত অনুযায়ী দেখুন</label>
          <select id="exam-filter">${classOptions(classes, "", "সব জামাত")}</select>
          <div id="exam-list" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div>
        </section>
        <div id="exam-detail"></div>`);
      const msg = document.getElementById("exam-msg");
      let exams = [];
      let current = null; // admin_exam_results-এর ফলাফল

      const loadList = async () => {
        const el = document.getElementById("exam-list");
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          exams = await API.rpc("admin_list_exams", {
            p_token: store.admin.token,
            p_class_id: document.getElementById("exam-filter").value || null });
          el.innerHTML = exams.length ? exams.map((e) => `
            <div class="switch-row"><span><span class="name-font">${esc(e.name)}</span>
              <span class="muted"> · ${esc(e.class_name || "জামাত নেই")}${e.exam_date ? " · " + bnDate(e.exam_date) : ""}
              · বিষয়: ${bnNum(e.subject_count)}টি · পূর্ণমান মোট: ${bnNum(e.full_total)}</span>
              ${e.is_published === false
                ? `<span class="badge warn">ফলাফল প্রকাশ হয়নি</span>`
                : `<span class="badge">ফলাফল প্রকাশিত</span>`}</span>
              <span style="white-space:nowrap">
                ${canWrite && isResults ? `<button class="btn plain small" data-publish="${e.id}">${e.is_published === false ? "ফলাফল পাবলিশ করুন" : "প্রকাশ বন্ধ করুন"}</button>` : ""}
                <button class="btn small" data-open="${e.id}">${isResults ? "ফলাফল খুলুন" : "রুটিন খুলুন"}</button>
                ${canWrite && !isResults ? `<button class="btn plain small" data-edit-exam="${e.id}">সম্পাদনা</button>` : ""}
                ${isMuhtamim && !isResults ? `<button class="btn danger small" data-del-exam="${e.id}">মুছুন</button>` : ""}
              </span></div>`).join("")
            : `<p class="muted">এখনো কোনো পরীক্ষা তৈরি হয়নি।</p>`;
          el.querySelectorAll("[data-open]").forEach((b) => b.onclick = () => loadDetail(b.dataset.open));
          el.querySelectorAll("[data-publish]").forEach((b) => b.onclick = async () => {
            const e = exams.find((x) => x.id === b.dataset.publish);
            const next = e.is_published === false;
            if (!confirm(next
              ? `"${e.name}"-এর ফলাফল পাবলিশ করবেন? অভিভাবকরা তখন ফলাফল দেখতে পাবেন।`
              : `"${e.name}"-এর ফলাফল প্রকাশ বন্ধ করবেন? অভিভাবকরা আর দেখতে পাবেন না।`)) return;
            b.disabled = true;
            try {
              await API.rpc("admin_publish_exam", { p_token: store.admin.token,
                p_exam_id: e.id, p_published: next });
              msg.innerHTML = alertBox("ok", next
                ? "ফলাফল পাবলিশ হয়েছে। অভিভাবকরা এখন দেখতে পাবেন।"
                : "ফলাফল প্রকাশ বন্ধ হয়েছে।");
              loadList();
              if (current && current.exam && current.exam.id === e.id) loadDetail(e.id);
            } catch (err) {
              msg.innerHTML = alertBox("error", err.message);
              b.disabled = false;
            }
          });
          el.querySelectorAll("[data-edit-exam]").forEach((b) => b.onclick = () => {
            const e = exams.find((x) => x.id === b.dataset.editExam);
            const form = document.getElementById("exam-form");
            form.id.value = e.id; form.name.value = e.name;
            form.class_id.value = e.class_id || ""; form.exam_date.value = e.exam_date || "";
            document.getElementById("exam-submit").textContent = "পরীক্ষা হালনাগাদ করুন";
            document.getElementById("exam-cancel").style.display = "";
            window.scrollTo(0, 0);
          });
          el.querySelectorAll("[data-del-exam]").forEach((b) => b.onclick = async () => {
            const e = exams.find((x) => x.id === b.dataset.delExam);
            if (!confirm(`"${e.name}" পরীক্ষাটা মুছে ফেলবেন? বিষয় ও সব নম্বরও মুছে যাবে।`)) return;
            try {
              await API.rpc("admin_delete_exam", { p_token: store.admin.token, p_id: e.id });
              document.getElementById("exam-detail").innerHTML = "";
              msg.innerHTML = alertBox("ok", "পরীক্ষা মুছে ফেলা হয়েছে।");
              loadList();
            } catch (err) { msg.innerHTML = alertBox("error", err.message); }
          });
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };

      const loadDetail = async (examId) => {
        const box = document.getElementById("exam-detail");
        box.innerHTML = `<section class="card"><div class="spinner">লোড হচ্ছে…</div></section>`;
        try {
          current = await API.rpc("admin_exam_results", { p_token: store.admin.token, p_exam_id: examId });
          renderDetail();
          box.scrollIntoView({ behavior: "smooth" });
        } catch (e) { box.innerHTML = `<section class="card">${alertBox("error", e.message)}</section>`; }
      };

      const renderDetail = () => {
        const box = document.getElementById("exam-detail");
        const ex = current.exam, subs = current.subjects, studs = current.students;
        box.innerHTML = `
        <section class="card"><h2>${esc(ex.name)} — ${esc(ex.class_name)}</h2>
          <p>${ex.is_published === false
            ? `<span class="badge warn">ফলাফল প্রকাশ হয়নি — অভিভাবক দেখতে পাচ্ছেন না</span>`
            : `<span class="badge">ফলাফল প্রকাশিত — অভিভাবক দেখতে পাচ্ছেন</span>`}</p>
          <div id="detail-msg"></div>
          <h3>${isResults ? "বিষয়সমূহ" : "পরীক্ষার রুটিন (বিষয় অনুযায়ী)"}</h3>
          ${subs.length ? subs.map((s) => `<div class="switch-row">
              <span class="name-font">${esc(s.subject)}</span>
              <span><span class="muted">${s.exam_date ? bnDate(s.exam_date) + " · " : ""}${s.start_time ? esc(String(s.start_time).slice(0,5)) + (s.end_time ? "–" + esc(String(s.end_time).slice(0,5)) : "") + " · " : ""}পূর্ণমান: ${bnNum(s.full_marks)}</span>
              ${canWrite && !isResults ? `<button class="btn plain small" data-edit-sub="${s.id}">সম্পাদনা</button>` : ""}
              ${isMuhtamim && !isResults ? `<button class="btn danger small" data-del-sub="${s.id}">মুছুন</button>` : ""}</span>
            </div>`).join("") : `<p class="muted">এখনো কোনো বিষয় যোগ হয়নি।</p>`}
          ${canWrite && !isResults ? `<form id="sub-form"><div class="grid2">
              <div><label>বিষয়ের নাম</label><input name="subject" required placeholder="যেমন: কুরআন"></div>
              <div><label>পূর্ণমান</label><input name="full_marks" type="number" min="1" step="any" required inputmode="decimal" placeholder="যেমন: 100"></div>
              <div><label>পরীক্ষার তারিখ (রুটিন)</label><input name="exam_date" type="date"></div>
              <div><label>শুরুর সময়</label><input name="start_time" type="time"></div>
              <div><label>শেষের সময়</label><input name="end_time" type="time"></div>
            </div>
            <div class="btn-row"><button class="btn" type="submit">বিষয় যোগ করুন</button></div></form>
          <p class="muted">বিষয় যেভাবে বানাবেন, মার্কশিটে সেই ক্রমেই থাকবে।</p>` : ""}
        </section>
        ${isResults && canWrite && subs.length && studs.length ? `<section class="card"><h2>নম্বর বসান</h2>
          <div class="seg" style="margin-bottom:12px">
            <button type="button" id="mode-subject" class="on present">বিষয় অনুযায়ী (পুরো জামাত)</button>
            <button type="button" id="mode-student">ছাত্র অনুযায়ী (সব বিষয়)</button>
          </div>
          <div id="marks-area"></div>
          <div class="btn-row"><button class="btn" id="marks-save">নম্বর সংরক্ষণ করুন</button></div>
          <p class="muted">খালি রাখলে ওই নম্বর থাকবে না। পূর্ণমানের বেশি নম্বর বসবে না।</p>
        </section>` : ""}
        ${isResults ? `<section class="card"><h2>ফলাফল ও মেধাক্রম</h2>
          ${studs.length ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>মেধাক্রম</th><th>নাম</th><th>মোট</th><th>শতকরা</th><th>গ্রেড</th><th></th></tr></thead>
            <tbody>${studs.map((s) => `<tr>
              <td>${s.merit == null ? "—" : bnNum(s.merit)}</td>
              <td><span class="name-font">${esc(s.name)}</span><br>
                <span class="muted">আইডি: ${esc(s.student_code)}${s.roll_no ? " · রোল: " + esc(s.roll_no) : ""}</span></td>
              <td>${bnNum(s.total)} / ${bnNum(current.full_total)}</td>
              <td>${s.percent == null ? "—" : bnNum(s.percent) + "%"}</td>
              <td>${s.grade ? `<span class="badge">${esc(s.grade)}</span>` : "—"}</td>
              <td style="white-space:nowrap">
                <button class="btn plain small" data-sheet="${s.id}">মার্কশিট</button>
                <button class="btn plain small" data-cert="${s.id}">সার্টিফিকেট</button></td>
            </tr>`).join("")}</tbody></table></div>`
          : `<p class="muted">এই জামাতে কোনো ছাত্র নেই।</p>`}
        </section>` : ""}`;
        const dmsg = document.getElementById("detail-msg");
        const showSheet = async (studentId, kind) => {
          try {
            const d = await API.rpc("admin_marksheet", {
              p_token: store.admin.token, p_exam_id: ex.id, p_student_id: studentId });
            sheetModal(d, kind);
          } catch (e) { dmsg.innerHTML = alertBox("error", e.message); }
        };
        box.querySelectorAll("[data-sheet]").forEach((b) => b.onclick = () => showSheet(b.dataset.sheet, "marksheet"));
        box.querySelectorAll("[data-cert]").forEach((b) => b.onclick = () => showSheet(b.dataset.cert, "certificate"));
        box.querySelectorAll("[data-edit-sub]").forEach((b) => b.onclick = () => {
          const s = subs.find((x) => x.id === b.dataset.editSub);
          if (!s) return;
          // step72: নাম/পূর্ণমানের সঙ্গে রুটিনের তারিখ ও
          // শুরু/শেষের সময়ও সম্পাদনা করা যাবে (আগে prompt-এ
          // শুধু নাম/পূর্ণমান বদলাত, তারিখ/সময় বদলানো যেত না)।
          dmsg.innerHTML = `<form id="sub-edit-form" class="card" style="margin:10px 0">
            <h3 style="margin-top:0">বিষয় সম্পাদনা — ${esc(s.subject)}</h3>
            <div class="grid2">
              <div><label>বিষয়ের নাম</label><input name="subject" required value="${esc(s.subject)}"></div>
              <div><label>পূর্ণমান</label><input name="full_marks" type="number" min="1" step="any" required inputmode="decimal" value="${esc(s.full_marks)}"></div>
              <div><label>পরীক্ষার তারিখ (রুটিন)</label><input name="exam_date" type="date" value="${esc(s.exam_date || "")}"></div>
              <div><label>শুরুর সময়</label><input name="start_time" type="time" value="${esc(s.start_time ? String(s.start_time).slice(0, 5) : "")}"></div>
              <div><label>শেষের সময়</label><input name="end_time" type="time" value="${esc(s.end_time ? String(s.end_time).slice(0, 5) : "")}"></div>
            </div>
            <div class="btn-row"><button class="btn" type="submit">সংরক্ষণ করুন</button>
            <button class="btn plain" type="button" id="sub-edit-cancel">বাতিল</button></div>
          </form>`;
          const form = document.getElementById("sub-edit-form");
          form.scrollIntoView({ behavior: "smooth", block: "center" });
          document.getElementById("sub-edit-cancel").onclick = () => {
            dmsg.innerHTML = "";
          };
          form.onsubmit = async (ev) => {
            ev.preventDefault();
            const fd = new FormData(form);
            const btn = form.querySelector("button[type=submit]");
            btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
            try {
              await API.rpc("admin_save_exam_subject", { p_token: store.admin.token,
                p: { id: s.id, exam_id: ex.id, subject: fd.get("subject"),
                     full_marks: fd.get("full_marks"),
                     exam_date: fd.get("exam_date") || null,
                     start_time: fd.get("start_time") || null,
                     end_time: fd.get("end_time") || null } });
              loadDetail(ex.id); loadList();
            } catch (e) {
              dmsg.innerHTML = alertBox("error", e.message);
            }
          };
        });
        box.querySelectorAll("[data-del-sub]").forEach((b) => b.onclick = async () => {
          const s = subs.find((x) => x.id === b.dataset.delSub);
          if (!confirm(`"${s.subject}" বিষয়টা মুছে ফেলবেন? ওই বিষয়ের নম্বরও মুছে যাবে।`)) return;
          try {
            await API.rpc("admin_delete_exam_subject", { p_token: store.admin.token, p_id: s.id });
            loadDetail(ex.id); loadList();
          } catch (e) { dmsg.innerHTML = alertBox("error", e.message); }
        });
        const subForm = document.getElementById("sub-form");
        if (subForm) subForm.onsubmit = async (ev) => {
          ev.preventDefault();
          const fd = new FormData(ev.target);
          const btn = ev.target.querySelector("button[type=submit]");
          btn.disabled = true; btn.textContent = "যোগ হচ্ছে…";
          try {
            await API.rpc("admin_save_exam_subject", { p_token: store.admin.token,
              p: { exam_id: ex.id, subject: fd.get("subject"), full_marks: fd.get("full_marks"), exam_date: fd.get("exam_date") || null, start_time: fd.get("start_time") || null, end_time: fd.get("end_time") || null } });
            loadDetail(ex.id); loadList();
          } catch (e) {
            dmsg.innerHTML = alertBox("error", e.message);
            btn.disabled = false; btn.textContent = "বিষয় যোগ করুন";
          }
        };
        // নম্বর এন্ট্রি: দুই ধরন
        const area = document.getElementById("marks-area");
        if (area) {
          let mode = "subject";
          const renderMarks = () => {
            document.getElementById("mode-subject").className = mode === "subject" ? "on present" : "";
            document.getElementById("mode-student").className = mode === "student" ? "on present" : "";
            if (mode === "subject") {
              const mySubs = subs.filter((s) => s.can_enter !== false);
              area.innerHTML = mySubs.length ? `<label>বিষয়</label>
                <select id="marks-subject">${mySubs.map((s) =>
                  `<option value="${s.id}">${esc(s.subject)} (পূর্ণমান: ${bnNum(s.full_marks)})</option>`).join("")}</select>
                <div id="marks-rows" style="margin-top:10px"></div>`
                : `<p class="muted">রুটিনে এই জামাতের কোনো বিষয়ের দায়িত্ব আপনাকে দেওয়া হয়নি।</p>`;
              const rows = () => {
                const sid = document.getElementById("marks-subject").value;
                const sub = subs.find((x) => x.id === sid);
                document.getElementById("marks-rows").innerHTML = studs.map((s) => `
                  <div class="att-row"><div style="flex:1;min-width:140px">
                    <span class="name-font">${esc(s.name)}</span>
                    <span class="muted">${s.roll_no ? " · রোল: " + esc(s.roll_no) : ""}</span></div>
                    <input type="number" min="0" max="${sub.full_marks}" step="any" inputmode="decimal"
                      style="width:120px" placeholder="নম্বর" data-mark-student="${s.id}" data-mark-subject="${sid}"
                      value="${s.marks[sid] ?? ""}"></div>`).join("");
              };
              const msEl = document.getElementById("marks-subject");
              if (msEl) { msEl.onchange = rows; rows(); }
            } else {
              area.innerHTML = `<label>ছাত্র</label>
                <select id="marks-student">${studs.map((s) =>
                  `<option value="${s.id}">${esc(s.name)}${s.roll_no ? " (রোল: " + esc(s.roll_no) + ")" : ""}</option>`).join("")}</select>
                <div id="marks-rows" style="margin-top:10px"></div>`;
              const rows = () => {
                const st = studs.find((x) => x.id === document.getElementById("marks-student").value);
                document.getElementById("marks-rows").innerHTML = subs.map((sub) => `
                  <div class="att-row"><div style="flex:1;min-width:140px">
                    <span class="name-font">${esc(sub.subject)}</span>
                    <span class="muted"> · পূর্ণমান: ${bnNum(sub.full_marks)}</span></div>
                    <input type="number" min="0" max="${sub.full_marks}" step="any" inputmode="decimal"
                      style="width:120px" placeholder="${sub.can_enter === false ? "অন্য শিক্ষকের বিষয়" : "নম্বর"}" data-mark-student="${st.id}" data-mark-subject="${sub.id}"
                      ${sub.can_enter === false ? "disabled" : ""}
                      value="${st.marks[sub.id] ?? ""}"></div>`).join("");
              };
              document.getElementById("marks-student").onchange = rows;
              rows();
            }
          };
          document.getElementById("mode-subject").onclick = () => { mode = "subject"; renderMarks(); };
          document.getElementById("mode-student").onclick = () => { mode = "student"; renderMarks(); };
          renderMarks();
          document.getElementById("marks-save").onclick = async (ev) => {
            const btn = ev.target; btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…"; dmsg.innerHTML = "";
            try {
              const p_marks = [...area.querySelectorAll("[data-mark-student]:not(:disabled)")].map((inp) => ({
                student_id: inp.dataset.markStudent,
                exam_subject_id: inp.dataset.markSubject,
                obtained: inp.value === "" ? null : inp.value }));
              const r = await API.rpc("admin_save_marks",
                { p_token: store.admin.token, p_exam_id: ex.id, p_marks });
              msg.innerHTML = alertBox("ok", `নম্বর সংরক্ষণ হয়েছে (${bnNum(r.saved)}টি)।`);
              await loadDetail(ex.id);
            } catch (e) { dmsg.innerHTML = alertBox("error", e.message); }
            finally { btn.disabled = false; btn.textContent = "নম্বর সংরক্ষণ করুন"; }
          };
        }
      };

      document.getElementById("exam-filter").onchange = loadList;
      const examForm = document.getElementById("exam-form");
      if (examForm) {
        const resetForm = () => {
          examForm.reset(); examForm.id.value = "";
          document.getElementById("exam-submit").textContent = "পরীক্ষা তৈরি করুন";
          document.getElementById("exam-cancel").style.display = "none";
        };
        document.getElementById("exam-cancel").onclick = resetForm;
        examForm.onsubmit = async (ev) => {
          ev.preventDefault();
          const fd = new FormData(ev.target);
          const btn = document.getElementById("exam-submit");
          btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…"; msg.innerHTML = "";
          try {
            const r = await API.rpc("admin_save_exam", { p_token: store.admin.token, p: {
              id: fd.get("id") || null, name: fd.get("name"),
              class_id: fd.get("class_id"), exam_date: fd.get("exam_date") || null } });
            msg.innerHTML = alertBox("ok", "পরীক্ষা সংরক্ষণ হয়েছে। এবার বিষয় যোগ করুন।");
            resetForm();
            await loadList();
            loadDetail(r.id);
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          finally { btn.disabled = false; }
        };
      }
      loadList();
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: ক্লাস রুটিন ----------
  async function pageAdminRoutine() {
    if (!adminGuard()) return;
    if (!moduleOn("routine")) { location.hash = "#/admin/students"; return; }
    if (accountantDutyBlock("routine", "routine", "রুটিন")) return;
    adminShell("routine", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const classes = await API.rpc("admin_list_classes", { p_token: store.admin.token });
      const canWrite = ["muhtamim", "teacher"].includes(store.admin.role)
        || hasDuty("routine");
      adminShell("routine", `
        <section class="card"><h2>ক্লাস রুটিন</h2>
          <p class="muted">${canWrite ? "রুটিন বানাতে ও বদলাতে পারেন মুহতামিম ও শিক্ষক।" :
            "আপনার ভূমিকায় (হিসাবরক্ষক) শুধু রুটিন দেখা যাবে।"}
          অভিভাবক নিজের সন্তানের জামাতের রুটিন দেখতে পাবেন।</p>
          <div id="rt-msg"></div>
          ${classes.length ? `<label>জামাত</label>
          <select id="rt-class">${classOptions(classes)}</select>
          <div id="rt-table" style="margin-top:14px"><div class="spinner">লোড হচ্ছে…</div></div>
          ${canWrite ? `<h3 id="rt-form-title" style="margin-top:20px">রুটিনে ক্লাস যোগ করুন</h3>
          <form id="rt-form"><input type="hidden" name="id">
            <div class="grid2">
              <div><label>দিন</label><select name="day_of_week">
                ${DAYS.map((d, i) => `<option value="${i}">${d}</option>`).join("")}</select></div>
              <div><label>ক্লাসের ক্রম (খালি রাখলে শেষে বসবে)</label>
                <input name="period_no" type="number" min="1" step="1" inputmode="numeric" placeholder="যেমন: 1"></div>
              <div><label>বিষয়</label><input name="subject" required placeholder="যেমন: কুরআন"></div>
              <div><label>শিক্ষক (রুটিন থেকে বিষয়ের দায়িত্ব)</label><select name="teacher_id" id="rt-teacher">
                <option value="">— শিক্ষক বেছে নিন (ঐচ্ছিক) —</option></select></div>
              <div><label>সময়</label><input name="time_text" placeholder="যেমন: সকাল ৮টা – ৯টা"></div>
            </div>
            <div class="btn-row"><button class="btn" type="submit" id="rt-submit">যোগ করুন</button>
            <button class="btn plain" type="button" id="rt-cancel" style="display:none">বাতিল</button></div>
          </form>` : ""}`
          : `<p class="muted">আগে জামাত বানান।</p>`}
        </section>`);
      if (!classes.length) return;
      const msg = document.getElementById("rt-msg");
      let entries = [];
      const load = async () => {
        const el = document.getElementById("rt-table");
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const r = await API.rpc("admin_list_routine", {
            p_token: store.admin.token,
            p_class_id: document.getElementById("rt-class").value });
          entries = r.entries;
          const tsel = document.getElementById("rt-teacher");
          if (tsel && r.teachers) {
            const cur = tsel.value;
            tsel.innerHTML = `<option value="">— শিক্ষক বেছে নিন (ঐচ্ছিক) —</option>` +
              r.teachers.map((t) => `<option value="${t.id}">${esc(t.name)}${t.has_login ? "" : " (লগইন নেই)"}</option>`).join("");
            tsel.value = cur;
          }
          el.innerHTML = entries.length ? routineTableHtml(entries, canWrite)
            : `<p class="muted">এই জামাতের রুটিন এখনো বানানো হয়নি।</p>`;
          el.querySelectorAll("[data-edit-rt]").forEach((b) => b.onclick = () => {
            const e = entries.find((x) => x.id === b.dataset.editRt);
            const form = document.getElementById("rt-form");
            const fe = form.elements;
            fe.namedItem("id").value = e.id; fe.namedItem("day_of_week").value = e.day_of_week;
            fe.namedItem("period_no").value = e.period_no; fe.namedItem("subject").value = e.subject;
            const rtSel = document.getElementById("rt-teacher"); if (rtSel) rtSel.value = e.teacher_id || ""; form.elements.namedItem("time_text").value = e.time_text || "";
            document.getElementById("rt-form-title").textContent = "রুটিনের ক্লাস সম্পাদনা";
            document.getElementById("rt-submit").textContent = "হালনাগাদ করুন";
            document.getElementById("rt-cancel").style.display = "";
            form.scrollIntoView({ behavior: "smooth" });
          });
          el.querySelectorAll("[data-del-rt]").forEach((b) => b.onclick = async () => {
            const e = entries.find((x) => x.id === b.dataset.delRt);
            if (!confirm(`${DAYS[e.day_of_week]}বারের "${e.subject}" ক্লাসটা রুটিন থেকে মুছে ফেলবেন?`)) return;
            try {
              await API.rpc("admin_delete_routine_entry", { p_token: store.admin.token, p_id: e.id });
              msg.innerHTML = alertBox("ok", "রুটিন থেকে মুছে ফেলা হয়েছে।");
              load();
            } catch (err) { msg.innerHTML = alertBox("error", err.message); }
          });
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("rt-class").onchange = load;
      const form = document.getElementById("rt-form");
      if (form) {
        const resetForm = () => {
          form.reset(); form.elements.namedItem("id").value = "";
          document.getElementById("rt-form-title").textContent = "রুটিনে ক্লাস যোগ করুন";
          document.getElementById("rt-submit").textContent = "যোগ করুন";
          document.getElementById("rt-cancel").style.display = "none";
        };
        document.getElementById("rt-cancel").onclick = resetForm;
        form.onsubmit = async (ev) => {
          ev.preventDefault();
          const fd = new FormData(ev.target);
          const btn = document.getElementById("rt-submit");
          btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…"; msg.innerHTML = "";
          try {
            await API.rpc("admin_save_routine_entry", { p_token: store.admin.token, p: {
              id: fd.get("id") || null,
              class_id: document.getElementById("rt-class").value,
              day_of_week: fd.get("day_of_week"), period_no: fd.get("period_no") || null,
              subject: fd.get("subject"), teacher_id: fd.get("teacher_id") || null,
              time_text: fd.get("time_text") } });
            msg.innerHTML = alertBox("ok", "রুটিন সংরক্ষণ হয়েছে।");
            resetForm(); load();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          finally { btn.disabled = false; }
        };
      }
      load();
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: ছুটির আবেদন ----------
  async function pageAdminLeave() {
    if (!adminGuard()) return;
    if (!moduleOn("leave")) { location.hash = "#/admin/students"; return; }
    if (!["muhtamim", "teacher"].includes(store.admin.role)
        && !hasDuty("leave")) {
      adminShell("leave", `<section class="card">${alertBox("error", "ছুটির আবেদনের অনুমতি মুহতামিম, শিক্ষক অথবা ছুটির দায়িত্বপ্রাপ্তের আছে।")}</section>`);
      return;
    }
    // অনুমোদন: মুহতামিম অথবা ছুটির দায়িত্বপ্রাপ্ত (backend-ও তাই)
    const isMuhtamim = store.admin.role === "muhtamim" || hasDuty("leave");
    adminShell("leave", `
      <section class="card"><h2>ছুটির আবেদন</h2>
        <p class="muted">${isMuhtamim ?
          "অনুমোদন দিলে ওই তারিখগুলোতে হাজিরায় \"ছুটি\" বসে যাবে।" :
          "আপনি (শিক্ষক) তালিকা দেখতে পারবেন; অনুমোদন/বাতিল করেন মুহতামিম।"}</p>
        <div id="lv-msg"></div>
        <label>অবস্থা অনুযায়ী দেখুন</label>
        <select id="lv-filter">
          <option value="pending">অপেক্ষমাণ</option>
          <option value="">সব আবেদন</option>
          <option value="approved">অনুমোদিত</option>
          <option value="rejected">বাতিল</option>
        </select>
        <div id="lv-list" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div>
      </section>`);
    const msg = document.getElementById("lv-msg");
    const load = async () => {
      const el = document.getElementById("lv-list");
      el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
      try {
        const list = await API.rpc("admin_list_leave", {
          p_token: store.admin.token,
          p_status: document.getElementById("lv-filter").value });
        el.innerHTML = list.length ? list.map((l) => `
          <div style="padding:12px 0;border-bottom:1px dashed var(--line)">
            <div style="display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px">
              <span><span class="name-font" style="font-size:1.1rem">${esc(l.student_name)}</span>
              <span class="muted"> · ${esc(l.class_name || "—")}${l.roll_no ? " · রোল: " + esc(l.roll_no) : ""} · আইডি: ${esc(l.student_code)}</span></span>
              <span class="badge ${l.status === "approved" ? "" : l.status === "rejected" ? "off" : "warn"}">${LEAVE_STATUS[l.status] || l.status}</span>
            </div>
            <div class="muted">ছুটি: ${bnDate(l.from_date)} — ${bnDate(l.to_date)}<br>
            কারণ: ${esc(l.reason || "—")}<br>
            অভিভাবক: ${esc(l.guardian_name || "—")} · ${esc(l.guardian_mobile)} · আবেদন: ${bnDate(l.created_at)}
            ${l.decision_note ? `<br>প্রতিষ্ঠান প্রধানের মন্তব্য: ${esc(l.decision_note)}` : ""}</div>
            ${isMuhtamim && l.status === "pending" ? `
            <label>মন্তব্য (অভিভাবক দেখতে পাবেন)</label>
            <input id="lv-note-${l.id}" placeholder="যেমন: ঠিক আছে, সময়মতো ফিরে এসো">
            <div class="btn-row">
              <button class="btn small" data-approve-lv="${l.id}">অনুমোদন করুন</button>
              <button class="btn danger small" data-reject-lv="${l.id}">বাতিল করুন</button>
            </div>` : ""}
          </div>`).join("")
          : `<p class="muted">এই অবস্থায় কোনো আবেদন নেই।</p>`;
        const decide = async (id, approve) => {
          const note = (document.getElementById("lv-note-" + id) || {}).value || "";
          if (!approve && !confirm("আবেদনটা বাতিল করবেন?")) return;
          try {
            const r = await API.rpc("admin_decide_leave", {
              p_token: store.admin.token, p_id: id, p_approve: approve, p_note: note });
            msg.innerHTML = alertBox("ok", approve
              ? `ছুটি অনুমোদন হয়েছে। হাজিরায় ${bnNum(r.leave_days)} দিন "ছুটি" বসেছে।`
              : "আবেদন বাতিল করা হয়েছে।");
            load();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        };
        el.querySelectorAll("[data-approve-lv]").forEach((b) => b.onclick = () => decide(b.dataset.approveLv, true));
        el.querySelectorAll("[data-reject-lv]").forEach((b) => b.onclick = () => decide(b.dataset.rejectLv, false));
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    };
    document.getElementById("lv-filter").onchange = load;
    load();
  }

  async function pageAdminSettings() {
    if (!adminGuard()) return;
    if (roleBlock("settings", ["muhtamim"],
      "সেটিংস শুধু মুহতামিম দেখতে ও বদলাতে পারেন।")) return;
    adminShell("settings", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const s = await API.rpc("admin_get_settings", { p_token: store.admin.token });
      adminShell("settings", `<section class="card"><h2>${isSchool() ? "বিদ্যালয়ের সেটিংস" : "মাদ্রাসার সেটিংস"}</h2>
        <div id="set-msg"></div><form id="set-form">
        <div class="grid2">
          <div><label>${isSchool() ? "বিদ্যালয়ের নাম" : "মাদ্রাসার নাম"}</label><input name="name" value="${esc(s.name || "")}"></div>
          <div><label>স্লোগান</label><input name="slogan" value="${esc(s.slogan || "")}"></div>
          <div><label>মোবাইল</label><input name="phone" value="${esc(s.phone || "")}"></div>
          <div><label>ইমেইল</label><input name="email" value="${esc(s.email || "")}"></div>
          <div><label>ওয়েবসাইট</label><input name="website" value="${esc(s.website || "")}"></div>
          <div><label>বিকাশ নম্বর</label><input name="bkash_number" value="${esc(s.bkash_number || "")}"></div>
        </div>
        <label>লোগো</label><input type="file" id="set-logo" accept="image/*">
        ${s.logo_data ? `<div style="margin-top:8px"><img class="photo-preview" id="set-logo-img" src="${esc(safeImgUrl(s.logo_data))}" alt=""></div>` : `<div style="margin-top:8px"><img class="photo-preview" id="set-logo-img" alt="" style="display:none"></div>`}
        <label>ঠিকানা</label><input name="address" value="${esc(s.address || "")}">
        <label>আমাদের সম্পর্কে</label><textarea name="about" rows="4">${esc(s.about || "")}</textarea>
        <label>বিভাগসমূহ (প্রতি লাইনে একটি)</label><textarea name="departments" rows="4">${esc(s.departments || "")}</textarea>
        <div class="grid2">
          <div><label>শুরুর নগদ ব্যালান্স (সাধারণ, টাকা)</label>
            <input name="opening_balance" type="number" min="0" step="any" inputmode="decimal" value="${esc(s.opening_balance ?? 0)}"></div>
          <div><label>যাকাত তহবিলের শুরুর ব্যালান্স (টাকা)</label>
            <input name="opening_zakat_balance" type="number" min="0" step="any" inputmode="decimal" value="${esc(s.opening_zakat_balance ?? 0)}"></div>
        </div>
        <p class="muted">সিস্টেম চালুর আগে হাতে থাকা টাকা। আয়-ব্যয়ের ব্যালান্স এর সঙ্গে যোগ হয়ে হিসাব হবে। যাকাতের টাকা আলাদা রাখুন।</p>
        <label>ভর্তির তথ্য</label><textarea name="admission_info" rows="3">${esc(s.admission_info || "")}</textarea>
        ${`<label>ID কার্ডের টেমপ্লেট (ডিফল্ট)</label>
        <select name="id_card_template" style="max-width:320px">
          ${window.IDCard.templates.map(([k, t]) =>
            `<option value="${k}" ${k === (s.id_card_template || "green-wave") ? "selected" : ""}>${t}</option>`).join("")}
        </select>
        <p class="muted">ছাত্রের ID কার্ড প্রিভিউতে এই টেমপ্লেটটাই প্রথমে আসবে; সেখান থেকে অন্য টেমপ্লেটও বেছে নেওয়া যাবে।</p>`}
        <div class="btn-row"><button class="btn" type="submit">সংরক্ষণ করুন</button></div>
        </form></section>
        <section class="card"><h2>হাজিরা কল</h2>
        <p class="muted">শিক্ষক হাজিরা জমা দিলে অভিভাবকের অ্যাপে কল বাজবে।
          কল রিসিভ করলে সেভ করা অডিও বাজবে। উপস্থিত/অনুপস্থিত app-এও দেখা যাবে।</p>
        <div id="hajira-msg"></div>
        <label style="display:flex;gap:8px;align-items:center">
          <input type="checkbox" id="hajira-enabled" style="width:auto">
          হাজিরা কল চালু রাখুন</label>
        <p class="muted" id="hajira-voice-state">কল রিসিভ করলে সেভ করা অডিও বাজবে।</p>
        </section>`);
      let logoData = s.logo_data || "";
      document.getElementById("set-logo").onchange = async (e) => {
        if (!e.target.files[0]) return;
        try {
          logoData = await compressPhoto(e.target.files[0]);
          const img = document.getElementById("set-logo-img");
          img.src = logoData; img.style.display = "";
        } catch (err) { document.getElementById("set-msg").innerHTML = alertBox("error", err.message); }
      };
      (async () => {
        const box = document.getElementById("hajira-enabled");
        const state = document.getElementById("hajira-voice-state");
        try {
          const h = await API.rpc("admin_hajira_call_get",
            { p_token: store.admin.token });
          box.checked = !!h.is_enabled;
          box.disabled = store.admin.role !== "muhtamim";
          state.textContent = "কল রিসিভ করলে সেভ করা অডিও বাজবে।";
        } catch (e) { state.textContent = e.message; }
        box.onchange = async () => {
          box.disabled = true;
          try {
            await API.rpc("admin_hajira_call_set",
              { p_token: store.admin.token, p_enabled: box.checked });
            document.getElementById("hajira-msg").innerHTML =
              alertBox("ok", box.checked
                ? "হাজিরা কল চালু হয়েছে।" : "হাজিরা কল বন্ধ হয়েছে।");
          } catch (e) {
            box.checked = !box.checked;
            document.getElementById("hajira-msg").innerHTML =
              alertBox("error", e.message);
          } finally { box.disabled = store.admin.role !== "muhtamim"; }
        };
      })();
      document.getElementById("set-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = ev.target.querySelector("button[type=submit]");
        btn.disabled = true;
        try {
          await API.rpc("admin_save_settings", { p_token: store.admin.token, p: {
            name: fd.get("name"), slogan: fd.get("slogan"), phone: fd.get("phone"),
            email: fd.get("email"), website: fd.get("website"), bkash_number: fd.get("bkash_number"),
            logo_data: logoData || null, address: fd.get("address"), about: fd.get("about"),
            opening_balance: fd.get("opening_balance"),
            opening_zakat_balance: fd.get("opening_zakat_balance"),
            departments: fd.get("departments"), admission_info: fd.get("admission_info"),
            id_card_template: fd.get("id_card_template") || undefined,
          }});
          document.getElementById("set-msg").innerHTML = alertBox("ok", "সংরক্ষণ হয়েছে।");
          await loadSite(needsFullSite(location.hash || "#/"));
        } catch (e) { document.getElementById("set-msg").innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; }
      };
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: ওয়েবসাইট সাজান (নিজের হাতে, step20.sql) ----------
  // AI নয় — প্রতিষ্ঠান অ্যাডমিন (muhtamim) নিজে অংশ ধরে সাজাবেন,
  // সব ডেটাবেসে save হবে। শিক্ষক/নোটিশ/গ্যালারি/জামাতের ডেটা
  // বিদ্যমান পেজগুলোর একই ডেটা (ডুপ্লিকেট নয়)।
  // ---------- অ্যাডমিন: সহকারী শেখান (শুধু প্রতিষ্ঠান অ্যাডমিন) ----------
  // ওয়েবসাইটের সহকারী এই প্রতিষ্ঠানেরই কথা বলবে। অ্যাডমিন লিখে
  // দিয়েও শেখাতে পারবেন, আবার সহকারীর সঙ্গে চ্যাট করে করেও —
  // চ্যাটে শেখানো কথা সংরক্ষিত হয়ে ভিজিটরদের কাছে সেভাবেই যাবে।
  // শেখানো কথা দেখা/মোছা এখানেই। সার্ভারেও muhtamim যাচাই হয়।

  // ---------- অ্যাডমিন: দায়িত্ব দিন (শুধু মোহতামিম, step29) ----------
  // ড্রপডাউন থেকে দায়িত্ব, তারপর শিক্ষকের নাম — বেছে দিলে
  // ওই শিক্ষক ওই অনুমতি পেয়ে যাবেন (সার্ভারে যাচাই হয়)।
  async function pageAdminDuty() {
    if (!adminGuard()) return;
    if (!isInstitutionAdmin()) { location.hash = "#/admin/students"; return; }
    adminShell("duty", `<div class="spinner">লোড হচ্ছে…</div>`);
    const tok = store.admin.token;
    let d;
    try {
      d = await API.rpc("admin_duty_list", { p_token: tok });
    } catch (e) { adminError(e); return; }
    const duties = (d.duties || []).filter((x) =>
      x.key === "students" || moduleOn(x.key));
    const dutyName = (k) => (d.duties.find((x) => x.key === k) || {}).name || k;
    const roleName = (r) => r === "accountant" ? "হিসাবরক্ষক" : "শিক্ষক";
    const render = () => {
      adminShell("duty", `
      <section class="card"><h2>দায়িত্ব দিন</h2>
        <p class="muted">শিক্ষকদের মধ্যে যাকে যে কাজের দায়িত্ব দেবেন,
          তিনি সেই অংশে ঢুকে কাজ করতে পারবেন। যাকে দেওয়া হয়নি,
          তিনি ওই অংশ দেখতেও পাবেন না। দায়িত্ব তুলে নিলে
          অনুমতিও চলে যাবে।</p>
        <div id="duty-msg"></div>
        <form id="duty-form">
          <label>কোন দায়িত্ব দেবেন?</label>
          <select name="module_key" required>
            <option value="">— দায়িত্ব বেছে নিন —</option>
            ${duties.map((x) =>
              `<option value="${esc(x.key)}">${esc(x.name)}</option>`).join("")}
          </select>
          <label style="margin-top:10px">কাকে দেবেন?</label>
          <select name="user_id" required>
            <option value="">— শিক্ষকের নাম বেছে নিন —</option>
            ${(d.people || []).map((u) =>
              `<option value="${esc(u.id)}">${esc(u.display_name || "নাম নেই")} (${roleName(u.role)})</option>`).join("")}
          </select>
          ${(d.people || []).length ? "" : `<p class="muted" style="margin-top:8px">
            এখনো কোনো শিক্ষকের লগইন অ্যাকাউন্ট নেই। আগে
            <a href="#/admin/teachers">শিক্ষক ও বেতন</a> পেজ থেকে
            শিক্ষক যোগ করে লগইন বসিয়ে দিন।</p>`}
          <div class="btn-row"><button class="btn" type="submit"
            ${(d.people || []).length ? "" : "disabled"}>দায়িত্ব দিন</button></div>
        </form>
      </section>
      <section class="card"><h2>দেওয়া দায়িত্ব</h2>
        ${(d.assigned || []).length ? `<div class="table-scroll">
          <table class="list"><thead><tr><th>শিক্ষক</th><th>দায়িত্ব</th><th></th></tr></thead>
          <tbody>${d.assigned.map((x) => `<tr>
            <td>${esc(x.display_name || "নাম নেই")}
              <span class="muted">(${roleName(x.role)})</span></td>
            <td>${esc(dutyName(x.module_key))}</td>
            <td style="white-space:nowrap"><button class="btn danger small"
              type="button" data-duty-revoke="${esc(x.admin_user_id)}"
              data-duty-key="${esc(x.module_key)}">তুলে নিন</button></td>
          </tr>`).join("")}</tbody></table></div>`
        : `<p class="muted">এখনো কাউকে কোনো দায়িত্ব দেওয়া হয়নি।
            সবাই আগের নিয়মেই কাজ করছেন।</p>`}
      </section>`);
      const msg = document.getElementById("duty-msg");
      document.getElementById("duty-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = ev.target.querySelector("button[type=submit]");
        btn.disabled = true; btn.textContent = "দেওয়া হচ্ছে…";
        try {
          await API.rpc("admin_duty_grant", { p_token: tok,
            p_user_id: fd.get("user_id"),
            p_module_key: fd.get("module_key") });
          d = await API.rpc("admin_duty_list", { p_token: tok });
          render();
          document.getElementById("duty-msg").innerHTML =
            alertBox("ok", "দায়িত্ব দেওয়া হয়েছে। ওই শিক্ষক পরের বার লগইন করলেই এই অংশ দেখতে পাবেন।");
        } catch (e) {
          msg.innerHTML = alertBox("error", e.message);
          btn.disabled = false; btn.textContent = "দায়িত্ব দিন";
        }
      };
      document.querySelectorAll("[data-duty-revoke]").forEach((b) => {
        b.onclick = async () => {
          b.disabled = true; b.textContent = "তোলা হচ্ছে…";
          try {
            await API.rpc("admin_duty_revoke", { p_token: tok,
              p_user_id: b.dataset.dutyRevoke,
              p_module_key: b.dataset.dutyKey });
            d = await API.rpc("admin_duty_list", { p_token: tok });
            render();
            document.getElementById("duty-msg").innerHTML =
              alertBox("ok", "দায়িত্ব তুলে নেওয়া হয়েছে।");
          } catch (e) {
            document.getElementById("duty-msg").innerHTML =
              alertBox("error", e.message);
            b.disabled = false; b.textContent = "তুলে নিন";
          }
        };
      });
    };
    render();
  }

  // ---------- step79: অভিভাবক AI কল + নিজের Gemini key ----------
  // ডেমোতে API key বসানোর অপশন দেখা যাবে না (রাসেল ভাই);
  // ডেমোতে শুধু কল সেটিংস/রিপোর্টের নমুনা দেখা যাবে।
  function paIsDemo() { return window.PA_DEMO === true; }
  function paApiBase() {
    return location.hostname === "pathangon.com" ||
      location.hostname === "www.pathangon.com"
      ? "" : "https://pathangon.com";
  }
  const AI_CALL_STATUS_BN = {
    queued: "অপেক্ষায়", ringing: "রিং হচ্ছে",
    connected: "কথা চলছে", answered: "কথা হয়েছে",
    no_answer: "ধরেননি", declined: "কেটে দিয়েছেন",
    failed: "হয়নি", cancelled: "বাতিল"
  };
  async function pageAdminAiCalls() {
    if (!adminGuard()) return;
    if (!isInstitutionAdmin()) { location.hash = "#/admin/students"; return; }
    adminShell("ai-calls", `<div class="spinner">লোড হচ্ছে…</div>`);
    const tok = store.admin.token;
    let d;
    try {
      d = await API.rpc("admin_ai_call_status", { p_token: tok });
    } catch (e) { adminError(e); return; }
    const s = d.settings || {};
    const demo = paIsDemo();
    const keyCard = demo ? "" : `
      <section class="card" id="pa-aikey-card">
        <h2>প্রতিষ্ঠানের নিজের Gemini API key</h2>
        <p class="muted">সহকারী (চ্যাট ও ভয়েস) আর অভিভাবক AI কল
          চলবে আপনার প্রতিষ্ঠানের <strong>নিজের</strong> Gemini
          key দিয়ে — পাঠাঙ্গনের key দিয়ে নয়। key না বসালে
          সহকারী ও কল বন্ধ থাকবে।</p>
        <div id="pa-aikey-status">
          ${d.key_set
            ? `<p><span class="badge">key বসানো আছে</span>
               ${d.key_last_check_ok === true
                 ? "শেষ পরীক্ষায় ঠিক পাওয়া গেছে।"
                 : d.key_last_check_ok === false
                   ? "শেষ পরীক্ষায় সমস্যা পাওয়া গেছে।" : ""}
               ${d.key_last_check_note
                 ? `<br><span class="muted">${esc(d.key_last_check_note)}</span>` : ""}
               <br><span class="muted">নিরাপত্তার জন্য বসানো key আর
               দেখানো হয় না। বদলাতে চাইলে নতুন key বসান।</span></p>`
            : `<p><span class="badge warn">key বসানো হয়নি</span>
               <span class="muted">key বসালেই সহকারী ও AI কল চালু হবে।</span></p>`}
        </div>
        <div id="pa-aikey-msg"></div>
        <form id="pa-aikey-form">
          <label>${d.key_set ? "নতুন API key বসান (আগেরটা বদলে যাবে)"
            : "Gemini API key বসান"}</label>
          <input name="apiKey" type="password" autocomplete="off"
            placeholder="Google AI Studio থেকে কপি করা key বসান">
          <div class="btn-row">
            <button class="btn" type="submit">পরীক্ষা করে সংরক্ষণ করুন</button>
            ${d.key_set ? `<button class="btn plain" type="button"
              id="pa-aikey-test">বসানো key আবার পরীক্ষা করুন</button>
            <button class="btn danger" type="button"
              id="pa-aikey-delete">key মুছে ফেলুন</button>` : ""}
          </div>
        </form>
        <details style="margin-top:12px">
          <summary><strong>key কোথায় পাবেন? (সহজ ধাপ)</strong></summary>
          <ol style="margin:8px 0 0;padding-left:20px;line-height:1.9">
            <li>কম্পিউটার/ফোনের ব্রাউজারে
              <a href="https://aistudio.google.com/apikey"
                target="_blank" rel="noopener">aistudio.google.com/apikey</a>
              খুলুন।</li>
            <li>প্রতিষ্ঠানের Google (Gmail) অ্যাকাউন্ট দিয়ে login করুন।</li>
            <li>“Create API key” চাপুন, নতুন project বেছে নিন।</li>
            <li>তৈরি হওয়া key-টা কপি করে উপরের ঘরে বসিয়ে
              “পরীক্ষা করে সংরক্ষণ করুন” চাপুন।</li>
          </ol>
          <p class="muted">key কারো সঙ্গে ভাগ করবেন না। Google-এর
            free সীমা Google যেকোনো সময় বদলাতে পারে, তাই
            “সারাজীবন সীমাহীন ফ্রি” এমন নিশ্চয়তা দেওয়া যায় না।
            সীমা শেষ হলে সহকারী/কল সাময়িক বন্ধ থাকতে পারে;
            AI Studio-তে নিজের quota দেখে নিতে পারবেন।</p>
        </details>
      </section>`;
    const reportRows = (d.report || []).map((r) => `
      <div class="pa-note-row">
        <div>
          <strong>${esc(r.student_name || "")}</strong>
          ${r.class_name ? `<span class="muted">(${esc(r.class_name)})</span>` : ""}
          — ${r.kind === "absence" ? "অনুপস্থিতির কল" : "বেতনের কল"}
          <span class="badge ${r.status === "answered" ? "" :
            ["no_answer", "declined", "failed", "cancelled"]
              .includes(r.status) ? "off" : "warn"}">
            ${esc(AI_CALL_STATUS_BN[r.status] || r.status)}</span>
          <div class="muted" style="font-size:.85rem">
            ${bnDate(r.created_at)} · চেষ্টা ${bnDigits(r.attempts || 0)} বার
            ${r.reason_text
              ? `<br>কারণ/কথা: ${esc(r.reason_text)}` : ""}
            ${r.leave_days !== null && r.leave_days !== undefined
              ? `<br>ছুটি: ${bnDigits(r.leave_days)} দিন` : ""}
            ${r.institution_informed === true
              ? `<br>প্রতিষ্ঠানকে জানানো হয়েছিল: হ্যাঁ`
              : r.institution_informed === false
                ? `<br>প্রতিষ্ঠানকে জানানো হয়েছিল: না` : ""}
            ${r.feedback_text
              ? `<br>মতামত: ${esc(r.feedback_text)}` : ""}
          </div>
        </div>
        ${r.status === "queued"
          ? `<button class="btn danger small" type="button"
               data-ai-cancel="${esc(r.id)}">বাতিল</button>` : ""}
      </div>`).join("");
    adminShell("ai-calls", `
      ${keyCard}
      <section class="card">
        <h2>অভিভাবক AI কল</h2>
        <p class="muted">সহকারী অভিভাবকের অ্যাপে/ওয়েবসাইটে
          ইন্টারনেট কল করে কথা বলবে (মোবাইল নম্বরে SIM কল নয়;
          অভিভাবকের অ্যাপ/ইন্টারনেট চালু থাকতে হবে)। কল একসঙ্গে
          সব যাবে না — অল্প অল্প করে (batch) যাবে। না ধরলে
          নির্দিষ্ট সময় পর আবার চেষ্টা হবে, সীমিত বার।</p>
        ${!demo && !d.key_set
          ? alertBox("error",
              "আগে উপরে প্রতিষ্ঠানের নিজের Gemini API key বসান। " +
              "key ছাড়া AI কল যাবে না।") : ""}
        <div id="pa-aicall-msg"></div>
        <form id="pa-aicall-form">
          <h3 style="margin:6px 0">অনুপস্থিত শিক্ষার্থীর কল</h3>
          <label style="display:flex;gap:8px;align-items:center">
            <input type="checkbox" name="absence_enabled"
              ${s.absence_enabled ? "checked" : ""} style="width:auto">
            চালু রাখুন — অনুপস্থিত হলে অভিভাবককে কল করে কারণ জানবে
          </label>
          <div class="grid2">
            <div><label>কল যাওয়ার সময়</label>
              <input type="time" name="absence_time"
                value="${esc(s.absence_time || "10:00")}"></div>
            <div><label>আজ অনুপস্থিত</label>
              <p style="margin:10px 0"><strong>
                ${bnDigits((d.today && d.today.absence_absent) || 0)} জন</strong></p></div>
          </div>
          <div class="btn-row">
            <button class="btn plain" type="button"
              data-ai-send="absence">আজকের অনুপস্থিতদের এখনই কল পাঠান</button>
          </div>
          <h3 style="margin:18px 0 6px">মাসিক বেতন মনে করানোর কল</h3>
          <label style="display:flex;gap:8px;align-items:center">
            <input type="checkbox" name="fee_enabled"
              ${s.fee_enabled ? "checked" : ""} style="width:auto">
            চালু রাখুন — বেতন বাকি থাকলে অভিভাবককে কল করে
            কোন মাস দেওয়া, কোন মাস বাকি বুঝিয়ে বলবে
          </label>
          <div class="grid2">
            <div><label>প্রতি মাসের তারিখ (১–২৮)</label>
              <input type="number" name="fee_day" min="1" max="28"
                value="${esc(String(s.fee_day || 5))}"></div>
            <div><label>কল যাওয়ার সময়</label>
              <input type="time" name="fee_time"
                value="${esc(s.fee_time || "17:00")}"></div>
          </div>
          <div class="btn-row">
            <button class="btn plain" type="button"
              data-ai-send="fee">বকেয়া থাকা অভিভাবকদের এখনই কল পাঠান</button>
          </div>
          <h3 style="margin:18px 0 6px">আবার চেষ্টা ও batch</h3>
          <div class="grid2">
            <div><label>না ধরলে আবার চেষ্টা (সর্বোচ্চ ৩ বার)</label>
              <input type="number" name="max_retries" min="0" max="3"
                value="${esc(String(s.max_retries ?? 2))}"></div>
            <div><label>আবার চেষ্টার ব্যবধান (মিনিট)</label>
              <input type="number" name="retry_gap_minutes"
                min="15" max="720" step="15"
                value="${esc(String(s.retry_gap_minutes || 60))}"></div>
            <div><label>একসঙ্গে সর্বোচ্চ কল (১–৫)</label>
              <input type="number" name="batch_size" min="1" max="5"
                value="${esc(String(s.batch_size || 3))}"></div>
          </div>
          <div class="btn-row">
            <button class="btn" type="submit">সেটিংস সংরক্ষণ করুন</button>
          </div>
        </form>
      </section>
      <section class="card">
        <h2>কলের রিপোর্ট</h2>
        <p class="muted">কে ধরেছেন, কে ধরেননি, অনুপস্থিতির কারণ
          আর অভিভাবকের মতামত এখানে দেখা যাবে।
          অপেক্ষায় আছে: ${bnDigits((d.today && d.today.queued) || 0)}টা কল।</p>
        <div id="pa-aicall-report">
          ${reportRows || `<p class="muted">এখনো কোনো AI কল যায়নি।</p>`}
        </div>
        ${(d.inbound && d.inbound.length) ? `
        <h3 style="margin:18px 0 6px">অভিভাবকদের নিজে করা কলের মতামত</h3>
        ${d.inbound.map((r) => `
          <div class="pa-note-row"><div>
            <strong>${esc(r.guardian_mobile || "")}</strong>
            <div class="muted" style="font-size:.85rem">
              ${bnDate(r.started_at)}<br>${esc(r.feedback_text || "")}
            </div></div></div>`).join("")}` : ""}
      </section>`);
    const msg = document.getElementById("pa-aicall-msg");
    document.getElementById("pa-aicall-form").onsubmit =
      async (ev) => {
        ev.preventDefault();
        const f = ev.target;
        const btn = f.querySelector("button[type=submit]");
        btn.disabled = true;
        try {
          const r = await API.rpc("admin_ai_call_settings_save", {
            p_token: tok,
            p: {
              absence_enabled: f.absence_enabled.checked,
              absence_time: f.absence_time.value,
              fee_enabled: f.fee_enabled.checked,
              fee_day: Number(f.fee_day.value),
              fee_time: f.fee_time.value,
              max_retries: Number(f.max_retries.value),
              retry_gap_minutes: Number(f.retry_gap_minutes.value),
              batch_size: Number(f.batch_size.value)
            }
          });
          msg.innerHTML = alertBox("ok",
            (r && r.message_bn) || "সেটিংস সংরক্ষণ হয়েছে।");
        } catch (e) {
          msg.innerHTML = alertBox("error", e.message);
        } finally { btn.disabled = false; }
      };
    document.querySelectorAll("[data-ai-send]").forEach((b) => {
      b.onclick = async () => {
        if (!confirm(b.dataset.aiSend === "absence"
          ? "আজকের অনুপস্থিত শিক্ষার্থীদের অভিভাবককে এখনই AI কল পাঠাবেন?"
          : "বেতন বকেয়া থাকা অভিভাবকদের এখনই AI কল পাঠাবেন?")) return;
        b.disabled = true;
        try {
          const r = await API.rpc("admin_ai_call_send_now", {
            p_token: tok, p_kind: b.dataset.aiSend
          });
          msg.innerHTML = alertBox("ok",
            (r && r.message_bn) || "কল queue-তে বসেছে।");
          setTimeout(() => pageAdminAiCalls(), 1200);
        } catch (e) {
          msg.innerHTML = alertBox("error", e.message);
          b.disabled = false;
        }
      };
    });
    document.querySelectorAll("[data-ai-cancel]").forEach((b) => {
      b.onclick = async () => {
        b.disabled = true;
        try {
          await API.rpc("admin_ai_call_cancel", {
            p_token: tok, p_job_id: b.dataset.aiCancel
          });
          pageAdminAiCalls();
        } catch (e) {
          msg.innerHTML = alertBox("error", e.message);
          b.disabled = false;
        }
      };
    });
    if (demo) return;
    const keyMsg = document.getElementById("pa-aikey-msg");
    async function keyAction(action, apiKey) {
      const r = await fetch(paApiBase() + "/api/institution-ai-key", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ token: tok, action, apiKey })
      });
      const data = await r.json().catch(() => ({}));
      if (!r.ok || !data.ok) {
        throw new Error(data.message_bn ||
          "কাজটা হয়নি। আবার চেষ্টা করুন।");
      }
      return data;
    }
    document.getElementById("pa-aikey-form").onsubmit =
      async (ev) => {
        ev.preventDefault();
        const input = ev.target.apiKey;
        const btn = ev.target.querySelector("button[type=submit]");
        btn.disabled = true;
        keyMsg.innerHTML = alertBox("info",
          "key পরীক্ষা করা হচ্ছে…");
        try {
          const data = await keyAction("save", input.value.trim());
          input.value = "";
          keyMsg.innerHTML = alertBox("ok", data.message_bn);
          setTimeout(() => pageAdminAiCalls(), 1500);
        } catch (e) {
          keyMsg.innerHTML = alertBox("error", e.message);
          btn.disabled = false;
        }
      };
    const testBtn = document.getElementById("pa-aikey-test");
    if (testBtn) testBtn.onclick = async () => {
      testBtn.disabled = true;
      try {
        const data = await keyAction("test");
        keyMsg.innerHTML = alertBox("ok", data.message_bn);
      } catch (e) {
        keyMsg.innerHTML = alertBox("error", e.message);
      } finally { testBtn.disabled = false; }
    };
    const delBtn = document.getElementById("pa-aikey-delete");
    if (delBtn) delBtn.onclick = async () => {
      if (!confirm("API key মুছে ফেলবেন? মুছলে সহকারী ও AI কল বন্ধ হয়ে যাবে।")) return;
      delBtn.disabled = true;
      try {
        const data = await keyAction("delete");
        keyMsg.innerHTML = alertBox("ok", data.message_bn);
        setTimeout(() => pageAdminAiCalls(), 1200);
      } catch (e) {
        keyMsg.innerHTML = alertBox("error", e.message);
        delBtn.disabled = false;
      }
    };
  }

  // ---------- step79: অভিভাবকের ওয়েবসাইটে AI কল ধরা ----------
  // অ্যাপে একই কল push দিয়ে বাজবে (HM-এর অ্যাপের কাজ);
  // ওয়েবসাইটে guardian panel poll করে এখানে ধরতে পারবেন।
  let paAiCall = null; // চলতি AI কল session
  let paAiCallSeenId = "";
  async function paAiCallPollOnce() {
    const g = store.guardian;
    if (!g || !g.token || paAiCall) return;
    if (paCall && !paCall.done) return; // মানুষের কল চলছে
    let r;
    try {
      r = await API.rpc("guardian_ai_call_pending",
        { p_token: g.token });
    } catch (_) { return; }
    const call = r && r.call;
    if (!call || !call.id || call.id === paAiCallSeenId) return;
    if (call.status !== "ringing") return;
    paAiCallSeenId = call.id;
    paAiCallShowIncoming(g, call);
  }
  function paAiCallShowIncoming(g, call) {
    const back = document.createElement("div");
    back.className = "modal-back pa-call-back";
    back.innerHTML = `
      <div class="modal pa-call-modal" role="dialog"
        aria-label="প্রতিষ্ঠান থেকে কল">
        <p class="pa-call-sub">${esc(call.institution_name || settings().name || "")}</p>
        <h2 class="pa-call-title">সহকারীর কল</h2>
        <p class="pa-call-sub">${esc(call.student_name || "")} সম্পর্কে
          কথা বলতে চাইছেন</p>
        <p class="pa-call-status" id="pa-aicall-status">কল আসছে…</p>
        <div class="pa-call-controls">
          <button type="button" class="btn pa-call-answer" id="pa-aicall-accept">ধরুন</button>
          <button type="button" class="btn danger" id="pa-aicall-decline">কাটুন</button>
        </div>
      </div>`;
    document.body.appendChild(back);
    const session = { back, call, token: g.token, done: false,
      ws: null, stream: null, audioCtx: null, processor: null,
      playCtx: null, nextPlayTime: 0, playing: [],
      savedReason: "", savedFeedback: "", timer: null };
    paAiCall = session;
    // রিংয়ের সময় পেরিয়ে গেলে পর্দা সরবে
    const ms = Math.max(5000,
      new Date(call.expires_at).getTime() - Date.now());
    session.timer = setTimeout(() => {
      if (!session.done && !session.ws) paAiCallFinish(session,
        "কলের সময় শেষ হয়ে গেছে। পরে আবার কল যাবে।");
    }, ms);
    back.querySelector("#pa-aicall-decline").onclick = async () => {
      try {
        await API.rpc("guardian_ai_call_update", {
          p_token: g.token, p_job_id: call.id,
          p: { action: "decline" }
        });
      } catch (_) {}
      paAiCallFinish(session, "");
    };
    back.querySelector("#pa-aicall-accept").onclick = () =>
      paAiCallAccept(session);
  }
  function paAiCallStatus(session, text) {
    const el = session.back.querySelector("#pa-aicall-status");
    if (el) el.textContent = text;
  }
  function paAiCallFinish(session, message) {
    if (session.done) return;
    session.done = true;
    if (session.timer) clearTimeout(session.timer);
    if (session.processor) {
      try { session.processor.disconnect(); } catch (_) {}
    }
    if (session.stream) {
      session.stream.getTracks().forEach((t) => t.stop());
    }
    if (session.audioCtx) session.audioCtx.close().catch(() => {});
    if (session.playCtx) session.playCtx.close().catch(() => {});
    if (session.ws) { try { session.ws.close(); } catch (_) {} }
    if (message) {
      paAiCallStatus(session, message);
      const btns = session.back.querySelector(".pa-call-controls");
      if (btns) btns.innerHTML =
        `<button type="button" class="btn" id="pa-aicall-close">বন্ধ করুন</button>`;
      const close = session.back.querySelector("#pa-aicall-close");
      if (close) close.onclick = () => session.back.remove();
      setTimeout(() => session.back.remove(), 6000);
    } else {
      session.back.remove();
    }
    if (paAiCall === session) paAiCall = null;
  }
  function paAiB64(buf) {
    let bin = "";
    const bytes = new Uint8Array(buf);
    for (let i = 0; i < bytes.length; i += 8192) {
      bin += String.fromCharCode.apply(null,
        bytes.subarray(i, i + 8192));
    }
    return btoa(bin);
  }
  function paAiPlay(session, b64) {
    const bin = atob(b64);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    const pcm = new Int16Array(bytes.buffer);
    if (!session.playCtx) {
      session.playCtx = new (window.AudioContext ||
        window.webkitAudioContext)({ sampleRate: 24000 });
      session.nextPlayTime = 0;
    }
    const ctx = session.playCtx;
    const buf = ctx.createBuffer(1, pcm.length, 24000);
    const ch = buf.getChannelData(0);
    for (let i = 0; i < pcm.length; i++) ch[i] = pcm[i] / 32768;
    const src = ctx.createBufferSource();
    src.buffer = buf;
    src.connect(ctx.destination);
    const at = Math.max(ctx.currentTime, session.nextPlayTime);
    src.start(at);
    session.nextPlayTime = at + buf.duration;
    session.playing.push(src);
    src.onended = () => {
      session.playing = session.playing.filter((x) => x !== src);
    };
  }
  async function paAiCallAccept(session) {
    const g = store.guardian;
    paAiCallStatus(session, "মাইক চালু হচ্ছে…");
    try {
      const acc = await API.rpc("guardian_ai_call_update", {
        p_token: session.token, p_job_id: session.call.id,
        p: { action: "accept" }
      });
      if (!acc || acc.ok === false) {
        throw new Error("কলের সময় শেষ হয়ে গেছে। পরে আবার কল যাবে।");
      }
      session.stream = await navigator.mediaDevices.getUserMedia({
        audio: { echoCancellation: true, noiseSuppression: true }
      });
      const r = await fetch(paApiBase() + "/api/ai-call-token", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          token: session.token, job_id: session.call.id
        })
      });
      const data = await r.json().catch(() => ({}));
      if (!r.ok || !data.token) {
        throw new Error(data.message_bn ||
          "কল চালু করা যাচ্ছে না। পরে আবার কল যাবে।");
      }
      const ws = new WebSocket(data.wsUrl +
        "?access_token=" + encodeURIComponent(data.token));
      session.ws = ws;
      ws.binaryType = "arraybuffer";
      ws.onopen = () => {
        ws.send(JSON.stringify({
          setup: { model: "models/" + data.model }
        }));
        // মাইক থেকে PCM16 16kHz পাঠানো
        session.audioCtx = new (window.AudioContext ||
          window.webkitAudioContext)();
        const src = session.audioCtx.createMediaStreamSource(
          session.stream);
        session.processor =
          session.audioCtx.createScriptProcessor(4096, 1, 1);
        const ratio = session.audioCtx.sampleRate / 16000;
        session.processor.onaudioprocess = (e) => {
          if (session.done || ws.readyState !== WebSocket.OPEN) return;
          const input = e.inputBuffer.getChannelData(0);
          const outLen = Math.floor(input.length / ratio);
          const pcm = new Int16Array(outLen);
          for (let i = 0; i < outLen; i++) {
            const v = Math.max(-1, Math.min(1,
              input[Math.floor(i * ratio)]));
            pcm[i] = v < 0 ? v * 0x8000 : v * 0x7fff;
          }
          ws.send(JSON.stringify({
            realtimeInput: { audio: {
              mimeType: "audio/pcm;rate=16000",
              data: paAiB64(pcm.buffer)
            } }
          }));
        };
        src.connect(session.processor);
        session.processor.connect(session.audioCtx.destination);
      };
      ws.onmessage = async (event) => {
        let raw = event.data;
        if (raw instanceof ArrayBuffer) {
          raw = new TextDecoder().decode(raw);
        }
        let msg;
        try { msg = JSON.parse(raw); } catch (_) { return; }
        if (msg.setupComplete) {
          paAiCallStatus(session, "কথা চলছে…");
          ws.send(JSON.stringify({
            clientContent: {
              turns: [{ role: "user", parts: [{ text:
                "(কল যুক্ত হয়েছে। তুমিই প্রথমে সালাম দিয়ে কথা শুরু করো।)" }] }],
              turnComplete: true
            }
          }));
          return;
        }
        if (msg.toolCall) {
          const responses = [];
          for (const call of msg.toolCall.functionCalls || []) {
            const args = call.args || {};
            if (call.name === "save_feedback") {
              session.savedReason =
                String(args.reason || session.savedReason || "");
              session.savedFeedback =
                String(args.feedback || session.savedFeedback || "");
              if (args.leave_days !== undefined &&
                  args.leave_days !== null) {
                session.savedLeaveDays = Number(args.leave_days);
              }
              if (args.institution_informed !== undefined &&
                  args.institution_informed !== null) {
                session.savedInformed =
                  args.institution_informed === true;
              }
              try {
                await API.rpc("guardian_ai_call_update", {
                  p_token: session.token,
                  p_job_id: session.call.id,
                  p: { action: "result",
                    reason: session.savedReason,
                    feedback: session.savedFeedback,
                    leave_days: session.savedLeaveDays ?? null,
                    institution_informed:
                      session.savedInformed ?? null }
                });
              } catch (_) {}
              responses.push({ id: call.id, name: call.name,
                response: { result: "সংরক্ষণ হয়েছে" } });
            } else if (call.name === "end_call") {
              responses.push({ id: call.id, name: call.name,
                response: { result: "ok" } });
              try {
                await API.rpc("guardian_ai_call_update", {
                  p_token: session.token,
                  p_job_id: session.call.id,
                  p: { action: "end",
                    reason: session.savedReason,
                    feedback: session.savedFeedback,
                    leave_days: session.savedLeaveDays ?? null,
                    institution_informed:
                      session.savedInformed ?? null }
                });
              } catch (_) {}
              setTimeout(() => paAiCallFinish(session,
                "কল শেষ হয়েছে। ধন্যবাদ।"), 2500);
            } else {
              responses.push({ id: call.id, name: call.name,
                response: { result: "ok" } });
            }
          }
          if (responses.length &&
              ws.readyState === WebSocket.OPEN) {
            ws.send(JSON.stringify({
              toolResponse: { functionResponses: responses }
            }));
          }
          return;
        }
        const sc = msg.serverContent;
        if (!sc) return;
        if (sc.interrupted) {
          session.playing.forEach((x) => {
            try { x.stop(); } catch (_) {}
          });
          session.playing = [];
          session.nextPlayTime = 0;
        }
        ((sc.modelTurn && sc.modelTurn.parts) || []).forEach((p) => {
          if (p.inlineData && p.inlineData.data) {
            paAiPlay(session, p.inlineData.data);
          }
        });
      };
      ws.onerror = () => paAiCallFinish(session,
        "সংযোগে সমস্যা হয়েছে। পরে আবার কল যাবে।");
      ws.onclose = () => {
        if (!session.done) paAiCallFinish(session,
          "কল শেষ হয়েছে। ধন্যবাদ।");
      };
      // কাটার বাটন এখন কথা শেষ করার বাটন
      const decline = session.back.querySelector(
        "#pa-aicall-decline");
      if (decline) {
        decline.textContent = "কল শেষ করুন";
        decline.onclick = async () => {
          try {
            await API.rpc("guardian_ai_call_update", {
              p_token: session.token, p_job_id: session.call.id,
              p: { action: "end",
                reason: session.savedReason,
                feedback: session.savedFeedback,
                leave_days: session.savedLeaveDays ?? null,
                institution_informed:
                  session.savedInformed ?? null }
            });
          } catch (_) {}
          paAiCallFinish(session, "কল শেষ হয়েছে। ধন্যবাদ।");
        };
      }
      const accept = session.back.querySelector("#pa-aicall-accept");
      if (accept) accept.remove();
      if (session.timer) clearTimeout(session.timer);
      session.timer = setTimeout(() => paAiCallFinish(session,
        "সময় শেষ হয়েছে। ধন্যবাদ।"),
        (data.maxSeconds || 300) * 1000);
    } catch (e) {
      paAiCallFinish(session,
        e.message || "কল ধরা যায়নি। পরে আবার কল যাবে।");
    }
  }


  // ---------- step79: অভিভাবক নিজে সহকারীকে কল ----------
  // লগইন-করা প্যানেল থেকে কল = চেনা অভিভাবক; সহকারী তাঁর
  // সন্তানের হাজিরা/বেতনের হিসাব জেনে কথা বলবে। ডেমোতে নেই।
  async function paGuardianAssistantCall() {
    const g = store.guardian;
    if (!g || !g.token || paAiCall) return;
    if (paCall && !paCall.done) return;
    const back = document.createElement("div");
    back.className = "modal-back pa-call-back";
    back.innerHTML = `
      <div class="modal pa-call-modal" role="dialog"
        aria-label="সহকারীকে কল">
        <p class="pa-call-sub">${esc(settings().name || "")}</p>
        <h2 class="pa-call-title">সহকারী</h2>
        <p class="pa-call-status" id="pa-aicall-status">কল যাচ্ছে…</p>
        <div class="pa-call-controls">
          <button type="button" class="btn danger"
            id="pa-aicall-decline">কল শেষ করুন</button>
        </div>
      </div>`;
    document.body.appendChild(back);
    const session = { back, call: { id: "" }, token: g.token,
      done: false, ws: null, stream: null, audioCtx: null,
      processor: null, playCtx: null, nextPlayTime: 0,
      playing: [], savedFeedback: "", timer: null,
      inboundSessionId: "" };
    paAiCall = session;
    const finish = async (message) => {
      if (session.inboundSessionId) {
        try {
          await fetch(paApiBase() +
            "/api/guardian-assistant-token", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ token: g.token,
              action: "end",
              session_id: session.inboundSessionId,
              feedback: session.savedFeedback || "" })
          });
        } catch (_) {}
        session.inboundSessionId = "";
      }
      paAiCallFinish(session, message);
    };
    back.querySelector("#pa-aicall-decline").onclick =
      () => finish("কল শেষ হয়েছে। ধন্যবাদ।");
    try {
      session.stream = await navigator.mediaDevices.getUserMedia({
        audio: { echoCancellation: true, noiseSuppression: true }
      });
      const r = await fetch(paApiBase() +
        "/api/guardian-assistant-token", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ token: g.token })
      });
      const data = await r.json().catch(() => ({}));
      if (!r.ok || !data.token) {
        throw new Error(data.message_bn ||
          "কল চালু করা যাচ্ছে না। আবার চেষ্টা করুন।");
      }
      session.inboundSessionId = data.session_id || "";
      const ws = new WebSocket(data.wsUrl +
        "?access_token=" + encodeURIComponent(data.token));
      session.ws = ws;
      ws.binaryType = "arraybuffer";
      ws.onopen = () => {
        ws.send(JSON.stringify({
          setup: { model: "models/" + data.model } }));
        session.audioCtx = new (window.AudioContext ||
          window.webkitAudioContext)();
        const src = session.audioCtx.createMediaStreamSource(
          session.stream);
        session.processor =
          session.audioCtx.createScriptProcessor(4096, 1, 1);
        const ratio = session.audioCtx.sampleRate / 16000;
        session.processor.onaudioprocess = (e) => {
          if (session.done || ws.readyState !== WebSocket.OPEN) return;
          const input = e.inputBuffer.getChannelData(0);
          const outLen = Math.floor(input.length / ratio);
          const pcm = new Int16Array(outLen);
          for (let i = 0; i < outLen; i++) {
            const v = Math.max(-1, Math.min(1,
              input[Math.floor(i * ratio)]));
            pcm[i] = v < 0 ? v * 0x8000 : v * 0x7fff;
          }
          ws.send(JSON.stringify({ realtimeInput: { audio: {
            mimeType: "audio/pcm;rate=16000",
            data: paAiB64(pcm.buffer) } } }));
        };
        src.connect(session.processor);
        session.processor.connect(session.audioCtx.destination);
      };
      ws.onmessage = async (event) => {
        let raw = event.data;
        if (raw instanceof ArrayBuffer) {
          raw = new TextDecoder().decode(raw);
        }
        let msg;
        try { msg = JSON.parse(raw); } catch (_) { return; }
        if (msg.setupComplete) {
          paAiCallStatus(session, "কথা চলছে…");
          ws.send(JSON.stringify({ clientContent: {
            turns: [{ role: "user", parts: [{ text:
              "(অভিভাবক কল করেছেন। তুমিই প্রথমে সালাম দিয়ে কথা শুরু করো।)" }] }],
            turnComplete: true } }));
          return;
        }
        if (msg.toolCall) {
          const responses = [];
          for (const call of msg.toolCall.functionCalls || []) {
            const args = call.args || {};
            if (call.name === "save_feedback") {
              session.savedFeedback =
                String(args.feedback || session.savedFeedback || "");
            }
            responses.push({ id: call.id, name: call.name,
              response: { result: "সংরক্ষণ হয়েছে" } });
            if (call.name === "end_call") {
              setTimeout(() =>
                finish("কল শেষ হয়েছে। ধন্যবাদ।"), 2500);
            }
          }
          if (responses.length &&
              ws.readyState === WebSocket.OPEN) {
            ws.send(JSON.stringify({ toolResponse: {
              functionResponses: responses } }));
          }
          return;
        }
        const sc = msg.serverContent;
        if (!sc) return;
        if (sc.interrupted) {
          session.playing.forEach((x) => {
            try { x.stop(); } catch (_) {} });
          session.playing = [];
          session.nextPlayTime = 0;
        }
        ((sc.modelTurn && sc.modelTurn.parts) || []).forEach((pt) => {
          if (pt.inlineData && pt.inlineData.data) {
            paAiPlay(session, pt.inlineData.data);
          }
        });
      };
      ws.onerror = () => finish(
        "সংযোগে সমস্যা হয়েছে। আবার চেষ্টা করুন।");
      ws.onclose = () => {
        if (!session.done) finish("কল শেষ হয়েছে। ধন্যবাদ।");
      };
      session.timer = setTimeout(() =>
        finish("সময় শেষ হয়েছে। ধন্যবাদ।"),
        (data.maxSeconds || 300) * 1000);
    } catch (e) {
      finish(e.message || "কল চালু করা যায়নি।");
    }
  }

  async function pageAdminAssistant() {
    if (!adminGuard()) return;
    if (!isInstitutionAdmin()) { location.hash = "#/admin/students"; return; }
    adminShell("assistant", `<div class="spinner">লোড হচ্ছে…</div>`);
    const tok = store.admin.token;
    let notes = [];
    try {
      notes = await API.rpc("admin_assistant_notes", { p_token: tok });
    } catch (e) { adminError(e); return; }
    const apiBase = location.hostname === "pathangon.com" ||
      location.hostname === "www.pathangon.com"
      ? "" : "https://pathangon.com";
    const noteRow = (n) => `
      <div class="pa-note-row">
        <div>${esc(n.body)}
          <div class="muted" style="font-size:.85rem">
            ${n.source === "chat" ? "চ্যাটে শেখানো" : "লিখে শেখানো"} ·
            ${bnDate(n.created_at)}</div></div>
        <button class="btn danger small" type="button"
          data-note-del="${n.id}">মুছুন</button>
      </div>`;
    adminShell("assistant", `
      <section class="card">
        <h2>সহকারী শেখান</h2>
        <p class="muted">আপনার ওয়েবসাইটের সহকারী ভিজিটরদের এই
          প্রতিষ্ঠানের নিয়ম-শৃঙ্খলা, সুবিধা আর ভর্তির কথা বলবে।
          প্রতিষ্ঠানের নাম, ঠিকানা, ভর্তির তথ্য, নোটিশ সে নিজে থেকেই
          জানে। এর বাইরে যা শেখাতে চান, এখানে লিখে দিন বা নিচে
          চ্যাট করে শেখান — শেখানো কথা সঙ্গে সঙ্গে কার্যকর হবে।</p>
        <div id="pa-note-msg"></div>
        <form id="pa-note-form">
          <label>লিখে শেখান</label>
          <textarea name="body" rows="3" maxlength="2000"
            placeholder="যেমন: ভর্তি চলবে ১৫ জানুয়ারি পর্যন্ত। আবাসিক ছাত্রদের মাসিক খরচ ৩,৫০০ টাকা।"></textarea>
          <div class="btn-row"><button class="btn" type="submit">
            শেখান</button></div>
        </form>
        <h3 style="margin:18px 0 6px">শেখানো কথা (${notes.length})</h3>
        <div id="pa-note-list">
          ${notes.length ? notes.map(noteRow).join("")
            : `<p class="muted">এখনো কিছু শেখানো হয়নি।</p>`}
        </div>
      </section>
      <section class="card">
        <h2>চ্যাট করে শেখান</h2>
        <p class="muted">সহকারীর সঙ্গে কথা বলে শেখান। যেমন বলুন:
          "মনে রেখো, শুক্রবার অফিস বন্ধ থাকে" — সে বুঝে মনে রাখবে,
          তারপর ভিজিটরদের সেভাবেই বলবে।</p>
        <div class="pa-teach-chat" id="pa-teach-chat"></div>
        <form id="pa-teach-form" class="pa-chat-form"
          style="border:0;padding:10px 0 0">
          <input id="pa-teach-input" type="text" maxlength="2000"
            placeholder="সহকারীকে শেখান…" autocomplete="off">
          <button type="submit">পাঠান</button>
        </form>
      </section>`);
    const msg = document.getElementById("pa-note-msg");
    const list = document.getElementById("pa-note-list");
    async function reloadNotes() {
      notes = await API.rpc("admin_assistant_notes", { p_token: tok });
      list.innerHTML = notes.length ? notes.map(noteRow).join("")
        : `<p class="muted">এখনো কিছু শেখানো হয়নি।</p>`;
      bindDelete();
    }
    function bindDelete() {
      list.querySelectorAll("[data-note-del]").forEach((b) => {
        b.onclick = async () => {
          if (!confirm("এই শেখানো কথাটা মুছে ফেলবেন?")) return;
          b.disabled = true;
          try {
            await API.rpc("admin_assistant_delete_note",
              { p_token: tok, p_id: b.dataset.noteDel });
            msg.innerHTML = alertBox("ok", "মুছে ফেলা হয়েছে।");
            await reloadNotes();
          } catch (e) {
            msg.innerHTML = alertBox("error", e.message);
            b.disabled = false;
          }
        };
      });
    }
    bindDelete();
    document.getElementById("pa-note-form").onsubmit = async (ev) => {
      ev.preventDefault();
      const body = ev.target.body.value.trim();
      if (!body) {
        msg.innerHTML = alertBox("error", "শেখানোর কথা লিখুন।");
        return;
      }
      const btn = ev.target.querySelector("button");
      btn.disabled = true;
      try {
        await API.rpc("admin_assistant_add_note",
          { p_token: tok, p_body: body, p_source: "written" });
        ev.target.reset();
        msg.innerHTML = alertBox("ok",
          "শেখানো হয়েছে। এখন থেকে সহকারী ভিজিটরদের এভাবেই বলবে।");
        await reloadNotes();
      } catch (e) {
        msg.innerHTML = alertBox("error", e.message);
      } finally { btn.disabled = false; }
    };
    // চ্যাট করে শেখানো
    const chatBox = document.getElementById("pa-teach-chat");
    const teachHistory = [];
    let teachBusy = false;
    const addTeachMsg = (text, cls) => {
      const div = document.createElement("div");
      div.className = "pa-msg " + cls;
      div.textContent = text;
      chatBox.appendChild(div);
      chatBox.scrollTop = chatBox.scrollHeight;
      return div;
    };
    addTeachMsg("আসসালামু আলাইকুম। আমি আপনার প্রতিষ্ঠানের সহকারী। " +
      "আমাকে যা শেখাতে চান বলুন, আমি মনে রেখে ভিজিটরদের সেভাবেই বলব।",
      "bot");
    document.getElementById("pa-teach-form").onsubmit = async (ev) => {
      ev.preventDefault();
      const input = document.getElementById("pa-teach-input");
      const text = input.value.trim();
      if (!text || teachBusy) return;
      teachBusy = true;
      input.value = "";
      addTeachMsg(text, "user");
      const typing = addTeachMsg("লিখছে…", "bot typing");
      try {
        const r = await fetch(apiBase + "/api/institute-teach", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            slug: API.slug, token: tok, message: text,
            history: teachHistory
          })
        });
        const data = await r.json().catch(() => ({}));
        typing.remove();
        if (r.status === 200 && data.reply) {
          addTeachMsg(data.reply, "bot");
          teachHistory.push(
            { role: "user", text },
            { role: "model", text: data.reply });
          if (data.saved) await reloadNotes();
        } else if (data.error === "daily_limit") {
          addTeachMsg("দুঃখিত, আজকের শেখানোর সীমা শেষ। কাল আবার " +
            "চেষ্টা করুন, অথবা উপরে লিখে শেখান।", "bot");
        } else {
          addTeachMsg("দুঃখিত, এখন উত্তর দেওয়া যাচ্ছে না। উপরে " +
            "লিখে শেখাতে পারবেন।", "bot");
        }
      } catch (_) {
        typing.remove();
        addTeachMsg("দুঃখিত, সংযোগে সমস্যা হচ্ছে। উপরে লিখে " +
          "শেখাতে পারবেন।", "bot");
      } finally {
        teachBusy = false;
        input.focus();
      }
    };
  }

  async function pageAdminSajan() {
    if (!adminGuard()) return;
    if (!isInstitutionAdmin()) { location.hash = "#/admin/students"; return; }
    adminShell("sajan", `<div class="spinner">লোড হচ্ছে…</div>`);
    const tok = store.admin.token;
    const tryRpc = async (name, args) => {
      try { return await API.rpc(name, args); } catch (_) { return null; }
    };
    let s;
    try {
      s = await API.rpc("admin_get_settings", { p_token: tok });
    } catch (e) { adminError(e); return; }
    const tplSecs = templateSections();
    const hasSec = (k) => tplSecs.includes(k);
    const [teachers0, notices0, gallery0, classes0] = await Promise.all([
      hasSec("teachers") && moduleOn("teachers") ? tryRpc("admin_list_teachers", { p_token: tok }) : null,
      hasSec("notices") && moduleOn("notices") ? tryRpc("admin_list_notices", { p_token: tok }) : null,
      hasSec("gallery") && moduleOn("gallery") ? tryRpc("admin_list_gallery", { p_token: tok }) : null,
      hasSec("departments") ? tryRpc("admin_list_classes", { p_token: tok }) : null,
    ]);
    let teachers = teachers0 || [], notices = notices0 || [],
        gallery = gallery0 || [], classes = classes0 || [];
    const school = isSchool();
    const classLabel = school ? "শ্রেণি" : "জামাত";
    const principalLabel = school ? "প্রধান শিক্ষক" : "মুহতামিম";
    const secs = s.site_sections || {};
    const imgField = (key, label, current, hint) => `
      <label>${label}</label>
      <input type="file" accept="image/*" data-sajan-img="${key}">
      ${hint ? `<p class="muted">${hint}</p>` : ""}
      <div style="margin-top:8px;display:flex;gap:10px;align-items:flex-end">
        <img class="photo-preview" id="sajan-img-${key}" alt=""
             src="${esc(safeImgUrl(current || ""))}" ${current ? "" : `style="display:none"`}>
        <button class="btn plain small" type="button" data-sajan-img-remove="${key}"
                ${current ? "" : `style="display:none"`}>ছবি সরান</button>
      </div>`;
    const saveBtn = `<div class="btn-row"><button class="btn" type="submit">সংরক্ষণ করুন</button></div>`;
    adminShell("sajan", `
      <section class="card"><h2>ওয়েবসাইট সাজান</h2>
        <p class="muted">এখান থেকে নিজের হাতে ওয়েবসাইটের সব অংশ সাজান। প্রতিটা কার্ডে
        বদলে <strong>সংরক্ষণ করুন</strong> চাপলেই ডেটাবেসে save হয়ে ওয়েবসাইটে দেখাবে।
        <a href="#/" target="_blank" rel="noopener">ওয়েবসাইটটা খুলে দেখুন</a></p>
        <p class="muted">আপনার টেমপ্লেট: <strong>${esc((SITE_TEMPLATES.find((t) => t.id === siteTemplate()) || {}).name || siteTemplate())}</strong>
        — টেমপ্লেট বদলানো যাবে না, প্রথমে যেটা বেছে নেওয়া হয়েছে সেটাই থাকবে।
        নিচে শুধু এই টেমপ্লেটের অংশগুলোই আছে।</p>
      </section>

      <section class="card"><h2>নাম ও লোগো</h2>
        <div id="sajan-msg-name"></div>
        <form class="sajan-form" data-msg="sajan-msg-name">
          <div class="grid2">
            <div><label>প্রতিষ্ঠানের নাম</label><input name="name" value="${esc(s.name || "")}"></div>
            <div><label>স্লোগান</label><input name="slogan" value="${esc(s.slogan || "")}"></div>
          </div>
          ${imgField("logo_data", "লোগো", s.logo_data, "")}
          ${saveBtn}
        </form></section>

      <section class="card"><h2>হিরো (হোমপেজের প্রথম অংশ)</h2>
        <div id="sajan-msg-hero"></div>
        <form class="sajan-form" data-msg="sajan-msg-hero">
          <label>বড় শিরোনাম</label>
          <input name="hero_title" value="${esc(s.hero_title || "")}"
                 placeholder="খালি রাখলে স্লোগান দেখাবে">
          <label>শিরোনামের নিচের লেখা</label>
          <textarea name="hero_text" rows="3"
            placeholder="খালি রাখলে ‘আমাদের সম্পর্কে’ লেখার শুরুটা দেখাবে">${esc(s.hero_text || "")}</textarea>
          ${imgField("hero_photo_data", "হিরোর ছবি", s.hero_photo_data,
                     "খালি রাখলে গ্যালারি/নিজস্ব ছবি দেখাবে।")}
          <label>প্রিভিউ (লিখলেই বদলাবে)</label>
          <div class="hero-preview" id="sajan-hero-preview">
            <div class="hero-preview-title" id="sajan-hero-title"></div>
            <p class="hero-preview-text" id="sajan-hero-text"></p>
          </div>
          ${saveBtn}
        </form></section>

      ${hasSec("about") ? `      <section class="card"><h2>আমাদের সম্পর্কে</h2>
        <div id="sajan-msg-about"></div>
        <form class="sajan-form" data-msg="sajan-msg-about">
          <label>সম্পর্কে লেখা</label>
          <textarea name="about" rows="5">${esc(s.about || "")}</textarea>
          <label>ভর্তির তথ্য</label>
          <textarea name="admission_info" rows="3">${esc(s.admission_info || "")}</textarea>
          ${saveBtn}
        </form></section>` : ""}}

      ${hasSec("principal") ? `      <section class="card"><h2>${principalLabel}ের বার্তা</h2>
        <div id="sajan-msg-principal"></div>
        <form class="sajan-form" data-msg="sajan-msg-principal">
          <div class="grid2">
            <div><label>নাম</label><input name="principal_name" value="${esc(s.principal_name || "")}"
                 placeholder="খালি রাখলে শিক্ষক তালিকা থেকে ${principalLabel}ের নাম আসবে"></div>
            <div><label>পদবি</label><input name="principal_designation"
                 value="${esc(s.principal_designation || "")}" placeholder="${principalLabel}"></div>
          </div>
          <label>বার্তা</label>
          <textarea name="principal_message" rows="4"
            placeholder="বার্তা লিখলেই হোমপেজে এই অংশ দেখাবে">${esc(s.principal_message || "")}</textarea>
          ${imgField("principal_photo_data", "ছবি", s.principal_photo_data, "")}
          ${saveBtn}
        </form></section>` : ""}}

      ${hasSec("teachers") ? `      <section class="card"><h2>শিক্ষক তালিকা</h2>
        <div id="sajan-msg-teachers"></div>
        ${moduleOn("teachers") ? `
        <p class="muted">এই তালিকাই ওয়েবসাইটে দেখায়। বেতন ও মোবাইলের কাজ
          <a href="#/admin/teachers">শিক্ষক ও বেতন পেজে</a>।</p>
        <div id="sajan-teacher-list"></div>
        <form id="sajan-teacher-form"><input type="hidden" name="id">
          <div class="grid2">
            <div><label>শিক্ষকের নাম *</label><input name="name" required></div>
            <div><label>পদবি</label><input name="designation" placeholder="যেমন: ${school ? "সহকারী শিক্ষক" : "মুহাদ্দিস"}"></div>
          </div>
          ${imgField("teacher_photo", "শিক্ষকের ছবি", "", "")}
          <label class="switch-line"><input type="checkbox" name="is_active" checked>
            চালু আছেন (বন্ধ থাকলে ওয়েবসাইটে দেখাবে না)</label>
          <div class="btn-row"><button class="btn" type="submit" id="sajan-teacher-submit">শিক্ষক যোগ করুন</button>
          <button class="btn plain" type="button" id="sajan-teacher-cancel" style="display:none">সম্পাদনা বাতিল</button></div>
        </form>` : `<p class="muted">শিক্ষক মডিউল বন্ধ আছে, তাই শিক্ষক তালিকা এখানে সাজানো যাবে না।</p>`}
      </section>` : ""}}

      ${hasSec("departments") ? `      <section class="card"><h2>বিভাগ ও ${classLabel}</h2>
        <div id="sajan-msg-departments"></div>
        <form class="sajan-form" data-msg="sajan-msg-departments">
          <label>বিভাগসমূহ (প্রতি লাইনে একটি)</label>
          <textarea name="departments" rows="4">${esc(s.departments || "")}</textarea>
          ${saveBtn}
        </form>
        <div id="sajan-class-list" style="margin-top:14px"></div>
        <form id="sajan-class-form"><div class="grid2">
          <div><label>নতুন ${classLabel}ের নাম</label><input name="name" required></div>
          <div><label>শাখা (থাকলে)</label><input name="section" placeholder="যেমন: ক"></div>
        </div><div class="btn-row"><button class="btn" type="submit">${classLabel} যোগ করুন</button>
        <a class="btn plain" href="#/admin/classes">সম্পাদনা / মুছতে যান</a></div></form>
      </section>` : ""}}

      ${hasSec("notices") ? `      <section class="card"><h2>নোটিশ</h2>
        <div id="sajan-msg-notices"></div>
        ${moduleOn("notices") ? `
        <form id="sajan-notice-form">
          <div class="grid2">
            <div><label>শিরোনাম *</label><input name="title" required placeholder="যেমন: ঈদের ছুটির নোটিশ"></div>
            <div><label>তারিখ</label><input name="notice_date" type="date" value="${todayStr()}"></div>
          </div>
          <label>বিবরণ</label><textarea name="body" rows="3"></textarea>
          ${noticeAudienceFields()}
          <div class="btn-row"><button class="btn" type="submit">নোটিশ দিন</button>
          <a class="btn plain" href="#/admin/notices">সব নোটিশ / সম্পাদনা</a></div>
        </form>
        <div id="sajan-notice-list" style="margin-top:14px"></div>`
        : `<p class="muted">নোটিশ মডিউল বন্ধ আছে।</p>`}
      </section>` : ""}}

      ${hasSec("gallery") ? `      <section class="card"><h2>ছবি গ্যালারি</h2>
        <div id="sajan-msg-gallery"></div>
        ${moduleOn("gallery") ? `
        <form id="sajan-gallery-form"><div class="grid2">
          <div><label>ছবি *</label><input name="photo" type="file" accept="image/*" required></div>
          <div><label>শিরোনাম</label><input name="caption" placeholder="যেমন: বার্ষিক মাহফিল"></div>
        </div><div id="sajan-gallery-preview"></div>
        <div class="btn-row"><button class="btn" type="submit">ছবি যোগ করুন</button>
        <a class="btn plain" href="#/admin/gallery">গ্যালারি পেজ</a></div></form>
        <div id="sajan-gallery-list" style="margin-top:14px"></div>`
        : `<p class="muted">গ্যালারি মডিউল বন্ধ আছে।</p>`}
      </section>` : ""}}

      ${hasSec("donation") ? `      <section class="card"><h2>দান / বিকাশ</h2>
        <div id="sajan-msg-donate"></div>
        <form class="sajan-form" data-msg="sajan-msg-donate">
          <label>বিকাশ নম্বর (দান পাঠানোর)</label>
          <input name="bkash_number" value="${esc(s.bkash_number || "")}" inputmode="tel"
                 placeholder="01XXXXXXXXX">
          ${saveBtn}
        </form></section>` : ""}}

      ${hasSec("contact") ? `      <section class="card"><h2>যোগাযোগ</h2>
        <div id="sajan-msg-contact"></div>
        <form class="sajan-form" data-msg="sajan-msg-contact">
          <label>ঠিকানা</label><input name="address" value="${esc(s.address || "")}">
          <div class="grid2">
            <div><label>মোবাইল</label><input name="phone" value="${esc(s.phone || "")}" inputmode="tel"></div>
            <div><label>ইমেইল</label><input name="email" value="${esc(s.email || "")}"></div>
            <div><label>ওয়েবসাইট</label><input name="website" value="${esc(s.website || "")}"></div>
            <div><label>অফিস সময়</label><input name="office_hours" value="${esc(s.office_hours || "")}"
                 placeholder="শনি–বৃহস্পতি, সকাল ৯টা – বিকাল ৪টা"></div>
            <div><label>Facebook লিংক</label><input name="facebook_url" value="${esc(s.facebook_url || "")}"></div>
            <div><label>YouTube লিংক</label><input name="youtube_url" value="${esc(s.youtube_url || "")}"></div>
          </div>
          <label>মানচিত্রের লিংক (Google Maps embed)</label>
          <input name="map_url" value="${esc(s.map_url || "")}">
          ${saveBtn}
        </form></section>` : ""}}

      <section class="card"><h2>হোমপেজের অংশ দেখানো / লুকানো</h2>
        <div id="sajan-msg-sections"></div>
        <form id="sajan-sections-form">
          ${SITE_SECTIONS.filter(([k]) => hasSec(k)).map(([k, label]) => `
            <label class="switch-line"><input type="checkbox" name="sec:${k}"
              ${secs[k] === false ? "" : "checked"}> ${esc(label)}</label>`).join("")}
          <p class="muted">টিক তুলে দিলে ওই অংশ হোমপেজে দেখাবে না। ডেটা মুছবে না।</p>
          ${saveBtn}
        </form></section>`);

    // ----- ছবির ঘর: বাছাই/সরানো মনে রাখা, save-এর সময় পাঠানো -----
    const imgState = {}; // key -> data URL, "" মানে সরানো, না থাকলে ছোঁয়া হয়নি
    document.querySelectorAll("[data-sajan-img]").forEach((input) => {
      input.onchange = async () => {
        const key = input.dataset.sajanImg;
        if (!input.files[0]) return;
        try {
          imgState[key] = key === "logo_data" || key === "teacher_photo"
            ? await compressPhoto(input.files[0])
            : await compressImage(input.files[0], 900, 220000);
          const img = document.getElementById("sajan-img-" + key);
          img.src = imgState[key]; img.style.display = "";
          const rm = document.querySelector(`[data-sajan-img-remove="${key}"]`);
          if (rm) rm.style.display = "";
        } catch (e) {
          const form = input.closest("form");
          const msgEl = form && document.getElementById(form.dataset.msg || "");
          if (msgEl) msgEl.innerHTML = alertBox("error", e.message);
        }
      };
    });
    document.querySelectorAll("[data-sajan-img-remove]").forEach((btn) => {
      btn.onclick = () => {
        const key = btn.dataset.sajanImgRemove;
        imgState[key] = "";
        const img = document.getElementById("sajan-img-" + key);
        img.removeAttribute("src"); img.style.display = "none";
        btn.style.display = "none";
      };
    });

    // ----- হিরো বড় শিরোনামের লাইভ প্রিভিউ -----
    const heroTitleInput = document.querySelector('[name="hero_title"]');
    const heroTextInput = document.querySelector('[name="hero_text"]');
    const renderHeroPreview = () => {
      const t = document.getElementById("sajan-hero-title");
      const x = document.getElementById("sajan-hero-text");
      if (!t || !x) return;
      t.textContent = (heroTitleInput && heroTitleInput.value.trim())
        || s.slogan || s.name || "";
      x.textContent = (heroTextInput && heroTextInput.value.trim())
        || (s.about || "").slice(0, 160);
      const img = document.getElementById("sajan-img-hero_photo_data");
      const box = document.getElementById("sajan-hero-preview");
      if (box) box.style.backgroundImage =
        img && img.src && img.style.display !== "none"
          ? `linear-gradient(rgba(3,57,43,.72),rgba(3,57,43,.72)),url(${img.src})` : "";
    };
    if (heroTitleInput) heroTitleInput.addEventListener("input", renderHeroPreview);
    if (heroTextInput) heroTextInput.addEventListener("input", renderHeroPreview);
    const heroImgInput = document.querySelector('[data-sajan-img="hero_photo_data"]');
    if (heroImgInput) heroImgInput.addEventListener("change",
      () => setTimeout(renderHeroPreview, 350));
    renderHeroPreview();

    // ----- সাধারণ সেটিংস কার্ডের save -----
    document.querySelectorAll(".sajan-form").forEach((form) => {
      form.onsubmit = async (ev) => {
        ev.preventDefault();
        const msgEl = document.getElementById(form.dataset.msg);
        const btn = form.querySelector("button[type=submit]");
        const p = {};
        new FormData(form).forEach((v, k) => { if (typeof v === "string") p[k] = v; });
        form.querySelectorAll("[data-sajan-img]").forEach((input) => {
          const key = input.dataset.sajanImg;
          if (key in imgState) p[key] = imgState[key] || null;
        });
        btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
        try {
          await API.rpc("admin_save_settings", { p_token: tok, p });
          msgEl.innerHTML = alertBox("ok", "সংরক্ষণ হয়েছে। ওয়েবসাইটে এখনই দেখাবে।");
          await loadSite(needsFullSite(location.hash || "#/"));
        } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "সংরক্ষণ করুন"; }
      };
    });

    // ----- অংশ দেখানো/লুকানো -----
    document.getElementById("sajan-sections-form").onsubmit = async (ev) => {
      ev.preventDefault();
      const form = ev.target, msgEl = document.getElementById("sajan-msg-sections");
      const btn = form.querySelector("button[type=submit]");
      const siteSections = Object.assign({}, secs);
      SITE_SECTIONS.filter(([k]) => hasSec(k)).forEach(([k]) => {
        siteSections[k] = form.querySelector(`[name="sec:${k}"]`).checked;
      });
      btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
      try {
        await API.rpc("admin_save_settings",
          { p_token: tok, p: { site_sections: siteSections } });
        msgEl.innerHTML = alertBox("ok", "সংরক্ষণ হয়েছে। হোমপেজে এখনই দেখাবে।");
        await loadSite(needsFullSite(location.hash || "#/"));
      } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
      finally { btn.disabled = false; btn.textContent = "সংরক্ষণ করুন"; }
    };

    // ----- শিক্ষক -----
    if (hasSec("teachers") && moduleOn("teachers")) {
      const listEl = document.getElementById("sajan-teacher-list");
      const form = document.getElementById("sajan-teacher-form");
      const msgEl = document.getElementById("sajan-msg-teachers");
      const teacherPayload = (t, extra) => Object.assign({
        id: t.id || null, name: t.name, designation: t.designation || "",
        mobile: t.mobile || "", joining_date: t.joining_date || null,
        monthly_salary: t.monthly_salary || 0, is_active: !!t.is_active,
        sort_order: t.sort_order || 0,
      }, extra || {});
      const renderTeachers = () => {
        listEl.innerHTML = teachers.length ? teachers.map((t, i) => `
          <div class="switch-row">
            <span style="display:flex;gap:10px;align-items:center">
              ${teacherAva(t, "sajan-ava")}
              <span><strong class="name-font">${esc(t.name)}</strong>
              ${t.designation ? `<br><span class="muted">${esc(t.designation)}</span>` : ""}
              ${t.is_active ? "" : ` <span class="badge off">বন্ধ</span>`}</span>
            </span>
            <span style="white-space:nowrap">
              <button class="btn plain small" data-teach-up="${t.id}" ${i === 0 ? "disabled" : ""}>↑</button>
              <button class="btn plain small" data-teach-down="${t.id}" ${i === teachers.length - 1 ? "disabled" : ""}>↓</button>
              <button class="btn plain small" data-teach-edit="${t.id}">সম্পাদনা</button>
              <button class="btn danger small" data-teach-del="${t.id}">মুছুন</button>
            </span>
          </div>`).join("")
          : `<p class="muted">এখনো কোনো শিক্ষক যোগ হয়নি।</p>`;
        listEl.querySelectorAll("[data-teach-edit]").forEach((btn) => btn.onclick = () => {
          const t = teachers.find((x) => x.id === btn.dataset.teachEdit);
          form.querySelector("[name=id]").value = t.id;
          fld(form, "name").value = t.name;
          fld(form, "designation").value = t.designation || "";
          fld(form, "is_active").checked = !!t.is_active;
          delete imgState.teacher_photo;
          const img = document.getElementById("sajan-img-teacher_photo");
          const rmBtn = document.querySelector('[data-sajan-img-remove="teacher_photo"]');
          if (t.photo_data) { img.src = t.photo_data; img.style.display = "";
            if (rmBtn) rmBtn.style.display = ""; }
          else { img.removeAttribute("src"); img.style.display = "none"; }
          document.getElementById("sajan-teacher-submit").textContent = "হালনাগাদ করুন";
          document.getElementById("sajan-teacher-cancel").style.display = "";
          form.scrollIntoView({ behavior: "smooth" });
        });
        listEl.querySelectorAll("[data-teach-del]").forEach((btn) => btn.onclick = async () => {
          const t = teachers.find((x) => x.id === btn.dataset.teachDel);
          if (!confirm(`"${t.name}"-কে মুছে ফেলবেন? তার সব বেতন রেকর্ডও মুছে যাবে।`)) return;
          try {
            await API.rpc("admin_delete_teacher", { p_token: tok, p_id: t.id });
            teachers = teachers.filter((x) => x.id !== t.id);
            renderTeachers(); await loadSite(needsFullSite(location.hash || "#/"));
          } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        });
        const move = async (idx, dir) => {
          const j = idx + dir;
          if (j < 0 || j >= teachers.length) return;
          const next = teachers.slice();
          [next[idx], next[j]] = [next[j], next[idx]];
          try {
            for (let i = 0; i < next.length; i++) {
              await API.rpc("admin_save_teacher",
                { p_token: tok, p: teacherPayload(next[i], { sort_order: (i + 1) * 10 }) });
              next[i] = Object.assign({}, next[i], { sort_order: (i + 1) * 10 });
            }
            teachers = next; renderTeachers(); await loadSite(needsFullSite(location.hash || "#/"));
          } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        };
        listEl.querySelectorAll("[data-teach-up]").forEach((btn) => btn.onclick = () =>
          move(teachers.findIndex((x) => x.id === btn.dataset.teachUp), -1));
        listEl.querySelectorAll("[data-teach-down]").forEach((btn) => btn.onclick = () =>
          move(teachers.findIndex((x) => x.id === btn.dataset.teachDown), 1));
      };
      const resetTeacherForm = () => {
        form.reset();
        form.querySelector("[name=id]").value = "";
        fld(form, "is_active").checked = true;
        delete imgState.teacher_photo;
        const img = document.getElementById("sajan-img-teacher_photo");
        img.removeAttribute("src"); img.style.display = "none";
        document.getElementById("sajan-teacher-submit").textContent = "শিক্ষক যোগ করুন";
        document.getElementById("sajan-teacher-cancel").style.display = "none";
      };
      document.getElementById("sajan-teacher-cancel").onclick = resetTeacherForm;
      form.onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(form);
        const btn = document.getElementById("sajan-teacher-submit");
        const existing = teachers.find((x) => x.id === fd.get("id")) || {};
        const p = teacherPayload(Object.assign({}, existing, {
          name: fd.get("name"), designation: fd.get("designation"),
          is_active: fld(form, "is_active").checked,
        }));
        if ("teacher_photo" in imgState) p.photo_data = imgState.teacher_photo || null;
        btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
        try {
          await API.rpc("admin_save_teacher", { p_token: tok, p });
          teachers = await API.rpc("admin_list_teachers", { p_token: tok });
          msgEl.innerHTML = alertBox("ok", "শিক্ষকের তথ্য সংরক্ষণ হয়েছে।");
          resetTeacherForm(); renderTeachers(); await loadSite(needsFullSite(location.hash || "#/"));
        } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; }
      };
      renderTeachers();
    }

    if (hasSec("departments")) {
    // ----- জামাত / শ্রেণি -----
    const classListEl = document.getElementById("sajan-class-list");
    const renderClasses = () => {
      classListEl.innerHTML = classes.length
        ? `<p>${classes.map((c) =>
            `<span class="class-chip">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</span>`).join(" ")}</p>`
        : `<p class="muted">এখনো কোনো ${classLabel} বানানো হয়নি।</p>`;
    };
    renderClasses();
    document.getElementById("sajan-class-form").onsubmit = async (ev) => {
      ev.preventDefault();
      const fd = new FormData(ev.target);
      const msgEl = document.getElementById("sajan-msg-departments");
      const btn = ev.target.querySelector("button[type=submit]");
      btn.disabled = true; btn.textContent = "যোগ হচ্ছে…";
      try {
        await API.rpc("admin_save_class",
          { p_token: tok, p: { name: fd.get("name"), section: fd.get("section") } });
        classes = await API.rpc("admin_list_classes", { p_token: tok });
        msgEl.innerHTML = alertBox("ok", `${classLabel} যোগ হয়েছে।`);
        ev.target.reset(); renderClasses(); await loadSite(needsFullSite(location.hash || "#/"));
      } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
      finally { btn.disabled = false; btn.textContent = `${classLabel} যোগ করুন`; }
    };

    }

    // ----- নোটিশ -----
    if (hasSec("notices") && moduleOn("notices")) {
      const listEl = document.getElementById("sajan-notice-list");
      const msgEl = document.getElementById("sajan-msg-notices");
      const renderNotices = () => {
        listEl.innerHTML = notices.length ? notices.slice(0, 5).map((n) => `
          <div class="notice-item">
            <h3>${esc(n.title)}</h3>
            <div class="muted">${bnDate(n.notice_date)} · ${esc(noticeAudienceLabel(n))}</div>
            <div class="btn-row" style="margin-top:6px">
              <button class="btn danger small" data-notice-del="${n.id}">মুছুন</button>
            </div>
          </div>`).join("")
          : `<p class="muted">এখনো কোনো নোটিশ দেওয়া হয়নি।</p>`;
        listEl.querySelectorAll("[data-notice-del]").forEach((btn) => btn.onclick = async () => {
          if (!confirm("নোটিশটা মুছে ফেলবেন?")) return;
          try {
            await API.rpc("admin_delete_notice", { p_token: tok, p_id: btn.dataset.noticeDel });
            notices = notices.filter((x) => x.id !== btn.dataset.noticeDel);
            renderNotices(); await loadSite(needsFullSite(location.hash || "#/"));
          } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        });
      };
      renderNotices();
      const sajanAud = wireNoticeAudience(
        document.getElementById("sajan-notice-form"), tok);
      document.getElementById("sajan-notice-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = ev.target.querySelector("button[type=submit]");
        btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
        try {
          await API.rpc("admin_save_notice", { p_token: tok, p: {
            id: null, title: fd.get("title"), body: fd.get("body"),
            notice_date: fd.get("notice_date") || null,
            ...sajanAud.payload() } });
          notices = await API.rpc("admin_list_notices", { p_token: tok });
          msgEl.innerHTML = alertBox("ok", "নোটিশ সংরক্ষণ হয়েছে।");
          ev.target.reset();
          ev.target.querySelector("[name=notice_date]").value = todayStr();
          sajanAud.reset();
          renderNotices(); await loadSite(needsFullSite(location.hash || "#/"));
        } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "নোটিশ দিন"; }
      };
    }

    // ----- গ্যালারি -----
    if (hasSec("gallery") && moduleOn("gallery")) {
      const listEl = document.getElementById("sajan-gallery-list");
      const msgEl = document.getElementById("sajan-msg-gallery");
      const form = document.getElementById("sajan-gallery-form");
      let photoData = "";
      fld(form, "photo").onchange = async () => {
        if (!fld(form, "photo").files[0]) return;
        try {
          photoData = await compressImage(fld(form, "photo").files[0], 900, 220000);
          document.getElementById("sajan-gallery-preview").innerHTML =
            `<img class="photo-preview" style="width:180px;height:135px;margin-top:8px" src="${photoData}" alt="">`;
        } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
      };
      const renderGallery = () => {
        listEl.innerHTML = gallery.length ? `<div class="gallery-admin-grid">
          ${gallery.map((p, i) => `<figure>
            <img src="${esc(safeImgUrl(p.photo_data))}" alt="">
            <figcaption style="text-align:center"><span class="name-font">${esc(p.caption || "—")}</span>
            <div class="btn-row" style="justify-content:center;margin-top:6px">
              <button class="btn plain small" data-gal-up="${p.id}" ${i === 0 ? "disabled" : ""}>↑ আগে</button>
              <button class="btn plain small" data-gal-down="${p.id}" ${i === gallery.length - 1 ? "disabled" : ""}>↓ পরে</button>
              <button class="btn danger small" data-gal-del="${p.id}">মুছুন</button>
            </div></figcaption></figure>`).join("")}
          </div>` : `<p class="muted">এখনো কোনো ছবি যোগ হয়নি।</p>`;
        listEl.querySelectorAll("[data-gal-del]").forEach((btn) => btn.onclick = async () => {
          if (!confirm("ছবিটা মুছে ফেলবেন? ওয়েবসাইট থেকেও সরে যাবে।")) return;
          try {
            await API.rpc("admin_delete_gallery_photo", { p_token: tok, p_id: btn.dataset.galDel });
            gallery = gallery.filter((x) => x.id !== btn.dataset.galDel);
            renderGallery(); await loadSite(needsFullSite(location.hash || "#/"));
          } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        });
        const move = async (idx, dir) => {
          const j = idx + dir;
          if (j < 0 || j >= gallery.length) return;
          const next = gallery.slice();
          [next[idx], next[j]] = [next[j], next[idx]];
          try {
            for (let i = 0; i < next.length; i++) {
              await API.rpc("admin_save_gallery_photo", { p_token: tok,
                p: { id: next[i].id, caption: next[i].caption, sort_order: (i + 1) * 10 } });
              next[i] = Object.assign({}, next[i], { sort_order: (i + 1) * 10 });
            }
            gallery = next; renderGallery(); await loadSite(needsFullSite(location.hash || "#/"));
          } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        };
        listEl.querySelectorAll("[data-gal-up]").forEach((btn) => btn.onclick = () =>
          move(gallery.findIndex((x) => x.id === btn.dataset.galUp), -1));
        listEl.querySelectorAll("[data-gal-down]").forEach((btn) => btn.onclick = () =>
          move(gallery.findIndex((x) => x.id === btn.dataset.galDown), 1));
      };
      renderGallery();
      form.onsubmit = async (ev) => {
        ev.preventDefault();
        if (!photoData) { msgEl.innerHTML = alertBox("error", "আগে ছবি বেছে নিন।"); return; }
        const btn = form.querySelector("button[type=submit]");
        btn.disabled = true; btn.textContent = "যোগ হচ্ছে…";
        try {
          await API.rpc("admin_save_gallery_photo", { p_token: tok,
            p: { photo_data: photoData, caption: new FormData(form).get("caption") || "" } });
          gallery = await API.rpc("admin_list_gallery", { p_token: tok });
          msgEl.innerHTML = alertBox("ok", "ছবি যোগ হয়েছে।");
          photoData = ""; form.reset();
          document.getElementById("sajan-gallery-preview").innerHTML = "";
          renderGallery(); await loadSite(needsFullSite(location.hash || "#/"));
        } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "ছবি যোগ করুন"; }
      };
    }
  }

  // ---------- ধাপ ৫: সাহায্যকারী ----------
  function roleBlock(active, roles, msg) {
    if (roles.includes(store.admin.role)) return false;
    adminShell(active, `<section class="card">${alertBox("error", msg)}</section>`);
    return true;
  }
  function downloadBlob(name, content, type) {
    const url = URL.createObjectURL(new Blob([content], { type }));
    const a = document.createElement("a");
    a.href = url; a.download = name;
    document.body.appendChild(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 4000);
  }
  const csvCell = (v) => {
    const s = String(v ?? "");
    return /[",\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
  };
  // CSV: BOMসহ, যাতে Excel-এ বাংলা ঠিকমতো খোলে
  function downloadCsv(name, headers, rows) {
    const text = "\uFEFF" + [headers, ...rows]
      .map((r) => r.map(csvCell).join(",")).join("\r\n");
    downloadBlob(name, text, "text/csv;charset=utf-8");
  }
  const fmtSize = (n) => !n ? "" : n < 1024 ? bnNum(n) + " বাইট"
    : n < 1024 * 1024 ? bnNum(Math.round(n / 1024)) + " KB"
    : bnNum((n / 1024 / 1024).toFixed(1)) + " MB";
  function readFileDataUrl(file) {
    return new Promise((resolve, reject) => {
      const r = new FileReader();
      r.onload = () => resolve(r.result);
      r.onerror = () => reject(new Error("ফাইলটা পড়া যাচ্ছে না। আবার চেষ্টা করুন।"));
      r.readAsDataURL(file);
    });
  }
  const BKASH_STATUS = { pending: "অপেক্ষমাণ", approved: "অনুমোদিত", rejected: "বাতিল" };
  const fld = (form, name) => form.querySelector(`[name="${name}"]`);

  // ---------- অ্যাডমিন: বিকাশ পেমেন্ট ----------
  async function pageAdminBkash() {
    if (!adminGuard()) return;
    if (!moduleOn("bkash")) { location.hash = "#/admin/students"; return; }
    if (!["muhtamim", "accountant"].includes(store.admin.role)
        && !hasDuty("bkash")) {
      adminShell("bkash", `<section class="card">${alertBox("error",
        "বিকাশ পেমেন্টের অনুমতি মুহতামিম, হিসাবরক্ষক অথবা " +
        "বিকাশের দায়িত্বপ্রাপ্তের আছে।")}</section>`);
      return;
    }
    adminShell("bkash", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const s = settings();
      adminShell("bkash", `<section class="card"><h2>বিকাশ পেমেন্ট</h2>
        <p class="muted">অভিভাবকরা ${s.bkash_number ? `<strong>${esc(s.bkash_number)}</strong> নম্বরে` : "সেটিংসে দেওয়া বিকাশ নম্বরে"}
        টাকা পাঠিয়ে Transaction ID ও স্ক্রিনশট জমা দেন। স্ক্রিনশট দেখে অনুমোদন করলে
        ফি পরিশোধে রসিদ নম্বরসহ ধরা হবে। অনুমোদন বা বাতিল — দুই ক্ষেত্রেই স্ক্রিনশট মুছে যাবে।</p>
        ${s.bkash_number ? "" : alertBox("info", "সেটিংসে এখনো বিকাশ নম্বর বসানো হয়নি। অভিভাবকদের দেখাতে সেটিংস থেকে নম্বর বসান।")}
        <div id="bk-msg"></div>
        <label>অবস্থা</label>
        <select id="bk-status" style="max-width:240px">
          <option value="pending">অপেক্ষমাণ</option>
          <option value="approved">অনুমোদিত</option>
          <option value="rejected">বাতিল</option>
          <option value="">সব</option>
        </select>
        <div id="bk-list" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div>
        </section>`);
      const msg = document.getElementById("bk-msg");
      const load = async () => {
        const el = document.getElementById("bk-list");
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const list = await API.rpc("admin_list_bkash",
            { p_token: store.admin.token, p_status: document.getElementById("bk-status").value });
          el.innerHTML = list.length ? list.map((b) => `
            <div style="padding:12px 0;border-bottom:1px dashed var(--line)">
              <div style="display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px">
                <span class="name-font" style="font-size:1.1rem">${esc(b.student_name)}</span>
                <span class="badge ${b.status === "approved" ? "" : b.status === "rejected" ? "off" : "warn"}">${BKASH_STATUS[b.status] || b.status}</span>
              </div>
              <div class="muted">আইডি: ${esc(b.student_code)} · জামাত: ${esc(b.class_name || "—")} ·
                খাত: ${esc(b.fee_title || "—")} · পরিমাণ: <strong>${taka(b.amount)}</strong><br>
                Transaction ID: <strong>${esc(b.trx_id)}</strong> · জমা: ${bnDate(b.created_at)}
                ${b.receipt_no ? `<br>রসিদ নম্বর: ${esc(b.receipt_no)}` : ""}
                ${b.decision_note ? `<br>মন্তব্য: ${esc(b.decision_note)}` : ""}</div>
              ${b.screenshot_data ? `<div style="margin-top:8px"><img class="bkash-shot" src="${esc(safeImgUrl(b.screenshot_data))}" alt="বিকাশ স্ক্রিনশট"></div>` : ""}
              ${b.status === "pending" ? `<div class="btn-row">
                <button class="btn small" data-bk-approve="${b.id}">অনুমোদন করুন</button>
                <button class="btn danger small" data-bk-reject="${b.id}">বাতিল করুন</button></div>` : ""}
            </div>`).join("")
            : `<p class="muted">এই অবস্থায় কোনো জমা নেই।</p>`;
          el.querySelectorAll("[data-bk-approve]").forEach((btn) => btn.onclick = async () => {
            if (!confirm("অনুমোদন করবেন? ফি পরিশোধে ধরা হবে এবং স্ক্রিনশট মুছে যাবে।")) return;
            btn.disabled = true;
            try {
              const r = await API.rpc("admin_decide_bkash",
                { p_token: store.admin.token, p_id: btn.dataset.bkApprove, p_approve: true, p_note: "" });
              msg.innerHTML = alertBox("ok", `অনুমোদন হয়েছে। রসিদ নম্বর: ${r.receipt_no}`);
              load();
            } catch (e) { msg.innerHTML = alertBox("error", e.message); btn.disabled = false; }
          });
          el.querySelectorAll("[data-bk-reject]").forEach((btn) => btn.onclick = async () => {
            const note = prompt("বাতিলের কারণ (অভিভাবক দেখতে পাবেন; খালি রাখা যাবে):", "");
            if (note === null) return;
            btn.disabled = true;
            try {
              await API.rpc("admin_decide_bkash",
                { p_token: store.admin.token, p_id: btn.dataset.bkReject, p_approve: false, p_note: note });
              msg.innerHTML = alertBox("ok", "জমাটা বাতিল হয়েছে। স্ক্রিনশট মুছে গেছে।");
              load();
            } catch (e) { msg.innerHTML = alertBox("error", e.message); btn.disabled = false; }
          });
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("bk-status").onchange = load;
      load();
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: ইভেন্ট ফি ----------
  async function pageAdminEventFees() {
    if (!adminGuard()) return;
    if (!moduleOn("fees")) { location.hash = "#/admin/students"; return; }
    if (!["muhtamim", "accountant"].includes(store.admin.role)
        && !hasDuty("fees")) {
      adminShell("event-fees", `<section class="card">${alertBox("error",
        "ইভেন্ট ফির অনুমতি শুধু মুহতামিম ও হিসাবরক্ষকের আছে।")}</section>`);
      return;
    }
    adminShell("event-fees", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const data = await API.rpc("admin_event_fee_list",
        { p_token: store.admin.token });
      const EV_STATUS = { due: "বাকি", pending: "যাচাই হচ্ছে",
        paid: "দিয়েছে", waived: "মওকুফ" };
      adminShell("event-fees", `<section class="card"><h2>ইভেন্ট ফি</h2>
        <p class="muted">সফর, অনুষ্ঠান ইত্যাদির জন্য আলাদা ফি। জামাত বাছলে ওই
        জামাতের, না বাছলে সব ছাত্রের নামে দাবি তৈরি হবে। অভিভাবক বিকাশে
        জমা দিলে বিকাশ পেমেন্ট পেজ থেকে অনুমোদন করলেই রসিদ হয়ে যাবে।</p>
        <div id="ev-msg"></div>
        <form id="ev-form"><input type="hidden" name="id">
          <div class="grid2">
            <div><label>ইভেন্টের নাম *</label><input name="title" required placeholder="যেমন: শিক্ষা সফর"></div>
            <div><label>টাকা (প্রতি ছাত্র) *</label><input name="amount" type="number" min="1" step="any" required inputmode="decimal"></div>
            <div><label>শেষ তারিখ</label><input name="due_date" type="date"></div>
            <div><label>কোন জামাত</label><select name="class_id">
              <option value="">সব জামাত</option>
              ${data.classes.map((c) => `<option value="${c.id}">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</option>`).join("")}
            </select></div>
          </div>
          <label>নোট (অভিভাবক দেখবেন)</label>
          <input name="note" placeholder="যেমন: সফরের বাস ভাড়াসহ">
          <div class="btn-row"><button class="btn" type="submit">ইভেন্ট তৈরি করুন</button></div>
        </form>
        <div id="ev-list" style="margin-top:16px">
        ${data.events.length ? data.events.map((e) => `
          <div style="padding:12px 0;border-bottom:1px dashed var(--line)">
            <div style="display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px">
              <span class="name-font" style="font-size:1.1rem">${esc(e.title)}</span>
              <span class="badge ${e.is_open ? "" : "off"}">${e.is_open ? "চলছে" : "বন্ধ"}</span>
            </div>
            <div class="muted">প্রতি ছাত্র ${taka(e.amount)}${e.class_name ? ` · জামাত: ${esc(e.class_name)}` : " · সব জামাত"}
            ${e.due_date ? ` · শেষ তারিখ: ${bnDate(e.due_date)}` : ""}<br>
            মোট ${bnNum(e.total)} জন · দিয়েছে ${bnNum(e.paid)} · যাচাই হচ্ছে ${bnNum(e.pending)}
            · বাকি ${bnNum(e.due)} · উঠেছে ${taka(e.collected)}</div>
            <div class="btn-row">
              <button class="btn plain small" data-ev-claims="${e.id}">কে দিল কে বাকি</button>
              <button class="btn plain small" data-ev-toggle="${e.id}" data-open="${e.is_open ? "0" : "1"}">${e.is_open ? "বন্ধ করুন" : "আবার চালু করুন"}</button>
              <button class="btn danger small" data-ev-del="${e.id}">মুছুন</button>
            </div>
            <div id="ev-claims-${e.id}"></div>
          </div>`).join("")
          : `<p class="muted">এখনো কোনো ইভেন্ট তৈরি হয়নি।</p>`}
        </div></section>`);
      const msg = document.getElementById("ev-msg");
      document.getElementById("ev-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        try {
          const r = await API.rpc("admin_event_fee_save",
            { p_token: store.admin.token, p: {
              title: fd.get("title"), amount: fd.get("amount"),
              due_date: fd.get("due_date") || null,
              class_id: fd.get("class_id") || null,
              note: fd.get("note") || "" } });
          msg.innerHTML = alertBox("ok",
            `ইভেন্ট তৈরি হয়েছে। ${bnNum(r.claims)} জন ছাত্রের নামে দাবি গেছে।`);
          setTimeout(pageAdminEventFees, 600);
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      };
      document.querySelectorAll("[data-ev-toggle]").forEach((btn) =>
        btn.onclick = async () => {
          const e = data.events.find((x) => x.id === btn.dataset.evToggle);
          try {
            await API.rpc("admin_event_fee_save",
              { p_token: store.admin.token, p: {
                id: e.id, title: e.title, amount: e.amount,
                due_date: e.due_date, note: e.note,
                is_open: btn.dataset.open === "1" } });
            pageAdminEventFees();
          } catch (err) { msg.innerHTML = alertBox("error", err.message); }
        });
      document.querySelectorAll("[data-ev-del]").forEach((btn) =>
        btn.onclick = async () => {
          if (!confirm("ইভেন্টটা মুছে ফেলবেন?")) return;
          try {
            await API.rpc("admin_event_fee_delete",
              { p_token: store.admin.token, p_id: btn.dataset.evDel });
            pageAdminEventFees();
          } catch (err) { msg.innerHTML = alertBox("error", err.message); }
        });
      document.querySelectorAll("[data-ev-claims]").forEach((btn) =>
        btn.onclick = async () => {
          const el = document.getElementById("ev-claims-" + btn.dataset.evClaims);
          el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
          try {
            const list = await API.rpc("admin_event_fee_claims",
              { p_token: store.admin.token, p_event_id: btn.dataset.evClaims });
            el.innerHTML = `<div class="table-scroll"><table class="list">
              <thead><tr><th>ছাত্র</th><th>জামাত</th><th>টাকা</th><th>অবস্থা</th><th></th></tr></thead>
              <tbody>${list.map((cl) => `<tr>
                <td class="name-font">${esc(cl.student_name)}<br><span class="muted">${esc(cl.student_code)}${cl.roll_no ? " · রোল " + esc(cl.roll_no) : ""}</span></td>
                <td>${esc(cl.class_name || "—")}</td><td>${taka(cl.amount)}</td>
                <td><span class="badge ${cl.status === "paid" ? "" : cl.status === "due" ? "off" : "warn"}">${EV_STATUS[cl.status] || cl.status}</span>
                ${cl.receipt_no ? `<br><span class="muted">${esc(cl.receipt_no)}${cl.method ? " · " + esc(METHOD[cl.method] || cl.method) : ""}</span>` : ""}</td>
                <td style="white-space:nowrap">${cl.status === "due" || cl.status === "pending"
                  ? `<select data-ev-method="${cl.id}" aria-label="মাধ্যম" style="width:auto;display:inline-block"><option value="cash">ক্যাশ</option><option value="nagad">নগদ</option><option value="bkash">বিকাশ</option><option value="bank">ব্যাংক</option></select> <button class="btn plain small" data-ev-collect="${cl.id}">টাকা নিন</button>
                     <button class="btn plain small" data-ev-waive="${cl.id}">মওকুফ</button>` : ""}</td>
              </tr>`).join("")}</tbody></table></div>`;
            const act = async (claimId, action, text) => {
              try {
                const sel = el.querySelector(`[data-ev-method="${claimId}"]`);
                const r = await API.rpc("admin_event_fee_collect",
                  { p_token: store.admin.token, p_claim_id: claimId,
                    p_action: action,
                    p_method: action === "paid" && sel ? sel.value : "cash" });
                msg.innerHTML = alertBox("ok", text +
                  (r.receipt_no ? ` রসিদ নম্বর: ${r.receipt_no}` : ""));
                pageAdminEventFees();
              } catch (err) { msg.innerHTML = alertBox("error", err.message); }
            };
            el.querySelectorAll("[data-ev-collect]").forEach((b) =>
              b.onclick = () => act(b.dataset.evCollect, "paid", "আদায় হয়েছে।"));
            el.querySelectorAll("[data-ev-waive]").forEach((b) =>
              b.onclick = () => act(b.dataset.evWaive, "waived", "মওকুফ করা হয়েছে।"));
          } catch (err) { el.innerHTML = alertBox("error", err.message); }
        });
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: লাইব্রেরি ----------
  async function pageAdminLibrary() {
    if (!adminGuard()) return;
    if (!moduleOn("library")) { location.hash = "#/admin/students"; return; }
    if (accountantDutyBlock("library", "library", "লাইব্রেরি")) return;
    const canWrite = ["muhtamim", "teacher"].includes(store.admin.role)
      || hasDuty("library");
    adminShell("library", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const [books, students] = await Promise.all([
        API.rpc("admin_list_books", { p_token: store.admin.token, p_search: "" }),
        canWrite ? API.rpc("admin_list_students", { p_token: store.admin.token, p_search: "" }) : [],
      ]);
      adminShell("library", `
        <section class="card"><h2>লাইব্রেরি — বইয়ের তালিকা (${books.length})</h2>
          <div id="lib-msg"></div>
          ${canWrite ? "" : `<p class="muted">আপনি শুধু দেখতে পারবেন। বই দেওয়া/ফেরত নিতে পারেন মুহতামিম ও শিক্ষক।</p>`}
          <div class="table-scroll"><table class="list">
            <thead><tr><th>বই</th><th>লেখক</th><th>মোট কপি</th><th>বাইরে</th><th>আছে</th><th></th></tr></thead>
            <tbody>${books.length ? books.map((b) => `<tr>
              <td class="name-font">${esc(b.title)}</td><td>${esc(b.author || "—")}</td>
              <td>${bnNum(b.total_copies)}</td><td>${bnNum(b.copies_out)}</td>
              <td>${b.copies_available > 0 ? `<span class="badge">${bnNum(b.copies_available)}</span>` : `<span class="badge off">নেই</span>`}</td>
              <td style="white-space:nowrap">${canWrite ? `<button class="btn plain small" data-book-edit="${b.id}">সম্পাদনা</button>` : ""}
              ${store.admin.role === "muhtamim" ? `<button class="btn danger small" data-book-del="${b.id}">মুছুন</button>` : ""}</td></tr>`).join("")
              : `<tr><td colspan="6" class="muted">এখনো কোনো বই যোগ হয়নি।</td></tr>`}</tbody>
          </table></div>
          ${canWrite ? `<form id="book-form"><input type="hidden" name="id">
            <div class="grid2">
              <div><label>বইয়ের নাম *</label><input name="title" required></div>
              <div><label>লেখক</label><input name="author"></div>
              <div><label>কপির সংখ্যা</label><input name="total_copies" type="number" min="0" value="1" inputmode="numeric"></div>
            </div>
            <div class="btn-row"><button class="btn" type="submit" id="book-submit">বই যোগ করুন</button>
            <button class="btn plain" type="button" id="book-cancel" style="display:none">সম্পাদনা বাতিল</button></div>
          </form>` : ""}
        </section>
        ${canWrite ? `<section class="card"><h2>বই দিন</h2>
          <form id="issue-form"><div class="grid2">
            <div><label>বই *</label><select name="book_id" required>
              <option value="">— বেছে নিন —</option>
              ${books.map((b) => `<option value="${b.id}" ${b.copies_available < 1 ? "disabled" : ""}>${esc(b.title)} (আছে ${bnNum(b.copies_available)}টি)</option>`).join("")}
            </select></div>
            <div><label>ছাত্র *</label><select name="student_id" required>
              <option value="">— বেছে নিন —</option>
              ${students.filter((x) => x.is_active).map((x) =>
                `<option value="${x.id}">${esc(x.name)} (${esc(x.student_code)}${x.class_name ? ", " + esc(x.class_name) : ""})</option>`).join("")}
            </select></div>
            <div><label>দেওয়ার তারিখ</label><input name="issued_on" type="date" value="${todayStr()}"></div>
            <div><label>ফেরতের তারিখ (খালি রাখলে ১৪ দিন পর)</label><input name="due_on" type="date"></div>
          </div>
          <div class="btn-row"><button class="btn" type="submit">বই দিন</button></div></form>
        </section>` : ""}
        <section class="card"><h2>কার কাছে কোন বই আছে</h2>
          <label class="switch-line"><input type="checkbox" id="loan-all"> ফেরত আসাগুলোও দেখান</label>
          <div id="loan-list"><div class="spinner">লোড হচ্ছে…</div></div>
        </section>`);
      const msg = document.getElementById("lib-msg");
      const loadLoans = async () => {
        const el = document.getElementById("loan-list");
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const loans = await API.rpc("admin_list_loans",
            { p_token: store.admin.token, p_only_out: !document.getElementById("loan-all").checked });
          el.innerHTML = loans.length ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>বই</th><th>ছাত্র</th><th>নিয়েছে</th><th>ফেরতের তারিখ</th><th>অবস্থা</th><th></th></tr></thead>
            <tbody>${loans.map((l) => `<tr>
              <td class="name-font">${esc(l.book_title)}</td>
              <td>${esc(l.student_name)}<br><span class="muted">${esc(l.student_code)}${l.class_name ? " · " + esc(l.class_name) : ""}</span></td>
              <td>${bnDate(l.issued_on)}</td><td>${l.due_on ? bnDate(l.due_on) : "—"}</td>
              <td>${l.returned_on ? `<span class="badge">ফেরত এসেছে ${bnDate(l.returned_on)}</span>`
                    : l.is_overdue ? `<span class="badge off">মেয়াদ পেরিয়েছে</span>`
                    : `<span class="badge warn">বাইরে আছে</span>`}</td>
              <td>${!l.returned_on && canWrite ? `<button class="btn small" data-loan-return="${l.id}">ফেরত নিন</button>` : ""}</td>
            </tr>`).join("")}</tbody></table></div>`
            : `<p class="muted">এখন কোনো বই বাইরে নেই।</p>`;
          el.querySelectorAll("[data-loan-return]").forEach((btn) => btn.onclick = async () => {
            btn.disabled = true;
            try {
              await API.rpc("admin_return_book",
                { p_token: store.admin.token, p_loan_id: btn.dataset.loanReturn });
              msg.innerHTML = alertBox("ok", "বই ফেরত এসেছে বলে লেখা হয়েছে।");
              pageAdminLibrary();
            } catch (e) { msg.innerHTML = alertBox("error", e.message); btn.disabled = false; }
          });
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("loan-all").onchange = loadLoans;
      loadLoans();
      if (canWrite) {
        const form = document.getElementById("book-form");
        const reset = () => {
          form.reset();
          form.querySelector("[name=id]").value = "";
          fld(form, "total_copies").value = 1;
          document.getElementById("book-submit").textContent = "বই যোগ করুন";
          document.getElementById("book-cancel").style.display = "none";
        };
        document.getElementById("book-cancel").onclick = reset;
        form.onsubmit = async (ev) => {
          ev.preventDefault();
          const fd = new FormData(form);
          const btn = document.getElementById("book-submit");
          btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
          try {
            await API.rpc("admin_save_book", { p_token: store.admin.token, p: {
              id: fd.get("id") || null, title: fd.get("title"),
              author: fd.get("author"), total_copies: fd.get("total_copies") } });
            msg.innerHTML = alertBox("ok", "বই সংরক্ষণ হয়েছে।");
            pageAdminLibrary();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          finally { btn.disabled = false; }
        };
        document.querySelectorAll("[data-book-edit]").forEach((btn) => btn.onclick = () => {
          const b = books.find((x) => x.id === btn.dataset.bookEdit);
          form.querySelector("[name=id]").value = b.id;
          fld(form, "title").value = b.title; fld(form, "author").value = b.author || "";
          fld(form, "total_copies").value = b.total_copies;
          document.getElementById("book-submit").textContent = "হালনাগাদ করুন";
          document.getElementById("book-cancel").style.display = "";
          form.scrollIntoView({ behavior: "smooth" });
        });
        document.getElementById("issue-form").onsubmit = async (ev) => {
          ev.preventDefault();
          const fd = new FormData(ev.target);
          const btn = ev.target.querySelector("button[type=submit]");
          btn.disabled = true; btn.textContent = "দেওয়া হচ্ছে…";
          try {
            await API.rpc("admin_issue_book", { p_token: store.admin.token, p: {
              book_id: fd.get("book_id"), student_id: fd.get("student_id"),
              issued_on: fd.get("issued_on") || null, due_on: fd.get("due_on") || null } });
            msg.innerHTML = alertBox("ok", "বই দেওয়া হয়েছে।");
            pageAdminLibrary();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          finally { btn.disabled = false; btn.textContent = "বই দিন"; }
        };
      }
      document.querySelectorAll("[data-book-del]").forEach((btn) => btn.onclick = async () => {
        if (!confirm("বইটা তালিকা থেকে মুছে ফেলবেন?")) return;
        try {
          await API.rpc("admin_delete_book", { p_token: store.admin.token, p_id: btn.dataset.bookDel });
          pageAdminLibrary();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      });
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: ছবি গ্যালারি ----------
  async function pageAdminGallery() {
    if (!adminGuard()) return;
    if (!moduleOn("gallery")) { location.hash = "#/admin/students"; return; }
    if (accountantDutyBlock("gallery", "gallery", "ছবি গ্যালারি")) return;
    const canWrite = ["muhtamim", "teacher"].includes(store.admin.role)
      || hasDuty("gallery");
    adminShell("gallery", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const photos = await API.rpc("admin_list_gallery", { p_token: store.admin.token });
      adminShell("gallery", `<section class="card"><h2>ছবি গ্যালারি (${photos.length})</h2>
        <p class="muted">এই ছবিগুলো ওয়েবসাইটের "ছবি" পেজে দেখায়। ছবি নিজে থেকে সংকুচিত হয়ে যায়।</p>
        <div id="gal-msg"></div>
        ${canWrite ? `<form id="gal-form"><div class="grid2">
          <div><label>ছবি *</label><input name="photo" type="file" accept="image/*" required></div>
          <div><label>শিরোনাম</label><input name="caption" placeholder="যেমন: বার্ষিক মাহফিল"></div>
        </div><div id="gal-preview"></div>
        <div class="btn-row"><button class="btn" type="submit">ছবি যোগ করুন</button></div></form>` : ""}
        <div class="gallery-admin-grid" style="margin-top:16px">
        ${photos.length ? photos.map((p, i) => `<figure>
          <img src="${esc(safeImgUrl(p.photo_data))}" alt="">
          <figcaption style="text-align:center"><span class="name-font">${esc(p.caption || "—")}</span>
          ${canWrite ? `<div class="btn-row" style="justify-content:center;margin-top:6px">
            <button class="btn plain small" data-gal-up="${p.id}" ${i === 0 ? "disabled" : ""}>↑ আগে</button>
            <button class="btn plain small" data-gal-down="${p.id}" ${i === photos.length - 1 ? "disabled" : ""}>↓ পরে</button>
            <button class="btn plain small" data-gal-edit="${p.id}">শিরোনাম</button>
            ${store.admin.role === "muhtamim" ? `<button class="btn danger small" data-gal-del="${p.id}">মুছুন</button>` : ""}
          </div>` : ""}</figcaption></figure>`).join("")
          : `<p class="muted">এখনো কোনো ছবি যোগ হয়নি।</p>`}
        </div></section>`);
      const msg = document.getElementById("gal-msg");
      const savePhoto = async (p) => {
        await API.rpc("admin_save_gallery_photo", { p_token: store.admin.token, p });
        pageAdminGallery();
      };
      if (canWrite) {
        let photoData = "";
        const form = document.getElementById("gal-form");
        fld(form, "photo").onchange = async () => {
          if (!fld(form, "photo").files[0]) return;
          try {
            photoData = await compressImage(fld(form, "photo").files[0], 900, 220000);
            document.getElementById("gal-preview").innerHTML =
              `<img class="photo-preview" style="width:180px;height:135px;margin-top:8px" src="${photoData}" alt="">`;
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        };
        form.onsubmit = async (ev) => {
          ev.preventDefault();
          if (!photoData) { msg.innerHTML = alertBox("error", "আগে ছবি বেছে নিন।"); return; }
          const btn = form.querySelector("button[type=submit]");
          btn.disabled = true; btn.textContent = "যোগ হচ্ছে…";
          try {
            await savePhoto({ photo_data: photoData,
              caption: new FormData(form).get("caption") || "" });
          } catch (e) { msg.innerHTML = alertBox("error", e.message); btn.disabled = false; btn.textContent = "ছবি যোগ করুন"; }
        };
        const swap = async (idx, dir) => {
          const a = photos[idx], b = photos[idx + dir];
          if (!a || !b) return;
          try {
            await API.rpc("admin_save_gallery_photo", { p_token: store.admin.token,
              p: { id: a.id, caption: a.caption, sort_order: b.sort_order } });
            await API.rpc("admin_save_gallery_photo", { p_token: store.admin.token,
              p: { id: b.id, caption: b.caption, sort_order: a.sort_order } });
            pageAdminGallery();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        };
        document.querySelectorAll("[data-gal-up]").forEach((btn) => btn.onclick = () =>
          swap(photos.findIndex((x) => x.id === btn.dataset.galUp), -1));
        document.querySelectorAll("[data-gal-down]").forEach((btn) => btn.onclick = () =>
          swap(photos.findIndex((x) => x.id === btn.dataset.galDown), 1));
        document.querySelectorAll("[data-gal-edit]").forEach((btn) => btn.onclick = async () => {
          const p = photos.find((x) => x.id === btn.dataset.galEdit);
          const caption = prompt("ছবির শিরোনাম:", p.caption || "");
          if (caption === null) return;
          try { await savePhoto({ id: p.id, caption, sort_order: p.sort_order }); }
          catch (e) { msg.innerHTML = alertBox("error", e.message); }
        });
      }
      document.querySelectorAll("[data-gal-del]").forEach((btn) => btn.onclick = async () => {
        if (!confirm("ছবিটা মুছে ফেলবেন? ওয়েবসাইট থেকেও সরে যাবে।")) return;
        try {
          await API.rpc("admin_delete_gallery_photo",
            { p_token: store.admin.token, p_id: btn.dataset.galDel });
          pageAdminGallery();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      });
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: ফাইল / PDF ----------
  async function pageAdminFiles() {
    if (!adminGuard()) return;
    if (!moduleOn("files")) { location.hash = "#/admin/students"; return; }
    if (accountantDutyBlock("files", "files", "ফাইল / পিডিএফ")) return;
    const canWrite = ["muhtamim", "teacher"].includes(store.admin.role)
      || hasDuty("files");
    adminShell("files", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const [files, cats] = await Promise.all([
        API.rpc("admin_list_files", { p_token: store.admin.token }),
        API.rpc("admin_list_categories", { p_token: store.admin.token, p_kind: "file" }),
      ]);
      adminShell("files", `
        <section class="card"><h2>ফাইল / পিডিএফ (${files.length})</h2>
          <p class="muted">সর্বোচ্চ <strong>২ MB</strong> আকারের ফাইল দেওয়া যাবে (PDF, ছবি ইত্যাদি)।
          "ওয়েবসাইটে দেখান" চালু থাকলে সবাই ওয়েবসাইট থেকে ডাউনলোড করতে পারবে;
          বন্ধ থাকলে শুধু অভিভাবক লগইনে দেখাবে।</p>
          <div id="file-msg"></div>
          ${files.length ? files.map((f) => `<div class="notice-item file-row">
            <div><span class="name-font">${esc(f.title)}</span>
              <div class="muted">${esc(f.category_name || "ক্যাটাগরি ছাড়া")}${f.size_bytes ? " · " + fmtSize(f.size_bytes) : ""}
              · ${f.is_public ? "ওয়েবসাইটে আছে" : "শুধু অভিভাবকদের জন্য"}</div></div>
            <span>
              <a class="btn plain small" href="${esc(safeUrl(f.file_url))}" download="${esc(f.file_name || f.title)}">ডাউনলোড</a>
              ${canWrite ? `<button class="btn plain small" data-file-edit="${f.id}">সম্পাদনা</button>` : ""}
              ${store.admin.role === "muhtamim" ? `<button class="btn danger small" data-file-del="${f.id}">মুছুন</button>` : ""}
            </span></div>`).join("") : `<p class="muted">এখনো কোনো ফাইল যোগ হয়নি।</p>`}
        </section>
        ${canWrite ? `<section class="card"><h2 id="file-form-title">নতুন ফাইল যোগ করুন</h2>
          <form id="file-form"><input type="hidden" name="id">
            <div class="grid2">
              <div><label>শিরোনাম *</label><input name="title" required placeholder="যেমন: হিফজ বিভাগের সিলেবাস"></div>
              <div><label>ক্যাটাগরি</label><select name="category_id">
                <option value="">— ক্যাটাগরি ছাড়া —</option>
                ${cats.map((c) => `<option value="${c.id}">${esc(c.name)}</option>`).join("")}
              </select></div>
              <div><label>ফাইল (সর্বোচ্চ ২ MB)</label><input name="file" type="file"></div>
            </div>
            <label class="switch-line"><input type="checkbox" name="is_public" checked> ওয়েবসাইটে দেখান</label>
            <div class="btn-row"><button class="btn" type="submit" id="file-submit">যোগ করুন</button>
            <button class="btn plain" type="button" id="file-cancel" style="display:none">সম্পাদনা বাতিল</button></div>
          </form>
        </section>
        <section class="card"><h2>ফাইলের ক্যাটাগরি</h2>
          <p class="muted">নিজের মতো করে ক্যাটাগরি বানান — যেভাবে বানাবেন, সেই ক্রমেই থাকবে।</p>
          ${cats.map((c) => `<div class="switch-row"><span class="name-font">${esc(c.name)}</span>
            <span><button class="btn plain small" data-fcat-edit="${c.id}">সম্পাদনা</button>
            <button class="btn danger small" data-fcat-del="${c.id}">মুছুন</button></span></div>`).join("")
            || `<p class="muted">এখনো কোনো ক্যাটাগরি বানানো হয়নি।</p>`}
          <form id="fcat-form"><label>নতুন ক্যাটাগরি</label>
            <input name="name" required placeholder="যেমন: সিলেবাস">
            <div class="btn-row"><button class="btn small" type="submit">যোগ করুন</button></div></form>
        </section>` : ""}`);
      const msg = document.getElementById("file-msg");
      if (canWrite) {
        const form = document.getElementById("file-form");
        const reset = () => {
          form.reset();
          form.querySelector("[name=id]").value = "";
          fld(form, "is_public").checked = true;
          document.getElementById("file-form-title").textContent = "নতুন ফাইল যোগ করুন";
          document.getElementById("file-submit").textContent = "যোগ করুন";
          document.getElementById("file-cancel").style.display = "none";
        };
        document.getElementById("file-cancel").onclick = reset;
        form.onsubmit = async (ev) => {
          ev.preventDefault();
          const fd = new FormData(form);
          const btn = document.getElementById("file-submit");
          const file = fld(form, "file").files[0];
          if (file && file.size > 2 * 1024 * 1024) {
            msg.innerHTML = alertBox("error",
              `ফাইলটা ${fmtSize(file.size)} — ২ MB-এর বড় ফাইল দেওয়া যাবে না। ছোট করে আবার দিন।`);
            return;
          }
          if (!fd.get("id") && !file) {
            msg.innerHTML = alertBox("error", "ফাইল বেছে দিন।"); return;
          }
          btn.disabled = true; btn.textContent = "যোগ হচ্ছে…"; msg.innerHTML = "";
          try {
            const p = { id: fd.get("id") || null, title: fd.get("title"),
              category_id: fd.get("category_id") || null,
              is_public: fld(form, "is_public").checked };
            if (file) {
              p.file_url = await readFileDataUrl(file);
              p.file_name = file.name;
              p.size_bytes = file.size;
            }
            await API.rpc("admin_save_file", { p_token: store.admin.token, p });
            msg.innerHTML = alertBox("ok", "ফাইল সংরক্ষণ হয়েছে।");
            pageAdminFiles();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          finally { btn.disabled = false; }
        };
        document.querySelectorAll("[data-file-edit]").forEach((btn) => btn.onclick = () => {
          const f = files.find((x) => x.id === btn.dataset.fileEdit);
          form.querySelector("[name=id]").value = f.id;
          fld(form, "title").value = f.title;
          fld(form, "category_id").value = f.category_id || "";
          fld(form, "is_public").checked = !!f.is_public;
          document.getElementById("file-form-title").textContent = "ফাইল সম্পাদনা";
          document.getElementById("file-submit").textContent = "হালনাগাদ করুন";
          document.getElementById("file-cancel").style.display = "";
          form.scrollIntoView({ behavior: "smooth" });
        });
        document.getElementById("fcat-form").onsubmit = async (ev) => {
          ev.preventDefault();
          try {
            await API.rpc("admin_save_category", { p_token: store.admin.token,
              p: { kind: "file", name: new FormData(ev.target).get("name") } });
            pageAdminFiles();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        };
        document.querySelectorAll("[data-fcat-edit]").forEach((btn) => btn.onclick = async () => {
          const c = cats.find((x) => x.id === btn.dataset.fcatEdit);
          const name = prompt("ক্যাটাগরির নাম:", c.name);
          if (name === null) return;
          try {
            await API.rpc("admin_save_category", { p_token: store.admin.token,
              p: { id: c.id, kind: "file", name } });
            pageAdminFiles();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        });
        document.querySelectorAll("[data-fcat-del]").forEach((btn) => btn.onclick = async () => {
          if (!confirm("ক্যাটাগরিটা মুছে ফেলবেন? ফাইলগুলো মুছবে না, শুধু ক্যাটাগরি ছাড়া হয়ে যাবে।")) return;
          try {
            await API.rpc("admin_delete_category",
              { p_token: store.admin.token, p_id: btn.dataset.fcatDel });
            pageAdminFiles();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        });
      }
      document.querySelectorAll("[data-file-del]").forEach((btn) => btn.onclick = async () => {
        if (!confirm("ফাইলটা মুছে ফেলবেন?")) return;
        try {
          await API.rpc("admin_delete_file", { p_token: store.admin.token, p_id: btn.dataset.fileDel });
          pageAdminFiles();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      });
    } catch (e) { adminError(e); }
  }

  // ---------- নোটিশ: কারা পাবে (step25) ----------
  // public সবার জন্য (ওয়েবসাইটসহ), teachers সব শিক্ষক,
  // teacher নির্দিষ্ট শিক্ষক, guardians সব অভিভাবক,
  // class নির্দিষ্ট ক্লাস/জামাতের অভিভাবক,
  // student নির্দিষ্ট ছাত্রের অভিভাবক। ছাঁকা সার্ভারেই হয়।
  function noticeAudienceOptions() {
    const cls = isSchool() ? "শ্রেণি" : "জামাত";
    return [
      ["public", "সবার জন্য (ওয়েবসাইটসহ)"],
      ["teachers", "সব শিক্ষক"],
      ["teacher", "নির্দিষ্ট শিক্ষক"],
      ["guardians", "সব অভিভাবক"],
      ["class", `নির্দিষ্ট ${cls}ের অভিভাবক`],
      ["student", "নির্দিষ্ট ছাত্রের অভিভাবক"],
    ];
  }
  function noticeAudienceLabel(n) {
    const cls = isSchool() ? "শ্রেণি" : "জামাত";
    switch (n.audience) {
      case "teachers": return "সব শিক্ষকের জন্য";
      case "teacher":
        return "শিক্ষকের জন্য" + (n.teacher_name ? ": " + n.teacher_name : "");
      case "guardians": return "সব অভিভাবকের জন্য";
      case "class":
        return `${cls}ের অভিভাবকদের জন্য` +
          (n.class_name ? ": " + n.class_name : "");
      case "student":
        return "ছাত্রের অভিভাবকের জন্য" +
          (n.student_name ? ": " + n.student_name : "");
      case "public": return "সবার জন্য (ওয়েবসাইটে আছে)";
      default:
        return n.is_public ? "সবার জন্য (ওয়েবসাইটে আছে)"
          : "সব অভিভাবকের জন্য";
    }
  }
  function noticeAudienceFields() {
    const cls = isSchool() ? "শ্রেণি" : "জামাত";
    return `<label>কারা পাবে</label>
      <select name="audience">
        ${noticeAudienceOptions().map(([v, t]) =>
          `<option value="${v}">${t}</option>`).join("")}
      </select>
      <div data-audience-row="teacher" hidden>
        <label>কোন শিক্ষক পাবেন</label>
        <select name="audience_teacher_id">
          <option value="">বেছে নিন…</option></select>
      </div>
      <div data-audience-row="class" hidden>
        <label>কোন ${cls}ের অভিভাবক পাবেন</label>
        <select name="audience_class_id">
          <option value="">বেছে নিন…</option></select>
      </div>
      <div data-audience-row="student" hidden>
        <label>কোন ছাত্রের অভিভাবক পাবেন</label>
        <select name="audience_student_id">
          <option value="">বেছে নিন…</option></select>
      </div>
      <p class="muted" data-audience-hint></p>`;
  }
  // ফর্মের দল-বাছাই চালু করা। লক্ষ্যের তালিকা শুধু দরকার
  // হলেই আনা হবে (নির্দিষ্ট শিক্ষক/ক্লাস/ছাত্র বাছলে একবার,
  // তারপর ক্যাশ থেকে — পেজ আবার সাজালেও নতুন fetch নয়)।
  let noticeTargetsCache = null; // { token, data }
  function wireNoticeAudience(form, tok) {
    const sel = form.querySelector("[name=audience]");
    const hint = form.querySelector("[data-audience-hint]");
    const hints = {
      public: "ওয়েবসাইটে সবাই দেখতে পাবেন, শিক্ষক ও অভিভাবক প্যানেলেও থাকবে।",
      teachers: "শুধু শিক্ষকরা নিজের প্যানেলে দেখবেন। ওয়েবসাইটে বা অভিভাবকের কাছে যাবে না।",
      teacher: "শুধু ওই শিক্ষক নিজের প্যানেলে দেখবেন।",
      guardians: "শুধু অভিভাবকরা দেখবেন। শিক্ষকরা দেখবেন না, ওয়েবসাইটেও থাকবে না।",
      class: "শুধু ওই ক্লাস/জামাতের ছাত্রদের অভিভাবকরা দেখবেন।",
      student: "শুধু ওই ছাত্রের অভিভাবক দেখবেন।",
    };
    let targets = null, loading = null;
    const pending = { teacher: "", class: "", student: "" };
    const fill = () => {
      if (!targets) return;
      const tSel = form.querySelector("[name=audience_teacher_id]");
      tSel.innerHTML = `<option value="">বেছে নিন…</option>` +
        (targets.teachers || []).map((t) =>
          `<option value="${t.id}">${esc(t.name)}${
            t.designation ? " — " + esc(t.designation) : ""}${
            t.has_login ? "" : " (লগইন নেই)"}</option>`).join("");
      if (pending.teacher) tSel.value = pending.teacher;
      const cSel = form.querySelector("[name=audience_class_id]");
      cSel.innerHTML = `<option value="">বেছে নিন…</option>` +
        (targets.classes || []).map((c) =>
          `<option value="${c.id}">${esc(c.name)}${
            c.section ? " (" + esc(c.section) + ")" : ""}</option>`).join("");
      if (pending.class) cSel.value = pending.class;
      const sSel = form.querySelector("[name=audience_student_id]");
      const groups = {};
      (targets.students || []).forEach((st) => {
        const g = st.class_name || "ক্লাস/জামাত নেই";
        (groups[g] = groups[g] || []).push(st);
      });
      sSel.innerHTML = `<option value="">বেছে নিন…</option>` +
        Object.keys(groups).map((g) =>
          `<optgroup label="${esc(g)}">${groups[g].map((st) =>
            `<option value="${st.id}">${esc(st.name)}${
              st.roll_no ? " — রোল " + esc(st.roll_no) : ""}</option>`
          ).join("")}</optgroup>`).join("");
      if (pending.student) sSel.value = pending.student;
    };
    const ensureTargets = () => {
      if (targets) return Promise.resolve();
      if (noticeTargetsCache && noticeTargetsCache.token === tok) {
        targets = noticeTargetsCache.data; fill();
        return Promise.resolve();
      }
      if (!loading) {
        loading = API.rpc("admin_notice_targets", { p_token: tok })
          .then((d) => {
            targets = d || {};
            noticeTargetsCache = { token: tok, data: targets };
            fill();
          })
          .catch((e) => { loading = null; if (hint) hint.textContent = e.message; });
      }
      return loading;
    };
    const sync = () => {
      const v = sel.value;
      form.querySelectorAll("[data-audience-row]").forEach((row) => {
        row.hidden = row.dataset.audienceRow !== v;
      });
      if (hint) hint.textContent = hints[v] || "";
      if (["teacher", "class", "student"].includes(v)) ensureTargets();
    };
    sel.onchange = sync;
    sync();
    return {
      payload() {
        const v = sel.value;
        return {
          audience: v,
          audience_teacher_id: v === "teacher"
            ? form.querySelector("[name=audience_teacher_id]").value || null
            : null,
          audience_class_id: v === "class"
            ? form.querySelector("[name=audience_class_id]").value || null
            : null,
          audience_student_id: v === "student"
            ? form.querySelector("[name=audience_student_id]").value || null
            : null,
        };
      },
      setAudience(n) {
        sel.value = n.audience || (n.is_public ? "public" : "guardians");
        pending.teacher = n.audience_teacher_id || "";
        pending.class = n.audience_class_id || "";
        pending.student = n.audience_student_id || "";
        fill();
        sync();
      },
      reset() {
        sel.value = "public";
        pending.teacher = pending.class = pending.student = "";
        ["audience_teacher_id", "audience_class_id",
         "audience_student_id"].forEach((name) => {
          const el = form.querySelector(`[name=${name}]`);
          if (el) el.value = "";
        });
        sync();
      },
    };
  }

  // ---------- অ্যাডমিন: নোটিশ ----------
  async function pageAdminNotices() {
    if (!adminGuard()) return;
    if (!moduleOn("notices")) { location.hash = "#/admin/students"; return; }
    if (accountantDutyBlock("notices", "notices", "নোটিশ")) return;
    const canWrite = ["muhtamim", "teacher"].includes(store.admin.role)
      || hasDuty("notices");
    adminShell("notices", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const notices = await API.rpc("admin_list_notices", { p_token: store.admin.token });
      adminShell("notices", `
        ${canWrite ? `<section class="card"><h2 id="notice-form-title">নতুন নোটিশ</h2>
          <div id="notice-msg"></div>
          <form id="notice-form"><input type="hidden" name="id">
            <div class="grid2">
              <div><label>শিরোনাম *</label><input name="title" required placeholder="যেমন: ঈদের ছুটির নোটিশ"></div>
              <div><label>তারিখ</label><input name="notice_date" type="date" value="${todayStr()}"></div>
            </div>
            <label>বিবরণ</label><textarea name="body" rows="4"></textarea>
            ${noticeAudienceFields()}
            <div class="btn-row"><button class="btn" type="submit" id="notice-submit">নোটিশ দিন</button>
            <button class="btn plain" type="button" id="notice-cancel" style="display:none">সম্পাদনা বাতিল</button></div>
          </form></section>` : `<div id="notice-msg"></div>`}
        <section class="card"><h2>${store.admin.role === "muhtamim"
            ? "সব নোটিশ" : "নোটিশ"} (${notices.length})</h2>
          ${notices.length ? notices.map((n) => `<div class="notice-item">
            <h3>${esc(n.title)}</h3>
            <div class="muted">${bnDate(n.notice_date)} · ${esc(noticeAudienceLabel(n))}</div>
            <p>${esc(n.body || "")}</p>
            ${canWrite ? `<div class="btn-row" style="margin-top:6px">
              <button class="btn plain small" data-notice-edit="${n.id}">সম্পাদনা</button>
              <button class="btn danger small" data-notice-del="${n.id}">মুছুন</button>
            </div>` : ""}</div>`).join("")
            : `<p class="muted">এখনো কোনো নোটিশ দেওয়া হয়নি।</p>`}
        </section>`);
      const msg = document.getElementById("notice-msg");
      if (canWrite) {
        const form = document.getElementById("notice-form");
        const aud = wireNoticeAudience(form, store.admin.token);
        const reset = () => {
          form.reset();
          form.querySelector("[name=id]").value = "";
          fld(form, "notice_date").value = todayStr();
          aud.reset();
          document.getElementById("notice-form-title").textContent = "নতুন নোটিশ";
          document.getElementById("notice-submit").textContent = "নোটিশ দিন";
          document.getElementById("notice-cancel").style.display = "none";
        };
        document.getElementById("notice-cancel").onclick = reset;
        form.onsubmit = async (ev) => {
          ev.preventDefault();
          const fd = new FormData(form);
          const btn = document.getElementById("notice-submit");
          btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
          try {
            await API.rpc("admin_save_notice", { p_token: store.admin.token, p: {
              id: fd.get("id") || null, title: fd.get("title"), body: fd.get("body"),
              notice_date: fd.get("notice_date") || null,
              ...aud.payload() } });
            msg.innerHTML = alertBox("ok", "নোটিশ সংরক্ষণ হয়েছে।");
            await loadSite(needsFullSite(location.hash || "#/"));
            pageAdminNotices();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          finally { btn.disabled = false; }
        };
        document.querySelectorAll("[data-notice-edit]").forEach((btn) => btn.onclick = () => {
          const n = notices.find((x) => x.id === btn.dataset.noticeEdit);
          form.querySelector("[name=id]").value = n.id;
          fld(form, "title").value = n.title; fld(form, "body").value = n.body || "";
          fld(form, "notice_date").value = n.notice_date || todayStr();
          aud.setAudience(n);
          document.getElementById("notice-form-title").textContent = "নোটিশ সম্পাদনা";
          document.getElementById("notice-submit").textContent = "হালনাগাদ করুন";
          document.getElementById("notice-cancel").style.display = "";
          form.scrollIntoView({ behavior: "smooth" });
        });
      }
      document.querySelectorAll("[data-notice-del]").forEach((btn) => btn.onclick = async () => {
        if (!confirm("নোটিশটা মুছে ফেলবেন?")) return;
        try {
          await API.rpc("admin_delete_notice",
            { p_token: store.admin.token, p_id: btn.dataset.noticeDel });
          await loadSite(needsFullSite(location.hash || "#/"));
          pageAdminNotices();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      });
    } catch (e) { adminError(e); }
  }


  // ---------- অ্যাডমিন/শিক্ষক: ডায়েরি ও হোমওয়ার্ক (step37) ----------
  // ---------- অ্যাডমিন: অভিযোগ বাক্স (step38) ----------
  async function pageAdminComplaints() {
    if (!adminGuard()) return;
    if (!isInstitutionAdmin() && !hasDuty("complaints")) {
      location.hash = "#/admin/home"; return;
    }
    adminShell("complaints", `<div class="spinner">লোড হচ্ছে…</div>`);
    const COMP = { new: "নতুন", seen: "দেখা হয়েছে", resolved: "সমাধান হয়েছে" };
    try {
      const render = async (status) => {
        const d = await API.rpc("admin_complaint_list",
          { p_token: store.admin.token, p_status: status || null });
        const list = d.complaints || [];
        adminShell("complaints", `
          <section class="card"><h2>অভিযোগ বাক্স${d.new_count
            ? ` <span class="badge off">নতুন ${bnNum(d.new_count)}টি</span>` : ""}</h2>
            <div id="comp-msg"></div>
            <div class="btn-row" style="margin-bottom:10px">
              ${[["", "সব"], ["new", "নতুন"], ["seen", "দেখা হয়েছে"],
                 ["resolved", "সমাধান হয়েছে"]].map(([k, t]) =>
                `<button type="button" class="btn ${k === (status || "") ? "" : "plain"} small"
                  data-comp-filter="${k}">${t}</button>`).join("")}
            </div>
            ${list.length ? list.map((x) => `
            <div class="pa-comp-item" data-comp="${x.id}">
              <div style="display:flex;gap:10px;align-items:center;flex-wrap:wrap">
                ${x.photo_data ? `<img class="avatar" src="${esc(safeImgUrl(x.photo_data))}" alt="">` : `<div class="avatar"></div>`}
                <div style="flex:1;min-width:160px">
                  <span class="name-font">${esc(x.student_name)}</span>
                  <span class="badge ${x.status === "resolved" ? "" : x.status === "seen" ? "warn" : "off"}">${COMP[x.status] || x.status}</span>
                  <div class="muted" style="font-size:.85rem">আইডি: ${esc(x.student_code)}${x.roll_no ? " · রোল: " + esc(x.roll_no) : ""}${x.class_name ? " · " + esc(x.class_name) : ""} · অভিভাবক: ${esc(x.guardian_name || "")} ${esc(x.guardian_mobile || "")} · ${bnDate(x.created_at)}</div>
                </div>
              </div>
              <div style="margin-top:8px"><strong>${esc(x.subject || "অভিযোগ")}</strong>
                <div>${esc(x.body)}</div></div>
              ${x.reply ? `<div class="pa-comp-reply"><strong>আপনাদের উত্তর:</strong> ${esc(x.reply)}
                ${x.replied_by_name ? `<span class="muted">— ${esc(x.replied_by_name)}</span>` : ""}</div>` : ""}
              <form data-comp-form="${x.id}" style="margin-top:8px">
                <label>উত্তর</label>
                <textarea name="reply" rows="2" maxlength="2000"
                  placeholder="অভিভাবককে উত্তর লিখুন">${esc(x.reply || "")}</textarea>
                <div class="btn-row">
                  <button class="btn small" type="submit" data-comp-status="resolved">উত্তর দিয়ে সমাধান করুন</button>
                  <button class="btn plain small" type="submit" data-comp-status="seen">দেখা হয়েছে করুন</button>
                  <button class="btn danger small" type="button" data-comp-del="${x.id}">মুছুন</button>
                </div>
              </form>
            </div>`).join("")
            : `<p class="muted">এই অবস্থায় কোনো অভিযোগ নেই।</p>`}
          </section>`);
        const msg = document.getElementById("comp-msg");
        document.querySelectorAll("[data-comp-filter]").forEach((b) =>
          b.onclick = () => render(b.dataset.compFilter));
        document.querySelectorAll("[data-comp-form]").forEach((form) => {
          form.onsubmit = async (ev) => {
            ev.preventDefault();
            const st = (ev.submitter && ev.submitter.dataset.compStatus)
              || "resolved";
            const btns = form.querySelectorAll("button");
            btns.forEach((b) => b.disabled = true);
            try {
              await API.rpc("admin_complaint_reply", {
                p_token: store.admin.token, p_id: form.dataset.compForm,
                p_reply: new FormData(form).get("reply") || "",
                p_status: st });
              render(status);
            } catch (e) {
              msg.innerHTML = alertBox("error", e.message);
              btns.forEach((b) => b.disabled = false);
            }
          };
        });
        document.querySelectorAll("[data-comp-del]").forEach((b) =>
          b.onclick = async () => {
            if (!confirm("এই অভিযোগ মুছে ফেলবেন?")) return;
            try {
              await API.rpc("admin_complaint_delete",
                { p_token: store.admin.token, p_id: b.dataset.compDel });
              render(status);
            } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          });
      };
      await render("");
    } catch (e) { adminError(e); }
  }

  // ---------- ডায়েরি frame (step75, HM-এর app sample অনুযায়ী) ----------
  const DIARY_COLORS = [
    ["#0d6e5c", "#e6f2ee"], ["#d97706", "#fdf0d5"],
    ["#db2777", "#fde7f1"], ["#2563eb", "#e3ecfd"],
    ["#7c3aed", "#efe9fd"], ["#c2410c", "#fdeadd"],
  ];
  const diaryColor = (i) => DIARY_COLORS[i % DIARY_COLORS.length];
  const diaryDateLabel = (iso) => {
    if (!iso) return "";
    const d = new Date(iso + "T00:00:00");
    const day = ["রবিবার", "সোমবার", "মঙ্গলবার", "বুধবার",
      "বৃহস্পতিবার", "শুক্রবার", "শনিবার"][d.getDay()];
    return day + ", " + bnDate(iso);
  };
  // লেখা যত বড়ই হোক ঘর নিজে বড় হবে, লেখা ঘরের ভিতরেই থাকবে
  const diaryGrow = (ta) => {
    if (!ta) return;
    ta.style.height = "auto";
    ta.style.height = Math.max(ta.scrollHeight, 44) + "px";
  };
  const diaryFrameHead = (iso) => `
    <div class="diary-frame-head">
      <span class="diary-frame-title">দৈনিক পাঠ দান</span>
      <span class="diary-frame-date">${esc(diaryDateLabel(iso))}</span>
    </div>
    <div class="diary-frame-cols" aria-hidden="true">
      <span class="dfc-subject">বিষয়</span>
      <span class="dfc-homework">আগামী দিনের পড়া</span>
      <span class="dfc-sign">শিক্ষকের স্বাক্ষর</span>
    </div>`;

  async function pageAdminDiary() {
    if (!adminGuard()) return;
    const canWrite = ["muhtamim", "teacher"].includes(store.admin.role)
      || hasDuty("diary");
    if (!canWrite) { location.hash = "#/admin/students"; return; }
    adminShell("diary", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const d = await API.rpc("admin_diary_list",
        { p_token: store.admin.token });
      const classes = d.classes || [], students = d.students || [],
        entries = d.entries || [];
      const classLabel = (c) => c.name
        + (c.section ? " (" + c.section + ")" : "");
      const canAll = store.admin.role === "muhtamim" || hasDuty("diary");
      const myName = store.admin.display_name || "";
      adminShell("diary", `
        <section class="card diary-controls">
          <div id="diary-msg"></div>
          <div class="diary-control-grid">
            <div><label>জামাত / ক্লাস</label>
              <select id="diary-class">
                ${canAll ? `<option value="">সবার জন্য</option>` : ""}
                ${classes.map((c) => `<option value="${c.id}">${esc(classLabel(c))}</option>`).join("")}
              </select></div>
            <div><label>তারিখ</label>
              <input id="diary-date" type="date" value="${todayStr()}"></div>
            <div><label>কার জন্য</label>
              <select id="diary-student">
                <option value="">এই জামাতের সবাই</option>
              </select></div>
          </div>
        </section>
        <form id="diary-form">
          <section class="diary-frame" id="diary-frame">
            <div id="diary-frame-head"></div>
            <div id="diary-rows"><div class="spinner">লোড হচ্ছে…</div></div>
            <div class="diary-frame-foot">
              <button class="btn plain diary-add-subject" type="button"
                id="diary-add">+ আরেকটি বিষয়</button>
              <div class="diary-holiday">
                <label>বন্ধের তারিখ
                  <input type="date" id="diary-closed"></label>
                <label>খোলার তারিখ
                  <input type="date" id="diary-open"></label>
              </div>
              <button class="btn diary-submit" type="submit"
                id="diary-submit">জমা দিন</button>
            </div>
          </section>
        </form>
        <section class="card"><h2>আগের ডায়েরি (${entries.length})</h2>
          ${entries.length ? entries.map((e) => `<div class="notice-item">
            <h3>${esc(e.subject || "ডায়েরি")}
              <span class="badge ${e.student_id ? "warn" : ""}">${
                e.student_id ? esc(e.student_name)
                  : esc(e.class_name
                      ? e.class_name + (e.class_section
                          ? " (" + e.class_section + ")" : "")
                      : "সবার জন্য")}</span></h3>
            <div class="muted">${bnDate(e.diary_date)}${
              e.teacher_name ? " · " + esc(e.teacher_name) : ""}${
              e.holiday_closed ? " · বন্ধ: " + bnDate(e.holiday_closed) : ""}${
              e.holiday_open ? " · খোলা: " + bnDate(e.holiday_open) : ""}</div>
            ${e.homework ? `<p><strong>বাড়ির কাজ:</strong> ${esc(e.homework)}</p>` : ""}
            ${e.note ? `<p class="muted">${esc(e.note)}</p>` : ""}
            <div class="btn-row" style="margin-top:6px">
              <button class="btn plain small" type="button"
                data-diary-comments="${e.id}" aria-expanded="false">অভিভাবকের মন্তব্য${Number(e.comment_count) > 0
                  ? " (" + bnNum(e.comment_count) + ")" : ""}</button>
              ${(e.mine || store.admin.role === "muhtamim") ? `
              <button class="btn plain small" data-diary-edit="${e.id}">সম্পাদনা</button>
              <button class="btn danger small" data-diary-del="${e.id}">মুছুন</button>` : ""}
            </div>
            <div class="diary-comments" id="a-dc-${e.id}" hidden></div>
            </div>`).join("")
            : `<p class="muted">এখনো কোনো ডায়েরি দেওয়া হয়নি।</p>`}
        </section>`);
      const msg = document.getElementById("diary-msg");
      const classSel = document.getElementById("diary-class");
      const dateInp = document.getElementById("diary-date");
      const studentSel = document.getElementById("diary-student");
      const rowsBox = document.getElementById("diary-rows");
      const fillStudents = (keep) => {
        const cid = classSel.value;
        const list = students.filter((st) => !cid || st.class_id === cid);
        studentSel.innerHTML = `<option value="">${cid
            ? "এই জামাতের সবাই" : "সবার জন্য"}</option>`
          + list.map((st) => `<option value="${st.id}">${esc(st.name)}${
              st.roll_no ? " (রোল " + esc(st.roll_no) + ")" : ""}</option>`).join("");
        if (keep) studentSel.value = keep;
      };
      const rowHtml = (r, i) => {
        const [fg, bg] = diaryColor(i);
        const initial = String(r.subject || "ড").trim().charAt(0) || "ড";
        return `<div class="diary-row" data-diary-row
            data-entry-id="${r.id || ""}"
            style="--df-fg:${fg};--df-bg:${bg}">
          <div class="diary-row-subject">
            <span class="diary-row-ava" aria-hidden="true">${esc(initial)}</span>
            <input class="diary-subject-inp" value="${esc(r.subject || "")}"
              placeholder="বিষয়" aria-label="বিষয়">
          </div>
          <div class="diary-row-homework">
            <textarea class="diary-homework-inp" rows="1"
              placeholder="আগামী দিনের পড়া লিখুন">${esc(r.homework || "")}</textarea>
            <button class="diary-note-btn" type="button"
              data-diary-note-toggle>+ নোট</button>
            <textarea class="diary-note-inp" rows="1"
              placeholder="নোট (চাইলে)" ${r.note ? "" : "hidden"}>${esc(r.note || "")}</textarea>
          </div>
          <div class="diary-row-sign">
            <span class="diary-sign-check" aria-hidden="true">✓</span>
            <span class="diary-sign-name">${esc(r.teacher_name || myName)}</span>
            ${r.id && (r.mine || store.admin.role === "muhtamim")
              ? `<button class="diary-row-del" type="button"
                  data-diary-row-del="${r.id}">মুছুন</button>`
              : `<button class="diary-row-del" type="button"
                  data-diary-row-remove>বাদ দিন</button>`}
          </div>
        </div>`;
      };
      const bindRows = () => {
        rowsBox.querySelectorAll("textarea").forEach((ta) => {
          diaryGrow(ta);
          ta.oninput = () => diaryGrow(ta);
        });
        rowsBox.querySelectorAll("[data-diary-note-toggle]").forEach((b) =>
          b.onclick = () => {
            const note = b.parentElement.querySelector(".diary-note-inp");
            note.hidden = !note.hidden;
            if (!note.hidden) { diaryGrow(note); note.focus(); }
          });
        rowsBox.querySelectorAll("[data-diary-row-remove]").forEach((b) =>
          b.onclick = () => b.closest("[data-diary-row]").remove());
        rowsBox.querySelectorAll("[data-diary-row-del]").forEach((b) =>
          b.onclick = async () => {
            if (!confirm("ডায়েরিটা মুছে ফেলবেন?")) return;
            try {
              await API.rpc("admin_diary_delete",
                { p_token: store.admin.token, p_id: b.dataset.diaryRowDel });
              pageAdminDiary();
            } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          });
      };
      // frame-এর সারি: ওই দিনের দেওয়া ডায়েরি + routine-এর বিষয়
      const buildRows = async () => {
        const cid = classSel.value || null;
        const sid = studentSel.value || null;
        const date = dateInp.value || todayStr();
        document.getElementById("diary-frame-head").innerHTML
          = diaryFrameHead(date);
        const mine = entries.filter((e) => e.diary_date === date
          && (sid ? e.student_id === sid
                  : !e.student_id
                    && (cid ? e.class_id === cid : !e.class_id)));
        const rows = mine.slice()
          .sort((a, b) => String(a.created_at).localeCompare(b.created_at))
          .map((e) => ({ id: e.id, subject: e.subject,
            homework: e.homework, note: e.note,
            teacher_name: e.teacher_name, mine: e.mine }));
        const have = new Set(rows.map((r) =>
          String(r.subject || "").trim().toLowerCase()));
        if (cid && !sid) {
          try {
            const r = await API.rpc("admin_list_routine",
              { p_token: store.admin.token, p_class_id: cid });
            const dow = (new Date(date + "T00:00:00").getDay() + 1) % 7;
            (r.entries || [])
              .filter((e) => e.day_of_week === dow)
              .sort((a, b) => a.period_no - b.period_no)
              .forEach((e) => {
                const key = String(e.subject || "").trim().toLowerCase();
                if (key && !have.has(key)) {
                  have.add(key);
                  rows.push({ subject: e.subject, homework: "", note: "",
                    teacher_name: e.teacher_name || myName });
                }
              });
          } catch (_) { /* routine না থাকলে শুধু দেওয়া ডায়েরি */ }
        }
        if (!have.has("সাধারণ নির্দেশনা"))
          rows.push({ subject: "সাধারণ নির্দেশনা", homework: "", note: "",
            teacher_name: myName });
        if (!rows.length)
          rows.push({ subject: "", homework: "", note: "",
            teacher_name: myName });
        const hol = mine.find((e) => e.holiday_closed || e.holiday_open);
        document.getElementById("diary-closed").value
          = (hol && hol.holiday_closed) || "";
        document.getElementById("diary-open").value
          = (hol && hol.holiday_open) || "";
        rowsBox.innerHTML = rows.map(rowHtml).join("");
        bindRows();
      };
      classSel.onchange = () => { fillStudents(""); buildRows(); };
      dateInp.onchange = buildRows;
      studentSel.onchange = buildRows;
      fillStudents("");
      // শিক্ষকের নিজের জামাত আগে থেকে বাছা থাকবে
      if (!canAll && classes.length) classSel.value = classes[0].id;
      fillStudents("");
      buildRows();
      document.getElementById("diary-add").onclick = () => {
        const i = rowsBox.querySelectorAll("[data-diary-row]").length;
        rowsBox.insertAdjacentHTML("beforeend",
          rowHtml({ subject: "", homework: "", note: "",
            teacher_name: myName }, i));
        bindRows();
        const last = rowsBox.querySelector(
          "[data-diary-row]:last-child .diary-subject-inp");
        if (last) last.focus();
      };
      document.getElementById("diary-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const closed = document.getElementById("diary-closed").value || null;
        const open = document.getElementById("diary-open").value || null;
        if (closed && open && open < closed) {
          msg.innerHTML = alertBox("error",
            "খোলার তারিখ বন্ধের তারিখের আগে হতে পারে না।");
          return;
        }
        const rows = [...rowsBox.querySelectorAll("[data-diary-row]")]
          .map((el) => ({
            id: el.dataset.entryId || null,
            subject: el.querySelector(".diary-subject-inp").value.trim(),
            homework: el.querySelector(".diary-homework-inp").value.trim(),
            note: el.querySelector(".diary-note-inp").value.trim(),
          }));
        const toSave = rows.filter((r) => r.homework || r.note);
        const toDelete = rows.filter((r) => r.id && !r.homework && !r.note);
        if (!toSave.length && !closed && !open) {
          msg.innerHTML = alertBox("error",
            "অন্তত একটা বিষয়ে আগামী দিনের পড়া লিখুন।");
          return;
        }
        const btn = document.getElementById("diary-submit");
        btn.disabled = true; btn.textContent = "জমা হচ্ছে…";
        try {
          // সব সারি এক RPC-তে atomic save; বন্ধ/খোলার তারিখ
          // সব সারিতেই বসবে। সারি না থাকলে সাধারণ নির্দেশনা
          // হিসেবে আলাদা entry হবে।
          const saveRows = toSave.length ? toSave
            : [{ id: null, subject: "সাধারণ নির্দেশনা",
                 homework: "", note: "" }];
          await API.rpc("admin_diary_save_frame", {
            p_token: store.admin.token,
            p: { class_id: classSel.value || null,
              student_id: studentSel.value || null,
              diary_date: dateInp.value || null,
              holiday_closed: closed, holiday_open: open,
              rows: saveRows,
              delete_ids: toDelete.map((r) => r.id) } });
          pageAdminDiary();
        } catch (e) {
          msg.innerHTML = alertBox("error", e.message);
          btn.disabled = false; btn.textContent = "জমা দিন";
        }
      };
      document.querySelectorAll("[data-diary-comments]").forEach((btn) =>
        btn.onclick = async () => {
          const box = document.getElementById("a-dc-" + btn.dataset.diaryComments);
          if (!box) return;
          if (!box.hidden) { box.hidden = true;
            btn.setAttribute("aria-expanded", "false"); return; }
          box.hidden = false; btn.setAttribute("aria-expanded", "true");
          box.innerHTML = `<div class="spinner">মন্তব্য লোড হচ্ছে…</div>`;
          try {
            const r = await API.rpc("admin_diary_comments", {
              p_token: store.admin.token,
              p_diary_entry_id: btn.dataset.diaryComments });
            const list = (r && r.comments) || [];
            box.innerHTML = list.length ? list.map((x) => `
              <div class="diary-comment">
                <div><span class="name-font">${esc(x.student_name || "ছাত্র")}</span>${x.class_name
                  ? ` <span class="muted">· ${esc(x.class_name)}</span>` : ""}${x.guardian_name
                  ? ` <span class="muted">· অভিভাবক: ${esc(x.guardian_name)}</span>` : ""}
                  <span class="muted">· ${bnDate(x.created_at)}</span></div>
                <div style="margin-top:2px">${esc(x.body)}</div>
              </div>`).join("")
              : `<p class="muted">এই ডায়েরিতে এখনো কোনো মন্তব্য আসেনি।</p>`;
          } catch (e) { box.innerHTML = alertBox("error", e.message); }
        });
      document.querySelectorAll("[data-diary-edit]").forEach((btn) => btn.onclick = () => {
        const e = entries.find((x) => x.id === btn.dataset.diaryEdit);
        if (!e) return;
        classSel.value = e.class_id || "";
        dateInp.value = e.diary_date || todayStr();
        fillStudents(e.student_id || "");
        buildRows();
        document.getElementById("diary-frame")
          .scrollIntoView({ behavior: "smooth" });
      });
      document.querySelectorAll("[data-diary-del]").forEach((btn) => btn.onclick = async () => {
        if (!confirm("ডায়েরিটা মুছে ফেলবেন?")) return;
        try {
          await API.rpc("admin_diary_delete",
            { p_token: store.admin.token, p_id: btn.dataset.diaryDel });
          pageAdminDiary();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      });
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: AI স্ক্যান (খাতা থেকে শিক্ষার্থী যোগ) ----------
  // AI শুধু পড়ে তালিকা সাজিয়ে দেয়; মানুষ যাচাই করে "যোগ করুন"
  // না চাপলে কিছুই save হয় না। মেনু/পেজ শুধু module চালু থাকলে
  // এবং মুহতামিম অথবা ai_scan দায়িত্বপ্রাপ্তের জন্য — আসল আটকানো
  // সার্ভারে (status/bulk RPC ও scan API token যাচাই করে)।
  async function pageAdminAiScan() {
    if (!adminGuard()) return;
    // module বন্ধ আর duty না থাকা — দুটো আলাদা বার্তা। মোহতামিমকে
    // কখনো duty-র কথা বলা হবে না; তাঁর duty লাগেই না।
    if (!moduleOn("ai_scan") || !canAiScan()) {
      const msg = !moduleOn("ai_scan")
        ? "AI স্ক্যান module চালু নেই। এই প্রতিষ্ঠানের জন্য module চালু করলে মোহতামিম সরাসরি ব্যবহার করতে পারবেন।"
        : "AI স্ক্যানের দায়িত্ব আপনার দেওয়া হয়নি। মোহতামিমের কাছ থেকে দায়িত্ব নিন।";
      adminShell("ai-scan", `
        <section class="card ai-scan-card">
          <h2 class="pa-h-icon">${paIcon("ai-scan","pa-h-ic")}AI স্ক্যান — খাতা থেকে শিক্ষার্থী যোগ</h2>
          ${alertBox("error", msg)}
        </section>`);
      return;
    }
    const tok = store.admin.token;
    const classWord = isSchool() ? "শ্রেণি" : "জামাত";
    let status = null;       // admin_ai_scan_status-এর ফল
    let classes = [];        // status.classes
    let rows = [];           // যাচাইয়ের সারি
    let preview = "";        // compress করা ছবির data URL
    let scanning = false, adding = false;
    let result = null;       // bulk add-এর ফল (PIN শুধু পর্দায়, কোথাও save নয়)
    let invalidIdx = new Set();

    const enDigits = (v) => String(v ?? "")
      .replace(/[০-৯]/g, (d) => "০১২৩৪৫৬৭৮৯".indexOf(d));
    const normMobile = (v) => {
      let n = enDigits(v).replace(/[^0-9+]/g, "");
      if (n.startsWith("+880")) n = "0" + n.slice(4);
      else if (n.startsWith("880") && n.length === 13) n = "0" + n.slice(3);
      return n;
    };
    const normName = (v) => String(v || "").trim()
      .replace(/\s+/g, " ").toLowerCase();
    const normClassText = (v) => normName(v)
      .replace(/[()]/g, " ").replace(/\s+/g, " ").trim()
      .replace(/\s*(জামাত|শ্রেণি|ক্লাস)$/, "").trim();
    // খাতায় লেখা জামাতের নাম status-এর জামাতের সঙ্গে মেলানো;
    // না মিললে খালি থাকবে — মানুষ dropdown থেকে বেছে দেবেন।
    const matchClassId = (raw) => {
      const want = normClassText(raw);
      if (!want) return "";
      const hit = classes.find((c) =>
        normClassText(c.name) === want ||
        normClassText(String(c.name || "") + " " +
          String(c.section || "")) === want);
      return hit ? hit.id : "";
    };
    const FIELD_BN = { name: "নাম", class_name: classWord, class: classWord,
      class_id: classWord, roll: "রোল", roll_no: "রোল", mobile: "মোবাইল",
      guardian_mobile: "মোবাইল" };
    // তালিকার ভেতরে duplicate আভাস (আসল duplicate সার্ভার বলবে):
    // হুবহু একই সারি আবার এলে সেটা নিশ্চিত duplicate ধরে টিক
    // তুলে দেওয়া হয়; আংশিক মিলে শুধু সতর্ক চিহ্ন, টিক থাকে।
    const dupInfo = (i) => {
      const r = rows[i];
      let exact = false, partial = false;
      rows.forEach((o, j) => {
        if (j === i) return;
        const sameRoll = r.class_id && o.class_id &&
          String(r.class_id) === String(o.class_id) &&
          enDigits(r.roll).trim() && enDigits(r.roll).trim() ===
            enDigits(o.roll).trim();
        const sameMobileName = normMobile(r.mobile) &&
          normMobile(r.mobile) === normMobile(o.mobile) &&
          normName(r.name) && normName(r.name) === normName(o.name);
        if (sameRoll && sameMobileName && j < i) exact = true;
        else if (sameRoll || sameMobileName) partial = true;
      });
      return { exact, partial };
    };

    adminShell("ai-scan", `
      <section class="card ai-scan-card" id="ai-upload-card">
        <h2 class="pa-h-icon">${paIcon("ai-scan","pa-h-ic")}AI স্ক্যান — খাতা থেকে শিক্ষার্থী যোগ</h2>
        <p class="muted">পুরনো খাতার পাতার ছবি তুললেই AI পড়ে
          তালিকা সাজিয়ে দেবে। <strong>AI সরাসরি save করবে না —
          যাচাই করে যোগ না চাপলে কেউ যোগ হবে না।</strong>
          খাতায় ${classWord}, শিক্ষার্থীর নাম, রোল আর অভিভাবকের
          মোবাইল লেখা থাকলেই হবে।</p>
        <ol class="ai-steps" id="ai-steps">
          <li data-step="1"><span>১</span> ছবি তুলুন</li>
          <li data-step="2"><span>২</span> AI পড়বে</li>
          <li data-step="3"><span>৩</span> যাচাই করুন</li>
          <li data-step="4"><span>৪</span> যোগ হবে</li>
        </ol>
        <div id="ai-status"><div class="spinner">লোড হচ্ছে…</div></div>
        <div id="ai-msg"></div>
        <div class="ai-upload">
          <label class="btn btn-orange ai-file-btn">ছবি তুলুন
            <input id="ai-cam" type="file" accept="image/*"
              capture="environment" hidden></label>
          <label class="btn plain ai-file-btn">গ্যালারি থেকে ছবি দিন
            <input id="ai-gal" type="file" accept="image/*" hidden></label>
        </div>
        <div id="ai-preview"></div>
      </section>
      <section class="card ai-scan-card" id="ai-rows-card" hidden>
        <h2>AI পড়া তালিকা — যাচাই করে ঠিক করুন</h2>
        <div id="ai-rows-summary"></div>
        <div id="ai-rows-msg"></div>
        <div id="ai-rows"></div>
        <div class="btn-row ai-rows-actions">
          <button class="btn plain" type="button" id="ai-add-row">
            + নতুন সারি যোগ করুন</button>
          <button class="btn btn-orange" type="button" id="ai-add-all">
            যাচাই করে সব যোগ করুন</button>
        </div>
        <p class="muted">হলুদ সারি খাতার সঙ্গে মিলিয়ে দেখুন —
          বিশেষ করে মোবাইল নম্বরের প্রতিটি অঙ্ক। টিক তোলা সারি
          যোগ হবে না।</p>
      </section>
      <div id="ai-result"></div>`);

    const $ = (id) => document.getElementById(id);
    const setStep = (n) => {
      document.querySelectorAll("#ai-steps li").forEach((li) => {
        const k = Number(li.dataset.step);
        li.classList.toggle("on", k === n);
        li.classList.toggle("done", k < n);
      });
    };
    setStep(1);
    const setMsg = (html) => { const m = $("ai-msg"); if (m) m.innerHTML = html || ""; };

    function renderStatus() {
      const box = $("ai-status");
      if (!box) return;
      if (!status) { box.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`; return; }
      if (status.module_enabled === false) {
        box.innerHTML = alertBox("error",
          "AI স্ক্যান module চালু নেই। এই প্রতিষ্ঠানের জন্য module চালু করলে মোহতামিম সরাসরি ব্যবহার করতে পারবেন।");
        return;
      }
      const remaining = status.remaining;
      box.innerHTML = `<p class="ai-quota">আজ বাকি
        <strong>${remaining == null ? "—" : bnNum(remaining)}টি</strong> স্ক্যান
        <span class="muted">· দৈনিক সীমা ${bnNum(status.daily_limit ?? 50)}টি
        · আজ ব্যবহার ${bnNum(status.used_today ?? 0)}টি</span></p>
        ${remaining === 0 ? alertBox("error",
          "আজকের স্ক্যানের সীমা শেষ। আগামীকাল আবার চেষ্টা করুন।") : ""}`;
    }
    async function loadStatus() {
      try {
        const r = await API.rpc("admin_ai_scan_status", { p_token: tok });
        if (r && r.ok === false)
          throw new Error(r.error || "AI স্ক্যানের তথ্য আনা যায়নি।");
        status = r || {};
        classes = Array.isArray(status.classes) ? status.classes : [];
        renderStatus();
        renderPreview();
      } catch (e) {
        const box = $("ai-status");
        if (box) box.innerHTML = alertBox("error", e.message) +
          `<div class="btn-row"><button class="btn plain" type="button"
            id="ai-status-retry">আবার চেষ্টা করুন</button></div>`;
        const b = $("ai-status-retry");
        if (b) b.onclick = () => { status = null; renderStatus(); loadStatus(); };
      }
    }

    function renderPreview() {
      const box = $("ai-preview");
      if (!box) return;
      if (!preview) { box.innerHTML = ""; return; }
      const noQuota = status && status.remaining === 0;
      box.innerHTML = `
        <div class="ai-preview-wrap">
          <img class="ai-preview-img" src="${esc(safeImgUrl(preview))}"
            alt="খাতার পাতার ছবি">
          ${scanning ? `<div class="ai-scanning" role="status">
            <span class="ai-scanning-dot"></span>
            AI খাতা পড়ছে… একটু অপেক্ষা করুন</div>` : ""}
        </div>
        <div class="btn-row">
          <button class="btn btn-orange" type="button" id="ai-scan-btn"
            ${scanning || noQuota ? "disabled" : ""}>
            ${scanning ? "AI খাতা পড়ছে…" : "AI দিয়ে পড়ুন"}</button>
          <span class="muted">ছবি ঝাপসা হলে আবার তুলে দিন —
            পরিষ্কার ছবিতে ভুল কম হয়।</span>
        </div>`;
      const b = $("ai-scan-btn");
      if (b) b.onclick = scan;
    }

    async function onFile(file) {
      if (!file || scanning) return;
      setMsg("");
      try {
        // লম্বা দিক ~1600px JPEG — পড়ার মতো পরিষ্কার, আবার পাঠানোও হালকা
        preview = await compressImage(file, 1600, 1200000);
        result = null; $("ai-result").innerHTML = "";
        setStep(1);
        renderPreview();
      } catch (e) { setMsg(alertBox("error", e.message)); }
    }
    $("ai-cam").onchange = (e) => { onFile(e.target.files[0]); e.target.value = ""; };
    $("ai-gal").onchange = (e) => { onFile(e.target.files[0]); e.target.value = ""; };

    async function scan() {
      if (scanning || !preview) return; // duplicate guard
      scanning = true;
      setMsg("");
      setStep(2);
      renderPreview();
      const ctrl = new AbortController();
      const timer = setTimeout(() => ctrl.abort(), 60000);
      try {
        const res = await fetch("https://pathangon.com/api/ai-scan", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ token: tok, slug: API.slug,
            image: preview,
            image_base64: preview.split(",")[1] || "",
            mime_type: "image/jpeg" }),
          signal: ctrl.signal,
        });
        const data = await res.json().catch(() => null);
        if (!data || data.ok !== true)
          throw new Error((data && data.error) ||
            "AI পড়তে পারেনি। ছবিটা পরিষ্কার করে আবার চেষ্টা করুন।");
        if (data.usage && status) {
          status.used_today = data.usage.used_today;
          status.remaining = data.usage.remaining;
          if (data.usage.daily_limit != null)
            status.daily_limit = data.usage.daily_limit;
          renderStatus();
        }
        const students = Array.isArray(data.students) ? data.students : [];
        rows = students.map((st) => ({
          include: true,
          name: String(st.name || ""),
          class_id: matchClassId(st.class_name),
          class_raw: String(st.class_name || ""),
          roll: st.roll == null ? "" : String(st.roll),
          mobile: String(st.mobile || ""),
          uncertain: st.uncertain === true,
          fields: Array.isArray(st.uncertain_fields)
            ? st.uncertain_fields : [],
          note: String(st.note || ""),
        }));
        rows.forEach((r, i) => { if (dupInfo(i).exact) r.include = false; });
        invalidIdx = new Set();
        $("ai-rows-card").hidden = false;
        renderRows();
        setStep(3);
        if (!rows.length)
          setMsg(alertBox("info",
            "ছবি থেকে কোনো শিক্ষার্থী পড়া যায়নি। পরিষ্কার করে আবার ছবি তুলুন, অথবা নিচে হাতে সারি যোগ করুন।"));
        $("ai-rows-card").scrollIntoView({ behavior: "smooth", block: "start" });
      } catch (e) {
        setStep(1);
        setMsg(alertBox("error", e.name === "AbortError"
          ? "সময় বেশি লাগছে। ইন্টারনেট দেখে আবার চেষ্টা করুন।"
          : e.message) +
          `<div class="btn-row"><button class="btn plain" type="button"
            id="ai-scan-retry">আবার চেষ্টা করুন</button></div>`);
        const b = $("ai-scan-retry");
        if (b) b.onclick = scan;
      } finally {
        clearTimeout(timer);
        scanning = false;
        renderPreview();
      }
    }

    const includedCount = () => rows.filter((r) => r.include).length;
    function renderRows() {
      const box = $("ai-rows");
      if (!box) return;
      const warnCount = rows.filter((r, i) =>
        r.uncertain || !r.class_id || dupInfo(i).partial).length;
      $("ai-rows-summary").innerHTML = `<p class="ai-rows-count">
        <strong>${bnNum(rows.length)} জন</strong> পাওয়া গেছে ·
        <strong>${bnNum(includedCount())} জন</strong> যোগ হবে
        ${warnCount ? `· <span class="ai-warn-text">${bnNum(warnCount)}টি সারি যাচাই করুন</span>` : ""}
        </p>`;
      box.innerHTML = rows.length ? rows.map((r, i) => {
        const dup = dupInfo(i);
        const warn = r.uncertain || !r.class_id ||
          !r.name.trim() || !normMobile(r.mobile);
        const badge = dup.exact || dup.partial
          ? `<span class="badge ai-badge-dup">আগেই আছে</span>`
          : warn ? `<span class="badge warn">যাচাই করুন</span>`
          : `<span class="badge">ঠিক আছে</span>`;
        const notes = [];
        if (r.uncertain) {
          const fl = r.fields.map((f) => FIELD_BN[f] || f).filter(Boolean);
          notes.push("সন্দেহ" + (fl.length ? ": " + fl.join(", ") : "") +
            " — খাতা দেখে ঠিক করুন।");
        }
        if (r.note) notes.push(r.note);
        if (dup.exact) notes.push(
          "হুবহু একই সারি তালিকায় আগেই আছে — এটি যোগ হবে না।");
        else if (dup.partial) notes.push(
          "তালিকার আরেক সারির সঙ্গে রোল/মোবাইল মিলছে — যাচাই করুন, আসল duplicate হলে সার্ভার বাদ দেবে।");
        if (invalidIdx.has(i)) notes.push(
          "নাম, " + classWord + " আর সঠিক ১১ অঙ্কের মোবাইল দিতেই হবে।");
        return `<div class="ai-row${dup.exact || dup.partial ? " ai-row-dup" : warn ? " ai-row-warn" : ""}${invalidIdx.has(i) ? " ai-row-invalid" : ""}${r.include ? "" : " ai-row-off"}"
            data-ai-row="${i}">
          <label class="ai-row-check">
            <input type="checkbox" data-ai-f="include"
              ${r.include ? "checked" : ""} aria-label="যোগ হবে কিনা">
            <span>যোগ হবে</span></label>
          <div class="ai-field ai-f-name"><label>নাম</label>
            <input data-ai-f="name" value="${esc(r.name)}"
              placeholder="শিক্ষার্থীর নাম"></div>
          <div class="ai-field ai-f-class"><label>${classWord}</label>
            <select data-ai-f="class_id"
              class="${r.class_id ? "" : "ai-input-warn"}">
              <option value="">— ${classWord} বেছে নিন —</option>
              ${classes.map((c) => `<option value="${esc(c.id)}"
                ${String(c.id) === String(r.class_id) ? "selected" : ""}>
                ${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</option>`).join("")}
            </select>
            ${r.class_raw && !r.class_id
              ? `<small class="ai-note-warn">খাতায় লেখা: ${esc(r.class_raw)} — মেলেনি, বেছে দিন</small>` : ""}
          </div>
          <div class="ai-field ai-f-roll"><label>রোল</label>
            <input data-ai-f="roll" value="${esc(r.roll)}"
              inputmode="numeric" placeholder="রোল"></div>
          <div class="ai-field ai-f-mobile"><label>মোবাইল</label>
            <input data-ai-f="mobile" value="${esc(r.mobile)}"
              inputmode="tel" placeholder="01XXXXXXXXX"></div>
          <div class="ai-row-side">${badge}
            <button class="btn danger small" type="button"
              data-ai-del="${i}">মুছুন</button></div>
          ${notes.length ? `<div class="ai-row-note">${notes.map(esc).join(" ")}</div>` : ""}
        </div>`;
      }).join("")
        : `<p class="muted">কোনো সারি নেই। নিচে হাতে সারি যোগ করুন,
            অথবা আবার ছবি স্ক্যান করুন।</p>`;
      const addBtn = $("ai-add-all");
      addBtn.textContent = "যাচাই করে সব যোগ করুন (" +
        bnNum(includedCount()) + " জন যোগ হবে)";
      addBtn.disabled = adding || includedCount() === 0;
    }
    // সারি সম্পাদনা: লেখার সময় state-এ রাখা হয় (focus হারায় না);
    // টিক/জামাত বদলালে badge-সহ আবার আঁকা হয়।
    $("ai-rows").addEventListener("input", (e) => {
      const wrap = e.target.closest("[data-ai-row]");
      const f = e.target.dataset && e.target.dataset.aiF;
      if (!wrap || !f) return;
      const i = Number(wrap.dataset.aiRow);
      if (f === "include") rows[i].include = e.target.checked;
      else rows[i][f] = e.target.value;
      invalidIdx.delete(i);
      const addBtn = $("ai-add-all");
      addBtn.textContent = "যাচাই করে সব যোগ করুন (" +
        bnNum(includedCount()) + " জন যোগ হবে)";
      addBtn.disabled = adding || includedCount() === 0;
    });
    $("ai-rows").addEventListener("change", (e) => {
      const f = e.target.dataset && e.target.dataset.aiF;
      if (f === "include" || f === "class_id") renderRows();
    });
    $("ai-rows").addEventListener("click", (e) => {
      const del = e.target.closest("[data-ai-del]");
      if (!del) return;
      rows.splice(Number(del.dataset.aiDel), 1);
      invalidIdx = new Set();
      renderRows();
    });
    $("ai-add-row").onclick = () => {
      rows.push({ include: true, name: "", class_id: "", class_raw: "",
        roll: "", mobile: "", uncertain: false, fields: [], note: "" });
      renderRows();
      const last = document.querySelector(
        `[data-ai-row="${rows.length - 1}"] [data-ai-f="name"]`);
      if (last) last.focus();
    };

    async function addAll() {
      if (adding) return; // duplicate-submit guard
      const picked = rows.map((r, i) => ({ r, i })).filter((x) => x.r.include);
      invalidIdx = new Set(picked.filter(({ r }) =>
        !r.name.trim() || !r.class_id ||
        !/^01[0-9]{9}$/.test(normMobile(r.mobile))).map((x) => x.i));
      if (invalidIdx.size) {
        renderRows();
        $("ai-rows-msg").innerHTML = alertBox("error",
          "লাল চিহ্নিত সারিতে নাম, " + classWord +
          " আর সঠিক ১১ অঙ্কের মোবাইল দিন — তারপর আবার যোগ চাপুন। ওই সারি ঠিক না করে যোগ হবে না।");
        const first = document.querySelector(".ai-row-invalid");
        if (first) first.scrollIntoView({ behavior: "smooth", block: "center" });
        return;
      }
      $("ai-rows-msg").innerHTML = "";
      if (!confirm(bnNum(picked.length) +
        " জন শিক্ষার্থী যোগ করবেন?\nনাম, " + classWord +
        ", রোল আর মোবাইল খাতার সঙ্গে মিলিয়ে দেখেছেন তো?")) return;
      adding = true;
      renderRows();
      try {
        const r = await API.rpc("admin_ai_scan_import", {
          p_token: tok,
          p: { students: picked.map(({ r: row }) => ({
            name: row.name.trim(),
            class_id: (classes.find((c) =>
              String(c.id) === String(row.class_id)) || {}).id ?? row.class_id,
            roll: enDigits(row.roll).trim() || null,
            mobile: normMobile(row.mobile),
          })) },
        });
        if (r && r.ok === false)
          throw new Error(r.error || "যোগ করা যায়নি। আবার চেষ্টা করুন।");
        result = r || {};
        renderResult();
        setStep(4);
        $("ai-rows-card").hidden = true;
        $("ai-result").scrollIntoView({ behavior: "smooth", block: "start" });
      } catch (e) {
        $("ai-rows-msg").innerHTML = alertBox("error", e.message);
      } finally {
        adding = false;
        if (!$("ai-rows-card").hidden) renderRows();
      }
    }
    $("ai-add-all").onclick = addAll;

    function renderResult() {
      const box = $("ai-result");
      if (!box || !result) return;
      const results = Array.isArray(result.results) ? result.results : [];
      const isAdded = (x) => x.ok === true || x.status === "added" ||
        x.status === "ok" ||
        (!!x.student_id && x.ok !== false && x.status !== "skipped");
      // PIN তালিকা: guardians এলে সেটাই; না এলে results-এর
      // temporary_pin থেকে (মোবাইল ধরে একবার করে) সাজানো হয়।
      let guardians = Array.isArray(result.guardians)
        ? result.guardians : [];
      if (!guardians.length) {
        const byMobile = new Map();
        results.filter((x) => x.temporary_pin).forEach((x) => {
          const key = x.mobile || x.temporary_pin;
          if (!byMobile.has(key)) byMobile.set(key, {
            guardian_name: x.guardian_name || "",
            mobile: x.mobile || "",
            temporary_pin: x.temporary_pin,
            student_names: [] });
          if (x.name) byMobile.get(key).student_names.push(x.name);
        });
        guardians = Array.from(byMobile.values());
      }
      const added = result.added_count != null
        ? result.added_count : results.filter(isAdded).length;
      const skipped = result.skipped_count != null
        ? result.skipped_count : results.length - results.filter(isAdded).length;
      box.innerHTML = `
      <section class="card ai-scan-card">
        <h2>যোগের ফলাফল</h2>
        <p class="ai-result-summary">
          <strong>${bnNum(added)} জন</strong> যোগ হয়েছে ·
          <strong>${bnNum(skipped)} জন</strong> বাদ গেছে</p>
        ${results.length ? `<div class="ai-result-rows">
          ${results.map((x) => `<div class="ai-result-row">
            <span class="badge ${isAdded(x) ? "" : "ai-badge-dup"}">
              ${isAdded(x) ? "যোগ হয়েছে" : "বাদ গেছে"}</span>
            <span class="name-font">${esc(x.name || "নাম নেই")}</span>
            <span class="muted">${esc(x.class_name || "")}${x.roll ? " · রোল " + esc(x.roll) : ""}${x.student_code ? " · আইডি " + esc(x.student_code) : ""}</span>
            ${!isAdded(x) && (x.error || x.reason)
              ? `<span class="ai-result-reason">${esc(x.error || x.reason)}</span>` : ""}
          </div>`).join("")}
        </div>` : ""}
      </section>
      ${guardians.length ? `
      <section class="card ai-scan-card ai-pin-card" id="ai-pin-print">
        <h2>নতুন অভিভাবকের অস্থায়ী PIN</h2>
        ${alertBox("error",
          "সতর্কবার্তা: এই PIN এই পর্দা ছাড়লে আর দেখা যাবে না। এখনই ছাপিয়ে বা লিখে অভিভাবককে জানিয়ে দিন। অভিভাবক প্রথম লগইনেই নিজের নতুন PIN বসাতে বাধ্য হবেন — তারপর অস্থায়ী PIN আর কাজ করবে না।")}
        <div class="table-scroll"><table class="list ai-pin-table">
          <thead><tr><th>অভিভাবক</th><th>মোবাইল</th><th>অস্থায়ী PIN</th><th>সন্তান</th></tr></thead>
          <tbody>${guardians.map((g) => `<tr>
            <td class="name-font">${esc(g.guardian_name || "—")}</td>
            <td dir="ltr">${esc(g.mobile || "")}</td>
            <td class="ai-pin-value" dir="ltr">${esc(g.temporary_pin || "")}</td>
            <td>${esc((g.student_names || []).join(", "))}</td>
          </tr>`).join("")}</tbody>
        </table></div>
        <div class="btn-row no-print">
          <button class="btn" type="button" id="ai-pin-print-btn">
            PIN তালিকা ছাপুন</button>
        </div>
      </section>` : `
      <section class="card ai-scan-card">
        <p class="muted">নতুন অভিভাবকের লগইন তৈরি হয়নি —
          যোগ হওয়া শিক্ষার্থীদের অভিভাবকের লগইন আগেই ছিল।</p>
      </section>`}
      <div class="btn-row no-print">
        <button class="btn btn-orange" type="button" id="ai-scan-again">
          আরেক পাতা স্ক্যান করুন</button>
      </div>`;
      const printBtn = $("ai-pin-print-btn");
      if (printBtn) printBtn.onclick = () => {
        document.documentElement.classList.add("ai-print-pin");
        const done = () =>
          document.documentElement.classList.remove("ai-print-pin");
        window.addEventListener("afterprint", done, { once: true });
        window.print();
        setTimeout(done, 1000);
      };
      $("ai-scan-again").onclick = () => {
        rows = []; preview = ""; result = null;
        invalidIdx = new Set();
        box.innerHTML = "";
        $("ai-rows-card").hidden = true;
        renderPreview();
        setMsg("");
        setStep(1);
        loadStatus();
        $("ai-upload-card").scrollIntoView(
          { behavior: "smooth", block: "start" });
      };
    }

    loadStatus();
  }

  // ---------- অ্যাডমিন/শিক্ষক/হিসাবরক্ষক: জামাত/শ্রেণি গ্রুপ ----------
  function pageAdminGroup() {
    if (!adminGuard()) return;
    const a = store.admin;
    const allowed = moduleOn("jamaat_group") &&
      (a.role === "muhtamim" || a.role === "teacher"
        || hasDuty("jamaat_group"));
    if (!allowed) { location.hash = "#/admin/home"; return; }
    adminShell("group", `
      <section class="card pa-group-card">
        <h2 class="pa-h-icon">${paIcon("group","pa-h-ic")}${esc(groupLabel())}</h2>
        <div id="a-group"></div>
      </section>`);
    mountJamaatGroup(document.getElementById("a-group"), a.token, {
      role: a.role,
      canManage: a.role === "muhtamim",
      canModerate: a.role === "muhtamim" || hasDuty("jamaat_group"),
    });
  }

  // ---------- অ্যাডমিন: শিক্ষক ও বেতন ----------
  async function pageAdminTeachers() {
    if (!adminGuard()) return;
    if (!moduleOn("teachers")) { location.hash = "#/admin/students"; return; }
    if (roleBlock("teachers", ["muhtamim", "accountant"],
      "শিক্ষক ও বেতনের তথ্য সংবেদনশীল — শুধু মুহতামিম ও হিসাবরক্ষক দেখতে পারেন।")) return;
    const isMuhtamim = store.admin.role === "muhtamim";
    adminShell("teachers", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const [teachers, teachClasses] = await Promise.all([
        API.rpc("admin_list_teachers", { p_token: store.admin.token }),
        API.rpc("admin_list_classes", { p_token: store.admin.token })]);
      adminShell("teachers", `
        <section class="card"><h2>শিক্ষক তালিকা (${teachers.length})</h2>
          <div id="teach-msg"></div>
          <div class="stat-grid">
            <div class="stat"><strong>${bnNum(teachers.length)}</strong><span>মোট শিক্ষক</span></div>
            <div class="stat"><strong>${bnNum(teachers.filter((t) => t.is_active).length)}</strong><span>চালু আছেন</span></div>
            <div class="stat"><strong>${taka(teachers.filter((t) => t.is_active).reduce((a, t) => a + Number(t.monthly_salary || 0), 0))}</strong><span>মাসিক বেতন মোট</span></div>
          </div>
          ${teachers.length ? `<div class="teacher-grid" style="margin-top:14px">
            ${teachers.map((t) => `<div class="teacher-card">
              ${teacherAva(t, "teacher-card-ava")}
              <div class="name-font" style="font-size:1.1rem">${esc(t.name)}
                ${t.is_active ? "" : `<span class="badge off">বন্ধ</span>`}</div>
              <div class="muted">${esc(t.designation || "—")}</div>
              <div class="teacher-card-rows">
                <span>মোবাইল</span><strong>${esc(t.mobile || "—")}</strong>
                <span>যোগদান</span><strong>${t.joining_date ? bnDate(t.joining_date) : "—"}</strong>
                <span>মাসিক বেতন</span><strong>${taka(t.monthly_salary)}</strong>
                <span>শেষ বেতন</span><strong>${t.last_paid_month ? esc(t.last_paid_month) : "—"}</strong>
                <span>লগইন</span><strong>${t.has_login ? esc(t.mobile || "চালু") : "নেই"}</strong>
                <span>দায়িত্বের ক্লাস</span><strong>${(t.class_names || []).length
                  ? esc(t.class_names.join(", ")) : "—"}</strong>
              </div>
              ${isMuhtamim ? `<div class="btn-row" style="justify-content:center">
                <button class="btn plain small" data-teach-edit="${t.id}">সম্পাদনা</button>
                <button class="btn danger small" data-teach-del="${t.id}">মুছুন</button></div>` : ""}
            </div>`).join("")}
          </div>` : `<p class="muted" style="margin-top:12px">এখনো কোনো শিক্ষক যোগ হয়নি।</p>`}
          ${isMuhtamim ? `<form id="teach-form"><input type="hidden" name="id">
            <div class="grid2">
              <div><label>শিক্ষকের নাম *</label><input name="name" required></div>
              <div><label>পদ</label><input name="designation" placeholder="যেমন: মুহাদ্দিস"></div>
              <div><label>মোবাইল</label><input name="mobile" inputmode="tel" placeholder="01XXXXXXXXX"></div>
              <div><label>যোগদানের তারিখ</label><input name="joining_date" type="date"></div>
              <div><label>মাসিক বেতন (টাকা)</label><input name="monthly_salary" type="number" min="0" step="any" inputmode="decimal"></div>
              <div><label>লগইন পাসওয়ার্ড</label><input name="login_pin" type="password" inputmode="numeric" autocomplete="new-password" placeholder="কমপক্ষে ৪ সংখ্যা"></div>
            </div>
            <p class="muted" style="margin:8px 0">শিক্ষক মোবাইল নম্বর ও এই পাসওয়ার্ড দিয়ে
            লগইন করে নিজের প্যানেলে ঢুকবেন। সম্পাদনার সময় পাসওয়ার্ড খালি রাখলে আগেরটাই থাকবে।</p>
            <label>দায়িত্বের ক্লাস / জামাত</label>
            <div class="check-grid" id="teach-class-box">
              ${teachClasses.length ? teachClasses.map((c) =>
                `<label class="switch-line"><input type="checkbox" name="teach_class" value="${c.id}"> ${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</label>`).join("")
                : `<span class="muted">আগে জামাত / ক্লাস তৈরি করুন।</span>`}
            </div>
            <label class="switch-line"><input type="checkbox" name="is_active" checked> চালু আছেন</label>
            <div class="btn-row"><button class="btn" type="submit" id="teach-submit">শিক্ষক যোগ করুন</button>
            <button class="btn plain" type="button" id="teach-cancel" style="display:none">সম্পাদনা বাতিল</button></div>
          </form>` : `<p class="muted">শিক্ষক যোগ/সম্পাদনা করতে পারেন শুধু মুহতামিম। বেতন রেকর্ড আপনি করতে পারবেন।</p>`}
        </section>
        <section class="card"><h2>বেতন রেকর্ড</h2>
          <p class="muted">বেতন এখানে রেকর্ড করলেই আয়-ব্যয়ে আলাদা লাইনে ব্যয় ধরা হবে —
          <strong>ম্যানুয়াল আয়-ব্যয় খাতায় বেতন আবার লিখবেন না</strong>, নইলে দ্বিগুণ গণনা হবে।
          এক শিক্ষকের এক মাসে একটাই রেকর্ড থাকে; আবার দিলে আগেরটা হালনাগাদ হয়।</p>
          <form id="salary-form"><div class="grid2">
            <div><label>শিক্ষক *</label><select name="teacher_id" id="salary-teacher" required>
              <option value="">— বেছে নিন —</option>
              ${teachers.filter((t) => t.is_active).map((t) =>
                `<option value="${t.id}" data-salary="${t.monthly_salary}">${esc(t.name)}${t.designation ? " (" + esc(t.designation) + ")" : ""}</option>`).join("")}
            </select></div>
            <div><label>কোন মাসের বেতন *</label><input name="month" type="month" value="${monthStr()}" required></div>
            <div><label>পরিমাণ (টাকা) *</label><input name="amount" type="number" min="1" step="any" required inputmode="decimal"></div>
            <div><label>পরিশোধের তারিখ</label><input name="paid_on" type="date" value="${todayStr()}"></div>
            <div><label>নোট (থাকলে)</label><input name="note"></div>
          </div>
          <div class="btn-row"><button class="btn" type="submit">বেতন রেকর্ড করুন</button></div></form>
          <label>মাসের বেতন তালিকা</label>
          <input type="month" id="salary-month" value="${monthStr()}" style="max-width:220px">
          <div id="salary-list" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div>
        </section>`);
      const msg = document.getElementById("teach-msg");
      const loadSalaries = async () => {
        const el = document.getElementById("salary-list");
        el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const rows = await API.rpc("admin_list_salaries",
            { p_token: store.admin.token, p_month: document.getElementById("salary-month").value || monthStr() });
          const total = rows.reduce((a, r) => a + Number(r.amount || 0), 0);
          el.innerHTML = rows.length ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>শিক্ষক</th><th>মাস</th><th>পরিমাণ</th><th>পরিশোধের তারিখ</th><th></th></tr></thead>
            <tbody>${rows.map((r) => `<tr>
              <td class="name-font">${esc(r.teacher_name)}${r.note ? `<br><span class="muted">${esc(r.note)}</span>` : ""}</td>
              <td>${esc(r.month)}</td><td>${taka(r.amount)}</td><td>${bnDate(r.paid_on)}</td>
              <td>${isMuhtamim ? `<button class="btn danger small" data-salary-del="${r.id}">মুছুন</button>` : ""}</td>
            </tr>`).join("")}
            <tr class="total-row"><td>মোট</td><td></td><td>${taka(total)}</td><td></td><td></td></tr>
            </tbody></table></div>`
            : `<p class="muted">এই মাসে এখনো কোনো বেতন রেকর্ড হয়নি।</p>`;
          el.querySelectorAll("[data-salary-del]").forEach((btn) => btn.onclick = async () => {
            if (!confirm("এই বেতন রেকর্ডটা মুছে ফেলবেন? আয়-ব্যয়ের হিসাব বদলে যাবে।")) return;
            try {
              await API.rpc("admin_delete_salary",
                { p_token: store.admin.token, p_id: btn.dataset.salaryDel });
              loadSalaries();
            } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          });
        } catch (e) { el.innerHTML = alertBox("error", e.message); }
      };
      document.getElementById("salary-month").onchange = loadSalaries;
      loadSalaries();
      const salaryForm = document.getElementById("salary-form");
      document.getElementById("salary-teacher").onchange = (e) => {
        const opt = e.target.options[e.target.selectedIndex];
        if (opt && opt.dataset.salary) fld(salaryForm, "amount").value = opt.dataset.salary;
      };
      salaryForm.onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(salaryForm);
        const btn = salaryForm.querySelector("button[type=submit]");
        btn.disabled = true; btn.textContent = "রেকর্ড হচ্ছে…";
        try {
          const r = await API.rpc("admin_record_salary", { p_token: store.admin.token, p: {
            teacher_id: fd.get("teacher_id"), month: fd.get("month"),
            amount: fd.get("amount"), paid_on: fd.get("paid_on") || null,
            note: fd.get("note") || "" } });
          msg.innerHTML = alertBox("ok",
            `${r.teacher_name}-এর ${r.month} মাসের বেতন ${taka(r.amount)} রেকর্ড হয়েছে।`);
          document.getElementById("salary-month").value = fd.get("month");
          loadSalaries();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "বেতন রেকর্ড করুন"; }
      };
      if (isMuhtamim) {
        const form = document.getElementById("teach-form");
        const reset = () => {
          form.reset();
          form.querySelector("[name=id]").value = "";
          fld(form, "is_active").checked = true;
          document.getElementById("teach-submit").textContent = "শিক্ষক যোগ করুন";
          document.getElementById("teach-cancel").style.display = "none";
        };
        document.getElementById("teach-cancel").onclick = reset;
        form.onsubmit = async (ev) => {
          ev.preventDefault();
          const fd = new FormData(form);
          const btn = document.getElementById("teach-submit");
          btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
          try {
            await API.rpc("admin_save_teacher", { p_token: store.admin.token, p: {
              id: fd.get("id") || null, name: fd.get("name"),
              designation: fd.get("designation"), mobile: fd.get("mobile"),
              joining_date: fd.get("joining_date") || null,
              monthly_salary: fd.get("monthly_salary") || 0,
              login_pin: fd.get("login_pin") || "",
              class_ids: [...form.querySelectorAll("[name=teach_class]:checked")]
                .map((x) => x.value),
              is_active: fld(form, "is_active").checked } });
            msg.innerHTML = alertBox("ok", "শিক্ষকের তথ্য সংরক্ষণ হয়েছে।");
            pageAdminTeachers();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          finally { btn.disabled = false; }
        };
        document.querySelectorAll("[data-teach-edit]").forEach((btn) => btn.onclick = () => {
          const t = teachers.find((x) => x.id === btn.dataset.teachEdit);
          form.querySelector("[name=id]").value = t.id;
          fld(form, "name").value = t.name; fld(form, "designation").value = t.designation || "";
          fld(form, "mobile").value = t.mobile || "";
          fld(form, "joining_date").value = t.joining_date || "";
          fld(form, "monthly_salary").value = t.monthly_salary;
          fld(form, "login_pin").value = "";
          form.querySelectorAll("[name=teach_class]").forEach((x) => {
            x.checked = (t.class_ids || []).includes(x.value);
          });
          fld(form, "is_active").checked = !!t.is_active;
          document.getElementById("teach-submit").textContent = "হালনাগাদ করুন";
          document.getElementById("teach-cancel").style.display = "";
          form.scrollIntoView({ behavior: "smooth" });
        });
        document.querySelectorAll("[data-teach-del]").forEach((btn) => btn.onclick = async () => {
          const t = teachers.find((x) => x.id === btn.dataset.teachDel);
          if (!confirm(`"${t.name}"-কে মুছে ফেলবেন? তার সব বেতন রেকর্ডও মুছে যাবে।`)) return;
          try {
            await API.rpc("admin_delete_teacher",
              { p_token: store.admin.token, p_id: btn.dataset.teachDel });
            pageAdminTeachers();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        });
      }
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: রিপোর্ট / CSV ----------
  async function pageAdminReports() {
    if (!adminGuard()) return;
    if (!moduleOn("reports")) { location.hash = "#/admin/students"; return; }
    if (roleBlock("reports", ["muhtamim", "accountant"],
      "রিপোর্ট দেখার অনুমতি শুধু মুহতামিম ও হিসাবরক্ষকের আছে।")) return;
    adminShell("reports", `<section class="card"><h2>রিপোর্ট ডাউনলোড (CSV)</h2>
      <p class="muted">CSV ফাইল Excel-এ খুলবে, বাংলা ঠিকমতো দেখাবে।
      ফি ও আয়-ব্যয়ের রিপোর্টে মাস বেছে নিন; ছাত্র তালিকা সবসময় পুরোটা আসবে।</p>
      <div id="rep-msg"></div>
      <label>মাস</label>
      <input type="month" id="rep-month" value="${monthStr()}" style="max-width:220px">
      <div class="btn-row">
        <button class="btn" data-rep="students">ছাত্র তালিকা CSV</button>
        <button class="btn" data-rep="fees">ফি পরিশোধ CSV</button>
        <button class="btn" data-rep="attendance">হাজিরা (মাস) CSV</button>
        <button class="btn" data-rep="accounts">আয়-ব্যয় CSV</button>
      </div>
      <p class="muted" style="margin-top:12px">আয়-ব্যয় CSV-তে ফি, অনুদান, ম্যানুয়াল এন্ট্রি ও
      শিক্ষক বেতন — সব লাইন তারিখ অনুযায়ী থাকে; যাকাতের লাইনে তহবিল কলামে "যাকাত" লেখা থাকে।</p>
      </section>`);
    const msg = document.getElementById("rep-msg");
    const SPECS = {
      students: { file: () => "ছাত্র-তালিকা.csv",
        headers: ["ID নম্বর", "নাম", "বাবার নাম", "মায়ের নাম", "জামাত", "রোল",
          "জন্ম তারিখ", "রক্তের গ্রুপ", "অভিভাবকের নাম", "অভিভাবকের মোবাইল", "ঠিকানা", "চালু"],
        row: (r) => [r.student_code, r.name, r.father_name, r.mother_name, r.class_name,
          r.roll_no, r.date_of_birth || "", r.blood_group, r.guardian_name,
          r.guardian_mobile, r.address, r.is_active ? "হ্যাঁ" : "না"] },
      fees: { file: (m) => `ফি-পরিশোধ-${m}.csv`,
        headers: ["তারিখ", "রসিদ নম্বর", "ছাত্রের নাম", "ID নম্বর", "জামাত", "খাত", "মাধ্যম", "পরিমাণ"],
        row: (r) => [r.paid_on, r.receipt_no, r.student_name, r.student_code,
          r.class_name, r.title, METHOD[r.method] || r.method, r.amount] },
      attendance: { file: (m) => `হাজিরা-${m}.csv`,
        headers: ["ছাত্রের নাম", "ID নম্বর", "জামাত", "রোল", "উপস্থিত", "অনুপস্থিত", "ছুটি"],
        row: (r) => [r.student_name, r.student_code, r.class_name, r.roll_no,
          r.present, r.absent, r.leave] },
      accounts: { file: (m) => `আয়-ব্যয়-${m}.csv`,
        headers: ["তারিখ", "ধরন", "তহবিল", "ক্যাটাগরি", "বিবরণ", "আয়", "ব্যয়"],
        row: (r) => [r.date, r.type, r.fund, r.category, r.title, r.income, r.expense] },
    };
    document.querySelectorAll("[data-rep]").forEach((btn) => btn.onclick = async () => {
      const kind = btn.dataset.rep;
      const month = document.getElementById("rep-month").value || monthStr();
      btn.disabled = true; btn.textContent = "তৈরি হচ্ছে…"; msg.innerHTML = "";
      try {
        const rows = await API.rpc("admin_report_data",
          { p_token: store.admin.token, p_kind: kind, p_month: kind === "students" ? "" : month });
        const spec = SPECS[kind];
        downloadCsv(spec.file(month), spec.headers, rows.map(spec.row));
        msg.innerHTML = alertBox("ok", `রিপোর্ট ডাউনলোড হয়েছে (${bnNum(rows.length)}টি সারি)।`);
      } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      finally { btn.disabled = false; btn.textContent = btn.dataset.label || btn.textContent; }
    });
    document.querySelectorAll("[data-rep]").forEach((btn) => { btn.dataset.label = btn.textContent; });
  }

  // ---------- অ্যাডমিন: ব্যাকআপ / restore ----------
  async function pageAdminBackup() {
    if (!adminGuard()) return;
    if (!moduleOn("reports")) { location.hash = "#/admin/students"; return; }
    if (roleBlock("backup", ["muhtamim"],
      "ব্যাকআপ ডাউনলোড ও restore শুধু মুহতামিম করতে পারেন।")) return;
    adminShell("backup", `
      <section class="card"><h2>ব্যাকআপ ডাউনলোড</h2>
        <p class="muted">আপনার প্রতিষ্ঠানের সব তথ্য (ছাত্র, ফি, হাজিরা, হিসাব, পরীক্ষা, লাইব্রেরি —
        সব টেবিল) একটা JSON ফাইলে ডাউনলোড হবে। নিরাপত্তার জন্য ব্যাকআপে
        <strong>PIN hash, লগইন session ও বিকাশের স্ক্রিনশট থাকে না</strong> —
        তাই restore-এর পর অভিভাবকদের পিন আবার বসাতে হবে।</p>
        <div id="bkp-msg"></div>
        <div class="btn-row"><button class="btn" id="bkp-download">ব্যাকআপ ডাউনলোড করুন</button></div>
      </section>
      <section class="card"><h2>ব্যাকআপ থেকে restore</h2>
        ${alertBox("error", "সতর্কতা: restore করলে এই প্রতিষ্ঠানের বর্তমান সব ডাটা মুছে গিয়ে ব্যাকআপের ডাটা বসবে। এটা ফেরত আনা যাবে না। আগে বর্তমান ডাটার ব্যাকআপ ডাউনলোড করে রাখুন। অন্য প্রতিষ্ঠানের ডাটা এতে ছোঁয়া হবে না।")}
        <label>ব্যাকআপ ফাইল (.json)</label>
        <input type="file" id="bkp-file" accept=".json,application/json">
        <div class="btn-row"><button class="btn danger" id="bkp-restore">restore করুন</button></div>
      </section>`);
    const msg = document.getElementById("bkp-msg");
    document.getElementById("bkp-download").onclick = async (ev) => {
      const btn = ev.currentTarget;
      btn.disabled = true; btn.textContent = "তৈরি হচ্ছে…"; msg.innerHTML = "";
      try {
        const data = await API.rpc("admin_backup_data", { p_token: store.admin.token });
        downloadBlob(`madrasa-backup-${todayStr()}.json`,
          JSON.stringify(data, null, 2), "application/json;charset=utf-8");
        msg.innerHTML = alertBox("ok", "ব্যাকআপ ডাউনলোড হয়েছে। ফাইলটা নিরাপদ জায়গায় রাখুন।");
      } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      finally { btn.disabled = false; btn.textContent = "ব্যাকআপ ডাউনলোড করুন"; }
    };
    document.getElementById("bkp-restore").onclick = async (ev) => {
      const file = document.getElementById("bkp-file").files[0];
      if (!file) { msg.innerHTML = alertBox("error", "আগে ব্যাকআপ ফাইল বেছে নিন।"); return; }
      let data;
      try { data = JSON.parse(await file.text()); }
      catch (_) { msg.innerHTML = alertBox("error", "ফাইলটা পড়া যাচ্ছে না। সঠিক ব্যাকআপ ফাইল দিন।"); return; }
      if (data.format !== "madrasa-backup") {
        msg.innerHTML = alertBox("error", "এই ফাইলটা এই সিস্টেমের ব্যাকআপ নয়।"); return;
      }
      const from = data.madrasa && data.madrasa.name ? ` (${data.madrasa.name})` : "";
      if (!confirm(`সত্যিই restore করবেন?${from}\nএই প্রতিষ্ঠানের বর্তমান সব ডাটা মুছে ব্যাকআপের ডাটা বসবে।`)) return;
      if (!confirm("আবার নিশ্চিত করুন — বর্তমান ডাটা ফেরত আনা যাবে না। restore শুরু করব?")) return;
      const btn = ev.currentTarget;
      btn.disabled = true; btn.textContent = "restore হচ্ছে…"; msg.innerHTML = "";
      try {
        const r = await API.rpc("admin_restore_data",
          { p_token: store.admin.token, p: data });
        const counts = r.counts || {};
        msg.innerHTML = alertBox("ok",
          `restore হয়েছে। ছাত্র ${bnNum(counts.students || 0)} জন, ফি পরিশোধ ${bnNum(counts.fee_payments || 0)}টি, ` +
          `শিক্ষক ${bnNum(counts.teachers || 0)} জন ফিরে এসেছে। অভিভাবকদের পিন আবার বসিয়ে দিন।`);
        await loadSite(needsFullSite(location.hash || "#/"));
      } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      finally { btn.disabled = false; btn.textContent = "restore করুন"; }
    };
  }

  // ---------- অ্যাডমিন: SMS (bulk বন্ধ — শুধু forgot কোড) + গেট SMS সেটিংস ----------
  async function pageAdminSms() {
    if (!adminGuard()) return;
    if (!moduleOn("sms")) { location.hash = "#/admin/students"; return; }
    if (roleBlock("sms", ["muhtamim"],
      "SMS পাঠানো ও সেটিংস শুধু মুহতামিম দেখতে ও বদলাতে পারেন।")) return;
    adminShell("sms", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const softSms = async (fn) => { try { return await fn(); } catch (_) { return null; } };
      const [s, log, myMobile] = await Promise.all([
        API.rpc("admin_get_sms_settings", { p_token: store.admin.token }),
        API.rpc("admin_list_sms_log", { p_token: store.admin.token }),
        softSms(() => API.rpc("admin_my_mobile", { p_token: store.admin.token })),
      ]);
      adminShell("sms", `
        <section class="card"><h2>অভিভাবকদের SMS</h2>
          ${alertBox("info", "অভিভাবকদের কাছে একসঙ্গে SMS পাঠানো এখন বন্ধ আছে। " +
            "এখন SMS শুধু পাসওয়ার্ড ভুলে গেলে যাচাই কোড পাঠাতে ব্যবহার হয়। " +
            "নোটিশ/অনুপস্থিতির খবর অ্যাপের notification-এ যাবে।")}
        </section>
        <section class="card"><h2>আমার মোবাইল নম্বর</h2>
          <div id="my-mobile-msg"></div>
          <p class="muted">এই নম্বর দিয়ে লগইনও করা যাবে, আর পাসওয়ার্ড ভুলে গেলে
          কোড এই নম্বরেই যাবে।</p>
          <label>মোবাইল নম্বর</label>
          <input id="my-mobile" inputmode="tel" placeholder="01XXXXXXXXX"
            value="${esc((myMobile && myMobile.mobile) || "")}">
          <div class="btn-row"><button class="btn" id="my-mobile-btn" type="button">নম্বর সংরক্ষণ করুন</button></div>
        </section>
        <section class="card"><h2>গেট SMS</h2>
          ${alertBox("info", "গেটের মেশিন সংযোগের অপেক্ষায় — ছাত্র ঢোকা/বের হওয়ার SMS এখনো যাবে না। মেশিন সংযোগ হলে তবেই যাবে। এখন শুধু সেটিংস ঠিক করে রাখা যাবে।")}
          <div id="sms-msg"></div>
          <form id="sms-form">
            <div class="grid2">
              <div><label>মেশিনের নাম</label><input name="device_name" value="${esc(s.device_name || "")}" placeholder="যেমন: প্রধান গেট"></div>
              <div><label>মেশিনের ID / সিরিয়াল</label><input name="device_id" value="${esc(s.device_id || "")}"></div>
              <div><label>SMS গেটওয়ের নাম</label><input name="gateway_name" value="${esc(s.gateway_name || "")}"></div>
              <div><label>গেটওয়ের ঠিকানা (URL)</label><input name="gateway_url" value="${esc(s.gateway_url || "")}"></div>
            </div>
            <label class="switch-line"><input type="checkbox" name="send_on_entry" ${s.send_on_entry ? "checked" : ""}>
              ছাত্র ঢুকলে SMS পাঠান</label>
            <label class="switch-line"><input type="checkbox" name="send_on_exit" ${s.send_on_exit ? "checked" : ""}>
              ছাত্র বের হলে SMS পাঠান</label>
            <label>ঢোকার বার্তা</label>
            <textarea name="entry_message" rows="2">${esc(s.entry_message || "")}</textarea>
            <label>বের হওয়ার বার্তা</label>
            <textarea name="exit_message" rows="2">${esc(s.exit_message || "")}</textarea>
            <p class="muted">বার্তায় <strong>{নাম}</strong> লিখলে ছাত্রের নাম আর <strong>{সময়}</strong> লিখলে
            ওই সময়টা বসে যাবে। উদাহরণ: <span id="sms-example"></span></p>
            <div class="btn-row"><button class="btn" type="submit">সেটিংস সংরক্ষণ করুন</button></div>
          </form>
        </section>
        <section class="card"><h2>পাঠানো SMS-এর তালিকা</h2>
          ${log.length ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>সময়</th><th>ছাত্র</th><th>মোবাইল</th><th>বার্তা</th><th>অবস্থা</th></tr></thead>
            <tbody>${log.map((l) => `<tr><td>${bnDate(l.created_at)}</td>
              <td>${esc(l.student_name || "—")}</td><td>${esc(l.mobile)}</td>
              <td>${esc(l.message)}</td><td>${esc(l.status)}</td></tr>`).join("")}</tbody>
            </table></div>`
            : `<p class="muted">এখনো কোনো SMS পাঠানো হয়নি। মেশিন সংযোগ হলে পাঠানো বার্তা এখানে দেখাবে।</p>`}
        </section>`);
      // ----- নিজের মোবাইল নম্বর -----
      const myMobileBtn = document.getElementById("my-mobile-btn");
      myMobileBtn.onclick = async () => {
        const mMsg = document.getElementById("my-mobile-msg");
        myMobileBtn.disabled = true;
        try {
          await API.rpc("admin_set_own_mobile", {
            p_token: store.admin.token,
            p_mobile: document.getElementById("my-mobile").value.trim(),
          });
          mMsg.innerHTML = alertBox("ok",
            "নম্বর সংরক্ষণ হয়েছে। এবার এই নম্বর দিয়েও লগইন করা যাবে।");
        } catch (e) { mMsg.innerHTML = alertBox("error", e.message); }
        finally { myMobileBtn.disabled = false; }
      };
      const form = document.getElementById("sms-form");
      const example = () => {
        document.getElementById("sms-example").textContent =
          (fld(form, "entry_message").value || "")
            .replaceAll("{নাম}", "আব্দুল্লাহ").replaceAll("{সময়}", "সকাল ৮:০৫");
      };
      fld(form, "entry_message").oninput = example;
      example();
      form.onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(form);
        const btn = form.querySelector("button[type=submit]");
        btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
        try {
          await API.rpc("admin_save_sms_settings", { p_token: store.admin.token, p: {
            device_name: fd.get("device_name"), device_id: fd.get("device_id"),
            gateway_name: fd.get("gateway_name"), gateway_url: fd.get("gateway_url"),
            send_on_entry: fld(form, "send_on_entry").checked,
            send_on_exit: fld(form, "send_on_exit").checked,
            entry_message: fd.get("entry_message"), exit_message: fd.get("exit_message") } });
          document.getElementById("sms-msg").innerHTML =
            alertBox("ok", "সেটিংস সংরক্ষণ হয়েছে। মেশিন সংযোগ না হওয়া পর্যন্ত SMS যাবে না।");
        } catch (e) {
          document.getElementById("sms-msg").innerHTML = alertBox("error", e.message);
        } finally { btn.disabled = false; btn.textContent = "সেটিংস সংরক্ষণ করুন"; }
      };
    } catch (e) { adminError(e); }
  }

  // ---------- ID কার্ড প্রিভিউ (ছাত্র / ভর্তি আবেদন) ----------
  async function idCardModal(studentLike) {
    // আইডি কার্ড সবসময় দেখা যাবে (মডিউল বন্ধ থাকলেও)
    const s = settings();
    const back = document.createElement("div");
    back.className = "modal-back";
    back.innerHTML = `<div class="modal" style="max-width:760px">
      <h2>ID কার্ড — ${esc(studentLike.name || "")}</h2>
      <label>টেমপ্লেট বেছে নিন</label>
      <select id="idc-template" style="max-width:280px">
        ${window.IDCard.templates.map(([k, t]) =>
          `<option value="${k}" ${k === (s.id_card_template || "green-wave") ? "selected" : ""}>${t}</option>`).join("")}
      </select>
      <div class="idc-preview-wrap" id="idc-preview" style="margin-top:14px"></div>
      <p class="muted">ছাপা হবে প্রতি পাশ 54×85.6mm (সাধারণ ID কার্ডের মাপ)। সামনের পাশ এক পেজে, পেছনের পাশ পরের পেজে আসবে।</p>
      <div class="btn-row">
        <button class="btn" id="idc-print">ID কার্ড ছাপুন</button>
        <button class="btn plain" id="idc-close">বন্ধ করুন</button>
      </div></div>`;
    document.body.appendChild(back);
    const sel = back.querySelector("#idc-template");
    const render = () => {
      back.querySelector("#idc-preview").innerHTML =
        window.IDCard.render(studentLike, s, sel.value);
    };
    sel.onchange = render;
    render();
    back.querySelector("#idc-close").onclick = () => back.remove();
    back.querySelector("#idc-print").onclick = () =>
      window.IDCard.print(studentLike, s, sel.value);
  }

  // ---------- সুপার অ্যাডমিন ----------
  const MODULES = [["attendance", "হাজিরা"], ["fees", "ফি"], ["donors", "দাতা/যাকাত"],
    ["accounts", "আয়-ব্যয়"],
    ["files", "ফাইল/PDF"], ["notices", "নোটিশ"], ["gallery", "গ্যালারি"], ["exams", "পরীক্ষা"],
    ["routine", "রুটিন"], ["leave", "ছুটি"], ["library", "লাইব্রেরি"], ["bkash", "বিকাশ"],
    ["sms", "গেট SMS"], ["reports", "রিপোর্ট"], ["id_card", "আইডি কার্ড"],
    ["diary", "ডায়েরি"], ["complaints", "অভিযোগ বাক্স"],
    ["jamaat_group", "জামাত/শ্রেণি গ্রুপ"],
    ["ai_scan", "AI স্ক্যান"],
    ["teachers", "শিক্ষক ও বেতন"]];
  const CORE_MODULES = ["attendance", "fees", "notices", "teachers"];
  const ROLE_NAMES = { super_admin: "সুপার অ্যাডমিন", muhtamim: "প্রতিষ্ঠান অ্যাডমিন",
    accountant: "হিসাবরক্ষক", teacher: "শিক্ষক" };
  const AUDIT_NAMES = { institution_create: "প্রতিষ্ঠান তৈরি",
    institution_update: "প্রতিষ্ঠানের তথ্য বদল", template_set: "টেমপ্লেট বাছাই",
    module_set: "মডিউল চালু/বন্ধ", admin_create: "অ্যাডমিন অ্যাকাউন্ট তৈরি",
    super_admin_create: "সুপার অ্যাডমিন অ্যাকাউন্ট তৈরি",
    admin_pin_reset: "PIN রিসেট", admin_2fa_disable: "ইমেইল কোড বন্ধ", admin_set_active: "অ্যাকাউন্ট চালু/বন্ধ",
    lead_mark_seen: "লিড দেখা হয়েছে চিহ্ন",
    payment_approve: "পেমেন্ট অনুমোদন", payment_reject: "পেমেন্ট বাতিল",
    payment_decide: "পেমেন্ট সিদ্ধান্ত",
    payment_device_create: "SMS ডিভাইস সিক্রেট তৈরি",
    trial_start: "ফ্রি ট্রায়াল চালু",
    do_not_call_set: "আর ফোন না করার চিহ্ন" };

  // ----- পেমেন্ট (SMS-ডিটেক্ট) -----
  // অবস্থা: created/submitted/matched/amount_mismatch/sender_mismatch/
  // rejected/approved
  const PAY_STATUS = {
    created: ["অর্ডার তৈরি", ""],
    submitted: ["যাচাই অপেক্ষমাণ", "warn"],
    matched: ["SMS মিলেছে", ""],
    amount_mismatch: ["পরিমাণ মেলেনি", "warn"],
    sender_mismatch: ["পাঠানো নম্বর মেলেনি", "warn"],
    approved: ["অনুমোদিত", ""],
    rejected: ["বাতিল", "off"],
  };
  // অপেক্ষমাণ (submitted/amount_mismatch/sender_mismatch) সবার আগে
  const PAY_PRIORITY = { sender_mismatch: 0, amount_mismatch: 1,
    submitted: 2, matched: 3, created: 4, approved: 5, rejected: 6 };
  function payPackage(v) {
    const names = { small: "ছোট", medium: "মাঝারি", large: "বড়",
      basic: "বেসিক", standard: "স্ট্যান্ডার্ড", premium: "প্রিমিয়াম" };
    return names[String(v || "").toLowerCase()] || v || "—";
  }
  function payProduct(v) {
    const names = { website: "শুধু ওয়েবসাইট", app: "শুধু অ্যাপ",
      both: "দুটোই", website_app: "দুটোই", "website+app": "দুটোই" };
    return names[String(v || "").toLowerCase()] || v || "—";
  }
  function payOrderType(v) {
    const names = { new: "নতুন", renew: "রিনিউ", renewal: "রিনিউ",
      "নতুন": "নতুন", "রিনিউ": "রিনিউ" };
    return names[String(v || "").toLowerCase()] || v || "—";
  }
  function payBilling(v) {
    const names = { monthly: "মাসিক", month: "মাসিক",
      yearly: "বার্ষিক", annual: "বার্ষিক", year: "বার্ষিক" };
    return names[String(v || "").toLowerCase()] || v || "—";
  }
  // RPC-র ফিল্ডের নামে সামান্য হেরফের থাকলেও যাতে দেখা যায়
  function payFirst(obj, keys) {
    for (const k of keys) {
      if (obj && obj[k] !== undefined && obj[k] !== null && obj[k] !== "") return obj[k];
    }
    return "";
  }

  // নাম থেকে slug সাজেশন (ইংরেজি অংশ থাকলে সেটা, নইলে ধরন অনুযায়ী)
  function slugSuggest(name, type) {
    const words = { "মাদ্রাসা": "madrasa", "স্কুল": "school", "উচ্চ": "uchcha",
      "বিদ্যালয়": "bidyaloy", "মাধ্যমিক": "madhyamik", "জামিয়া": "jamia",
      "দারুল": "darul", "উলুম": "ulum", "নূর": "nur", "আল": "al",
      "ইসলামিয়া": "islamia", "হাফেজিয়া": "hafezia", "কওমি": "qawmi",
      "একাডেমি": "academy", "ইনস্টিটিউট": "institute", "মডেল": "model" };
    const parts = String(name || "").split(/[\s,।-]+/).filter(Boolean).map((w) => {
      if (/^[a-z0-9]+$/i.test(w)) return w.toLowerCase();
      return words[w] || "";
    }).filter(Boolean);
    return parts.length ? parts.join("-") : (type === "school" ? "school" : "madrasa");
  }

  function superDateTime(d) {
    return d ? new Date(d).toLocaleString("bn-BD",
      { day: "numeric", month: "short", year: "numeric", hour: "numeric", minute: "2-digit" }) : "";
  }

  // step67 super tab-load: ভারী তালিকা শুধু ওই tab খুললেই আসে;
  // সংখ্যা super_counts থেকে। cache শুধু tab বদলের rerender-এ থাকে।
  let superTabCache = {};
  const SUPER_TAB_RPCS = {
    registrations: ["reg"], payment: ["pay","coupons","affiliates"], leads: ["leads"],
    sms: ["smsOut"], accounts: ["supers", "audit"], institutions: [],
  };
  async function pageSuper(keepCache) {
    if (!keepCache) superTabCache = {};
    if (!store.admin || store.admin.role !== "super_admin") { location.hash = "#/super-login"; return; }
    shell(`<div class="pa-panel pa-super"><aside class="pa-sidebar">
        ${paBrandSuper()}
        <nav class="pa-nav" aria-label="সুপার অ্যাডমিন মেনু">
          <span class="soon">${paIcon("institutions","pa-nav-ic")}প্রতিষ্ঠান</span>
          <span class="soon">${paIcon("applications","pa-nav-ic")}রেজিস্ট্রেশন আবেদন</span>
          <span class="soon">${paIcon("payment","pa-nav-ic")}পেমেন্ট</span>
          <span class="soon">${paIcon("leads","pa-nav-ic")}লিড ও ট্রায়াল</span>
          <span class="soon">${paIcon("sms","pa-nav-ic")}SMS</span>
          <span class="soon">${paIcon("records","pa-nav-ic")}অ্যাকাউন্ট ও রেকর্ড</span>
        </nav>${paPowered()}</aside>
        <div class="pa-main">${paTopbar("স", "", "পাঠাঙ্গন সুপার অ্যাডমিন")}
        <div class="pa-body"><div class="spinner">লোড হচ্ছে…</div></div></div></div>`, null, true);
    const tok = store.admin.token;
    const soft = async (fn) => { try { return { ok: true, data: await fn() }; }
      catch (e) { return { ok: false, error: e }; } };
    try {
      // step67: প্রথমে প্রতিষ্ঠান + হালকা সংখ্যা + খোলা tab-এর তথ্য
      let activeSuperTab = "institutions";
      try {
        const saved = localStorage.getItem("pa_super_tab");
        if (SUPER_TAB_RPCS[saved]) activeSuperTab = saved;
      } catch (_) {}
      const fetchers = {
        leads: () => API.rpc("super_list_leads", { p_token: tok, p_limit: 100 }),
        supers: () => API.rpc("super_list_admins", { p_token: tok, p_madrasa: null }),
        audit: () => API.rpc("super_list_audit", { p_token: tok, p_limit: 50 }),
        pay: () => API.rpc("super_payment_list", { p_token: tok }),
        coupons: () => API.rpc("super_coupon_list", { p_token: tok }),
        affiliates: () => API.rpc("super_affiliate_list", { p_token: tok }),
        smsOut: () => API.rpc("sms_outbox_status", { p_token: tok }),
        reg: () => API.rpc("super_registration_list",
          { p_token: tok, p_status: "pending" }),
      };
      const needKeys = (SUPER_TAB_RPCS[activeSuperTab] || [])
        .filter((k) => !(k in superTabCache));
      const [list, countsR, ...fetched] = await Promise.all([
        API.rpc("super_list_madrasas", { p_token: tok }),
        soft(() => API.rpc("super_counts", { p_token: tok })),
        ...needKeys.map((k) => soft(fetchers[k])),
      ]);
      needKeys.forEach((k, i) => { superTabCache[k] = fetched[i]; });
      const counts = (countsR.ok && countsR.data) || {};
      const emptyR = (data) => ({ ok: true, data, notLoaded: true });
      const leadsR = superTabCache.leads || emptyR(
        { leads: [], new_count: counts.leads_new || 0 });
      const supersR = superTabCache.supers || emptyR([]);
      const auditR = superTabCache.audit || emptyR([]);
      const payR = superTabCache.pay || emptyR({ orders: [], sms: [] });
      const smsOutR = superTabCache.smsOut || emptyR({
        queued: counts.sms_queued || 0, sending: counts.sms_sending || 0,
        sent_today: counts.sms_sent_today || 0,
        failed_today: counts.sms_failed_today || 0 });
      const regR = superTabCache.reg || emptyR([]);
      const leads = leadsR.ok ? (leadsR.data.leads || []) : [];
      const newLeads = leadsR.ok ? (leadsR.data.new_count || 0) : 0;
      const superAdmins = supersR.ok ? supersR.data : [];
      const audit = auditR.ok ? auditR.data : [];
      // পেমেন্ট: { orders: [...], sms: [...] } আকারে আসার কথা;
      // নামে হেরফের থাকলেও যাতে তালিকা দেখা যায় সেজন্য বিকল্প নামও ধরা হলো।
      const payData = (payR.ok && payR.data) ? payR.data : {};
      const payOrders = (Array.isArray(payData) ? payData
        : (payData.orders || payData.payments || payData.payment_orders || []))
        .slice().sort((a, b) => {
          const pa = PAY_PRIORITY[a.status] ?? 6;
          const pb = PAY_PRIORITY[b.status] ?? 6;
          if (pa !== pb) return pa - pb;
          return new Date(b.created_at || 0) - new Date(a.created_at || 0);
        });
      const paySms = Array.isArray(payData) ? []
        : (payData.sms || payData.sms_list || payData.sms_messages || payData.messages || []);
      const payPending = payR.notLoaded
        ? (counts.payment_pending || 0)
        : payOrders.filter((o) =>
          o.status === "submitted" || o.status === "amount_mismatch" ||
          o.status === "sender_mismatch").length;
      const sqlNote = ((!leadsR.ok && !leadsR.notLoaded)
        || (!supersR.ok && !supersR.notLoaded)
        || (!auditR.ok && !auditR.notLoaded))
        ? `<div class="alert info">কিছু অংশ এখনো আসছে না — step9.sql ডেটাবেসে চালানো হয়েছে কিনা দেখুন।</div>` : "";

      const moduleChecks = MODULES.map(([k, t]) =>
        `<label class="super-check"><input type="checkbox" data-new-module="${k}"
          ${CORE_MODULES.includes(k) ? "checked" : ""}> ${t}
          ${CORE_MODULES.includes(k) ? `<span class="badge">মূল অংশ</span>` : ""}</label>`).join("");

      const createForm = `
      <section class="card" id="create-card" hidden>
        <h2 class="pa-h-icon">${paIcon("institutions","pa-h-ic")}নতুন প্রতিষ্ঠান তৈরি</h2>
        <div id="create-msg"></div>
        <div class="grid2">
          <div><label>প্রতিষ্ঠানের ধরন</label>
            <select id="new-type">
              <option value="madrasa">মাদ্রাসা</option>
              <option value="school">স্কুল</option>
            </select></div>
          <div><label>প্রতিষ্ঠানের নাম</label>
            <input id="new-name" placeholder="যেমন: দারুল উলুম মাদ্রাসা"></div>
          <div><label>slug (ঠিকানায় থাকবে, বদলানো যাবে)</label>
            <input id="new-slug" placeholder="darul-ulum" dir="ltr"></div>
          <div><label>ওয়েবসাইট টেমপ্লেট</label>
            <select id="new-template"></select></div>
        </div>
        <h3>অ্যাডমিন অ্যাকাউন্ট</h3>
        <div class="grid2">
          <div><label>ব্যবহারকারীর নাম (ইংরেজিতে)</label>
            <input id="new-admin-user" placeholder="admin" dir="ltr"></div>
          <div><label>অ্যাডমিনের নাম</label>
            <input id="new-admin-name" placeholder="নাম বাংলায়"></div>
          <div><label>PIN (কমপক্ষে ৪ সংখ্যা)</label>
            <input id="new-admin-pin" type="password" inputmode="numeric" dir="ltr"></div>
          <div><label>সাবস্ক্রিপশনের মেয়াদ (ঐচ্ছিক)</label>
            <input id="new-sub-until" type="date"></div>
          <div><label class="super-check" style="margin-top:26px">
            <input type="checkbox" id="new-is-trial">
            ৭ দিনের ফ্রি ট্রায়াল দিয়ে শুরু করুন</label></div>
        </div>
        <h3>মডিউল পারমিশন</h3>
        <p class="muted">মূল অংশ ডিফল্ট চালু থাকে। বাকিগুলো টিক দিলে তবেই চালু হবে।</p>
        <div class="super-checks">${moduleChecks}</div>
        <div class="btn-row">
          <button class="btn" id="create-submit">প্রতিষ্ঠান তৈরি করুন</button>
          <button class="btn plain" id="create-cancel">বাতিল</button>
        </div>
      </section>`;


      // ----- রেজিস্ট্রেশন আবেদন (ধাপ৩) -----
      // RPC: super_registration_list/detail/approve/reject (step58)।
      // error হলে সৎ বার্তা — ভুয়া সফল বা ভুয়া তালিকা নয়।
      const regRowsOf = (d) => Array.isArray(d) ? d
        : (d && (d.registrations || d.applications || d.items ||
            d.list || d.rows)) || [];
      const REG_STATUS = { pending: ["অপেক্ষমাণ", "warn"],
        approved: ["অনুমোদিত", ""], rejected: ["বাতিল", "off"],
        code_pending: ["কোড অপেক্ষমাণ", "warn"] };
      const regTypeName = (v) => v === "school" ? "স্কুল"
        : v === "madrasa" ? "মাদ্রাসা" : (v || "—");
      const regTemplateName = (v) => {
        const t = String(v || "").trim();
        if (!t) return "—";
        if (/^[1-5]$/.test(t)) return "টেমপ্লেট " + bnDigits(t);
        const m = t.match(/^(madrasa|school)-([1-5])$/);
        if (m) return (m[1] === "school" ? "স্কুল" : "মাদ্রাসা") +
          " টেমপ্লেট " + bnDigits(m[2]);
        return t;
      };
      const regNameOf = (r) => payFirst(r,
        ["institution_name", "name", "institution"]) || "—";
      // ধাপ৪: activation অবস্থার badge (payment/registration দুই তালিকায়)
      const activationBadge = (o) => {
        if (!o || (o.activation_status === undefined &&
            o.payment_pending === undefined)) return "";
        const pend = o.payment_pending === true ||
          o.activation_status === "payment_pending";
        let h = pend
          ? ` <span class="badge warn">পেমেন্ট বাকি — চালু হয়নি</span>`
          : o.activation_status === "live"
          ? ` <span class="badge">চালু (live)</span>` : "";
        if (o.website_enabled === false)
          h += ` <span class="badge off">ওয়েবসাইট বন্ধ</span>`;
        return h;
      };
      const regRow = (r) => {
        const st = REG_STATUS[r.status] || [r.status || "—", ""];
        const district = payFirst(r, ["district"]);
        const upazila = payFirst(r, ["upazila"]);
        const mobile = payFirst(r, ["mobile", "phone"]);
        const email = payFirst(r, ["email"]);
        const students = payFirst(r, ["student_count", "students"]);
        return `<tr>
          <td><strong>${esc(regNameOf(r))}</strong>${r.slug
            ? `<br><span class="muted" dir="ltr">${esc(r.slug)}</span>` : ""}</td>
          <td>${esc(regTypeName(payFirst(r, ["institution_type", "type"])))}</td>
          <td>${esc([district, upazila].filter(Boolean).join(" / ") || "—")}</td>
          <td>${students === "" ? "—" : bnDigits(students)}</td>
          <td>${esc(payFirst(r, ["head_name", "muhtamim_name",
            "contact_name"]) || "—")}</td>
          <td>${mobile ? `<a href="tel:${esc(mobile)}">${esc(mobile)}</a>` : "—"}</td>
          <td dir="ltr">${esc(email || "—")}</td>
          <td>${esc(regTemplateName(payFirst(r,
            ["template_choice", "template", "site_template"])))}</td>
          <td>${esc(superDateTime(r.submitted_at || r.created_at))}</td>
          <td><span class="badge ${st[1]}">${esc(st[0])}</span>${activationBadge(r)}${r.status === "rejected" && r.reject_reason
            ? `<br><span class="muted">কারণ: ${esc(r.reject_reason)}</span>` : ""}</td>
          <td><span class="reg-actions">
            <button class="btn plain small" data-reg-detail="${esc(r.id)}">বিস্তারিত</button>
            ${r.status === "pending" ? `
            <button class="btn small" data-reg-approve="${esc(r.id)}"
              data-reg-name="${esc(regNameOf(r))}">অনুমোদন করুন</button>
            <button class="btn plain small" data-reg-reject="${esc(r.id)}"
              data-reg-name="${esc(regNameOf(r))}">বাতিল করুন</button>` : ""}
          </span></td>
        </tr>`;
      };
      const regListHtml = (rows, filter) => rows.length
        ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>প্রতিষ্ঠান</th><th>ধরন</th><th>জেলা / উপজেলা</th>
            <th>ছাত্রসংখ্যা</th><th>মোহতামিম</th><th>মোবাইল</th><th>Email</th>
            <th>Template</th><th>তারিখ</th><th>অবস্থা</th><th>কাজ</th></tr></thead>
            <tbody>${rows.map(regRow).join("")}</tbody></table></div>`
        : `<p class="muted">${filter === "pending"
            ? "অপেক্ষমাণ কোনো রেজিস্ট্রেশন আবেদন নেই।"
            : "এই অবস্থায় কোনো রেজিস্ট্রেশন আবেদন নেই।"}</p>`;
      const regInitialRows = regR.ok ? regRowsOf(regR.data) : [];
      let regPendingCount = regR.notLoaded
        ? (counts.registrations_pending || 0) : 0;
      if (regR.ok && !regR.notLoaded) {
        const pc = regR.data && (regR.data.pending_count ?? regR.data.pending);
        regPendingCount = (pc !== null && pc !== undefined &&
          Number.isFinite(Number(pc))) ? Number(pc)
          : regInitialRows.filter((r) => r.status === "pending").length;
      }
      let regFilter = "pending";
      const registrationsSection = `
      <section class="card" id="registrations-card">
        <h2 class="pa-h-icon">${paIcon("applications","pa-h-ic")}রেজিস্ট্রেশন আবেদন <span id="reg-head-badge">${regPendingCount ? `<span class="badge warn">অপেক্ষমাণ ${bnDigits(regPendingCount)}টি</span>` : ""}</span></h2>
        <p class="muted">নতুন প্রতিষ্ঠানের আবেদন যাচাই করে অনুমোদন বা
          কারণসহ বাতিল করুন। বাতিল হলে একই মোবাইল ও Email দিয়ে
          আবার আবেদন করা যাবে।</p>
        <div class="seg sub-seg reg-seg" role="group" aria-label="আবেদনের অবস্থা">
          <button type="button" data-reg-filter="pending" class="on">অপেক্ষমাণ</button>
          <button type="button" data-reg-filter="approved">অনুমোদিত</button>
          <button type="button" data-reg-filter="rejected">বাতিল</button>
          <button type="button" data-reg-filter="all">সব</button>
        </div>
        <div id="reg-msg"></div>
        <div id="reg-detail"></div>
        <div id="reg-list-wrap">${regR.ok
          ? regListHtml(regInitialRows, "pending")
          : alertBox("error", "রেজিস্ট্রেশন আবেদনের তালিকা এখন আসছে না — " +
              ((regR.error && regR.error.message) || "আবার চেষ্টা করুন।")) +
            `<div class="btn-row"><button class="btn plain" data-reg-retry>আবার চেষ্টা করুন</button></div>`}</div>
      </section>`;

      const leadsSection = `
      <section class="card" id="leads-card">
        <h2 class="pa-h-icon">${paIcon("leads","pa-h-ic")}লিড ${newLeads ? `<span class="badge warn">নতুন ${bnDigits(newLeads)}টি</span>` : ""}</h2>
        ${!leadsR.ok ? `<p class="muted">লিডের তালিকা এখন আসছে না।</p>`
          : leads.length ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>নাম</th><th>প্রতিষ্ঠান</th><th>ফোন</th><th>ধরন</th>
            <th>টেমপ্লেট</th><th>সময়</th><th></th></tr></thead>
            <tbody>${leads.map((l) => `<tr>
              <td>${esc(l.name)}${l.seen ? "" : ` <span class="badge warn">নতুন</span>`}</td>
              <td>${esc(l.institution)}</td>
              <td><a href="tel:${esc(l.phone)}">${esc(l.phone)}</a></td>
              <td>${esc(l.type)}</td><td>${esc(l.template)}</td>
              <td>${esc(superDateTime(l.created_at))}</td>
              <td><button class="btn plain small" data-lead-seen="${l.id}"
                data-seen="${l.seen ? "1" : ""}">${l.seen ? "নতুন হিসেবে রাখুন" : "দেখা হয়েছে"}</button></td>
            </tr>`).join("")}</tbody></table></div>`
          : `<p class="muted">এখনো কোনো লিড আসেনি।</p>`}
      </section>`;

      const payOrderRow = (o) => {
        const st = PAY_STATUS[o.status] || [o.status || "—", ""];
        const pending = o.status === "submitted" ||
          o.status === "amount_mismatch" || o.status === "sender_mismatch";
        const final = o.status === "approved" || o.status === "rejected";
        const inst = payFirst(o, ["institution_name", "institution", "madrasa_name", "name"]);
        const contact = payFirst(o, ["contact_name", "contact"]);
        const phone = payFirst(o, ["phone", "contact_phone", "mobile"]);
        const trx = payFirst(o, ["trx_id", "trxid", "transaction_id"]);
        const senderNo = payFirst(o, ["sender_number", "sender"]);
        const pubCode = payFirst(o, ["public_code", "institution_code"]);
        const product = payProduct(payFirst(o, ["product", "product_type"]));
        const orderType = payOrderType(payFirst(o, ["order_type", "type", "kind"]));
        const info = [(o.is_test || o.matched_sms_is_test) && "টেস্ট অর্ডার",
          o.order_code, inst, pubCode && ("আইডি: " + pubCode),
          product !== "—" && product, orderType !== "—" && orderType,
          taka(o.amount), senderNo && ("পাঠানো নম্বর: " + senderNo),
          trx && ("TrxID: " + trx)]
          .filter(Boolean).join(" · ");
        return `<tr${pending ? ` class="pay-pending"` : ""}>
          <td>${esc(o.order_code || "—")}</td>
          <td><strong>${esc(inst || "—")}</strong>
            ${contact ? `<br><span class="muted">${esc(contact)}</span>` : ""}</td>
          <td dir="ltr">${esc(pubCode || "—")}</td>
          <td>${phone ? `<a href="tel:${esc(phone)}">${esc(phone)}</a>` : "—"}</td>
          <td>${esc(product)}</td>
          <td>${esc(orderType)}</td>
          <td>${esc(payPackage(payFirst(o, ["package", "package_name", "plan"])))}</td>
          <td>${esc(payBilling(payFirst(o, ["billing", "billing_cycle", "cycle", "period"])))}</td>
          <td>${taka(o.amount)}</td>
          <td dir="ltr">${esc(trx || "—")}${senderNo
            ? `<br><span class="muted">${esc(senderNo)}</span>` : ""}</td>
          <td><span class="badge ${st[1]}">${esc(st[0])}</span>${activationBadge(o)}
            ${(o.is_test || o.matched_sms_is_test)
              ? ` <span class="badge warn">টেস্ট</span>` : ""}
            ${o.note ? `<br><span class="muted">${esc(o.note)}</span>` : ""}</td>
          <td>${esc(superDateTime(o.created_at))}</td>
          <td><span class="pay-actions">
            <input data-pay-note="${o.id}" placeholder="নোট (SMS না মিললে কারণ লিখুন)" aria-label="নোট"
              ${final ? "disabled" : ""}>
            <button class="btn small" data-pay-decide="approve" data-pay-order="${o.id}"
              data-pay-info="${esc(info)}" ${final ? "disabled" : ""}>অনুমোদন</button>
            <button class="btn plain small" data-pay-decide="reject" data-pay-order="${o.id}"
              data-pay-info="${esc(info)}" ${final ? "disabled" : ""}>বাতিল</button>
          </span></td>
        </tr>`;
      };

      const paySmsRow = (s) => {
        const sender = payFirst(s, ["sender", "from", "address", "sender_id"]);
        const trx = payFirst(s, ["parsed_trx_id", "trx_id", "trxid", "transaction_id"]);
        const smsAmount = payFirst(s, ["parsed_amount", "amount"]);
        const official = s.is_official ?? s.official ?? s.verified_sender;
        const matched = s.matched ?? s.is_matched ??
          ((s.order_id || s.matched_order_id) ? true : undefined);
        const body = payFirst(s, ["body", "text", "message", "raw_body"]);
        return `<tr>
          <td>${esc(sender || "—")}${s.is_test
              ? ` <span class="badge warn">টেস্ট</span>` : ""}
            ${body ? `<br><span class="muted pay-sms-body">${esc(body)}</span>` : ""}</td>
          <td>${smsAmount === "" ? "—" : taka(smsAmount)}</td>
          <td dir="ltr">${esc(trx || "—")}</td>
          <td>${official === undefined || official === null ? "—"
            : official ? `<span class="badge">অফিসিয়াল</span>`
            : `<span class="badge warn">অফিসিয়াল নয়</span>`}</td>
          <td>${matched === undefined ? "—"
            : matched ? `<span class="badge">অর্ডারে মিলেছে</span>`
            : `<span class="badge warn">মেলেনি</span>`}</td>
          <td>${esc(superDateTime(s.received_at || s.created_at || s.sms_at))}</td>
        </tr>`;
      };

      const paymentSection = `
      <section class="card" id="payment-card">
        <h2 class="pa-h-icon">${paIcon("payment","pa-h-ic")}পেমেন্ট ${payPending ? `<span class="badge warn">অপেক্ষমাণ ${bnDigits(payPending)}টি</span>` : ""}</h2>
        <div id="payment-msg"></div>
        <p class="muted">অপেক্ষমাণ অর্ডার সবার আগে দেখানো হচ্ছে। অনুমোদনের পর
          প্রতিষ্ঠান অ্যাকাউন্ট তৈরি করা বা সাবস্ক্রিপশনের মেয়াদ বাড়ানো এই পেজের
          প্রতিষ্ঠান অংশ থেকে হাতে করতে হবে — অটো অ্যাকাউন্ট তৈরি হয় না।</p>
        ${!payR.ok ? `<p class="muted">পেমেন্টের তালিকা এখন আসছে না — পেমেন্টের SQL ডেটাবেসে চালানো হয়েছে কিনা দেখুন।</p>`
          : payOrders.length ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>অর্ডার কোড</th><th>প্রতিষ্ঠান</th><th>প্রতিষ্ঠান আইডি</th>
            <th>ফোন</th><th>পণ্য</th><th>নতুন/রিনিউ</th><th>প্যাকেজ</th>
            <th>মাসিক/বার্ষিক</th><th>পরিমাণ</th><th>TrxID</th><th>অবস্থা</th>
            <th>সময়</th><th>সিদ্ধান্ত</th></tr></thead>
            <tbody>${payOrders.map(payOrderRow).join("")}</tbody></table></div>`
          : `<p class="muted">এখনো কোনো পেমেন্ট অর্ডার আসেনি।</p>`}
        <h3>আসা SMS</h3>
        <p class="muted">মেলেনি এমন SMS-ও এখানে দেখা যাবে, যাতে TrxID দেখে হাতে মেলানো যায়।</p>
        ${!payR.ok ? `<p class="muted">SMS-এর তালিকা এখন আসছে না।</p>`
          : paySms.length ? `<div class="table-scroll"><table class="list">
            <thead><tr><th>সেন্ডার</th><th>পরিমাণ</th><th>TrxID</th>
            <th>অফিসিয়াল কিনা</th><th>মিলেছে কিনা</th><th>সময়</th></tr></thead>
            <tbody>${paySms.map(paySmsRow).join("")}</tbody></table></div>`
          : `<p class="muted">এখনো কোনো SMS আসেনি।</p>`}
        <h3>SMS ডিভাইস সিক্রেট</h3>
        <p class="muted">যে ফোনে পেমেন্টের SMS আসে, সেই ফোনের অ্যাপে বসানোর জন্য
          ডিভাইস সিক্রেট তৈরি করুন। সিক্রেট একবারই দেখানো হবে।</p>
        <div class="grid2">
          <div><label>ডিভাইসের নাম</label>
            <input id="pay-device-name" placeholder="যেমন: অফিসের ফোন"></div>
        </div>
        <div class="btn-row">
          <button class="btn" id="pay-device-create">ডিভাইস সিক্রেট তৈরি করুন</button>
        </div>
        <div id="pay-device-secret"></div>
      </section>`;

      const adminRow = (au) => `
        <div class="super-admin-row">
          <span><strong>${esc(au.display_name || au.username)}</strong>
            <span class="muted">(${esc(au.username)}) · ${esc(ROLE_NAMES[au.role] || au.role)}</span>
            ${au.is_active ? `<span class="badge">চালু</span>` : `<span class="badge off">বন্ধ</span>`}
            ${au.two_factor_enabled ? `<span class="badge">ইমেইল কোড চালু</span>` : ""}</span>
          <span class="super-admin-actions">
            <input type="password" inputmode="numeric" placeholder="নতুন PIN"
              data-pin-for="${au.id}" dir="ltr" aria-label="নতুন PIN">
            <button class="btn plain small" data-reset-pin="${au.id}">PIN রিসেট</button>
            <button class="btn plain small" data-admin-active="${au.id}"
              data-on="${au.is_active}">${au.is_active ? "বন্ধ করুন" : "চালু করুন"}</button>
            ${au.two_factor_enabled ? `<button class="btn plain small"
              data-2fa-off="${au.id}">ইমেইল কোড বন্ধ</button>` : ""}
          </span>
        </div>`;

      const supersSection = `
      <section class="card" id="supers-card">
        <h2 class="pa-h-icon">${paIcon("user","pa-h-ic")}সুপার অ্যাডমিন অ্যাকাউন্ট</h2>
        <div id="supers-msg"></div>
        ${supersR.ok ? (superAdmins.length ? superAdmins.map(adminRow).join("")
          : `<p class="muted">কোনো সুপার অ্যাডমিন অ্যাকাউন্ট পাওয়া যায়নি।</p>`)
          : `<p class="muted">তালিকা এখন আসছে না।</p>`}
        <h3>আমার লগইনে ইমেইল কোড (2FA)</h3>
        <div id="s2-panel"><p class="muted">লোড হচ্ছে…</p></div>
        <h3>নতুন সুপার অ্যাডমিন বানান</h3>
        <div class="grid2">
          <div><label>ব্যবহারকারীর নাম (ইংরেজিতে)</label>
            <input id="super-user" dir="ltr"></div>
          <div><label>নাম</label><input id="super-name"></div>
          <div><label>PIN (কমপক্ষে ৪ সংখ্যা)</label>
            <input id="super-pin" type="password" inputmode="numeric" dir="ltr"></div>
        </div>
        <div class="btn-row"><button class="btn" id="super-create">সুপার অ্যাডমিন তৈরি করুন</button></div>
      </section>`;

      const auditSection = `
      <section class="card" id="audit-card">
        <h2 class="pa-h-icon">${paIcon("records","pa-h-ic")}কাজের রেকর্ড</h2>
        ${auditR.ok ? (audit.length ? `<div class="table-scroll"><table class="list">
          <thead><tr><th>সময়</th><th>কে</th><th>কাজ</th><th>বিবরণ</th></tr></thead>
          <tbody>${audit.map((x) => `<tr>
            <td>${esc(superDateTime(x.created_at))}</td>
            <td>${esc(x.admin_username)}</td>
            <td>${esc(AUDIT_NAMES[x.action] || x.action)}</td>
            <td class="muted">${esc([x.details && x.details.name, x.details && x.details.slug,
              x.details && x.details.username, x.details && x.details.module,
              x.details && x.details.site_template].filter(Boolean).join(" · "))}</td>
          </tr>`).join("")}</tbody></table></div>`
          : `<p class="muted">এখনো কোনো রেকর্ড নেই।</p>`)
          : `<p class="muted">রেকর্ড এখন আসছে না।</p>`}
      </section>`;

      const trialDaysLeft = (m) => {
        if (!m.is_trial || !m.subscription_until) return null;
        const today = new Date(new Date().toLocaleString("en-US", { timeZone: "Asia/Dhaka" }));
        today.setHours(0, 0, 0, 0);
        const until = new Date(m.subscription_until + "T00:00:00");
        return Math.round((until - today) / 86400000);
      };
      const trialCallList = list.filter((m) => {
        const d = trialDaysLeft(m);
        return d !== null && d <= 2 && !m.do_not_call;
      });
      const trialSection = trialCallList.length ? `<section class="card">
        <h2 class="pa-h-icon">${paIcon("trial","pa-h-ic")}ট্রায়াল ফলো-আপ — আজ ফোন করুন</h2>
        <p class="muted">৫ দিন শেষ, ৬ষ্ঠ দিনে পৌঁছেছে বা ট্রায়াল শেষ। ফোন করে কেমন ব্যবহার করলেন জেনে বার্ষিক প্যাকেজের ছাড় বুঝিয়ে রাজি করান।</p>
        ${trialCallList.map((m) => {
          const d = trialDaysLeft(m);
          return `<p><strong>${esc(m.name)}</strong> <span class="badge off">${d < 0 ? "ট্রায়াল শেষ" : "আজ ফোন করুন · আর " + bnDigits(d) + " দিন বাকি"}</span>
            <button class="btn plain small" data-do-not-call="${m.id}">সার্ভিস নেবেন না — আর ফোন করবেন না</button></p>`;
        }).join("")}
      </section>` : "";
      const institutionCard = (m) => {
        const type = m.institution_type === "school" ? "school" : "madrasa";
        const subExpired = m.subscription_effective === "expired";
        const tLeft = trialDaysLeft(m);
        return `<section class="card inst-card">
          <div class="inst-head">
            <div class="inst-title">
              ${paIcon("institutions","pa-h-ic")}
              <span class="name-font inst-name">${esc(m.name)}</span>
              <span class="muted">(${esc(m.slug)})</span>
              <div class="inst-meta">${type === "school" ? "স্কুল" : "মাদ্রাসা"}
                · শিক্ষার্থী: ${bnDigits(m.students ?? 0)}
                · আইডি: <strong dir="ltr">${esc(m.public_code || "—")}</strong>
                · মেয়াদ: ${m.subscription_until ? esc(bnDate(m.subscription_until)) : "—"}</div>
              <div class="inst-badges">
              ${m.is_active ? `<span class="badge">সাইট চালু</span>` : `<span class="badge off">সাইট বন্ধ</span>`}
              ${m.is_trial ? `<span class="badge warn">ফ্রি ট্রায়াল${tLeft !== null ? (tLeft < 0 ? " · মেয়াদ শেষ" : " · আর " + bnDigits(tLeft) + " দিন বাকি") : ""}</span>${tLeft !== null && tLeft <= 2 && !m.do_not_call ? ` <span class="badge off">আজ ফোন করুন</span>` : ""}` : ""}${m.do_not_call ? ` <span class="badge off">আর ফোন করবেন না</span>` : ""}
              ${subExpired ? `<span class="badge off">সাবস্ক্রিপশনের মেয়াদ শেষ</span>`
                : `<span class="badge">সাবস্ক্রিপশন চালু</span>`}
              </div>
            </div>
            <span class="inst-actions">
              <button class="btn plain small" data-start-trial="${m.id}">৭ দিনের ফ্রি ট্রায়াল চালু করুন</button>
              ${m.do_not_call
                ? `<button class="btn plain small" data-allow-call="${m.id}">আবার ফোনের তালিকায় আনুন</button>`
                : `<button class="btn plain small" data-do-not-call="${m.id}">আর ফোন করবেন না</button>`}
              <button class="btn plain small" data-toggle="${m.id}" data-on="${m.is_active}">${m.is_active ? "সাইট বন্ধ করুন" : "সাইট চালু করুন"}</button>
            </span>
          </div>
          <details class="inst-details">
            <summary>সেটিং ও অ্যাকাউন্ট</summary>
          <div class="grid2">
            <div><label>প্রতিষ্ঠানের নাম</label>
              <span class="super-inline"><input data-inst-name="${m.id}" value="${esc(m.name)}">
              <button class="btn plain small" data-save-name="${m.id}">সেভ</button></span></div>
            <div><label>ওয়েবসাইট টেমপ্লেট</label>
              <select data-template="${m.id}" aria-label="ওয়েবসাইট টেমপ্লেট">
                ${templatesFor(type).map((t) => `<option value="${t.id}"
                  ${(m.site_template || templatesFor(type)[0].id) === t.id ? "selected" : ""}>${t.name}</option>`).join("")}
              </select></div>
            <div><label>সাবস্ক্রিপশনের মেয়াদ</label>
              <input type="date" data-sub-until="${m.id}" value="${esc(m.subscription_until || "")}"></div>
            <div><label>সাবস্ক্রিপশনের অবস্থা</label>
              <span class="super-inline">
                <select data-sub-status="${m.id}">
                  <option value="active" ${m.subscription_status !== "expired" ? "selected" : ""}>চালু</option>
                  <option value="expired" ${m.subscription_status === "expired" ? "selected" : ""}>মেয়াদ শেষ</option>
                </select>
                <button class="btn plain small" data-save-sub="${m.id}">সেভ</button></span></div>
          </div>
          <h3>মডিউল চালু/বন্ধ</h3>
          <div class="inst-modules">
          ${MODULES.map(([k, t]) => `<div class="switch-row"><span>${t}</span>
            <input type="checkbox" data-module="${k}" data-madrasa="${m.id}" ${m.modules[k] !== false ? "checked" : ""}></div>`).join("")}
          </div>
          <div class="btn-row">
            <button class="btn plain small" data-admins="${m.id}">অ্যাডমিন অ্যাকাউন্ট</button>
          </div>
          <div data-admins-box="${m.id}" hidden>
            <h3>অ্যাডমিন অ্যাকাউন্ট</h3>
            <div data-admins-list="${m.id}"><p class="muted">লোড হচ্ছে…</p></div>
            <h3>নতুন অ্যাডমিন বানান</h3>
            <div class="grid2">
              <div><label>ব্যবহারকারীর নাম (ইংরেজিতে)</label>
                <input data-new-admin-user="${m.id}" dir="ltr"></div>
              <div><label>নাম</label><input data-new-admin-name="${m.id}"></div>
              <div><label>ভূমিকা</label>
                <select data-new-admin-role="${m.id}">
                  <option value="muhtamim">প্রতিষ্ঠান অ্যাডমিন</option>
                  <option value="accountant">হিসাবরক্ষক</option>
                  <option value="teacher">শিক্ষক</option>
                </select></div>
              <div><label>PIN (কমপক্ষে ৪ সংখ্যা)</label>
                <input type="password" inputmode="numeric" data-new-admin-pin="${m.id}" dir="ltr"></div>
            </div>
            <div class="btn-row">
              <button class="btn small" data-create-admin="${m.id}">অ্যাকাউন্ট তৈরি করুন</button>
            </div>
          </div>
          </details>
        </section>`;
      };

      // ----- সারাংশ (বিদ্যমান ডেটা থেকেই হিসাব, নতুন RPC নয়) -----
      const dhakaDay = (d) => new Date(d).toLocaleDateString("en-CA",
        { timeZone: "Asia/Dhaka" });
      const todayDhaka = dhakaDay(new Date());
      const payToday = payOrders.filter((o) =>
        o.created_at && dhakaDay(o.created_at) === todayDhaka);
      const payTodaySum = payR.notLoaded
        ? Number(counts.payment_today_sum || 0)
        : payToday
          .filter((o) => o.status !== "rejected")
          .reduce((sum, o) => sum + Number(o.amount || 0), 0);
      const payTodayCount = payR.notLoaded
        ? (counts.payment_today_count || 0) : payToday.length;
      const trialRunning = list.filter((m) => {
        if (!m.is_trial) return false;
        const d = trialDaysLeft(m);
        return d === null || d >= 0;
      }).length;
      const smsQueued = smsOutR.ok ? (smsOutR.data.queued || 0) : 0;
      const summaryCards = [
        ["institutions", "institutions", "মোট প্রতিষ্ঠান", bnDigits(list.length),
          "চালু " + bnDigits(list.filter((m) => m.is_active).length) + "টি · বন্ধ " +
            bnDigits(list.filter((m) => !m.is_active).length) + "টি"],
        ["leads", "trial", "চলমান ট্রায়াল", bnDigits(trialRunning),
          trialCallList.length
            ? "আজ ফোন করুন " + bnDigits(trialCallList.length) + "টিতে"
            : "আজ ফোন করার কেউ নেই"],
        ["leads", "leads", "নতুন লিড", leadsR.ok ? bnDigits(newLeads) : "—",
          leadsR.ok ? "মোট লিড " + bnDigits(leadsR.notLoaded
            ? (counts.leads_total || 0) : leads.length) + "টি" : "তালিকা আসছে না"],
        ["sms", "sms", "অপেক্ষমাণ SMS", smsOutR.ok ? bnDigits(smsQueued) : "—",
          smsOutR.ok
            ? "আজ পাঠানো " + bnDigits(smsOutR.data.sent_today || 0) + "টি"
            : "অবস্থা আসছে না"],
        ["payment", "payment", "আজকের পেমেন্ট", payR.ok ? taka(payTodaySum) : "—",
          payR.ok
            ? bnDigits(payTodayCount) + "টি অর্ডার · অপেক্ষমাণ " +
              bnDigits(payPending) + "টি"
            : "তালিকা আসছে না"],
      ];
      const summarySection = `<div class="super-summary">${summaryCards.map(
        ([tab, icon, label, value, sub]) => `<button type="button" class="super-stat pa-super-stat"
          data-super-goto="${tab}" aria-label="${label}: ${value}। ${sub}">
          <span class="pa-stat-top">${paIcon(icon,"pa-stat-ic")}<strong>${value}</strong></span>
          <span class="super-stat-label">${label}</span>
          <span class="super-stat-sub">${sub}</span>
        </button>`).join("")}</div>`;

      const smsSection = smsOutR.ok ? `<section class="card"><h2 class="pa-h-icon">${paIcon("sms","pa-h-ic")}SMS আউটবক্স</h2>
          <div class="super-summary super-summary-4">
            <div class="super-stat pa-super-stat"><span class="pa-stat-top">${paIcon("sms","pa-stat-ic")}<strong>${bnDigits(smsOutR.data.queued || 0)}</strong></span><span class="super-stat-label">অপেক্ষমাণ</span></div>
            <div class="super-stat pa-super-stat"><span class="pa-stat-top">${paIcon("assistant","pa-stat-ic")}<strong>${bnDigits(smsOutR.data.sending || 0)}</strong></span><span class="super-stat-label">পাঠানো হচ্ছে</span></div>
            <div class="super-stat pa-super-stat"><span class="pa-stat-top">${paIcon("present","pa-stat-ic")}<strong>${bnDigits(smsOutR.data.sent_today || 0)}</strong></span><span class="super-stat-label">আজ পাঠানো হয়েছে</span></div>
            <div class="super-stat pa-super-stat"><span class="pa-stat-top">${paIcon("absent","pa-stat-ic")}<strong>${bnDigits(smsOutR.data.failed_today || 0)}</strong></span><span class="super-stat-label">আজ ব্যর্থ</span></div>
          </div>
          <p class="muted">নিজের সিমের ফোন অ্যাপ থেকে SMS যায়; অপেক্ষমাণ বাড়তে থাকলে
          ফোনটা চালু ও অনলাইন আছে কিনা দেখুন।</p></section>`
        : `<section class="card"><h2 class="pa-h-icon">${paIcon("sms","pa-h-ic")}SMS আউটবক্স</h2>
          <p class="muted">SMS আউটবক্সের অবস্থা এখন আসছে না — SMS-এর SQL
          ডেটাবেসে চালানো হয়েছে কিনা দেখুন।</p></section>`;

      // ----- ট্যাব (শেষ খোলা ট্যাব মনে থাকে) -----
      const couponsR = superTabCache.coupons || emptyR([]);
      const couponList = couponsR.ok && Array.isArray(couponsR.data) ? couponsR.data : [];
      const couponSection = `<section class="card"><h2>Coupon</h2><div id="coupon-msg"></div>
        <div class="grid2"><div><label>Coupon code</label><input id="coupon-code" placeholder="PATHANGON20" style="text-transform:uppercase"></div>
        <div><label>Package</label><select id="coupon-package"><option value="">সব package</option><option value="small">Basic</option><option value="medium">Standard</option><option value="large">Pro</option></select></div>
        <div><label>মেয়াদ শেষ</label><input id="coupon-expiry" type="date"></div>
        <div><label>ছাড় (%)</label><input id="coupon-percent" type="number" value="10" min="1" max="90"></div><div><label>কতবার ব্যবহার (খালি = unlimited)</label><input id="coupon-uses" type="number" min="1" placeholder="unlimited"></div></div>
        <div class="btn-row"><button class="btn" id="coupon-create">Coupon তৈরি করুন</button></div>
        ${couponList.length ? `<div class="table-scroll"><table class="list"><tr><th>Code</th><th>Package</th><th>মেয়াদ</th><th>ছাড়</th><th>ব্যবহার</th><th>অবস্থা</th><th></th></tr>${couponList.map(c=>`<tr><td dir="ltr">${esc(c.code)}</td><td>${esc(c.package||"সব")}</td><td>${esc(String(c.expires_at||"").slice(0,10))}</td><td>${bnDigits(c.discount_percent??10)}%</td><td>${bnDigits(c.used_count)}/${c.max_uses==null?"সীমাহীন":bnDigits(c.max_uses)}</td><td>${c.active?"চালু":"বন্ধ"}</td><td><button class="btn plain small" data-coupon-toggle="${c.id}" data-active="${c.active?0:1}">${c.active?"বন্ধ করুন":"চালু করুন"}</button></td></tr>`).join("")}</table></div>` : `<p class="muted">এখনো coupon নেই।</p>`}
      </section>`;

      const affR = superTabCache.affiliates || emptyR({affiliates:[],commissions:[],payouts:[]});
      const aff = (affR.ok && affR.data) || {affiliates:[],commissions:[],payouts:[]};
      const affSection = `<section class="card"><h2>Affiliate (১০% কমিশন)</h2><div id="aff-msg"></div>
        ${!affR.ok ? `<p class="muted">Affiliate তথ্য আসছে না — step90 SQL চালানো হয়েছে কিনা দেখুন।</p>` : ""}
        ${(aff.affiliates||[]).length ? `<div class="table-scroll"><table class="list"><tr><th>নাম</th><th>মোবাইল</th><th>Code</th><th>প্রতিষ্ঠান</th><th>পাওনা</th><th>পাঠানো</th><th>bKash</th></tr>${aff.affiliates.map(x=>`<tr><td>${esc(x.name)}</td><td>${esc(x.mobile)}</td><td dir="ltr">${esc(x.ref_code)}</td><td>${bnDigits(x.institutions)}</td><td>৳${bnDigits(x.pending)}</td><td>৳${bnDigits(x.paid)}</td><td>${esc(x.bkash_number||"")}</td></tr>`).join("")}</table></div>` : `<p class="muted">এখনো affiliate নেই। Panel: pathangon.com/affiliate</p>`}
        <h3>উত্তোলনের আবেদন</h3>
        ${(aff.payouts||[]).length ? `<div class="table-scroll"><table class="list"><tr><th>নাম</th><th>পরিমাণ</th><th>bKash</th><th>অবস্থা</th><th></th></tr>${aff.payouts.map(x=>`<tr><td>${esc(x.affiliate)}</td><td>৳${bnDigits(x.amount)}</td><td>${esc(x.bkash_number)}</td><td>${esc(x.status)}</td><td>${x.status==="requested"||x.status==="approved" ? `<button class="btn small" data-aff-pay="${x.id}">bKash পাঠানো হয়েছে</button> <button class="btn plain small" data-aff-reject="${x.id}">বাতিল</button>`:""}</td></tr>`).join("")}</table></div>` : `<p class="muted">উত্তোলনের আবেদন নেই।</p>`}
        <h3>সাম্প্রতিক কমিশন</h3>
        ${(aff.commissions||[]).length ? `<div class="table-scroll"><table class="list"><tr><th>Affiliate</th><th>প্রতিষ্ঠান</th><th>পেমেন্ট</th><th>কমিশন</th><th>অবস্থা</th></tr>${aff.commissions.map(x=>`<tr><td>${esc(x.affiliate)}</td><td>${esc(x.institution_name)}</td><td>৳${bnDigits(x.payment_amount)}</td><td>৳${bnDigits(x.amount)}</td><td>${esc(x.status)}</td></tr>`).join("")}</table></div>` : `<p class="muted">কমিশন জমা হয়নি।</p>`}
      </section>`;
      const SUPER_TABS = [
        ["institutions", "institutions", "প্রতিষ্ঠান", 0],
        ["registrations", "applications", "রেজিস্ট্রেশন আবেদন", regPendingCount],
        ["payment", "payment", "পেমেন্ট", payPending],
        ["leads", "leads", "লিড ও ট্রায়াল", newLeads + trialCallList.length],
        ["sms", "sms", "SMS", smsQueued],
        ["accounts", "records", "অ্যাকাউন্ট ও রেকর্ড", 0],
      ];
      let superTab = "institutions";
      try {
        const savedTab = localStorage.getItem("pa_super_tab");
        if (SUPER_TABS.some(([k]) => k === savedTab)) superTab = savedTab;
      } catch (_) { /* localStorage না থাকলে প্রথম ট্যাব */ }
      const superNav = SUPER_TABS.map(([k, icon, label, count]) =>
        `<button type="button" role="tab" class="${k === superTab ? "active" : ""}"
          data-super-tab="${k}" aria-selected="${k === superTab}">
          ${paIcon(icon,"pa-nav-ic")}${label}${count
            ? ` <span class="badge warn pa-nav-badge">${bnDigits(count)}</span>` : ""}</button>`).join("");
      const panel = (k, html) => `<div role="tabpanel" data-super-panel="${k}"${
        k === superTab ? "" : " hidden"}>${html}</div>`;

      shell(`<div class="pa-panel pa-super super-dash">
        <aside class="pa-sidebar">
          ${paBrandSuper()}
          <nav class="pa-nav" role="tablist" aria-label="সুপার অ্যাডমিন মেনু">
            ${superNav}
            <button type="button" id="super-logout">${paIcon("logout","pa-nav-ic")}লগআউট</button>
          </nav>
          <div class="pa-side-card">
            <strong class="name-font">${esc(store.admin.display_name || "সুপার অ্যাডমিন")}</strong>
            <span>সুপার অ্যাডমিন · পাঠাঙ্গন</span>
          </div>
          ${paPowered()}
        </aside>
        <div class="pa-main">
          ${paTopbar("স", `<button type="button" class="pa-action" id="add-institution">+ নতুন প্রতিষ্ঠান</button>`, "পাঠাঙ্গন সুপার অ্যাডমিন")}
          <div class="pa-body">
            <h2 class="pa-page-title">সব প্রতিষ্ঠানের আজকের চিত্র</h2>
            <p class="pa-page-sub">সব প্রতিষ্ঠান, পেমেন্ট, লিড, SMS ও অ্যাকাউন্ট এক জায়গায়।</p>
            ${sqlNote}<div id="super-msg"></div>
            ${summarySection}
            ${panel("institutions", createForm + (list.length
              ? list.map(institutionCard).join("")
              : `<section class="card"><p class="muted">এখনো কোনো প্রতিষ্ঠান নেই।
                  উপরের "+ নতুন প্রতিষ্ঠান" বোতামে প্রথম প্রতিষ্ঠান তৈরি করুন।</p></section>`))}
            ${panel("registrations", registrationsSection)}
            ${panel("payment", affSection + couponSection + paymentSection)}
            ${panel("leads", leadsSection + (trialSection ||
              `<section class="card"><h2 class="pa-h-icon">${paIcon("trial","pa-h-ic")}ট্রায়াল ফলো-আপ</h2>
                <p class="muted">আজ ফোন করার মতো ট্রায়াল প্রতিষ্ঠান নেই।</p></section>`))}
            ${panel("sms", smsSection)}
            ${panel("accounts", supersSection + auditSection)}
          </div>
        </div>
        </div>`, null, true);
      window.scrollTo(0, 0);
      bindPanelSearch([
        ...SUPER_TABS.map(([k, icon, label]) => ({ k, t: label, superTab: k })),
        { k: "add-institution", t: "নতুন প্রতিষ্ঠান", superAdd: true },
        { k: "logout", t: "লগআউট", href: "#/super" },
      ]);

      // ট্যাব বদল: পেজ আবার লোড না করে শুধু অংশ দেখানো/লুকানো
      const showSuperTab = async (k) => {
        if (!SUPER_TABS.some(([key]) => key === k)) k = "institutions";
        superTab = k;
        try { localStorage.setItem("pa_super_tab", k); } catch (_) { /* মনে না থাকলেও চলবে */ }
        // step67: tab-এর তথ্য এখনো না এলে এখন এনে আবার আঁকা
        const missing = (SUPER_TAB_RPCS[k] || [])
          .filter((key) => !(key in superTabCache));
        if (missing.length) {
          const panelEl = document.querySelector(
            `[data-super-panel="${k}"]`);
          document.querySelectorAll("[data-super-panel]").forEach((el) => {
            el.hidden = el.dataset.superPanel !== k;
          });
          if (panelEl) panelEl.innerHTML =
            `<section class="card"><div class="spinner">লোড হচ্ছে…</div></section>`;
          await pageSuper(true);
          return;
        }
        document.querySelectorAll("[data-super-tab]").forEach((b) => {
          const on = b.dataset.superTab === k;
          b.classList.toggle("active", on);
          b.setAttribute("aria-selected", String(on));
        });
        document.querySelectorAll("[data-super-panel]").forEach((el) => {
          el.hidden = el.dataset.superPanel !== k;
        });
      };
      document.querySelectorAll("[data-super-tab]").forEach((b) =>
        b.onclick = () => showSuperTab(b.dataset.superTab));
      const couponCreate = document.getElementById("coupon-create");
      if (couponCreate) couponCreate.onclick = async () => { try {
        await API.rpc("super_coupon_create", { p_token: tok, p_code: document.getElementById("coupon-code").value.trim().toUpperCase(), p_package: document.getElementById("coupon-package").value || null, p_expires_at: document.getElementById("coupon-expiry").value ? new Date(document.getElementById("coupon-expiry").value + "T23:59:59+06:00").toISOString() : null, p_max_uses: Number(document.getElementById("coupon-uses").value)||null, p_discount_percent: Number(document.getElementById("coupon-percent").value)||10 });
        delete superTabCache.coupons; await pageSuper(true); } catch (e) { document.getElementById("coupon-msg").innerHTML = alertBox("error", e.message); } };
      document.querySelectorAll("[data-coupon-toggle]").forEach((b) => b.onclick = async () => { try {
        await API.rpc("super_coupon_set_active", { p_token: tok, p_id: b.dataset.couponToggle, p_active: b.dataset.active === "1" });
        delete superTabCache.coupons; await pageSuper(true); } catch (e) { alert(e.message); } });

      document.querySelectorAll("[data-aff-pay]").forEach((b) => b.onclick = async () => {
        if (!confirm("bKash-এ টাকা পাঠানো হয়ে গেছে তো?")) return;
        try { await API.rpc("super_affiliate_payout_decide", { p_token: tok, p_id: b.dataset.affPay, p_decision: "paid" });
          delete superTabCache.affiliates; await pageSuper(true); } catch (e) { alert(e.message); } });
      document.querySelectorAll("[data-aff-reject]").forEach((b) => b.onclick = async () => {
        try { await API.rpc("super_affiliate_payout_decide", { p_token: tok, p_id: b.dataset.affReject, p_decision: "reject" });
          delete superTabCache.affiliates; await pageSuper(true); } catch (e) { alert(e.message); } });
      document.querySelectorAll("[data-super-goto]").forEach((b) =>
        b.onclick = () => {
          showSuperTab(b.dataset.superGoto);
          const panelEl = document.querySelector(
            `[data-super-panel="${b.dataset.superGoto}"]`);
          if (panelEl) panelEl.scrollIntoView({ behavior: "smooth", block: "start" });
        });


      // ----- রেজিস্ট্রেশন আবেদন: filter / বিস্তারিত / অনুমোদন / বাতিল -----
      const regMsg = (kind, text) => {
        const m = document.getElementById("reg-msg");
        if (m) m.innerHTML = alertBox(kind, text);
      };
      const updateRegBadge = (n) => {
        regPendingCount = n;
        const head = document.getElementById("reg-head-badge");
        if (head) head.innerHTML = n
          ? `<span class="badge warn">অপেক্ষমাণ ${bnDigits(n)}টি</span>` : "";
        const tab = document.querySelector('[data-super-tab="registrations"]');
        if (!tab) return;
        let badge = tab.querySelector(".pa-nav-badge");
        if (n > 0) {
          if (!badge) {
            badge = document.createElement("span");
            badge.className = "badge warn pa-nav-badge";
            tab.appendChild(badge);
          }
          badge.textContent = bnDigits(n);
        } else if (badge) badge.remove();
      };
      const regCheck = (r) => {
        if (r && r.ok === false)
          throw new Error(r.error || "কাজটি হয়নি। আবার চেষ্টা করুন।");
        return r;
      };
      async function loadReg(filter) {
        regFilter = filter;
        document.querySelectorAll("[data-reg-filter]").forEach((b) =>
          b.classList.toggle("on", b.dataset.regFilter === filter));
        const wrap = document.getElementById("reg-list-wrap");
        if (!wrap) return;
        wrap.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
        try {
          const r = regCheck(await API.rpc("super_registration_list",
            { p_token: tok, p_status: filter === "all" ? null : filter }));
          const rows = regRowsOf(r);
          wrap.innerHTML = regListHtml(rows, filter);
          const pc = r && (r.pending_count ?? r.pending);
          if (pc !== null && pc !== undefined && Number.isFinite(Number(pc)))
            updateRegBadge(Number(pc));
          else if (filter === "pending" || filter === "all")
            updateRegBadge(rows.filter((x) => x.status === "pending").length);
        } catch (e) {
          wrap.innerHTML = alertBox("error",
            "রেজিস্ট্রেশন আবেদনের তালিকা এখন আসছে না — " + e.message) +
            `<div class="btn-row"><button class="btn plain" data-reg-retry>আবার চেষ্টা করুন</button></div>`;
        }
        bindRegActions();
      }
      function bindRegActions() {
        document.querySelectorAll("[data-reg-retry]").forEach((b) =>
          b.onclick = () => loadReg(regFilter));
        document.querySelectorAll("[data-reg-detail]").forEach((b) =>
          b.onclick = async () => {
            const box = document.getElementById("reg-detail");
            box.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
            box.scrollIntoView({ behavior: "smooth", block: "start" });
            try {
              const r = regCheck(await API.rpc("super_registration_detail",
                { p_token: tok, p_id: b.dataset.regDetail }));
              const d = (r && (r.registration || r.application)) || r || {};
              const st = REG_STATUS[d.status] || [d.status || "—", ""];
              const item = (label, value, ltr) => `<div class="sub-stat">
                <span>${label}</span><strong${ltr ? ` dir="ltr"` : ""}>${esc(value || "—")}</strong></div>`;
              box.innerHTML = `<div class="sub-box reg-detail-box">
                <h3>${esc(regNameOf(d))} <span class="badge ${st[1]}">${esc(st[0])}</span></h3>
                <div class="sub-grid">
                  ${item("ধরন", regTypeName(payFirst(d, ["institution_type", "type"])))}
                  ${item("জেলা", d.district)}${item("উপজেলা", d.upazila)}
                  ${item("ঠিকানা", d.address)}
                  ${item("ছাত্রসংখ্যা", d.student_count === undefined ||
                    d.student_count === null ? "" : bnDigits(d.student_count))}
                  ${item("মোহতামিম", payFirst(d, ["head_name", "muhtamim_name", "contact_name"]))}
                  ${item("মোবাইল", payFirst(d, ["mobile", "phone"]))}
                  ${item("Email", d.email, true)}
                  ${item("Template", regTemplateName(payFirst(d,
                    ["template_choice", "template", "site_template"])))}
                  ${item("আবেদনের তারিখ", superDateTime(d.submitted_at || d.created_at))}
                  ${d.slug ? item("slug", d.slug, true) : ""}
                  ${d.reject_reason ? item("বাতিলের কারণ", d.reject_reason) : ""}
                </div>
                ${d.status === "rejected" ? `<p class="muted">এই আবেদন বাতিল হয়েছে — একই মোবাইল ও Email দিয়ে আবার আবেদন করা যাবে।</p>` : ""}
                <div class="btn-row"><button class="btn plain small" id="reg-detail-close">বন্ধ করুন</button></div>
              </div>`;
              document.getElementById("reg-detail-close").onclick = () => {
                box.innerHTML = "";
              };
            } catch (e) {
              box.innerHTML = alertBox("error",
                "বিস্তারিত তথ্য এখন আসছে না — " + e.message);
            }
          });
        document.querySelectorAll("[data-reg-approve]").forEach((b) =>
          b.onclick = async () => {
            const name = b.dataset.regName || "প্রতিষ্ঠানটি";
            if (!confirm(`"${name}" — এই প্রতিষ্ঠানটি অনুমোদন করবেন? অনুমোদনের পর প্রতিষ্ঠান তৈরি হবে এবং পেমেন্ট বাকি থাকবে।`))
              return;
            b.disabled = true; const old = b.textContent;
            b.textContent = "অনুমোদন হচ্ছে…"; regMsg("", "");
            try {
              const r = regCheck(await API.rpc("super_registration_approve",
                { p_token: tok, p_id: b.dataset.regApprove }));
              const slug = r && (r.slug || r.institution_slug ||
                (r.institution && r.institution.slug));
              regMsg("ok", slug
                ? `আলহামদুলিল্লাহ, "${name}" অনুমোদিত হয়েছে। প্রতিষ্ঠানের slug: ${slug} — ঠিকানা: pathangon.com/${slug}`
                : `আলহামদুলিল্লাহ, "${name}" অনুমোদিত হয়েছে। তবে slug ফেরত আসেনি — প্রতিষ্ঠান তালিকায় দেখে নিন।`);
              document.getElementById("reg-detail").innerHTML = "";
              await loadReg(regFilter);
            } catch (e) {
              regMsg("error", "অনুমোদন হয়নি — " + e.message);
              b.disabled = false; b.textContent = old;
            }
          });
        document.querySelectorAll("[data-reg-reject]").forEach((b) =>
          b.onclick = () => {
            const name = b.dataset.regName || "প্রতিষ্ঠানটি";
            const box = document.getElementById("reg-detail");
            box.innerHTML = `<div class="sub-box reg-detail-box">
              <h3>"${esc(name)}" — আবেদন বাতিল</h3>
              <p class="muted">বাতিলের কারণ লিখুন। বাতিল হলে একই মোবাইল
                ও Email দিয়ে আবার আবেদন করা যাবে।</p>
              <label>বাতিলের কারণ *</label>
              <textarea id="reg-reject-reason" rows="3"
                placeholder="যেমন: তথ্য অসম্পূর্ণ, ঠিক করে আবার আবেদন করুন"></textarea>
              <div class="btn-row">
                <button class="btn" id="reg-reject-confirm">কারণসহ বাতিল করুন</button>
                <button class="btn plain" id="reg-reject-cancel">ফিরে যান</button>
              </div></div>`;
            box.scrollIntoView({ behavior: "smooth", block: "start" });
            document.getElementById("reg-reject-reason").focus();
            document.getElementById("reg-reject-cancel").onclick = () => {
              box.innerHTML = "";
            };
            document.getElementById("reg-reject-confirm").onclick = async (ev) => {
              const reason = document.getElementById("reg-reject-reason")
                .value.trim();
              if (!reason) {
                regMsg("error", "বাতিলের কারণ লিখুন — কারণ ছাড়া বাতিল করা যাবে না।");
                return;
              }
              if (!confirm(`"${name}"-এর আবেদন বাতিল করবেন?`)) return;
              const btn = ev.currentTarget;
              btn.disabled = true; btn.textContent = "বাতিল হচ্ছে…";
              regMsg("", "");
              try {
                regCheck(await API.rpc("super_registration_reject",
                  { p_token: tok, p_id: b.dataset.regReject,
                    p_reason: reason }));
                regMsg("ok", `"${name}"-এর আবেদন বাতিল হয়েছে। কারণ: ${reason} — একই মোবাইল ও Email দিয়ে আবার আবেদন করা যাবে।`);
                box.innerHTML = "";
                await loadReg(regFilter);
              } catch (e) {
                regMsg("error", "বাতিল হয়নি — " + e.message);
                btn.disabled = false; btn.textContent = "কারণসহ বাতিল করুন";
              }
            };
          });
      }
      document.querySelectorAll("[data-reg-filter]").forEach((b) =>
        b.onclick = () => loadReg(b.dataset.regFilter));
      bindRegActions();

      const showMsg = (kind, text) => {
        const msg = document.getElementById("super-msg");
        if (!msg) return;
        msg.innerHTML = alertBox(kind, text);
        msg.scrollIntoView({ behavior: "smooth", block: "center" }); };
      document.getElementById("super-logout").onclick = () => logout("admin");

      // ----- নতুন প্রতিষ্ঠানের ফর্ম -----
      const createCard = document.getElementById("create-card");
      const typeSel = document.getElementById("new-type");
      const tplSel = document.getElementById("new-template");
      const nameIn = document.getElementById("new-name");
      const slugIn = document.getElementById("new-slug");
      let slugTouched = false;
      const fillTemplates = () => {
        tplSel.innerHTML = templatesFor(typeSel.value)
          .map((t) => `<option value="${t.id}">${t.name}</option>`).join("");
      };
      fillTemplates();
      typeSel.onchange = () => { fillTemplates();
        if (!slugTouched) slugIn.value = slugSuggest(nameIn.value, typeSel.value); };
      nameIn.oninput = () => { if (!slugTouched) slugIn.value = slugSuggest(nameIn.value, typeSel.value); };
      slugIn.oninput = () => { slugTouched = true; };
      document.getElementById("add-institution").onclick = () => {
        showSuperTab("institutions");
        createCard.hidden = false;
        createCard.scrollIntoView({ behavior: "smooth" });
        nameIn.focus();
      };
      document.getElementById("create-cancel").onclick = () => { createCard.hidden = true; };
      document.getElementById("create-submit").onclick = async (ev) => {
        const btn = ev.currentTarget;
        const cmsg = document.getElementById("create-msg");
        const modules = {};
        document.querySelectorAll("[data-new-module]").forEach((cb) => {
          modules[cb.dataset.newModule] = cb.checked;
        });
        const p = {
          institution_type: typeSel.value,
          name: nameIn.value.trim(),
          slug: slugIn.value.trim().toLowerCase(),
          site_template: tplSel.value,
          admin_username: document.getElementById("new-admin-user").value.trim(),
          admin_display_name: document.getElementById("new-admin-name").value.trim(),
          admin_pin: document.getElementById("new-admin-pin").value.trim(),
          subscription_until: document.getElementById("new-sub-until").value || null,
          is_trial: document.getElementById("new-is-trial").checked,
          modules,
        };
        if (!p.name) { cmsg.innerHTML = alertBox("error", "প্রতিষ্ঠানের নাম দিন।"); return; }
        if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(p.slug)) {
          cmsg.innerHTML = alertBox("error", "slug ইংরেজি ছোট হাতের অক্ষর, সংখ্যা আর হাইফেন দিয়ে দিন।"); return;
        }
        const RESERVED_SLUGS = ["school", "madrasa", "id-card", "payment", "preview", "super-admin", "api", "images", "css", "js", "fonts", "img", "assets", "admin", "superadmin", "porichalona", "index", "robots", "sitemap", "favicon", "config", "app", "style", "voice", "lang", "lang-dict", "id-cards", "login", "register", "about", "contact", "help", "support", "www", "mail", "ftp", "blog", "news", "shop", "store", "pricing", "packages", "features", "templates", "template", "demo", "sample", "namuna", "test", "pathangon", "institute", "account", "accounts", "dashboard", "super", "guardian", "teacher", "student", "students", "admission", "notice", "notices", "gallery", "routine", "result", "results", "exam", "exams", "library", "donation", "zakat", "fee", "fees", "attendance", "settings", "profile", "home", "main", "public", "private", "static", "media", "files", "file", "upload", "uploads", "download", "downloads", "vercel", "qawmi-madrasa-management-software", "alia-madrasa-management-software", "hifz-nurani-madrasa-software", "english-medium-school-management-software", "school-management-software-en", "madrasa-management-software-en", "qawmi-madrasa-management-software-en", "alia-madrasa-management-software-en", "hifz-nurani-madrasa-software-en", "english-medium-school-management-software-en", "registration", "school-management-software", "madrasa-management-software", "affiliate"];
        if (RESERVED_SLUGS.includes(p.slug) || p.slug.startsWith("preview-")) {
          cmsg.innerHTML = alertBox("error", "এই slug সংরক্ষিত (দোকানের পেজের নাম), অন্য slug দিন।"); return;
        }
        if (!p.admin_username) { cmsg.innerHTML = alertBox("error", "অ্যাডমিনের ব্যবহারকারীর নাম দিন।"); return; }
        if (!/^[0-9০-৯]{4,}$/.test(p.admin_pin)) {
          cmsg.innerHTML = alertBox("error", "অ্যাডমিনের PIN কমপক্ষে ৪ সংখ্যার দিন।"); return;
        }
        btn.disabled = true; btn.textContent = "তৈরি হচ্ছে…";
        try {
          await API.rpc("super_create_institution", { p_token: tok, p });
          await pageSuper();
          showMsg("ok", "প্রতিষ্ঠান তৈরি হয়েছে: " + p.name +
            "। অ্যাডমিনের ব্যবহারকারীর নাম ও PIN তাকে জানিয়ে দিন।");
        } catch (e) {
          cmsg.innerHTML = alertBox("error", e.message);
          btn.disabled = false; btn.textContent = "প্রতিষ্ঠান তৈরি করুন";
        }
      };

      // ----- লিড দেখা হয়েছে চিহ্ন -----
      document.querySelectorAll("[data-lead-seen]").forEach((b) => b.onclick = async () => {
        try {
          await API.rpc("super_mark_lead_seen", { p_token: tok,
            p_lead: b.dataset.leadSeen, p_seen: !b.dataset.seen });
          await pageSuper();
        } catch (e) { showMsg("error", e.message); }
      });

      // ----- পেমেন্ট অনুমোদন / বাতিল -----
      // পেজ আবার লোড হওয়ার পরও বার্তা দেখাতে প্রতিবার নতুন করে উপাদান খোঁজা হয়
      const showPayMsg = (kind, text) => {
        const el = document.getElementById("payment-msg");
        if (!el) return;
        el.innerHTML = alertBox(kind, text);
        el.scrollIntoView({ behavior: "smooth", block: "center" });
      };
      document.querySelectorAll("[data-pay-decide]").forEach((b) => b.onclick = async () => {
        const decision = b.dataset.payDecide;
        const orderId = b.dataset.payOrder;
        const noteEl = document.querySelector(`[data-pay-note="${orderId}"]`);
        const note = noteEl ? noteEl.value.trim() : "";
        const info = b.dataset.payInfo || "";
        const ok = confirm(decision === "approve"
          ? "এই পেমেন্ট অনুমোদন করবেন?\n" + info +
            "\n\nঅনুমোদনের পর প্রতিষ্ঠান অ্যাকাউন্ট তৈরি করা বা সাবস্ক্রিপশনের " +
            "মেয়াদ বাড়ানো এই পেজের প্রতিষ্ঠান অংশ থেকে হাতে করতে হবে।"
          : "এই পেমেন্ট অর্ডার বাতিল করবেন?\n" + info);
        if (!ok) return;
        const btns = document.querySelectorAll(`[data-pay-order="${orderId}"]`);
        btns.forEach((x) => { x.disabled = true; });
        try {
          await API.rpc("super_payment_decide", { p_token: tok,
            p_order_id: orderId, p_decision: decision, p_note: note });
          await pageSuper();
          showPayMsg("ok", decision === "approve"
            ? "পেমেন্ট অনুমোদন হয়েছে। এখন মনে রাখুন: প্রতিষ্ঠান অ্যাকাউন্ট তৈরি করা " +
              "বা সাবস্ক্রিপশনের মেয়াদ বাড়ানো এই পেজের প্রতিষ্ঠান অংশ থেকে হাতে " +
              "করতে হবে — অটো অ্যাকাউন্ট তৈরি হয়নি।"
            : "পেমেন্ট অর্ডার বাতিল হয়েছে।");
        } catch (e) {
          btns.forEach((x) => { x.disabled = false; });
          showPayMsg("error", e.message);
        }
      });

      // ----- SMS ডিভাইস সিক্রেট (একবারই দেখানো হয়, পেজ রিলোড করা হয় না) -----
      document.getElementById("pay-device-create").onclick = async (ev) => {
        const btn = ev.currentTarget;
        const nameIn = document.getElementById("pay-device-name");
        const name = nameIn.value.trim();
        if (!name) { showPayMsg("error", "ডিভাইসের নাম দিন।"); nameIn.focus(); return; }
        btn.disabled = true; btn.textContent = "তৈরি হচ্ছে…";
        try {
          const r = await API.rpc("super_payment_device_create",
            { p_token: tok, p_name: name });
          const secret = r && (r.secret || r.device_secret);
          const deviceId = r && (r.device_id || r.id);
          if (!secret) throw new Error("সিক্রেট আসেনি। আবার চেষ্টা করুন।");
          const box = document.getElementById("pay-device-secret");
          box.innerHTML = `
            <div class="alert info"><strong>সতর্কতা:</strong> সিক্রেটটি এখনই কপি করে
              ফোনের অ্যাপে বসান। এই পেজ ছাড়লে বা রিফ্রেশ করলে সিক্রেট আবার দেখা
              যাবে না। কারও সঙ্গে শেয়ার করবেন না।</div>
            <div class="grid2">
              <div><label>ডিভাইস আইডি</label>
                <span class="super-inline">
                  <input id="pay-secret-device" readonly dir="ltr" value="${esc(deviceId || "")}">
                  <button class="btn plain small" data-copy-target="pay-secret-device">কপি</button>
                </span></div>
              <div><label>সিক্রেট (একবারই দেখানো হচ্ছে)</label>
                <span class="super-inline">
                  <input id="pay-secret-value" class="pay-secret" readonly dir="ltr" value="${esc(secret)}">
                  <button class="btn plain small" data-copy-target="pay-secret-value">কপি</button>
                </span></div>
            </div>`;
          box.querySelectorAll("[data-copy-target]").forEach((cb) => cb.onclick = async () => {
            const input = document.getElementById(cb.dataset.copyTarget);
            input.select();
            let done = false;
            try { await navigator.clipboard.writeText(input.value); done = true; }
            catch (_) { try { done = document.execCommand("copy"); } catch (__) { /* হাতে কপি */ } }
            cb.textContent = done ? "কপি হয়েছে" : "সিলেক্ট করে কপি করুন";
            setTimeout(() => { cb.textContent = "কপি"; }, 2500);
          });
          box.scrollIntoView({ behavior: "smooth", block: "center" });
          nameIn.value = "";
        } catch (e) {
          showPayMsg("error", e.message);
        } finally {
          btn.disabled = false; btn.textContent = "ডিভাইস সিক্রেট তৈরি করুন";
        }
      };

      // ----- টেমপ্লেট / সাইট চালু-বন্ধ / মডিউল -----
      document.querySelectorAll("[data-template]").forEach((sel) => {
        let prev = sel.value;
        sel.onchange = async () => {
          try {
            await API.rpc("super_set_template", { p_token: tok,
              p_madrasa: sel.dataset.template, p_template: sel.value });
            prev = sel.value;
            showMsg("ok", "টেমপ্লেট সেভ হয়েছে: " +
              (SITE_TEMPLATES.find((t) => t.id === sel.value) || {}).name);
          } catch (e) { sel.value = prev; showMsg("error", e.message); }
        };
      });
      document.querySelectorAll("[data-toggle]").forEach((b) => b.onclick = async () => {
        const turnOn = b.dataset.on !== "true";
        if (!confirm(turnOn ? "সাইট চালু করবেন?"
          : "সাইট বন্ধ করবেন? তথ্য মুছবে না, কিন্তু ওই প্রতিষ্ঠানের সবার লগইন সেশনও বন্ধ হয়ে যাবে।")) return;
        try {
          await API.rpc("super_save_madrasa", { p_token: tok,
            p: { id: b.dataset.toggle, is_active: turnOn } });
          await pageSuper();
        } catch (e) { showMsg("error", e.message); }
      });
      document.querySelectorAll("[data-module]").forEach((cb) => cb.onchange = async () => {
        try {
          await API.rpc("super_set_module", { p_token: tok,
            p_madrasa: cb.dataset.madrasa, p_key: cb.dataset.module, p_on: cb.checked });
        } catch (e) { cb.checked = !cb.checked; showMsg("error", e.message); }
      });

      // ----- নাম ও সাবস্ক্রিপশন -----
      document.querySelectorAll("[data-save-name]").forEach((b) => b.onclick = async () => {
        const id = b.dataset.saveName;
        const name = document.querySelector(`[data-inst-name="${id}"]`).value.trim();
        if (!name) { showMsg("error", "প্রতিষ্ঠানের নাম দিন।"); return; }
        try {
          await API.rpc("super_save_madrasa", { p_token: tok, p: { id, name } });
          await pageSuper();
          showMsg("ok", "নাম সেভ হয়েছে।");
        } catch (e) { showMsg("error", e.message); }
      });
      document.querySelectorAll("[data-save-sub]").forEach((b) => b.onclick = async () => {
        const id = b.dataset.saveSub;
        try {
          await API.rpc("super_save_madrasa", { p_token: tok, p: {
            id,
            subscription_until: document.querySelector(`[data-sub-until="${id}"]`).value || null,
            subscription_status: document.querySelector(`[data-sub-status="${id}"]`).value,
          } });
          await pageSuper();
          showMsg("ok", "সাবস্ক্রিপশন সেভ হয়েছে।");
        } catch (e) { showMsg("error", e.message); }
      });
      document.querySelectorAll("[data-start-trial]").forEach((b) => b.onclick = async () => {
        if (!confirm("এই প্রতিষ্ঠানে আজ থেকে ৭ দিনের ফ্রি ট্রায়াল চালু করবেন?")) return;
        try {
          const r = await API.rpc("super_start_trial",
            { p_token: tok, p_madrasa: b.dataset.startTrial });
          await pageSuper();
          showMsg("ok", "ফ্রি ট্রায়াল চালু হয়েছে। মেয়াদ শেষ: " +
            (r.subscription_until || "") + "।");
        } catch (e) { showMsg("error", e.message); }
      });
      document.querySelectorAll("[data-do-not-call]").forEach((b) => b.onclick = async () => {
        if (!confirm("তিনি সার্ভিস নেবেন না বলেছেন? চিহ্ন দিলে ট্রায়াল ফলো-আপ তালিকা থেকে সরে যাবে, আর ফোন করা হবে না।")) return;
        try {
          await API.rpc("super_set_do_not_call",
            { p_token: tok, p_madrasa: b.dataset.doNotCall, p_on: true });
          await pageSuper();
          showMsg("ok", "চিহ্ন দেওয়া হয়েছে। আর ফোন করা হবে না।");
        } catch (e) { showMsg("error", e.message); }
      });
      document.querySelectorAll("[data-allow-call]").forEach((b) => b.onclick = async () => {
        if (!confirm("আবার ফোনের তালিকায় আনবেন?")) return;
        try {
          await API.rpc("super_set_do_not_call",
            { p_token: tok, p_madrasa: b.dataset.allowCall, p_on: false });
          await pageSuper();
          showMsg("ok", "আবার ফোনের তালিকায় আনা হয়েছে।");
        } catch (e) { showMsg("error", e.message); }
      });

      // ----- অ্যাডমিন অ্যাকাউন্ট (প্রতিষ্ঠান অনুযায়ী) -----
      const bindAdminActions = (root) => {
        root.querySelectorAll("[data-reset-pin]").forEach((b) => b.onclick = async () => {
          const pinIn = root.querySelector(`[data-pin-for="${b.dataset.resetPin}"]`);
          const pin = pinIn.value.trim();
          if (!/^[0-9০-৯]{4,}$/.test(pin)) { showMsg("error", "PIN কমপক্ষে ৪ সংখ্যার দিন।"); return; }
          try {
            await API.rpc("super_reset_admin_pin", { p_token: tok,
              p_admin: b.dataset.resetPin, p_pin: pin });
            pinIn.value = "";
            showMsg("ok", "PIN রিসেট হয়েছে। নতুন PIN তাকে জানিয়ে দিন।");
          } catch (e) { showMsg("error", e.message); }
        });
        root.querySelectorAll("[data-admin-active]").forEach((b) => b.onclick = async () => {
          const turnOn = b.dataset.on !== "true";
          if (!confirm(turnOn ? "অ্যাকাউন্ট চালু করবেন?" : "অ্যাকাউন্ট বন্ধ করবেন? তার চলতি লগইনও বন্ধ হবে।")) return;
          try {
            await API.rpc("super_set_admin_active", { p_token: tok,
              p_admin: b.dataset.adminActive, p_on: turnOn });
            await pageSuper();
          } catch (e) { showMsg("error", e.message); }
        });
        root.querySelectorAll("[data-2fa-off]").forEach((b) => b.onclick = async () => {
          if (!confirm("এই অ্যাডমিনের ইমেইল কোড বন্ধ করবেন? তিনি নিজের ইমেইলে ঢুকতে না পারলেই কেবল এটি করুন।")) return;
          try {
            const r = await API.rpc("super_2fa_admin_disable", {
              p_token: store.admin.token, p_admin: b.dataset["2faOff"] });
            if (!r || r.ok !== true)
              throw new Error((r && r.error) || "বন্ধ হয়নি।");
            await pageSuper();
            showMsg("ok", "ইমেইল কোড বন্ধ হয়েছে। তিনি আবার নিজে চালু করতে পারবেন।");
          } catch (e) { showMsg("error", e.message); }
        });
      };
      bindAdminActions(document.getElementById("supers-card"));

      document.querySelectorAll("[data-admins]").forEach((b) => b.onclick = async () => {
        const id = b.dataset.admins;
        const box = document.querySelector(`[data-admins-box="${id}"]`);
        box.hidden = !box.hidden;
        if (box.hidden) return;
        const listBox = document.querySelector(`[data-admins-list="${id}"]`);
        try {
          const admins = await API.rpc("super_list_admins", { p_token: tok, p_madrasa: id });
          listBox.innerHTML = admins.length ? admins.map(adminRow).join("")
            : `<p class="muted">এই প্রতিষ্ঠানে এখনো কোনো অ্যাডমিন অ্যাকাউন্ট নেই।</p>`;
          bindAdminActions(listBox);
        } catch (e) { listBox.innerHTML = alertBox("error", e.message); }
      });
      document.querySelectorAll("[data-create-admin]").forEach((b) => b.onclick = async () => {
        const id = b.dataset.createAdmin;
        const p = {
          madrasa_id: id,
          username: document.querySelector(`[data-new-admin-user="${id}"]`).value.trim(),
          display_name: document.querySelector(`[data-new-admin-name="${id}"]`).value.trim(),
          role: document.querySelector(`[data-new-admin-role="${id}"]`).value,
          pin: document.querySelector(`[data-new-admin-pin="${id}"]`).value.trim(),
        };
        if (!p.username) { showMsg("error", "ব্যবহারকারীর নাম দিন।"); return; }
        if (!/^[0-9০-৯]{4,}$/.test(p.pin)) { showMsg("error", "PIN কমপক্ষে ৪ সংখ্যার দিন।"); return; }
        try {
          await API.rpc("super_create_admin", { p_token: tok, p });
          await pageSuper();
          showMsg("ok", "অ্যাডমিন অ্যাকাউন্ট তৈরি হয়েছে। নাম ও PIN তাকে জানিয়ে দিন।");
        } catch (e) { showMsg("error", e.message); }
      });

      // ----- আমার লগইনে ইমেইল কোড (2FA, step44) -----
      renderTwoFaPanel(document.getElementById("s2-panel"), "s2");

      // ----- নতুন সুপার অ্যাডমিন -----
      document.getElementById("super-create").onclick = async () => {
        const p = {
          username: document.getElementById("super-user").value.trim(),
          display_name: document.getElementById("super-name").value.trim(),
          pin: document.getElementById("super-pin").value.trim(),
        };
        if (!p.username) { showMsg("error", "ব্যবহারকারীর নাম দিন।"); return; }
        if (!/^[0-9০-৯]{4,}$/.test(p.pin)) { showMsg("error", "PIN কমপক্ষে ৪ সংখ্যার দিন।"); return; }
        try {
          await API.rpc("super_create_super_admin", { p_token: tok, p });
          await pageSuper();
          showMsg("ok", "সুপার অ্যাডমিন অ্যাকাউন্ট তৈরি হয়েছে।");
        } catch (e) { showMsg("error", e.message); }
      };
    } catch (e) {
      if (/লগইন মেয়াদ/.test(e.message)) { store.admin = null; location.hash = "#/super-login"; return; }
      shell(`<div class="pa-panel pa-super"><aside class="pa-sidebar">
        ${paBrandSuper()}${paPowered()}</aside>
        <div class="pa-main">${paTopbar("স", "", "পাঠাঙ্গন সুপার অ্যাডমিন")}
        <div class="pa-body"><section class="card">${alertBox("error", e.message)}</section></div>
        </div></div>`, null, true);
    }
  }

  // ---------- রাউটিং ----------
  // যা চাওয়া হবে শুধু তাই fetch: পাবলিক পেজে পুরো public_site,
  // অ্যাডমিন/লগইন/অভিভাবক পেজে হালকা site_core (গ্যালারি/
  // নোটিশ/শিক্ষকের ছবি আসবে না)।
  let loadSeq = 0;
  // perf: site তথ্য sessionStorage-এ রেখে reload-এ সঙ্গে সঙ্গে
  // প্যানেল আঁকা হয়; নতুন তথ্য পেছনে এসে বদলে যায়।
  function siteCacheKey() { return "pa-site-cache-" + (API.slug || ""); }
  function restoreSiteCache(full) {
    try {
      const raw = sessionStorage.getItem(siteCacheKey());
      if (!raw) return false;
      const c = JSON.parse(raw);
      if (!c || !c.site || Date.now() - c.at > 3600000) return false;
      if (full && !c.full) return false;
      site = c.site;
      site._full = !!c.full;
      try {
        const st = site.settings;
        if (st && !st.logo_data && st.logo_hash) {
          const cached = JSON.parse(sessionStorage.getItem(
            "pa-logo-" + (API.slug || "")) || "null");
          if (cached && cached.hash === st.logo_hash)
            st.logo_data = cached.data;
        }
      } catch (_) {}
      siteLoadError = null;
      window.PA_SITE = {
        name: (site.settings && site.settings.name) || site.name || "",
        active: site.active !== false && site.found !== false,
        type: site.institution_type || ""
      };
      return true;
    } catch (_) { return false; }
  }
  async function loadSite(full) {
    if (!API.configured()) { site = null; return; }
    const seq = ++loadSeq;
    try {
      const got = await API.rpc(full ? "public_site" : "site_core",
        { p_slug: API.slug });
      if (seq !== loadSeq) return; // পুরনো অনুরোধের ফল নতুনটাকে ঢাকবে না
      site = got;
      siteLoadError = null;
      // step67: site_core-এ logo নেই, hash আছে — cache মিললে
      // logo আবার আসবে না, বদলালেই site_logo থেকে একবার আসবে।
      try {
        const st = site && site.settings;
        if (st && !st.logo_data && st.logo_hash) {
          const lk = "pa-logo-" + (API.slug || "");
          const cached = JSON.parse(sessionStorage.getItem(lk) || "null");
          if (cached && cached.hash === st.logo_hash && cached.data) {
            st.logo_data = cached.data;
          } else {
            const lr = await API.rpc("site_logo", { p_slug: API.slug });
            if (lr && lr.logo_data) {
              st.logo_data = lr.logo_data;
              try { sessionStorage.setItem(lk, JSON.stringify(
                { hash: lr.logo_hash || st.logo_hash, data: lr.logo_data })); }
              catch (_) {}
            }
          }
        }
      } catch (_) {}
      if (site) site._full = !!full;
      window.PA_SITE = site ? {
        name: (site.settings && site.settings.name) || site.name || "",
        active: site.active !== false && site.found !== false,
        type: site.institution_type || ""
      } : null;
      try {
        const cacheSite = JSON.parse(JSON.stringify(got));
        if (cacheSite && cacheSite.settings && !full)
          delete cacheSite.settings.logo_data; // logo আলাদা cache-এ
        const raw = JSON.stringify(
          { at: Date.now(), full: !!full, site: cacheSite });
        if (raw.length < 600000)
          sessionStorage.setItem(siteCacheKey(), raw);
      } catch (_) {}
    } catch (e) {
      if (seq !== loadSeq) return;
      if (site) return; // cache থেকে আঁকা প্যানেল ভাঙবে না
      site = null;
      siteLoadError = e;
      window.PA_SITE = null;
    }
  }
  function pageSiteError(notFound) {
    shell(`<main class="wrap" style="padding:48px 16px">
      <section class="card" style="max-width:560px;margin:0 auto;text-align:center">
        <h1>${notFound ? "প্রতিষ্ঠানটি পাওয়া যায়নি" : "তথ্য লোড করা যায়নি"}</h1>
        <p class="muted">${notFound
          ? "এই ঠিকানায় কোনো প্রতিষ্ঠান নেই। ঠিকানাটি ঠিক আছে কি না দেখুন।"
          : "ইন্টারনেট সংযোগে সমস্যা হতে পারে। একটু পরে আবার চেষ্টা করুন।"}</p>
        <button class="btn" type="button" id="site-retry">আবার চেষ্টা করুন</button>
      </section></main>`, null, true);
    const b = document.getElementById("site-retry");
    if (b) b.onclick = () => { site = null; siteLoadError = null; route(); };
  }
  // pathangon.com/superadmin — সুপার অ্যাডমিনের নিজের ঠিকানা।
  // hash না থাকলেও এখানে প্রতিষ্ঠানের হোম নয়, সুপার লগইন/প্যানেল।
  function isSuperPath() {
    return /^\/superadmin\/?$/.test(location.pathname);
  }
  function needsFullSite(h) {
    if (isSuperPath()) return false;
    return !(/^#\/(admin|guardian|super)/.test(h)
      || h === "#porichalona" || h === "#superadmin"
      || h === "#/admin-login" || h === "#/guardian-login"
      || h === "#/super-login");
  }
  let routeSeq = 0;
  async function route() {
    const seq = ++routeSeq;
    const h = location.hash || "#/";
    const superRoute = isSuperPath() || h === "#superadmin" ||
      h === "#/super-login" || h === "#/super";
    if (API.configured() && !superRoute && (site === null
        || (needsFullSite(h) && !site._full)
        || (!needsFullSite(h) && site && site.website_closed))) {
      // cache থাকলে অপেক্ষা না করে আঁকা হয়, refresh পেছনে চলে
      if (site === null && restoreSiteCache(needsFullSite(h)))
        loadSite(site._full || needsFullSite(h));
      else await loadSite(needsFullSite(h));
    }
    if (seq !== routeSeq) return; // এর মধ্যে নতুন রুট এসেছে
    const loginRoute = h === "#porichalona" || h === "#/admin-login" ||
      h === "#/guardian-login";
    if (API.configured() && !superRoute && !loginRoute &&
        (siteLoadError || (site && site.found === false))) {
      pageSiteError(!!(site && site.found === false));
      return;
    }
    if (isSuperPath() && (h === "#/" || h === "")) {
      if (store.admin && store.admin.role === "super_admin") pageSuper();
      else loginPage("super");
    }
    else if (h === "#/" || h === "") { pageHome(); applySectionVisibility(); }
    else if (h === "#/about") pageAbout();
    else if (h === "#/departments") pageDepartments();
    else if (h === "#/admission") pageAdmission();
    else if (h === "#/notices") pageNotices();
    else if (h === "#/academic") pageAcademic();
    else if (h === "#/files") pageFiles();
    else if (h === "#/gallery") pageGallery();
    else if (h === "#/donate") pageDonate();
    else if (h === "#/contact") pageContact();
    else if (h === "#porichalona" || h === "#/admin-login") loginPage("admin");
    else if (h === "#/guardian-login") loginPage("guardian");
    else if (h === "#superadmin" || h === "#/super-login") loginPage("super");
    else if (h === "#/guardian" || h === "#/guardian/home") pageGuardian("home");
    else if (h.startsWith("#/guardian/")) pageGuardian(h.slice("#/guardian/".length));
    else if (h === "#/super") pageSuper();
    else if (h === "#/admin" || h === "#/admin/home") pageAdminHome();
    else if (h === "#/admin/students") pageAdminStudents();
    else if (h === "#/admin/applications") pageAdminApplications();
    else if (h === "#/admin/classes") pageAdminClasses();
    else if (h === "#/admin/attendance") pageAdminAttendance();
    else if (h === "#/admin/fees") pageAdminFees();
    else if (h === "#/admin/event-fees") pageAdminEventFees();
    else if (h === "#/admin/donors") pageAdminDonors();
    else if (h === "#/admin/accounts") pageAdminAccounts();
    else if (h === "#/admin/exams") pageAdminExams("exams");
    else if (h === "#/admin/results") pageAdminExams("results");
    else if (h === "#/admin/routine") pageAdminRoutine();
    else if (h === "#/admin/leave") pageAdminLeave();
    else if (h === "#/admin/bkash") pageAdminBkash();
    else if (h === "#/admin/library") pageAdminLibrary();
    else if (h === "#/admin/gallery") pageAdminGallery();
    else if (h === "#/admin/files") pageAdminFiles();
    else if (h === "#/admin/notices") pageAdminNotices();
    else if (h === "#/admin/diary") pageAdminDiary();
    else if (h === "#/admin/complaints") pageAdminComplaints();
    else if (h === "#/admin/group") pageAdminGroup();
    else if (h === "#/admin/ai-scan") pageAdminAiScan();
    else if (h === "#/admin/teachers") pageAdminTeachers();
    else if (h === "#/admin/reports") pageAdminReports();
    else if (h === "#/admin/backup") pageAdminBackup();
    else if (h === "#/admin/sms") pageAdminSms();
    else if (h === "#/admin/subscription") pageAdminSubscription();
    else if (h === "#/admin/settings") pageAdminSettings();
    else if (h === "#/admin/sajan") pageAdminSajan();
    else if (h === "#/admin/assistant") pageAdminAssistant();
    else if (h === "#/admin/ai-calls") pageAdminAiCalls();
    else if (h === "#/admin/duty") pageAdminDuty();
    else { pageHome(); applySectionVisibility(); }
  }
  window.addEventListener("hashchange", route);
  route();
})();
