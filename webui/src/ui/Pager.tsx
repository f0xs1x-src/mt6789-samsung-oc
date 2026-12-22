import type { ElementRef } from "../hooks/usePager";
import { StatusTab } from "./StatusTab";
import { OcTab } from "./OcTab";
import { SettingsTab } from "./SettingsTab";

interface PagerProps {
  viewportRef: ElementRef<HTMLDivElement>;
  trackRef: ElementRef<HTMLElement>;
}

export function Pager({ viewportRef, trackRef }: PagerProps) {
  return (
    <div class="pager-viewport" id="pagerViewport" ref={viewportRef}>
      <main class="pager-track" id="pagerTrack" ref={trackRef}>
        <section id="tab-status" class="tab-panel">
          <StatusTab />
        </section>
        <section id="tab-oc" class="tab-panel">
          <OcTab />
        </section>
        <section id="tab-settings" class="tab-panel">
          <SettingsTab />
        </section>
      </main>
    </div>
  );
}
