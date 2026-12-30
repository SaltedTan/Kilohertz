// This silent simulation never queries Music or changes the visitor's audio.
(() => {
  const find = (selector) => document.querySelector(selector);
  const menu = find(".menurate");
  const popover = find("#reading");
  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  const tracks = [...document.querySelectorAll(".track")];
  const toggles = document.querySelectorAll(".auto");

  function showMenu(open) {
    menu.setAttribute("aria-expanded", open);
    popover.hidden = !open;
  }
  menu.addEventListener("click", () => showMenu(popover.hidden));
  document.addEventListener("keydown", (event) => {
    if (event.key !== "Escape") return;
    if (!popover.hidden && (popover.contains(event.target) || event.target === menu)) {
      showMenu(false);
      menu.focus();
    }
  });

  // Connect the selected row to the headphones, even as the layout resizes.
  const signal = find(".sound");
  const strands = Array.from({ length: 27 }, () => document.createElementNS(signal.namespaceURI, "path"));
  signal.querySelector("g").append(...strands);
  function drawWave() {
    const box = signal.getBoundingClientRect();
    if (!box.width) return;
    const track = tracks[selected].getBoundingClientRect();
    const from = track.top + track.height / 2 - box.top;
    const to = box.height * 0.56;
    const frequency = [5, 3, 4][selected];
    strands.forEach((line, index) => {
      const i = index - 13;
      const points = [];
      for (let x = 0; x <= 300; x += 2) {
        const u = x / 300;
        const center = from + (to - from) * u * u * (3 - 2 * u);
        const volume = (Math.sin(Math.PI * u) * box.width) / 300;
        const phase = Math.PI * u * frequency + i * 0.089;
        const y = center + volume * ((38 + i * 1.45) * Math.sin(phase) + i * 0.62);
        points.push((u * box.width).toFixed(1) + "," + y.toFixed(1));
      }
      line.setAttribute("d", "M" + points.join(" "));
    });
  }

  const rate = (index) => parseFloat(tracks[index].querySelector("small").textContent);
  let selected = 0;
  let output = rate(selected);
  let automatic = true;
  let timer;

  function render() {
    const music = rate(selected);
    const switching = automatic && music !== output;
    const state = !automatic ? "monitor" : switching ? "switching" : "check";
    const label = { monitor: "Monitor Only", switching: "Switching…", check: "Sample rates match" }[state];
    const title = tracks[selected].querySelector("span").textContent;
    find(".state strong").textContent = label;
    find(".state use").setAttribute("href", "#" + state);
    find(".output-label").textContent = automatic ? "Mac output" : "Fixed output";
    document.body.dataset.state = state;
    document.querySelectorAll("[data-output]").forEach((el) => (el.textContent = output));
    toggles.forEach((toggle) => toggle.setAttribute("aria-checked", automatic));
    // Announce the final result once, even when listeners skip several tracks.
    if (!switching) {
      find("#announcement").textContent =
        title + ". Music " + music + " kHz. Output " + output + " kHz. " + label;
    }
  }

  function match() {
    clearTimeout(timer);
    render();
    if (automatic && output !== rate(selected)) {
      timer = setTimeout(
        () => {
          output = rate(selected);
          render();
        },
        reduced.matches ? 100 : 540,
      );
    }
  }
  function choose(index) {
    if (selected === index) return;
    selected = index;
    drawWave();
    const track = tracks[selected];
    document.body.dataset.track = selected;
    find(".song b").textContent = track.querySelector("span").textContent;
    find(".cover").src = track.querySelector("img").src;
    document.querySelectorAll("[data-music]").forEach((el) => (el.textContent = rate(selected)));
    tracks.forEach((el) => el.setAttribute("aria-pressed", el === track));
    match();
    document.dispatchEvent(new CustomEvent("demo-track", { detail: index }));
  }

  toggles.forEach((toggle) =>
    toggle.addEventListener("click", () => {
      automatic = !automatic;
      match();
    }),
  );
  tracks.forEach((track, i) => track.addEventListener("click", () => choose(i)));
  find(".prev").addEventListener("click", () => choose((selected + tracks.length - 1) % tracks.length));
  find(".next").addEventListener("click", () => choose((selected + 1) % tracks.length));
  document.body.classList.add("demo-ready");
  new ResizeObserver(drawWave).observe(signal);
})();
