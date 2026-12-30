// The sky is a field of particles on a twisting ribbon. Draw only the sky,
// then blend it over the landscape. The controls and music demo work independently.
(() => {
  const canvas = document.querySelector(".sky canvas");
  const pause = document.querySelector(".motion");
  const reduce = matchMedia("(prefers-reduced-motion: reduce)");
  const ctx = canvas.getContext("2d", { alpha: false });
  if (!ctx) return;
  const { min, max, round, cos, sin, PI, abs } = Math,
    TAU = 2 * PI;
  let phase = 0,
    hue = 0,
    seed,
    seconds = 0;
  const rand = () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  };
  // Ridge height at evenly spaced points across dusk.webp, in ten-thousandths
  // of the full image. The canvas covers the top 49% of the image.
  // prettier-ignore
  const peaks = [
    4163, 4180, 4187, 4191, 4201, 4202, 4201, 4213, 4237, 4237, 4251, 4265, 4254, 4272, 4286,
    4319, 4327, 4341, 4358, 4377, 4383, 4384, 4411, 4442, 4463, 4481, 4489, 4508, 4510, 4523,
    4534, 4557, 4563, 4555, 4557, 4562, 4562, 4578, 4589, 4591, 4596, 4605, 4622, 4627, 4639,
    4657, 4673, 4682, 4710, 4712, 4717, 4712, 4701, 4704, 4711, 4725, 4725, 4725, 4722, 4721,
    4703, 4686, 4678, 4672, 4662, 4652, 4648, 4642, 4657, 4644, 4630, 4624, 4629, 4643, 4661,
    4649, 4634, 4626, 4621, 4606, 4586, 4587, 4582, 4578, 4589, 4589, 4581, 4560, 4553, 4538,
    4528, 4523, 4501, 4494, 4510, 4507, 4513, 4501, 4483, 4459, 4458, 4451, 4449, 4444, 4445,
    4450, 4435, 4419, 4403, 4382, 4372, 4369, 4362, 4392, 4397, 4374, 4353, 4349, 4346, 4349,
    4332, 4343, 4358, 4358, 4365, 4342, 4331, 4324, 4281, 4251, 4251, 4259, 4273, 4289, 4261,
    4244, 4237, 4240, 4264, 4303, 4341, 4343, 4362, 4389, 4407, 4415, 4427, 4436, 4430, 4438,
    4448, 4447, 4477, 4484, 4487, 4496, 4495, 4505, 4525, 4536, 4529, 4525, 4537, 4548, 4552,
    4563, 4546, 4534, 4542, 4532, 4540, 4526, 4526, 4518, 4507, 4511, 4510, 4517, 4494, 4481,
    4475, 4461, 4448, 4422, 4391, 4393, 4423, 4419, 4413, 4404, 4408, 4407, 4399, 4395, 4408,
    4421, 4423, 4426, 4417, 4414, 4430, 4437, 4450, 4457, 4456, 4452, 4462, 4462, 4492, 4481,
    4483, 4499, 4509, 4493, 4495, 4488, 4507, 4519, 4538, 4528, 4517, 4502, 4471, 4449, 4434,
    4431, 4398, 4400, 4391, 4376, 4376, 4358, 4331, 4309, 4284, 4282, 4261, 4246, 4222, 4194,
    4185, 4153, 4133, 4131, 4124, 4099, 4083, 4092, 4076, 4082, 4072, 4075, 4091, 4102, 4080,
    4062, 4056, 4054, 4073, 4086, 4087, 4095, 4088, 4079, 4052, 4033, 4023, 4007, 4003, 3976,
    3953, 3935, 3914, 3912, 3923, 3913, 3921, 3917, 3919, 3931, 3907, 3892, 3869, 3854, 3847,
    3841, 3836, 3827, 3800, 3769, 3732, 3714, 3716, 3733, 3732, 3722, 3721, 3723, 3723, 3719,
  ];
  const palettes = [
    [
      [74, 255, 198],
      [63, 208, 236],
      [177, 130, 255],
    ],
    [
      [255, 152, 113],
      [235, 110, 186],
      [121, 150, 255],
    ],
    [
      [169, 172, 255],
      [67, 212, 255],
      [98, 233, 217],
    ],
  ];
  const pixels = document.createElement("canvas"),
    fx = pixels.getContext("2d", { alpha: false });
  const bloom = document.createElement("canvas"),
    glow = bloom.getContext("2d", { alpha: false });
  const stars = document.createElement("canvas"),
    sky = stars.getContext("2d");

  let W, H, buf, data, lights, dust, columns, scale, ridge;
  const rows = 100;
  const rowsData = Array.from({ length: rows }, (_, j) => {
    const v = (2 * j) / (rows - 1) - 1;
    return [v, v * v, cos(v * 3.4), sin(v * 3.4), 0.001 + 0.022 * v ** 6];
  });
  function configure(box) {
    if (box.width < 1 || box.height < 1) return;
    scale = min(2.05, 1920 / box.width, 1080 / box.height);
    const width = round(box.width * scale),
      height = round(box.height * scale);
    if (W === width && H === height) return;
    W = width;
    H = height;
    stars.width = pixels.width = canvas.width = W;
    stars.height = pixels.height = canvas.height = H;
    bloom.width = round(W / 4);
    bloom.height = round(H / 4);
    buf = fx.createImageData(W, H);
    data = buf.data;
    lights = new Float32Array(W * H);
    columns = round(W * 0.8);
    dust = new Float32Array(columns * rows * 6);
    seed = 240143;
    // Keep the same particle and satellite attached to each point on the surface.
    for (let i = 0; i < dust.length; i += 6) {
      dust[i] = (rand() - 0.5) * 0.44;
      dust[i + 1] = rand() - 0.5;
      dust[i + 2] = 0.18 + 1.94 * rand() ** 2;
      const scatter = rand() ** 3;
      dust[i + 3] = W * 0.061 * scatter * (rand() - 0.5);
      dust[i + 4] = H * 0.225 * scatter * (rand() - 0.5);
      dust[i + 5] = rand() * 1.72;
    }
    ridge = new Path2D();
    ridge.moveTo(0, 0);
    for (let n = 0; n < peaks.length; n++) ridge.lineTo((n * W) / peaks.length, (H * peaks[n]) / 4900);
    ridge.lineTo(W, (H * peaks[peaks.length - 1]) / 4900);
    ridge.lineTo(W, 0);
    ridge.closePath();
    seed = 151234;
    sky.fillStyle = "#e4f6ff";
    for (let i = 0; i < 1680; i++) {
      const xx = rand() * W,
        yy = rand() * H * 0.89,
        q = rand() ** 6,
        sz = (0.17 + 0.88 * q) * scale;
      sky.globalAlpha = (0.33 + 0.62 * q) * (1 - yy / H);
      sky.fillRect(xx, yy, sz, sz);
      if (q > 0.984) {
        sky.globalAlpha *= 0.37;
        sky.fillRect(xx - sz, yy, 3.1 * sz, 0.52 * sz);
        sky.fillRect(xx, yy - sz, 0.6 * sz, 3 * sz);
      }
    }
    paint();
  }
  function paint() {
    if (!W) return;
    lights.fill(0);
    function point(x, y, l) {
      if (x < 0 || y < 0 || x >= W - 1 || y >= H - 1) return;
      const a = x | 0,
        c = y | 0,
        u = x - a,
        v = y - c,
        p = a + c * W;
      lights[p] += l * (1 - u) * (1 - v);
      lights[p + 1] += l * u * (1 - v);
      lights[p + W] += l * v * (1 - u);
      lights[p + W + 1] += l * u * v;
    }
    // The slow swell and the smaller travelling folds run independently of track phase.
    const swell = seconds * 0.138,
      breeze = seconds * 0.247;
    const amp = (166 * H) / 740;
    for (let i = 0, k = 0; i < columns; i++) {
      const u = (i / columns) * 1.36 - 0.18,
        a = u * TAU;
      const offset = 0.16 * sin(swell) + 0.065 * (sin(a - breeze) - sin(a));
      const t = a * 1.48 - 0.42 + phase * 0.71 + offset;
      const x0 = u + 0.034 * sin(t * 1.65 - 0.8) - 0.017 * sin(t * 2.48 + 0.14);
      const y0 =
        0.506 -
        0.137 * cos(t * 1.27 + 0.27) +
        0.069 * sin(t * 2 + 0.3) +
        0.038 * cos(t * 2.42 + 0.23) +
        0.031 * (cos(a * 1.24 - swell) - cos(a * 1.24));
      const twist = t * 1.41 + 0.64 * sin(t * 1.89 - 0.7) + 0.56 * phase + 0.16 * sin(breeze);
      const dx = 0.065 * sin(twist),
        dy = 0.282 * cos(twist) - 0.065;
      const base = amp * (0.51 + 0.13 * cos(t * 1.1) + 0.07 * cos(t * 4 - 0.5));
      const fold = t * 1.54 + phase * 0.16 + 0.28 * sin(swell * 0.78),
        sf = sin(fold),
        cf = cos(fold);
      const zv = cos(twist) * 0.18,
        zb = 0.08 * cos(t * 1.26);
      const x2 = 0.021 * sin(t * 2.1 + 0.5),
        y2 = 0.053 * sin(t * 2 + 1.12);
      for (let j = 0; j < rows; j++, k += 6) {
        const row = rowsData[j],
          v = row[0],
          vv = row[1];
        const pleat = sf * row[2] + cf * row[3];
        const z = zv * v + 0.14 * pleat + zb,
          p = 1 / (1 + z * 0.43);
        const x = x0 + (v * dx + 0.034 * pleat + vv * x2) * p;
        const y = 0.57 + (y0 + v * dy + 0.061 * pleat + vv * y2 - 0.5) * p * 0.84;
        const fuzz = row[4] + 0.004 * abs(pleat);
        const px = W * (x + dust[k] * fuzz),
          py = H * (y + dust[k + 1] * fuzz);
        const val = base * dust[k + 2] * (0.49 + 0.93 * (1 - vv) + 0.5 * abs(pleat)) * (1 - 0.55 * z);
        point(px, py, val);
        if (j % 2 === 0) point(px + dust[k + 3], py + dust[k + 4], val * dust[k + 5]);
      }
    }
    const idx = Math.floor(hue),
      frac = hue - idx,
      c0 = palettes[idx],
      c1 = palettes[min(2, idx + 1)];
    const col = c0.map((a, i) => a.map((x, k) => x + (c1[i][k] - x) * frac));
    for (let y = 0, p = 0; y < H; y++) {
      let yy = y / H;
      const opacity = min(1, max(0, (1 - yy) * 3.8), yy * 6);
      for (let x = 0; x < W; x++, p++) {
        const k = p * 4;
        data[k + 3] = 255;
        if (!lights[p]) {
          data[k] = data[k + 1] = data[k + 2] = 0;
          continue;
        }
        const z = lights[p] * opacity,
          light = (z / (z + 123)) * 1.27;
        const t = min(1, max(0, 0.04 + 0.81 * yy + 0.18 * sin((14 * x) / W + 3.1 * yy + phase * 0.32)));
        const r = t < 0.5 ? 0 : 1,
          weight = 2 * t - r;
        for (let c = 0; c < 3; c++) {
          data[k + c] =
            light * (col[r][c] + (col[r + 1][c] - col[r][c]) * weight) + max(0, light - 0.76) * 225;
        }
      }
    }
    fx.putImageData(buf, 0, 0);
    // Soften only the low-resolution glow. Leave the fine points sharp.
    glow.drawImage(pixels, 0, 0, bloom.width, bloom.height);
    ctx.globalCompositeOperation = "source-over";
    ctx.fillStyle = "black";
    ctx.fillRect(0, 0, W, H);
    ctx.save();
    ctx.clip(ridge);
    ctx.globalCompositeOperation = "lighter";
    ctx.drawImage(pixels, 0, 0);
    ctx.drawImage(stars, 0, 0);
    ctx.scale(W / bloom.width, H / bloom.height);
    ctx.globalAlpha = 0.67;
    ctx.filter = "blur(" + round(scale * 17) + "px)";
    ctx.drawImage(bloom, 0, 0);
    ctx.globalAlpha = 0.59;
    ctx.filter = "blur(" + round(scale * 4) + "px)";
    ctx.drawImage(bloom, 0, 0);
    ctx.restore();
  }
  let transition = null,
    paused = false,
    onScreen = true,
    frame = null,
    last = null;
  function tick(now) {
    frame = null;
    if (!running()) return;
    const elapsed = last === null ? 0 : now - last;
    if (last === null || elapsed >= (transition ? 31 : 48)) {
      last = now;
      seconds += min(elapsed, 120) / 1000;
      if (transition) {
        const s = transition;
        s.elapsed += elapsed;
        const t = min(1, s.elapsed / 1540),
          f = 0.5 - 0.5 * cos(t * PI);
        phase = s.startPhase + (s.target * 1.41 - s.startPhase) * f;
        hue = s.startHue + (s.target - s.startHue) * f;
        if (t === 1) transition = null;
      }
      if (elapsed > 0) paint();
    }
    frame = requestAnimationFrame(tick);
  }
  function running() {
    return onScreen && !document.hidden && !reduce.matches && !paused;
  }
  function sync() {
    if (frame !== null) cancelAnimationFrame(frame);
    frame = null;
    last = null;
    pause.hidden = reduce.matches;
    pause.setAttribute("aria-label", paused ? "Resume aurora" : "Pause aurora");
    pause.title = pause.getAttribute("aria-label");
    pause.classList.toggle("paused", paused);
    if ((reduce.matches || paused) && transition) {
      phase = transition.target * 1.41;
      hue = transition.target;
      transition = null;
      paint();
    }
    if (running()) frame = requestAnimationFrame(tick);
  }
  pause.onclick = () => {
    paused = !paused;
    sync();
  };
  reduce.addEventListener("change", sync);
  document.addEventListener("visibilitychange", sync);
  new IntersectionObserver(([entry]) => {
    if (onScreen !== entry.isIntersecting) {
      onScreen = entry.isIntersecting;
      sync();
    }
  }).observe(canvas);
  // The first resize observation supplies the initial dimensions after layout.
  new ResizeObserver(([entry]) => configure(entry.contentRect)).observe(canvas);
  sync();
  document.addEventListener("demo-track", ({ detail: target }) => {
    transition = { startPhase: phase, startHue: hue, target, elapsed: 0 };
    if (!running()) {
      // A selection made in the playlist may be completely below the sky.
      transition = null;
      phase = target * 1.41;
      hue = target;
      paint();
    }
  });
})();
