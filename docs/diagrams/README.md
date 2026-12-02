# Diagrams

The diagrams the READMEs show. Each `*.json` here is the source of one diagram; nobody reads it, it only exists so a diagram can be changed without redrawing it.

| Source                      | Diagram                                                        |
| --------------------------- | -------------------------------------------------------------- |
| `stack-layers.json`         | The three layers: Proxmox, Omni + Talos, Argo CD               |
| `gitops-flow.json`          | From pull request to running workload                          |
| `smart-home-data-flow.json` | Sources → NATS → redpanda-connect → TimescaleDB and the archive |
| `agent-access.json`         | Which agent reaches which tool server, and who may write       |
| `fault-to-message.json`     | One fault episode, from detection to the Discord message       |

## How they are built

The workflow [`cd-diagrams.yaml`](../../.github/workflows/cd-diagrams.yaml) renders every source with [Archify](https://github.com/tt-a1i/archify) into an interactive HTML page and a light and a dark SVG. On a pull request it only builds; on `main` it publishes to GitHub Pages:

- `https://alexander-zimmermann.github.io/lares/<name>.html` — interactive: click a node for its explanation and the cited source lines
- `https://alexander-zimmermann.github.io/lares/<name>-light.svg` and `<name>-dark.svg` — the pictures the READMEs embed

A README on github.com cannot open a page as an overlay, so every interactive page gets a close button in its toolbar instead. It comes from [`close-button.html`](close-button.html), which the workflow adds after rendering: opened from GitHub it goes back to where the reader was, otherwise to this repository's README.

Every node cites the lines it was drawn from, at the commit pinned in `meta.repository.revision`. The build fails when a cited line does not exist at that commit.

## Changing a diagram

Edit the source, or have an agent with the Archify skill redraw it from the code, and open a pull request. To look at the result before pushing:

```sh
node <archify>/bin/archify.mjs render <diagram_type> docs/diagrams/<name>.json /tmp/<name>.html --repo-root .
```
