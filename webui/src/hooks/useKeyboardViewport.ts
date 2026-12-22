import { useEffect } from "preact/hooks";

export function useKeyboardViewport(): void {
  useEffect(() => {
    const vv = window.visualViewport;
    if (!vv) return;

    let baseHeight = Math.max(window.innerHeight, vv.height);
    let raf = 0;
    let orientationTimer = 0;

    const updateKeyboardState = () => {
      cancelAnimationFrame(raf);
      raf = requestAnimationFrame(() => {
        const overlap = Math.max(0, baseHeight - vv.height - Math.max(0, vv.offsetTop));
        document.documentElement.style.setProperty("--keyboard-overlap", `${overlap}px`);
        document.documentElement.classList.toggle("keyboard-visible", overlap > 120);
      });
    };

    const onOrientationChange = () => {
      window.clearTimeout(orientationTimer);
      orientationTimer = window.setTimeout(() => {
        baseHeight = Math.max(window.innerHeight, vv.height);
        updateKeyboardState();
      }, 350);
    };

    vv.addEventListener("resize", updateKeyboardState, { passive: true });
    vv.addEventListener("scroll", updateKeyboardState, { passive: true });
    window.addEventListener("orientationchange", onOrientationChange, { passive: true });
    updateKeyboardState();

    return () => {
      cancelAnimationFrame(raf);
      window.clearTimeout(orientationTimer);
      vv.removeEventListener("resize", updateKeyboardState);
      vv.removeEventListener("scroll", updateKeyboardState);
      window.removeEventListener("orientationchange", onOrientationChange);
    };
  }, []);
}
