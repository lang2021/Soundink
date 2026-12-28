# Mermaid diagrams · V0.18.0

[Chinese review draft](Mermaid.md)

Open a fenced code block whose language is mermaid. The body renders the diagram automatically. Use the source button to edit the diagram and the preview button to see changes. Invalid syntax shows the editable source and an inline error. Fix it and retry the preview. Changing notes invalidates pending render results. Markdown fences and diagram text stay in the document.

The offline Mermaid 11.12.3 engine replaces the partial beautiful-mermaid renderer. Rendering runs with strict configuration and text flowchart labels. Rendering support follows the bundled engine. Flowcharts, sequence diagrams and Gantt charts are covered by ReadingTests.testHybridEditorRoundTrip, including automatic rendering, source toggling, invalid syntax and recovery. The previous test required clicking the preview button and only covered a two-node flowchart.

The complete engine adds approximately 2.9 MB to the uncompressed manuscript JavaScript bundle. The package remains offline. Large-diagram rendering and all Mermaid diagram types have not been performance-tested.

Other native-editor fallbacks currently include actual HTML tokens, reference link definitions, image wikilinks and standalone carriage returns. These require their own source-preservation work. They are independent of Mermaid fences, whose contents remain code tokens.

## Appearance · V0.18.2

The default diagram uses a monochrome theme, 14 px system text, rounded rectangular nodes, fine gray connectors and larger gaps. A bordered surface separates the diagram from the prose and groups its controls. Dark mode adapts the diagram image through inversion and hue rotation. Print removes the surrounding border and dark filter. Explicit styles in the Mermaid source may override these defaults. The complete engine remains on demand.

Small diagrams keep their SVG viewBox width and stay centered. Larger diagrams shrink to the available manuscript width.
