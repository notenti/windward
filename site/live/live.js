// Hand a canvas to worker.js to run Windward's engine. The page uses stills when live rendering is unavailable.
//
//   const live = startLive(canvas, { onReady(coast) {}, onFail() {} });   // null if it won't run here
//   live.show("waikiki"); live.visible(false);

// the art's size: the stills' (480×300), so the live beach sits exactly where its still does
export const W = 480, H = 300;

export function canRun() {
  return "gpu" in navigator && "transferControlToOffscreen" in HTMLCanvasElement.prototype
    && !matchMedia("(prefers-reduced-motion: reduce)").matches
    && matchMedia("(min-width: 700px) and (pointer: fine)").matches // a computer, like the app's
    && !navigator.connection?.saveData;
}

export function startLive(canvas, { onReady, onFail }) {
  if (!canRun()) return null;
  canvas.width = W; canvas.height = H;
  let worker;
  try {
    worker = new Worker(new URL("worker.js", import.meta.url), { type: "module" });
    const off = canvas.transferControlToOffscreen();
    worker.postMessage({ canvas: off, W, H }, [off]);
  } catch (e) {
    worker?.terminate();
    console.info("Windward: no live beach here:", e.message);
    return null;
  }
  let dead = false;
  const die = (why) => { if (dead) return; dead = true; worker.terminate(); console.info("Windward: no live beach here:", why); onFail?.(why); };
  worker.onmessage = ({ data }) => { if (data.ready) onReady?.(data.ready); if (data.failed) die(data.failed); };
  worker.onerror = (e) => die(e.message);
  return {
    show: (coast) => { if (!dead) worker.postMessage({ coast }); },
    visible: (on) => { if (!dead) worker.postMessage({ visible: on }); },
  };
}
