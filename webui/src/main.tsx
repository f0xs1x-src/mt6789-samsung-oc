import { render } from "preact";
import { App } from "./app";
import { initTheme } from "./store/theme";
import "./styles/style.css";

initTheme();
render(<App />, document.getElementById("app")!);
