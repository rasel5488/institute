// মাদ্রাসা ম্যানেজমেন্ট — ধাপ ১+২+৩+৪+৫ (শেষ ধাপ): পাবলিক ওয়েবসাইট, লগইন, অ্যাডমিন (ছাত্র, ভর্তি, জামাত, হাজিরা, ফি, দাতা, আয়-ব্যয়, পরীক্ষা, রুটিন, ছুটি, বিকাশ, লাইব্রেরি, গ্যালারি, ফাইল, নোটিশ, শিক্ষক ও বেতন, ID কার্ড, রিপোর্ট/CSV, ব্যাকআপ, গেট SMS, সেটিংস), অভিভাবক, সুপার অ্যাডমিন
(function () {
  "use strict";
  const app = document.getElementById("app");
  const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const bnDate = (d) => d ? new Date(d).toLocaleDateString("bn-BD", { day: "numeric", month: "long", year: "numeric" }) : "";

  let site = null; // public_site-এর ফলাফল

  const store = {
    get admin() { try { return JSON.parse(localStorage.getItem("mm_admin")); } catch (_) { return null; } },
    set admin(v) { v ? localStorage.setItem("mm_admin", JSON.stringify(v)) : localStorage.removeItem("mm_admin"); },
    get guardian() { try { return JSON.parse(localStorage.getItem("mm_guardian")); } catch (_) { return null; } },
    set guardian(v) { v ? localStorage.setItem("mm_guardian", JSON.stringify(v)) : localStorage.removeItem("mm_guardian"); },
  };

  function settings() { return (site && site.settings) || { name: "জামিয়া নূরুল হুদা মাদ্রাসা" }; }
  function moduleOn(key) { return !site || !site.modules || site.modules[key] !== false; }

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
      teachers: /শিক্ষকবৃন্দ/, about: /আমাদের সম্পর্কে|আমাদের অঙ্গীকার/,
      departments: /বিভাগ|শ্রেণিসমূহ/, gallery: /গ্যালারি/,
      donation: /দান করুন|সহযোগিতার হাত/, contact: /^যোগাযোগ$/,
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
    return t && t.photo_data
      ? `<img class="${cls} teacher-photo" src="${esc(t.photo_data)}" alt="" loading="lazy">`
      : `<span class="${cls}" aria-hidden="true">${esc(String((t && t.name) || "").trim().charAt(0))}</span>`;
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
    if (s.logo_data) return `<img class="${cls}" src="${esc(s.logo_data)}" alt="">`;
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
      `<a class="social-dot social-${kind}" href="${esc(href || "#/contact")}" ${/^https?:/.test(href || "") ? 'target="_blank" rel="noopener"' : ""} aria-label="${label}" title="${label}">${SOCIAL_SVG[kind]}</a>`).join("");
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
    document.title = s.name || "মাদ্রাসা";
    clearPubTimers();
    applyTheme();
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
      app.innerHTML = `<main class="inner-main panel-main">${mainHtml}</main>`;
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
          ? `<img src="${esc(s.logo_data)}" alt="">` : bookSvg}</a>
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
    app.innerHTML = `
      <div class="topbar"><div class="marquee"><div class="marquee-track">${marqueeHalf(false)}${marqueeHalf(true)}</div></div></div>
      <header class="site-head"><div class="wrap head-in">
        <a class="brand-lockup" href="#/">
          ${logoHtml("logo")}
          <span class="brand-lines">
            <span class="brand-name">${esc(s.name || "মাদ্রাসা")}</span>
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
  const todayStr = () => { const d = new Date(); return d.getFullYear() + "-" +
    String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0"); };
  const monthStr = () => todayStr().slice(0, 7);
  const ATT = { present: "উপস্থিত", absent: "অনুপস্থিত", leave: "ছুটি" };
  const METHOD = { cash: "নগদ", bkash: "বিকাশ", bank: "ব্যাংক" };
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
  // সাইটের নিজস্ব ছবি (img/ ফোল্ডার) — গ্যালারিতে আসল ছবি থাকলে সেগুলোও যোগ হয়
  const SITE_PHOTOS = [
    { src: "/img/building.webp", caption: "মাদ্রাসা ভবন",
      title: "শিক্ষা ও আদর্শের সমন্বয়ে আলোকিত প্রজন্ম",
      sub: "কুরআন-সুন্নাহর আলোকে দ্বীনি শিক্ষার পাশাপাশি সুন্দর চরিত্র গঠনই আমাদের অঙ্গীকার।" },
    { src: "/img/classroom.webp", caption: "ক্লাসরুম",
      title: "যত্নে গড়ে ওঠে প্রতিটি ছাত্র",
      sub: "অভিজ্ঞ শিক্ষকমণ্ডলীর তত্ত্বাবধানে নূরানী থেকে কিতাব বিভাগ পর্যন্ত পাঠদান করা হয়।" },
    { src: "/img/library.webp", caption: "লাইব্রেরি",
      title: "ইলমের ভান্ডার, পাঠের আনন্দ",
      sub: "সমৃদ্ধ লাইব্রেরিতে ছাত্ররা প্রতিদিন বই পড়ে জ্ঞান অর্জন করে।" },
    { src: "/img/courtyard.webp", caption: "মাদ্রাসা আঙিনা",
      title: "আনন্দময় পরিবেশে বেড়ে ওঠা",
      sub: "খেলাধুলা ও বন্ধুত্বের মধ্য দিয়ে সুস্থ-সুন্দর শৈশব গড়ে ওঠে আমাদের আঙিনায়।" },
  ];
  // গ্যালারির placeholder (রঙিন বাক্স) বাদ দিয়ে আসল ছবি; নিজস্ব ছবির সঙ্গে মিলিয়ে ডুপ্লিকেট বাদ
  // পুরনো ডাটায় থাকা বন্ধনীর ডেমো-লেবেল প্রদর্শনে বাদ
  const cleanText = (t) => String(t || "").replace(/\s*\((?:ডেমো|Demo)[^)]*\)/g, "").replace(/^ডেমো ঠিকানা:\s*/, "").trim();
  function sitePhotos() {
    const real = ((site && site.gallery) || [])
      .filter((g) => g.photo_data && !String(g.photo_data).startsWith("data:image/svg"))
      .map((g) => ({ src: g.photo_data,
        caption: cleanText(g.caption),
        title: "", sub: "" }));
    const seen = new Set(SITE_PHOTOS.map((x) => x.src));
    const list = SITE_PHOTOS.concat(real.filter((x) => !seen.has(x.src)));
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
      msg.innerHTML = `<div class="alert ok">
        <strong>${esc(fund)} খাতে ${taka(amount)} দানের জন্য ধন্যবাদ।</strong><br>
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
  // সাজ আল-নূর প্রিভিউয়ের মতো (মিনিমাল সবুজ-সাদা, সোনালি শুধু ভর্তি বোতামে),
  // কিন্তু সব তথ্য আসল ডেটা থেকে: নাম/স্লোগান/সম্পর্কে সেটিংস থেকে, নোটিশ,
  // বিভাগ ও জামাত, শিক্ষক (নাম-পদবি), গ্যালারির ছবি, বিকাশ নম্বর।
  // নমুনা নাম/সংখ্যা নেই; যে অংশের ডেটা নেই সেটা দেখানোই হয় না।
  function pageHomeTpl2() {
    const s = settings();
    const photos = sitePhotos();
    const classes = (site && site.classes) || [];
    const teachers = ((site && site.teachers) || []).filter((t) => t && t.name);
    const notices = (site && site.notices) || [];
    const deps = (s.departments || "").split("\n").map((x) => x.trim()).filter(Boolean);
    const depList = deps.length ? deps : ["নূরানী বিভাগ", "নাজেরা বিভাগ", "হিফজ বিভাগ", "কিতাব বিভাগ"];
    const depDesc = {
      "নূরানী": "কায়দা, আমপারা ও প্রাথমিক দ্বীনি শিক্ষার ভিত্তি।",
      "নাজেরা": "শুদ্ধ উচ্চারণে দেখে দেখে কুরআন তিলাওয়াত।",
      "হিফজ": "অভিজ্ঞ হাফেজ শিক্ষকের তত্ত্বাবধানে কুরআন মুখস্থ।",
      "কিতাব": "আরবি, ফিকহ ও হাদিসসহ উচ্চতর কিতাবি শিক্ষা।",
    };
    const stats = [
      [depList.length, "বিভাগ"],
      [classes.length, "জামাত / শ্রেণি"],
      [teachers.length, "শিক্ষক"],
    ].filter(([n]) => n > 0);
    const noticeRow = (n) => {
      const d = new Date(n.notice_date || n.created_at || Date.now());
      const day = bnDigits(d.getDate());
      const mon = MONTH_BN[d.getMonth()] || "";
      return `<article class="tpl2-notice">
        <div class="tpl2-date"><strong>${day}</strong><span>${esc(mon)}</span></div>
        <div class="tpl2-notice-body">
          <h3>${esc(n.title)}</h3>
          ${n.body ? `<p>${esc(cleanText(n.body)).slice(0, 140)}</p>` : ""}
          <span class="tpl2-notice-cat">${esc(noticeCategory(n))}</span>
        </div></article>`;
    };
    shell(`
      ${!API.configured() ? `<div class="wrap">${alertBox("info", "ব্যাকএন্ড এখনো সংযোগ করা হয়নি। README দেখে Supabase সেটআপ করে config.js-এ তথ্য বসান।")}</div>` : ""}
      ${site && site.active === false ? `<div class="wrap">${alertBox("error", "এই মাদ্রাসার সাইট এখন বন্ধ আছে।")}</div>` : ""}
      <section class="tpl2-hero"><div class="wrap tpl2-hero-in">
        <div class="tpl2-hero-text">
          <p class="tpl2-bismillah">بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ</p>
          <h1>${esc(heroTitle("দ্বীনি শিক্ষায় গড়ি আগামীর যোগ্য প্রজন্ম"))}</h1>
          <p class="tpl2-hero-sub">${esc(heroText("কুরআন-সুন্নাহর আলোকে দ্বীনি শিক্ষার পাশাপাশি সুন্দর চরিত্র গঠনই আমাদের অঙ্গীকার।").slice(0, 220))}</p>
          <div class="tpl2-hero-btns">
            <a class="btn tpl2-btn-gold" href="#/admission">ভর্তি আবেদন করুন</a>
            <a class="btn tpl2-btn-ghost" href="#/about">আমাদের সম্পর্কে</a>
          </div>
        </div>
        <div class="tpl2-hero-photo">
          <img src="${esc(photos[0].src)}" alt="${esc(photos[0].caption || s.name || "")}">
          ${photos[0].caption ? `<span class="tpl2-hero-cap">${esc(photos[0].caption)}</span>` : ""}
        </div>
      </div></section>
      ${stats.length ? `<section class="tpl2-sec"><div class="wrap">
        <div class="tpl2-stats">${stats.map(([n, label]) =>
          `<div class="tpl2-stat"><strong>${bnDigits(n)}</strong><span>${label}</span></div>`).join("")}
        </div></div></section>` : ""}
      ${moduleOn("notices") && notices.length ? `<section class="tpl2-sec tpl2-band"><div class="wrap">
        <div class="tpl2-sec-head"><h2>নোটিশ বোর্ড</h2><a href="#/notices">সব নোটিশ →</a></div>
        <div class="tpl2-notices">${notices.slice(0, 4).map(noticeRow).join("")}</div>
      </div></section>` : ""}
      <section class="tpl2-sec"><div class="wrap tpl2-about">
        <div class="tpl2-about-photo"><img src="/img/building.webp" alt="মাদ্রাসা ভবন" loading="lazy"></div>
        <div class="tpl2-about-text">
          <h2>${esc(s.name || "আমাদের সম্পর্কে")}</h2>
          <p>${esc(cleanText(s.about) || "আমাদের মাদ্রাসায় আপনাকে স্বাগতম।")}</p>
          <a class="btn btn-deep" href="#/about">আরও পড়ুন</a>
        </div>
      </div></section>
      <section class="tpl2-sec tpl2-band"><div class="wrap">
        <div class="tpl2-sec-head"><h2>বিভাগ ও জামাত</h2><a href="#/departments">বিস্তারিত →</a></div>
        <div class="tpl2-depts">${depList.map((d) => {
          const key = Object.keys(depDesc).find((k) => d.includes(k));
          const own = classes.filter((c) => d.includes(c.name.replace(/ বিভাগ$/, "")));
          return `<div class="tpl2-dept">
            <span class="tpl2-dept-ic">${ICON.book}</span>
            <h3>${esc(d)}</h3>
            <p>${esc(key ? depDesc[key] : "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।")}</p>
            ${own.length ? `<div class="class-chips">${own.map((c) =>
              `<span class="class-chip">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</span>`).join("")}</div>` : ""}
          </div>`; }).join("")}
        </div>
      </div></section>
      ${teachers.length ? `<section class="tpl2-sec"><div class="wrap">
        <div class="tpl2-sec-head"><h2>শিক্ষকবৃন্দ</h2></div>
        <div class="tpl2-teachers">${teachers.slice(0, 8).map((t) => `
          <div class="tpl2-teacher">
            ${teacherAva(t, "tpl2-teacher-ava")}
            <h3>${esc(t.name)}</h3>
            ${t.designation ? `<p>${esc(t.designation)}</p>` : ""}
          </div>`).join("")}
        </div>
      </div></section>` : ""}
      ${moduleOn("gallery") && photos.length > 1 ? `<section class="tpl2-sec tpl2-band"><div class="wrap">
        <div class="tpl2-sec-head"><h2>ছবির গ্যালারি</h2><a href="#/gallery">সব ছবি →</a></div>
        <div class="tpl2-gallery">${photos.slice(0, 4).map((p) => `
          <figure><img src="${esc(p.src)}" alt="${esc(p.caption || "")}" loading="lazy">
          ${p.caption ? `<figcaption>${esc(p.caption)}</figcaption>` : ""}</figure>`).join("")}
        </div>
      </div></section>` : ""}
      <section class="tpl2-sec"><div class="wrap">
        <div class="tpl2-sec-head"><h2>দান করুন</h2><a href="#/donate">দানের পেজ →</a></div>
        <div class="tpl2-funds">
          <div class="tpl2-fund"><h3>যাকাত</h3>
            <p>যাকাতের অর্থ শরিয়তসম্মত খাতে আলাদা হিসাব রেখে ব্যয় করা হয়।</p></div>
          <div class="tpl2-fund"><h3>সদকা / লিল্লাহ</h3>
            <p>সদকা ও লিল্লাহর অর্থ অসহায় ছাত্র ও দ্বীনি কাজে ব্যয় হয়।</p></div>
          <div class="tpl2-fund tpl2-fund-bkash"><h3>বিকাশে পাঠান</h3>
            ${s.bkash_number
              ? `<p>বিকাশ নম্বর <strong class="name-font">${esc(s.bkash_number)}</strong>-এ টাকা পাঠিয়ে
                 ${s.phone ? `<a href="tel:${esc(String(s.phone).replace(/[^0-9+]/g, ""))}">${esc(s.phone)}</a> নম্বরে` : "অফিসে"}
                 জানালে রসিদ দেওয়া হবে।</p>`
              : `<p>দান পাঠানোর নম্বর জানতে <a href="#/contact">যোগাযোগ করুন</a>।</p>`}
          </div>
        </div>
      </div></section>
      <section class="tpl2-cta"><div class="wrap tpl2-cta-in">
        <div><h2>ভর্তি চলছে</h2>
        <p>${esc(cleanText(s.admission_info) || "অনলাইনে ভর্তি আবেদন করুন, অফিস থেকে যোগাযোগ করা হবে।").slice(0, 160)}</p></div>
        <a class="btn tpl2-btn-gold" href="#/admission">ভর্তি আবেদন করুন</a>
      </div></section>
      ${(s.address || s.phone || s.email) ? `<section class="tpl2-sec"><div class="wrap">
        <div class="tpl2-sec-head"><h2>যোগাযোগ</h2><a href="#/contact">যোগাযোগের পেজ →</a></div>
        <div class="tpl2-contact">
          ${s.address ? `<p><span class="tpl2-c-ic">${ICON.pin}</span>${esc(cleanText(s.address))}</p>` : ""}
          ${s.phone ? `<p><span class="tpl2-c-ic">${ICON.phone}</span><a href="tel:${esc(String(s.phone).replace(/[^0-9+]/g, ""))}">${esc(s.phone)}</a></p>` : ""}
          ${s.email ? `<p><span class="tpl2-c-ic">${ICON.mail}</span><a href="mailto:${esc(s.email)}">${esc(s.email)}</a></p>` : ""}
        </div>
      </div></section>` : ""}`, publicNav("#/"));
  }
  // ---------- টেমপ্লেট ৩: দারুল হিকমা ধাঁচের হোমপেজ ----------
  // সাজ দারুল হিকমা প্রিভিউয়ের মতো (মাঝখানে হেডার, পুরো ছবির হিরো,
  // সারি-তালিকা, টিল-নীল), কিন্তু সব তথ্য আসল ডেটা থেকে। নমুনা
  // নাম/সংখ্যা নেই; যে অংশের ডেটা নেই সেটা দেখানোই হয় না।
  function pageHomeTpl3() {
    const s = settings();
    const photos = sitePhotos();
    const classes = (site && site.classes) || [];
    const teachers = ((site && site.teachers) || []).filter((t) => t && t.name);
    const notices = (site && site.notices) || [];
    const deps = (s.departments || "").split("\n").map((x) => x.trim()).filter(Boolean);
    const depList = deps.length ? deps : ["নূরানী বিভাগ", "নাজেরা বিভাগ", "হিফজ বিভাগ", "কিতাব বিভাগ"];
    const depDesc = {
      "নূরানী": "কায়দা, আমপারা ও প্রাথমিক দ্বীনি শিক্ষার ভিত্তি।",
      "নাজেরা": "শুদ্ধ উচ্চারণে দেখে দেখে কুরআন তিলাওয়াত।",
      "হিফজ": "অভিজ্ঞ হাফেজ শিক্ষকের তত্ত্বাবধানে কুরআন মুখস্থ।",
      "কিতাব": "আরবি, ফিকহ ও হাদিসসহ উচ্চতর কিতাবি শিক্ষা।",
    };
    const stats = [
      [depList.length, "বিভাগ"],
      [classes.length, "জামাত / শ্রেণি"],
      [teachers.length, "শিক্ষক"],
    ].filter(([n]) => n > 0);
    const noticeRow = (n) => {
      const d = new Date(n.notice_date || n.created_at || Date.now());
      return `<article class="tpl3-row">
        <div class="tpl3-row-date"><strong>${bnDigits(d.getDate())}</strong>
          <span>${esc(MONTH_BN[d.getMonth()] || "")}</span></div>
        <div class="tpl3-row-body">
          <h3>${esc(n.title)}</h3>
          ${n.body ? `<p>${esc(cleanText(n.body)).slice(0, 140)}</p>` : ""}
          <span class="tpl3-row-cat">${esc(noticeCategory(n))}</span>
        </div></article>`;
    };
    shell(`
      ${!API.configured() ? `<div class="wrap">${alertBox("info", "ব্যাকএন্ড এখনো সংযোগ করা হয়নি। README দেখে Supabase সেটআপ করে config.js-এ তথ্য বসান।")}</div>` : ""}
      ${site && site.active === false ? `<div class="wrap">${alertBox("error", "এই মাদ্রাসার সাইট এখন বন্ধ আছে।")}</div>` : ""}
      <section class="tpl3-hero">
        <img src="${esc(photos[0].src)}" alt="${esc(photos[0].caption || s.name || "")}">
        <div class="tpl3-hero-shade"></div>
        <div class="wrap tpl3-hero-in">
          <p class="tpl3-bismillah">بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ</p>
          <h1>${esc(heroTitle("কিতাবের আলোয় গড়ে উঠুক আগামী প্রজন্ম"))}</h1>
          <p class="tpl3-hero-sub">${esc(heroText("কুরআন-সুন্নাহর আলোকে দ্বীনি শিক্ষার পাশাপাশি সুন্দর চরিত্র গঠনই আমাদের অঙ্গীকার।").slice(0, 220))}</p>
          <div class="tpl3-hero-btns">
            <a class="btn tpl3-btn-sand" href="#/admission">ভর্তি আবেদন করুন</a>
            <a class="btn tpl3-btn-ghost" href="#/about">আমাদের সম্পর্কে</a>
          </div>
        </div>
      </section>
      ${stats.length ? `<section class="tpl3-statsbar"><div class="wrap tpl3-stats">
        ${stats.map(([n, label]) => `<span><strong>${bnDigits(n)}</strong> ${label}</span>`).join('<i aria-hidden="true">·</i>')}
      </div></section>` : ""}
      <section class="tpl3-sec"><div class="wrap">
        <div class="tpl3-sec-head"><h2>বিভাগ ও জামাত</h2><a href="#/departments">বিস্তারিত →</a></div>
        <div class="tpl3-list">${depList.map((d) => {
          const key = Object.keys(depDesc).find((k) => d.includes(k));
          const own = classes.filter((c) => d.includes(c.name.replace(/ বিভাগ$/, "")));
          return `<div class="tpl3-row">
            <span class="tpl3-row-ic">${ICON.book}</span>
            <div class="tpl3-row-body">
              <h3>${esc(d)}</h3>
              <p>${esc(key ? depDesc[key] : "অভিজ্ঞ শিক্ষকের তত্ত্বাবধানে পাঠদান করা হয়।")}</p>
              ${own.length ? `<div class="class-chips">${own.map((c) =>
                `<span class="class-chip">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</span>`).join("")}</div>` : ""}
            </div></div>`; }).join("")}
        </div>
      </div></section>
      <section class="tpl3-sec tpl3-band"><div class="wrap tpl3-two">
        ${moduleOn("notices") && notices.length ? `<div>
          <div class="tpl3-sec-head"><h2>নোটিশ বোর্ড</h2><a href="#/notices">সব নোটিশ →</a></div>
          <div class="tpl3-list">${notices.slice(0, 4).map(noticeRow).join("")}</div>
        </div>` : ""}
        <div>
          <div class="tpl3-sec-head"><h2>আমাদের সম্পর্কে</h2><a href="#/about">আরও পড়ুন →</a></div>
          <div class="tpl3-about">
            <img src="/img/building.webp" alt="মাদ্রাসা ভবন" loading="lazy">
            <h3>${esc(s.name || "")}</h3>
            <p>${esc(cleanText(s.about) || "আমাদের মাদ্রাসায় আপনাকে স্বাগতম।")}</p>
          </div>
        </div>
      </div></section>
      ${teachers.length ? `<section class="tpl3-sec"><div class="wrap">
        <div class="tpl3-sec-head"><h2>শিক্ষকবৃন্দ</h2></div>
        <div class="tpl3-list">${teachers.slice(0, 8).map((t) => `
          <div class="tpl3-row">
            ${teacherAva(t, "tpl3-teacher-ava")}
            <div class="tpl3-row-body">
              <h3>${esc(t.name)}</h3>
              ${t.designation ? `<p>${esc(t.designation)}</p>` : ""}
            </div>
          </div>`).join("")}
        </div>
      </div></section>` : ""}
      ${moduleOn("gallery") && photos.length > 1 ? `<section class="tpl3-sec tpl3-band"><div class="wrap">
        <div class="tpl3-sec-head"><h2>ছবির গ্যালারি</h2><a href="#/gallery">সব ছবি →</a></div>
        <div class="tpl3-gallery">${photos.slice(0, 4).map((p) => `
          <figure><img src="${esc(p.src)}" alt="${esc(p.caption || "")}" loading="lazy">
          ${p.caption ? `<figcaption>${esc(p.caption)}</figcaption>` : ""}</figure>`).join("")}
        </div>
      </div></section>` : ""}
      <section class="tpl3-sec"><div class="wrap">
        <div class="tpl3-sec-head"><h2>দান করুন</h2><a href="#/donate">দানের পেজ →</a></div>
        <div class="tpl3-list">
          <div class="tpl3-row"><div class="tpl3-row-body"><h3>যাকাত</h3>
            <p>যাকাতের অর্থ শরিয়তসম্মত খাতে আলাদা হিসাব রেখে ব্যয় করা হয়।</p></div></div>
          <div class="tpl3-row"><div class="tpl3-row-body"><h3>সদকা / লিল্লাহ</h3>
            <p>সদকা ও লিল্লাহর অর্থ অসহায় ছাত্র ও দ্বীনি কাজে ব্যয় হয়।</p></div></div>
          <div class="tpl3-row tpl3-bkash"><div class="tpl3-row-body"><h3>বিকাশে পাঠান</h3>
            ${s.bkash_number
              ? `<p>বিকাশ নম্বর <strong class="name-font">${esc(s.bkash_number)}</strong>-এ টাকা পাঠিয়ে
                 ${s.phone ? `<a href="tel:${esc(String(s.phone).replace(/[^0-9+]/g, ""))}">${esc(s.phone)}</a> নম্বরে` : "অফিসে"}
                 জানালে রসিদ দেওয়া হবে।</p>`
              : `<p>দান পাঠানোর নম্বর জানতে <a href="#/contact">যোগাযোগ করুন</a>।</p>`}
          </div></div>
        </div>
      </div></section>
      <section class="tpl3-cta"><div class="wrap tpl3-cta-in">
        <div><h2>ভর্তি চলছে</h2>
        <p>${esc(cleanText(s.admission_info) || "অনলাইনে ভর্তি আবেদন করুন, অফিস থেকে যোগাযোগ করা হবে।").slice(0, 160)}</p></div>
        <a class="btn tpl3-btn-sand" href="#/admission">ভর্তি আবেদন করুন</a>
      </div></section>
      ${(s.address || s.phone || s.email) ? `<section class="tpl3-sec"><div class="wrap">
        <div class="tpl3-sec-head"><h2>যোগাযোগ</h2><a href="#/contact">যোগাযোগের পেজ →</a></div>
        <div class="tpl3-list">
          ${s.address ? `<div class="tpl3-row"><span class="tpl3-row-ic">${ICON.pin}</span>
            <div class="tpl3-row-body"><p>${esc(cleanText(s.address))}</p></div></div>` : ""}
          ${s.phone ? `<div class="tpl3-row"><span class="tpl3-row-ic">${ICON.phone}</span>
            <div class="tpl3-row-body"><p><a href="tel:${esc(String(s.phone).replace(/[^0-9+]/g, ""))}">${esc(s.phone)}</a></p></div></div>` : ""}
          ${s.email ? `<div class="tpl3-row"><span class="tpl3-row-ic">${ICON.mail}</span>
            <div class="tpl3-row-body"><p><a href="mailto:${esc(s.email)}">${esc(s.email)}</a></p></div></div>` : ""}
        </div>
      </div></section>` : ""}`, publicNav("#/"));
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
      ${site && site.active === false ? `<div class="wrap">${alertBox("error", "এই মাদ্রাসার সাইট এখন বন্ধ আছে।")}</div>` : ""}`;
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
  // ---------- টেমপ্লেট ৪: ফালাহ ধাঁচ (নেভি সাইডবার) ----------
  function pageHomeTpl4() {
    const d = tplHomeData(), s = d.s;
    const noticeRow = (n) => {
      const dt = new Date(n.notice_date || n.created_at || Date.now());
      return `<article class="tpl4-notice">
        <div class="tpl4-date"><strong>${bnDigits(dt.getDate())}</strong><span>${esc(MONTH_BN[dt.getMonth()] || "")}</span></div>
        <div><h3>${esc(n.title)}</h3>
        ${n.body ? `<p>${esc(cleanText(n.body)).slice(0, 130)}</p>` : ""}
        <span class="tpl4-cat">${esc(noticeCategory(n))}</span></div></article>`;
    };
    shell(`
      ${tplAlerts()}
      <section class="tpl4-hero"><div class="wrap">
        <figure class="tpl4-hero-photo">
          <img src="${esc(d.photos[0].src)}" alt="${esc(d.photos[0].caption || s.name || "")}">
          ${d.photos[0].caption ? `<figcaption>${esc(d.photos[0].caption)}</figcaption>` : ""}
        </figure>
        <div class="tpl4-hero-grid">
          <div class="tpl4-hero-text">
            <p class="tpl4-bismillah">بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ</p>
            <h1>${esc(heroTitle("ইলম ও আমলের সমন্বয়ে আলোকিত প্রজন্ম"))}</h1>
            <p>${esc(heroText("কুরআন-সুন্নাহর আলোকে দ্বীনি শিক্ষার পাশাপাশি সুন্দর চরিত্র গঠনই আমাদের অঙ্গীকার।").slice(0, 220))}</p>
            <div class="tpl4-btns">
              <a class="btn tpl4-btn-gold" href="#/admission">ভর্তি আবেদন করুন</a>
              <a class="btn tpl4-btn-ghost" href="#/about">আমাদের সম্পর্কে</a>
            </div>
            ${d.stats.length ? `<div class="tpl4-stats">${d.stats.map(([n, l]) =>
              `<div><strong>${bnDigits(n)}</strong><span>${l}</span></div>`).join("")}</div>` : ""}
          </div>
          ${moduleOn("notices") && d.notices.length ? `<div class="tpl4-notice-box">
            <div class="tpl4-sec-head"><h2>নোটিশ বোর্ড</h2><a href="#/notices">সব নোটিশ →</a></div>
            ${d.notices.slice(0, 4).map(noticeRow).join("")}
          </div>` : `<div class="tpl4-notice-box"><div class="tpl4-sec-head"><h2>আমাদের সম্পর্কে</h2></div>
            <p>${esc(cleanText(s.about) || "আমাদের মাদ্রাসায় আপনাকে স্বাগতম।")}</p></div>`}
        </div>
      </div></section>
      <section class="tpl4-sec tpl4-band"><div class="wrap">
        <div class="tpl4-sec-head"><h2>বিভাগ ও জামাত</h2><a href="#/departments">বিস্তারিত →</a></div>
        <div class="tpl4-depts">${d.depList.map((x) => {
          const own = d.ownClasses(x);
          return `<div class="tpl4-dept"><span class="tpl4-dept-ic">${ICON.book}</span>
            <h3>${esc(x)}</h3><p>${esc(d.depText(x))}</p>
            ${own.length ? `<div class="class-chips">${own.map((c) =>
              `<span class="class-chip">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</span>`).join("")}</div>` : ""}
          </div>`; }).join("")}</div>
      </div></section>
      <section class="tpl4-sec"><div class="wrap tpl4-about">
        <img src="/img/building.webp" alt="মাদ্রাসা ভবন" loading="lazy">
        <div><div class="tpl4-sec-head"><h2>${esc(s.name || "আমাদের সম্পর্কে")}</h2></div>
        <p>${esc(cleanText(s.about) || "আমাদের মাদ্রাসায় আপনাকে স্বাগতম।")}</p>
        <a class="btn tpl4-btn-navy" href="#/about">আরও পড়ুন</a></div>
      </div></section>
      ${d.teachers.length ? `<section class="tpl4-sec tpl4-band"><div class="wrap">
        <div class="tpl4-sec-head"><h2>শিক্ষকবৃন্দ</h2></div>
        <div class="tpl4-teachers">${d.teachers.slice(0, 8).map((t) => `
          <div class="tpl4-teacher">${teacherAva(t, "tpl4-ava")}
          <h3>${esc(t.name)}</h3>${t.designation ? `<p>${esc(t.designation)}</p>` : ""}</div>`).join("")}</div>
      </div></section>` : ""}
      ${moduleOn("gallery") && d.photos.length > 1 ? `<section class="tpl4-sec"><div class="wrap">
        <div class="tpl4-sec-head"><h2>ছবির গ্যালারি</h2><a href="#/gallery">সব ছবি →</a></div>
        <div class="tpl4-gallery">${d.photos.slice(0, 3).map((p) => `
          <figure><img src="${esc(p.src)}" alt="${esc(p.caption || "")}" loading="lazy">
          ${p.caption ? `<figcaption>${esc(p.caption)}</figcaption>` : ""}</figure>`).join("")}</div>
      </div></section>` : ""}
      <section class="tpl4-sec tpl4-band"><div class="wrap">
        <div class="tpl4-sec-head"><h2>দান করুন</h2><a href="#/donate">দানের পেজ →</a></div>
        <div class="tpl4-funds">
          <div><h3>যাকাত</h3><p>যাকাতের অর্থ শরিয়তসম্মত খাতে আলাদা হিসাব রেখে ব্যয় করা হয়।</p></div>
          <div><h3>সদকা / লিল্লাহ</h3><p>সদকা ও লিল্লাহর অর্থ অসহায় ছাত্র ও দ্বীনি কাজে ব্যয় হয়।</p></div>
          <div class="tpl4-bkash"><h3>বিকাশে পাঠান</h3><p>${tplDonateText(s)}</p></div>
        </div>
      </div></section>
      <section class="tpl4-cta"><div class="wrap tpl4-cta-in">
        <div><h2>ভর্তি চলছে</h2><p>${esc(cleanText(s.admission_info) || "অনলাইনে ভর্তি আবেদন করুন, অফিস থেকে যোগাযোগ করা হবে।").slice(0, 160)}</p></div>
        <a class="btn tpl4-btn-gold" href="#/admission">ভর্তি আবেদন করুন</a>
      </div></section>
      ${tplContactRows(s, "tpl4")}`, publicNav("#/"));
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
        <a class="tpl5-pdf" href="#/notices">PDF</a></div>`;
    };
    const principal = d.teachers.find((t) =>
      /মুহতামিম|প্রধান|অধ্যক্ষ|head/i.test(String(t.designation || ""))) || null;
    const principalMsg = cleanText(s.principal_message || "");
    const principalName = cleanText(s.principal_name || "") || (principal && principal.name) || "";
    const principalDesig = cleanText(s.principal_designation || "") ||
      (principal && principal.designation) || "মুহতামিম";
    const principalPhoto = s.principal_photo_data ||
      (principal && principal.photo_data) || (d.photos[1] || d.photos[0]).src;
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
          <div class="tpl5-hero-img"><img src="${esc(d.photos[0].src)}" alt="${esc(d.photos[0].caption || s.name || "")}"></div>
        </div>
        ${d.stats.length ? `<div class="tpl5-stats">${d.stats.map(([n, l]) =>
          `<div class="tpl5-stat"><b>${bnDigits(n)}</b><span>${l}</span></div>`).join("")}</div>` : ""}
      </div>

      ${moduleOn("notices") && d.notices.length ? `<section class="tpl5-sec">
        ${secHead("নোটিশ বোর্ড")}
        ${d.notices.slice(0, 4).map(noticeRow).join("")}
      </section>` : ""}

      ${(principalName && principalMsg) ? `<section class="tpl5-sec">
        ${secHead("মুহতামিমের বার্তা")}
        <div class="tpl5-principal">
          <img src="${esc(principalPhoto)}" alt="${esc(principalName)}" loading="lazy">
          <div>
            <blockquote>${esc(principalMsg)}</blockquote>
            <div class="tpl5-who"><b>${esc(principalName)}</b>
            <span>${esc(principalDesig)}${s.name ? ", " + esc(s.name) : ""}</span></div>
          </div>
        </div>
      </section>` : ""}

      ${d.teachers.length ? `<section class="tpl5-sec">
        ${secHead("শিক্ষকবৃন্দ")}
        <div class="tpl5-teachers">${d.teachers.slice(0, 8).map((t) => `
          <div class="tpl5-teacher">${teacherAva(t, "tpl5-ava")}
          <div><h3>${esc(t.name)}</h3>${t.designation ? `<p>${esc(t.designation)}</p>` : ""}</div></div>`).join("")}
        </div>
      </section>` : ""}

      <section class="tpl5-sec">
        ${secHead("আমাদের সম্পর্কে", s.about ? esc(cleanText(s.about)).slice(0, 160) : "")}
        <div class="tpl5-feats">${feats.map(([path, h, tx]) => `
          <div class="tpl5-feat">${ic(path)}<h3>${h}</h3><p>${tx}</p></div>`).join("")}
        </div>
      </section>

      <section class="tpl5-sec">
        ${secHead("বিভাগ ও জামাত")}
        <div class="tpl5-divs">${d.depList.map((x) => {
          const own = d.ownClasses(x);
          return `<div class="tpl5-div"><h3>${esc(x)}</h3>
            <span class="tpl5-age">${own.length ? own.map((c) =>
              esc(c.name) + (c.section ? " (" + esc(c.section) + ")" : "")).join(", ") : ""}</span>
            <p>${esc(d.depText(x))}</p></div>`; }).join("")}
        </div>
      </section>

      ${moduleOn("gallery") && d.photos.length > 1 ? `<section class="tpl5-sec">
        ${secHead("ছবির গ্যালারি")}
        <div class="tpl5-gal">${d.photos.map((ph) => `
          <figure><img src="${esc(ph.src)}" alt="${esc(ph.caption || "")}" loading="lazy">
          ${ph.caption ? `<figcaption>${esc(ph.caption)}</figcaption>` : ""}</figure>`).join("")}
        </div>
      </section>` : ""}

      <section class="tpl5-sec">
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
      </section>

      ${(s.address || phone || email) ? `<section class="tpl5-sec">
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
    const galleryPhotos = ((site && site.gallery) || [])
      .filter((g) => g.photo_data && !String(g.photo_data).startsWith("data:image/svg"))
      .map((g) => ({ src: g.photo_data, caption: cleanText(g.caption) }));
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
      ${site && site.active === false ? `<div class="wrap">${alertBox("error", "এই প্রতিষ্ঠানের সাইট এখন বন্ধ আছে।")}</div>` : ""}`;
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
        <div class="${p}-teacher">${teacherAva(t, "${p}-ava")}
        <h3>${esc(t.name)}</h3>${t.designation ? `<p>${esc(t.designation)}</p>` : ""}</div>`).join("")}</div></div></section>`;
    return `<section class="${p}-sec ${p}-band"><div class="wrap">${head}
      <div class="${p}-teachers">${d.teachers.slice(0, 8).map((t) => `
        <div class="${p}-teacher">${teacherAva(t, "${p}-ava")}
        <div><h3>${esc(t.name)}</h3>${t.designation ? `<p>${esc(t.designation)}</p>` : ""}</div></div>`).join("")}</div></div></section>`;
  }
  function schGallery(d, p, mode) {
    if (!moduleOn("gallery") || d.photos.length < 2) return "";
    return `<section class="${p}-sec ${mode === "scroll" ? "" : p + "-band"}"><div class="wrap">
      <div class="${p}-sec-head"><h2>ছবির গ্যালারি</h2><a href="#/gallery">সব ছবি →</a></div>
      <div class="${p}-gallery">${d.photos.slice(0, mode === "scroll" ? 8 : 4).map((ph) => `
        <figure><img src="${esc(ph.src)}" alt="${esc(ph.caption || "")}" loading="lazy">
        ${ph.caption ? `<figcaption>${esc(ph.caption)}</figcaption>` : ""}</figure>`).join("")}</div>
    </div></section>`;
  }
  function schPrincipal(d, p) {
    if (!d.principalName && !d.principalText) return "";
    return `<section class="${p}-sec"><div class="wrap ${p}-principal">
      ${d.principalPhoto
        ? `<img class="${p}-ava ${p}-ava-lg teacher-photo" src="${esc(d.principalPhoto)}" alt="" loading="lazy">`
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
      <a class="btn ${p}-btn-ghost" href="#/guardian-login">অভিভাবক অ্যাকাউন্ট</a></span>
    </div></section>${tplContactRows(d.s, p)}`;
  }
  function schHeroBtns(p) {
    return `<div class="${p}-btns">
      <a class="btn ${p}-btn-accent" href="#/admission">ভর্তি আবেদন করুন</a>
      <a class="btn ${p}-btn-ghost" href="#/guardian-login">অভিভাবক অ্যাকাউন্ট</a></div>`;
  }
  // টেমপ্লেট ২: নবজীবন ধাঁচ (ক্লাসিক নীল, বড় হিরো, কার্ড)
  function pageHomeSchool2() {
    const d = schoolHomeData(), s = d.s, p = "sch2";
    shell(`${schAlerts()}
      <section class="sch2-hero ${d.photos.length ? "" : "sch2-hero-plain"}">
        ${d.photos.length ? `<img src="${esc(d.photos[0].src)}" alt="${esc(d.photos[0].caption || s.name || "")}">
        <div class="sch2-hero-shade"></div>` : ""}
        <div class="wrap sch2-hero-in">
          <h1>${esc(heroTitle(s.name || "শিক্ষায় গড়ি আগামীর প্রজন্ম"))}</h1>
          <p>${esc(heroText("মানসম্মত শিক্ষা ও সুন্দর চরিত্র গঠনই আমাদের অঙ্গীকার।").slice(0, 220))}</p>
          ${schHeroBtns(p)}
        </div></section>
      ${d.stats.length ? `<section class="sch2-sec"><div class="wrap">
        <div class="sch2-stats">${d.stats.map(([n, l]) =>
          `<div><strong>${bnDigits(n)}</strong><span>${l}</span></div>`).join("")}</div></div></section>` : ""}
      ${moduleOn("notices") && d.notices.length ? `<section class="sch2-sec sch2-band"><div class="wrap">
        <div class="sch2-sec-head"><h2>নোটিশ বোর্ড</h2><a href="#/notices">সব নোটিশ →</a></div>
        <div class="sch2-notices">${d.notices.slice(0, 4).map((n) => schNoticeRow(n, p)).join("")}</div>
      </div></section>` : ""}
      ${schClasses(d, p, "cards")}
      ${schPrincipal(d, p)}
      <section class="sch2-sec"><div class="wrap sch2-about">
        ${d.photos.length > 1 ? `<img src="${esc(d.photos[1].src)}" alt="${esc(d.photos[1].caption || s.name || "")}" loading="lazy">` : ""}
        <div><div class="sch2-sec-head"><h2>${esc(s.name || "আমাদের সম্পর্কে")}</h2></div>
        <p>${esc(cleanText(s.about) || "আমাদের বিদ্যালয়ে আপনাকে স্বাগতম।")}</p>
        <a class="btn sch2-btn-main" href="#/about">আরও পড়ুন</a></div>
      </div></section>
      ${schTeachers(d, p, "grid")}
      ${schGallery(d, p, "grid")}
      ${schCta(d, p)}`, publicNav("#/"));
  }
  // টেমপ্লেট ৩: সবুজ ছায়া ধাঁচ (মাঝখানে নাম, সবুজ-ক্রিম, সারি-তালিকা)
  function pageHomeSchool3() {
    const d = schoolHomeData(), s = d.s, p = "sch3";
    shell(`${schAlerts()}
      <section class="sch3-hero"><div class="wrap sch3-hero-in">
        <div class="sch3-hero-text">
          <h1>${esc(heroTitle(s.name || "সবুজ ছায়ায় শিক্ষার আলো"))}</h1>
          <p>${esc(heroText("মানসম্মত শিক্ষা ও সুন্দর চরিত্র গঠনই আমাদের অঙ্গীকার।").slice(0, 220))}</p>
          ${schHeroBtns(p)}
          ${d.stats.length ? `<div class="sch3-stats">${d.stats.map(([n, l]) =>
            `<div><strong>${bnDigits(n)}</strong><span>${l}</span></div>`).join("")}</div>` : ""}
        </div>
        ${d.photos.length ? `<figure class="sch3-hero-photo">
          <img src="${esc(d.photos[0].src)}" alt="${esc(d.photos[0].caption || s.name || "")}">
          ${d.photos[0].caption ? `<figcaption>${esc(d.photos[0].caption)}</figcaption>` : ""}</figure>` : ""}
      </div></section>
      ${schPrincipal(d, p)}
      <section class="sch3-sec sch3-band"><div class="wrap sch3-two">
        ${moduleOn("notices") && d.notices.length ? `<div>
          <div class="sch3-sec-head"><h2>নোটিশ বোর্ড</h2><a href="#/notices">সব নোটিশ →</a></div>
          <div class="sch3-notices">${d.notices.slice(0, 4).map((n) => schNoticeRow(n, p)).join("")}</div></div>` : ""}
        <div><div class="sch3-sec-head"><h2>আমাদের সম্পর্কে</h2><a href="#/about">আরও পড়ুন →</a></div>
          <p class="sch3-muted">${esc(cleanText(s.about) || "আমাদের বিদ্যালয়ে আপনাকে স্বাগতম।")}</p></div>
      </div></section>
      ${schClasses(d, p, "list")}
      ${schTeachers(d, p, "list")}
      ${schGallery(d, p, "grid")}
      ${schCta(d, p)}`, publicNav("#/"));
  }
  // টেমপ্লেট ৪: বিদ্যানিকেতন ধাঁচ (টিল, ডান সাইডবারে নোটিশ)
  function pageHomeSchool4() {
    const d = schoolHomeData(), s = d.s, p = "sch4";
    shell(`${schAlerts()}
      <section class="sch4-sec"><div class="wrap sch4-layout">
        <div class="sch4-main">
          ${d.photos.length ? `<figure class="sch4-hero-photo">
            <img src="${esc(d.photos[0].src)}" alt="${esc(d.photos[0].caption || s.name || "")}">
            ${d.photos[0].caption ? `<figcaption>${esc(d.photos[0].caption)}</figcaption>` : ""}</figure>` : ""}
          <h1 class="sch4-title">${esc(heroTitle(s.name || "জ্ঞানই শক্তি, শিক্ষাই মুক্তি"))}</h1>
          <p class="sch4-muted">${esc(cleanText(s.about) || "মানসম্মত শিক্ষা ও সুন্দর চরিত্র গঠনই আমাদের অঙ্গীকার।").slice(0, 260)}</p>
          ${schHeroBtns(p)}
          ${d.stats.length ? `<div class="sch4-stats">${d.stats.map(([n, l]) =>
            `<div><strong>${bnDigits(n)}</strong><span>${l}</span></div>`).join("")}</div>` : ""}
          ${schClasses(d, p, "cards")}
          ${schTeachers(d, p, "grid")}
          ${schGallery(d, p, "grid")}
        </div>
        <aside class="sch4-side">
          ${moduleOn("notices") && d.notices.length ? `<div class="sch4-box">
            <div class="sch4-sec-head"><h2>নোটিশ বোর্ড</h2><a href="#/notices">সব →</a></div>
            ${d.notices.slice(0, 4).map((n) => schNoticeRow(n, p)).join("")}</div>` : ""}
          ${(d.principalName || d.principalText) ? `<div class="sch4-box">
            <div class="sch4-sec-head"><h2>প্রধান শিক্ষকের বাণী</h2></div>
            ${d.principalText ? `<p>${esc(d.principalText)}</p>` : ""}
            ${d.principalName ? `<h3>${esc(d.principalName)}</h3><p class="sch4-muted">${esc(d.principalDesignation)}</p>` : ""}</div>` : ""}
          <div class="sch4-box"><div class="sch4-sec-head"><h2>গুরুত্বপূর্ণ লিংক</h2></div>
            <a class="sch4-link" href="#/admission">অনলাইন ভর্তি আবেদন</a>
            <a class="sch4-link" href="#/guardian-login">অভিভাবক অ্যাকাউন্ট</a>
            <a class="sch4-link" href="#/academic">একাডেমিক তথ্য</a>
            <a class="sch4-link" href="#/files">প্রয়োজনীয় ফাইল</a>
            <a class="sch4-link" href="#/contact">যোগাযোগ</a></div>
          ${(s.address || s.phone || s.email) ? `<div class="sch4-box">
            <div class="sch4-sec-head"><h2>যোগাযোগ</h2></div>
            ${s.address ? `<p><span class="sch4-c-ic">${ICON.pin}</span>${esc(cleanText(s.address))}</p>` : ""}
            ${s.phone ? `<p><span class="sch4-c-ic">${ICON.phone}</span><a href="tel:${esc(String(s.phone).replace(/[^0-9+]/g, ""))}">${esc(s.phone)}</a></p>` : ""}
            ${s.email ? `<p><span class="sch4-c-ic">${ICON.mail}</span><a href="mailto:${esc(s.email)}">${esc(s.email)}</a></p>` : ""}
          </div>` : ""}
        </aside>
      </div></section>
      ${schCta(d, p)}`, publicNav("#/"));
  }
  // টেমপ্লেট ৫: আলোকবর্তিকা ধাঁচ (ইন্ডিগো মিনিমাল, সরু কলাম)
  function pageHomeSchool5() {
    const d = schoolHomeData(), s = d.s, p = "sch5";
    shell(`${schAlerts()}
      <section class="sch5-hero"><div class="wrap">
        <h1>${esc(heroTitle(s.name || "আলোর পথে এগিয়ে চলা"))}</h1>
        <p>${esc(heroText("মানসম্মত শিক্ষা ও সুন্দর চরিত্র গঠনই আমাদের অঙ্গীকার।").slice(0, 220))}</p>
        ${schHeroBtns(p)}
        ${d.photos.length ? `<figure class="sch5-hero-photo">
          <img src="${esc(d.photos[0].src)}" alt="${esc(d.photos[0].caption || s.name || "")}">
          ${d.photos[0].caption ? `<figcaption>${esc(d.photos[0].caption)}</figcaption>` : ""}</figure>` : ""}
      </div></section>
      ${d.stats.length ? `<section class="sch5-statsbar"><div class="wrap sch5-stats">
        ${d.stats.map(([n, l]) => `<div><strong>${bnDigits(n)}</strong><span>${l}</span></div>`).join("")}
      </div></section>` : ""}
      ${moduleOn("notices") && d.notices.length ? `<section class="sch5-sec"><div class="wrap">
        <div class="sch5-sec-head"><h2>নোটিশ বোর্ড</h2><a href="#/notices">সব নোটিশ →</a></div>
        <div class="sch5-notices">${d.notices.slice(0, 4).map((n) => schNoticeRow(n, p)).join("")}</div>
      </div></section>` : ""}
      ${schClasses(d, p, "list")}
      ${schPrincipal(d, p)}
      ${schTeachers(d, p, "list")}
      ${schGallery(d, p, "scroll")}
      ${schCta(d, p)}`, publicNav("#/"));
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
      ${site && site.active === false ? `<div class="wrap">${alertBox("error", school ? "এই প্রতিষ্ঠানের সাইট এখন বন্ধ আছে।" : "এই মাদ্রাসার সাইট এখন বন্ধ আছে।")}</div>` : ""}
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
                <img src="${esc(p.src)}" alt="${esc(p.caption || "")}" ${i ? 'loading="lazy"' : ""}>
              </div>`).join("")}
              <span class="hero-arch-caption" id="hero-caption">${esc(slides[0].caption || "")}</span>
            </div>
            ${slides.length > 1 ? `<div class="hero-dots3">${slides.map((_, i) =>
              `<button type="button" data-slide="${i}" class="${i === 0 ? "on" : ""}" aria-label="ছবি ${bnDigits(i + 1)}"></button>`).join("")}</div>` : ""}
          </div>` : ""}
        </div>
      </section>
      ${moduleOn("notices") ? `<section class="home-sec notice-sec"><div class="wrap">
        ${secHead("ঘোষণা", "সর্বশেষ নোটিশ")}
        ${noticeBoard((site && site.notices) || [], 6)}
        <div class="btn-row" style="justify-content:center"><a class="btn btn-deep" href="#/notices">সব নোটিশ দেখুন</a></div>
      </div></section>` : ""}
      ${depList.length ? `<section class="home-sec band"><div class="wrap">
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
      <section class="home-sec band"><div class="wrap">
        ${secHead("সহযোগিতার হাত", "যে খাতে ইচ্ছা, সেখানেই আপনার দান", "প্রতিটি খাতের হিসাব আলাদাভাবে সংরক্ষণ করা হয়, যাতে আপনার আমানত সঠিক জায়গায় পৌঁছায়।")}
        <div class="carousel" id="fund-carousel">
          ${FUNDS.map(([f, d], i) => `<article class="fund-card">
            <div class="fund-img">
              <img src="${SITE_PHOTOS[i % SITE_PHOTOS.length].src}" alt="${esc(f)}" loading="lazy">
              <span class="fund-chip">${esc(f)}</span></div>
            <div class="fund-body"><h3>${esc(f)}</h3><p>${esc(d)}</p>
            <button class="btn btn-deep fund-btn" type="button" data-fund="${esc(f)}">এখনই দান করুন</button></div>
          </article>`).join("")}
        </div>
        ${donateFormHtml()}
      </div></section>
      <section class="home-sec"><div class="wrap">
        ${secHead("প্রতিদিনের আমল", "ছোট লেখা, বড় উপকার", "দৈনন্দিন জীবনে কাজে লাগার মতো ছোট ছোট উপকারী লেখা।")}
        <div class="carousel" id="article-carousel">
          ${ARTICLES.map(([cat, title, body], i) => `<article class="article-card">
            <div class="article-img"><img src="${SITE_PHOTOS[i % SITE_PHOTOS.length].src}" alt="${esc(title)}" loading="lazy">
              <span class="article-chip">${esc(cat)}</span></div>
            <div class="article-body"><h3>${esc(title)}</h3>
              <p>${esc(body.slice(0, 90))}…</p>
              <button class="article-link" type="button" data-article="${i}">দেখুন →</button></div>
          </article>`).join("")}
        </div>
      </div></section>`}
      <section class="home-sec band-soft"><div class="wrap about-cols">
        ${slides.length ? `<div class="about-photo-wrap">
          <img class="about-photo" src="${esc(school ? slides[0].src : "/img/building.webp")}" alt="${esc(school ? (slides[0].caption || s.name || "") : "মাদ্রাসা ভবন")}">
          <div class="about-badge">${esc(s.name || "")}</div>
        </div>` : ""}
        <div class="about-text">
          ${secHead("আমাদের সম্পর্কে", s.name || "আমাদের সম্পর্কে")}
          <p>${esc(cleanText(s.about) || (school ? "আমাদের বিদ্যালয়ে আপনাকে স্বাগতম।" : "আমাদের মাদ্রাসায় আপনাকে স্বাগতম।"))}</p>
          <a class="btn btn-deep" href="#/about">আরও পড়ুন →</a>
        </div>
      </div></section>
      ${moduleOn("gallery") && slides.length ? `<section class="home-sec"><div class="wrap">
        ${secHead("ছবি গ্যালারি", "আমাদের আঙিনার ঝলক")}
        <div class="home-gallery">${slides.slice(0, 4).map((p) => `
          <figure><img src="${esc(p.src)}" alt="${esc(p.caption || "")}" loading="lazy">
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
    x.fillText(s.name || "মাদ্রাসা", 620, 190);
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
          <h2>মাদ্রাসার ফাইলসমূহ</h2>
          ${files.length ? files.map((f) => `<div class="dl-row">
              <span class="dl-ic">${ICON.file}</span>
              <span class="dl-meta"><strong>${esc(cleanText(f.title))}</strong>
              ${f.category_name ? `<small>${esc(f.category_name)}</small>` : ""}</span>
              <a class="btn plain small" href="${esc(f.file_url)}" download="${esc(f.file_name || f.title)}">${ICON.dl} ডাউনলোড</a>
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
      `<div class="card page-card"><div class="gallery-grid gallery-big">${g.map((p) =>
        `<figure><img src="${esc(p.src)}" alt="${esc(p.caption || "")}" loading="lazy"><figcaption>${esc(p.caption || "")}</figcaption></figure>`).join("")}</div></div>`,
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
          ${s.map_url ? `<iframe title="মানচিত্র" src="${esc(s.map_url)}" loading="lazy"
              referrerpolicy="no-referrer-when-downgrade"></iframe>`
          : `<img src="/img/building.webp" alt="মাদ্রাসা ভবন">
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
        msg.innerHTML = alertBox("ok", "আলহামদুলিল্লাহ, আবেদন জমা হয়েছে। মাদ্রাসা থেকে যোগাযোগ করা হবে ইনশাআল্লাহ।");
      } catch (e) {
        msg.innerHTML = alertBox("error", e.message) +
          `<div class="btn-row"><button class="btn plain" onclick="document.querySelector('#adm-form button').click()">আবার চেষ্টা করুন</button></div>`;
      } finally { btn.disabled = false; btn.textContent = "আবেদন জমা দিন"; }
    });
  }

  // ---------- লগইন ----------
  function loginPage(kind) {
    const titles = { admin: "অ্যাডমিন লগইন", guardian: "অভিভাবক লগইন", super: "সুপার অ্যাডমিন লগইন" };
    shell(`<section class="card" style="max-width:440px;margin:0 auto">
      <h2>${titles[kind]}</h2><div id="login-msg"></div>
      <form id="login-form">
        <label>${kind === "guardian" ? "অভিভাবকের মোবাইল নম্বর" : "ব্যবহারকারীর নাম অথবা মোবাইল নম্বর"}</label>
        <input name="id" required ${kind === "guardian" ? 'inputmode="tel" placeholder="01XXXXXXXXX"' : ""} autocomplete="username">
        <label>পিন</label>
        <input name="pin" type="password" required inputmode="numeric" autocomplete="current-password">
        <div class="btn-row"><button class="btn" type="submit" style="flex:1">লগইন করুন</button></div>
      </form>
      ${kind === "super" ? "" : `<p class="muted" style="margin-top:14px">
        <a href="#" id="forgot-pin">পাসওয়ার্ড ভুলে গেছেন?</a></p>`}
      <p class="muted" style="margin-top:14px"><a href="#/">← ওয়েবসাইটে ফিরে যান</a></p>
      </section>`, publicNav(""));
    document.querySelector("main").classList.add("login-main");
    const form = document.getElementById("login-form");
    const msg = document.getElementById("login-msg");
    form.addEventListener("submit", async (ev) => {
      ev.preventDefault();
      const btn = form.querySelector("button");
      btn.disabled = true; btn.textContent = "লগইন হচ্ছে…"; msg.innerHTML = "";
      try {
        if (kind === "guardian") {
          const r = await API.rpc("login_guardian", { p_slug: API.slug, p_mobile: form.id.value, p_pin: form.pin.value });
          store.guardian = { token: r.token };
          location.hash = "#/guardian";
        } else {
          const r = await API.rpc("login_admin", {
            p_slug: kind === "super" ? "" : API.slug,
            p_username: form.id.value, p_pin: form.pin.value,
          });
          store.admin = r;
          location.hash = r.role === "super_admin" ? "#/super" : "#/admin";
        }
      } catch (e) { msg.innerHTML = loginErrorBox(e.message); }
      finally { btn.disabled = false; btn.textContent = "লগইন করুন"; }
    });
    const forgot = document.getElementById("forgot-pin");
    if (forgot) forgot.onclick = (ev) => {
      ev.preventDefault();
      passwordResetBox(kind, msg);
    };
  }

  // ট্রায়াল শেষের বার্তায় প্যাকেজ কেনার লিংকও থাকবে
  function loginErrorBox(message) {
    if (/ফ্রি ট্রায়ালের মেয়াদ পূর্ণ/.test(message || "")) {
      return `<div class="alert error">${esc(message)}
        <div class="btn-row" style="margin-top:10px">
          <a class="btn" href="https://niche-campus.vercel.app/payment"
            target="_blank" rel="noopener">প্যাকেজ কিনুন</a></div></div>`;
    }
    return alertBox("error", message);
  }

  // পাসওয়ার্ড ভুলে গেলে: username/মোবাইল -> ঢাকা নম্বর -> কোড -> নতুন PIN
  function passwordResetBox(kind, msg) {
    let resetId = null;
    msg.innerHTML = `<div class="card" style="margin:12px 0;padding:14px">
      <strong>পাসওয়ার্ড বদলানো</strong>
      <div id="pr-msg"></div>
      <label>${kind === "guardian" ? "আপনার মোবাইল নম্বর" : "ব্যবহারকারীর নাম অথবা মোবাইল নম্বর"}</label>
      <input id="pr-id" autocomplete="username">
      <div class="btn-row"><button class="btn" id="pr-lookup" type="button">খুঁজুন</button></div>
      <div id="pr-step2" hidden>
        <p class="muted" id="pr-masked"></p>
        <div class="btn-row"><button class="btn" id="pr-send" type="button">এই নম্বরে কোড পাঠান</button></div>
      </div>
      <div id="pr-step3" hidden>
        <label>SMS-এ পাওয়া ৬ সংখ্যার কোড</label>
        <input id="pr-code" inputmode="numeric" autocomplete="one-time-code">
        <label>নতুন PIN (কমপক্ষে ৪ সংখ্যা)</label>
        <input id="pr-pin" type="password" inputmode="numeric" autocomplete="new-password">
        <div class="btn-row"><button class="btn" id="pr-confirm" type="button">PIN বদলে দিন</button></div>
      </div></div>`;
    const prMsg = document.getElementById("pr-msg");
    const busy = (btn, text, fn) => async () => {
      btn.disabled = true; const old = btn.textContent; btn.textContent = text;
      try { await fn(); } catch (e) { prMsg.innerHTML = loginErrorBox(e.message); }
      finally { btn.disabled = false; btn.textContent = old; }
    };
    const lookupBtn = document.getElementById("pr-lookup");
    lookupBtn.onclick = busy(lookupBtn, "খোঁজা হচ্ছে…", async () => {
      const r = await API.rpc("password_reset_lookup", {
        p_slug: API.slug, p_kind: kind,
        p_identifier: document.getElementById("pr-id").value.trim(),
      });
      resetId = r.reset_id;
      document.getElementById("pr-masked").textContent =
        "কোড যাবে এই নম্বরে: " + r.masked_mobile;
      document.getElementById("pr-step2").hidden = false;
      prMsg.innerHTML = "";
    });
    const sendBtn = document.getElementById("pr-send");
    sendBtn.onclick = busy(sendBtn, "পাঠানো হচ্ছে…", async () => {
      await API.rpc("password_reset_send", { p_reset_id: resetId });
      document.getElementById("pr-step3").hidden = false;
      prMsg.innerHTML = alertBox("ok",
        "কোড পাঠানো হয়েছে। SMS পেতে একটু সময় লাগতে পারে, মেয়াদ ১০ মিনিট।");
    });
    const confirmBtn = document.getElementById("pr-confirm");
    confirmBtn.onclick = busy(confirmBtn, "বদলানো হচ্ছে…", async () => {
      await API.rpc("password_reset_confirm", {
        p_reset_id: resetId,
        p_code: document.getElementById("pr-code").value.trim(),
        p_new_pin: document.getElementById("pr-pin").value,
      });
      msg.innerHTML = alertBox("ok",
        "PIN বদলে গেছে। এবার নতুন PIN দিয়ে লগইন করুন।");
    });
  }

  async function logout(kind) {
    const s = kind === "guardian" ? store.guardian : store.admin;
    if (s && s.token) { try { await API.rpc("logout", { p_token: s.token }); } catch (_) {} }
    if (kind === "guardian") store.guardian = null;
    else { store.admin = null; subStatusCache = null;
      try { sessionStorage.removeItem("pa_admin_renew_order"); } catch (_) {} }
    location.hash = "#/";
  }

  // ---------- অভিভাবক পোর্টাল (সন্তান + হাজিরা + ফি) ----------
  async function pageGuardian() {
    if (!store.guardian) { location.hash = "#/guardian-login"; return; }
    shell(`<div class="spinner">লোড হচ্ছে…</div>`, null, true);
    try {
      const children = await API.rpc("guardian_children", { p_token: store.guardian.token });
      shell(`
        <section class="card"><h2>আমার সন্তান</h2>
        ${children.length ? children.map((c) => `
          <div style="display:flex;gap:14px;align-items:center;padding:10px 0;border-bottom:1px dashed var(--line)">
            ${c.photo_data ? `<img class="avatar" src="${esc(c.photo_data)}" alt="">` : `<div class="avatar"></div>`}
            <div><div class="name-font" style="font-size:1.15rem">${esc(c.name)}</div>
            <div class="muted">জামাত: ${esc(c.class_name || "—")} · আইডি: ${esc(c.student_code)}</div></div>
          </div>
          <div id="g-child-${c.id}"></div>`).join("")
          : `<p class="muted">কোনো ছাত্র পাওয়া যায়নি। মাদ্রাসায় যোগাযোগ করুন।</p>`}
        <div class="btn-row"><button class="btn plain" id="g-logout">লগআউট</button></div>
        </section>
        <div id="g-extra"></div>`, null, true);
      document.getElementById("g-logout").onclick = () => logout("guardian");
      for (const c of children) guardianChildSections(c);
      guardianExtraSections();
    } catch (e) {
      store.guardian = null;
      shell(`<section class="card">${alertBox("error", e.message)}
        <div class="btn-row"><a class="btn" href="#/guardian-login">আবার লগইন করুন</a></div></section>`, null, true);
    }
  }

  async function guardianChildSections(c) {
    const box = document.getElementById("g-child-" + c.id);
    if (!box) return;
    let html = "";
    if (moduleOn("attendance")) {
      html += `<div class="sub-box"><h3>হাজিরা</h3>
        <label>মাস</label><input type="month" id="g-att-month-${c.id}" value="${monthStr()}">
        <div id="g-att-${c.id}"><div class="spinner">লোড হচ্ছে…</div></div></div>`;
    }
    if (moduleOn("fees")) {
      html += `<div class="sub-box"><h3>ফি ও বকেয়া</h3>
        <div id="g-fees-${c.id}"><div class="spinner">লোড হচ্ছে…</div></div></div>`;
    }
    if (moduleOn("exams")) {
      html += `<div class="sub-box"><h3>পরীক্ষার ফলাফল</h3>
        <div id="g-results-${c.id}"><div class="spinner">লোড হচ্ছে…</div></div></div>`;
    }
    if (moduleOn("routine")) {
      html += `<div class="sub-box"><h3>ক্লাস রুটিন</h3>
        <div id="g-routine-${c.id}"><div class="spinner">লোড হচ্ছে…</div></div></div>`;
    }
    if (moduleOn("bkash")) {
      const bk = settings().bkash_number;
      html += `<div class="sub-box"><h3>বিকাশে ফি দিন</h3>
        ${bk ? `<p class="muted" style="margin:0 0 8px"><strong>${esc(bk)}</strong> নম্বরে বিকাশে টাকা পাঠিয়ে
          Transaction ID ও স্ক্রিনশট এখানে জমা দিন। মাদ্রাসা যাচাই করে অনুমোদন করলে ফি পরিশোধ ধরা হবে।</p>`
          : `<p class="muted" style="margin:0 0 8px">মাদ্রাসার বিকাশ নম্বর এখনো দেওয়া হয়নি। অফিসে যোগাযোগ করুন।</p>`}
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
        <div id="g-bk-${c.id}" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div></div>`;
    }
    if (moduleOn("leave")) {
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
        <div id="g-leave-${c.id}" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div></div>`;
    }
    box.innerHTML = html;
    const loadAtt = async () => {
      const el = document.getElementById("g-att-" + c.id);
      if (!el) return;
      el.innerHTML = `<div class="spinner">লোড হচ্ছে…</div>`;
      try {
        const r = await API.rpc("guardian_attendance", {
          p_token: store.guardian.token, p_student_id: c.id,
          p_month: document.getElementById("g-att-month-" + c.id).value || monthStr() });
        el.innerHTML = `
          <div class="stat-grid">
            <div class="stat"><strong>${r.present}</strong><span>উপস্থিত</span></div>
            <div class="stat"><strong>${r.absent}</strong><span>অনুপস্থিত</span></div>
            <div class="stat"><strong>${r.leave}</strong><span>ছুটি</span></div>
          </div>
          ${r.recent.length ? `<p class="muted" style="margin:10px 0 4px">সাম্প্রতিক দিনগুলো:</p>
          <div>${r.recent.map((d) => `<span class="badge ${d.status === "present" ? "" : d.status === "absent" ? "off" : "warn"}" style="margin:2px">${bnDate(d.date)} — ${ATT[d.status] || d.status}</span>`).join("")}</div>`
          : `<p class="muted">এখনো হাজিরা দেওয়া হয়নি।</p>`}`;
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    };
    if (moduleOn("attendance")) {
      document.getElementById("g-att-month-" + c.id).onchange = loadAtt;
      loadAtt();
    }
    if (moduleOn("fees")) {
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
          </div>
          ${r.payments.length ? `<p class="muted" style="margin:12px 0 4px">পরিশোধের ইতিহাস:</p>
          <div class="table-scroll"><table class="list">
            <thead><tr><th>তারিখ</th><th>খাত</th><th>পরিমাণ</th><th>রসিদ</th></tr></thead>
            <tbody>${r.payments.map((p) => `<tr><td>${bnDate(p.paid_on)}</td><td>${esc(p.title)}<br><span class="muted">${METHOD[p.method] || p.method}</span></td><td>${taka(p.amount)}</td><td>${esc(p.receipt_no || "—")}</td></tr>`).join("")}</tbody>
          </table></div>` : `<p class="muted">এখনো কোনো পরিশোধ হয়নি।</p>`}`;
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    }
    if (moduleOn("exams")) {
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
    if (moduleOn("routine")) {
      const el = document.getElementById("g-routine-" + c.id);
      try {
        const r = await API.rpc("guardian_routine",
          { p_token: store.guardian.token, p_student_id: c.id });
        el.innerHTML = (r.class_name ? `<p class="muted" style="margin:0 0 8px">জামাত: ${esc(r.class_name)}</p>` : "") +
          (r.entries.length ? routineTableHtml(r.entries, false)
            : `<p class="muted">রুটিন এখনো বানানো হয়নি।</p>`);
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    }
    if (moduleOn("bkash")) {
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
              ${b.decision_note ? `<br>মাদ্রাসার মন্তব্য: ${esc(b.decision_note)}` : ""}</div>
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
          msg.innerHTML = alertBox("ok", "জমা হয়েছে। মাদ্রাসা যাচাই করে অনুমোদন করলে এখানেই দেখতে পাবেন।");
          loadBkash();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "জমা দিন"; }
      };
      loadBkash();
    }
    if (moduleOn("leave")) {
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
              ${l.decision_note ? `<br>মুহতামিমের মন্তব্য: ${esc(l.decision_note)}` : ""}</div>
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
          msg.innerHTML = alertBox("ok", "ছুটির আবেদন জমা হয়েছে। মুহতামিমের সিদ্ধান্ত এখানেই দেখতে পাবেন।");
          loadLeave();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "আবেদন জমা দিন"; }
      };
      loadLeave();
    }
  }

  // অভিভাবক: নোটিশ ও ফাইল ডাউনলোড (সবার জন্য একবার)
  async function guardianExtraSections() {
    const box = document.getElementById("g-extra");
    if (!box) return;
    let html = "";
    if (moduleOn("notices")) {
      html += `<section class="card"><h2>নোটিশ</h2>
        <div id="g-notices"><div class="spinner">লোড হচ্ছে…</div></div></section>`;
    }
    if (moduleOn("files")) {
      html += `<section class="card"><h2>ফাইল ও পিডিএফ</h2>
        <div id="g-files"><div class="spinner">লোড হচ্ছে…</div></div></section>`;
    }
    box.innerHTML = html;
    if (moduleOn("notices")) {
      const el = document.getElementById("g-notices");
      try {
        const list = await API.rpc("guardian_notices", { p_token: store.guardian.token });
        el.innerHTML = list.length ? list.map((n) => `<div class="notice-item">
          <h3>${esc(n.title)}</h3><div class="muted">${bnDate(n.notice_date)}</div>
          <p>${esc(n.body || "")}</p></div>`).join("")
          : `<p class="muted">এখন কোনো নোটিশ নেই।</p>`;
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    }
    if (moduleOn("files")) {
      const el = document.getElementById("g-files");
      try {
        const list = await API.rpc("guardian_files", { p_token: store.guardian.token });
        el.innerHTML = list.length ? list.map((f) => `<div class="notice-item file-row">
          <span><span class="name-font">${esc(f.title)}</span>
          ${f.category_name ? `<br><span class="muted">${esc(f.category_name)}</span>` : ""}</span>
          <a class="btn plain small" href="${esc(f.file_url)}" download="${esc(f.file_name || f.title)}">ডাউনলোড</a>
          </div>`).join("")
          : `<p class="muted">এখন কোনো ফাইল নেই।</p>`;
      } catch (e) { el.innerHTML = alertBox("error", e.message); }
    }
  }

  // ---------- অ্যাডমিন ----------
  const ADMIN_MENU = [
    ["students", "ছাত্র", true], ["applications", "ভর্তি আবেদন", true],
    ["classes", "জামাত / ক্লাস", true], ["settings", "সেটিংস", true],
    ["sajan", "ওয়েবসাইট সাজান", true],
    ["attendance", "হাজিরা", true], ["fees", "ফি ও রসিদ", true],
    ["donors", "দাতা ও যাকাত", true], ["accounts", "আয়-ব্যয়", true],
    ["exams", "পরীক্ষা ও ফলাফল", true], ["routine", "রুটিন", true],
    ["leave", "ছুটির আবেদন", true], ["files", "ফাইল / পিডিএফ", true],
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
    small:  { name: "ছোট",   limit: "২০০ শিক্ষার্থী পর্যন্ত",   monthly: 590,  yearly: 5300 },
    medium: { name: "মাঝারি", limit: "৭০০ শিক্ষার্থী পর্যন্ত",   monthly: 890,  yearly: 7500 },
    large:  { name: "বড়",    limit: "৭০০-এর বেশি শিক্ষার্থী", monthly: 1390, yearly: 10800 },
  };
  const SUB_PRODUCTS = {
    website: "শুধু ওয়েবসাইট",
    app: "শুধু অ্যাপ",
    both: "ওয়েবসাইট + অ্যাপ (দুটোই)",
  };
  function isInstitutionAdmin() {
    return !!(store.admin && store.admin.role === "muhtamim");
  }
  // বিকাশ নম্বর: config.js-এর paymentBkashNumber এক জায়গা থেকে আসে।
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
        now - subStatusCache.at < 60000) return subStatusCache.promise;
    const promise = API.rpc("admin_subscription_status", { p_token: tok })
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
    const badge = st.expired ? `<span class="badge off">মেয়াদ শেষ</span>`
      : st.warn ? `<span class="badge warn">মেয়াদ শেষের কাছাকাছি</span>`
      : `<span class="badge">সাবস্ক্রিপশন চালু</span>`;
    const alert = st.expired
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
      </div>
      <div class="btn-row">
        ${onPage
          ? `<a class="btn" href="#renew-box">রিনিউ করুন</a>`
          : `<a class="btn" href="#/admin/subscription">রিনিউ করুন</a>`}
      </div>
    </section>`;
  }
  // অন্য অ্যাডমিন পেজের উপরে শুধু সতর্ক ব্যানার (৭ দিন বা কম / মেয়াদ শেষ)
  async function loadSubscriptionBanner() {
    if (!isInstitutionAdmin()) return;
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
    shell(`<div class="admin-wrap">
      <aside class="side-nav">
        <div style="padding:8px 12px"><strong class="name-font">${esc(a.display_name || a.role)}</strong>
        <div class="muted" style="font-size:.85rem">${{ muhtamim: "মুহতামিম", accountant: "হিসাবরক্ষক", teacher: "শিক্ষক" }[a.role] || a.role}</div></div>
        ${ADMIN_MENU.filter(([k, t, ready, mod]) => moduleOn(mod || k) &&
          ((k !== "subscription" && k !== "sajan") || isInstitutionAdmin())).map(([k, t, ready]) => ready
          ? `<a href="#/admin/${k}" class="${k === active ? "active" : ""}">${t}</a>`
          : `<span class="soon">${t}<span class="soon-tag">পরের ধাপে</span></span>`).join("")}
        <a href="#" id="a-logout">লগআউট</a>
      </aside>
      <div>${active !== "subscription" && isInstitutionAdmin()
        ? `<div id="sub-banner-slot"></div>` : ""}${body}</div></div>`, null, true);
    document.getElementById("a-logout").onclick = (e) => { e.preventDefault(); logout("admin"); };
    if (active !== "subscription" && isInstitutionAdmin()) loadSubscriptionBanner();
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
  async function pageAdminSubscription() {
    if (!adminGuard()) return;
    // শিক্ষক/হিসাবরক্ষক সরাসরি ঠিকানা লিখলেও কার্ড/RPC কিছুই নয় —
    // নীরবে ছাত্র পেজে ফেরত (প্যানেলে এই অংশের কোনো চিহ্ন থাকবে না)
    if (!isInstitutionAdmin()) { location.hash = "#/admin/students"; return; }
    adminShell("subscription", `<div class="spinner">লোড হচ্ছে…</div>`);
    let status = null, statusErr = null;
    try { status = await fetchSubscriptionStatus(true); }
    catch (e) { statusErr = e; }
    if (!isInstitutionAdmin()) return; // লোডের মধ্যে লগআউট/ভূমিকা বদল
    const bk = paymentBkash();
    const pkgBtns = Object.entries(SUB_PACKAGES).map(([k, p]) => `
      <button type="button" class="renew-opt" data-sub-package="${k}" aria-pressed="false">
        <strong>${p.name} প্যাকেজ</strong>
        <span>${p.limit}</span>
        <span>মাসিক ${taka(p.monthly)} · বার্ষিক ${taka(p.yearly)}</span>
      </button>`).join("");
    const prodBtns = Object.entries(SUB_PRODUCTS).map(([k, t]) => `
      <button type="button" class="renew-opt" data-sub-product="${k}" aria-pressed="false">
        <strong>${t}</strong>
      </button>`).join("");
    adminShell("subscription", `
      <div id="sub-card-slot">${status
        ? subscriptionCardHtml(status, true)
        : `<section class="card sub-card"><h2>সাবস্ক্রিপশন</h2>
           ${alertBox("error", "সাবস্ক্রিপশনের তথ্য এখন আসছে না" +
             (statusErr ? " — " + statusErr.message : "") +
             "। কিছুক্ষণ পরে আবার চেষ্টা করুন।")}
           <div class="btn-row"><button class="btn plain" id="sub-retry">আবার চেষ্টা করুন</button></div>
           </section>`}</div>
      <section class="card" id="renew-box">
        <h2>সাবস্ক্রিপশন রিনিউ</h2>
        <p class="muted">প্যাকেজ, মেয়াদ ও পণ্য বেছে অর্ডার তৈরি করুন, তারপর বিকাশে
          টাকা পাঠিয়ে ট্রানজেকশন আইডি জমা দিন। লগইন থাকায় আপনার প্রতিষ্ঠান
          নিজে থেকেই চেনা হবে — আলাদা আইডি বসাতে হবে না।</p>
        ${bk.ready ? "" : alertBox("info",
          "বিকাশ নম্বর শীঘ্রই জানানো হবে — নম্বর বসানো হলেই এখান থেকে রিনিউ করা যাবে।")}
        <div id="renew-msg"></div>
        <h3>১. প্যাকেজ বেছে নিন</h3>
        <div class="renew-options">${pkgBtns}</div>
        <h3>২. মেয়াদ</h3>
        <div class="seg sub-seg" role="group" aria-label="মেয়াদ">
          <button type="button" data-sub-billing="monthly">মাসিক</button>
          <button type="button" data-sub-billing="yearly">বার্ষিক</button>
        </div>
        <h3>৩. পণ্য</h3>
        <div class="renew-options">${prodBtns}</div>
        <div class="sub-summary" id="renew-summary"></div>
        <div class="btn-row">
          <button class="btn" id="renew-create" ${bk.ready ? "" : "disabled"}>অর্ডার তৈরি করুন</button>
          <span class="muted" id="renew-lock-note" hidden>অর্ডার তৈরি হয়ে গেছে — বাছাই বদলাতে নিচে "নতুন অর্ডার শুরু করুন" চাপুন।</span>
        </div>
        <div id="renew-step2" hidden>
          <h3>৪. বিকাশে টাকা পাঠান</h3>
          <p>অর্ডার কোড: <strong dir="ltr" id="renew-order-code">—</strong>
            <span class="muted">(নিজের কাছে রেখে দিন)</span></p>
          <div class="sub-grid">
            <div class="sub-stat"><span>বিকাশ নম্বর</span>
              <strong dir="ltr" id="renew-bkash-number">${esc(bk.number)}</strong>
              <button type="button" class="btn plain small" id="renew-copy-number">নম্বর কপি করুন</button></div>
            <div class="sub-stat"><span>পরিমাণ</span>
              <strong id="renew-amount">—</strong>
              <button type="button" class="btn plain small" id="renew-copy-amount">পরিমাণ কপি করুন</button></div>
          </div>
          <p class="muted">উপরের নম্বরে ঠিক <strong id="renew-amount-inline">—</strong>
            টাকা পাঠান। কম বা বেশি পাঠালে পেমেন্ট মেলাতে দেরি হতে পারে।</p>
          <h3>৫. পাঠানো নম্বর ও ট্রানজেকশন আইডি জমা দিন</h3>
          <p class="muted">যে নম্বর থেকে টাকা পাঠিয়েছেন সেই নম্বর, TrxID ও
            পরিমাণ — তিনটাই SMS-এর সঙ্গে মিললেই পেমেন্ট যাচাই হবে।</p>
          <div id="renew-trx-msg"></div>
          <form id="renew-trx-form">
            <label>যে নম্বর থেকে টাকা পাঠিয়েছেন</label>
            <input id="renew-sender" type="tel" inputmode="numeric" dir="ltr"
              autocomplete="tel" placeholder="01XXXXXXXXX" required>
            <label>বিকাশের ট্রানজেকশন আইডি (TrxID)</label>
            <input id="renew-trx" dir="ltr" autocomplete="off"
              placeholder="যেমন: ABC123XYZ" required>
            <div class="btn-row">
              <button class="btn" type="submit" id="renew-trx-btn">নম্বর ও ট্রানজেকশন আইডি জমা দিন</button>
              <button class="btn plain" type="button" id="renew-reset">নতুন অর্ডার শুরু করুন</button>
            </div>
          </form>
          <div id="renew-status" hidden></div>
          <div class="btn-row">
            <button class="btn plain" type="button" id="renew-recheck" hidden>অবস্থা আবার চেক করুন</button>
          </div>
        </div>
      </section>`);
    const retry = document.getElementById("sub-retry");
    if (retry) retry.onclick = () => pageAdminSubscription();

    // ----- রিনিউ ফ্লোর অবস্থা -----
    const selected = { package: "medium", billing: "yearly", product: "both" };
    let order = null; // { order_id, order_code, amount }
    let trxSubmitted = false;
    let pollTimer = null, pollCount = 0;
    const $ = (id) => document.getElementById(id);
    const expectedAmount = () => SUB_PACKAGES[selected.package][selected.billing];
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
      $("renew-summary").innerHTML =
        `<span>${esc(SUB_PACKAGES[selected.package].name)} প্যাকেজ</span>` +
        `<span>${selected.billing === "yearly" ? "বার্ষিক" : "মাসিক"}</span>` +
        `<span>${esc(SUB_PRODUCTS[selected.product])}</span>` +
        `<strong>মোট ${taka(expectedAmount())}</strong>`;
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
    function lockSelection(lock) {
      document.querySelectorAll("[data-sub-package],[data-sub-product],[data-sub-billing]")
        .forEach((b) => { b.disabled = lock; });
      $("renew-create").disabled = lock || !bk.ready;
      $("renew-lock-note").hidden = !lock;
    }
    function saveOrder() {
      try { sessionStorage.setItem("pa_admin_renew_order", JSON.stringify({
        order, selected, trxSubmitted,
        public_code: (status && status.public_code) || "",
      })); } catch (_) {}
    }
    function showOrderSteps() {
      $("renew-step2").hidden = false;
      $("renew-order-code").textContent = order.order_code || "—";
      $("renew-amount").textContent = taka(order.amount);
      $("renew-amount-inline").textContent = taka(order.amount);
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
    $("renew-copy-number").onclick = (e) => copyText(bk.number, e.currentTarget);
    $("renew-copy-amount").onclick = (e) => { if (order) copyText(String(order.amount), e.currentTarget); };

    // ধাপ: অর্ডার তৈরি (লগইন টোকেনেই প্রতিষ্ঠান চেনা)
    $("renew-create").onclick = async (e) => {
      if (!bk.ready || order || !isInstitutionAdmin()) return;
      const btn = e.currentTarget, msg = $("renew-msg");
      btn.disabled = true; btn.textContent = "অর্ডার তৈরি হচ্ছে…"; msg.innerHTML = "";
      try {
        const r = await API.rpc("admin_payment_create_order", {
          p_token: store.admin.token,
          p_package: selected.package,
          p_billing: selected.billing,
          p_product: selected.product,
        });
        const oid = r && (r.order_id ?? r.id);
        if (oid === null || oid === undefined || oid === "")
          throw new Error("অর্ডার তৈরি হয়নি। আবার চেষ্টা করুন।");
        order = { order_id: oid, order_code: (r && r.order_code) || "",
          amount: (r && r.amount != null) ? Number(r.amount) : expectedAmount() };
        trxSubmitted = false;
        saveOrder(); lockSelection(true); showOrderSteps();
        btn.textContent = "অর্ডার তৈরি হয়েছে";
        $("renew-step2").scrollIntoView({ behavior: "smooth", block: "start" });
      } catch (err) {
        msg.innerHTML = alertBox("error", err.message);
        btn.disabled = false; btn.textContent = "অর্ডার তৈরি করুন";
      }
    };

    // অবস্থা: সফল দাবি শুধু সার্ভার মিল/অনুমোদন বললেই
    const PAY_OK = ["approved", "matched", "paid", "success", "successful",
      "verified", "confirmed", "completed"];
    const PAY_BAD = ["amount_mismatch", "sender_mismatch", "mismatch",
      "rejected", "failed",
      "invalid", "expired", "cancelled", "canceled", "duplicate"];
    function stopPoll() { if (pollTimer) { clearInterval(pollTimer); pollTimer = null; } }
    function startPoll() {
      stopPoll(); pollCount = 0;
      pollTimer = setInterval(() => {
        pollCount++;
        if (pollCount > 15 || !order || !$("renew-status")) { stopPoll(); return; }
        checkStatus(true);
      }, 20000);
    }
    async function refreshCard() {
      try {
        const d = await fetchSubscriptionStatus(true);
        const slot = $("sub-card-slot");
        if (d && slot) slot.innerHTML = subscriptionCardHtml(d, true);
      } catch (_) { /* কার্ড আগেরটাই থাকবে */ }
    }
    function showStatus(rawStatus, message) {
      const s = String(rawStatus || "").toLowerCase();
      const box = $("renew-status");
      if (!box) return;
      box.hidden = false;
      $("renew-recheck").hidden = true;
      if (PAY_OK.includes(s)) {
        stopPoll();
        box.innerHTML = alertBox("ok", message ||
          "পেমেন্ট মিলে গেছে। মেয়াদ বাড়ানো হলে উপরের সাবস্ক্রিপশন কার্ডে নতুন তারিখ দেখা যাবে। অর্ডার কোডটি নিজের কাছে রেখে দিন।");
        $("renew-trx").disabled = true;
        $("renew-sender").disabled = true;
        $("renew-trx-btn").disabled = true;
        refreshCard();
      } else if (PAY_BAD.includes(s)) {
        stopPoll();
        box.innerHTML = alertBox("error", message ||
          "পেমেন্ট মেলানো যায়নি — পাঠানো নম্বর, পরিমাণ বা ট্রানজেকশন আইডিতে ভুল থাকতে পারে। ঠিক করে আবার জমা দিন। টাকা পাঠিয়ে থাকলে অর্ডার কোড, পাঠানো নম্বর ও ট্রানজেকশন আইডি জানালে যাচাই করে দেওয়া হবে।");
        $("renew-trx").disabled = false;
        $("renew-sender").disabled = false;
        $("renew-trx-btn").disabled = false;
      } else {
        box.innerHTML = alertBox("info", message ||
          "ট্রানজেকশন আইডি পেয়েছি, যাচাই চলছে। কিছুক্ষণ অপেক্ষা করুন — সাধারণত অল্প সময়েই মিলে যায়। তারপর আবার চেক করুন।");
        $("renew-recheck").hidden = false;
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
          r && (r.message_bn || r.message));
      } catch (_) {
        if (!silent) {
          const box = $("renew-status");
          if (box) { box.hidden = false;
            box.innerHTML = alertBox("info",
              "এই মুহূর্তে অর্ডারের অবস্থা জানা যাচ্ছে না। কিছুক্ষণ পরে আবার চেক করুন। টাকা পাঠিয়ে থাকলে অর্ডার কোড ও ট্রানজেকশন আইডি নিজের কাছে রাখুন।"); }
          if (btn) btn.hidden = false;
        }
      } finally {
        if (!silent && btn) { btn.disabled = false; btn.textContent = "অবস্থা আবার চেক করুন"; }
      }
    }
    $("renew-recheck").onclick = () => checkStatus(false);

    // ধাপ: ট্রানজেকশন আইডি জমা
    $("renew-trx-form").onsubmit = async (ev) => {
      ev.preventDefault();
      if (!order) return;
      let sender = $("renew-sender").value
        .replace(/[০-৯]/g, (d) => "০১২৩৪৫৬৭৮৯".indexOf(d))
        .replace(/[\s-]/g, "");
      if (sender.indexOf("+880") === 0) sender = "0" + sender.slice(4);
      else if (sender.indexOf("880") === 0 && sender.length === 13)
        sender = "0" + sender.slice(3);
      const trx = $("renew-trx").value.replace(/\s/g, "").toUpperCase();
      const msg = $("renew-trx-msg");
      if (!/^01[0-9]{9}$/.test(sender)) {
        msg.innerHTML = alertBox("error",
          "যে নম্বর থেকে টাকা পাঠিয়েছেন সেই সঠিক মোবাইল নম্বর দিন — 01 দিয়ে শুরু, ১১ সংখ্যা।");
        return;
      }
      if (!/^[A-Z0-9]{6,20}$/.test(trx)) {
        msg.innerHTML = alertBox("error",
          "ট্রানজেকশন আইডি ঠিকমতো লিখুন — বিকাশের SMS-এ থাকা আইডিটি হুবহু বসান।");
        return;
      }
      const btn = $("renew-trx-btn");
      btn.disabled = true; btn.textContent = "জমা দেওয়া হচ্ছে…"; msg.innerHTML = "";
      try {
        const r = await API.rpc("payment_submit_trx",
          { p_order_id: order.order_id, p_trx_id: trx,
            p_sender_number: sender });
        trxSubmitted = true; saveOrder();
        btn.textContent = "নম্বর ও ট্রানজেকশন আইডি জমা দিন";
        const st = typeof r === "string" ? r : (r && r.status);
        if (st) showStatus(st, r && (r.message_bn || r.message));
        else checkStatus(true);
      } catch (err) {
        msg.innerHTML = alertBox("error", err.message);
        btn.disabled = false;
        btn.textContent = "নম্বর ও ট্রানজেকশন আইডি জমা দিন";
      }
    };

    $("renew-reset").onclick = () => {
      stopPoll(); order = null; trxSubmitted = false;
      try { sessionStorage.removeItem("pa_admin_renew_order"); } catch (_) {}
      lockSelection(false);
      $("renew-step2").hidden = true;
      $("renew-status").hidden = true;
      $("renew-trx").value = "";
      $("renew-trx").disabled = false;
      $("renew-sender").value = "";
      $("renew-sender").disabled = false;
      $("renew-trx-btn").disabled = false;
      $("renew-create").textContent = "অর্ডার তৈরি করুন";
      renderSelection();
      $("renew-box").scrollIntoView({ behavior: "smooth", block: "start" });
    };

    renderSelection();
    // পেজ রিফ্রেশ হলেও একই প্রতিষ্ঠানের আগের অর্ডার ফিরিয়ে আনা
    try {
      const saved = JSON.parse(sessionStorage.getItem("pa_admin_renew_order") || "null");
      if (saved && saved.order && saved.order.order_id != null && bk.ready &&
          (!saved.public_code || !status || !status.public_code ||
           saved.public_code === status.public_code)) {
        if (SUB_PACKAGES[saved.selected.package]) selected.package = saved.selected.package;
        if (["monthly", "yearly"].includes(saved.selected.billing))
          selected.billing = saved.selected.billing;
        if (SUB_PRODUCTS[saved.selected.product]) selected.product = saved.selected.product;
        order = saved.order;
        trxSubmitted = !!saved.trxSubmitted;
        renderSelection(); lockSelection(true);
        $("renew-create").textContent = "অর্ডার তৈরি হয়েছে";
        showOrderSteps();
        if (trxSubmitted) { showStatus("submitted", ""); checkStatus(true); }
      }
    } catch (_) {}
  }

  async function pageAdminStudents() {
    if (!adminGuard()) return;
    adminShell("students", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const [students, classes] = await Promise.all([
        API.rpc("admin_list_students", { p_token: store.admin.token, p_search: "" }),
        API.rpc("admin_list_classes", { p_token: store.admin.token }),
      ]);
      adminShell("students", `<section class="card">
        <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:10px">
          <h2 style="margin:0">ছাত্র (${students.length})</h2>
          <button class="btn" id="add-student">+ নতুন ছাত্র</button>
        </div>
        <label>খুঁজুন (নাম / আইডি / মোবাইল)</label>
        <input id="stu-search" placeholder="লিখুন…">
        <div class="table-scroll" style="margin-top:12px"><table class="list">
          <thead><tr><th>ছবি</th><th>নাম</th><th>জামাত</th><th>অভিভাবকের মোবাইল</th><th>পিন</th><th></th></tr></thead>
          <tbody id="stu-body"></tbody></table></div>
        <div id="stu-msg"></div></section>`);
      const body = document.getElementById("stu-body");
      const render = (list) => {
        body.innerHTML = list.length ? list.map((st) => `<tr>
          <td>${st.photo_data ? `<img class="avatar" src="${esc(st.photo_data)}" alt="">` : `<div class="avatar"></div>`}</td>
          <td><span class="name-font">${esc(st.name)}</span><br><span class="muted">আইডি: ${esc(st.student_code)}${st.roll_no ? " · রোল: " + esc(st.roll_no) : ""}</span></td>
          <td>${esc(st.class_name || "—")}</td><td>${esc(st.guardian_mobile)}</td>
          <td>${st.has_pin ? `<span class="badge">আছে</span>` : `<span class="badge warn">নেই</span>`}</td>
          <td style="white-space:nowrap">${moduleOn("id_card") ? `<button class="btn plain small" data-idcard="${st.id}">ID কার্ড</button>` : ""}
          <button class="btn plain small" data-edit="${st.id}">সম্পাদনা</button>
          ${store.admin.role === "muhtamim" ? `<button class="btn danger small" data-del="${st.id}">মুছুন</button>` : ""}</td></tr>`).join("")
          : `<tr><td colspan="6" class="muted">কোনো ছাত্র নেই।</td></tr>`;
        body.querySelectorAll("[data-edit]").forEach((b) => b.onclick = () =>
          studentModal(students.find((x) => x.id === b.dataset.edit), classes));
        body.querySelectorAll("[data-idcard]").forEach((b) => b.onclick = () =>
          idCardModal(students.find((x) => x.id === b.dataset.idcard)));
        body.querySelectorAll("[data-del]").forEach((b) => b.onclick = async () => {
          const st = students.find((x) => x.id === b.dataset.del);
          if (!confirm(`"${st.name}"-কে মুছে ফেলবেন? এটা ফেরত আনা যাবে না।`)) return;
          try {
            await API.rpc("admin_delete_student", { p_token: store.admin.token, p_id: st.id });
            pageAdminStudents();
          } catch (e) { document.getElementById("stu-msg").innerHTML = alertBox("error", e.message); }
        });
      };
      render(students);
      document.getElementById("add-student").onclick = () => studentModal(null, classes);
      let t;
      document.getElementById("stu-search").oninput = (e) => {
        clearTimeout(t);
        t = setTimeout(async () => {
          try { render(await API.rpc("admin_list_students", { p_token: store.admin.token, p_search: e.target.value.trim() })); }
          catch (err) { document.getElementById("stu-msg").innerHTML = alertBox("error", err.message); }
        }, 350);
      };
    } catch (e) { adminError(e); }
  }

  function studentModal(st, classes) {
    const isNew = !st; st = st || {};
    const back = document.createElement("div");
    back.className = "modal-back";
    back.innerHTML = `<div class="modal"><h2>${isNew ? "নতুন ছাত্র" : "ছাত্র সম্পাদনা"}</h2>
      <div id="sm-msg"></div><form id="sm-form">
      <div style="display:flex;gap:14px;align-items:flex-start">
        <img class="photo-preview" id="sm-photo-img" src="${esc(st.photo_data || "")}" alt="">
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
        <div><label>অভিভাবকের পিন ${isNew ? "" : "(বদলাতে চাইলে লিখুন)"}</label>
          <input name="guardian_pin" inputmode="numeric" placeholder="${st.has_pin ? "পিন বসানো আছে" : "পিন বসান"}"></div>
        <div><label>কার্ডের মেয়াদ</label><input name="card_expiry" type="date" value="${esc(st.card_expiry || "")}"></div>
      </div>
      <label>ঠিকানা</label><textarea name="address" rows="2">${esc(st.address || "")}</textarea>
      ${moduleOn("id_card") ? `<div class="sub-box"><h3>ID কার্ড প্রিভিউ</h3>
        <label>টেমপ্লেট</label>
        <select id="sm-idc-template" style="max-width:280px">
          ${window.IDCard.templates.map(([k, t]) =>
            `<option value="${k}" ${k === (settings().id_card_template || "green-wave") ? "selected" : ""}>${t}</option>`).join("")}
        </select>
        <div class="idc-preview-wrap" id="sm-idc-preview" style="margin-top:12px"></div>
        <p class="muted">তথ্য বদলালে কার্ডও বদলে যাবে। ছাপাতে ছাত্র তালিকা থেকে "ID কার্ড" বাটন ব্যবহার করুন।</p>
      </div>` : ""}
      <div class="btn-row"><button class="btn" type="submit">সংরক্ষণ করুন</button>
      <button class="btn plain" type="button" id="sm-cancel">বাতিল</button></div>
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
    if (moduleOn("id_card")) {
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
          photo_data: photoData || null, card_expiry: fd.get("card_expiry") || null,
        }});
        back.remove(); pageAdminStudents();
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
          ${a.photo_data ? `<img class="avatar" src="${esc(a.photo_data)}" alt="">` : `<div class="avatar"></div>`}
          <div style="flex:1;min-width:220px">
            <div class="name-font" style="font-size:1.1rem">${esc(a.student_name)}</div>
            <div class="muted">পিতা: ${esc(a.father_name || "—")} · জামাত: ${esc(a.class_label || a.class_name || "—")}<br>
            অভিভাবক: ${esc(a.guardian_name || "—")} · ${esc(a.guardian_mobile)} · ${bnDate(a.created_at)}</div>
          </div>
          <div class="btn-row" style="margin:0">
            ${moduleOn("id_card") ? `<button class="btn plain small" data-app-idcard="${a.id}">ID কার্ড প্রিভিউ</button>` : ""}
            <button class="btn small" data-approve="${a.id}">অনুমোদন করুন</button>
            <button class="btn danger small" data-reject="${a.id}">বাতিল করুন</button>
          </div></div>`).join("") : `<p class="muted">অপেক্ষমাণ কোনো আবেদন নেই।</p>`}
        </section>`);
      const decide = async (id, approve) => {
        try {
          const r = await API.rpc("admin_decide_application",
            { p_token: store.admin.token, p_id: id, p_approve: approve });
          if (approve) alert(`অনুমোদন হয়েছে। ছাত্রের আইডি নম্বর: ${r.student_code}\nঅভিভাবকের পিন ছাত্রের তথ্য থেকে বসিয়ে দিন।`);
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
  async function pageAdminAttendance() {
    if (!adminGuard()) return;
    if (!moduleOn("attendance")) { location.hash = "#/admin/students"; return; }
    adminShell("attendance", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const classes = await API.rpc("admin_list_classes", { p_token: store.admin.token });
      const canMark = ["muhtamim", "teacher"].includes(store.admin.role);
      adminShell("attendance", `
        <section class="card"><h2>হাজিরা</h2>
          <div id="att-msg"></div>
          ${classes.length ? `
          <div class="grid2">
            <div><label>জামাত</label><select id="att-class">${classOptions(classes)}</select></div>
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
        ${classes.length ? `<section class="card"><h2>মাসিক হাজিরা রিপোর্ট</h2>
          <div class="grid2">
            <div><label>জামাত</label><select id="att-m-class">${classOptions(classes)}</select></div>
            <div><label>মাস</label><input type="month" id="att-month" value="${monthStr()}"></div>
          </div>
          <div id="att-month-list" style="margin-top:12px"><div class="spinner">লোড হচ্ছে…</div></div>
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
            p_class_id: document.getElementById("att-class").value,
            p_date: document.getElementById("att-date").value || todayStr() });
          Object.keys(marks).forEach((k) => delete marks[k]);
          r.students.forEach((s) => { if (s.status) marks[s.id] = s.status; });
          el.innerHTML = r.students.length ? r.students.map((s) => `
            <div class="att-row" data-student="${s.id}">
              ${s.photo_data ? `<img class="avatar" src="${esc(s.photo_data)}" alt="">` : `<div class="avatar"></div>`}
              <div style="flex:1;min-width:130px"><span class="name-font">${esc(s.name)}</span>
              <div class="muted" style="font-size:.85rem">আইডি: ${esc(s.student_code)}${s.roll_no ? " · রোল: " + esc(s.roll_no) : ""}</div></div>
              <div class="seg" role="group">
                ${["present", "absent", "leave"].map((st) =>
                  `<button type="button" data-status="${st}" class="${marks[s.id] === st ? "on " + st : ""}" ${canMark ? "" : "disabled"}>${ATT[st]}</button>`).join("")}
              </div>
            </div>`).join("")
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
            p_class_id: document.getElementById("att-m-class").value,
            p_month: document.getElementById("att-month").value || monthStr() });
          el.innerHTML = `
            <p class="muted">এই মাসে হাজিরা দেওয়া হয়েছে ${r.days_marked} দিন।</p>
            ${r.students.length ? `<div class="table-scroll"><table class="list">
              <thead><tr><th>নাম</th><th>উপস্থিত</th><th>অনুপস্থিত</th><th>ছুটি</th></tr></thead>
              <tbody>${r.students.map((s) => `<tr>
                <td><span class="name-font">${esc(s.name)}</span><br><span class="muted">আইডি: ${esc(s.student_code)}${s.roll_no ? " · রোল: " + esc(s.roll_no) : ""}</span></td>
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
              p_class_id: document.getElementById("att-class").value,
              p_date: document.getElementById("att-date").value || todayStr(),
              p_marks: ids.map((id) => ({ student_id: id, status: marks[id] || "none" })) });
            msg.innerHTML = alertBox("ok", `হাজিরা সংরক্ষণ হয়েছে (${r.saved} জনের)।`);
            loadMonth();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          finally { btn.disabled = false; btn.textContent = "হাজিরা সংরক্ষণ করুন"; }
        };
      }
      loadDay(); loadMonth();
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: ফি ও রসিদ ----------
  function receiptModal(r) {
    const s = settings();
    const back = document.createElement("div");
    back.className = "modal-back";
    back.innerHTML = `<div class="modal">
      <div class="receipt" id="receipt-box">
        <h2 style="text-align:center;margin:0">${esc(s.name || "মাদ্রাসা")}</h2>
        ${s.address ? `<p class="muted" style="text-align:center;margin:2px 0">${esc(s.address)}</p>` : ""}
        <h3 style="text-align:center;margin:10px 0">টাকা গ্রহণের রসিদ</h3>
        <table class="list">
          <tr><td>রসিদ নম্বর</td><td><strong>${esc(r.receipt_no)}</strong></td></tr>
          <tr><td>তারিখ</td><td>${bnDate(r.paid_on)}</td></tr>
          <tr><td>ছাত্রের নাম</td><td><span class="name-font">${esc(r.student_name)}</span></td></tr>
          <tr><td>আইডি নম্বর</td><td>${esc(r.student_code)}</td></tr>
          ${r.class_name ? `<tr><td>জামাত</td><td>${esc(r.class_name)}</td></tr>` : ""}
          <tr><td>খাত</td><td>${esc(r.title)}</td></tr>
          <tr><td>পরিমাণ</td><td><strong>${taka(r.amount)}</strong> (${METHOD[r.method] || r.method})</td></tr>
          <tr><td>মোট নির্ধারিত</td><td>${taka(r.total_due)}</td></tr>
          <tr><td>মোট পরিশোধ</td><td>${taka(r.total_paid)}</td></tr>
          <tr><td>বকেয়া</td><td><strong>${taka(r.balance)}</strong></td></tr>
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
    if (!["muhtamim", "accountant"].includes(store.admin.role)) {
      adminShell("fees", `<section class="card">${alertBox("error", "ফি দেখার অনুমতি শুধু মুহতামিম ও হিসাবরক্ষকের আছে।")}</section>`);
      return;
    }
    adminShell("fees", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const [classes, students] = await Promise.all([
        API.rpc("admin_list_classes", { p_token: store.admin.token }),
        API.rpc("admin_list_students", { p_token: store.admin.token, p_search: "" }),
      ]);
      const activeStudents = students.filter((s) => s.is_active !== false);
      const studentOptions = (sel) => `<option value="">— ছাত্র বেছে নিন —</option>` +
        activeStudents.map((s) => `<option value="${s.id}" ${s.id === sel ? "selected" : ""}>${esc(s.name)} (${esc(s.student_code)}${s.class_name ? " · " + esc(s.class_name) : ""})</option>`).join("");
      adminShell("fees", `
        <section class="card"><h2>ফি পরিশোধ নিন</h2>
          <div id="pay-msg"></div>
          <form id="pay-form">
            <label>ছাত্র</label>
            <input id="pay-search" placeholder="নাম / আইডি লিখে খুঁজুন…">
            <select name="student_id" id="pay-student" required style="margin-top:8px">${studentOptions()}</select>
            <div class="grid2">
              <div><label>খাত</label><input name="title" id="pay-title" required placeholder="যেমন: মাসিক বেতন" list="fee-titles">
                <datalist id="fee-titles"></datalist></div>
              <div><label>পরিমাণ (টাকা)</label><input name="amount" type="number" min="1" step="any" required inputmode="decimal"></div>
              <div><label>তারিখ</label><input name="paid_on" type="date" value="${todayStr()}"></div>
              <div><label>মাধ্যম</label><select name="method">
                <option value="cash">নগদ</option><option value="bkash">বিকাশ</option><option value="bank">ব্যাংক</option>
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
          বকেয়া = মোট নির্ধারিত − মোট পরিশোধ।</p>
          <div id="fee-msg"></div>
          <div id="fee-list"><div class="spinner">লোড হচ্ছে…</div></div>
          <form id="fee-form"><div class="grid2">
            <div><label>জামাত</label><select name="class_id">${classOptions(classes, "", "সব জামাত")}</select></div>
            <div><label>খাতের নাম</label><input name="title" required placeholder="যেমন: মাসিক বেতন"></div>
            <div><label>পরিমাণ (টাকা)</label><input name="amount" type="number" min="0" step="any" required inputmode="decimal"></div>
          </div><div class="btn-row"><button class="btn" type="submit">খাত যোগ করুন</button></div></form>
        </section>`);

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
              await API.rpc("admin_save_class_fee", { p_token: store.admin.token,
                p: { id: f.id, class_id: f.class_id, title, amount } });
              feeMsg.innerHTML = alertBox("ok", "খাত হালনাগাদ হয়েছে।");
              loadFees(); loadDues();
            } catch (e) { feeMsg.innerHTML = alertBox("error", e.message); }
          });
          el.querySelectorAll("[data-fee-del]").forEach((b) => b.onclick = async () => {
            if (!confirm("খাতটা মুছে ফেলবেন? সবার বকেয়া হিসাব বদলে যাবে।")) return;
            try {
              await API.rpc("admin_delete_class_fee", { p_token: store.admin.token, p_id: b.dataset.feeDel });
              loadFees(); loadDues();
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
          await API.rpc("admin_save_class_fee", { p_token: store.admin.token, p: {
            class_id: fd.get("class_id") || null, title: fd.get("title"), amount: fd.get("amount") } });
          ev.target.reset();
          feeMsg.innerHTML = alertBox("ok", "খাত যোগ হয়েছে।");
          loadFees(); loadDues();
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
              <thead><tr><th>নাম</th><th>জামাত</th><th>নির্ধারিত</th><th>পরিশোধ</th><th>বকেয়া</th></tr></thead>
              <tbody>${due.map((r) => `<tr>
                <td><span class="name-font">${esc(r.name)}</span><br><span class="muted">${esc(r.student_code)} · ${esc(r.guardian_mobile)}</span></td>
                <td>${esc(r.class_name || "—")}</td><td>${taka(r.total_due)}</td>
                <td>${taka(r.total_paid)}</td><td><strong>${taka(r.balance)}</strong></td></tr>`).join("")}</tbody>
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
            </div>
            ${r.payments.length ? `<div class="table-scroll" style="margin-top:10px"><table class="list">
              <thead><tr><th>তারিখ</th><th>খাত</th><th>পরিমাণ</th><th>রসিদ</th><th></th></tr></thead>
              <tbody>${r.payments.map((p) => `<tr><td>${bnDate(p.paid_on)}</td>
                <td>${esc(p.title)}<br><span class="muted">${METHOD[p.method] || p.method}</span></td>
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
          el.innerHTML = `মোট নির্ধারিত: <strong>${taka(r.total_due)}</strong> · পরিশোধ: <strong>${taka(r.total_paid)}</strong> · বকেয়া: <strong>${taka(r.balance)}</strong>`;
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
          msg.innerHTML = alertBox("ok", `টাকা গ্রহণ হয়েছে। রসিদ নম্বর: ${r.receipt_no} · বকেয়া এখন ${taka(r.balance)}।`);
          receiptModal(r);
          ev.target.querySelector("[name=amount]").value = "";
          payStudent.onchange(); loadDues();
          if (document.getElementById("hist-student").value === fd.get("student_id")) loadHistory();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "টাকা গ্রহণ করে রসিদ দিন"; }
      };

      loadFees(); loadDues();
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: দাতা ও অনুদান ----------
  function donationReceiptModal(r) {
    const s = settings();
    const back = document.createElement("div");
    back.className = "modal-back";
    back.innerHTML = `<div class="modal">
      <div class="receipt" id="don-receipt-box">
        <h2 style="text-align:center;margin:0">${esc(s.name || "মাদ্রাসা")}</h2>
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
    if (!["muhtamim", "accountant"].includes(store.admin.role)) {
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
                <option value="cash">নগদ</option><option value="bkash">বিকাশ</option><option value="bank">ব্যাংক</option>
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
      let searchTimer;
      document.getElementById("donor-search").oninput = (e) => {
        clearTimeout(searchTimer);
        searchTimer = setTimeout(async () => {
          try {
            renderDonors(await API.rpc("admin_list_donors",
              { p_token: store.admin.token, p_search: e.target.value.trim() }));
          } catch (err) { document.getElementById("donor-msg").innerHTML = alertBox("error", err.message); }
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
    if (!["muhtamim", "accountant"].includes(store.admin.role)) {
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
      ${s.logo_data ? `<img src="${esc(s.logo_data)}" alt="" style="width:72px;height:72px;object-fit:contain">` : ""}
      <h1 style="margin:4px 0">${esc(s.name || "মাদ্রাসা")}</h1>
      ${s.slogan ? `<p style="margin:0">${esc(s.slogan)}</p>` : ""}
      ${(s.address || s.phone) ? `<p class="muted" style="margin:2px 0">${esc(s.address || "")}${s.address && s.phone ? " · " : ""}${esc(s.phone || "")}</p>` : ""}
    </div>`;
  }
  const signRowHtml = `<div class="sign-row" style="display:flex;justify-content:space-between;gap:20px;margin-top:56px">
      <div style="border-top:1px solid #1c2420;padding-top:6px;min-width:150px;text-align:center">শ্রেণি শিক্ষক</div>
      <div style="border-top:1px solid #1c2420;padding-top:6px;min-width:150px;text-align:center">মুহতামিম</div></div>`;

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
  async function pageAdminExams() {
    if (!adminGuard()) return;
    if (!moduleOn("exams")) { location.hash = "#/admin/students"; return; }
    adminShell("exams", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const classes = await API.rpc("admin_list_classes", { p_token: store.admin.token });
      const canWrite = ["muhtamim", "teacher"].includes(store.admin.role);
      const isMuhtamim = store.admin.role === "muhtamim";
      adminShell("exams", `
        <section class="card"><h2>পরীক্ষা ও ফলাফল</h2>
          <p class="muted">${GRADE_RULE}<br>
          ${canWrite ? "পরীক্ষা, বিষয় ও নম্বর বসাতে পারেন মুহতামিম ও শিক্ষক।" :
            "আপনার ভূমিকায় (হিসাবরক্ষক) শুধু ফলাফল দেখা যাবে; পরীক্ষা ও নম্বর বসান মুহতামিম ও শিক্ষক।"}</p>
          <div id="exam-msg"></div>
          ${canWrite ? `<form id="exam-form"><input type="hidden" name="id">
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
              · বিষয়: ${bnNum(e.subject_count)}টি · পূর্ণমান মোট: ${bnNum(e.full_total)}</span></span>
              <span style="white-space:nowrap">
                <button class="btn small" data-open="${e.id}">খুলুন</button>
                ${canWrite ? `<button class="btn plain small" data-edit-exam="${e.id}">সম্পাদনা</button>` : ""}
                ${isMuhtamim ? `<button class="btn danger small" data-del-exam="${e.id}">মুছুন</button>` : ""}
              </span></div>`).join("")
            : `<p class="muted">এখনো কোনো পরীক্ষা তৈরি হয়নি।</p>`;
          el.querySelectorAll("[data-open]").forEach((b) => b.onclick = () => loadDetail(b.dataset.open));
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
          <div id="detail-msg"></div>
          <h3>বিষয়সমূহ</h3>
          ${subs.length ? subs.map((s) => `<div class="switch-row">
              <span class="name-font">${esc(s.subject)}</span>
              <span><span class="muted">পূর্ণমান: ${bnNum(s.full_marks)}</span>
              ${canWrite ? `<button class="btn plain small" data-edit-sub="${s.id}">সম্পাদনা</button>` : ""}
              ${isMuhtamim ? `<button class="btn danger small" data-del-sub="${s.id}">মুছুন</button>` : ""}</span>
            </div>`).join("") : `<p class="muted">এখনো কোনো বিষয় যোগ হয়নি।</p>`}
          ${canWrite ? `<form id="sub-form"><div class="grid2">
              <div><label>বিষয়ের নাম</label><input name="subject" required placeholder="যেমন: কুরআন"></div>
              <div><label>পূর্ণমান</label><input name="full_marks" type="number" min="1" step="any" required inputmode="decimal" placeholder="যেমন: 100"></div>
            </div>
            <div class="btn-row"><button class="btn" type="submit">বিষয় যোগ করুন</button></div></form>
          <p class="muted">বিষয় যেভাবে বানাবেন, মার্কশিটে সেই ক্রমেই থাকবে।</p>` : ""}
        </section>
        ${canWrite && subs.length && studs.length ? `<section class="card"><h2>নম্বর বসান</h2>
          <div class="seg" style="margin-bottom:12px">
            <button type="button" id="mode-subject" class="on present">বিষয় অনুযায়ী (পুরো জামাত)</button>
            <button type="button" id="mode-student">ছাত্র অনুযায়ী (সব বিষয়)</button>
          </div>
          <div id="marks-area"></div>
          <div class="btn-row"><button class="btn" id="marks-save">নম্বর সংরক্ষণ করুন</button></div>
          <p class="muted">খালি রাখলে ওই নম্বর থাকবে না। পূর্ণমানের বেশি নম্বর বসবে না।</p>
        </section>` : ""}
        <section class="card"><h2>ফলাফল ও মেধাক্রম</h2>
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
        </section>`;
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
        box.querySelectorAll("[data-edit-sub]").forEach((b) => b.onclick = async () => {
          const s = subs.find((x) => x.id === b.dataset.editSub);
          const name = prompt("বিষয়ের নাম:", s.subject); if (name === null) return;
          const full = prompt("পূর্ণমান:", s.full_marks); if (full === null) return;
          try {
            await API.rpc("admin_save_exam_subject", { p_token: store.admin.token,
              p: { id: s.id, exam_id: ex.id, subject: name, full_marks: full } });
            loadDetail(ex.id); loadList();
          } catch (e) { dmsg.innerHTML = alertBox("error", e.message); }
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
              p: { exam_id: ex.id, subject: fd.get("subject"), full_marks: fd.get("full_marks") } });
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
              area.innerHTML = `<label>বিষয়</label>
                <select id="marks-subject">${subs.map((s) =>
                  `<option value="${s.id}">${esc(s.subject)} (পূর্ণমান: ${bnNum(s.full_marks)})</option>`).join("")}</select>
                <div id="marks-rows" style="margin-top:10px"></div>`;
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
              document.getElementById("marks-subject").onchange = rows;
              rows();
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
                      style="width:120px" placeholder="নম্বর" data-mark-student="${st.id}" data-mark-subject="${sub.id}"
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
              const p_marks = [...area.querySelectorAll("[data-mark-student]")].map((inp) => ({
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
    adminShell("routine", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const classes = await API.rpc("admin_list_classes", { p_token: store.admin.token });
      const canWrite = ["muhtamim", "teacher"].includes(store.admin.role);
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
              <div><label>শিক্ষকের নাম</label><input name="teacher_name" placeholder="যেমন: হাফেজ সাহেব"></div>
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
          el.innerHTML = entries.length ? routineTableHtml(entries, canWrite)
            : `<p class="muted">এই জামাতের রুটিন এখনো বানানো হয়নি।</p>`;
          el.querySelectorAll("[data-edit-rt]").forEach((b) => b.onclick = () => {
            const e = entries.find((x) => x.id === b.dataset.editRt);
            const form = document.getElementById("rt-form");
            form.id.value = e.id; form.day_of_week.value = e.day_of_week;
            form.period_no.value = e.period_no; form.subject.value = e.subject;
            form.teacher_name.value = e.teacher_name || ""; form.time_text.value = e.time_text || "";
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
          form.reset(); form.id.value = "";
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
              subject: fd.get("subject"), teacher_name: fd.get("teacher_name"),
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
    if (!["muhtamim", "teacher"].includes(store.admin.role)) {
      adminShell("leave", `<section class="card">${alertBox("error", "ছুটির আবেদন দেখার অনুমতি শুধু মুহতামিম ও শিক্ষকের আছে।")}</section>`);
      return;
    }
    const isMuhtamim = store.admin.role === "muhtamim";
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
            ${l.decision_note ? `<br>মুহতামিমের মন্তব্য: ${esc(l.decision_note)}` : ""}</div>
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
    adminShell("settings", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const s = await API.rpc("admin_get_settings", { p_token: store.admin.token });
      adminShell("settings", `<section class="card"><h2>মাদ্রাসার সেটিংস</h2>
        <div id="set-msg"></div><form id="set-form">
        <div class="grid2">
          <div><label>মাদ্রাসার নাম</label><input name="name" value="${esc(s.name || "")}"></div>
          <div><label>স্লোগান</label><input name="slogan" value="${esc(s.slogan || "")}"></div>
          <div><label>মোবাইল</label><input name="phone" value="${esc(s.phone || "")}"></div>
          <div><label>ইমেইল</label><input name="email" value="${esc(s.email || "")}"></div>
          <div><label>ওয়েবসাইট</label><input name="website" value="${esc(s.website || "")}"></div>
          <div><label>বিকাশ নম্বর</label><input name="bkash_number" value="${esc(s.bkash_number || "")}"></div>
        </div>
        <label>লোগো</label><input type="file" id="set-logo" accept="image/*">
        ${s.logo_data ? `<div style="margin-top:8px"><img class="photo-preview" id="set-logo-img" src="${esc(s.logo_data)}" alt=""></div>` : `<div style="margin-top:8px"><img class="photo-preview" id="set-logo-img" alt="" style="display:none"></div>`}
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
        ${moduleOn("id_card") ? `<label>ID কার্ডের টেমপ্লেট (ডিফল্ট)</label>
        <select name="id_card_template" style="max-width:320px">
          ${window.IDCard.templates.map(([k, t]) =>
            `<option value="${k}" ${k === (s.id_card_template || "green-wave") ? "selected" : ""}>${t}</option>`).join("")}
        </select>
        <p class="muted">ছাত্রের ID কার্ড প্রিভিউতে এই টেমপ্লেটটাই প্রথমে আসবে; সেখান থেকে অন্য টেমপ্লেটও বেছে নেওয়া যাবে।</p>` : ""}
        <div class="btn-row"><button class="btn" type="submit">সংরক্ষণ করুন</button></div>
        </form></section>`);
      let logoData = s.logo_data || "";
      document.getElementById("set-logo").onchange = async (e) => {
        if (!e.target.files[0]) return;
        try {
          logoData = await compressPhoto(e.target.files[0]);
          const img = document.getElementById("set-logo-img");
          img.src = logoData; img.style.display = "";
        } catch (err) { document.getElementById("set-msg").innerHTML = alertBox("error", err.message); }
      };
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
          await loadSite();
        } catch (e) { document.getElementById("set-msg").innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; }
      };
    } catch (e) { adminError(e); }
  }

  // ---------- অ্যাডমিন: ওয়েবসাইট সাজান (নিজের হাতে, step20.sql) ----------
  // AI নয় — প্রতিষ্ঠান অ্যাডমিন (muhtamim) নিজে অংশ ধরে সাজাবেন,
  // সব ডেটাবেসে save হবে। শিক্ষক/নোটিশ/গ্যালারি/জামাতের ডেটা
  // বিদ্যমান পেজগুলোর একই ডেটা (ডুপ্লিকেট নয়)।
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
    const [teachers0, notices0, gallery0, classes0] = await Promise.all([
      moduleOn("teachers") ? tryRpc("admin_list_teachers", { p_token: tok }) : null,
      moduleOn("notices") ? tryRpc("admin_list_notices", { p_token: tok }) : null,
      moduleOn("gallery") ? tryRpc("admin_list_gallery", { p_token: tok }) : null,
      tryRpc("admin_list_classes", { p_token: tok }),
    ]);
    let teachers = teachers0 || [], notices = notices0 || [],
        gallery = gallery0 || [], classes = classes0 || [];
    const school = isSchool();
    const classLabel = school ? "শ্রেণি" : "জামাত";
    const principalLabel = school ? "প্রধান শিক্ষক" : "মুহতামিম";
    const secs = s.site_sections || {};
    const previewSlug = {
      "madrasa-2": "preview-madrasa-al-noor", "madrasa-3": "preview-madrasa-darul-hikma",
      "madrasa-4": "preview-madrasa-falah", "madrasa-5": "preview-madrasa-rahmania",
      "school-2": "preview-school-nabajiban", "school-3": "preview-school-sabujchaya",
      "school-4": "preview-school-biddyaniketan", "school-5": "preview-school-alokbartika",
    };
    const imgField = (key, label, current, hint) => `
      <label>${label}</label>
      <input type="file" accept="image/*" data-sajan-img="${key}">
      ${hint ? `<p class="muted">${hint}</p>` : ""}
      <div style="margin-top:8px;display:flex;gap:10px;align-items:flex-end">
        <img class="photo-preview" id="sajan-img-${key}" alt=""
             src="${esc(current || "")}" ${current ? "" : `style="display:none"`}>
        <button class="btn plain small" type="button" data-sajan-img-remove="${key}"
                ${current ? "" : `style="display:none"`}>ছবি সরান</button>
      </div>`;
    const saveBtn = `<div class="btn-row"><button class="btn" type="submit">সংরক্ষণ করুন</button></div>`;
    adminShell("sajan", `
      <section class="card"><h2>ওয়েবসাইট সাজান</h2>
        <p class="muted">এখান থেকে নিজের হাতে ওয়েবসাইটের সব অংশ সাজান। প্রতিটা কার্ডে
        বদলে <strong>সংরক্ষণ করুন</strong> চাপলেই ডেটাবেসে save হয়ে ওয়েবসাইটে দেখাবে।
        <a href="#/" target="_blank" rel="noopener">ওয়েবসাইটটা খুলে দেখুন</a></p>
      </section>

      <section class="card"><h2>টেমপ্লেট (ওয়েবসাইটের সাজ)</h2>
        <div id="sajan-msg-template"></div>
        <form class="sajan-form" data-msg="sajan-msg-template">
          <label>টেমপ্লেট বেছে নিন</label>
          <select name="site_template">
            ${templatesFor(school ? "school" : "madrasa").map((t) =>
              `<option value="${t.id}" ${t.id === siteTemplate() ? "selected" : ""}>${esc(t.name)}</option>`).join("")}
          </select>
          <p class="muted">প্রিভিউ দেখুন:
            ${templatesFor(school ? "school" : "madrasa").filter((t) => previewSlug[t.id]).map((t) =>
              `<a href="https://pathangon.com/${previewSlug[t.id]}" target="_blank" rel="noopener">${esc(t.name.split("—")[1].trim())}</a>`).join(" · ")}
          </p>
          ${saveBtn}
        </form></section>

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
          ${saveBtn}
        </form></section>

      <section class="card"><h2>আমাদের সম্পর্কে</h2>
        <div id="sajan-msg-about"></div>
        <form class="sajan-form" data-msg="sajan-msg-about">
          <label>সম্পর্কে লেখা</label>
          <textarea name="about" rows="5">${esc(s.about || "")}</textarea>
          <label>ভর্তির তথ্য</label>
          <textarea name="admission_info" rows="3">${esc(s.admission_info || "")}</textarea>
          ${saveBtn}
        </form></section>

      <section class="card"><h2>${principalLabel}ের বার্তা</h2>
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
        </form></section>

      <section class="card"><h2>শিক্ষক তালিকা</h2>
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
      </section>

      <section class="card"><h2>বিভাগ ও ${classLabel}</h2>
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
      </section>

      <section class="card"><h2>নোটিশ</h2>
        <div id="sajan-msg-notices"></div>
        ${moduleOn("notices") ? `
        <form id="sajan-notice-form">
          <div class="grid2">
            <div><label>শিরোনাম *</label><input name="title" required placeholder="যেমন: ঈদের ছুটির নোটিশ"></div>
            <div><label>তারিখ</label><input name="notice_date" type="date" value="${todayStr()}"></div>
          </div>
          <label>বিবরণ</label><textarea name="body" rows="3"></textarea>
          <label class="switch-line"><input type="checkbox" name="is_public" checked>
            ওয়েবসাইটে দেখান</label>
          <div class="btn-row"><button class="btn" type="submit">নোটিশ দিন</button>
          <a class="btn plain" href="#/admin/notices">সব নোটিশ / সম্পাদনা</a></div>
        </form>
        <div id="sajan-notice-list" style="margin-top:14px"></div>`
        : `<p class="muted">নোটিশ মডিউল বন্ধ আছে।</p>`}
      </section>

      <section class="card"><h2>ছবি গ্যালারি</h2>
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
      </section>

      <section class="card"><h2>দান / বিকাশ</h2>
        <div id="sajan-msg-donate"></div>
        <form class="sajan-form" data-msg="sajan-msg-donate">
          <label>বিকাশ নম্বর (দান পাঠানোর)</label>
          <input name="bkash_number" value="${esc(s.bkash_number || "")}" inputmode="tel"
                 placeholder="01XXXXXXXXX">
          ${saveBtn}
        </form></section>

      <section class="card"><h2>যোগাযোগ</h2>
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
        </form></section>

      <section class="card"><h2>হোমপেজের অংশ দেখানো / লুকানো</h2>
        <div id="sajan-msg-sections"></div>
        <form id="sajan-sections-form">
          ${SITE_SECTIONS.map(([k, label]) => `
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
          await loadSite();
        } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "সংরক্ষণ করুন"; }
      };
    });

    // ----- অংশ দেখানো/লুকানো -----
    document.getElementById("sajan-sections-form").onsubmit = async (ev) => {
      ev.preventDefault();
      const form = ev.target, msgEl = document.getElementById("sajan-msg-sections");
      const btn = form.querySelector("button[type=submit]");
      const siteSections = {};
      SITE_SECTIONS.forEach(([k]) => {
        siteSections[k] = form.querySelector(`[name="sec:${k}"]`).checked;
      });
      btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
      try {
        await API.rpc("admin_save_settings",
          { p_token: tok, p: { site_sections: siteSections } });
        msgEl.innerHTML = alertBox("ok", "সংরক্ষণ হয়েছে। হোমপেজে এখনই দেখাবে।");
        await loadSite();
      } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
      finally { btn.disabled = false; btn.textContent = "সংরক্ষণ করুন"; }
    };

    // ----- শিক্ষক -----
    if (moduleOn("teachers")) {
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
            renderTeachers(); await loadSite();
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
            teachers = next; renderTeachers(); await loadSite();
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
          resetTeacherForm(); renderTeachers(); await loadSite();
        } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; }
      };
      renderTeachers();
    }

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
        ev.target.reset(); renderClasses(); await loadSite();
      } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
      finally { btn.disabled = false; btn.textContent = `${classLabel} যোগ করুন`; }
    };

    // ----- নোটিশ -----
    if (moduleOn("notices")) {
      const listEl = document.getElementById("sajan-notice-list");
      const msgEl = document.getElementById("sajan-msg-notices");
      const renderNotices = () => {
        listEl.innerHTML = notices.length ? notices.slice(0, 5).map((n) => `
          <div class="notice-item">
            <h3>${esc(n.title)}</h3>
            <div class="muted">${bnDate(n.notice_date)} · ${n.is_public ? "ওয়েবসাইটে আছে" : "শুধু অভিভাবকদের জন্য"}</div>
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
            renderNotices(); await loadSite();
          } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        });
      };
      renderNotices();
      document.getElementById("sajan-notice-form").onsubmit = async (ev) => {
        ev.preventDefault();
        const fd = new FormData(ev.target);
        const btn = ev.target.querySelector("button[type=submit]");
        btn.disabled = true; btn.textContent = "সংরক্ষণ হচ্ছে…";
        try {
          await API.rpc("admin_save_notice", { p_token: tok, p: {
            id: null, title: fd.get("title"), body: fd.get("body"),
            notice_date: fd.get("notice_date") || null,
            is_public: ev.target.querySelector("[name=is_public]").checked } });
          notices = await API.rpc("admin_list_notices", { p_token: tok });
          msgEl.innerHTML = alertBox("ok", "নোটিশ সংরক্ষণ হয়েছে।");
          ev.target.reset();
          ev.target.querySelector("[name=notice_date]").value = todayStr();
          ev.target.querySelector("[name=is_public]").checked = true;
          renderNotices(); await loadSite();
        } catch (e) { msgEl.innerHTML = alertBox("error", e.message); }
        finally { btn.disabled = false; btn.textContent = "নোটিশ দিন"; }
      };
    }

    // ----- গ্যালারি -----
    if (moduleOn("gallery")) {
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
            <img src="${esc(p.photo_data)}" alt="">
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
            renderGallery(); await loadSite();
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
            gallery = next; renderGallery(); await loadSite();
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
          renderGallery(); await loadSite();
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
    if (roleBlock("bkash", ["muhtamim", "accountant"],
      "বিকাশ পেমেন্ট দেখার অনুমতি শুধু মুহতামিম ও হিসাবরক্ষকের আছে।")) return;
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
              ${b.screenshot_data ? `<div style="margin-top:8px"><img class="bkash-shot" src="${esc(b.screenshot_data)}" alt="বিকাশ স্ক্রিনশট"></div>` : ""}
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

  // ---------- অ্যাডমিন: লাইব্রেরি ----------
  async function pageAdminLibrary() {
    if (!adminGuard()) return;
    if (!moduleOn("library")) { location.hash = "#/admin/students"; return; }
    const canWrite = ["muhtamim", "teacher"].includes(store.admin.role);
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
    const canWrite = ["muhtamim", "teacher"].includes(store.admin.role);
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
          <img src="${esc(p.photo_data)}" alt="">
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
    const canWrite = ["muhtamim", "teacher"].includes(store.admin.role);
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
              <a class="btn plain small" href="${esc(f.file_url)}" download="${esc(f.file_name || f.title)}">ডাউনলোড</a>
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

  // ---------- অ্যাডমিন: নোটিশ ----------
  async function pageAdminNotices() {
    if (!adminGuard()) return;
    if (!moduleOn("notices")) { location.hash = "#/admin/students"; return; }
    const canWrite = ["muhtamim", "teacher"].includes(store.admin.role);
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
            <label class="switch-line"><input type="checkbox" name="is_public" checked>
              ওয়েবসাইটে দেখান (বন্ধ থাকলে শুধু অভিভাবক লগইনে দেখাবে)</label>
            <div class="btn-row"><button class="btn" type="submit" id="notice-submit">নোটিশ দিন</button>
            <button class="btn plain" type="button" id="notice-cancel" style="display:none">সম্পাদনা বাতিল</button></div>
          </form></section>` : `<div id="notice-msg"></div>`}
        <section class="card"><h2>সব নোটিশ (${notices.length})</h2>
          ${notices.length ? notices.map((n) => `<div class="notice-item">
            <h3>${esc(n.title)}</h3>
            <div class="muted">${bnDate(n.notice_date)} · ${n.is_public ? "ওয়েবসাইটে আছে" : "শুধু অভিভাবকদের জন্য"}</div>
            <p>${esc(n.body || "")}</p>
            ${canWrite ? `<div class="btn-row" style="margin-top:6px">
              <button class="btn plain small" data-notice-edit="${n.id}">সম্পাদনা</button>
              ${store.admin.role === "muhtamim" ? `<button class="btn danger small" data-notice-del="${n.id}">মুছুন</button>` : ""}
            </div>` : ""}</div>`).join("")
            : `<p class="muted">এখনো কোনো নোটিশ দেওয়া হয়নি।</p>`}
        </section>`);
      const msg = document.getElementById("notice-msg");
      if (canWrite) {
        const form = document.getElementById("notice-form");
        const reset = () => {
          form.reset();
          form.querySelector("[name=id]").value = "";
          fld(form, "notice_date").value = todayStr();
          fld(form, "is_public").checked = true;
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
              is_public: fld(form, "is_public").checked } });
            msg.innerHTML = alertBox("ok", "নোটিশ সংরক্ষণ হয়েছে।");
            await loadSite();
            pageAdminNotices();
          } catch (e) { msg.innerHTML = alertBox("error", e.message); }
          finally { btn.disabled = false; }
        };
        document.querySelectorAll("[data-notice-edit]").forEach((btn) => btn.onclick = () => {
          const n = notices.find((x) => x.id === btn.dataset.noticeEdit);
          form.querySelector("[name=id]").value = n.id;
          fld(form, "title").value = n.title; fld(form, "body").value = n.body || "";
          fld(form, "notice_date").value = n.notice_date || todayStr();
          fld(form, "is_public").checked = !!n.is_public;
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
          await loadSite();
          pageAdminNotices();
        } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      });
    } catch (e) { adminError(e); }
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
      const teachers = await API.rpc("admin_list_teachers", { p_token: store.admin.token });
      adminShell("teachers", `
        <section class="card"><h2>শিক্ষক তালিকা (${teachers.length})</h2>
          <div id="teach-msg"></div>
          <div class="table-scroll"><table class="list">
            <thead><tr><th>নাম</th><th>পদ</th><th>মোবাইল</th><th>যোগদান</th><th>মাসিক বেতন</th><th>শেষ বেতন</th><th></th></tr></thead>
            <tbody>${teachers.length ? teachers.map((t) => `<tr>
              <td class="name-font">${esc(t.name)}${t.is_active ? "" : ` <span class="badge off">বন্ধ</span>`}</td>
              <td>${esc(t.designation || "—")}</td><td>${esc(t.mobile || "—")}</td>
              <td>${t.joining_date ? bnDate(t.joining_date) : "—"}</td>
              <td>${taka(t.monthly_salary)}</td>
              <td>${t.last_paid_month ? esc(t.last_paid_month) : "—"}</td>
              <td style="white-space:nowrap">${isMuhtamim ? `<button class="btn plain small" data-teach-edit="${t.id}">সম্পাদনা</button>
                <button class="btn danger small" data-teach-del="${t.id}">মুছুন</button>` : ""}</td></tr>`).join("")
              : `<tr><td colspan="7" class="muted">এখনো কোনো শিক্ষক যোগ হয়নি।</td></tr>`}</tbody>
          </table></div>
          ${isMuhtamim ? `<form id="teach-form"><input type="hidden" name="id">
            <div class="grid2">
              <div><label>শিক্ষকের নাম *</label><input name="name" required></div>
              <div><label>পদ</label><input name="designation" placeholder="যেমন: মুহাদ্দিস"></div>
              <div><label>মোবাইল</label><input name="mobile" inputmode="tel" placeholder="01XXXXXXXXX"></div>
              <div><label>যোগদানের তারিখ</label><input name="joining_date" type="date"></div>
              <div><label>মাসিক বেতন (টাকা)</label><input name="monthly_salary" type="number" min="0" step="any" inputmode="decimal"></div>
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
        <p class="muted">আপনার মাদ্রাসার সব তথ্য (ছাত্র, ফি, হাজিরা, হিসাব, পরীক্ষা, লাইব্রেরি —
        সব টেবিল) একটা JSON ফাইলে ডাউনলোড হবে। নিরাপত্তার জন্য ব্যাকআপে
        <strong>PIN hash, লগইন session ও বিকাশের স্ক্রিনশট থাকে না</strong> —
        তাই restore-এর পর অভিভাবকদের পিন আবার বসাতে হবে।</p>
        <div id="bkp-msg"></div>
        <div class="btn-row"><button class="btn" id="bkp-download">ব্যাকআপ ডাউনলোড করুন</button></div>
      </section>
      <section class="card"><h2>ব্যাকআপ থেকে restore</h2>
        ${alertBox("error", "সতর্কতা: restore করলে এই মাদ্রাসার বর্তমান সব ডাটা মুছে গিয়ে ব্যাকআপের ডাটা বসবে। এটা ফেরত আনা যাবে না। আগে বর্তমান ডাটার ব্যাকআপ ডাউনলোড করে রাখুন। অন্য মাদ্রাসার ডাটা এতে ছোঁয়া হবে না।")}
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
      if (!confirm(`সত্যিই restore করবেন?${from}\nএই মাদ্রাসার বর্তমান সব ডাটা মুছে ব্যাকআপের ডাটা বসবে।`)) return;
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
        await loadSite();
      } catch (e) { msg.innerHTML = alertBox("error", e.message); }
      finally { btn.disabled = false; btn.textContent = "restore করুন"; }
    };
  }

  // ---------- অ্যাডমিন: SMS পাঠানো + গেট SMS সেটিংস ----------
  async function pageAdminSms() {
    if (!adminGuard()) return;
    if (!moduleOn("sms")) { location.hash = "#/admin/students"; return; }
    if (roleBlock("sms", ["muhtamim"],
      "SMS পাঠানো ও সেটিংস শুধু মুহতামিম দেখতে ও বদলাতে পারেন।")) return;
    adminShell("sms", `<div class="spinner">লোড হচ্ছে…</div>`);
    try {
      const softSms = async (fn) => { try { return await fn(); } catch (_) { return null; } };
      const [s, log, classes, myMobile] = await Promise.all([
        API.rpc("admin_get_sms_settings", { p_token: store.admin.token }),
        API.rpc("admin_list_sms_log", { p_token: store.admin.token }),
        softSms(() => API.rpc("admin_list_classes", { p_token: store.admin.token })),
        softSms(() => API.rpc("admin_my_mobile", { p_token: store.admin.token })),
      ]);
      const classOptions = (classes || []).map((c) =>
        `<option value="${c.id}">${esc(c.name)}${c.section ? " (" + esc(c.section) + ")" : ""}</option>`).join("");
      adminShell("sms", `
        <section class="card"><h2>অভিভাবকদের SMS পাঠান</h2>
          <div id="send-msg"></div>
          <label>কাদের কাছে যাবে</label>
          <select id="send-class">
            <option value="">সব অভিভাবক</option>${classOptions}
          </select>
          <label>বার্তা</label>
          <textarea id="send-body" rows="3" placeholder="যেমন: আসসালামু আলাইকুম, আগামীকাল মাদ্রাসা বন্ধ থাকবে।"></textarea>
          <p class="muted" id="send-estimate">প্রাপক গোনা হচ্ছে…</p>
          <div class="btn-row"><button class="btn" id="send-btn" type="button">SMS পাঠান</button></div>
          <p class="muted">একই নম্বরে একবারই যাবে। SMS পাঠাঙ্গনের সিম থেকে যাবে,
          খরচ ব্যবহার অনুযায়ী আলাদা হিসাব হবে।</p>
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
      // ----- অভিভাবকদের SMS: সংখ্যা ও খরচের হিসাব, তারপর পাঠানো -----
      const sendClass = document.getElementById("send-class");
      const sendBody = document.getElementById("send-body");
      const sendEstimate = document.getElementById("send-estimate");
      const sendMsg = document.getElementById("send-msg");
      let recipientCount = null;
      const smsParts = (text) => {
        const t = (text || "").trim();
        if (!t) return 0;
        const unicode = /[^\x00-\x7F]/.test(t);
        return Math.max(1, Math.ceil(t.length / (unicode ? 70 : 160)));
      };
      const refreshEstimate = async () => {
        try {
          const r = await API.rpc("sms_recipient_count", {
            p_token: store.admin.token,
            p_class_id: sendClass.value || null,
          });
          recipientCount = r.recipients;
          const parts = smsParts(sendBody.value) || 1;
          const cost = (recipientCount * parts * 0.10).toFixed(2);
          sendEstimate.textContent =
            "প্রাপক " + bnDigits(recipientCount) + " জন" +
            (r.invalid ? " (ভুল নম্বর " + bnDigits(r.invalid) + "টি বাদ যাবে)" : "") +
            " · বার্তা " + bnDigits(parts) + " ভাগ" +
            " · আনুমানিক খরচ ৳" + bnDigits(cost);
        } catch (e) {
          recipientCount = null;
          sendEstimate.textContent = "প্রাপকের সংখ্যা এখন জানা যাচ্ছে না।";
        }
      };
      sendClass.onchange = refreshEstimate;
      sendBody.oninput = refreshEstimate;
      refreshEstimate();
      const sendBtn = document.getElementById("send-btn");
      sendBtn.onclick = async () => {
        const body = sendBody.value.trim();
        if (!body) { sendMsg.innerHTML = alertBox("error", "আগে বার্তা লিখুন।"); return; }
        if (!confirm("SMS পাঠাবেন? প্রাপক " +
            (recipientCount == null ? "—" : bnDigits(recipientCount)) + " জন।")) return;
        sendBtn.disabled = true; sendBtn.textContent = "পাঠানো হচ্ছে…";
        try {
          const r = await API.rpc("sms_enqueue_bulk", {
            p_token: store.admin.token, p_body: body,
            p_class_id: sendClass.value || null,
          });
          sendMsg.innerHTML = alertBox("ok",
            bnDigits(r.queued) + "টি SMS পাঠানোর তালিকায় রাখা হয়েছে। " +
            "ফোনের অ্যাপ থেকে একে একে যাবে, একটু সময় লাগতে পারে।");
          sendBody.value = ""; refreshEstimate();
        } catch (e) { sendMsg.innerHTML = alertBox("error", e.message); }
        finally { sendBtn.disabled = false; sendBtn.textContent = "SMS পাঠান"; }
      };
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
    // আইডি কার্ড মডিউল বন্ধ থাকলে সার্ভার থেকেই আটকাবে
    if (store.admin && store.admin.role !== "super_admin") {
      try {
        await API.rpc("admin_check_module",
          { p_token: store.admin.token, p_key: "id_card" });
      } catch (e) {
        if (!/admin_check_module|schema cache|Could not find/i.test(e.message)) {
          alert(e.message);
          return;
        }
      }
    }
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
    ["teachers", "শিক্ষক ও বেতন"]];
  const CORE_MODULES = ["attendance", "fees", "notices", "teachers"];
  const ROLE_NAMES = { super_admin: "সুপার অ্যাডমিন", muhtamim: "প্রতিষ্ঠান অ্যাডমিন",
    accountant: "হিসাবরক্ষক", teacher: "শিক্ষক" };
  const AUDIT_NAMES = { institution_create: "প্রতিষ্ঠান তৈরি",
    institution_update: "প্রতিষ্ঠানের তথ্য বদল", template_set: "টেমপ্লেট বাছাই",
    module_set: "মডিউল চালু/বন্ধ", admin_create: "অ্যাডমিন অ্যাকাউন্ট তৈরি",
    super_admin_create: "সুপার অ্যাডমিন অ্যাকাউন্ট তৈরি",
    admin_pin_reset: "PIN রিসেট", admin_set_active: "অ্যাকাউন্ট চালু/বন্ধ",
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

  async function pageSuper() {
    if (!store.admin || store.admin.role !== "super_admin") { location.hash = "#/super-login"; return; }
    shell(`<div class="spinner">লোড হচ্ছে…</div>`, null, true);
    const tok = store.admin.token;
    const soft = async (fn) => { try { return { ok: true, data: await fn() }; }
      catch (e) { return { ok: false, error: e }; } };
    try {
      const [list, leadsR, supersR, auditR, payR, smsOutR] = await Promise.all([
        API.rpc("super_list_madrasas", { p_token: tok }),
        soft(() => API.rpc("super_list_leads", { p_token: tok, p_limit: 100 })),
        soft(() => API.rpc("super_list_admins", { p_token: tok, p_madrasa: null })),
        soft(() => API.rpc("super_list_audit", { p_token: tok, p_limit: 50 })),
        soft(() => API.rpc("super_payment_list", { p_token: tok })),
        soft(() => API.rpc("sms_outbox_status", { p_token: tok })),
      ]);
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
      const payPending = payOrders.filter((o) =>
        o.status === "submitted" || o.status === "amount_mismatch" ||
        o.status === "sender_mismatch").length;
      const sqlNote = (!leadsR.ok || !supersR.ok || !auditR.ok)
        ? `<div class="alert info">কিছু অংশ এখনো আসছে না — step9.sql ডেটাবেসে চালানো হয়েছে কিনা দেখুন।</div>` : "";

      const moduleChecks = MODULES.map(([k, t]) =>
        `<label class="super-check"><input type="checkbox" data-new-module="${k}"
          ${CORE_MODULES.includes(k) ? "checked" : ""}> ${t}
          ${CORE_MODULES.includes(k) ? `<span class="badge">মূল অংশ</span>` : ""}</label>`).join("");

      const createForm = `
      <section class="card" id="create-card" hidden>
        <h2>নতুন প্রতিষ্ঠান তৈরি</h2>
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

      const leadsSection = `
      <section class="card" id="leads-card">
        <h2>লিড ${newLeads ? `<span class="badge warn">নতুন ${bnDigits(newLeads)}টি</span>` : ""}</h2>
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
          <td><span class="badge ${st[1]}">${esc(st[0])}</span>
            ${(o.is_test || o.matched_sms_is_test)
              ? ` <span class="badge warn">টেস্ট</span>` : ""}
            ${o.note ? `<br><span class="muted">${esc(o.note)}</span>` : ""}</td>
          <td>${esc(superDateTime(o.created_at))}</td>
          <td><span class="pay-actions">
            <input data-pay-note="${o.id}" placeholder="নোট (ঐচ্ছিক)" aria-label="নোট"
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
        <h2>পেমেন্ট ${payPending ? `<span class="badge warn">অপেক্ষমাণ ${bnDigits(payPending)}টি</span>` : ""}</h2>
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
            ${au.is_active ? `<span class="badge">চালু</span>` : `<span class="badge off">বন্ধ</span>`}</span>
          <span class="super-admin-actions">
            <input type="password" inputmode="numeric" placeholder="নতুন PIN"
              data-pin-for="${au.id}" dir="ltr" aria-label="নতুন PIN">
            <button class="btn plain small" data-reset-pin="${au.id}">PIN রিসেট</button>
            <button class="btn plain small" data-admin-active="${au.id}"
              data-on="${au.is_active}">${au.is_active ? "বন্ধ করুন" : "চালু করুন"}</button>
          </span>
        </div>`;

      const supersSection = `
      <section class="card" id="supers-card">
        <h2>সুপার অ্যাডমিন অ্যাকাউন্ট</h2>
        <div id="supers-msg"></div>
        ${supersR.ok ? (superAdmins.length ? superAdmins.map(adminRow).join("")
          : `<p class="muted">কোনো সুপার অ্যাডমিন অ্যাকাউন্ট পাওয়া যায়নি।</p>`)
          : `<p class="muted">তালিকা এখন আসছে না।</p>`}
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
        <h2>কাজের রেকর্ড</h2>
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
        <h2>ট্রায়াল ফলো-আপ — আজ ফোন করুন</h2>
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
      const payTodaySum = payToday
        .filter((o) => o.status !== "rejected")
        .reduce((sum, o) => sum + Number(o.amount || 0), 0);
      const trialRunning = list.filter((m) => {
        if (!m.is_trial) return false;
        const d = trialDaysLeft(m);
        return d === null || d >= 0;
      }).length;
      const smsQueued = smsOutR.ok ? (smsOutR.data.queued || 0) : 0;
      const summaryCards = [
        ["institutions", "মোট প্রতিষ্ঠান", bnDigits(list.length),
          "চালু " + bnDigits(list.filter((m) => m.is_active).length) + "টি · বন্ধ " +
            bnDigits(list.filter((m) => !m.is_active).length) + "টি"],
        ["leads", "চলমান ট্রায়াল", bnDigits(trialRunning),
          trialCallList.length
            ? "আজ ফোন করুন " + bnDigits(trialCallList.length) + "টিতে"
            : "আজ ফোন করার কেউ নেই"],
        ["leads", "নতুন লিড", leadsR.ok ? bnDigits(newLeads) : "—",
          leadsR.ok ? "মোট লিড " + bnDigits(leads.length) + "টি" : "তালিকা আসছে না"],
        ["sms", "অপেক্ষমাণ SMS", smsOutR.ok ? bnDigits(smsQueued) : "—",
          smsOutR.ok
            ? "আজ পাঠানো " + bnDigits(smsOutR.data.sent_today || 0) + "টি"
            : "অবস্থা আসছে না"],
        ["payment", "আজকের পেমেন্ট", payR.ok ? taka(payTodaySum) : "—",
          payR.ok
            ? bnDigits(payToday.length) + "টি অর্ডার · অপেক্ষমাণ " +
              bnDigits(payPending) + "টি"
            : "তালিকা আসছে না"],
      ];
      const summarySection = `<div class="super-summary">${summaryCards.map(
        ([tab, label, value, sub]) => `<button type="button" class="super-stat"
          data-super-goto="${tab}" aria-label="${label}: ${value}। ${sub}">
          <span class="super-stat-label">${label}</span>
          <strong>${value}</strong>
          <span class="super-stat-sub">${sub}</span>
        </button>`).join("")}</div>`;

      const smsSection = smsOutR.ok ? `<section class="card"><h2>SMS আউটবক্স</h2>
          <div class="super-summary super-summary-4">
            <div class="super-stat"><span class="super-stat-label">অপেক্ষমাণ</span>
              <strong>${bnDigits(smsOutR.data.queued || 0)}</strong></div>
            <div class="super-stat"><span class="super-stat-label">পাঠানো হচ্ছে</span>
              <strong>${bnDigits(smsOutR.data.sending || 0)}</strong></div>
            <div class="super-stat"><span class="super-stat-label">আজ পাঠানো হয়েছে</span>
              <strong>${bnDigits(smsOutR.data.sent_today || 0)}</strong></div>
            <div class="super-stat"><span class="super-stat-label">আজ ব্যর্থ</span>
              <strong>${bnDigits(smsOutR.data.failed_today || 0)}</strong></div>
          </div>
          <p class="muted">নিজের সিমের ফোন অ্যাপ থেকে SMS যায়; অপেক্ষমাণ বাড়তে থাকলে
          ফোনটা চালু ও অনলাইন আছে কিনা দেখুন।</p></section>`
        : `<section class="card"><h2>SMS আউটবক্স</h2>
          <p class="muted">SMS আউটবক্সের অবস্থা এখন আসছে না — SMS-এর SQL
          ডেটাবেসে চালানো হয়েছে কিনা দেখুন।</p></section>`;

      // ----- ট্যাব (শেষ খোলা ট্যাব মনে থাকে) -----
      const SUPER_TABS = [
        ["institutions", "প্রতিষ্ঠান", 0],
        ["payment", "পেমেন্ট", payPending],
        ["leads", "লিড ও ট্রায়াল", newLeads + trialCallList.length],
        ["sms", "SMS", smsQueued],
        ["accounts", "অ্যাকাউন্ট ও রেকর্ড", 0],
      ];
      let superTab = "institutions";
      try {
        const savedTab = localStorage.getItem("pa_super_tab");
        if (SUPER_TABS.some(([k]) => k === savedTab)) superTab = savedTab;
      } catch (_) { /* localStorage না থাকলে প্রথম ট্যাব */ }
      const tabBar = `<div class="super-tabs" role="tablist" aria-label="সুপার অ্যাডমিন অংশ">
        ${SUPER_TABS.map(([k, label, count]) => `<button type="button" role="tab"
          class="super-tab${k === superTab ? " on" : ""}" data-super-tab="${k}"
          aria-selected="${k === superTab}">${label}${count
            ? ` <span class="badge warn">${bnDigits(count)}</span>` : ""}</button>`).join("")}
      </div>`;
      const panel = (k, html) => `<div role="tabpanel" data-super-panel="${k}"${
        k === superTab ? "" : " hidden"}>${html}</div>`;

      shell(`<div class="super-dash">
        <section class="card super-head">
          <div class="super-head-row">
            <div><h2>সুপার অ্যাডমিন</h2>
            <p class="muted">সব প্রতিষ্ঠান, পেমেন্ট, লিড, SMS ও অ্যাকাউন্ট এক জায়গায়।</p></div>
            <span class="super-head-actions">
              <button class="btn" id="add-institution">+ নতুন প্রতিষ্ঠান</button>
              <button class="btn plain" id="super-logout">লগআউট</button>
            </span>
          </div>
          ${sqlNote}<div id="super-msg"></div>
          ${summarySection}
        </section>
        ${tabBar}
        ${panel("institutions", createForm + (list.length
          ? list.map(institutionCard).join("")
          : `<section class="card"><p class="muted">এখনো কোনো প্রতিষ্ঠান নেই।
              উপরের "+ নতুন প্রতিষ্ঠান" বোতামে প্রথম প্রতিষ্ঠান তৈরি করুন।</p></section>`))}
        ${panel("payment", paymentSection)}
        ${panel("leads", leadsSection + (trialSection ||
          `<section class="card"><h2>ট্রায়াল ফলো-আপ</h2>
            <p class="muted">আজ ফোন করার মতো ট্রায়াল প্রতিষ্ঠান নেই।</p></section>`))}
        ${panel("sms", smsSection)}
        ${panel("accounts", supersSection + auditSection)}
        </div>`, null, true);

      // ট্যাব বদল: পেজ আবার লোড না করে শুধু অংশ দেখানো/লুকানো
      const showSuperTab = (k) => {
        if (!SUPER_TABS.some(([key]) => key === k)) k = "institutions";
        superTab = k;
        try { localStorage.setItem("pa_super_tab", k); } catch (_) { /* মনে না থাকলেও চলবে */ }
        document.querySelectorAll("[data-super-tab]").forEach((b) => {
          const on = b.dataset.superTab === k;
          b.classList.toggle("on", on);
          b.setAttribute("aria-selected", String(on));
        });
        document.querySelectorAll("[data-super-panel]").forEach((el) => {
          el.hidden = el.dataset.superPanel !== k;
        });
      };
      document.querySelectorAll("[data-super-tab]").forEach((b) =>
        b.onclick = () => showSuperTab(b.dataset.superTab));
      document.querySelectorAll("[data-super-goto]").forEach((b) =>
        b.onclick = () => {
          showSuperTab(b.dataset.superGoto);
          const bar = document.querySelector(".super-tabs");
          if (bar) bar.scrollIntoView({ behavior: "smooth", block: "start" });
        });

      const msg = document.getElementById("super-msg");
      const showMsg = (kind, text) => { msg.innerHTML = alertBox(kind, text);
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
        const RESERVED_SLUGS = ["school", "madrasa", "id-card", "payment", "preview", "super-admin", "api", "images", "css", "js", "fonts", "img", "assets", "admin", "superadmin", "porichalona", "index", "robots", "sitemap", "favicon", "config", "app", "style", "voice", "lang", "lang-dict", "id-cards", "login", "register", "about", "contact", "help", "support", "www", "mail", "ftp", "blog", "news", "shop", "store", "pricing", "packages", "features", "templates", "template", "demo", "sample", "namuna", "test", "pathangon", "institute", "account", "accounts", "dashboard", "super", "guardian", "teacher", "student", "students", "admission", "notice", "notices", "gallery", "routine", "result", "results", "exam", "exams", "library", "donation", "zakat", "fee", "fees", "attendance", "settings", "profile", "home", "main", "public", "private", "static", "media", "files", "file", "upload", "uploads", "download", "downloads", "vercel"];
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
          pageSuper();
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
          pageSuper();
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
            pageSuper();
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
      shell(`<section class="card">${alertBox("error", e.message)}</section>`, null, true);
    }
  }

  // ---------- রাউটিং ----------
  async function loadSite() {
    if (!API.configured()) { site = null; return; }
    try { site = await API.rpc("public_site", { p_slug: API.slug }); }
    catch (_) { site = null; }
  }
  async function route() {
    const h = location.hash || "#/";
    if (site === null && API.configured()) await loadSite();
    if (h === "#/" || h === "") { pageHome(); applySectionVisibility(); }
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
    else if (h === "#/guardian") pageGuardian();
    else if (h === "#/super") pageSuper();
    else if (h === "#/admin" || h === "#/admin/students") pageAdminStudents();
    else if (h === "#/admin/applications") pageAdminApplications();
    else if (h === "#/admin/classes") pageAdminClasses();
    else if (h === "#/admin/attendance") pageAdminAttendance();
    else if (h === "#/admin/fees") pageAdminFees();
    else if (h === "#/admin/donors") pageAdminDonors();
    else if (h === "#/admin/accounts") pageAdminAccounts();
    else if (h === "#/admin/exams") pageAdminExams();
    else if (h === "#/admin/routine") pageAdminRoutine();
    else if (h === "#/admin/leave") pageAdminLeave();
    else if (h === "#/admin/bkash") pageAdminBkash();
    else if (h === "#/admin/library") pageAdminLibrary();
    else if (h === "#/admin/gallery") pageAdminGallery();
    else if (h === "#/admin/files") pageAdminFiles();
    else if (h === "#/admin/notices") pageAdminNotices();
    else if (h === "#/admin/teachers") pageAdminTeachers();
    else if (h === "#/admin/reports") pageAdminReports();
    else if (h === "#/admin/backup") pageAdminBackup();
    else if (h === "#/admin/sms") pageAdminSms();
    else if (h === "#/admin/subscription") pageAdminSubscription();
    else if (h === "#/admin/settings") pageAdminSettings();
    else if (h === "#/admin/sajan") pageAdminSajan();
    else { pageHome(); applySectionVisibility(); }
  }
  window.addEventListener("hashchange", route);
  route();
})();
