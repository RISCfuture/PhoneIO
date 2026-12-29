// Ties each story's stage to the beat being read: the beat crossing the reading line is marked
// current, and the parts of the stage whose range holds its scene are turned on. A beat with an
// intro plays through its scenes, one at a time, each time it is read. The header's link to the
// section being read is marked current.

const narrow = window.matchMedia("(max-width: 820px)");
const stillness = window.matchMedia("(prefers-reduced-motion: reduce)");
const introPace = 900;

function show(stage, scene) {
  for (const part of stage.querySelectorAll("[data-from]")) {
    const isOn = scene >= Number(part.dataset.from) && scene <= Number(part.dataset.until);
    part.classList.toggle("on", isOn);
  }
}

function follow(story) {
  const stage = story.querySelector("[data-stage]");
  const beats = [...story.querySelectorAll("[data-scene]")];
  let observer;
  let current;
  let intro = [];

  const play = (scenes) => {
    show(stage, scenes[0]);
    intro = scenes.slice(1).map((scene, index) =>
      setTimeout(() => show(stage, scene), (index + 1) * introPace),
    );
  };

  const read = (beat) => {
    if (beat === current) return;
    current = beat;
    intro.forEach(clearTimeout);
    for (const other of beats) other.classList.toggle("is-current", other === beat);
    if (beat.dataset.intro && !stillness.matches) {
      play(beat.dataset.intro.split(" ").map(Number));
    } else {
      show(stage, Number(beat.dataset.scene));
    }
  };

  const watch = () => {
    observer?.disconnect();
    // On a narrow screen the stage covers the top half, so the reading line sits below it.
    const line = narrow.matches ? "-72% 0px -27% 0px" : "-50% 0px -49% 0px";
    observer = new IntersectionObserver(
      (entries) => {
        const entering = entries.find((entry) => entry.isIntersecting);
        if (entering) read(entering.target);
      },
      { rootMargin: line },
    );
    for (const beat of beats) observer.observe(beat);
  };

  read(beats[0]);
  story.classList.add("story-live");
  watch();
  narrow.addEventListener("change", watch);
}

for (const story of document.querySelectorAll("[data-story]")) follow(story);

function markCurrentSection() {
  const links = [...document.querySelectorAll('.site-nav a[href^="#"]')];
  const sections = links.map((link) => document.querySelector(link.getAttribute("href")));
  const inView = new Set();

  const mark = () => {
    const current = sections.findLast((section) => inView.has(section));
    links.forEach((link, index) => {
      if (sections[index] === current) link.setAttribute("aria-current", "true");
      else link.removeAttribute("aria-current");
    });
  };

  const observer = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) inView.add(entry.target);
        else inView.delete(entry.target);
      }
      mark();
    },
    { rootMargin: "-50% 0px -49% 0px" },
  );
  for (const section of sections) observer.observe(section);
}

markCurrentSection();
