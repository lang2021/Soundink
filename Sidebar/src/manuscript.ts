import "./sidebar.css";
import { installEditor } from "./editor/Editor";

const bridge = window.webkit.messageHandlers.manuscript!;
installEditor(event => bridge.postMessage(event));
