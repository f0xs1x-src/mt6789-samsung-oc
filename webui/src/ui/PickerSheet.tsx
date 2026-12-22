import { useEffect, useRef } from "preact/hooks";
import { PRESETS } from "../config/constants";
import { useStore } from "../hooks/useStore";
import { deviceStore, selectCpuPreset, selectGpuPreset } from "../store/device";
import { closePicker, pickerStore } from "../store/picker";
import type { PickerKind, PresetOption } from "../types";
import { gkKhzFromInput } from "../utils/format";

interface SheetDrag {
  startY: number;
  lastY: number;
  lastT: number;
  velocity: number;
  dragging: boolean;
}

export function PickerSheet() {
  const { kind } = useStore(pickerStore);
  const device = useStore(deviceStore);
  const sheetBgRef = useRef<HTMLDivElement>(null);
  const sheetElRef = useRef<HTMLDivElement>(null);
  const listRef = useRef<HTMLDivElement>(null);
  const dragRef = useRef<SheetDrag | null>(null);
  const draggedRef = useRef(false);
  const openRef = useRef(false);
  const snapshotRef = useRef<{ kind: PickerKind; curVal: number } | null>(null);
  const prevKindRef = useRef<PickerKind | null>(null);

  const isOpen = kind !== null;
  openRef.current = isOpen;

  if (kind && prevKindRef.current !== kind) {
    const curVal =
      kind === "gpu"
        ? device.ready
          ? gkKhzFromInput(device.gpuInput)
          : 1100000
        : kind === "little"
          ? device.littleKhz
          : device.bigKhz;
    snapshotRef.current = { kind, curVal };
  }
  prevKindRef.current = kind;

  const snapshot = snapshotRef.current;
  const options: PresetOption[] = snapshot ? PRESETS[snapshot.kind] : [];
  const isGpu = snapshot ? snapshot.kind === "gpu" : false;
  const optClass = isGpu ? "gpu-opt" : "cpu-opt";
  const titleText = snapshot
    ? snapshot.kind === "gpu"
      ? "GPU Validated Presets"
      : snapshot.kind === "little"
        ? "CPU Little Cluster"
        : "CPU Big Cluster"
    : "Select Frequency";
  const dotStyle = snapshot
    ? { background: snapshot.kind === "gpu" ? "var(--pri)" : "var(--cpu)" }
    : undefined;

  useEffect(() => {
    const sheetBg = sheetBgRef.current;
    const sheetEl = sheetElRef.current;
    if (!sheetBg || !sheetEl) return;

    const applySheetDrag = (dy: number) => {
      sheetEl.style.transform = `translateY(${dy}px)`;
      sheetBg.style.opacity = String(Math.max(0.12, 1 - dy / Math.max(260, sheetEl.offsetHeight)));
    };

    const resetStyles = () => {
      sheetEl.style.transition = "";
      sheetBg.style.transition = "";
      sheetEl.style.transform = "";
      sheetBg.style.opacity = "";
    };

    const finishSheetDrag = (dy: number, velocity: number) => {
      const dismiss = dy > Math.min(105, sheetEl.offsetHeight * 0.22) || velocity > 0.55;
      dragRef.current = null;
      resetStyles();
      if (dismiss) closePicker();
    };

    const onTouchStart = (e: TouchEvent) => {
      if (!openRef.current || e.touches.length !== 1) return;
      const t = e.touches[0];
      dragRef.current = {
        startY: t.clientY,
        lastY: t.clientY,
        lastT: performance.now(),
        velocity: 0,
        dragging: false,
      };
      draggedRef.current = false;
    };

    const onTouchMove = (e: TouchEvent) => {
      const drag = dragRef.current;
      if (!drag || e.touches.length !== 1) return;
      const t = e.touches[0];
      const dy = t.clientY - drag.startY;
      const target = e.target as Element | null;
      const inList = Boolean(target && typeof target.closest === "function" && target.closest("#sheetList"));
      if (!drag.dragging) {
        if (dy < 7) return;
        if (inList && listRef.current && listRef.current.scrollTop > 0) return;
        drag.dragging = true;
        sheetEl.style.transition = "none";
        sheetBg.style.transition = "none";
      }
      const now = performance.now();
      const dt = Math.max(1, now - drag.lastT);
      drag.velocity = (t.clientY - drag.lastY) / dt;
      drag.lastY = t.clientY;
      drag.lastT = now;
      draggedRef.current = true;
      applySheetDrag(Math.max(0, dy));
      if (dy > 0) e.preventDefault();
    };

    const onTouchEnd = () => {
      const drag = dragRef.current;
      if (!drag) return;
      const dy = drag.dragging ? Math.max(0, drag.lastY - drag.startY) : 0;
      const velocity = drag.velocity || 0;
      if (drag.dragging) finishSheetDrag(dy, velocity);
      dragRef.current = null;
    };

    const onTouchCancel = () => {
      if (!dragRef.current) return;
      dragRef.current = null;
      resetStyles();
    };

    const onMouseDown = (e: MouseEvent) => {
      if (!openRef.current || e.button !== 0) return;
      dragRef.current = {
        startY: e.clientY,
        lastY: e.clientY,
        lastT: performance.now(),
        velocity: 0,
        dragging: true,
      };
      sheetEl.style.transition = "none";
      sheetBg.style.transition = "none";
    };

    const onMouseMove = (e: MouseEvent) => {
      const drag = dragRef.current;
      if (!drag || !drag.dragging || "ontouchstart" in window) return;
      const now = performance.now();
      const dt = Math.max(1, now - drag.lastT);
      drag.velocity = (e.clientY - drag.lastY) / dt;
      drag.lastY = e.clientY;
      drag.lastT = now;
      const dy = Math.max(0, e.clientY - drag.startY);
      if (dy > 3) draggedRef.current = true;
      applySheetDrag(dy);
    };

    const onMouseUp = () => {
      const drag = dragRef.current;
      if (!drag || !drag.dragging || "ontouchstart" in window) return;
      finishSheetDrag(Math.max(0, drag.lastY - drag.startY), drag.velocity || 0);
    };

    sheetEl.addEventListener("touchstart", onTouchStart, { passive: true });
    sheetEl.addEventListener("touchmove", onTouchMove, { passive: false });
    sheetEl.addEventListener("touchend", onTouchEnd, { passive: true });
    sheetEl.addEventListener("touchcancel", onTouchCancel, { passive: true });
    sheetEl.addEventListener("mousedown", onMouseDown);
    window.addEventListener("mousemove", onMouseMove);
    window.addEventListener("mouseup", onMouseUp);

    return () => {
      sheetEl.removeEventListener("touchstart", onTouchStart);
      sheetEl.removeEventListener("touchmove", onTouchMove);
      sheetEl.removeEventListener("touchend", onTouchEnd);
      sheetEl.removeEventListener("touchcancel", onTouchCancel);
      sheetEl.removeEventListener("mousedown", onMouseDown);
      window.removeEventListener("mousemove", onMouseMove);
      window.removeEventListener("mouseup", onMouseUp);
    };
  }, []);

  useEffect(() => {
    dragRef.current = null;
    const sheetEl = sheetElRef.current;
    const sheetBg = sheetBgRef.current;
    if (sheetEl) {
      sheetEl.style.transition = "";
      sheetEl.style.transform = "";
    }
    if (sheetBg) {
      sheetBg.style.transition = "";
      sheetBg.style.opacity = "";
    }
  }, [kind]);

  const onCollapseClick = () => {
    if (!draggedRef.current && openRef.current) closePicker();
  };

  const handleSelect = async (opt: PresetOption) => {
    if (!snapshot) return;
    const selectedKind = snapshot.kind;
    closePicker();
    if (selectedKind === "gpu") {
      await selectGpuPreset(opt.val, opt.label);
    } else {
      selectCpuPreset(selectedKind, opt.val, opt.label);
    }
  };

  return (
    <div
      ref={sheetBgRef}
      class={"sheet-bg" + (isOpen ? " open" : "")}
      id="sheetBg"
      onClick={(e) => {
        if (e.target === e.currentTarget) closePicker();
      }}
    >
      <div class="sheet" ref={sheetElRef}>
        <div class="sheet-handle" onClick={onCollapseClick}></div>
        <h3 class="sheet-title" id="sheetTitle" onClick={onCollapseClick}>
          <span class="dot" style={dotStyle}></span>
          <span>{titleText}</span>
        </h3>
        <div class="sheet-list" id="sheetList" ref={listRef}>
          {options.map((opt) => (
            <button
              key={opt.val}
              type="button"
              class={
                `sheet-opt ${optClass}` +
                (snapshot && opt.val === snapshot.curVal ? " selected" : "")
              }
              onClick={() => { void handleSelect(opt); }}
            >
              <div>
                <span class="sheet-opt-main">{opt.label}</span>
                {opt.tag ? <span class="sheet-opt-tag">{opt.tag}</span> : null}
              </div>
              <span class="sheet-check">
                <svg width="14" height="14" viewBox="0 0 24 24">
                  <path
                    fill="none"
                    stroke="currentColor"
                    stroke-width="3.2"
                    stroke-linecap="round"
                    stroke-linejoin="round"
                    d="M5.5 12.5l4.2 4.2 8.8-9.2"
                  />
                </svg>
              </span>
            </button>
          ))}
        </div>
      </div>
    </div>
  );
}
