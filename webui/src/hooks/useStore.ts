import { useEffect, useState } from "preact/hooks";
import type { Store } from "../utils/createStore";

export function useStore<T extends object>(store: Store<T>): T {
  const [state, setState] = useState<T>(store.get());
  useEffect(() => {
    setState(store.get());
    return store.subscribe(setState);
  }, [store]);
  return state;
}
