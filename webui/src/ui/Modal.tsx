import { useStore } from "../hooks/useStore";
import { closeModal, modalStore } from "../store/modal";

export function Modal() {
  const modal = useStore(modalStore);
  return (
    <div
      class={"modal-bg" + (modal.open ? " open" : "")}
      id="modalBg"
      onClick={(e) => {
        if (e.target === e.currentTarget) closeModal();
      }}
    >
      <div class="modal">
        <h3 id="modalTitle">{modal.title}</h3>
        <p id="modalBody">{modal.body}</p>
        <button type="button" class="btn primary" id="modalClose" onClick={closeModal}>
          Close
        </button>
      </div>
    </div>
  );
}
