// Language switching for the privacy and support pages. Each language's copy lives in the HTML as a
// [data-lang-block] element so the pages still read in Chinese without JavaScript; this only shows one.
// Shares the "shiftlog-language" key with script.js, so the choice carries between these pages and the home page.
(() => {
  const supported = ["zh", "ja", "ko", "en"];
  const htmlLang = { zh: "zh-CN", ja: "ja-JP", ko: "ko-KR", en: "en" };
  const root = document.documentElement;
  const description = document.querySelector('meta[name="description"]');

  function setLanguage(language) {
    const lang = supported.includes(language) ? language : "zh";
    const key = lang.charAt(0).toUpperCase() + lang.slice(1);
    root.lang = htmlLang[lang];
    if (root.dataset["title" + key]) document.title = root.dataset["title" + key];
    if (description && root.dataset["description" + key]) description.content = root.dataset["description" + key];
    document.querySelectorAll("[data-lang-block]").forEach((element) => {
      element.hidden = element.dataset.langBlock !== lang;
    });
    document.querySelectorAll("[data-lang]").forEach((button) => {
      button.setAttribute("aria-pressed", String(button.dataset.lang === lang));
    });
    try { localStorage.setItem("shiftlog-language", lang); } catch (_) {}
  }

  document.querySelectorAll("[data-lang]").forEach((button) => {
    button.addEventListener("click", () => setLanguage(button.dataset.lang));
  });

  // ?lang=ja|ko|en|zh wins (handy for per-locale App Store links), then the saved choice, then the browser.
  let initial = "zh";
  try {
    const requested = new URLSearchParams(window.location.search).get("lang");
    const browser = (navigator.language || "").toLowerCase();
    initial = (supported.includes(requested) && requested)
      || localStorage.getItem("shiftlog-language")
      || (browser.startsWith("ja") ? "ja" : browser.startsWith("ko") ? "ko" : browser.startsWith("en") ? "en" : "zh");
  } catch (_) {}
  setLanguage(initial);
})();
