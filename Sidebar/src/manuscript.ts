import "./sidebar.css";
import { installButtonHints } from "./buttonHints";
import { installEditor } from "./editor/Editor";

const bridge = window.webkit.messageHandlers.manuscript!;
installButtonHints(bridge);
installEditor(event => bridge.postMessage(event));
