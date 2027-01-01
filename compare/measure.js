// The same steps as Sources/Media/Measure.swift, done in Media Viewer's page.
{
  const load = Gallery.prototype.load;
  let gallery;
  Gallery.prototype.load = function (...args) { gallery = this; return load.apply(this, args); };
  const frame = () => new Promise(requestAnimationFrame);
  const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
  const missing = () => {
    const v = gallery._vscroller, top = window.scrollY - (v.container.getBoundingClientRect().top + window.scrollY);
    const last = v._binarySearch(top + window.innerHeight);
    let lacking = 0, all = 0;
    for (let i = v._binarySearch(Math.max(0, top)); i <= last; i++) {
      if (v.rows[i].type !== 'items') continue;
      const row = v._domPool.get(i);
      all += v.rows[i].items.length;
      lacking += row ? row.querySelectorAll('.loading').length : v.rows[i].items.length;
    }
    return { lacking, all };
  };
  const measure = async () => {
    while (!gallery || !gallery.filteredItems.length) await sleep(50);
    await sleep(1500);
    document.querySelector('[data-view=flat]').click();
    await sleep(3000);
    const result = { size: [innerWidth, innerHeight], jumps: [], scrolls: [], turns: [] };
    for (const part of [0.35, 0.62, 0.15, 0.8, 0.5, 0.95]) {
      const start = performance.now();
      window.scrollTo(0, (document.documentElement.scrollHeight - innerHeight) * part);
      do await frame(); while (missing().lacking > 0 && performance.now() - start < 10000);
      result.jumps.push(performance.now() - start);
      await sleep(700);
    }
    for (const [speed, from] of [[2000, 3000], [8000, 20000], [30000, 60000]]) {
      window.scrollTo(0, from);
      await sleep(1000);
      await frame();
      const start = performance.now(), intervals = [], lacking = [];
      let last = start;
      while (last - start < 4000) {
        window.scrollTo(0, from + ((last - start) / 1000) * speed);
        await frame();
        const now = performance.now(), count = missing();
        intervals.push(now - last);
        lacking.push(count.lacking / Math.max(1, count.all));
        last = now;
      }
      result.scrolls.push({ speed, intervals, lacking });
    }
    const run = 11, items = gallery.filteredItems;
    for (const [kind, ending] of [['heic', 'heic'], ['jpeg', 'jpg']]) {
      const starts = items.map((_, i) => i).filter((i) => i < items.length - run && items.slice(i, i + run).every((x) => x.path.toLowerCase().endsWith(ending)));
      for (const part of [0.2, 0.8]) {
        const first = starts[Math.floor((starts.length - 1) * part)], times = [];
        for (let i = first; i < first + run; i++) {
          const start = performance.now();
          if (i === first) document.dispatchEvent(new CustomEvent('itemClick', { detail: { index: i } }));
          else document.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight' }));
          await document.querySelector('#lightbox-content img').decode();
          await frame();
          times.push(performance.now() - start);
          await sleep(350);
        }
        document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
        await sleep(300);
        result.turns.push({ kind, first: items[first].path, times });
      }
    }
    return result;
  };
  measure().then((r) => webkit.messageHandlers.done.postMessage(JSON.stringify(r)), (e) => webkit.messageHandlers.done.postMessage('FAILED: ' + e));
}
