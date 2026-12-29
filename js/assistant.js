// প্রতিষ্ঠানের ওয়েবসাইটের সহকারী — সব টেমপ্লেটে অটো (step28)
// টেমপ্লেট আলাদা করে বদলাতে হয় না: এই ফাইল একবার বসলেই প্রতিটি
// প্রতিষ্ঠানের সাইটে সহকারী আসে, নাম-তথ্য ওই প্রতিষ্ঠানের নিজের
// (slug দিয়ে সার্ভার থেকে)। শুধু পাবলিক পেজে; অ্যাডমিন/অভিভাবক/
// সুপার প্যানেলে নয়। প্রিভিউ পেজে নেই — সেখানে নমুনা তথ্য, আসল
// প্রতিষ্ঠান নয় বলে সহকারী বসানো হয়নি।
(function () {
  "use strict";
  var slug = (window.API && window.API.slug) || "";
  if (!slug) return;
  // API দোকানের প্রজেক্টে (pathangon.com/api/...); প্রতিষ্ঠানের সাইট
  // pathangon.com/<slug> হলে একই origin, সরাসরি institute ডোমেইনে
  // খুললে pathangon.com-এ ডাক যাবে (CORS সার্ভারে খোলা)।
  var API_BASE = location.hostname === "pathangon.com" ||
    location.hostname === "www.pathangon.com"
    ? "" : "https://pathangon.com";
  window.PA_ASSISTANT_API = API_BASE;
  window.PA_ASSISTANT_SLUG = slug;

  var btn = document.createElement("button");
  btn.type = "button";
  btn.id = "pa-support-btn";
  btn.className = "pa-support-btn";
  btn.setAttribute("aria-expanded", "false");
  btn.setAttribute("aria-label", "সহকারীর সঙ্গে কথা বলুন");
  btn.innerHTML =
    '<svg viewBox="0 0 24 24" width="22" height="22" fill="none" ' +
    'stroke="currentColor" stroke-width="1.8" stroke-linecap="round" ' +
    'stroke-linejoin="round" aria-hidden="true">' +
    '<path d="M21 11.5a8.38 8.38 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 ' +
    '8.38 8.38 0 0 1-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 0 1-.9-3.8 ' +
    '8.5 8.5 0 0 1 4.7-7.6 8.38 8.38 0 0 1 3.8-.9h.5a8.48 8.48 0 0 1 ' +
    '8 8v.5z"/></svg><span>সহকারী</span>';

  var panel = document.createElement("div");
  panel.id = "chat-panel";
  panel.className = "pa-chat-panel";
  panel.hidden = true;
  panel.setAttribute("role", "dialog");
  panel.setAttribute("aria-label", "প্রতিষ্ঠানের সহকারী");
  panel.innerHTML =
    '<div class="pa-chat-head"><div><strong id="pa-chat-title">সহকারী</strong>' +
    '<small id="pa-chat-sub">প্রশ্ন করুন, উত্তর পান</small></div>' +
    '<button type="button" id="chat-close" aria-label="বন্ধ করুন">' +
    '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" ' +
    'stroke="currentColor" stroke-width="2" stroke-linecap="round" ' +
    'aria-hidden="true"><path d="M18 6 6 18M6 6l12 12"/></svg>' +
    "</button></div>" +
    '<div class="pa-chat-body" id="chat-body"></div>' +
    '<form class="pa-chat-form" id="chat-form">' +
    '<input id="chat-input" type="text" maxlength="1000" ' +
    'placeholder="আপনার প্রশ্ন লিখুন…" autocomplete="off">' +
    '<button type="submit">পাঠান</button></form>';

  document.body.appendChild(btn);
  document.body.appendChild(panel);
  // ভয়েস অংশ (assistant-voice.js) এই প্যানেলেই ট্যাব বসায়
  if (window.PAAssistantVoice) window.PAAssistantVoice.init();

  var body = panel.querySelector("#chat-body");
  var form = panel.querySelector("#chat-form");
  var input = panel.querySelector("#chat-input");
  var history = [], busy = false, greeted = false;

  function instName() {
    return (window.PA_SITE && window.PA_SITE.name) || "";
  }
  function refreshTitle() {
    var name = instName();
    panel.querySelector("#pa-chat-title").textContent =
      name ? name + "-এর সহকারী" : "সহকারী";
    panel.querySelector("#pa-chat-sub").textContent =
      name || "প্রশ্ন করুন, উত্তর পান";
  }
  function greet() {
    if (greeted) return;
    greeted = true;
    var name = instName();
    addMsg("আসসালামু আলাইকুম। আমি " +
      (name ? name + "-এর সহকারী" : "এই প্রতিষ্ঠানের সহকারী") +
      ", আপনার কোন বিষয়ে সাহায্য দরকার?", "bot");
  }
  function addMsg(text, cls) {
    var div = document.createElement("div");
    div.className = "pa-msg " + cls;
    div.textContent = text;
    body.appendChild(div);
    body.scrollTop = body.scrollHeight;
    return div;
  }
  function toggle(open) {
    panel.hidden = !open;
    btn.setAttribute("aria-expanded", String(open));
    if (open) { refreshTitle(); greet(); input.focus(); }
  }
  btn.addEventListener("click", function () { toggle(panel.hidden); });
  panel.querySelector("#chat-close").addEventListener("click",
    function () { toggle(false); });

  // প্যানেল পেজে (অ্যাডমিন/অভিভাবক/সুপার/লগইন) সহকারী নয়;
  // প্রতিষ্ঠান বন্ধ থাকলেও নয়।
  function syncVisibility() {
    var h = location.hash || "#/";
    var panelPage = /^#\/(admin|guardian|super)/.test(h) ||
      h === "#porichalona" || h === "#superadmin" ||
      /^\/superadmin\/?$/.test(location.pathname);
    var inactive = window.PA_SITE && window.PA_SITE.active === false;
    var show = !panelPage && !inactive;
    btn.style.display = show ? "" : "none";
    if (!show && !panel.hidden) toggle(false);
    if (show) refreshTitle();
  }
  window.addEventListener("hashchange", syncVisibility);
  // সাইটের তথ্য লোড হলে নাম বসবে (app.js PA_SITE বসায়)
  var tries = 0;
  var waitName = setInterval(function () {
    syncVisibility();
    if (instName() || ++tries > 40) clearInterval(waitName);
  }, 500);
  syncVisibility();

  form.addEventListener("submit", function (e) {
    e.preventDefault();
    var text = input.value.trim();
    if (!text || busy) return;
    busy = true;
    input.value = "";
    addMsg(text, "user");
    var typing = addMsg("লিখছে…", "bot typing");
    fetch(API_BASE + "/api/institute-chat", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ slug: slug, message: text, history: history })
    })
      .then(function (r) {
        return r.json().then(function (data) {
          return { status: r.status, data: data };
        });
      })
      .then(function (res) {
        typing.remove();
        if (res.status === 200 && res.data.reply) {
          addMsg(res.data.reply, "bot");
          history.push(
            { role: "user", text: text },
            { role: "model", text: res.data.reply });
          history = history.slice(-8);
        } else if (res.data && res.data.error === "daily_limit") {
          addMsg("দুঃখিত, আজকের জন্য সহকারীর সীমা শেষ। অনুগ্রহ করে " +
            "প্রতিষ্ঠানে সরাসরি যোগাযোগ করুন।", "bot");
        } else if (res.data && res.data.error === "not_configured") {
          addMsg("দুঃখিত, সহকারী এখনো চালু করা হয়নি। অনুগ্রহ করে " +
            "প্রতিষ্ঠানে সরাসরি যোগাযোগ করুন।", "bot");
        } else {
          addMsg("দুঃখিত, এখন উত্তর দেওয়া যাচ্ছে না। একটু পরে আবার " +
            "চেষ্টা করুন, অথবা প্রতিষ্ঠানে সরাসরি যোগাযোগ করুন।", "bot");
        }
      })
      .catch(function () {
        typing.remove();
        addMsg("দুঃখিত, সংযোগে সমস্যা হচ্ছে। অনুগ্রহ করে প্রতিষ্ঠানে " +
          "সরাসরি যোগাযোগ করুন।", "bot");
      })
      .finally(function () { busy = false; input.focus(); });
  });
})();
