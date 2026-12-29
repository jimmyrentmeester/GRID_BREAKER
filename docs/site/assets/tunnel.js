// The tunnel of the game behind the page: frames that come towards you and streaks of light along the walls.
// It takes the colour of the section you are reading. With Reduce Motion it is a still picture.
{
  const canvas = document.getElementById('tunnel'), pen = canvas.getContext('2d');
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  const FRAMES = 13, colours = {cyan: [51, 242, 255], magenta: [255, 51, 204], gold: [255, 209, 64]};
  let width, height, scale, colour = [...colours.cyan], wanted = colours.cyan, last = 0, travelled = 0, waiting = 0;

  let seed = 7;
  const random = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  const streaks = Array.from({length: 34}, () => ({side: Math.floor(random() * 4), at: random() * 2 - 1, depth: random(), length: .03 + random() * .06, speed: .7 + random(), warm: random() < .22}));

  const size = () => {
    scale = Math.min(devicePixelRatio || 1, 1.5);
    width = innerWidth; height = innerHeight;
    canvas.width = width * scale; canvas.height = height * scale;
    draw();
  };
  // Depth 0 is the far end, 1 is past your eyes.
  const reach = depth => .07 / (1.04 - depth);
  const point = (side, at, depth) => {
    const r = reach(depth), x = width * .75 * r, y = height * .75 * r;
    const [px, py] = [[at * x, -y], [x, at * y], [at * x, y], [-x, at * y]][side];
    return [width / 2 + px, height * .42 + py];
  };
  const stroke = (from, to, rgb, alpha, thick) => {
    pen.strokeStyle = `rgba(${rgb.map(Math.round)},${alpha})`; pen.lineWidth = thick;
    pen.beginPath(); pen.moveTo(...from); pen.lineTo(...to); pen.stroke();
  };

  function draw() {
    pen.setTransform(scale, 0, 0, scale, 0, 0);
    pen.fillStyle = '#05050d'; pen.fillRect(0, 0, width, height);
    for (let side = 0; side < 4; side++) for (let i = -2; i <= 2; i++) stroke(point(side, i / 2.5, 0), point(side, i / 2.5, 1), [115, 64, 217], .13, 1);
    for (let i = 0; i < FRAMES; i++) {
      const depth = ((i + travelled * 1.4) % FRAMES) / FRAMES, r = reach(depth);
      pen.strokeStyle = `rgba(${colour.map(Math.round)},${.03 + depth * .15})`; pen.lineWidth = 1 + depth;
      pen.strokeRect(width / 2 - width * .75 * r, height * .42 - height * .75 * r, width * 1.5 * r, height * 1.5 * r);
    }
    for (const s of streaks) {
      const depth = (s.depth + travelled * .11 * s.speed) % 1;
      stroke(point(s.side, s.at, depth), point(s.side, s.at, Math.min(1, depth + s.length)), s.warm ? colours.gold : colour, depth * .42, .6 + depth * 3.5);
    }
  }
  function tick(now) {
    waiting = requestAnimationFrame(tick);
    if (now - last < 30) return;                     // 30 pictures a second is plenty for a backdrop
    travelled += Math.min(.1, (now - last) / 1000); last = now;
    colour = colour.map((c, i) => c + (wanted[i] - c) * .06);
    draw();
  }
  const run = () => {
    cancelAnimationFrame(waiting);
    if (still.matches) { colour = [...wanted]; draw(); } else if (!document.hidden) waiting = requestAnimationFrame(tick);
  };
  const reading = new IntersectionObserver(found => {
    for (const f of found) if (f.isIntersecting) { wanted = colours[f.target.dataset.tunnel]; if (still.matches) run(); }
  }, {rootMargin: '-45% 0px -45% 0px'});
  document.querySelectorAll('[data-tunnel]').forEach(e => reading.observe(e));
  addEventListener('resize', size); document.addEventListener('visibilitychange', run); still.addEventListener('change', run);
  size(); run();

  const film = document.querySelector('video');
  if (film && still.matches) { film.autoplay = false; film.pause(); film.controls = true; }
}
