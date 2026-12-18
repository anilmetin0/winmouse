const root = document.documentElement;
const tr = root.lang === "tr";
const repo = "anilmetin0/winmouse";

// Copy the Homebrew and build commands
for (const btn of document.querySelectorAll("[data-copy]")) {
  const label = btn.querySelector(".lbl");
  btn.addEventListener("click", async () => {
    const text = document.getElementById(btn.dataset.copy).textContent.trim();
    try {
      await navigator.clipboard.writeText(text);
      btn.classList.add("done");
      label.textContent = tr ? "Kopyalandı" : "Copied";
    } catch {
      label.textContent = tr ? "Kopyalanamadı, metni seçip kopyalayın" : "Copy failed, select the text";
    }
    clearTimeout(btn.t);
    btn.t = setTimeout(() => {
      btn.classList.remove("done");
      label.textContent = btn.dataset.label;
    }, 2200);
  });
}

// The download buttons follow the latest stable release. The static links also work offline.
fetch(`https://api.github.com/repos/${repo}/releases/latest`)
  .then((r) => (r.ok ? r.json() : Promise.reject()))
  .then((release) => {
    if (release.draft || release.prerelease) return;
    const dmg = release.assets?.find((a) => /^WinMouse-.+\.dmg$/.test(a.name));
    for (const a of document.querySelectorAll('[data-asset="dmg"]')) a.href = dmg ? dmg.browser_download_url : release.html_url;
    const version = release.tag_name.replace(/^v/, "");
    for (const el of document.querySelectorAll("[data-version]")) el.textContent = version;
  })
  .catch(() => {});

// Keep stars independent of release data. Shared IPs can hit GitHub's rate limit.
async function refreshStars() {
  for (const url of [`https://api.github.com/repos/${repo}`, `https://img.shields.io/github/stars/${repo}.json`]) {
    try {
      const response = await fetch(url, { cache: "no-cache", signal: AbortSignal.timeout(5000) });
      if (!response.ok) continue;
      const data = await response.json();
      const stars = data.stargazers_count ?? (/^\d+$/.test(data.message) ? Number(data.message) : null);
      if (!Number.isSafeInteger(stars) || stars < 0) continue;
      for (const el of document.querySelectorAll("[data-stars]")) el.textContent = stars.toLocaleString(root.lang);
      return;
    } catch {}
  }
}

refreshStars();
let checkedAt = Date.now();
document.addEventListener("visibilitychange", () => {
  if (!document.hidden && Date.now() - checkedAt >= 60000) {
    checkedAt = Date.now();
    refreshStars();
  }
});

// The other language's link keeps the section you are reading.
const sections = [...document.querySelectorAll("main section[id]")];
const here = () => {
  const current = sections.filter((s) => s.getBoundingClientRect().top <= innerHeight * 0.4).pop();
  return current ? "#" + current.id : "";
};
for (const link of document.querySelectorAll("a[hreflang]")) {
  for (const type of ["pointerdown", "focus", "click"]) link.addEventListener(type, () => { link.hash = here(); });
}

// Phone menu
const menu = document.querySelector(".sections-toggle");
if (menu) {
  const close = () => menu.setAttribute("aria-expanded", "false");
  matchMedia("(max-width: 900px)").addEventListener("change", close);
  menu.addEventListener("click", () => menu.setAttribute("aria-expanded", menu.getAttribute("aria-expanded") !== "true"));
  document.addEventListener("click", (e) => { if (!menu.contains(e.target) || e.target.closest("#sections a")) close(); });
  document.addEventListener("focusin", (e) => { if (!e.target.closest("#sections, .sections-toggle")) close(); });
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && menu.getAttribute("aria-expanded") === "true") {
      close();
      menu.focus();
    }
  });
}

// Story: the step that crosses the middle of the window picks the screenshot. On narrow screens
// the pinned stage is hidden and every step shows its own screenshot, so nothing needs to run.
const story = document.querySelector(".story");
if (story) {
  const steps = [...story.querySelectorAll(".step")];
  const select = () => {
    const line = innerHeight / 2;
    const current = Math.max(0, steps.findLastIndex((s) => s.getBoundingClientRect().top <= line));
    if (Number(story.dataset.step) === current) return;
    story.dataset.step = current;
    steps.forEach((s, j) => (j === current ? s.setAttribute("aria-current", "step") : s.removeAttribute("aria-current")));
  };
  // One thin band in the middle of the window; positions are read only when a step crosses it.
  const observer = new IntersectionObserver(select, { rootMargin: "-50% 0px -50% 0px" });
  steps.forEach((s) => observer.observe(s));
}
