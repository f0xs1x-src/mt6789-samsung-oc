import { useCallback, useEffect, useRef } from "preact/hooks";
import { useKeyboardViewport } from "./hooks/useKeyboardViewport";
import { usePager } from "./hooks/usePager";
import { useStore } from "./hooks/useStore";
import { useTapFeedback } from "./hooks/useTapFeedback";
import { initApp } from "./store/init";
import { closePower, navStore, setTab } from "./store/nav";
import { BottomNav } from "./ui/BottomNav";
import { Modal } from "./ui/Modal";
import { Pager } from "./ui/Pager";
import { PickerSheet } from "./ui/PickerSheet";
import { PowerMenu } from "./ui/PowerMenu";
import { Toast } from "./ui/Toast";
import { Topbar } from "./ui/Topbar";

export function App() {
  const { tab } = useStore(navStore);
  const viewportRef = useRef<HTMLDivElement>(null);
  const trackRef = useRef<HTMLElement>(null);
  const navRef = useRef<HTMLElement>(null);
  const thumbRef = useRef<HTMLSpanElement>(null);

  const setActiveTab = useCallback((idx: number) => setTab(idx), []);
  const { goToTab } = usePager({
    viewportRef,
    trackRef,
    navRef,
    thumbRef,
    activeTab: tab,
    setActiveTab,
  });

  useTapFeedback();
  useKeyboardViewport();

  useEffect(() => {
    void initApp();
  }, []);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") closePower();
    };
    document.addEventListener("keydown", onKeyDown);
    return () => document.removeEventListener("keydown", onKeyDown);
  }, []);

  return (
    <>
      <Topbar />
      <PowerMenu />
      <Pager viewportRef={viewportRef} trackRef={trackRef} />
      <BottomNav navRef={navRef} thumbRef={thumbRef} activeTab={tab} goToTab={goToTab} />
      <Toast />
      <PickerSheet />
      <Modal />
    </>
  );
}
