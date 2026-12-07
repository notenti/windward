// The live beach for the page: hands a canvas to worker.js, which runs Windward's engine in it. The stills stay
// underneath, so where this can't run (no WebGPU, a phone, reduced motion, Save-Data) nothing changes.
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
  const worker = new Worker(new URL("worker.js", import.meta.url), { type: "module" });
  const off = canvas.transferControlToOffscreen();
  worker.postMessage({ canvas: off, W, H }, [off]);
  let dead = false;
  const die = (why) => { if (dead) return; dead = true; worker.terminate(); console.info("Windward: no live beach here:", why); onFail?.(why); };
  worker.onmessage = ({ data }) => { if (data.ready) onReady?.(data.ready); if (data.failed) die(data.failed); };
  worker.onerror = (e) => die(e.message);
  return {
    show: (coast) => { if (!dead) worker.postMessage({ coast }); },
    visible: (on) => { if (!dead) worker.postMessage({ visible: on }); },
  };
}
