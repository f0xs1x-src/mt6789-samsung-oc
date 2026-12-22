import { useCallback, useEffect, useLayoutEffect, useRef } from "preact/hooks";
import { TAB_ORDER } from "../config/constants";

export interface ElementRef<T extends Element> {
  current: T | null;
}

interface PagerOptions {
  viewportRef: ElementRef<HTMLDivElement>;
  trackRef: ElementRef<HTMLElement>;
  navRef: ElementRef<HTMLElement>;
  thumbRef: ElementRef<HTMLElement>;
  activeTab: number;
  setActiveTab: (idx: number) => void;
}

export function usePager({
  viewportRef,
  trackRef,
  navRef,
  thumbRef,
  activeTab,
  setActiveTab,
}: PagerOptions): { goToTab: (idx: number) => void } {
  const tabRef = useRef(activeTab);
  tabRef.current = activeTab;
  const mountedRef = useRef(false);

  const syncNavThumb = useCallback(
    (idx: number) => {
      const nav = navRef.current;
      const thumb = thumbRef.current;
      if (!nav || !thumb) return;
      const innerW = nav.clientWidth - 12;
      const slotW = (innerW - 8) / 3;
      const x = idx * (slotW + 4);
      thumb.style.width = `${slotW}px`;
      thumb.style.transform = `translate3d(${x}px, 0, 0)`;
    },
    [navRef, thumbRef]
  );

  const setTrackIndex = useCallback(
    (idx: number, instant = false) => {
      const track = trackRef.current;
      const viewport = viewportRef.current;
      if (!track) return;
      const pageW = (viewport && viewport.clientWidth) || window.innerWidth;
      if (instant) track.classList.add("dragging");
      else track.classList.remove("dragging");
      track.style.transform = `translate3d(${-idx * pageW}px, 0, 0)`;
      if (instant) {
        void track.offsetWidth;
        track.classList.remove("dragging");
      }
    },
    [trackRef, viewportRef]
  );

  const goToTab = useCallback(
    (idx: number) => {
      const clamped = Math.max(0, Math.min(TAB_ORDER.length - 1, idx));
      setActiveTab(clamped);
      syncNavThumb(clamped);
      setTrackIndex(clamped, false);
    },
    [setActiveTab, syncNavThumb, setTrackIndex]
  );

  useLayoutEffect(() => {
    if (!mountedRef.current) {
      mountedRef.current = true;
      syncNavThumb(activeTab);
      setTrackIndex(activeTab, true);
      return;
    }
    syncNavThumb(activeTab);
    setTrackIndex(activeTab, false);
  }, [activeTab, syncNavThumb, setTrackIndex]);

  useEffect(() => {
    const onResize = () => {
      syncNavThumb(tabRef.current);
      setTrackIndex(tabRef.current, true);
    };
    window.addEventListener("resize", onResize);
    return () => window.removeEventListener("resize", onResize);
  }, [syncNavThumb, setTrackIndex]);

  useEffect(() => {
    const track = trackRef.current;
    const viewport = viewportRef.current;
    if (!track) return;

    let startX = 0;
    let startY = 0;
    let locked: boolean | null = null;
    let baseTx = 0;
    let startTime = 0;

    const onTouchStart = (e: TouchEvent) => {
      if (e.touches.length !== 1) return;
      const target = e.target as Element | null;
      if (
        target &&
        typeof target.closest === "function" &&
        target.closest(".sheet-bg.open, .modal-bg.open, .power-bg.open, .sheet-list, input, select")
      ) {
        return;
      }
      startX = e.touches[0].clientX;
      startY = e.touches[0].clientY;
      startTime = performance.now();
      locked = null;
      const currentIdx = tabRef.current;
      const pageW = (viewport && viewport.clientWidth) || window.innerWidth;
      baseTx = -currentIdx * pageW;
    };

    const onTouchMove = (e: TouchEvent) => {
      if (e.touches.length !== 1) return;
      const dx = e.touches[0].clientX - startX;
      const dy = e.touches[0].clientY - startY;

      if (locked === null) {
        if (Math.abs(dx) < 10 && Math.abs(dy) < 10) return;
        locked = Math.abs(dx) > Math.abs(dy) * 1.25;
        if (locked) track.classList.add("dragging");
      }
      if (!locked) return;

      const pageW = (viewport && viewport.clientWidth) || window.innerWidth;
      const currentIdx = tabRef.current;
      let delta = dx;
      if ((currentIdx === 0 && dx > 0) || (currentIdx === TAB_ORDER.length - 1 && dx < 0)) {
        delta = dx * 0.25;
      }
      const tx = baseTx + delta;
      track.style.transform = `translate3d(${tx}px, 0, 0)`;

      const progress = Math.max(0, Math.min(TAB_ORDER.length - 1, -tx / pageW));
      const nav = navRef.current;
      const thumb = thumbRef.current;
      if (nav && thumb) {
        const innerW = nav.clientWidth - 12;
        const slotW = (innerW - 8) / 3;
        const thumbX = progress * (slotW + 4);
        thumb.style.transition = "none";
        thumb.style.width = `${slotW}px`;
        thumb.style.transform = `translate3d(${thumbX}px, 0, 0)`;
      }
    };

    const finishDrag = (e: TouchEvent) => {
      const thumb = thumbRef.current;
      if (thumb) thumb.style.transition = "";
      if (!locked) {
        track.classList.remove("dragging");
        return;
      }
      track.classList.remove("dragging");
      const endX = e.changedTouches && e.changedTouches.length ? e.changedTouches[0].clientX : startX;
      const dx = endX - startX;
      const dt = Math.max(1, performance.now() - startTime);
      const vel = dx / dt;
      const pageW = (viewport && viewport.clientWidth) || window.innerWidth;
      const currentIdx = tabRef.current;

      let target = currentIdx;
      if (dx < -pageW * 0.22 || vel < -0.45) target = currentIdx + 1;
      else if (dx > pageW * 0.22 || vel > 0.45) target = currentIdx - 1;

      locked = null;
      goToTab(target);
    };

    track.addEventListener("touchstart", onTouchStart, { passive: true });
    track.addEventListener("touchmove", onTouchMove, { passive: true });
    track.addEventListener("touchend", finishDrag, { passive: true });
    track.addEventListener("touchcancel", finishDrag, { passive: true });

    return () => {
      track.removeEventListener("touchstart", onTouchStart);
      track.removeEventListener("touchmove", onTouchMove);
      track.removeEventListener("touchend", finishDrag);
      track.removeEventListener("touchcancel", finishDrag);
    };
  }, [viewportRef, trackRef, navRef, thumbRef, goToTab]);

  return { goToTab };
}
